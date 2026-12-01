"""
Lower an exclusive-or in a `proj.phase_if` condition onto a fresh ancilla.

This computes the exclusive-or of a set of projections onto an ancilla, runs
the original guarded phase, then uncomputes the ancilla. One exclusive-or is
lowered per guarded phase, so a condition with several of them needs the pass
run more than once.
"""

from xdsl.context import Context
from xdsl.dialects.builtin import ModuleOp
from xdsl.ir import Block, SSAValue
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
    PhaseIfOp,
    XorOp,
)


def _is_phase_pi(op: PhaseIfOp) -> bool:
    """Check if a guarded phase is a phase through pi."""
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


class SplitPhaseIfXorPiPattern(RewritePattern):
    """
    Split a `proj.phase_if` guarded by an exclusive-or into one per operand.

    Converts:
      phase_if (xor a, b), pi

    Into:
      phase_if a, pi
      phase_if b, pi

    Phasing by pi only ever multiplies by -1, so the phase factors of the
    operands multiply: a phase on `a xor b` is the same as a phase on `a` and a
    phase on `b`. This only holds for pi, which is why any other angle is left
    alone.
    """

    @op_type_rewrite_pattern
    def match_and_rewrite(self, op: PhaseIfOp, rewriter: PatternRewriter, /):
        xor = op.condition.owner
        if not isinstance(xor, XorOp):
            return

        if not _is_phase_pi(op):
            return

        rewriter.replace(op, [PhaseIfOp(arg, op.angle) for arg in xor.args])


class AddAncillaForXorPattern(RewritePattern):
    """
    Lower the exclusive-or in a `proj.phase_if` condition onto a fresh
    ancilla.

    The exclusive-or `xor p, q, r` is computed onto an ancilla `a` allocated in
    the zero state, by applying an X gate to `a` for each operand in turn.
    The original guarded phase then runs on a condition with the exclusive-or
    replaced by `a == |1>`, and the same X gates run again to uncompute `a`.
    Each X gate is its own inverse, so afterwards the ancilla is back in the
    zero state.
    """

    @op_type_rewrite_pattern
    def match_and_rewrite(self, op: PhaseIfOp, rewriter: PatternRewriter, /):
        xor = _find_eligible_xor(op.condition)
        if xor is None:
            return

        insert_point = InsertPoint.before(op)
        ancilla = rewriter.insert(AllocOp(StateAttr.ZERO()), insert_point).result

        # Build the controlled X gate for each operand once: the same condition
        # is run again after the original phase to uncompute the ancilla.
        # A phase of pi controlled on `a == |->` is the X gate on `a`.
        pi = rewriter.insert(ConstantAngleOp(AngleAttr(1.0)), insert_point).out
        gates: list[SSAValue] = []
        for arg in xor.args:
            ancilla_is_minus = rewriter.insert(
                EqOp(ancilla, StateAttr.MINUS()), insert_point
            ).result
            joint = rewriter.insert(AndOp(ancilla_is_minus, arg), insert_point)
            gates.append(joint.result)

        # Compute the exclusive-or onto the ancilla.
        for condition in gates:
            rewriter.insert(PhaseIfOp(condition, pi), insert_point)

        # The exclusive-or may sit anywhere inside the condition, so the
        # condition is rebuilt with the ancilla standing in for it.
        ancilla_is_one = rewriter.insert(
            EqOp(ancilla, StateAttr.ONE()), insert_point
        ).result
        condition = _substitute_xor(
            op.condition, xor, ancilla_is_one, rewriter, insert_point
        )

        rewriter.insert(PhaseIfOp(condition, op.angle), insert_point)

        # Uncompute the ancilla by running the same conditions again. Each X
        # gate is its own inverse, so this undoes the computation above.
        for condition in gates:
            rewriter.insert(PhaseIfOp(condition, pi), insert_point)

        rewriter.erase(op, safe_erase=False)


class LowerPhaseIfXorPass(ModulePass):
    """
    Lower exclusive-ors of `proj.phase_if` conditions.

    A condition that is itself an exclusive-or and is guarded by a phase of pi
    is split into one guarded phase per operand, which needs no ancilla. Any
    other exclusive-or is computed onto an ancilla, used as the condition, then
    uncomputed. A nested exclusive-or is lowered first, so an exclusive-or is
    only eligible when none of its operands already holds one: each then needs
    a single ancilla, and the condition cannot grow without bound.

    The rewrite is applied until no `proj.phase_if` changes any more, so a
    condition with several exclusive-ors is fully lowered in one run.
    """

    name = "lower-phase-if-xor"

    def apply(self, ctx: Context, op: ModuleOp) -> None:
        PatternRewriteWalker(
            GreedyRewritePatternApplier(
                # Splitting is tried first: it needs no ancilla.
                [SplitPhaseIfXorPiPattern(), AddAncillaForXorPattern()],
                ctx=ctx,
            ),
        ).rewrite_module(op)
