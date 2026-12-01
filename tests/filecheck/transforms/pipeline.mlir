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
