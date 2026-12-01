from xdsl.context import Context
from xdsl.dialects.builtin import ModuleOp
from xdsl.ir import Operation, SSAValue
from xdsl.passes import ModulePass
from xdsl.pattern_rewriter import (
    GreedyRewritePatternApplier,
    PatternRewriter,
    PatternRewriteWalker,
    RewritePattern,
    op_type_rewrite_pattern,
)
from xdsl_quantum.dialects.angle.attrs import AngleAttr
from xdsl_quantum.dialects.angle.ops import ConstantAngleOp

from projxdsl.dialects.proj.attrs import StateAttr
from projxdsl.dialects.proj.ops import (
    AllocOp,
    AndOp,
    EqOp,
    MeasureOp,
    PhaseIfOp,
    XorOp,
)


class LowerCompoundMeasurementPattern(RewritePattern):
    """
    Rewrite a measurement of a compound projection using the Hadamard test.
    This introduces an ancilla, does a projection controlled X onto the ancilla,
    and measures this ancilla.
    """

    @op_type_rewrite_pattern
    def match_and_rewrite(self, op: MeasureOp, rewriter: PatternRewriter, /):
        # A projection onto a single qubit state is atomic: there is nothing to
        # lower. This also stops the rewrite looping, since the measurement it
        # produces is itself onto an `proj.eq`.
        if isinstance(op.projection.owner, EqOp):
            return

        alloc = AllocOp(StateAttr.ZERO())
        ancilla = alloc.result
        to_add: list[Operation] = [alloc]
        pi = ConstantAngleOp(AngleAttr(1.0))
        to_add.append(pi)
        if isinstance(op.projection.owner, XorOp):
            terms: list[SSAValue] = list(op.projection.owner.args)
        else:
            terms = [op.projection]

        # One projection of the ancilla is shared by every term, so the terms
        # only differ in the projection they are conjoined with.
        ancilla_is_minus = EqOp(ancilla, StateAttr.MINUS())
        to_add.append(ancilla_is_minus)

        for term in terms:
            joint = AndOp(ancilla_is_minus.result, term)
            to_add += [joint, PhaseIfOp(joint.result, pi.out)]

        # The ancilla is left in `|0>` when the projection does not hold and
        # flipped to `|1>` when it does, so measuring it in the computational
        # basis gives the same distribution as measuring the projection.
        ancilla_is_one = EqOp(ancilla, StateAttr.ONE())
        new_measure = MeasureOp(ancilla_is_one.result)
        to_add += [ancilla_is_one, new_measure]

        # The new measurement provides the result of the old one, so its uses
        # keep working.
        rewriter.replace(op, to_add, [new_measure.result])


class LowerCompoundMeasurementPass(ModulePass):
    """
    Lower a measurement on a compound projection using the Hadamard test.

    Converts:
      %m = proj.measure P

    Into:
      %a = proj.alloc<zero>
      proj.phase_if (and (a == |->), P), pi
      %m = proj.measure (a == |1>)

    A projection onto a single qubit state needs no ancilla and is left alone.
    """

    name = "lower-compound-measurement"

    def apply(self, ctx: Context, op: ModuleOp) -> None:
        PatternRewriteWalker(
            GreedyRewritePatternApplier(
                [LowerCompoundMeasurementPattern()],
                ctx=ctx,
            ),
        ).rewrite_module(op)
