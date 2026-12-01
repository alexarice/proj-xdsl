from xdsl.context import Context
from xdsl.dialects.builtin import ModuleOp
from xdsl.passes import ModulePass
from xdsl.transforms.canonicalize import CanonicalizePass
from xdsl.transforms.common_subexpression_elimination import (
    CommonSubexpressionElimination,
)
from xdsl.transforms.dead_code_elimination import DeadCodeElimination

from projxdsl.transforms.func_inline import FuncInlinePass
from projxdsl.transforms.legalise_xor_and import LegaliseXorAndPass
from projxdsl.transforms.lower_compound_measurement import (
    LowerCompoundMeasurementPass,
)
from projxdsl.transforms.lower_phase_if_xor import LowerPhaseIfXorPass
from projxdsl.transforms.simplify_qif import SimplifyQifPass


class ProjPipelinePass(ModulePass):
    """
    Run the projection lowering passes in the order they depend on each other.

    The order matters:

    - inlining removes the calls that would otherwise hide their bodies from
      the later passes;
    - simplifying `proj.qif` splits and hoists, so the passes that rewrite
      conditions see one condition per `proj.qif`, and then replaces the qifs
      whose body is a single phase with `proj.phase_if`;
    - legalising leaves only exclusive-ors and conjunctions in a condition;
    - canonicalizing folds the exclusive-ors of constants that legalising
      leaves behind;
    - lowering compound measurements replaces a measurement of a compound
      projection with a Hadamard test on an ancilla. It runs before the
      exclusive-ors are lowered, so the projection it measures still has the
      shape the legalising and canonicalizing passes leave behind;
    - lowering then replaces exclusive-ors in guarded phases with an ancilla,
      which needs conditions of the shape the legalising pass produces;
    - eliminating dead code removes the conditions that lowering replaced but
      does not delete;
    - eliminating common subexpressions shares the repeated conditions that
      lowering builds once per controlled gate.
    """

    name = "proj-pipeline"

    def apply(self, ctx: Context, op: ModuleOp) -> None:
        FuncInlinePass().apply(ctx, op)
        SimplifyQifPass().apply(ctx, op)
        LegaliseXorAndPass().apply(ctx, op)
        CanonicalizePass().apply(ctx, op)
        LowerCompoundMeasurementPass().apply(ctx, op)
        LowerPhaseIfXorPass().apply(ctx, op)
        DeadCodeElimination().apply(ctx, op)
        CommonSubexpressionElimination().apply(ctx, op)
