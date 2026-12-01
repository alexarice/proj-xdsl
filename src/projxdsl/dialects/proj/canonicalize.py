"""Projection dialect canonicalization patterns."""

from xdsl.dialects.builtin import IntegerAttr
from xdsl.ir import SSAValue
from xdsl.pattern_rewriter import (
    PatternRewriter,
    RewritePattern,
    op_type_rewrite_pattern,
)
from xdsl.rewriter import InsertPoint
from xdsl.traits import ConstantLike
from xdsl_quantum.dialects.angle.attrs import AngleAttr
from xdsl_quantum.dialects.angle.ops import AddAngleOp

from projxdsl.dialects.proj.attrs import StateAttr
from projxdsl.dialects.proj.ops import (
    AndOp,
    ConstantOp,
    EqOp,
    NotOp,
    OrOp,
    PhaseIfOp,
    PhaseOp,
    QifOp,
    VariadicLogicOp,
    XorOp,
)


class MergeNestedLogicPattern(RewritePattern):
    """
    Flatten an operand that is the same connective as its parent.

    Converts:
      and(a, and(b, c))  =>  and(a, b, c)

    Flattening makes every term of the connective visible in one operand list,
    so later patterns can reason about all of them at once.
    """

    @op_type_rewrite_pattern
    def match_and_rewrite(self, op: VariadicLogicOp, rewriter: PatternRewriter, /):
        if not any(type(arg.owner) is type(op) for arg in op.args):
            return

        flattened: list[SSAValue] = []
        for arg in op.args:
            owner = arg.owner
            if type(owner) is type(op):
                assert isinstance(owner, VariadicLogicOp)
                flattened.extend(owner.args)
            else:
                flattened.append(arg)

        rewriter.replace(op, type(op)(*flattened))


def _split_constants(
    op: VariadicLogicOp,
) -> tuple[list[bool], list[SSAValue]]:
    """Split the operands of a connective into constant values and the rest."""
    constants: list[bool] = []
    operands: list[SSAValue] = []
    for arg in op.args:
        constant = ConstantLike.get_constant_value(arg)
        if constant is None:
            operands.append(arg)
        else:
            constants.append(bool(constant))
    return constants, operands


class SimplifyAndConstantsPattern(RewritePattern):
    """
    Fold the constant operands of a conjunction away.

    Converts:
      and(constant<true>, a)   =>  a
      and(constant<false>, a)  =>  constant<false>
    """

    @op_type_rewrite_pattern
    def match_and_rewrite(self, op: AndOp, rewriter: PatternRewriter, /):
        constants, operands = _split_constants(op)
        if not constants:
            return

        # A false constant makes the whole conjunction false.
        if not all(constants):
            rewriter.replace(op, ConstantOp(False))
            return

        # Any other constant is true, and so has no effect.
        rewriter.replace(op, AndOp(*operands))


class SimplifyOrConstantsPattern(RewritePattern):
    """
    Fold the constant operands of a disjunction away.

    Converts:
      or(constant<false>, a)  =>  a
      or(constant<true>, a)   =>  constant<true>
    """

    @op_type_rewrite_pattern
    def match_and_rewrite(self, op: OrOp, rewriter: PatternRewriter, /):
        constants, operands = _split_constants(op)
        if not constants:
            return

        # A true constant makes the whole disjunction true.
        if any(constants):
            rewriter.replace(op, ConstantOp(True))
            return

        # Any other constant is false, and so has no effect.
        rewriter.replace(op, OrOp(*operands))


class SimplifyXorConstantsPattern(RewritePattern):
    """
    Fold the constant operands of an exclusive-or away.

    Converts:
      xor(constant<false>, a)  =>  a
      xor(constant<true>, a)   =>  true xor a

    Exclusive-or has no absorbing element, so a constant can only be the
    identity or invert what is left. The inversion stays an exclusive-or with
    true, keeping conditions free of negations.
    """

    @op_type_rewrite_pattern
    def match_and_rewrite(self, op: XorOp, rewriter: PatternRewriter, /):
        constants, operands = _split_constants(op)
        if not constants:
            return

        # An even number of true constants has no net effect.
        if sum(constants) % 2 == 0:
            rewriter.replace(op, XorOp(*operands))
            return

        # `true xor x` is already canonical, so rewriting it again would loop.
        # The other constants have been combined into the single odd one.
        if len(constants) == 1 and ConstantLike.get_constant_value(op.args[0]):
            return

        true = ConstantOp(True)
        rewriter.replace(op, [true, XorOp(true.result, *operands)])


class NotProjectionPattern(RewritePattern):
    """
    Push a negation into a projection onto a ket state.

    Converts:
      not(q == |0>)  =>  q == |1>

    Negating a projection onto a state projects onto the other state in the
    same basis, which removes the negation entirely.
    """

    @op_type_rewrite_pattern
    def match_and_rewrite(self, op: NotOp, rewriter: PatternRewriter, /):
        eq = op.input.owner
        if not isinstance(eq, EqOp):
            return

        rewriter.replace(op, EqOp(eq.qubit, StateAttr(eq.state.data.complement())))


class XorProjectionPattern(RewritePattern):
    """
    Fold an exclusive-or of projections into the complementary state.

    Converts:
      true xor (q == |0>)                     =>  q == |1>
      true xor (q == |1>) xor (q2 == |+>)     =>  (q == |0>) xor (q2 == |+>)

    `true xor x` is the negation of `x`, and negating a projection onto a state
    projects onto the other state in the same basis. Only one operand of the
    chain is negated, so exactly one projection is complemented and the rest
    are kept as they are.
    """

    @op_type_rewrite_pattern
    def match_and_rewrite(self, op: XorOp, rewriter: PatternRewriter, /):
        if not op.args:
            return

        if ConstantLike.get_constant_value(op.args[0]) != IntegerAttr.from_bool(True):
            return

        for index, arg in enumerate(op.args[1:], start=1):
            eq = arg.owner
            if not isinstance(eq, EqOp):
                continue

            flipped = EqOp(eq.qubit, StateAttr(eq.state.data.complement()))
            # The leading `true` is consumed by the negation, so it is dropped,
            # and the complemented projection takes the place of the original.
            new_args = [*op.args[1:index], flipped.result, *op.args[index + 1 :]]
            rewriter.replace(op, [flipped, XorOp(*new_args)])
            return


class SwapEmptyThenWithElsePattern(RewritePattern):
    """
    Transform qif with empty then branch and non-empty else branch.

    Converts:
      qif condition { } else { ops... }
    Into:
      qif (not condition) { ops... }
    """

    @op_type_rewrite_pattern
    def match_and_rewrite(self, op: QifOp, rewriter: PatternRewriter, /):
        true_block = op.true_region.blocks.first
        if true_block is None or len(true_block.ops) > 0:
            return

        false_block = op.false_region.blocks.first
        if false_block is None or len(false_block.ops) == 0:
            return

        # Create negated condition
        not_op = NotOp(op.condition)

        # Detach the false block and reuse it as the true region
        op.false_region.detach_block(false_block)
        new_qif = QifOp(not_op.result, false_block)

        # Replace the old qif with the new one, inserting not before it
        rewriter.replace(op, new_qif)
        rewriter.insert(not_op, InsertPoint.before(new_qif))


class RemoveEmptyQifElsePattern(RewritePattern):
    """Remove empty else block from qif operations."""

    @op_type_rewrite_pattern
    def match_and_rewrite(self, op: QifOp, rewriter: PatternRewriter, /):
        # Only match if false_region has a block
        false_block = op.false_region.blocks.first
        if false_block is None:
            return

        # Only remove if the false block is empty
        if len(false_block.ops) > 0:
            return

        # Detach the empty false block and notify listeners of the modification
        op.false_region.detach_block(false_block)
        rewriter.notify_op_modified(op)


class RemoveEmptyQifPattern(RewritePattern):
    """Remove qif operations with empty then branch and no else."""

    @op_type_rewrite_pattern
    def match_and_rewrite(self, op: QifOp, rewriter: PatternRewriter, /):
        true_block = op.true_region.blocks.first
        if true_block is None or len(true_block.ops) > 0:
            return

        # Only remove if false_region has no blocks
        if op.false_region.blocks:
            return

        rewriter.erase(op, safe_erase=False)


class RemoveZeroPhaseIfPattern(RewritePattern):
    """
    Remove a guarded phase by a known angle of zero.

    Converts:
      phase_if p, 0pi  =>  (nothing)

    Phasing by zero multiplies by one, so the operation has no effect whatever
    the projection is.
    """

    @op_type_rewrite_pattern
    def match_and_rewrite(self, op: PhaseIfOp, rewriter: PatternRewriter, /):
        angle = ConstantLike.get_constant_value(op.angle)
        if not isinstance(angle, AngleAttr):
            return

        if angle.data != 0.0:
            return

        rewriter.erase(op)


class HoistAndMergePhasePattern(RewritePattern):
    """
    Move a phase operation to the end of the block,
    merging with the last phase if present.
    If there's already a phase at the end, merge with it using angle.add.
    """

    @op_type_rewrite_pattern
    def match_and_rewrite(self, op: PhaseOp, rewriter: PatternRewriter, /):
        from xdsl.traits import IsTerminator

        block = op.parent
        if block is None:
            return

        # Find the last non-terminator operation
        last_op = block.last_op
        if last_op is None:
            return
        if last_op.has_trait(IsTerminator):
            last_op = last_op.prev_op
        if last_op is None:
            return

        if isinstance(last_op, PhaseOp) and last_op != op:
            # Merge with the phase at the end
            add_op = AddAngleOp(last_op.angle, op.angle)
            new_phase = PhaseOp(add_op.out)
            rewriter.replace(last_op, [new_phase, add_op], [], safe_erase=False)
            rewriter.erase(op, safe_erase=False)
        elif last_op != op:
            # No phase at the end, just move there
            op.detach()
            rewriter.insert(op, InsertPoint.after(last_op))
