// RUN: xdsl-opt %s -p "simplify-qif,canonicalize" | filecheck %s

// Split qif with else region
// CHECK-LABEL: proj.unitary @test_else_split
// CHECK: proj.phase_if %arg0, %a1
// CHECK: %[[NOT:.*]] = proj.not %arg0
// CHECK-NEXT: proj.phase_if %[[NOT]], %a2
proj.unitary @test_else_split(%arg0: !proj.projection, %a1: !angle.type, %a2: !angle.type) {
  proj.qif %arg0 {
    proj.phase %a1
  } else {
    proj.phase %a2
  }
  proj.return
}

// Split qif with multiple ops (no else)
// CHECK-LABEL: proj.unitary @test_multi_ops
// CHECK: proj.phase_if %arg0, %a1
// CHECK: proj.phase_if %arg0, %a2
proj.unitary @test_multi_ops(%arg0: !proj.projection, %a1: !angle.type, %a2: !angle.type) {
  proj.qif %arg0 {
    proj.phase %a1
    proj.phase %a2
  }
  proj.return
}

// Single op (no else) becomes a guarded phase
// CHECK-LABEL: proj.unitary @test_single
// CHECK: proj.phase_if %arg0, %a1
proj.unitary @test_single(%arg0: !proj.projection, %a1: !angle.type) {
  proj.qif %arg0 {
    proj.phase %a1
  }
  proj.return
}

// Split qif with else and multiple ops
// CHECK-LABEL: proj.unitary @test_else_multi
// CHECK: proj.phase_if %arg0, %a1
// CHECK-NEXT: proj.phase_if %arg0, %a2
// CHECK: %[[NOT:.*]] = proj.not %arg0
// CHECK-NEXT: proj.phase_if %[[NOT]], %a3
// CHECK-NEXT: proj.phase_if %[[NOT]], %a4
proj.unitary @test_else_multi(%arg0: !proj.projection, %a1: !angle.type, %a2: !angle.type, %a3: !angle.type, %a4: !angle.type) {
  proj.qif %arg0 {
    proj.phase %a1
    proj.phase %a2
  } else {
    proj.phase %a3
    proj.phase %a4
  }
  proj.return
}

// Hoist classical ops (empty qif removed). The hoisted `and` is dead, so it is
// now removed too.
// CHECK-LABEL: proj.unitary @test_classical
// CHECK-NOT: proj.qif
// CHECK-NOT: proj.and
// CHECK: proj.return
proj.unitary @test_classical(%arg0: !proj.projection, %arg1: !proj.projection) {
  proj.qif %arg0 {
    %and = proj.and %arg0, %arg1
  }
  proj.return
}

// Ops with memory effects are not hoisted, so the qif stays. The phase inside
// it is lowered anyway.
// CHECK-LABEL: proj.mixed @no_hoist_impure
// CHECK: proj.qif %arg0 {
// CHECK-NEXT: %[[UNKNOWN:.*]] = "test.op"() : () -> i1
// CHECK-NEXT: proj.phase_if %arg0, %a
// CHECK-NEXT: proj.phase %a
proj.mixed @no_hoist_impure(%arg0: !proj.projection, %a: !angle.type) {
  proj.qif %arg0 {
    %m = "test.op"() : () -> i1
    proj.phase %a
    proj.qif %arg0 {
      proj.phase %a
    }
  }
  proj.return
}

// Hoist classical from mixed ops
// CHECK-LABEL: proj.unitary @test_mixed_ops
// CHECK: %[[PI:.*]] = angle.constant<pi>
// CHECK: proj.phase_if %arg0, %[[PI]]
// CHECK: proj.return
proj.unitary @test_mixed_ops(%arg0: !proj.projection) {
  proj.qif %arg0 {
    %pi = angle.constant<pi>
    proj.phase %pi
  }
  proj.return
}

// Split else and hoist classical (the empty else body leaves nothing behind)
// CHECK-LABEL: proj.unitary @test_else_classical
// CHECK: proj.phase_if %arg0, %a1
// CHECK-NOT: proj.qif
// CHECK-NOT: proj.and
// CHECK: proj.return
proj.unitary @test_else_classical(%arg0: !proj.projection, %arg1: !proj.projection, %a1: !angle.type) {
  proj.qif %arg0 {
    proj.phase %a1
  } else {
    %and = proj.and %arg0, %arg1
  }
  proj.return
}

// Hoist classical ops from qif
// CHECK-LABEL: proj.unitary @test_hoist
// CHECK: %[[PI:.*]] = angle.constant<pi>
// CHECK: proj.phase_if %arg0, %[[PI]]
proj.unitary @test_hoist(%arg0: !proj.projection) {
  proj.qif %arg0 {
    %pi = angle.constant<pi>
    proj.phase %pi
  }
  proj.return
}

// Split qif/else (angles already hoisted)
// CHECK-LABEL: proj.unitary @test_split_and_hoist
// CHECK: proj.phase_if %arg0, %pi1
// CHECK: %[[NOT:.*]] = proj.not %arg0
// CHECK-NEXT: proj.phase_if %[[NOT]], %pi2
proj.unitary @test_split_and_hoist(%arg0: !proj.projection, %pi1: !angle.type, %pi2: !angle.type) {
  proj.qif %arg0 {
    proj.phase %pi1
  } else {
    proj.phase %pi2
  }
  proj.return
}

// Nested qif with else - conditions joined by a conjunction, not hoisted to top
// level
// CHECK-LABEL: proj.unitary @test_nested_else
// CHECK:      %[[NOT:.*]] = proj.not %arg1
// CHECK-NEXT: %[[AND1:.*]] = proj.and %arg0, %arg1
// CHECK-NEXT: proj.phase_if %[[AND1]], %a1
// CHECK-NEXT: %[[AND2:.*]] = proj.and %arg0, %[[NOT]]
// CHECK-NEXT: proj.phase_if %[[AND2]], %a2
proj.unitary @test_nested_else(%arg0: !proj.projection, %arg1: !proj.projection, %a1: !angle.type, %a2: !angle.type) {
  proj.qif %arg0 {
    proj.qif %arg1 {
      proj.phase %a1
    } else {
      proj.phase %a2
    }
  }
  proj.return
}

// Merge nested qif (no else) into a single condition
// CHECK-LABEL: proj.unitary @test_merge_nested
// CHECK: %[[AND:.*]] = proj.and %arg0, %arg1
// CHECK-NEXT: proj.phase_if %[[AND]], %a1
proj.unitary @test_merge_nested(%arg0: !proj.projection, %arg1: !proj.projection, %a1: !angle.type) {
  proj.qif %arg0 {
    proj.qif %arg1 {
      proj.phase %a1
    }
  }
  proj.return
}

// The lowering also flattens a qif around a guarded phase that an earlier
// pass left behind, joining the two conditions.
// CHECK-LABEL: proj.unitary @test_lower_phase_if
// CHECK: %[[AND:.*]] = proj.and %arg0, %arg1
// CHECK-NEXT: proj.phase_if %[[AND]], %a1
proj.unitary @test_lower_phase_if(%arg0: !proj.projection, %arg1: !proj.projection, %a1: !angle.type) {
  proj.qif %arg0 {
    proj.phase_if %arg1, %a1
  }
  proj.return
}

// A qif whose body is not a phase is left alone.
// CHECK-LABEL: proj.mixed @test_keep_qif
// CHECK: proj.qif %arg0 {
// CHECK-NEXT: "test.op"() : () -> ()
// CHECK-NEXT: }
// CHECK-NOT: proj.phase_if
// CHECK: proj.return
proj.mixed @test_keep_qif(%arg0: !proj.projection, %arg1: !proj.qubit) {
  proj.qif %arg0 {
    "test.op"() : () -> ()
  }
  proj.return
}
