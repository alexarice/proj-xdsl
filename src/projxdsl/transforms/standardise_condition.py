"""
Standardise conditions to use only xor and and.

This is a step towards lowering `proj.qif`, which will eventually only support a
small set of condition forms. After this pass, only `proj.xor`, `proj.and` and
constants remain: no `proj.or` or `proj.not` is left in the IR.

Disjunction is expressed with De Morgan's law:

    lhs || rhs  =>  not(not(lhs) && not(rhs))

Negations are then written as exclusive-or with true, since `not(x)` is exactly
`true xor x`:

    lhs || rhs  =>  true xor ((true xor lhs) && (true xor rhs))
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
from xdsl.traits import ConstantLike

from projxdsl.dialects.proj.ops import (
    AndOp,
    ConstantOp,
    NotOp,
    OrOp,
    XorOp,
)


class NotPattern(RewritePattern):
    """
    Rewrite a negation as an exclusive-or with true.

    Converts:
      not(a)  =>  true xor a

    Keeping negations as exclusive-ors means a condition needs only
    exclusive-ors and conjunctions.
    """

    @op_type_rewrite_pattern
    def match_and_rewrite(self, op: NotOp, rewriter: PatternRewriter, /):
        # Skip negations of a constant, which fold to a constant directly.
        if ConstantLike.get_constant_value(op.input) is not None:
            return

        true = ConstantOp(True)
        rewriter.replace(op, [true, XorOp(true.result, op.input)])


class OrPattern(RewritePattern):
    """
    Rewrite `a || b || ...` using negation-free De Morgan's law.

    Converts:
      a || b  =>  true xor ((true xor a) && (true xor b))

    Every negation becomes an exclusive-or with true, so the result only needs
    exclusive-ors and conjunctions.
    """

    @op_type_rewrite_pattern
    def match_and_rewrite(self, op: OrOp, rewriter: PatternRewriter, /):
        rewriter.insertion_point = InsertPoint.before(op)

        true = rewriter.insert(ConstantOp(True)).result
        negated = [
            rewriter.insert(XorOp(true, operand)).result for operand in op.operands
        ]

        and_op = rewriter.insert(AndOp(*negated))

        rewriter.replace(op, [ConstantOp(True), XorOp(true, and_op.result)])


class StandardiseConditionPass(ModulePass):
    """Replace disjunctions with negations and conjunctions."""

    name = "standardise-condition"

    def apply(self, ctx: Context, op: ModuleOp) -> None:
        PatternRewriteWalker(
            GreedyRewritePatternApplier(
                [NotPattern(), OrPattern()],
                ctx=ctx,
                folding_enabled=True,
            ),
        ).rewrite_module(op)
