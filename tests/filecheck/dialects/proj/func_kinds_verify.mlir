// RUN: xdsl-opt %s --verify-diagnostics --split-input-file | filecheck %s

// Test that alloc is not allowed in pure functions
"proj.pure"() <{sym_name = "pure_with_alloc", function_type = () -> ()}> ({
  ^bb0():
    %0 = "proj.alloc"() <{state = #proj.state<zero>}> : () -> !proj.qubit
    "proj.return"() : () -> ()
  // CHECK: Operation 'proj.alloc' is not allowed in pure contexts. Context must be at least mixed
}) : () -> ()

// -----

// Test that alloc is not allowed in unitary functions
"proj.unitary"() <{sym_name = "unitary_with_alloc", function_type = () -> ()}> ({
  ^bb0():
    %0 = "proj.alloc"() <{state = #proj.state<zero>}> : () -> !proj.qubit
    "proj.return"() : () -> ()
  // CHECK: Operation 'proj.alloc' is not allowed in unitary contexts. Context must be at least mixed
}) : () -> ()

// -----

// Test that measure is not allowed in pure functions
"proj.pure"() <{sym_name = "pure_with_measure", function_type = () -> ()}> ({
  ^bb0():
    %0 = "arith.constant"() <{value = 1 : i1}> : () -> i1
    %1 = "proj.from_bool"(%0) : (i1) -> !proj.projection
    %2 = "proj.measure"(%1) : (!proj.projection) -> i1
    "proj.return"() : () -> ()
  // CHECK: Operation 'proj.measure' is not allowed in pure contexts. Context must be at least mixed
}) : () -> ()

// -----

// Test that measure is not allowed in unitary functions
"proj.unitary"() <{sym_name = "unitary_with_measure", function_type = () -> ()}> ({
  ^bb0():
    %0 = "arith.constant"() <{value = 1 : i1}> : () -> i1
    %1 = "proj.from_bool"(%0) : (i1) -> !proj.projection
    %2 = "proj.measure"(%1) : (!proj.projection) -> i1
    "proj.return"() : () -> ()
  // CHECK: Operation 'proj.measure' is not allowed in unitary contexts. Context must be at least mixed
}) : () -> ()

// -----

// Test that if is not allowed in pure functions
"proj.pure"() <{sym_name = "pure_with_if", function_type = () -> ()}> ({
  ^bb0():
    %0 = "arith.constant"() <{value = 1 : i1}> : () -> i1
    %1 = "proj.from_bool"(%0) : (i1) -> !proj.projection
    "proj.qif"(%1) ({
      ^bb0:
    }, {
      ^bb0:
    }) : (!proj.projection) -> ()
    "proj.return"() : () -> ()
  // CHECK: Operation 'proj.qif' is not allowed in pure contexts. Context must be at least unitary
}) : () -> ()

// -----

// Test that phase is not allowed in pure functions
"proj.pure"() <{sym_name = "pure_with_phase", function_type = () -> ()}> ({
  ^bb0():
    %0 = "angle.constant"() <{angle = #angle.attr<0pi>}> : () -> !angle.type
    "proj.phase"(%0) : (!angle.type) -> ()
    "proj.return"() : () -> ()
  // CHECK: Operation 'proj.phase' is not allowed in pure contexts. Context must be at least unitary
}) : () -> ()

// -----

// Test that a guarded phase is not allowed in pure functions, and is allowed
// in unitary ones.
"proj.pure"() <{sym_name = "pure_with_phase_if", function_type = () -> ()}> ({
  ^bb0():
    %0 = "arith.constant"() <{value = 1 : i1}> : () -> i1
    %1 = "proj.from_bool"(%0) : (i1) -> !proj.projection
    %2 = "angle.constant"() <{angle = #angle.attr<0pi>}> : () -> !angle.type
    "proj.phase_if"(%1, %2) : (!proj.projection, !angle.type) -> ()
    "proj.return"() : () -> ()
  // CHECK: Operation 'proj.phase_if' is not allowed in pure contexts. Context must be at least unitary
}) : () -> ()
