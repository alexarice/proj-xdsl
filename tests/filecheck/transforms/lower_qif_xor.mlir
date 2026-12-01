// RUN: xdsl-opt %s -p lower-qif-xor | filecheck %s

// An exclusive-or under a conjunction is computed onto a fresh ancilla, used
// as the condition, and uncomputed again with the same controlled X gates.
// CHECK-LABEL: proj.mixed @and_xor
// CHECK-NEXT:    %[[EA:.*]] = proj.eq %a : !proj.qubit
// CHECK-NEXT:    %[[EB:.*]] = proj.eq %b : !proj.qubit
// CHECK-NEXT:    %[[EC:.*]] = proj.eq %c : !proj.qubit
// CHECK-NEXT:    %[[A:.*]] = proj.alloc<zero> : !proj.qubit
// CHECK-NEXT:    %[[A1:.*]] = proj.eq %[[A]] : !proj.qubit, #proj.state<minus>
// CHECK-NEXT:    %[[C1:.*]] = proj.and %[[A1]], %[[EA]]
// CHECK-NEXT:    %[[P1:.*]] = angle.constant<pi>
// CHECK-NEXT:    %[[A2:.*]] = proj.eq %[[A]] : !proj.qubit, #proj.state<minus>
// CHECK-NEXT:    %[[C2:.*]] = proj.and %[[A2]], %[[EB]]
// CHECK-NEXT:    %[[P2:.*]] = angle.constant<pi>
// CHECK-NEXT:    proj.qif %[[C1]] {
// CHECK-NEXT:      proj.phase %[[P1]]
// CHECK-NEXT:    }
// CHECK-NEXT:    proj.qif %[[C2]] {
// CHECK-NEXT:      proj.phase %[[P2]]
// CHECK-NEXT:    }
// CHECK-NEXT:    %[[A3:.*]] = proj.eq %[[A]] : !proj.qubit, #proj.state<one>
// CHECK-NEXT:    %[[C3:.*]] = proj.and %[[A3]], %[[EC]]
// CHECK-NEXT:    proj.qif %[[C3]] {
// CHECK-NEXT:      proj.phase %pi
// CHECK-NEXT:    }
// CHECK-NEXT:    proj.qif %[[C1]] {
// CHECK-NEXT:      proj.phase %[[P1]]
// CHECK-NEXT:    }
// CHECK-NEXT:    proj.qif %[[C2]] {
// CHECK-NEXT:      proj.phase %[[P2]]
// CHECK-NEXT:    }
// CHECK-NEXT:    proj.return
proj.mixed @and_xor(%a: !proj.qubit, %b: !proj.qubit, %c: !proj.qubit, %pi: !angle.type) {
  %ea = proj.eq %a : !proj.qubit, #proj.state<zero>
  %eb = proj.eq %b : !proj.qubit, #proj.state<one>
  %x = proj.xor %ea, %eb
  %ec = proj.eq %c : !proj.qubit, #proj.state<one>
  %cond = proj.and %x, %ec
  proj.qif %cond {
    proj.phase %pi
  }
  proj.return
}

// A condition that is a top level exclusive-or guarded by a phase of pi is
// split into one qif per operand, which needs no ancilla.
// CHECK-LABEL: proj.mixed @top_level_xor
// CHECK-NEXT:    %[[EA:.*]] = proj.eq %a : !proj.qubit
// CHECK-NEXT:    %[[EB:.*]] = proj.eq %b : !proj.qubit
// CHECK-NEXT:    %[[PI:.*]] = angle.constant<pi>
// CHECK-NEXT:    proj.qif %[[EA]] {
// CHECK-NEXT:      proj.phase %[[PI]]
// CHECK-NEXT:    }
// CHECK-NEXT:    proj.qif %[[EB]] {
// CHECK-NEXT:      proj.phase %[[PI]]
// CHECK-NEXT:    }
// CHECK-NEXT:    proj.return
proj.mixed @top_level_xor(%a: !proj.qubit, %b: !proj.qubit) {
  %ea = proj.eq %a : !proj.qubit, #proj.state<zero>
  %eb = proj.eq %b : !proj.qubit, #proj.state<one>
  %x = proj.xor %ea, %eb
  %pi = angle.constant<pi>
  proj.qif %x {
    proj.phase %pi
  }
  proj.return
}

// A top level exclusive-or guarded by any other angle still needs an ancilla:
// only the phase of pi allows splitting without one.
// CHECK-LABEL: proj.mixed @top_level_xor_not_pi
// CHECK-NEXT:    %[[EA:.*]] = proj.eq %a : !proj.qubit
// CHECK-NEXT:    %[[EB:.*]] = proj.eq %b : !proj.qubit
// CHECK-NEXT:    %[[A:.*]] = proj.alloc<zero> : !proj.qubit
// CHECK-NEXT:    %[[A1:.*]] = proj.eq %[[A]] : !proj.qubit, #proj.state<minus>
// CHECK-NEXT:    %[[C1:.*]] = proj.and %[[A1]], %[[EA]]
// CHECK-NEXT:    %[[P1:.*]] = angle.constant<pi>
// CHECK-NEXT:    %[[A2:.*]] = proj.eq %[[A]] : !proj.qubit, #proj.state<minus>
// CHECK-NEXT:    %[[C2:.*]] = proj.and %[[A2]], %[[EB]]
// CHECK-NEXT:    %[[P2:.*]] = angle.constant<pi>
// CHECK-NEXT:    proj.qif %[[C1]] {
// CHECK-NEXT:      proj.phase %[[P1]]
// CHECK-NEXT:    }
// CHECK-NEXT:    proj.qif %[[C2]] {
// CHECK-NEXT:      proj.phase %[[P2]]
// CHECK-NEXT:    }
// CHECK-NEXT:    %[[ORIG:.*]] = proj.eq %[[A]] : !proj.qubit, #proj.state<one>
// CHECK-NEXT:    proj.qif %[[ORIG]] {
// CHECK-NEXT:      proj.phase %theta
// CHECK-NEXT:    }
// CHECK-NEXT:    proj.qif %[[C1]] {
// CHECK-NEXT:      proj.phase %[[P1]]
// CHECK-NEXT:    }
// CHECK-NEXT:    proj.qif %[[C2]] {
// CHECK-NEXT:      proj.phase %[[P2]]
// CHECK-NEXT:    }
// CHECK-NEXT:    proj.return
proj.mixed @top_level_xor_not_pi(%a: !proj.qubit, %b: !proj.qubit, %theta: !angle.type) {
  %ea = proj.eq %a : !proj.qubit, #proj.state<zero>
  %eb = proj.eq %b : !proj.qubit, #proj.state<one>
  %x = proj.xor %ea, %eb
  proj.qif %x {
    proj.phase %theta
  }
  proj.return
}

// An exclusive-or nested inside a conjunction under another exclusive-or is
// lowered first, then the exclusive-or that replaces it, so both get an
// ancilla in a single run.
// CHECK-LABEL: proj.mixed @xor_of_and_of_xor
// CHECK-NEXT:    %[[EA:.*]] = proj.eq %a : !proj.qubit
// CHECK-NEXT:    %[[EB:.*]] = proj.eq %b : !proj.qubit
// CHECK-NEXT:    %[[EC:.*]] = proj.eq %c : !proj.qubit
// CHECK-NEXT:    %[[ED:.*]] = proj.eq %d : !proj.qubit
// CHECK-NEXT:    %[[A:.*]] = proj.alloc<zero> : !proj.qubit
// CHECK-NEXT:    %[[M1:.*]] = proj.eq %[[A]] : !proj.qubit, #proj.state<minus>
// CHECK-NEXT:    %[[C1:.*]] = proj.and %[[M1]], %[[EA]]
// CHECK-NEXT:    %[[P1:.*]] = angle.constant<pi>
// CHECK-NEXT:    %[[M2:.*]] = proj.eq %[[A]] : !proj.qubit, #proj.state<minus>
// CHECK-NEXT:    %[[C2:.*]] = proj.and %[[M2]], %[[EB]]
// CHECK-NEXT:    %[[P2:.*]] = angle.constant<pi>
// CHECK-NEXT:    proj.qif %[[C1]] {
// CHECK-NEXT:      proj.phase %[[P1]]
// CHECK-NEXT:    }
// CHECK-NEXT:    proj.qif %[[C2]] {
// CHECK-NEXT:      proj.phase %[[P2]]
// CHECK-NEXT:    }
// CHECK-NEXT:    %[[O1:.*]] = proj.eq %[[A]] : !proj.qubit, #proj.state<one>
// CHECK-NEXT:    %[[AND1:.*]] = proj.and %[[O1]], %[[EC]]
// CHECK-NEXT:    %[[B:.*]] = proj.alloc<zero> : !proj.qubit
// CHECK-NEXT:    %[[M3:.*]] = proj.eq %[[B]] : !proj.qubit, #proj.state<minus>
// CHECK-NEXT:    %[[C3:.*]] = proj.and %[[M3]], %[[AND1]]
// CHECK-NEXT:    %[[P3:.*]] = angle.constant<pi>
// CHECK-NEXT:    %[[M4:.*]] = proj.eq %[[B]] : !proj.qubit, #proj.state<minus>
// CHECK-NEXT:    %[[C4:.*]] = proj.and %[[M4]], %[[ED]]
// CHECK-NEXT:    %[[P4:.*]] = angle.constant<pi>
// CHECK-NEXT:    proj.qif %[[C3]] {
// CHECK-NEXT:      proj.phase %[[P3]]
// CHECK-NEXT:    }
// CHECK-NEXT:    proj.qif %[[C4]] {
// CHECK-NEXT:      proj.phase %[[P4]]
// CHECK-NEXT:    }
// CHECK-NEXT:    %[[O2:.*]] = proj.eq %[[B]] : !proj.qubit, #proj.state<one>
// CHECK-NEXT:    proj.qif %[[O2]] {
// CHECK-NEXT:      proj.phase %theta
// CHECK-NEXT:    }
// CHECK-NEXT:    proj.qif %[[C3]] {
// CHECK-NEXT:      proj.phase %[[P3]]
// CHECK-NEXT:    }
// CHECK-NEXT:    proj.qif %[[C4]] {
// CHECK-NEXT:      proj.phase %[[P4]]
// CHECK-NEXT:    }
// CHECK-NEXT:    proj.qif %[[C1]] {
// CHECK-NEXT:      proj.phase %[[P1]]
// CHECK-NEXT:    }
// CHECK-NEXT:    proj.qif %[[C2]] {
// CHECK-NEXT:      proj.phase %[[P2]]
// CHECK-NEXT:    }
// CHECK-NEXT:    proj.return
proj.mixed @xor_of_and_of_xor(%a: !proj.qubit, %b: !proj.qubit, %c: !proj.qubit, %d: !proj.qubit, %theta: !angle.type) {
  %ea = proj.eq %a : !proj.qubit, #proj.state<zero>
  %eb = proj.eq %b : !proj.qubit, #proj.state<one>
  %ec = proj.eq %c : !proj.qubit, #proj.state<one>
  %ed = proj.eq %d : !proj.qubit, #proj.state<one>
  %x = proj.xor %ea, %eb
  %and = proj.and %x, %ec
  %y = proj.xor %and, %ed
  proj.qif %y {
    proj.phase %theta
  }
  proj.return
}

// An exclusive-or of conjunctions guarded by pi is split, so it needs no
// ancilla.
// CHECK-LABEL: proj.mixed @xor_of_ands
// CHECK-NEXT:    %[[EA:.*]] = proj.eq %a : !proj.qubit
// CHECK-NEXT:    %[[EB:.*]] = proj.eq %b : !proj.qubit
// CHECK-NEXT:    %[[EC:.*]] = proj.eq %c : !proj.qubit
// CHECK-NEXT:    %[[L:.*]] = proj.and %[[EA]], %[[EB]]
// CHECK-NEXT:    %[[R:.*]] = proj.and %[[EB]], %[[EC]]
// CHECK-NEXT:    %[[PI:.*]] = angle.constant<pi>
// CHECK-NEXT:    proj.qif %[[L]] {
// CHECK-NEXT:      proj.phase %[[PI]]
// CHECK-NEXT:    }
// CHECK-NEXT:    proj.qif %[[R]] {
// CHECK-NEXT:      proj.phase %[[PI]]
// CHECK-NEXT:    }
// CHECK-NEXT:    proj.return
proj.mixed @xor_of_ands(%a: !proj.qubit, %b: !proj.qubit, %c: !proj.qubit) {
  %ea = proj.eq %a : !proj.qubit, #proj.state<zero>
  %eb = proj.eq %b : !proj.qubit, #proj.state<one>
  %ec = proj.eq %c : !proj.qubit, #proj.state<one>
  %left = proj.and %ea, %eb
  %right = proj.and %eb, %ec
  %x = proj.xor %left, %right
  %pi = angle.constant<pi>
  proj.qif %x {
    proj.phase %pi
  }
  proj.return
}

// An exclusive-or with a constant operand is lowered too.
// CHECK-LABEL: proj.mixed @xor_with_constant
// CHECK-NEXT:    %[[EA:.*]] = proj.eq %a : !proj.qubit
// CHECK-NEXT:    %[[T:.*]] = proj.constant true
// CHECK-NEXT:    %[[A:.*]] = proj.alloc<zero> : !proj.qubit
// CHECK-NEXT:    %[[M1:.*]] = proj.eq %[[A]] : !proj.qubit, #proj.state<minus>
// CHECK-NEXT:    %[[C1:.*]] = proj.and %[[M1]], %[[EA]]
// CHECK-NEXT:    %[[P1:.*]] = angle.constant<pi>
// CHECK-NEXT:    %[[M2:.*]] = proj.eq %[[A]] : !proj.qubit, #proj.state<minus>
// CHECK-NEXT:    %[[C2:.*]] = proj.and %[[M2]], %[[T]]
// CHECK-NEXT:    %[[P2:.*]] = angle.constant<pi>
// CHECK-NEXT:    proj.qif %[[C1]] {
// CHECK-NEXT:      proj.phase %[[P1]]
// CHECK-NEXT:    }
// CHECK-NEXT:    proj.qif %[[C2]] {
// CHECK-NEXT:      proj.phase %[[P2]]
// CHECK-NEXT:    }
// CHECK-NEXT:    %[[O1:.*]] = proj.eq %[[A]] : !proj.qubit, #proj.state<one>
// CHECK-NEXT:    %[[C3:.*]] = proj.and %[[O1]], %[[EA]]
// CHECK-NEXT:    proj.qif %[[C3]] {
// CHECK-NEXT:      proj.phase %pi
// CHECK-NEXT:    }
// CHECK-NEXT:    proj.qif %[[C1]] {
// CHECK-NEXT:      proj.phase %[[P1]]
// CHECK-NEXT:    }
// CHECK-NEXT:    proj.qif %[[C2]] {
// CHECK-NEXT:      proj.phase %[[P2]]
// CHECK-NEXT:    }
// CHECK-NEXT:    proj.return
proj.mixed @xor_with_constant(%a: !proj.qubit, %pi: !angle.type) {
  %ea = proj.eq %a : !proj.qubit, #proj.state<zero>
  %t = proj.constant true
  %x = proj.xor %ea, %t
  %cond = proj.and %x, %ea
  proj.qif %cond {
    proj.phase %pi
  }
  proj.return
}

// Only the connectives on the path to the exclusive-or are rebuilt: the
// conjunction that does not use it is kept as it is.
// CHECK-LABEL: proj.mixed @unchanged_conjunct_kept
// CHECK-NEXT:    %[[EA:.*]] = proj.eq %a : !proj.qubit
// CHECK-NEXT:    %[[EB:.*]] = proj.eq %b : !proj.qubit
// CHECK-NEXT:    %[[EC:.*]] = proj.eq %c : !proj.qubit
// CHECK-NEXT:    %[[ED:.*]] = proj.eq %d : !proj.qubit
// CHECK-NEXT:    %[[REST:.*]] = proj.and %[[EC]], %[[ED]]
// CHECK-NEXT:    %[[PI:.*]] = angle.constant<pi>
// CHECK-NEXT:    %[[A:.*]] = proj.alloc<zero> : !proj.qubit
// CHECK-NEXT:    %[[M1:.*]] = proj.eq %[[A]] : !proj.qubit, #proj.state<minus>
// CHECK-NEXT:    %[[C1:.*]] = proj.and %[[M1]], %[[EA]]
// CHECK-NEXT:    %[[P1:.*]] = angle.constant<pi>
// CHECK-NEXT:    %[[M2:.*]] = proj.eq %[[A]] : !proj.qubit, #proj.state<minus>
// CHECK-NEXT:    %[[C2:.*]] = proj.and %[[M2]], %[[EB]]
// CHECK-NEXT:    %[[P2:.*]] = angle.constant<pi>
// CHECK-NEXT:    proj.qif %[[C1]] {
// CHECK-NEXT:      proj.phase %[[P1]]
// CHECK-NEXT:    }
// CHECK-NEXT:    proj.qif %[[C2]] {
// CHECK-NEXT:      proj.phase %[[P2]]
// CHECK-NEXT:    }
// CHECK-NEXT:    %[[O1:.*]] = proj.eq %[[A]] : !proj.qubit, #proj.state<one>
// CHECK-NEXT:    %[[C3:.*]] = proj.and %[[O1]], %[[REST]]
// CHECK-NEXT:    proj.qif %[[C3]] {
// CHECK-NEXT:      proj.phase %[[PI]]
// CHECK-NEXT:    }
// CHECK-NEXT:    proj.qif %[[C1]] {
// CHECK-NEXT:      proj.phase %[[P1]]
// CHECK-NEXT:    }
// CHECK-NEXT:    proj.qif %[[C2]] {
// CHECK-NEXT:      proj.phase %[[P2]]
// CHECK-NEXT:    }
// CHECK-NEXT:    proj.return
proj.mixed @unchanged_conjunct_kept(%a: !proj.qubit, %b: !proj.qubit, %c: !proj.qubit, %d: !proj.qubit) {
  %ea = proj.eq %a : !proj.qubit, #proj.state<zero>
  %eb = proj.eq %b : !proj.qubit, #proj.state<one>
  %x = proj.xor %ea, %eb
  %ec = proj.eq %c : !proj.qubit, #proj.state<one>
  %ed = proj.eq %d : !proj.qubit, #proj.state<one>
  %rest = proj.and %ec, %ed
  %cond = proj.and %x, %rest
  %pi = angle.constant<pi>
  proj.qif %cond {
    proj.phase %pi
  }
  proj.return
}
