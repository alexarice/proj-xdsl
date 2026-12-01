// RUN: xdsl-opt %s -p lower-compound-measurement | filecheck %s

// A measurement of a compound projection becomes a Hadamard test: the ancilla
// starts in `|0>`, the phase is controlled on the ancilla being `|->` together
// with the projection, and the ancilla is measured in the computational basis.
// Controlling on `|->` makes the phase an X gate on the ancilla, so a
// projection that holds flips `|0>` to `|1>` and the measurement is the
// indicator for the projection.
// CHECK-LABEL: proj.mixed @compound
// CHECK-NEXT:    %[[AND:.*]] = proj.and %p, %q
// CHECK-NEXT:    %[[A:.*]] = proj.alloc<zero> : !proj.qubit
// CHECK-NEXT:    %[[PI:.*]] = angle.constant<pi>
// CHECK-NEXT:    %[[MINUS:.*]] = proj.eq %[[A]] : !proj.qubit, #proj.state<minus>
// CHECK-NEXT:    %[[COND:.*]] = proj.and %[[MINUS]], %[[AND]]
// CHECK-NEXT:    proj.qif %[[COND]] {
// CHECK-NEXT:      proj.phase %[[PI]]
// CHECK-NEXT:    }
// CHECK-NEXT:    %[[ONE:.*]] = proj.eq %[[A]] : !proj.qubit, #proj.state<one>
// CHECK-NEXT:    %[[M:.*]] = proj.measure %[[ONE]]
// CHECK-NEXT:    proj.return %[[M]] : i1
proj.mixed @compound(%p: !proj.projection, %q: !proj.projection) -> i1 {
  %and = proj.and %p, %q
  %m = proj.measure %and
  proj.return %m : i1
}

// A projection onto a single qubit state needs no ancilla, so it is measured
// directly. This is also what stops the rewrite from matching the measurement
// it just built, which is itself onto a projection onto a single qubit state.
// CHECK-LABEL: proj.mixed @atomic
// CHECK-NOT:     proj.alloc
// CHECK:         %[[E:.*]] = proj.eq %qubit : !proj.qubit, #proj.state<zero>
// CHECK-NEXT:    %[[M:.*]] = proj.measure %[[E]]
// CHECK-NEXT:    proj.return %[[M]] : i1
proj.mixed @atomic(%qubit: !proj.qubit) -> i1 {
  %e = proj.eq %qubit : !proj.qubit, #proj.state<zero>
  %m = proj.measure %e
  proj.return %m : i1
}

// The result of the original measurement is the result of the new one, so a
// use after the measurement keeps working.
// CHECK-LABEL: proj.mixed @result_used
// CHECK:         %[[A:.*]] = proj.alloc<zero> : !proj.qubit
// CHECK:         %[[ONE:.*]] = proj.eq %[[A]] : !proj.qubit, #proj.state<one>
// CHECK-NEXT:    %[[M:.*]] = proj.measure %[[ONE]]
// CHECK-NEXT:    %[[N:.*]] = "test.op"(%[[M]]) : (i1) -> i1
// CHECK-NEXT:    proj.return %[[N]] : i1
proj.mixed @result_used(%p: !proj.projection, %q: !proj.projection) -> i1 {
  %and = proj.and %p, %q
  %m = proj.measure %and
  %n = "test.op"(%m) : (i1) -> i1
  proj.return %n : i1
}

// A projection that is not a conjunction is still compound, so it is lowered
// too: the test only cares that the projection is not atomic.
// CHECK-LABEL: proj.mixed @disjunction
// CHECK:         %[[A:.*]] = proj.alloc<zero> : !proj.qubit
// CHECK:         %[[ONE:.*]] = proj.eq %[[A]] : !proj.qubit, #proj.state<one>
// CHECK-NEXT:    proj.measure %[[ONE]]
proj.mixed @disjunction(%p: !proj.projection, %q: !proj.projection) -> i1 {
  %or = proj.or %p, %q
  %m = proj.measure %or
  proj.return %m : i1
}

// A stabiliser measurement is a single test, whatever the projection inside
// it: the exclusive-ors are left in the condition and the whole projection is
// measured with one ancilla, so the number of ancillas does not grow with the
// number of terms.
// CHECK-LABEL: proj.mixed @stabiliser
// CHECK:         %[[E1:.*]] = proj.eq %q1 : !proj.qubit, #proj.state<minus>
// CHECK-NEXT:    %[[E2:.*]] = proj.eq %q2 : !proj.qubit, #proj.state<one>
// CHECK-NEXT:    %[[E3:.*]] = proj.eq %q3 : !proj.qubit, #proj.state<minus>
// CHECK-NEXT:    %[[A:.*]] = proj.alloc<zero> : !proj.qubit
// CHECK-NEXT:    %[[PI:.*]] = angle.constant<pi>
// CHECK-NEXT:    %[[MINUS:.*]] = proj.eq %[[A]] : !proj.qubit, #proj.state<minus>
// CHECK-NEXT:    %[[C1:.*]] = proj.and %[[MINUS]], %[[E1]]
// CHECK-NEXT:    proj.qif %[[C1]] {
// CHECK-NEXT:      proj.phase %[[PI]]
// CHECK-NEXT:    }
// CHECK-NEXT:    %[[C2:.*]] = proj.and %[[MINUS]], %[[E2]]
// CHECK-NEXT:    proj.qif %[[C2]] {
// CHECK-NEXT:      proj.phase %[[PI]]
// CHECK-NEXT:    }
// CHECK-NEXT:    %[[C3:.*]] = proj.and %[[MINUS]], %[[E3]]
// CHECK-NEXT:    proj.qif %[[C3]] {
// CHECK-NEXT:      proj.phase %[[PI]]
// CHECK-NEXT:    }
// CHECK-NEXT:    %[[ONE:.*]] = proj.eq %[[A]] : !proj.qubit, #proj.state<one>
// CHECK-NEXT:    %[[M:.*]] = proj.measure %[[ONE]]
// CHECK-NEXT:    proj.return %[[M]] : i1
// CHECK-NEXT:  }
// CHECK-NEXT:}
proj.mixed @stabiliser(
  %q1: !proj.qubit, %q2: !proj.qubit, %q3: !proj.qubit
) -> i1 {
  %e1 = proj.eq %q1 : !proj.qubit, #proj.state<minus>
  %e2 = proj.eq %q2 : !proj.qubit, #proj.state<one>
  %e3 = proj.eq %q3 : !proj.qubit, #proj.state<minus>
  %x = proj.xor %e1, %e2, %e3
  %m = proj.measure %x
  proj.return %m : i1
}
