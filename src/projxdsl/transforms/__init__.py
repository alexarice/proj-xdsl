from collections.abc import Callable

from xdsl.passes import ModulePass


def get_all_passes() -> dict[str, Callable[[], type[ModulePass]]]:
    """Return the list of all available passes."""

    def get_func_inline():
        from projxdsl.transforms.func_inline import FuncInlinePass

        return FuncInlinePass

    def get_simplify_qif():
        from projxdsl.transforms.simplify_qif import SimplifyQifPass

        return SimplifyQifPass

    def get_legalise_xor_and():
        from projxdsl.transforms.legalise_xor_and import (
            LegaliseXorAndPass,
        )

        return LegaliseXorAndPass

    def get_lower_phase_if_xor():
        from projxdsl.transforms.lower_phase_if_xor import LowerPhaseIfXorPass

        return LowerPhaseIfXorPass

    def get_lower_compound_measurement():
        from projxdsl.transforms.lower_compound_measurement import (
            LowerCompoundMeasurementPass,
        )

        return LowerCompoundMeasurementPass

    def get_proj_pipeline():
        from projxdsl.transforms.pipeline import ProjPipelinePass

        return ProjPipelinePass

    return {
        "func-inline": get_func_inline,
        "simplify-qif": get_simplify_qif,
        "legalise-xor-and": get_legalise_xor_and,
        "lower-phase-if-xor": get_lower_phase_if_xor,
        "lower-compound-measurement": get_lower_compound_measurement,
        "proj-pipeline": get_proj_pipeline,
    }
