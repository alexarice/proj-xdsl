// RUN: xdsl-opt %s -p canonicalize | filecheck %s

// Test: Remove empty qif with only true region
// CHECK-LABEL: func.func @test_empty_true
// CHECK-NOT: proj.qif
func.func @test_empty_true(%arg0: !proj.projection) {
  proj.qif %arg0 {
  }
  func.return
}

// Test: Remove empty qif with both regions
// CHECK-LABEL: func.func @test_empty_both
// CHECK-NOT: proj.qif
func.func @test_empty_both(%arg0: !proj.projection) {
  proj.qif %arg0 {
  } else {
  }
  func.return
}

// Test: Don't remove qif with ops in true region
// CHECK-LABEL: func.func @test_nonempty_true
// CHECK: proj.qif %arg0 {
func.func @test_nonempty_true(%arg0: !proj.projection, %a: !angle.type) {
  proj.qif %arg0 {
    proj.phase %a
  }
  func.return
}

// Test: Transform qif with empty true and non-empty false to negated condition
// CHECK-LABEL: func.func @test_nonempty_false
// CHECK: %[[NOT:.*]] = proj.not %arg0
// CHECK: proj.qif %[[NOT]] {
func.func @test_nonempty_false(%arg0: !proj.projection, %a: !angle.type) {
  proj.qif %arg0 {
  } else {
    proj.phase %a
  }
  func.return
}

// Test: Transform qif with empty true and non-empty false to negated condition
// CHECK-LABEL: func.func @test_empty_true_nonempty_false
// CHECK: %[[NOT:.*]] = proj.not %arg0
// CHECK: proj.qif %[[NOT]] {
func.func @test_empty_true_nonempty_false(%arg0: !proj.projection, %a: !angle.type) {
  proj.qif %arg0 {
  } else {
    proj.phase %a
  }
  func.return
}

// Test: Don't remove qif with non-empty true but empty false
// CHECK-LABEL: func.func @test_nonempty_true_empty_false
// CHECK: proj.qif %arg0 {
func.func @test_nonempty_true_empty_false(%arg0: !proj.projection, %a: !angle.type) {
  proj.qif %arg0 {
    proj.phase %a
  } else {
  }
  func.return
}

// Test: Fold a double negation away, leaving no negation behind
// CHECK-LABEL: func.func @test_double_not
// CHECK-NEXT: func.return %arg0 : !proj.projection
// CHECK-NEXT: }
func.func @test_double_not(%arg0: !proj.projection) -> !proj.projection {
  %0 = proj.not %arg0
  %1 = proj.not %0
  func.return %1 : !proj.projection
}

// Test: A single negation is not folded away
// CHECK-LABEL: func.func @test_single_not
// CHECK: %[[NOT:.*]] = proj.not %arg0
// CHECK: func.return %[[NOT]] : !proj.projection
func.func @test_single_not(%arg0: !proj.projection) -> !proj.projection {
  %0 = proj.not %arg0
  func.return %0 : !proj.projection
}

// Test: Fold a triple negation down to a single one
// CHECK-LABEL: func.func @test_triple_not
// CHECK: %[[NOT:.*]] = proj.not %arg0
// CHECK: func.return {{.*}} : !proj.projection
func.func @test_triple_not(%arg0: !proj.projection) -> !proj.projection {
  %0 = proj.not %arg0
  %1 = proj.not %0
  %2 = proj.not %1
  func.return %2 : !proj.projection
}
// Test: A single-operand connective folds to its operand
// CHECK-LABEL: func.func @test_single_arg_and
// CHECK-NOT: proj.and
// CHECK: func.return %arg0
func.func @test_single_arg_and(%arg0: !proj.projection) -> !proj.projection {
  %0 = proj.and %arg0
  func.return %0 : !proj.projection
}

// CHECK-LABEL: func.func @test_single_arg_or
// CHECK-NOT: proj.or
// CHECK: func.return %arg0
func.func @test_single_arg_or(%arg0: !proj.projection) -> !proj.projection {
  %0 = proj.or %arg0
  func.return %0 : !proj.projection
}

// CHECK-LABEL: func.func @test_single_arg_xor
// CHECK-NOT: proj.xor
// CHECK: func.return %arg0
func.func @test_single_arg_xor(%arg0: !proj.projection) -> !proj.projection {
  %0 = proj.xor %arg0
  func.return %0 : !proj.projection
}

// Test: A nullary conjunction folds to `true`
// CHECK-LABEL: func.func @test_nullary_and
// CHECK-NOT: proj.and
// CHECK: %[[T:.*]] = proj.constant true
// CHECK: func.return %[[T]]
func.func @test_nullary_and() -> !proj.projection {
  %0 = proj.and
  func.return %0 : !proj.projection
}

// Test: A nullary disjunction folds to `false`
// CHECK-LABEL: func.func @test_nullary_or
// CHECK-NOT: proj.or
// CHECK: %[[F:.*]] = proj.constant false
// CHECK: func.return %[[F]]
func.func @test_nullary_or() -> !proj.projection {
  %0 = proj.or
  func.return %0 : !proj.projection
}

// Test: A nullary exclusive-or folds to `false`
// CHECK-LABEL: func.func @test_nullary_xor
// CHECK-NOT: proj.xor
// CHECK: %[[XF:.*]] = proj.constant false
// CHECK: func.return %[[XF]]
func.func @test_nullary_xor() -> !proj.projection {
  %0 = proj.xor
  func.return %0 : !proj.projection
}

// Test: `from_bool` of a constant folds to a constant projection
// CHECK-LABEL: func.func @test_from_bool_true
// CHECK-NOT: proj.from_bool
// CHECK: %[[BT:.*]] = proj.constant true
// CHECK: func.return %[[BT]]
func.func @test_from_bool_true() -> !proj.projection {
  %c = arith.constant true
  %0 = proj.from_bool %c
  func.return %0 : !proj.projection
}

// CHECK-LABEL: func.func @test_from_bool_false
// CHECK-NOT: proj.from_bool
// CHECK: %[[BF:.*]] = proj.constant false
// CHECK: func.return %[[BF]]
func.func @test_from_bool_false() -> !proj.projection {
  %c = arith.constant false
  %0 = proj.from_bool %c
  func.return %0 : !proj.projection
}

// Test: Merge consecutive phase operations
// CHECK-LABEL: func.func @test_phase_merge
// CHECK: %[[SUM:.*]] = angle.add
// CHECK-NEXT: proj.phase %[[SUM]]
func.func @test_phase_merge(%arg0: !proj.projection, %a1: !angle.type, %a2: !angle.type) {
  proj.qif %arg0 {
    proj.phase %a1
    proj.phase %a2
  }
  func.return
}

// Test: Hoist phase operations to the end (after angle ops, merged first)
// Note: angle.constant ops are eliminated by DCE since they're Pure and unused
// CHECK-LABEL: func.func @test_phase_hoist
// CHECK: %[[SUM:.*]] = angle.add
// CHECK-NEXT: proj.phase %[[SUM]]
func.func @test_phase_hoist(%arg0: !proj.projection, %a1: !angle.type, %a2: !angle.type) {
  proj.qif %arg0 {
    %pi = angle.constant<pi>
    proj.phase %a1
    %pi2 = angle.constant<pi>
    proj.phase %a2
  }
  func.return
}

// Test: Multiple consecutive phases should be merged into one
// CHECK-LABEL: func.func @test_phase_multi_merge
// CHECK: proj.qif %arg0 {
// CHECK: angle.add
// CHECK: proj.phase
// CHECK: func.return
func.func @test_phase_multi_merge(%arg0: !proj.projection, %a1: !angle.type, %a2: !angle.type, %a3: !angle.type, %a4: !angle.type) {
  proj.qif %arg0 {
    proj.phase %a1
    proj.phase %a2
    proj.phase %a3
    proj.phase %a4
  }
  func.return
}

// Test: Phase should end up before the terminator
// CHECK-LABEL: func.func @test_phase_before_terminator
// CHECK: proj.phase
// CHECK: func.return
func.func @test_phase_before_terminator(%arg0: !proj.projection, %a1: !angle.type) {
  proj.qif %arg0 {
    proj.phase %a1
    %pi = angle.constant<pi>
  }
  func.return
}
