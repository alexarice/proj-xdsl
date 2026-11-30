"""
Lower an exclusive-or in a `proj.qif` condition onto a fresh ancilla.

This computes the exclusive-or of a set of projections onto an ancilla, runs
the original `proj.qif` on the ancilla, then uncomputes the ancilla. One
exclusive-or is lowered per `proj.qif`, so a condition with several of them
needs the pass run more than once.
"""

from xdsl.context import Context
from xdsl.dialects.builtin import ModuleOp
from xdsl.ir import Block, Operation, SSAValue
from xdsl.passes import ModulePass
from xdsl.pattern_rewriter import (
    GreedyRewritePatternApplier,
    PatternRewriter,
    PatternRewriteWalker,
    RewritePattern,
    op_type_rewrite_pattern,
)
from xdsl.rewriter import InsertPoint
from xdsl.traits import ConstantLike
from xdsl_quantum.dialects.angle.attrs import AngleAttr
from xdsl_quantum.dialects.angle.ops import ConstantAngleOp

from projxdsl.dialects.proj.attrs import StateAttr
from projxdsl.dialects.proj.ops import (
    AllocOp,
    AndOp,
    EqOp,
    PhaseOp,
    QifOp,
    XorOp,
)


def _is_phase_pi(op: Operation) -> bool:
    """Check if an operation is a phase through pi."""
    if not isinstance(op, PhaseOp):
        return False

    angle = ConstantLike.get_constant_value(op.angle)
    if not isinstance(angle, AngleAttr):
        return False

    # An angle is a float multiple of pi, so `pi` is not exact here.
    return abs(abs(angle.data) - 1.0) < 1e-9


def _find_eligible_xor(projection: SSAValue) -> XorOp | None:
    """
    Find an exclusive-or that can be computed onto an ancilla.

    The search is depth first, so an exclusive-or nested in another one is
    found first: each exclusive-or then needs a single ancilla, and the
    condition cannot grow without bound.
    """
    op = projection.owner
    if isinstance(op, Block):
        return None

    for operand in op.operands:
        found = _find_eligible_xor(operand)
        if found is not None:
            return found

    if isinstance(op, XorOp):
        return op

    return None


def _substitute_xor(
    projection: SSAValue,
    xor: XorOp,
    replacement: SSAValue,
    rewriter: PatternRewriter,
    insert_point: InsertPoint,
) -> SSAValue:
    """
    Rebuild a condition with an exclusive-or's result substituted.

    Only the connectives on the path that leads to the exclusive-or are
    rebuilt: an operand that does not use it is returned unchanged.
    """
    if projection == xor.result:
        return replacement

    op = projection.owner
    if not isinstance(op, AndOp | XorOp):
        return projection

    args = [
        _substitute_xor(arg, xor, replacement, rewriter, insert_point)
        for arg in op.args
    ]
    if all(new is old for new, old in zip(args, op.args)):
        return projection

    return rewriter.insert(type(op)(*args), insert_point).result


class SplitQifXorPiPattern(RewritePattern):
    """
    Split a `proj.qif` guarded by an exclusive-or into one `proj.qif` per
    operand.

    Converts:
      qif (xor a, b) { phase pi }

    Into:
      qif a { phase pi }
      qif b { phase pi }

    Phasing by pi only ever multiplies by -1, so the phase factors of the
    operands multiply: a phase on `a xor b` is the same as a phase on `a` and a
    phase on `b`. This only holds for pi, which is why any other angle is left
    alone.
    """

    @op_type_rewrite_pattern
    def match_and_rewrite(self, op: QifOp, rewriter: PatternRewriter, /):
        if op.false_region.blocks:
            return

        xor = op.condition.owner
        if not isinstance(xor, XorOp):
            return

        # The body must be a single phase through pi, which is what makes the
        # split valid.
        true_block = op.true_region.blocks.first
        if true_block is None:
            return

        if len(true_block.ops) != 1:
            return

        only_op = true_block.first_op
        assert only_op is not None
        if not _is_phase_pi(only_op):
            return

        # The original region is erased with the qif, so each new qif gets a
        # copy of the body.
        rewriter.replace(op, [QifOp(arg, op.true_region.clone()) for arg in xor.args])


class AddAncillaForXorPattern(RewritePattern):
    """
    Lower the exclusive-or in a `proj.qif` condition onto a fresh ancilla.

    The exclusive-or `xor p, q, r` is computed onto an ancilla `a` allocated in
    the zero state, by applying an X gate to `a` for each operand in turn:

      a = alloc <zero> : !proj.qubit
      qif (and (a == |->, p)) { phase pi }
      qif (and (a == |->, q)) { phase pi }
      qif (and (a == |->, r)) { phase pi }

    The original `proj.qif` then runs on a condition with the exclusive-or
    replaced by `a == |1>`, and the same X gates run again to uncompute `a`.
    Each X gate is its own inverse, so afterwards the ancilla is back in the
    zero state.
    """

    @op_type_rewrite_pattern
    def match_and_rewrite(self, op: QifOp, rewriter: PatternRewriter, /):
        # An else region would need the condition split into two first.
        if op.false_region.blocks:
            return

        xor = _find_eligible_xor(op.condition)
        if xor is None:
            return

        insert_point = InsertPoint.before(op)
        ancilla = rewriter.insert(AllocOp(StateAttr.ZERO()), insert_point).result

        # Build the controlled X gate for each operand once: the same condition
        # is run again after the original qif to uncompute the ancilla.
        # A phase of pi controlled on `a == |->` is the X gate on `a`.
        gates: list[tuple[SSAValue, SSAValue]] = []
        for arg in xor.args:
            ancilla_is_minus = rewriter.insert(
                EqOp(ancilla, StateAttr.MINUS()), insert_point
            ).result
            joint = rewriter.insert(AndOp(ancilla_is_minus, arg), insert_point)
            pi = rewriter.insert(ConstantAngleOp(AngleAttr(1.0)), insert_point).out
            gates.append((joint.result, pi))

        # Compute the exclusive-or onto the ancilla.
        for condition, pi in gates:
            rewriter.insert(QifOp(condition, Block([PhaseOp(pi)])), insert_point)

        # The exclusive-or may sit anywhere inside the condition, so the
        # condition is rebuilt with the ancilla standing in for it.
        ancilla_is_one = rewriter.insert(
            EqOp(ancilla, StateAttr.ONE()), insert_point
        ).result
        condition = _substitute_xor(
            op.condition, xor, ancilla_is_one, rewriter, insert_point
        )

        true_block = op.true_region.blocks.first
        assert true_block is not None
        # The block is still owned by the old qif, so it is detached first.
        op.true_region.detach_block(true_block)
        rewriter.insert(QifOp(condition, true_block), insert_point)

        # Uncompute the ancilla by running the same conditions again. Each X
        # gate is its own inverse, so this undoes the computation above.
        for condition, pi in gates:
            rewriter.insert(QifOp(condition, Block([PhaseOp(pi)])), insert_point)

        rewriter.erase(op, safe_erase=False)


class LowerQifXorPass(ModulePass):
    """
    Lower exclusive-ors of `proj.qif` conditions.

    A condition that is itself an exclusive-or and is guarded by a phase of pi
    is split into one `proj.qif` per operand, which needs no ancilla. Any other
    exclusive-or is computed onto an ancilla, used as the condition, then
    uncomputed. A nested exclusive-or is lowered first, so an exclusive-or is
    only eligible when none of its operands already holds one: each then needs
    a single ancilla, and the condition cannot grow without bound. One
    exclusive-or is lowered per `proj.qif`: run the pass again for conditions
    with more than one.
    """

    name = "lower-qif-xor"

    def apply(self, ctx: Context, op: ModuleOp) -> None:
        PatternRewriteWalker(
            GreedyRewritePatternApplier(
                # Splitting is tried first: it needs no ancilla.
                [SplitQifXorPiPattern(), AddAncillaForXorPattern()],
                ctx=ctx,
            ),
            apply_recursively=False,
            walk_reverse=False,
        ).rewrite_module(op)
