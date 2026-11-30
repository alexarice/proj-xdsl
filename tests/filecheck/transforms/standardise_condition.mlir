// RUN: xdsl-opt %s -p standardise-condition | filecheck %s

// De Morgan: lhs || rhs becomes not(not(lhs) && not(rhs)).
// CHECK-LABEL: proj.unitary @simple
// CHECK-NEXT:    %[[NLHS:.*]] = proj.not %arg0
// CHECK-NEXT:    %[[NRHS:.*]] = proj.not %arg1
// CHECK-NEXT:    %[[AND:.*]] = proj.and %[[NLHS]], %[[NRHS]]
// CHECK-NEXT:    %[[NOT:.*]] = proj.not %[[AND]]
// CHECK-NEXT:    proj.qif %[[NOT]] {
// CHECK-NOT:     proj.or
proj.unitary @simple(%arg0: !proj.projection, %arg1: !proj.projection, %a: !angle.type) {
  %0 = proj.or %arg0, %arg1
  proj.qif %0 {
    proj.phase %a
  }
  proj.return
}

// An operand that is already a negation is folded, leaving the operand itself.
// The unused `proj.not %arg0` left behind is removed by DCE.
// CHECK-LABEL: proj.unitary @pre_negated
// CHECK:         %[[NRHS:.*]] = proj.not %arg1
// CHECK-NEXT:    %[[AND:.*]] = proj.and %arg0, %[[NRHS]]
// CHECK-NEXT:    %[[NOT:.*]] = proj.not %[[AND]]
// CHECK-NEXT:    proj.qif %[[NOT]] {
// CHECK-NOT:     proj.or
proj.unitary @pre_negated(%arg0: !proj.projection, %arg1: !proj.projection, %a: !angle.type) {
  %0 = proj.not %arg0
  %1 = proj.or %0, %arg1
  proj.qif %1 {
    proj.phase %a
  }
  proj.return
}

// A negation above the disjunction is folded with the one introduced by the
// rewrite, so the condition is the plain conjunction of negations.
// CHECK-LABEL: proj.unitary @neg_above
// CHECK-NEXT:    %[[NLHS:.*]] = proj.not %arg0
// CHECK-NEXT:    %[[NRHS:.*]] = proj.not %arg1
// CHECK-NEXT:    %[[AND:.*]] = proj.and %[[NLHS]], %[[NRHS]]
// CHECK:         proj.qif %[[AND]] {
// CHECK-NOT:     proj.or
proj.unitary @neg_above(%arg0: !proj.projection, %arg1: !proj.projection, %a: !angle.type) {
  %0 = proj.or %arg0, %arg1
  %1 = proj.not %0
  proj.qif %1 {
    proj.phase %a
  }
  proj.return
}

// A disjunction nested below another boolean operation is rewritten too.
// CHECK-LABEL: proj.unitary @nested_under_and
// CHECK-NOT:     proj.or
// CHECK:         proj.qif
proj.unitary @nested_under_and(%arg0: !proj.projection, %arg1: !proj.projection, %arg2: !proj.projection, %a: !angle.type) {
  %0 = proj.or %arg0, %arg1
  %1 = proj.and %0, %arg2
  proj.qif %1 {
    proj.phase %a
  }
  proj.return
}

// CHECK-LABEL: proj.unitary @nested_under_xor
// CHECK-NOT:     proj.or
// CHECK:         proj.qif
proj.unitary @nested_under_xor(%arg0: !proj.projection, %arg1: !proj.projection, %arg2: !proj.projection, %a: !angle.type) {
  %0 = proj.or %arg0, %arg1
  %1 = proj.xor %0, %arg2
  proj.qif %1 {
    proj.phase %a
  }
  proj.return
}

// A chained disjunction is rewritten into a tree of conjunctions.
// CHECK-LABEL: proj.unitary @chained
// CHECK-NOT:     proj.or
// CHECK:         proj.qif
proj.unitary @chained(%arg0: !proj.projection, %arg1: !proj.projection, %arg2: !proj.projection, %a: !angle.type) {
  %0 = proj.or %arg0, %arg1
  %1 = proj.or %0, %arg2
  proj.qif %1 {
    proj.phase %a
  }
  proj.return
}

// Disjunctions are rewritten even where they do not feed a qif condition.
// CHECK-LABEL: proj.mixed @measured
// CHECK-NOT:     proj.or
// CHECK:         proj.measure
proj.mixed @measured(%arg0: !proj.projection, %arg1: !proj.projection) {
  %0 = proj.or %arg0, %arg1
  %1 = proj.measure %0
  proj.return
}

// CHECK-LABEL: proj.pure @returned
// CHECK-NOT:     proj.or
// CHECK:         proj.return
proj.pure @returned(%arg0: !proj.projection, %arg1: !proj.projection) -> !proj.projection {
  %0 = proj.or %arg0, %arg1
  proj.return %0 : !proj.projection
}
