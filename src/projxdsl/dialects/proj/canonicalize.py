"""Projection dialect canonicalization patterns."""

from xdsl.ir import SSAValue
from xdsl.pattern_rewriter import (
    PatternRewriter,
    RewritePattern,
    op_type_rewrite_pattern,
)
from xdsl.rewriter import InsertPoint
from xdsl.traits import ConstantLike
from xdsl_quantum.dialects.angle.ops import AddAngleOp

from projxdsl.dialects.proj.ops import (
    NotOp,
    PhaseOp,
    QifOp,
    VariadicLogicOp,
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


class SimplifyConstantsPattern(RewritePattern):
    """
    Fold the constant operands of a connective away.

    Converts:
      and(constant<true>, a)        =>  a
      and(constant<false>, a)       =>  constant<false>
      or(constant<false>, a)        =>  a
      or(constant<true>, a)         =>  constant<true>
      xor(constant<false>, a)       =>  a
      xor(constant<true>, a)        =>  not a

    Each connective knows how to combine its constant operands with the rest,
    so the pattern only has to split them apart.
    """

    @op_type_rewrite_pattern
    def match_and_rewrite(self, op: VariadicLogicOp, rewriter: PatternRewriter, /):
        constants: list[bool] = []
        operands: list[SSAValue] = []

        for arg in op.args:
            constant = ConstantLike.get_constant_value(arg)
            if constant is None:
                operands.append(arg)
            else:
                constants.append(bool(constant))

        if not constants:
            return

        rewriter.replace(op, type(op).simplify_constants(constants, operands))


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
