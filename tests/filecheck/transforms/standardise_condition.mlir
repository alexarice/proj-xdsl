// RUN: xdsl-opt %s -p standardise-condition | filecheck %s

// De Morgan: lhs || rhs becomes true xor ((true xor lhs) && (true xor rhs)).
// CHECK-LABEL: proj.unitary @simple
// CHECK-NEXT:    %[[T:.*]] = proj.constant true
// CHECK-NEXT:    %[[NLHS:.*]] = proj.xor %[[T]], %arg0
// CHECK-NEXT:    %[[NRHS:.*]] = proj.xor %[[T]], %arg1
// CHECK-NEXT:    %[[AND:.*]] = proj.and %[[NLHS]], %[[NRHS]]
// CHECK-NEXT:    %[[NOT:.*]] = proj.xor %[[T]], %[[AND]]
// CHECK-NEXT:    proj.qif %[[NOT]] {
// CHECK-NOT:     proj.or
// CHECK-NOT:     proj.not
proj.unitary @simple(%arg0: !proj.projection, %arg1: !proj.projection, %a: !angle.type) {
  %0 = proj.or %arg0, %arg1
  proj.qif %0 {
    proj.phase %a
  }
  proj.return
}

// An operand that is already a negation becomes an exclusive-or with true.
// CHECK-LABEL: proj.unitary @pre_negated
// CHECK:         %[[T0:.*]] = proj.constant true
// CHECK-NEXT:    %[[NOTED:.*]] = proj.xor %[[T0]], %arg0
// CHECK-NEXT:    %[[T:.*]] = proj.constant true
// CHECK-NEXT:    %[[NLHS:.*]] = proj.xor %[[T]], %[[NOTED]]
// CHECK-NEXT:    %[[NRHS:.*]] = proj.xor %[[T]], %arg1
// CHECK-NEXT:    %[[AND:.*]] = proj.and %[[NLHS]], %[[NRHS]]
// CHECK-NEXT:    %[[NOT:.*]] = proj.xor %[[T]], %[[AND]]
// CHECK-NEXT:    proj.qif %[[NOT]] {
// CHECK-NOT:     proj.or
// CHECK-NOT:     proj.not
proj.unitary @pre_negated(%arg0: !proj.projection, %arg1: !proj.projection, %a: !angle.type) {
  %0 = proj.not %arg0
  %1 = proj.or %0, %arg1
  proj.qif %1 {
    proj.phase %a
  }
  proj.return
}

// A negation above the disjunction becomes an exclusive-or with true.
// CHECK-LABEL: proj.unitary @neg_above
// CHECK:         %[[T:.*]] = proj.constant true
// CHECK:         %[[NLHS:.*]] = proj.xor %[[T]], %arg0
// CHECK-NEXT:    %[[NRHS:.*]] = proj.xor %[[T]], %arg1
// CHECK-NEXT:    %[[AND:.*]] = proj.and %[[NLHS]], %[[NRHS]]
// CHECK:         proj.qif
// CHECK-NOT:     proj.or
proj.unitary @neg_above(%arg0: !proj.projection, %arg1: !proj.projection, %a: !angle.type) {
  %0 = proj.or %arg0, %arg1
  %1 = proj.not %0
  proj.qif %1 {
    proj.phase %a
  }
  proj.return
}

// A negated projection becomes an exclusive-or with true
// CHECK-LABEL: proj.unitary @not_eq
// CHECK-NOT:     proj.not
// CHECK:         %[[NT:.*]] = proj.constant true
// CHECK-NEXT:    %[[NE:.*]] = proj.xor %[[NT]], %e
// CHECK:         proj.qif %[[NE]] {
proj.unitary @not_eq(%arg0: !proj.qubit, %a: !angle.type) {
  %e = proj.eq %arg0 : !proj.qubit, #proj.state<zero>
  %n = proj.not %e
  proj.qif %n {
    proj.phase %a
  }
  proj.return
}

// A bare negation becomes an exclusive-or with true
// CHECK-LABEL: proj.unitary @bare_not
// CHECK-NOT:     proj.not
// CHECK:         %[[T:.*]] = proj.constant true
// CHECK-NEXT:    %[[X:.*]] = proj.xor %[[T]], %arg0
// CHECK:         proj.qif %[[X]] {
proj.unitary @bare_not(%arg0: !proj.projection, %a: !angle.type) {
  %0 = proj.not %arg0
  proj.qif %0 {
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
