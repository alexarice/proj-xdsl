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
from xdsl_quantum.dialects.angle.attrs import AngleAttr
from xdsl_quantum.dialects.angle.ops import ConstantAngleOp

from projxdsl.dialects.proj.attrs import StateAttr
from projxdsl.dialects.proj.ops import (
    AllocOp,
    AndOp,
    EqOp,
    MeasureOp,
    PhaseOp,
    QifOp,
    XorOp,
)


class LowerCompoundMeasurementPattern(RewritePattern):
    """
    Rewrite a measurement of a compound projection into a Hadamard test.

    Converts:
      %m = proj.measure (and p, q)

    Into:
      %a = proj.alloc<zero>
      %cond = proj.and (a == |->), (and p, q)
      proj.qif %cond { proj.phase pi }
      %m = proj.measure (a == |1>)

    Conditioning on the ancilla in the minus state makes the phase an X gate on
    it, so a projection that holds flips the ancilla from `|0>` to `|1>`. The
    measurement in the computational basis is then the indicator for the
    projection.

    The measurement is replaced, so the result keeps its uses: the same value
    `%m` comes from the ancilla rather than from the projection.
    """

    @op_type_rewrite_pattern
    def match_and_rewrite(self, op: MeasureOp, rewriter: PatternRewriter, /):
        # A projection onto a single qubit state is atomic: there is nothing to
        # lower. This also stops the rewrite looping, since the measurement it
        # produces is itself onto an `proj.eq`.
        if isinstance(op.projection.owner, EqOp):
            return

        # The test is one straight line of ops, so it is built as the list that
        # replaces the measurement: `proj.alloc` needs no insertion point until
        # the list is placed.
        alloc = AllocOp(StateAttr.ZERO())
        ancilla = alloc.result
        ops: list[Operation] = [alloc]

        # Phase the ancilla once per term of the projection. An exclusive-or of
        # terms is split into one controlled gate per term rather than being
        # computed onto a second ancilla: a phase of pi controlled on
        # `(a == |->) and t` is the X gate on `a` whenever `t` holds, and
        # phasing by -1 for each term in turn multiplies those factors, which
        # is the exclusive-or of them. The same trick is used when lowering an
        # exclusive-or in a condition, but doing it here keeps the number of
        # ancillas at one.
        pi = ConstantAngleOp(AngleAttr(1.0))
        ops.append(pi)
        if isinstance(op.projection.owner, XorOp):
            terms: list[SSAValue] = list(op.projection.owner.args)
        else:
            terms = [op.projection]

        # One projection of the ancilla is shared by every term, so the terms
        # only differ in the projection they are conjoined with.
        ancilla_is_minus = EqOp(ancilla, StateAttr.MINUS())
        ops.append(ancilla_is_minus)

        for term in terms:
            joint = AndOp(ancilla_is_minus.result, term)
            ops += [joint, QifOp(joint.result, Block([PhaseOp(pi.out)]))]

        # The ancilla is left in `|0>` when the projection does not hold and
        # flipped to `|1>` when it does, so measuring it in the computational
        # basis gives the same distribution as measuring the projection.
        ancilla_is_one = EqOp(ancilla, StateAttr.ONE())
        new_measure = MeasureOp(ancilla_is_one.result)
        ops += [ancilla_is_one, new_measure]

        # The new measurement provides the result of the old one, so its uses
        # keep working.
        rewriter.replace(op, ops, [new_measure.result])


class LowerCompoundMeasurementPass(ModulePass):
    """
    Lower a measurement on a compound projection using the Hadamard test.

    Converts:
      %m = proj.measure P

    Into:
      %a = proj.alloc<zero>
      %cond = proj.and (a == |->), P
      proj.qif %cond { proj.phase pi }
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
