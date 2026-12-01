// RUN: xdsl-opt %s -p proj-pipeline | filecheck %s

// Every pass sees the work of the previous one: inlining removes the call, the
// nested qifs merge into one condition, the disjunction becomes exclusive-ors
// and conjunctions, and the exclusive-or is lowered onto an ancilla. DCE then
// drops the condition the lowering replaced, and CSE shares the conditions it
// builds twice.
// CHECK-LABEL: proj.mixed @pipeline
// CHECK-NEXT:    %[[EA:.*]] = proj.eq %a : !proj.qubit, #proj.state<zero>
// CHECK-NEXT:    %[[EB:.*]] = proj.eq %b : !proj.qubit, #proj.state<one>
// CHECK-NEXT:    %[[TRUE:.*]] = proj.constant true
// CHECK-NEXT:    %[[AONE:.*]] = proj.eq %a : !proj.qubit, #proj.state<one>
// CHECK-NEXT:    %[[CZERO:.*]] = proj.eq %c : !proj.qubit, #proj.state<zero>
// CHECK-NEXT:    %[[AMINUS:.*]] = proj.eq %a : !proj.qubit, #proj.state<minus>
// CHECK-NEXT:    %[[PI:.*]] = angle.constant<pi>
// CHECK-NEXT:    %[[A:.*]] = proj.alloc<zero> : !proj.qubit
// CHECK-NEXT:    %[[MINUS1:.*]] = proj.eq %[[A]] : !proj.qubit, #proj.state<minus>
// CHECK-NEXT:    %[[GATE1:.*]] = proj.and %[[MINUS1]], %[[AONE]]
// CHECK-NEXT:    %[[GATE2:.*]] = proj.and %[[MINUS1]], %[[EB]]
// CHECK-NEXT:    proj.qif %[[GATE1]] {
// CHECK-NEXT:      proj.phase %[[PI]]
// CHECK-NEXT:    }
// CHECK-NEXT:    proj.qif %[[GATE2]] {
// CHECK-NEXT:      proj.phase %[[PI]]
// CHECK-NEXT:    }
// CHECK-NEXT:    %[[AONE2:.*]] = proj.eq %[[A]] : !proj.qubit, #proj.state<one>
// CHECK-NEXT:    %[[AND1:.*]] = proj.and %[[AONE2]], %[[CZERO]]
// CHECK-NEXT:    %[[B:.*]] = proj.alloc<zero> : !proj.qubit
// CHECK-NEXT:    %[[MINUS2:.*]] = proj.eq %[[B]] : !proj.qubit, #proj.state<minus>
// CHECK-NEXT:    %[[GATE3:.*]] = proj.and %[[MINUS2]], %[[TRUE]]
// CHECK-NEXT:    %[[GATE4:.*]] = proj.and %[[MINUS2]], %[[AND1]]
// CHECK-NEXT:    proj.qif %[[GATE3]] {
// CHECK-NEXT:      proj.phase %[[PI]]
// CHECK-NEXT:    }
// CHECK-NEXT:    proj.qif %[[GATE4]] {
// CHECK-NEXT:      proj.phase %[[PI]]
// CHECK-NEXT:    }
// CHECK-NEXT:    %[[BONE:.*]] = proj.eq %[[B]] : !proj.qubit, #proj.state<one>
// CHECK-NEXT:    %[[COND:.*]] = proj.and %[[BONE]], %[[EA]], %[[AMINUS]]
// CHECK-NEXT:    proj.qif %[[COND]] {
// CHECK-NEXT:      proj.phase %[[PI]]
// CHECK-NEXT:    }
// CHECK-NEXT:    proj.qif %[[GATE3]] {
// CHECK-NEXT:      proj.phase %[[PI]]
// CHECK-NEXT:    }
// CHECK-NEXT:    proj.qif %[[GATE4]] {
// CHECK-NEXT:      proj.phase %[[PI]]
// CHECK-NEXT:    }
// CHECK-NEXT:    proj.qif %[[GATE1]] {
// CHECK-NEXT:      proj.phase %[[PI]]
// CHECK-NEXT:    }
// CHECK-NEXT:    proj.qif %[[GATE2]] {
// CHECK-NEXT:      proj.phase %[[PI]]
// CHECK-NEXT:    }
// CHECK-NEXT:    proj.return
proj.unitary @X(%q: !proj.qubit) {
  %m = proj.eq %q : !proj.qubit, #proj.state<minus>
  %pi = angle.constant<pi>
  proj.qif %m {
    proj.phase %pi
  }
  proj.return
}

proj.mixed @pipeline(%a: !proj.qubit, %b: !proj.qubit, %c: !proj.qubit) {
  %ea = proj.eq %a : !proj.qubit, #proj.state<zero>
  %eb = proj.eq %b : !proj.qubit, #proj.state<one>
  %ec = proj.eq %c : !proj.qubit, #proj.state<one>
  %x = proj.xor %ea, %eb
  %or = proj.or %x, %ec
  proj.qif %or {
    proj.qif %ea {
      proj.call @X(%a) : (!proj.qubit) -> ()
    }
  }
  proj.return
}

// A measurement of a compound projection is lowered into a Hadamard test, and
// the result of the original measurement is the result of the new one, so it
// is what the function returns.
// CHECK-LABEL: proj.mixed @pipeline_measure
// CHECK:         %[[AND:.*]] = proj.and %p, %q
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
proj.mixed @pipeline_measure(
  %p: !proj.projection, %q: !proj.projection
) -> i1 {
  %and = proj.and %p, %q
  %m = proj.measure %and
  proj.return %m : i1
}

// A measurement of a projection onto a single qubit state is atomic, so the
// pipeline leaves it alone.
// CHECK-LABEL: proj.mixed @pipeline_measure_atomic
// CHECK-NOT:     proj.alloc
// CHECK:         %[[E:.*]] = proj.eq %arg : !proj.qubit, #proj.state<zero>
// CHECK-NEXT:    %[[M:.*]] = proj.measure %[[E]]
// CHECK-NEXT:    proj.return %[[M]] : i1
proj.mixed @pipeline_measure_atomic(%arg: !proj.qubit) -> i1 {
  %e = proj.eq %arg : !proj.qubit, #proj.state<zero>
  %m = proj.measure %e
  proj.return %m : i1
}

// A stabiliser measurement needs a single ancilla: the exclusive-or in the
// projection is distributed over the control, so no ancilla is built for it.
// CHECK-LABEL: proj.mixed @pipeline_stabiliser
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
proj.mixed @pipeline_stabiliser(
  %q1: !proj.qubit, %q2: !proj.qubit, %q3: !proj.qubit
) -> i1 {
  %e1 = proj.eq %q1 : !proj.qubit, #proj.state<minus>
  %e2 = proj.eq %q2 : !proj.qubit, #proj.state<one>
  %e3 = proj.eq %q3 : !proj.qubit, #proj.state<minus>
  %x = proj.xor %e1, %e2, %e3
  %m = proj.measure %x
  proj.return %m : i1
}
