"""
Simplify qif statements by splitting and hoisting classical operations.
"""

from xdsl.context import Context
from xdsl.dialects.builtin import ModuleOp
from xdsl.ir import Block, Operation, Region
from xdsl.passes import ModulePass
from xdsl.pattern_rewriter import (
    GreedyRewritePatternApplier,
    PatternRewriter,
    PatternRewriteWalker,
    RewritePattern,
    op_type_rewrite_pattern,
)
from xdsl.rewriter import InsertPoint
from xdsl.traits import is_side_effect_free

from projxdsl.dialects.proj.ops import AndOp, NotOp, PhaseIfOp, PhaseOp, QifOp


def has_only_quantum_ops(region: Region) -> bool:
    """Check if a single-block region contains only quantum operations."""
    block = region.blocks.first
    assert block is not None
    for op in block.ops:
        if not isinstance(op, PhaseOp | PhaseIfOp | QifOp):
            return False
    return True


def can_hoist(op: Operation, region: Region) -> bool:
    """Check if an operation can be hoisted out of a qif region."""
    if isinstance(op, PhaseOp | PhaseIfOp | QifOp):
        return False

    if not is_side_effect_free(op):
        return False

    for operand in op.operands:
        defining_op = operand.owner
        if isinstance(defining_op, Operation) and region.is_ancestor(defining_op):
            return False
    return True


class SplitQifElsePattern(RewritePattern):
    """Split a qif with an else region into two separate qifs."""

    @op_type_rewrite_pattern
    def match_and_rewrite(self, op: QifOp, rewriter: PatternRewriter, /):
        if not op.false_region.blocks:
            return

        insert_point = InsertPoint.before(op)

        true_block = op.true_region.blocks.first
        false_block = op.false_region.blocks.first
        assert true_block is not None
        assert false_block is not None

        op.true_region.detach_block(true_block)
        op.false_region.detach_block(false_block)

        first_qif = QifOp(op.condition, true_block)
        rewriter.insert(first_qif, insert_point)

        not_op = NotOp(op.condition)
        rewriter.insert(not_op, insert_point)

        second_qif = QifOp(not_op.result, false_block)
        rewriter.insert(second_qif, insert_point)

        rewriter.erase(op, safe_erase=False)


class SplitQifNoElsePattern(RewritePattern):
    """Split a qif with multiple quantum ops into single-op qifs."""

    @op_type_rewrite_pattern
    def match_and_rewrite(self, op: QifOp, rewriter: PatternRewriter, /):
        if op.false_region.blocks:
            return

        if not has_only_quantum_ops(op.true_region):
            return

        block = op.true_region.blocks.first
        assert block is not None

        if len(block.ops) <= 1:
            return

        insert_point = InsertPoint.before(op)

        while len(block.ops) > 1:
            op_to_split = block.ops.first
            assert op_to_split is not None

            op_to_split.detach()

            new_block = Block([op_to_split])
            new_qif = QifOp(op.condition, new_block)
            rewriter.insert(new_qif, insert_point)


class HoistClassicalPattern(RewritePattern):
    """Hoist classical operations out of qif regions."""

    @op_type_rewrite_pattern
    def match_and_rewrite(self, op: Operation, rewriter: PatternRewriter, /):
        parent_block = op.parent
        if parent_block is None:
            return

        parent_region = parent_block.parent
        if parent_region is None:
            return

        qif_op = parent_region.parent
        if not isinstance(qif_op, QifOp):
            return

        if not can_hoist(op, parent_region):
            return

        op.detach()
        insert_point = InsertPoint.before(qif_op)
        rewriter.insert(op, insert_point)


class MergeNestedQifPattern(RewritePattern):
    """Merge a qif of a qif into a single qif with conditions joined by AndOp."""

    @op_type_rewrite_pattern
    def match_and_rewrite(self, op: QifOp, rewriter: PatternRewriter, /):
        if op.false_region.blocks:
            return

        block = op.true_region.blocks.first
        assert block is not None

        if len(block.ops) != 1:
            return

        inner_qif = block.ops.first
        if not isinstance(inner_qif, QifOp):
            return

        if inner_qif.false_region.blocks:
            return

        inner_block = inner_qif.true_region.blocks.first
        assert inner_block is not None

        inner_qif.true_region.detach_block(inner_block)

        and_op = rewriter.insert(AndOp(op.condition, inner_qif.condition))

        merged_qif = QifOp(and_op.result, inner_block)
        rewriter.replace(op, merged_qif)


class LowerQifToPhaseIfPattern(RewritePattern):
    """
    Replace a qif whose body is a single phase with a `proj.phase_if`.

    Converts:
      qif p { phase theta }        =>  phase_if p, theta
      qif p { phase_if q, theta }  =>  phase_if (and p q), theta

    A guarded phase acts only where its guard holds, so a qif around a
    `phase_if` joins the two conditions with a conjunction. The result is a
    flat operation, which later passes can match without walking into a
    region.
    """

    @op_type_rewrite_pattern
    def match_and_rewrite(self, op: QifOp, rewriter: PatternRewriter, /):
        if op.false_region.blocks:
            return

        block = op.true_region.blocks.first
        assert block is not None

        if len(block.ops) != 1:
            return

        body = block.ops.first
        assert body is not None

        match body:
            case PhaseOp(angle=angle):
                rewriter.replace(op, [PhaseIfOp(op.condition, angle)])
            case PhaseIfOp(condition=condition, angle=angle):
                and_op = AndOp(op.condition, condition)
                rewriter.replace(op, [and_op, PhaseIfOp(and_op.result, angle)])
            case _:
                # Any other body is not a phase, so the qif stays.
                return


class SimplifyQifPass(ModulePass):
    """
    Simplify qif statements by splitting and hoisting,
    then flatten them to phase_if ops.
    """

    name = "simplify-qif"

    def apply(self, ctx: Context, op: ModuleOp) -> None:
        PatternRewriteWalker(
            GreedyRewritePatternApplier(
                [
                    SplitQifElsePattern(),
                    SplitQifNoElsePattern(),
                    HoistClassicalPattern(),
                    MergeNestedQifPattern(),
                    LowerQifToPhaseIfPattern(),
                ]
            ),
            apply_recursively=True,
        ).rewrite_module(op)
