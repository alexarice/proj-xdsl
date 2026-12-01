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

// Test: A connective operand that is the same connective is flattened in
// CHECK-LABEL: func.func @test_merge_nested_and
// CHECK-NEXT: %[[F:.*]] = proj.and %arg0, %arg1, %arg2, %arg3
// CHECK-NEXT: func.return %[[F]]
func.func @test_merge_nested_and(%arg0: !proj.projection, %arg1: !proj.projection, %arg2: !proj.projection, %arg3: !proj.projection) -> !proj.projection {
  %0 = proj.and %arg1, %arg2
  %1 = proj.and %arg0, %0
  %2 = proj.and %1, %arg3
  func.return %2 : !proj.projection
}

// CHECK-LABEL: func.func @test_merge_nested_or
// CHECK-NEXT: %[[FO:.*]] = proj.or %arg0, %arg1, %arg2
// CHECK-NEXT: func.return %[[FO]]
func.func @test_merge_nested_or(%arg0: !proj.projection, %arg1: !proj.projection, %arg2: !proj.projection) -> !proj.projection {
  %0 = proj.or %arg1, %arg2
  %1 = proj.or %arg0, %0
  func.return %1 : !proj.projection
}

// Test: Different connectives are not merged with each other
// CHECK-LABEL: func.func @test_no_merge_mixed
// CHECK: %[[OR:.*]] = proj.or %arg0, %arg1
// CHECK: %[[AND:.*]] = proj.and %arg0, %[[OR]]
// CHECK: func.return %[[AND]]
func.func @test_no_merge_mixed(%arg0: !proj.projection, %arg1: !proj.projection) -> !proj.projection {
  %0 = proj.or %arg0, %arg1
  %1 = proj.and %arg0, %0
  func.return %1 : !proj.projection
}

// Test: A constant identity operand is dropped
// CHECK-LABEL: func.func @test_and_true
// CHECK-NOT: proj.and
// CHECK: func.return %arg0
func.func @test_and_true(%arg0: !proj.projection) -> !proj.projection {
  %c = proj.constant true
  %0 = proj.and %c, %arg0
  func.return %0 : !proj.projection
}

// CHECK-LABEL: func.func @test_or_false
// CHECK-NOT: proj.or
// CHECK: func.return %arg0
func.func @test_or_false(%arg0: !proj.projection) -> !proj.projection {
  %c = proj.constant false
  %0 = proj.or %c, %arg0
  func.return %0 : !proj.projection
}

// CHECK-LABEL: func.func @test_xor_false
// CHECK-NOT: proj.xor
// CHECK: func.return %arg0
func.func @test_xor_false(%arg0: !proj.projection) -> !proj.projection {
  %c = proj.constant false
  %0 = proj.xor %c, %arg0
  func.return %0 : !proj.projection
}

// Test: An absorbing constant decides the whole connective
// CHECK-LABEL: func.func @test_and_false
// CHECK-NOT: proj.and
// CHECK: %[[F:.*]] = proj.constant false
// CHECK: func.return %[[F]]
func.func @test_and_false(%arg0: !proj.projection) -> !proj.projection {
  %c = proj.constant false
  %0 = proj.and %c, %arg0
  func.return %0 : !proj.projection
}

// CHECK-LABEL: func.func @test_or_true
// CHECK-NOT: proj.or
// CHECK: %[[T:.*]] = proj.constant true
// CHECK: func.return %[[T]]
func.func @test_or_true(%arg0: !proj.projection) -> !proj.projection {
  %c = proj.constant true
  %0 = proj.or %c, %arg0
  func.return %0 : !proj.projection
}

// Test: A true constant inverts an exclusive-or, staying an exclusive-or
// CHECK-LABEL: func.func @test_xor_true
// CHECK-NOT: proj.not
// CHECK: %[[T:.*]] = proj.constant true
// CHECK-NEXT: %[[X:.*]] = proj.xor %[[T]], %arg0
// CHECK: func.return %[[X]]
func.func @test_xor_true(%arg0: !proj.projection) -> !proj.projection {
  %c = proj.constant true
  %0 = proj.xor %c, %arg0
  func.return %0 : !proj.projection
}

// CHECK-LABEL: func.func @test_xor_true_multi
// CHECK-NOT: proj.not
// CHECK: %[[T:.*]] = proj.constant true
// CHECK-NEXT: %[[X:.*]] = proj.xor %[[T]], %arg0, %arg1
// CHECK: func.return %[[X]]
func.func @test_xor_true_multi(%arg0: !proj.projection, %arg1: !proj.projection) -> !proj.projection {
  %c = proj.constant true
  %0 = proj.xor %c, %arg0, %arg1
  func.return %0 : !proj.projection
}

// Test: Several constant operands are combined before simplifying
// CHECK-LABEL: func.func @test_constants_combined
// CHECK-NOT: proj.and
// CHECK: func.return %arg0
func.func @test_constants_combined(%arg0: !proj.projection) -> !proj.projection {
  %t1 = proj.constant true
  %t2 = proj.constant true
  %0 = proj.and %arg0, %t1, %t2
  func.return %0 : !proj.projection
}

// CHECK-LABEL: func.func @test_constants_combined_absorb
// CHECK-NOT: proj.and
// CHECK: %[[CF:.*]] = proj.constant false
// CHECK: func.return %[[CF]]
func.func @test_constants_combined_absorb(%arg0: !proj.projection) -> !proj.projection {
  %t = proj.constant true
  %f = proj.constant false
  %0 = proj.and %arg0, %t, %f
  func.return %0 : !proj.projection
}

// The parity of `true, false, true` is false, so it acts as the identity.
// CHECK-LABEL: func.func @test_constants_combined_xor
// CHECK-NOT: proj.constant
// CHECK-NOT: proj.xor
// CHECK: func.return %arg0
func.func @test_constants_combined_xor(%arg0: !proj.projection) -> !proj.projection {
  %t1 = proj.constant true
  %f = proj.constant false
  %t2 = proj.constant true
  %0 = proj.xor %arg0, %t1, %f, %t2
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

// Test: A negation of a projection folds into the complementary state
// CHECK-LABEL: func.func @test_not_eq
// CHECK-NOT: proj.not
// CHECK: %[[E:.*]] = proj.eq %arg0 : !proj.qubit, #proj.state<one>
// CHECK: func.return %[[E]]
func.func @test_not_eq(%arg0: !proj.qubit) -> !proj.projection {
  %e = proj.eq %arg0 : !proj.qubit, #proj.state<zero>
  %n = proj.not %e
  func.return %n : !proj.projection
}

// CHECK-LABEL: func.func @test_not_eq_plus
// CHECK-NOT: proj.not
// CHECK: proj.eq %arg0 : !proj.qubit, #proj.state<minus>
func.func @test_not_eq_plus(%arg0: !proj.qubit) -> !proj.projection {
  %e = proj.eq %arg0 : !proj.qubit, #proj.state<plus>
  %n = proj.not %e
  func.return %n : !proj.projection
}

// Test: An exclusive-or with true folds into the complementary state
// CHECK-LABEL: func.func @test_xor_eq
// CHECK-NOT: proj.xor
// CHECK: %[[X:.*]] = proj.eq %arg0 : !proj.qubit, #proj.state<zero>
// CHECK: func.return %[[X]]
func.func @test_xor_eq(%arg0: !proj.qubit) -> !proj.projection {
  %e = proj.eq %arg0 : !proj.qubit, #proj.state<one>
  %t = proj.constant true
  %x = proj.xor %e, %t
  func.return %x : !proj.projection
}

// CHECK-LABEL: func.func @test_xor_eq_three_args
// CHECK-NOT: proj.xor
// CHECK: proj.eq %arg0 : !proj.qubit, #proj.state<zero>
func.func @test_xor_eq_three_args(%arg0: !proj.qubit) -> !proj.projection {
  %e = proj.eq %arg0 : !proj.qubit, #proj.state<one>
  %t = proj.constant true
  %f = proj.constant false
  %x = proj.xor %e, %t, %f
  func.return %x : !proj.projection
}

// Even parity leaves the projection alone
// CHECK-LABEL: func.func @test_xor_eq_even_parity
// CHECK-NOT: proj.xor
// CHECK: proj.eq %arg0 : !proj.qubit, #proj.state<one>
func.func @test_xor_eq_even_parity(%arg0: !proj.qubit) -> !proj.projection {
  %e = proj.eq %arg0 : !proj.qubit, #proj.state<one>
  %t1 = proj.constant true
  %t2 = proj.constant true
  %x = proj.xor %e, %t1, %t2
  func.return %x : !proj.projection
}

// Test: Only one projection in the chain is complemented
// CHECK-LABEL: func.func @test_xor_eq_two_projections
// CHECK: %[[E2:.*]] = proj.eq %arg1 : !proj.qubit, #proj.state<plus>
// CHECK-NEXT: %[[E1:.*]] = proj.eq %arg0 : !proj.qubit, #proj.state<zero>
// CHECK-NEXT: %[[X:.*]] = proj.xor %[[E1]], %[[E2]]
// CHECK: func.return %[[X]]
func.func @test_xor_eq_two_projections(%arg0: !proj.qubit, %arg1: !proj.qubit) -> !proj.projection {
  %t = proj.constant true
  %e1 = proj.eq %arg0 : !proj.qubit, #proj.state<one>
  %e2 = proj.eq %arg1 : !proj.qubit, #proj.state<plus>
  %x = proj.xor %t, %e1, %e2
  func.return %x : !proj.projection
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

// Test: A guarded phase by a known angle of zero has no effect and is removed
// CHECK-LABEL: func.func @test_phase_if_zero
// CHECK-NOT: proj.phase_if
func.func @test_phase_if_zero(%arg0: !proj.projection) {
  %zero = angle.constant<0pi>
  proj.phase_if %arg0, %zero
  func.return
}
