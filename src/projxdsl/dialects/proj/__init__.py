"""Projection dialect package."""

from xdsl.dialect_interfaces.constant_materialization import (
    ConstantMaterializationInterface,
)
from xdsl.dialects.builtin import BoolAttr
from xdsl.ir import Attribute, Dialect, Operation
from xdsl.utils.hints import isa

from .attrs import StateAttr
from .ops import (
    AllocOp,
    AndOp,
    CallOp,
    ConstantOp,
    EqOp,
    FromBoolOp,
    MeasureOp,
    MixedOp,
    NotOp,
    OrOp,
    PhaseIfOp,
    PhaseOp,
    PureOp,
    QifOp,
    ReturnOp,
    UnitaryOp,
    XorOp,
)
from .ops import FuncOpBase as FuncOpBase
from .types import ProjectionType, QubitType


class ProjConstantMaterializationInterface(ConstantMaterializationInterface):
    """Materialise constant projections from boolean attributes."""

    def materialize_constant(
        self, value: Attribute, type: Attribute
    ) -> Operation | None:
        if type != ProjectionType():
            return None
        if not isa(value, BoolAttr):
            return None
        return ConstantOp(value)


Proj = Dialect(
    "proj",
    [
        AllocOp,
        ConstantOp,
        NotOp,
        AndOp,
        OrOp,
        XorOp,
        FromBoolOp,
        EqOp,
        MeasureOp,
        PhaseIfOp,
        PhaseOp,
        QifOp,
        ReturnOp,
        CallOp,
        PureOp,
        UnitaryOp,
        MixedOp,
    ],
    [
        StateAttr,
        ProjectionType,
        QubitType,
    ],
    [ProjConstantMaterializationInterface()],
)
