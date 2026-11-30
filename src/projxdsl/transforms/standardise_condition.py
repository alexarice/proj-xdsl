"""
Standardise conditions to use only xor, and, and not.

This is a step towards lowering `proj.qif`, which will eventually only support a
small set of condition forms. After this pass, no `proj.or` remains in the IR.

Disjunction is expressed with De Morgan's law:

    lhs || rhs  =>  not(not(lhs) && not(rhs))

This can introduce double negations, which are folded away by `proj.not`'s fold,
as the rewrite runs under a greedy pattern rewriter.
"""

from xdsl.context import Context
from xdsl.dialects.builtin import ModuleOp
from xdsl.passes import ModulePass
from xdsl.pattern_rewriter import (
    GreedyRewritePatternApplier,
    PatternRewriter,
    PatternRewriteWalker,
    RewritePattern,
    op_type_rewrite_pattern,
)
from xdsl.rewriter import InsertPoint

from projxdsl.dialects.proj.ops import AndOp, NotOp, OrOp


class OrPattern(RewritePattern):
    """Rewrite `lhs || rhs` as `not(not(lhs) && not(rhs))`."""

    @op_type_rewrite_pattern
    def match_and_rewrite(self, op: OrOp, rewriter: PatternRewriter, /):
        rewriter.insertion_point = InsertPoint.before(op)

        lhs = rewriter.insert(NotOp(op.lhs)).result
        rhs = rewriter.insert(NotOp(op.rhs)).result

        and_op = rewriter.insert(AndOp(lhs, rhs))
        not_op = rewriter.insert(NotOp(and_op.result))

        rewriter.replace_all_uses_with(op.result, not_op.result, safe_erase=False)
        rewriter.erase(op)


class StandardiseConditionPass(ModulePass):
    """Replace disjunctions with negations and conjunctions."""

    name = "standardise-condition"

    def apply(self, ctx: Context, op: ModuleOp) -> None:
        PatternRewriteWalker(
            GreedyRewritePatternApplier(
                [OrPattern()],
                ctx=ctx,
                folding_enabled=True,
            ),
        ).rewrite_module(op)
