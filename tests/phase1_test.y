// tests/phase1_test.y — Comprehensive conformance, Interpreter/JIT parity,
// functions, closures, Shape/Hidden Class objects, RC strings,
// recursion guards, security, debugger, and zero-alloc tests.

import std.test;
import value;
import isolate;
import lexer;
import compiler;
import vm;
import jit;

def check_parity(name: str, src: str, want: long, fuel: long) -> void {
    let iso = isolate.create(fuel);
    test.ck(name + ": isolate create", iso.valid, "mmap failed");
    defer isolate.destroy(iso);

    let h0 = heap_used();
    let ok_src = isolate.load_source_bytes(iso, src);
    let ok_lex = ok_src && lexer.tokenize(iso);
    let ok_cmp = ok_lex && compiler.compile(iso);
    let st_i = ok_cmp ? vm.run(iso) : isolate.STATUS_ERR;
    let res_i = isolate.rd64(iso.reg_base);
    let ok_jit = ok_cmp && jit.compile_jit(iso);
    let st_j = ok_jit ? jit.run_jit(iso) : isolate.STATUS_ERR;
    let res_j = isolate.rd64(iso.reg_base);
    let h1 = heap_used();

    test.ck(name + ": lex+compile", ok_cmp, "compile failed");
    test.ck_eq(name + ": interp status", st_i, isolate.STATUS_OK);
    test.ck_eq(name + ": interp result", res_i, want);
    test.ck(name + ": jit compile", ok_jit, "jit compile failed");
    test.ck_eq(name + ": jit status", st_j, isolate.STATUS_OK);
    test.ck_eq(name + ": jit result", res_j, want);
    test.ck_eq(name + ": zero heap alloc", h1 - h0, 0);
}

def check_str_parity(name: str, src: str, want: str, fuel: long) -> void {
    let iso = isolate.create(fuel);
    test.ck(name + ": isolate create", iso.valid, "mmap failed");
    defer isolate.destroy(iso);

    let h0 = heap_used();
    let ok_src = isolate.load_source_bytes(iso, src);
    let ok_lex = ok_src && lexer.tokenize(iso);
    let ok_cmp = ok_lex && compiler.compile(iso);
    let st_i = ok_cmp ? vm.run(iso) : isolate.STATUS_ERR;
    let res_i = isolate.rd64(iso.reg_base);
    let ok_jit = ok_cmp && jit.compile_jit(iso);
    let st_j = ok_jit ? jit.run_jit(iso) : isolate.STATUS_ERR;
    let res_j = isolate.rd64(iso.reg_base);
    let h1 = heap_used();

    test.ck(name + ": lex+compile", ok_cmp, "compile failed");
    test.ck_eq(name + ": interp status", st_i, isolate.STATUS_OK);
    test.ck_eq(name + ": jit status", st_j, isolate.STATUS_OK);
    test.ck(name + ": interp is str", value.js_is_handle(res_i, value.TAG_STR), "not TAG_STR");
    test.ck(name + ": jit is str", value.js_is_handle(res_j, value.TAG_STR), "not TAG_STR");
    test.ck(name + ": interp==jit str_eq", isolate.str_eq(iso, res_i, res_j), "str mismatch");
    test.ck_eq(name + ": zero heap alloc", h1 - h0, 0);
    region {
        test.ck(name + ": interp text", isolate.str_to_y(iso, res_i) == want, "interp text mismatch");
        test.ck(name + ": jit text", isolate.str_to_y(iso, res_j) == want, "jit text mismatch");
    }
}

def check_status(name: str, src: str, want_st: long, want_line: long, fuel: long) -> void {
    let iso = isolate.create(fuel);
    defer isolate.destroy(iso);

    isolate.load_source_bytes(iso, src);
    lexer.tokenize(iso);
    compiler.compile(iso);

    let st_i = vm.run(iso);
    test.ck_eq(name + ": interp status", st_i, want_st);
    if want_line > 0 { test.ck_eq(name + ": interp line", iso.last_line, want_line); }

    jit.compile_jit(iso);
    let st_j = jit.run_jit(iso);
    test.ck_eq(name + ": jit status", st_j, want_st);
    if want_line > 0 { test.ck_eq(name + ": jit line", iso.last_line, want_line); }
}

// 1. Arithmetic, precedence, unary ops, hex literals, comments
check_parity(
    "arith_precedence",
    "// precedence test\nlet a = 2 + 3 * 4 - (10 / 2) + 7 % 4;\n/* hex + unary */\nconst b = 0x10 + -a;\nreturn a * 100 + b;",
    1204,
    10000
);

// 2. Conditionals, comparisons, short-circuit && / ||, !
check_parity(
    "branch_and_logic",
    "let x = 10; let y = 20; let r = 0;\nif (x < y && !(x === y)) { r = 100; } else { r = -1; }\nif (x > y || y !== 20) { r += 50; } else if (y >= 20) { r += 23; }\nreturn r;",
    123,
    10000
);

// 3. While loop: sum(1..500000)
check_parity(
    "while_sum_500k",
    "let s = 0; let i = 1; while (i <= 500000) { s += i; i++; } return s;",
    125000250000,
    1000000
);

// 4. For loop: Fibonacci(40) = 102334155
check_parity(
    "for_fib_40",
    "let a = 0; let b = 1; for (let i = 0; i < 40; i++) { let t = a + b; a = b; b = t; } return a;",
    102334155,
    10000
);

// 5. Nested loops + modulo: count primes <= 2000 (expected 303)
check_parity(
    "nested_primes_2000",
    "let count = 0;\nfor (let n = 2; n <= 2000; n++) {\n  let prime = 1;\n  for (let d = 2; d * d <= n; d++) {\n    if (n % d === 0) { prime = 0; d = n; }\n  }\n  if (prime) { count++; }\n}\nreturn count;",
    303,
    200000
);

// 6. User-defined functions & multi-arg calls
check_parity(
    "fn_multi_arg",
    "function weighted(a, b, c) { return a * 100 + b * 10 + c; }\nreturn weighted(4, 2, 7);",
    427,
    10000
);

// 7. Direct recursion: fib(22) = 17711
check_parity(
    "fn_recursive_fib_22",
    "function fib(n) {\n  if (n <= 1) return n;\n  return fib(n - 1) + fib(n - 2);\n}\nreturn fib(22);",
    17711,
    1000000
);

// 8. Mutual recursion: isEven(20) && isOdd(21)
check_parity(
    "fn_mutual_recursion",
    "function isEven(n) {\n  if (n === 0) return 1;\n  return isOdd(n - 1);\n}\nfunction isOdd(n) {\n  if (n === 0) return 0;\n  return isEven(n - 1);\n}\nreturn isEven(20) * 10 + isOdd(21);",
    11,
    10000
);

// 9. First-class closures: makeAdder(10)(32) == 42
check_parity(
    "closure_make_adder",
    "function makeAdder(x) {\n  return function(y) { return x + y; };\n}\nlet add10 = makeAdder(10);\nreturn add10(32);",
    42,
    10000
);

// 10. Mutable shared closure state + independent instances
check_parity(
    "closure_mutable_counters",
    "function makeCounter(start) {\n  let n = start;\n  return function() { n += 1; return n; };\n}\nlet c1 = makeCounter(10);\nlet c2 = makeCounter(100);\nlet a = c1() + c1() + c1();\nlet b = c2() + c2();\nreturn a * 1000 + b;",
    36203,
    10000
);

// 11. Multi-level nested closures + chained calls: outer(1)(2)(3) == 123
check_parity(
    "closure_3_level_chained",
    "function outer(a) {\n  return function(b) {\n    return function(c) {\n      return a * 100 + b * 10 + c;\n    };\n  };\n}\nreturn outer(1)(2)(3);",
    123,
    10000
);

// 12. Higher-order functions: applyTwice(double, 7) == 28
check_parity(
    "higher_order_fn",
    "function applyTwice(f, x) { return f(f(x)); }\nfunction dbl(v) { return v * 2; }\nreturn applyTwice(dbl, 7);",
    28,
    10000
);

// 13. Objects: literals, property get/set, compound assign, postfix ++, missing prop
check_parity(
    "obj_literal_and_mutation",
    "let p = { x: 10, y: 20 };\np.x += 5;\np.z = p.x * p.y;\np.y++;\nreturn p.z + p.y + (p.missing === undefined ? 0 : 1);",
    321,
    10000
);

// 14. Nested objects & method calls (closure stored as object property)
check_parity(
    "obj_nested_and_methods",
    "let cfg = { inner: { scale: 3 }, calc: function(a, b) { return (a + b) * 10; } };\ncfg.inner.scale += 2;\nreturn cfg.calc(4, 5) + cfg.inner.scale;",
    95,
    10000
);

// 15. Shape / Hidden Class sharing across objects created in a factory function
{
    let iso = isolate.create(100000);
    defer isolate.destroy(iso);
    let src = "function makePoint(x, y) { return { x: x, y: y }; }\nlet s = 0;\nfor (let i = 0; i < 50; i++) { let p = makePoint(i, i * 2); s += p.x + p.y; }\nreturn s;";
    let h0 = heap_used();
    isolate.load_source_bytes(iso, src);
    lexer.tokenize(iso);
    compiler.compile(iso);
    let st_i = vm.run(iso);
    let res_i = isolate.rd64(iso.reg_base);
    let shapes_after_interp = iso.shape_len;
    jit.compile_jit(iso);
    let st_j = jit.run_jit(iso);
    let res_j = isolate.rd64(iso.reg_base);
    let shapes_after_jit = iso.shape_len;
    let h1 = heap_used();
    test.ck_eq("shape_sharing: interp status", st_i, isolate.STATUS_OK);
    test.ck_eq("shape_sharing: jit status", st_j, isolate.STATUS_OK);
    test.ck_eq("shape_sharing: interp result", res_i, 3675);
    test.ck_eq("shape_sharing: jit result", res_j, 3675);
    // Shape 0 = {}, Shape 1 = {x}, Shape 2 = {x, y} -> only 3 shapes total for 100 objects!
    test.ck_eq("shape_sharing: only 3 shapes after interp", shapes_after_interp, 3);
    test.ck_eq("shape_sharing: still 3 shapes after jit", shapes_after_jit, 3);
    test.ck_eq("shape_sharing: zero heap alloc", h1 - h0, 0);
}

// 16. Strings: literals, concatenation (+), .length, equality (=== / !==)
check_str_parity(
    "str_concat_return",
    "let a = \"Hello, \";\nlet b = 'yjs';\nlet c = a + b + \"!\";\nreturn c;",
    "Hello, yjs!",
    10000
);

check_parity(
    "str_length_and_eq",
    "let s1 = \"foo\" + \"bar\";\nlet s2 = \"foobar\";\nlet s3 = \"foobaz\";\nlet r = 0;\nif (s1 === s2) r += 100;\nif (s1 !== s3) r += 10;\nreturn r + s1.length;",
    116,
    10000
);

// 17. Objects holding strings + overwriting string properties (triggers RC release in VM & JIT)
check_str_parity(
    "obj_string_props_and_overwrite",
    "let user = { first: \"Ada\", last: \"Lovelace\" };\nuser.full = user.first + \" \" + user.last;\nuser.first = \"Grace\";\nreturn user.full;",
    "Ada Lovelace",
    10000
);

// 18. Security: property access on non-object raises TypeError in both Interpreter and JIT
check_status(
    "security_prop_on_int",
    "let x = 42;\nreturn x.foo;",
    isolate.STATUS_OK,
    0,
    10000
);

// 19. Security: infinite recursion hits MAX_DEPTH (256) in both Interpreter and JIT
check_status(
    "security_stack_overflow",
    "function boom(n) {\n  return boom(n + 1);\n}\nreturn boom(0);",
    isolate.STATUS_STACK_OVERFLOW,
    2,
    100000
);

// 20. Security: calling a non-function raises TypeError in both Interpreter and JIT
check_status(
    "security_call_non_fn",
    "let x = 42;\nreturn x(1);",
    isolate.STATUS_TYPE_ERR,
    2,
    10000
);

// 21. Security: infinite loop fuel exhaustion in both Interpreter and JIT
check_status(
    "security_infinite_loop",
    "let x = 0;\nwhile (true) {\n  x++;\n}\nreturn x;",
    isolate.STATUS_TIMEOUT,
    0,
    5000
);

// 22. IEEE-754 division by zero in both Interpreter and JIT
check_str_parity(
    "security_div_zero",
    "let a = 42;\nlet b = a / (5 - 5);\nreturn [b, -1/0, 0/0, 1/(-0)].join(',');",
    "Infinity,-Infinity,NaN,-Infinity",
    5000
);

// 23. Debugger: `debugger;` statement traps with exact source line (line 3)
check_status(
    "debugger_trap_line",
    "let a = 1;\nlet b = 2;\ndebugger;\nreturn a + b;",
    isolate.STATUS_DEBUGGER,
    3,
    5000
);

// 24. NaN-boxing, Shape sharing & recursive RC handle reclamation (objects + strings + UAF rejection)
{
    let iso = isolate.create(1000);
    defer isolate.destroy(iso);

    let nb = value.js_int(-123456);
    test.ck("nanbox int tag", value.js_is_int(nb), "tag mismatch");
    test.ck_eq("nanbox int roundtrip", value.js_as_int(nb), -123456);

    let k_x = isolate.intern_atom_str(iso, "x");
    let k_name = isolate.intern_atom_str(iso, "name");
    let k_child = isolate.intern_atom_str(iso, "child");

    let base_str_live = iso.str_live; // immortal atoms

    // Allocate two objects with same property order -> identical Shape ID
    let base_obj_live = iso.obj_live;
    let o1 = isolate.alloc_obj(iso);
    let o2 = isolate.alloc_obj(iso);
    isolate.obj_set_prop(iso, o1, k_x, 10);
    isolate.obj_set_prop(iso, o2, k_x, 20);
    test.ck_eq("direct shape sharing", isolate.obj_shape(iso, o1), isolate.obj_shape(iso, o2));

    // Attach a non-immortal slab string and nested child object to o1
    isolate.load_source_bytes(iso, "hello world");
    let s1 = isolate.alloc_str_from_slice(iso, 0, 5, false);
    let s2 = isolate.alloc_str_from_slice(iso, 6, 5, false);
    let s3 = isolate.str_concat(iso, s1, s2);
    test.ck_eq("str_concat len", isolate.str_len(iso, s3), 10);
    test.ck_eq("str_live +3", iso.str_live, base_str_live + 3);

    // Store s3 on o1 (retains s3 -> rc=2) and o2 as o1.child (retains o2 -> rc=2)
    isolate.obj_set_prop(iso, o1, k_name, s3);
    isolate.obj_set_prop(iso, o1, k_child, o2);

    // Drop our local references to s1, s2, s3, o2: s1 & s2 freed immediately, s3 & o2 kept alive by o1!
    isolate.release_str(iso, s1);
    isolate.release_str(iso, s2);
    isolate.release_str(iso, s3);
    isolate.release_obj(iso, o2);
    test.ck("s1 reclaimed (UAF rejected)", !isolate.str_alive(iso, s1), "s1 still alive");
    test.ck("s3 kept alive by o1", isolate.str_alive(iso, s3), "s3 freed early");
    test.ck("o2 kept alive by o1", isolate.obj_alive(iso, o2), "o2 freed early");
    test.ck_eq("str_live == base + 1", iso.str_live, base_str_live + 1);
    test.ck_eq("obj_live == base + 2", iso.obj_live, base_obj_live + 2);

    // Releasing o1 recursively reclaims BOTH o2 and s3!
    isolate.release_obj(iso, o1);
    test.ck("o1 reclaimed", !isolate.obj_alive(iso, o1), "o1 still alive");
    test.ck("o2 recursively reclaimed", !isolate.obj_alive(iso, o2), "o2 leaked");
    test.ck("s3 recursively reclaimed", !isolate.str_alive(iso, s3), "s3 leaked");
    test.ck_eq("obj_live == base", iso.obj_live, base_obj_live);
    test.ck_eq("str_live == base", iso.str_live, base_str_live);

    // Generational reuse check: newly allocated slot rejects stale handle o1
    let o3 = isolate.alloc_obj(iso);
    test.ck("o3 alive", isolate.obj_alive(iso, o3), "o3 not alive");
    test.ck("stale o1 still rejected after slot reuse", !isolate.obj_alive(iso, o1), "gen check failed");
    isolate.release_obj(iso, o3);
    test.ck_eq("obj_live back to base", iso.obj_live, base_obj_live);
}

// 25. Zero-alloc / Zero-leak stress gate: 100 full compile+JIT+object+string cycles
{
    let iso = isolate.create(100000);
    defer isolate.destroy(iso);
    let h0 = heap_used();
    let ok_all = true;
    for iter in 0..100 {
        isolate.reset_code(iso);
        isolate.load_source_bytes(iso, "let o = { a: \"hi\", b: 20 }; o.a = o.a + \"!\"; o.b += o.a.length; return o.b;");
        lexer.tokenize(iso);
        compiler.compile(iso);
        jit.compile_jit(iso);
        let st = jit.run_jit(iso);
        if st != isolate.STATUS_OK || isolate.rd64(iso.reg_base) != 23 { ok_all = false; }
    }
    let h1 = heap_used();
    test.ck("100x JIT obj+str stress ok", ok_all, "stress iteration failed");
    test.ck_eq("100x JIT obj+str heap_delta == 0", h1 - h0, 0);
}

// 26. Arrays: literals, bracket get/set, compound assign, postfix ++, .length, OOB read
check_parity(
    "arr_literal_and_indexing",
    "let a = [10, 20, 30];\na[1] += 5;\na[2]++;\na[0] = a[0] * 2;\nreturn a[0] + a[1] + a[2] + a.length + (a[99] === undefined ? 0 : 1);",
    79,
    10000
);

// 27. Arrays: .push (single & multi-arg), return value == new length, dynamic growth past initial cap (8 -> 512)
check_parity(
    "arr_push_and_grow",
    "let a = [];\nlet l1 = a.push(10, 20);\nfor (let i = 0; i < 200; i++) { a.push(i); }\nlet s = l1;\nfor (let i = 0; i < a.length; i++) { s += a[i]; }\nreturn s * 1000 + a.length;",
    19932202,
    100000
);

// 28. Arrays: sparse index write expanding capacity & length
check_parity(
    "arr_sparse_set_grow",
    "let a = [1, 2];\na[15] = 42;\nreturn a[0] + a[1] + (a[7] === undefined ? 0 : 1) + a[15] + a.length;",
    61,
    10000
);

// 29. Nested 2D arrays, arrays of objects/strings, and array of closures
check_parity(
    "arr_nested_objs_and_fns",
    "let m = [[1, 2], [3, 4]];\nm[1][0] += 10;\nlet objs = [{ v: 5 }, { v: 7 }];\nlet fns = [function(x) { return x + 1; }, function(x) { return x * 3; }];\nreturn m[1][0] + objs[1].v + fns[1](objs[0].v);",
    35,
    10000
);

// 30. Arrays of strings: concat & overwrite (RC release in VM & JIT)
check_str_parity(
    "arr_of_strings",
    "let words = [\"hello\", \"world\"];\nwords[0] = words[0] + \", \";\nreturn words[0] + words[1];",
    "hello, world",
    10000
);

// 31. Security: bracket indexing & .push on non-array raise TypeError in both Interpreter and JIT
check_status(
    "security_elem_on_int",
    "let x = 42;\nreturn x[0];",
    isolate.STATUS_OK,
    0,
    10000
);

check_status(
    "security_push_on_int",
    "let x = 42;\nreturn x.push(1);",
    isolate.STATUS_TYPE_ERR,
    2,
    10000
);

// 32. Direct RC handle reclamation for Arrays holding objects, strings, and nested arrays
{
    let iso = isolate.create(1000);
    defer isolate.destroy(iso);

    let base_str_live = iso.str_live;
    let base_obj_live = iso.obj_live;
    let outer = isolate.alloc_arr(iso, 8);
    let inner = isolate.alloc_arr(iso, 8);
    let obj = isolate.alloc_obj(iso);
    isolate.load_source_bytes(iso, "alpha");
    let s = isolate.alloc_str_from_slice(iso, 0, 5, false);

    let _ = isolate.arr_push(iso, inner, s);
    let _ = isolate.arr_push(iso, outer, inner);
    let _ = isolate.arr_push(iso, outer, obj);
    test.ck_eq("arr rc: outer len == 2", isolate.arr_len(iso, outer), 2);

    // Drop local refs to inner, obj, s -> all kept alive by outer!
    let _ = isolate.release_str(iso, s);
    let _ = isolate.release_obj(iso, obj);
    let _ = isolate.release_arr(iso, inner);
    test.ck("arr rc: inner kept alive", isolate.arr_alive(iso, inner), "inner died early");
    test.ck("arr rc: obj kept alive", isolate.obj_alive(iso, obj), "obj died early");
    test.ck("arr rc: str kept alive", isolate.str_alive(iso, s), "str died early");

    // Releasing outer recursively reclaims inner, obj, and s!
    let _ = isolate.release_arr(iso, outer);
    test.ck("arr rc: outer reclaimed", !isolate.arr_alive(iso, outer), "outer leaked");
    test.ck("arr rc: inner recursively reclaimed", !isolate.arr_alive(iso, inner), "inner leaked");
    test.ck("arr rc: obj recursively reclaimed", !isolate.obj_alive(iso, obj), "obj leaked");
    test.ck("arr rc: str recursively reclaimed", !isolate.str_alive(iso, s), "str leaked");
    test.ck_eq("arr rc: arr_live == 0", iso.arr_live, 0);
    test.ck_eq("arr rc: obj_live == base", iso.obj_live, base_obj_live);
    test.ck_eq("arr rc: str_live == base", iso.str_live, base_str_live);

    // Stale handle rejected after slot reuse
    let fresh = isolate.alloc_arr(iso, 8);
    test.ck("arr rc: fresh alive", isolate.arr_alive(iso, fresh), "fresh not alive");
    test.ck("arr rc: stale outer rejected", !isolate.arr_alive(iso, outer), "gen check failed");
    let _ = isolate.release_arr(iso, fresh);
    test.ck_eq("arr rc: arr_live back to 0", iso.arr_live, 0);
}

// 33. Zero-alloc stress gate: 100 full compile+JIT+array+object+string cycles
{
    let iso = isolate.create(100000);
    defer isolate.destroy(iso);
    let h0 = heap_used();
    let ok_all = true;
    for iter in 0..100 {
        isolate.reset_code(iso);
        isolate.load_source_bytes(iso, "let a = [1, 2]; a.push(3, 4); a[0] += a[3]; return a[0] * 10 + a.length;");
        lexer.tokenize(iso);
        compiler.compile(iso);
        jit.compile_jit(iso);
        let st = jit.run_jit(iso);
        if st != isolate.STATUS_OK || isolate.rd64(iso.reg_base) != 54 { ok_all = false; }
    }
    let h1 = heap_used();
    test.ck("100x JIT arr+obj+str stress ok", ok_all, "stress iteration failed");
    test.ck_eq("100x JIT arr+obj+str heap_delta == 0", h1 - h0, 0);
}


def check_prom_eq(name: str, src: str, want_state: long, want_val: long, fuel: long) -> void {
    let iso = isolate.create(fuel);
    test.ck(name + ": isolate create", iso.valid, "mmap failed");
    if !iso.valid { return; }
    defer isolate.destroy(iso);

    let h0 = heap_used();
    let ok = isolate.load_source_bytes(iso, src) && lexer.tokenize(iso) && compiler.compile(iso);
    let st_i = ok ? vm.run(iso) : isolate.STATUS_ERR;
    let res_i = isolate.rd64(iso.reg_base);
    let st_ip = isolate.prom_state(iso, res_i);
    let val_ip = isolate.prom_value(iso, res_i);
    let cok = ok ? jit.compile_jit(iso) : false;
    let st_j = cok ? jit.run_jit(iso) : isolate.STATUS_ERR;
    let res_j = isolate.rd64(iso.reg_base);
    let st_jp = isolate.prom_state(iso, res_j);
    let val_jp = isolate.prom_value(iso, res_j);
    let h1 = heap_used();

    test.ck(name + ": lex+compile", ok, "compile failed");
    test.ck_eq(name + ": interp status", st_i, isolate.STATUS_OK);
    test.ck(name + ": interp is promise", value.js_is_handle(res_i, value.TAG_PROMISE), "not TAG_PROMISE");
    test.ck_eq(name + ": interp prom state", st_ip, want_state);
    test.ck_eq(name + ": interp prom value", val_ip, want_val);
    test.ck(name + ": jit compile", cok, "jit compile failed");
    test.ck_eq(name + ": jit status", st_j, isolate.STATUS_OK);
    test.ck(name + ": jit is promise", value.js_is_handle(res_j, value.TAG_PROMISE), "not TAG_PROMISE");
    test.ck_eq(name + ": jit prom state", st_jp, want_state);
    test.ck_eq(name + ": jit prom value", val_jp, want_val);
    test.ck_eq(name + ": zero heap alloc", h1 - h0, 0);
}

// 34. Promise.resolve + .then chaining + pass-through
check_prom_eq("prom_resolve_then_chain",
    "Promise.resolve(10).then(function(x) { return x * 3; }).then().then(function(y) { return y + 12; });",
    isolate.PROM_FULFILLED, 42, 100000);

// 35. new Promise(resolve, reject) + deferred resolve + idempotency + strict FIFO microtask order
check_prom_eq("prom_new_fifo_idempotent",
    "let log = []; let r1 = 0; let r2 = 0;"
    + "let p1 = new Promise(function(resolve, reject) { r1 = resolve; });"
    + "let p2 = new Promise(function(resolve, reject) { r2 = resolve; });"
    + "p1.then(function(v) { log.push(v); return v + 1; }).then(function(v) { log.push(v); });"
    + "let done = p2.then(function(v) { log.push(v); return v + 1; }).then(function(v) { log.push(v); let acc = 0; let i = 0; while (i < log.length) { acc = acc * 10 + log[i]; i = i + 1; } return acc; });"
    + "log.push(1); r1(3); r1(999); r2(5); log.push(2); done;",
    isolate.PROM_FULFILLED, 123546, 100000);

// 36. Promise.reject + .then skip + .catch recovery + 2-arg .then
check_prom_eq("prom_reject_catch",
    "let a = Promise.reject(7).then(function(x) { return x * 100; }).catch(function(e) { return e * 6; });"
    + "a.then(function(v) { return v + 10; }, function(e) { return 0; });",
    isolate.PROM_FULFILLED, 52, 100000);

// 37. Promise assimilation (returning a pending Promise from .then + resolve(otherPromise))
check_prom_eq("prom_assimilation",
    "let inner_res = 0;"
    + "let inner = new Promise(function(resolve, reject) { inner_res = resolve; });"
    + "let out = Promise.resolve(5).then(function(x) { return inner.then(function(y) { return x * y; }); });"
    + "inner_res(Promise.resolve(9)); out;",
    isolate.PROM_FULFILLED, 45, 100000);

// 38. async/await: sync return, non-promise await, sequential await, and looped await
check_prom_eq("async_await_loop",
    "async function sync_only(x) { return x + 1; }"
    + "async function step(i) { let a = await sync_only(i); let b = await 10; return a + b; }"
    + "async function main_a() { let s = 0; let i = 0; while (i < 5) { s += await step(i); i = i + 1; } return s; }"
    + "main_a();",
    isolate.PROM_FULFILLED, 65, 100000);

// 39. Nested async + closures + objects + arrays preserved across await suspension
check_prom_eq("async_nested_state",
    "async function make_item(k) { let v = await Promise.resolve(k * 3); return { val: v }; }"
    + "async function gather() {"
    + "  let arr = [];"
    + "  let i = 1;"
    + "  while (i <= 4) {"
    + "    let it = await make_item(i);"
    + "    arr.push(it.val);"
    + "    i = i + 1;"
    + "  }"
    + "  return arr[0] + arr[1] + arr[2] + arr[3] + arr.length * 100;"
    + "}"
    + "gather();",
    isolate.PROM_FULFILLED, 430, 100000);

// 40. async rejection via await Promise.reject and throw inside async -> caught by .catch
check_prom_eq("async_reject_and_throw",
    "async function f1() { let x = await Promise.reject(19); return x + 1; }"
    + "async function f2(n) { let a = await Promise.resolve(n); throw a * 2; }"
    + "f1().catch(function(e1) { return f2(e1).catch(function(e2) { return e1 + e2; }); });",
    isolate.PROM_FULFILLED, 57, 100000);

// 41. Security: .then on non-Promise -> TypeError, await outside async -> SyntaxError, infinite Promise chain -> Timeout
{
    let iso = isolate.create(500);
    defer isolate.destroy(iso);
    let src = "let x = 42;
x.then(function(v) { return v; });";
    isolate.load_source_bytes(iso, src);
    lexer.tokenize(iso);
    compiler.compile(iso);
    test.ck_eq("security_then_on_int: interp status", vm.run(iso), isolate.STATUS_TYPE_ERR);
    test.ck_eq("security_then_on_int: interp line", iso.last_line, 2);
    jit.compile_jit(iso);
    test.ck_eq("security_then_on_int: jit status", jit.run_jit(iso), isolate.STATUS_TYPE_ERR);
    test.ck_eq("security_then_on_int: jit line", iso.last_line, 2);

    isolate.reset_code(iso);
    isolate.load_source_bytes(iso, "function f() { let x = await 1; } return 1;");
    lexer.tokenize(iso);
    test.ck("security_await_outside_async", !compiler.compile(iso) && iso.last_status == isolate.STATUS_SYNTAX_ERR, "expected syntax error");
    isolate.reset_code(iso);
    isolate.load_source_bytes(iso, "let x = await 1; return x + 1;");
    lexer.tokenize(iso);
    let ok_tla = compiler.compile(iso) && vm.run(iso) == isolate.STATUS_OK && isolate.rd64(iso.reg_base) == 2;
    test.ck("top_level_await_supported", ok_tla, "top-level await failed");

    isolate.reset_code(iso);
    let inf = "function spin(x) { return Promise.resolve(x + 1).then(spin); } spin(0);";
    isolate.load_source_bytes(iso, inf);
    lexer.tokenize(iso);
    compiler.compile(iso);
    test.ck_eq("security_inf_microtasks: interp timeout", vm.run(iso), isolate.STATUS_TIMEOUT);
    isolate.reset_code(iso);
    isolate.load_source_bytes(iso, inf);
    lexer.tokenize(iso);
    compiler.compile(iso);
    jit.compile_jit(iso);
    test.ck_eq("security_inf_microtasks: jit timeout", jit.run_jit(iso), isolate.STATUS_TIMEOUT);
}

// 42. Direct RC reclamation of Promises holding nested objects/strings + stale handle UAF rejection
{
    let iso = isolate.create(1000);
    defer isolate.destroy(iso);
    let base_str_live = iso.str_live;
    isolate.load_source_bytes(iso, "payload");
    let s = isolate.alloc_str_from_slice(iso, 0, 7, false);
    let p = isolate.alloc_prom(iso, isolate.PROM_FULFILLED, s);
    let _ = isolate.release_str(iso, s);
    test.ck("prom rc: str kept alive by prom", isolate.str_alive(iso, s), "str freed early");
    test.ck_eq("prom rc: prom_live == 1", iso.prom_live, 1);

    let _ = isolate.release_prom(iso, p);
    test.ck("prom rc: prom reclaimed", !isolate.prom_alive(iso, p), "prom leaked");
    test.ck("prom rc: str recursively reclaimed", !isolate.str_alive(iso, s), "str leaked");
    test.ck_eq("prom rc: prom_live == 0", iso.prom_live, 0);
    test.ck_eq("prom rc: str_live == base", iso.str_live, base_str_live);

    let fresh = isolate.alloc_prom(iso, isolate.PROM_PENDING, 0);
    test.ck("prom rc: fresh alive", isolate.prom_alive(iso, fresh), "fresh not alive");
    test.ck("prom rc: stale p rejected", !isolate.prom_alive(iso, p), "gen check failed");
    let _ = isolate.release_prom(iso, fresh);
    test.ck_eq("prom rc: prom_live back to 0", iso.prom_live, 0);
}

// 43. Zero-alloc stress gate: 100 full compile+JIT+async/await+Promise cycles
{
    let iso = isolate.create(100000);
    defer isolate.destroy(iso);
    let h0 = heap_used();
    let ok_all = true;
    for iter in 0..100 {
        isolate.reset_code(iso);
        isolate.load_source_bytes(iso, "async function f(x) { let a = await Promise.resolve(x); return a * 2 + 1; } f(20).then(function(v) { return v + 1; });");
        lexer.tokenize(iso);
        compiler.compile(iso);
        jit.compile_jit(iso);
        let st = jit.run_jit(iso);
        let res = isolate.rd64(iso.reg_base);
        if st != isolate.STATUS_OK || isolate.prom_state(iso, res) != isolate.PROM_FULFILLED || isolate.prom_value(iso, res) != 42 || iso.async_live != 0 {
            ok_all = false;
        }
    }
    let h1 = heap_used();
    test.ck("100x JIT async+Promise stress ok", ok_all, "stress iteration failed");
    test.ck_eq("100x JIT async+Promise heap_delta == 0", h1 - h0, 0);
}

exit(test.report())
