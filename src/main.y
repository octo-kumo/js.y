// src/main.y — CLI entrypoint for yjs (Phase 1: --gc=never, W^X x86-64 JIT + bytecode VM).

import std.fs;
import module_loader;
import value;
import isolate;
import lexer;
import compiler;
import vm;
import jit;
import ops;
import bigint;

def status_name(st: long) -> str {
    if st == isolate.STATUS_OK { return "OK" }
    if st == isolate.STATUS_TIMEOUT { return "TIMEOUT (fuel exhausted)" }
    if st == isolate.STATUS_DIV_ZERO { return "DIV_ZERO" }
    if st == isolate.STATUS_DEBUGGER { return "DEBUGGER trap" }
    if st == isolate.STATUS_SYNTAX_ERR { return "SYNTAX_ERR" }
    if st == isolate.STATUS_OOM { return "OOM (slab limit)" }
    if st == isolate.STATUS_STACK_OVERFLOW { return "RangeError: Maximum call stack size exceeded" }
    if st == isolate.STATUS_TYPE_ERR { return "TypeError: invalid operation on value" }
    if st == isolate.STATUS_RANGE_ERR { return "RangeError: invalid argument" }
    if st == isolate.STATUS_REF_ERR { return "ReferenceError: invalid reference" }
    if st == isolate.STATUS_URI_ERR { return "URIError: invalid URI" }
    "ERR"
}

def print_val(iso: isolate.Isolate, v: long) -> void {
    if value.js_is_handle(v, value.TAG_STR) {
        region { print("\"", isolate.str_to_y(iso, v), "\""); }
    } else if value.js_is_handle(v, value.TAG_OBJ) {
        print("[Object shape#", isolate.obj_shape(iso, v), "]");
    } else if value.js_is_handle(v, value.TAG_ARR) {
        print("[Array len=", isolate.arr_len(iso, v), "]");
    } else if value.js_is_handle(v, value.TAG_PROMISE) {
        let pst = isolate.prom_state(iso, v);
        if pst == isolate.PROM_PENDING {
            print("[Promise pending]");
        } else if pst == isolate.PROM_FULFILLED {
            print("[Promise fulfilled: ");
            self(iso, isolate.prom_value(iso, v));
            print("]");
        } else {
            print("[Promise rejected: ");
            self(iso, isolate.prom_value(iso, v));
            print("]");
        }
    } else if value.js_is_handle(v, value.TAG_CLOSURE) {
        print("[Function]");
    } else if value.js_is_number(v) {
        let sp = ops.format_number_to_slab(iso, v);
        region { print(isolate.str_to_y(iso, sp)); }
        let _ = isolate.release_str(iso, sp);
    } else if value.js_is_bigint(v) {
        let sp = bigint.to_string(iso, v);
        region { print(isolate.str_to_y(iso, sp), "n"); }
        if value.js_is_handle(sp, value.TAG_STR) { let _ = isolate.release_str(iso, sp); }
    } else if v == value.TAG_UNDEF {
        print("undefined");
    } else if v == value.TAG_NULL {
        print("null");
    } else if (v & value.TAG_MASK) == value.TAG_BOOL {
        print((v & 1) != 0 ? "true" : "false");
    } else {
        print(v);
    }
}

def load_file_into_iso(iso: isolate.Isolate, path: str) -> bool {
    let ok = false;
    region {
        match fs.read_text(path, isolate.SRC_CAP - 1) {
            { value: txt } => {
                if module_loader.has_module_syntax(txt) {
                    let errbox: [str; 1] = [""; 1];
                    let expanded = module_loader.expand_main(path, txt, errbox);
                    if expanded == "" {
                        eprintln("yjs: module error: ", errbox[0]);
                        ok = false;
                    } else {
                        ok = isolate.load_source_bytes(iso, expanded);
                    }
                } else {
                    ok = isolate.load_source_bytes(iso, txt);
                }
            },
            { error: e } => {
                eprintln("yjs: failed to read '", path, "' (", e.operation, " ", e.code, ")");
                ok = false;
            }
        }
    }
    ok
}

def print_usage() -> void {
    eprintln("usage: yjs [--no-jit | --jit | --bench] [--fuel N] [--allow-read=DIR] [--allow-write=DIR] [--allow-net=HOST[:PORT]] (-e CODE | FILE)");
}

def main(args: [str]) -> long {
    let mode = 1; // 0 = interp, 1 = jit (default), 2 = bench
    let fuel = 10000000;
    let inline_code = "";
    let has_inline = false;
    let file_path = "";
    isolate.cap_clear_requests();
    isolate.tls_ca_clear();
    module_loader.clear_roots();

    let i = 1;
    while i < len(args) {
        let a = args[i];
        if a == "--no-jit" {
            mode = 0;
        } else if a == "--jit" {
            mode = 1;
        } else if a == "--bench" {
            mode = 2;
        } else if a == "--fuel" && i + 1 < len(args) {
            i++;
            fuel = (args[i] to long) ?? fuel;
        } else if a.starts_with("--allow-read=") {
            if isolate.cap_add_request_arg(isolate.CAP_KIND_READ, a, 13) != 0 {
                eprintln("yjs: invalid --allow-read path (must be an absolute path, no NUL)");
                return 2
            }
            module_loader.add_read_flag(a);
        } else if a.starts_with("--allow-write=") {
            if isolate.cap_add_request_arg(isolate.CAP_KIND_WRITE, a, 14) != 0 {
                eprintln("yjs: invalid --allow-write path (must be an absolute path, no NUL)");
                return 2
            }
        } else if a.starts_with("--tls-ca=") {
            if isolate.tls_ca_set_arg(a, 9) != 0 {
                eprintln("yjs: invalid --tls-ca path (must be an absolute path, no NUL)");
                return 2
            }
        } else if a.starts_with("--allow-net=") {
            if isolate.cap_add_request_arg(isolate.CAP_KIND_NET, a, 12) != 0 {
                eprintln("yjs: invalid --allow-net rule (use HOST[:PORT] or HOST:*)");
                return 2
            }
        } else if a == "-e" && i + 1 < len(args) {
            i++;
            inline_code = args[i];
            has_inline = true;
        } else if a == "-h" || a == "--help" {
            print_usage();
            return 0
        } else {
            file_path = a;
        }
        i++;
    }

    if !has_inline && len(file_path) == 0 {
        print_usage();
        return 2
    }
    if !has_inline {
        module_loader.set_entry(file_path);
    }
    let iso = isolate.create(fuel);
    if !iso.valid {
        eprintln("yjs: failed to map isolate slabs");
        return 1
    }
    defer isolate.destroy(iso);

    let loaded = has_inline ? isolate.load_source_bytes(iso, inline_code) : load_file_into_iso(iso, file_path);
    if !loaded { return 1 }

    let h0 = heap_used();
    if !lexer.tokenize(iso) || !compiler.compile(iso) {
        eprintln("yjs: ", status_name(iso.last_status), " at line ", iso.last_line, ", col ", iso.last_col);
        return 1
    }

    if mode == 0 {
        let t0 = clock_us();
        let st = vm.run(iso);
        let dt = clock_us() - t0;
        let h1 = heap_used();
        if st != isolate.STATUS_OK {
            eprintln("yjs: ", status_name(st), " at line ", iso.last_line, ", col ", iso.last_col);
            return 1
        }
        print_val(iso, isolate.rd64(iso.reg_base));
        println("  [interp ", dt, " us, shapes=", iso.shape_len, ", objs=", iso.obj_live, ", strs=", iso.str_live, ", heap_delta=", h1 - h0, "]");
        return 0
    }

    if mode == 1 {
        let tc0 = clock_us();
        if !jit.compile_jit(iso) {
            eprintln("yjs: JIT compile failed (", status_name(iso.last_status), ")");
            return 1
        }
        let dt_c = clock_us() - tc0;
        let tr0 = clock_us();
        let st = jit.run_jit(iso);
        let dt_r = clock_us() - tr0;
        let h1 = heap_used();
        if st != isolate.STATUS_OK {
            eprintln("yjs: ", status_name(st), " at line ", iso.last_line, ", col ", iso.last_col);
            return 1
        }
        print_val(iso, isolate.rd64(iso.reg_base));
        println("  [jit compile=", dt_c, " us, run=", dt_r, " us, code=", iso.jit_len, " B, shapes=", iso.shape_len, ", heap_delta=", h1 - h0, "]");
        return 0
    }

    // --bench: compare Interpreter vs Baseline x86-64 JIT
    let ti0 = clock_us();
    let st_i = vm.run(iso);
    let dt_i = clock_us() - ti0;
    let res_i = isolate.rd64(iso.reg_base);

    let tc0 = clock_us();
    let cok = jit.compile_jit(iso);
    let dt_c = clock_us() - tc0;
    let tj0 = clock_us();
    let st_j = cok ? jit.run_jit(iso) : isolate.STATUS_ERR;
    let dt_j = clock_us() - tj0;
    let res_j = isolate.rd64(iso.reg_base);
    let h1 = heap_used();

    print("interp: status=", status_name(st_i), " result=");
    print_val(iso, res_i);
    println(" time=", dt_i, " us");
    print("jit:    status=", status_name(st_j), " result=");
    print_val(iso, res_j);
    println(" compile=", dt_c, " us run=", dt_j, " us code=", iso.jit_len, " B shapes=", iso.shape_len);
    println("heap_delta=", h1 - h0);
    let eq = (value.js_is_handle(res_i, value.TAG_STR) && value.js_is_handle(res_j, value.TAG_STR))
        ? isolate.str_eq(iso, res_i, res_j)
        : (res_i == res_j);
    st_i == isolate.STATUS_OK && st_j == isolate.STATUS_OK && eq ? 0 : 1
}

exit(main(argv()))
