// src/vm.y — Zero-alloc register bytecode interpreter with call frames,
// recursion depth guard, closures, Shape/Hidden Class objects, RC strings,
// fuel guard, and source-map diagnostics.

import value;
import isolate;
import compiler;
// Monomorphic inline cache for OP_GET_PROP on ordinary objects with inline slots.
const IC_CAP = 32768;
const IC_USED_CAP = 4096;
let IC_SHAPE: [long; 32768] = [0; 32768];
let IC_SLOT: [long; 32768] = [0; 32768];
let IC_USED: [long; 4096] = [0; 4096];
let IC_USED_N = 0;
let IC_HITS = 0;
let IC_MISSES = 0;

def ic_clear() noalloc -> void {
    for i in 0..IC_USED_N {
        let pc = IC_USED[i];
        if pc >= 0 && pc < IC_CAP { IC_SHAPE[pc] = 0; IC_SLOT[pc] = 0; }
    }
    IC_USED_N = 0;
}

import ops;
import builtins;
import native_ids;
import std.math as math;

export { run, record_loc, run_begin, run_until, run_resume, run_resume_multi, run_finish, run_abort,
         run_get_fuel, run_set_fuel, run_paused_env, run_paused_env_depth, jit_ic_shape_addr, jit_ic_slot_addr };

let VM_FUEL = 0;
let VM_PAUSE_PC = -1;
let VM_PAUSE_SKIP = 0;
let VM_PAUSED_ENV = 0;
let VM_PAUSED_ENV_DEPTH = 0;
let VM_KEEP_START_ENV = false;
const NATIVE_ITER_NEXT = 9000;

def record_loc(iso: isolate.Isolate, pc: long) noalloc -> void {
    iso.last_pc = pc;
    if pc >= 0 && pc < iso.bc_len {
        let loc = isolate.rd64(iso.srcmap_base + pc * 8);
        iso.last_line = (loc >> 32) & 0xffffffff;
        iso.last_col  = loc & 0xffffffff;
    }
}

def reg_get(frame_ptr: long, r: long) noalloc -> long {
    isolate.rd64(frame_ptr + r * 8)
}

def reg_set(frame_ptr: long, r: long, v: long) noalloc -> void {
    isolate.wr64(frame_ptr + r * 8, v);
}

let CHBUF: [byte; 8] = [0; 8];

def elem_index_from_value(iso: isolate.Isolate, keyv: long) noalloc -> long {
    if value.js_is_int(keyv) { return value.js_as_int(keyv) }
    if value.js_is_double(keyv) {
        let f = value.js_to_f64(keyv);
        if math_is_whole_nonneg(f) { return f as long }
        return -1
    }
    if value.js_is_handle(keyv, value.TAG_STR) {
        let f = ops.parse_number_string(iso, keyv);
        if f >= 0.0 && f <= 2147483647.0 && f == (f as long as float) { return f as long }
        return -1
    }
    return -1
}

def math_is_whole_nonneg(f: float) noalloc -> bool {
    if !(f >= 0.0) { return false }
    if f > 2147483647.0 { return false }
    let t = f as long;
    (t as float) == f
}

def char_unit_string(iso: isolate.Isolate, cu: long) noalloc -> long {
    let n = 0;
    if cu < 0 { return value.js_undef() }
    if cu < 0x80 {
        CHBUF[0] = cu as byte; n = 1;
    } else if cu < 0x800 {
        CHBUF[0] = (0xc0 | (cu >> 6)) as byte;
        CHBUF[1] = (0x80 | (cu & 0x3f)) as byte;
        n = 2;
    } else {
        CHBUF[0] = (0xe0 | (cu >> 12)) as byte;
        CHBUF[1] = (0x80 | ((cu >> 6) & 0x3f)) as byte;
        CHBUF[2] = (0x80 | (cu & 0x3f)) as byte;
        n = 3;
    }
    isolate.alloc_str_bytes(iso, ptr_addr(&CHBUF[0]), n, false)
}

def get_prop_by_key(iso: isolate.Isolate, recv: long, key: long) noalloc -> long {
    if value.js_is_handle(recv, value.TAG_ARR) {
        if key >= 0 && key == isolate.ATOM_LENGTH { return value.js_from_int(isolate.arr_len(iso, recv)) }
        let idx = elem_index_from_value(iso, isolate.key_to_value(iso, key));
        if idx >= 0 { return isolate.arr_get(iso, recv, idx) }
        let exp = isolate.arr_expando(iso, recv, false);
        if exp != 0 && isolate.obj_has_own(iso, exp, key) { return isolate.obj_get_prop(iso, exp, key) }
        let ap = isolate.intr_get(iso, isolate.INTR_ARR_PROTO);
        if ap != 0 { return get_prop_by_key(iso, ap, key) }
        return value.js_undef()
    }
    if value.js_is_handle(recv, value.TAG_CLOSURE) {
        if isolate.closure_alive(iso, recv) {
            let sh = isolate.closure_obj(iso, recv);
            if sh != 0 && isolate.obj_has_own(iso, sh, key) {
                return isolate.obj_get_prop(iso, sh, key)
            }
            let par = isolate.closure_parent(iso, recv);
            if par != 0 { return get_prop_by_key(iso, par, key) }
        }
        if isolate.closure_alive(iso, recv) && (isolate.closure_flags(iso, recv) & isolate.CLO_FLAG_NATIVE) != 0 {
            let fid = isolate.closure_fn_id(iso, recv);
            let sh0 = isolate.closure_obj(iso, recv);
            if !value.js_is_handle(sh0, value.TAG_OBJ)
                && (key == isolate.intern_atom_str(iso, "name") || key == isolate.intern_atom_str(iso, "length")) {
                let mv = builtins.native_fn_meta_get(iso, fid, key == isolate.intern_atom_str(iso, "length"), recv);
                if !value.js_is_undef(mv) { return mv }
            }
        }
        let fp = isolate.intr_get(iso, isolate.INTR_FUN_PROTO);
        if fp != 0 { return get_prop_by_key(iso, fp, key) }
        return value.js_undef()
    }
    if value.js_is_handle(recv, value.TAG_PROMISE) {
        let exp = isolate.prom_expando(iso, recv, false);
        if exp != 0 && isolate.obj_has_own(iso, exp, key) { return isolate.obj_get_prop(iso, exp, key) }
        let pp = isolate.prom_proto(iso, recv);
        if pp != 0 { return get_prop_by_key(iso, pp, key) }
        return value.js_undef()
    }
    return isolate.obj_get_prop(iso, recv, key)
}

def get_prop_value(iso: isolate.Isolate, recv: long, key: long) noalloc -> long {
    get_prop_by_key(iso, recv, key)
}

def set_prop_value(iso: isolate.Isolate, recv: long, key: long, val: long) noalloc -> bool {
    if value.js_is_handle(recv, value.TAG_ARR) {
        if key >= 0 && key == isolate.ATOM_LENGTH {
            let n = ops.to_number(iso, val);
            if !value.js_is_number(n) { iso.last_status = isolate.STATUS_TYPE_ERR; return false }
            let nl = value.js_as_int(value.js_number(value.js_to_f64(n)));
            if !isolate.arr_set_len_checked(iso, recv, nl) { iso.last_status = isolate.STATUS_TYPE_ERR; return false }
            return true
        }
        let exp = isolate.arr_expando(iso, recv, true);
        if exp == 0 { return false }
        return isolate.obj_set_prop(iso, exp, key, val)
    }
    if value.js_is_handle(recv, value.TAG_STR) {
        iso.last_status = isolate.STATUS_TYPE_ERR;
        return false
    }
    if value.js_is_handle(recv, value.TAG_CLOSURE) {
        let sh = isolate.closure_obj(iso, recv);
        if sh != 0 { return isolate.obj_set_prop(iso, sh, key, val) }
        return true
    }
    if value.js_is_handle(recv, value.TAG_PROMISE) {
        let exp = isolate.prom_expando(iso, recv, true);
        if exp == 0 { return false }
        return isolate.obj_set_prop(iso, exp, key, val)
    }
    if value.js_is_null(recv) || value.js_is_undef(recv) {
        iso.last_status = isolate.STATUS_TYPE_ERR;
        return false
    }
    isolate.obj_set_prop(iso, recv, key, val)
}

def get_elem_value(iso: isolate.Isolate, recv: long, keyv: long) noalloc -> long {
    if value.js_is_handle(recv, value.TAG_ARR) {
        let idx = elem_index_from_value(iso, keyv);
        if idx >= 0 { return isolate.arr_get(iso, recv, idx) }
        let key = ops.op_key(iso, keyv);
        if key >= 0 && key == isolate.ATOM_LENGTH { return value.js_from_int(isolate.arr_len(iso, recv)) }
        let ap = isolate.intr_get(iso, isolate.INTR_ARR_PROTO);
        if ap != 0 { return get_prop_by_key(iso, ap, key) }
        return value.js_undef()
    }
    if value.js_is_handle(recv, value.TAG_STR) {
        let idx = elem_index_from_value(iso, keyv);
        if idx >= 0 {
            let cu = isolate.str_char_code_at(iso, recv, idx);
            if cu < 0 { return value.js_undef() }
            return char_unit_string(iso, cu)
        }
        let key = ops.op_key(iso, keyv);
        return isolate.obj_get_prop(iso, recv, key)
    }
    if value.js_is_handle(recv, value.TAG_CLOSURE) || value.js_is_handle(recv, value.TAG_OBJ)
        || value.js_is_handle(recv, value.TAG_PROMISE) {
        let key = ops.op_key(iso, keyv);
        return get_prop_value(iso, recv, key)
    }
    if value.js_is_null(recv) || value.js_is_undef(recv) {
        iso.last_status = isolate.STATUS_TYPE_ERR;
        return 0
    }
    let key = ops.op_key(iso, keyv);
    isolate.obj_get_prop(iso, recv, key)
}

def set_elem_value(iso: isolate.Isolate, recv: long, keyv: long, val: long) noalloc -> bool {
    if value.js_is_handle(recv, value.TAG_ARR) {
        let idx = elem_index_from_value(iso, keyv);
        if idx >= 0 {
            if !isolate.arr_set(iso, recv, idx, val) {
                if iso.last_status == isolate.STATUS_OK { iso.last_status = isolate.STATUS_TYPE_ERR; }
                return false
            }
            return true
        }
        let key = ops.op_key(iso, keyv);
        if key >= 0 && key == isolate.ATOM_LENGTH {
            let nl = ops.to_number(iso, val);
            if !value.js_is_number(nl) { iso.last_status = isolate.STATUS_TYPE_ERR; return false }
            return isolate.arr_set_len(iso, recv, value.js_as_int(value.js_number(value.js_to_f64(nl))))
        }
        // Custom array properties are not stored on the array slab; accept silently.
        return true
    }
    if value.js_is_handle(recv, value.TAG_STR) {
        iso.last_status = isolate.STATUS_TYPE_ERR;
        return false
    }
    let key = ops.op_key(iso, keyv);
    set_prop_value(iso, recv, key, val)
}

def make_closure_from_fn(iso: isolate.Isolate, fn_id: long, env: long, extra_flags: long) noalloc -> long {
    // fn_slab flags: bit0 has_nested, bit1 async, bit2 generator, bit3 arrow,
    // bit4 non-constructible, bit5 method, bit6 class ctor, bit7 derived ctor.
    let fflags = isolate.rd64(iso.fn_base + fn_id * isolate.FN_STRIDE + 24);
    let flags = extra_flags;
    if (fflags & 2) != 0 { flags = flags | isolate.CLO_FLAG_ASYNC; }
    if (fflags & 4) != 0 { flags = flags | isolate.CLO_FLAG_GENERATOR; }
    if (fflags & 8) != 0 { flags = flags | isolate.CLO_FLAG_ARROW; }
    if (fflags & 16) == 0 && (flags & (isolate.CLO_FLAG_ARROW | isolate.CLO_FLAG_GENERATOR)) == 0 {
        flags = flags | isolate.CLO_FLAG_CONSTRUCT;
    }
    if (fflags & 32) != 0 { flags = flags | isolate.CLO_FLAG_METHOD; }
    if (fflags & 64) != 0 { flags = flags | isolate.CLO_FLAG_CLASS_CTOR; }
    if (fflags & 128) != 0 { flags = flags | isolate.CLO_FLAG_STRICT; }
    let ch = isolate.alloc_closure_flags(iso, fn_id, env, flags);
    if ch != 0 {
        if (flags & isolate.CLO_FLAG_ASYNC) != 0 && (flags & isolate.CLO_FLAG_GENERATOR) != 0 {
            isolate.closure_set_parent(iso, ch, isolate.intr_get(iso, isolate.INTR_ASYNC_GEN_FUN_PROTO));
        } else if (flags & isolate.CLO_FLAG_ASYNC) != 0 {
            isolate.closure_set_parent(iso, ch, isolate.intr_get(iso, isolate.INTR_ASYNC_FUN_PROTO));
        }
    }
    ch
}

def alloc_call_args(iso: isolate.Isolate, frame_ptr: long, base: long, argc: long) noalloc -> long {
    let arr = isolate.alloc_arr(iso, argc < 8 ? 8 : argc);
    if arr == 0 { return 0 }
    for i in 0..argc {
        let _ = isolate.arr_push(iso, arr, reg_get(frame_ptr, base + i));
    }
    arr
}

def call_native_value(iso: isolate.Isolate, fn_id: long, callee: long, this_val: long, args: long, is_construct: bool) noalloc -> long {
    if fn_id == NATIVE_ITER_NEXT {
        let env = isolate.closure_env(iso, callee);
        let src = isolate.env_get(iso, env, 0, 0);
        let idx_v = isolate.env_get(iso, env, 0, 1);
        let idx = value.js_as_int(idx_v);
        let kv = isolate.env_get(iso, env, 0, 2);
        let kind = value.js_is_int(kv) ? value.js_as_int(kv) : 0;
        isolate.env_set(iso, env, 0, 1, value.js_from_int(idx + 1));
        return finish_iterator_step(iso, src, idx, kind)
    }
    if is_construct && ((fn_id >= 500 && fn_id <= 534) || (fn_id >= 620 && fn_id <= 633) || fn_id == native_ids.N_CTOR_AGGREGATE_ERROR || fn_id == native_ids.N_HEADERS_CTOR) {
        return builtins.construct_native(iso, fn_id, args)
    }
    builtins.call_native(iso, fn_id, this_val, args)
}

let CB_REGS: [long; 131072] = [0; 131072];
let CB_META: [long; 163840] = [0; 163840];
let CB_DEPTH = 0;
let VM_ENTRY_THIS = 0;
let VM_ENTRY_CLO = 0;
let VM_ENTRY_ARGC = 0;
let VM_SPECIAL_HANDLED = false;
let VM_SPECIAL_RESULT = 0;
let VM_EVAL_FORBID_ATOM = -1;
let VM_WITH_STACK: [long; 64] = [0; 64];
let VM_WITH_TOP = 0;
let VM_SUPER_PROMISE_OBJ = 0;
let VM_PARAM_ONLY = false;
const NATIVE_BOUND_CALL = 9001;
let VM_CURRENT_GEN = -1;
let VM_GEN_STOPPED = false;
let VM_GEN_DONE = false;
let VM_GEN_VALUE = 0;
let VM_GEN_AWAITING = false;
let VM_GEN_AWAIT_PROM = 0;
let VM_ENTRY_ENV_DEPTH = 0;
let VM_ENTRY_DEPTH = 0;
let VM_GC_TICK = 0;
let VM_GC_HIGH = 6000;
const GEN_CLOSURE = 24;
const GEN_ENV = 32;
const GEN_PC = 40;
const GEN_DST = 48;
const GEN_THIS = 56;
const GEN_ARGC = 64;
const GEN_STATE = 72;
const GEN_VALUE = 80;
const GEN_ENV_DEPTH = 88;
const GEN_FLAGS = 112;
const GEN_SUSP_PC = 120;
const GEN_DELEG = 112;
const GEN_REGS = 128;
const GF_KIND_MASK = 15;
const GF_PHASE_SHIFT = 4;
const GF_PHASE_MASK = 15;
const GF_RESUME_SHIFT = 8;
const GF_KIND_SEQ = 1;
const GF_KIND_ITER = 2;
const GF_KIND_ASYNC_ITER = 3;
const GF_PHASE_YIELDED = 1;
const GF_PHASE_AWAIT_NEXT = 2;
const GF_PHASE_AWAIT_THROW = 3;
const GF_PHASE_AWAIT_RETURN = 4;
const GF_PHASE_AWAIT_CLOSE = 5;
const GF_PHASE_AWAIT_YIELD = 6;
const GF_PHASE_AWAIT_RETURN_UNDEF = 7;

def vm_generator_prologue(iso: isolate.Isolate, gidx: long, active_depth: long) noalloc -> bool {
    if CB_DEPTH >= 8 { raise_error_cstr(iso, 2, "generator recursion too deep"); return false }
    let gp = iso.gen_base + gidx * isolate.GEN_STRIDE;
    let fn_id = isolate.rd64(gp + 16);
    let start_pc = isolate.rd64(iso.fn_base + fn_id * isolate.FN_STRIDE + 0);
    let env = isolate.rd64(gp + GEN_ENV);
    let this_v = isolate.rd64(gp + GEN_THIS);
    let clo = isolate.rd64(gp + GEN_CLOSURE);
    let argc = isolate.rd64(gp + GEN_ARGC);
    let reg_save = CB_DEPTH * 16384;
    let meta_save = CB_DEPTH * 20480;
    if active_depth >= 0 {
        let nregs = (active_depth + 1) * 64;
        for i in 0..nregs { CB_REGS[reg_save + i] = isolate.rd64(iso.reg_base + i * 8); }
        let nmeta = active_depth * 10;
        for i in 0..nmeta { CB_META[meta_save + i] = isolate.rd64(iso.frame_base + i * 8); }
    }
    let prev_this = VM_ENTRY_THIS;
    let prev_clo = VM_ENTRY_CLO;
    let prev_argc = VM_ENTRY_ARGC;
    let prev_end = VM_ENTRY_ENV_DEPTH;
    let prev_gen = VM_CURRENT_GEN;
    for i in 0..64 { reg_set(iso.reg_base, i, isolate.rd64(gp + GEN_REGS + i * 8)); }
    VM_ENTRY_THIS = this_v;
    VM_ENTRY_CLO = clo;
    VM_ENTRY_ARGC = argc;
    VM_ENTRY_ENV_DEPTH = 0;
    VM_ENTRY_DEPTH = 0;
    VM_CURRENT_GEN = gidx;
    VM_GEN_STOPPED = false;
    VM_GEN_DONE = false;
    VM_PARAM_ONLY = true;
    CB_DEPTH++;
    let st = run_from(iso, start_pc, env);
    CB_DEPTH--;
    VM_PARAM_ONLY = false;
    VM_CURRENT_GEN = prev_gen;
    VM_ENTRY_THIS = prev_this;
    VM_ENTRY_CLO = prev_clo;
    VM_ENTRY_ARGC = prev_argc;
    VM_ENTRY_ENV_DEPTH = prev_end;
    if active_depth >= 0 {
        let nregs = (active_depth + 1) * 64;
        for i in 0..nregs { isolate.wr64(iso.reg_base + i * 8, CB_REGS[reg_save + i]); }
        let nmeta = active_depth * 10;
        for i in 0..nmeta { isolate.wr64(iso.frame_base + i * 8, CB_META[meta_save + i]); }
    }
    if iso.has_exc { return false }
    if st != isolate.STATUS_OK {
        raise_error_cstr(iso, 1, "parameter initialization failed");
        return false
    }
    true
}

def vm_alloc_generator_call(iso: isolate.Isolate, callee: long, this_val: long, args_arr: long, active_depth: long) noalloc -> long {
    let fn_id = isolate.closure_fn_id(iso, callee);
    let cflags = isolate.closure_flags(iso, callee);
    let env = isolate.closure_env(iso, callee);
    let gidx = isolate.alloc_gen_frame(iso);
    if gidx < 0 {
        raise_error_cstr(iso, 2, "out of memory");
        return 0
    }
    let gp = iso.gen_base + gidx * isolate.GEN_STRIDE;
    let gpc = isolate.rd64(iso.fn_base + fn_id * isolate.FN_STRIDE + 0);
    isolate.wr64(gp + 16, fn_id);
    isolate.wr64(gp + GEN_CLOSURE, callee);
    isolate.wr64(gp + GEN_ENV, env);
    isolate.wr64(gp + GEN_PC, gpc);
    isolate.wr64(gp + GEN_DST, 0);
    isolate.wr64(gp + GEN_THIS, this_val);
    isolate.wr64(gp + GEN_ARGC, isolate.arr_len(iso, args_arr));
    isolate.wr64(gp + GEN_STATE, 0);
    isolate.wr64(gp + GEN_VALUE, value.js_undef());
    isolate.wr64(gp + GEN_ENV_DEPTH, 0);
    isolate.wr64(gp + 96, 0);
    isolate.wr64(gp + 104, 0);
    for i in 0..isolate.FRAME_REGS { isolate.wr64(gp + GEN_REGS + i * 8, value.js_undef()); }
    let argc = isolate.arr_len(iso, args_arr);
    for i in 0..argc { isolate.wr64(gp + GEN_REGS + (1 + i) * 8, isolate.arr_get(iso, args_arr, i)); }
    if !vm_generator_prologue(iso, gidx, active_depth) {
        isolate.free_gen_frame(iso, gidx);
        return 0
    }
    let gobj = isolate.alloc_obj_proto(iso, isolate.intr_get(iso, isolate.INTR_GEN_PROTO), isolate.CLS_GENERATOR);
    if gobj == 0 {
        raise_error_cstr(iso, 2, "out of memory");
        return 0
    }
    isolate.obj_meta_set(iso, gobj, 24, value.js_int(gidx));
    if (cflags & isolate.CLO_FLAG_ASYNC) != 0 {
        let _ = isolate.obj_set_prop_attrs(iso, gobj, isolate.intern_atom_str(iso, "__async_gen"), value.js_bool(true), 5, 0, 0);
    }
    gobj
}

def invoke_closure(iso: isolate.Isolate, fn: long, this_val: long, args_arr: long, active_depth: long) noalloc -> long {
    if !value.js_is_handle(fn, value.TAG_CLOSURE) || !isolate.closure_alive(iso, fn) {
        raise_error_cstr(iso, 1, "callback is not a function");
        return value.js_undef()
    }
    let argc = (value.js_is_handle(args_arr, value.TAG_ARR)) ? isolate.arr_len(iso, args_arr) : 0;
    let cflags = isolate.closure_flags(iso, fn);
    if (cflags & isolate.CLO_FLAG_NATIVE) != 0 {
        let fn_id = isolate.closure_fn_id(iso, fn);
        if fn_id == NATIVE_BOUND_CALL {
            return vm_bound_call(iso, fn, args_arr, active_depth)
        }
        if fn_id == isolate.FN_PROM_RESOLVE {
            let a0 = isolate.arr_len(iso, args_arr) > 0 ? isolate.arr_get(iso, args_arr, 0) : value.js_undef();
            let pv = vm_resolver_take(iso, fn, active_depth);
            if pv != 0 { vm_resolve_promise(iso, pv, a0, active_depth); }
            return value.js_undef()
        }
        if fn_id == isolate.FN_PROM_REJECT {
            let a0 = isolate.arr_len(iso, args_arr) > 0 ? isolate.arr_get(iso, args_arr, 0) : value.js_undef();
            let pv = vm_resolver_take(iso, fn, active_depth);
            if pv != 0 { let _ = isolate.promise_settle(iso, pv, isolate.PROM_REJECTED, a0); }
            return value.js_undef()
        }
        if fn_id == NATIVE_ITER_NEXT {
            return call_native_value(iso, fn_id, fn, this_val, args_arr, false)
        }
        if vm_special_native(iso, fn_id, fn, this_val, args_arr, active_depth, false) {
            return VM_SPECIAL_RESULT
        }
        return call_native_value(iso, fn_id, fn, this_val, args_arr, false)
    }
    if (cflags & isolate.CLO_FLAG_GENERATOR) != 0 {
        return vm_alloc_generator_call(iso, fn, this_val, args_arr, active_depth)
    }
    if CB_DEPTH >= 8 { raise_error_cstr(iso, 2, "callback nesting too deep"); return value.js_undef() }
    let reg_save = CB_DEPTH * 16384;
    let meta_save = CB_DEPTH * 20480;
    if active_depth >= 0 {
        let nregs = (active_depth + 1) * 64;
        for i in 0..nregs { CB_REGS[reg_save + i] = isolate.rd64(iso.reg_base + i * 8); }
        let nmeta = active_depth * 10;
        for i in 0..nmeta { CB_META[meta_save + i] = isolate.rd64(iso.frame_base + i * 8); }
    }
    let eff_this = this_val;
    if (cflags & isolate.CLO_FLAG_ARROW) == 0 && (cflags & isolate.CLO_FLAG_STRICT) == 0 {
        if value.js_is_null(eff_this) || value.js_is_undef(eff_this) {
            let g = isolate.intr_get(iso, isolate.INTR_GLOBAL);
            if g != 0 { eff_this = g; }
        } else if vm_is_primitive_val(eff_this) {
            eff_this = vm_box_primitive(iso, eff_this);
        }
    }
    let prev_this = VM_ENTRY_THIS;
    let prev_clo = VM_ENTRY_CLO;
    let prev_argc = VM_ENTRY_ARGC;
    let prev_end = VM_ENTRY_ENV_DEPTH;
    VM_ENTRY_ENV_DEPTH = 0;
    for i in 0..64 { reg_set(iso.reg_base, i, value.js_undef()); }
    for i in 0..argc { reg_set(iso.reg_base, 1 + i, isolate.arr_get(iso, args_arr, i)); }
    let fn_id = isolate.closure_fn_id(iso, fn);
    let env = isolate.closure_env(iso, fn);
    let callee_pc = isolate.rd64(iso.fn_base + fn_id * isolate.FN_STRIDE + 0);
    VM_ENTRY_THIS = eff_this;
    VM_ENTRY_CLO = fn;
    VM_ENTRY_ARGC = argc;
    CB_DEPTH++;
    let st = run_from(iso, callee_pc, env);
    let res = reg_get(iso.reg_base, 0);
    CB_DEPTH--;
    VM_ENTRY_THIS = prev_this;
    VM_ENTRY_CLO = prev_clo;
    VM_ENTRY_ARGC = prev_argc;
    VM_ENTRY_ENV_DEPTH = prev_end;
    if active_depth >= 0 {
        let nregs = (active_depth + 1) * 64;
        for i in 0..nregs { isolate.wr64(iso.reg_base + i * 8, CB_REGS[reg_save + i]); }
        let nmeta = active_depth * 10;
        for i in 0..nmeta { isolate.wr64(iso.frame_base + i * 8, CB_META[meta_save + i]); }
    }
    if st != isolate.STATUS_OK && !iso.has_exc {
        iso.last_status = st;
        iso.has_exc = true;
    }
    res
}

def vm_bound_call(iso: isolate.Isolate, bound_clo: long, args: long, active_depth: long) noalloc -> long {
    let env = isolate.closure_env(iso, bound_clo);
    let target = isolate.env_get(iso, env, 0, 0);
    let bthis = isolate.env_get(iso, env, 0, 1);
    let bargs = isolate.env_get(iso, env, 0, 2);
    let bcount = (value.js_is_handle(bargs, value.TAG_ARR)) ? isolate.arr_len(iso, bargs) : 0;
    let ncount = isolate.arr_len(iso, args);
    let merged = isolate.alloc_arr(iso, bcount + ncount);
    for i in 0..bcount { let _ = isolate.arr_push(iso, merged, isolate.arr_get(iso, bargs, i)); }
    for i in 0..ncount { let _ = isolate.arr_push(iso, merged, isolate.arr_get(iso, args, i)); }
    invoke_closure(iso, target, bthis, merged, active_depth)
}

def make_iter_result(iso: isolate.Isolate, val: long, done: bool) noalloc -> long {
    let obj = isolate.alloc_obj(iso);
    if obj == 0 { return 0 }
    let _ = isolate.obj_set_prop(iso, obj, isolate.intern_atom_str(iso, "value"), val);
    let _ = isolate.obj_set_prop(iso, obj, isolate.intern_atom_str(iso, "done"), value.js_bool(done));
    obj
}

def resume_generator(iso: isolate.Isolate, gen_obj: long, sent_val: long, mode: long, active_depth: long) noalloc -> long {
    VM_GEN_AWAITING = false;
    VM_GEN_AWAIT_PROM = 0;
    let raw_idx = isolate.obj_meta_get(iso, gen_obj, 24);
    let idx = value.js_as_int(raw_idx);
    if idx == -2 {
        // Completed generator: frame already returned to the reusable pool.
        if mode == 2 { raise_error_obj(iso, sent_val); return value.js_undef() }
        if mode == 1 { return make_iter_result(iso, sent_val, true) }
        return make_iter_result(iso, value.js_undef(), true)
    }
    if idx < 0 || idx >= isolate.GEN_CAP { raise_error_cstr(iso, 1, "not a generator object"); return value.js_undef() }
    let gp = iso.gen_base + idx * isolate.GEN_STRIDE;
    let state = isolate.rd64(gp + GEN_STATE);
    if state == 2 { raise_error_cstr(iso, 1, "generator is already running"); return value.js_undef() }
    if state == 0 {
        if mode == 1 {
            isolate.wr64(gp + GEN_STATE, 3);
            isolate.wr64(gp + GEN_VALUE, sent_val);
            isolate.obj_meta_set(iso, gen_obj, 24, value.js_int(-2));
            isolate.free_gen_frame(iso, idx);
            return make_iter_result(iso, sent_val, true)
        }
        if mode == 2 {
            isolate.wr64(gp + GEN_STATE, 3);
            isolate.obj_meta_set(iso, gen_obj, 24, value.js_int(-2));
            isolate.free_gen_frame(iso, idx);
            raise_error_obj(iso, sent_val);
            return value.js_undef()
        }
    } else if state == 3 {
        isolate.obj_meta_set(iso, gen_obj, 24, value.js_int(-2));
        isolate.free_gen_frame(iso, idx);
        if mode == 2 { raise_error_obj(iso, sent_val); return value.js_undef() }
        if mode == 1 { return make_iter_result(iso, sent_val, true) }
        return make_iter_result(iso, value.js_undef(), true)
    }
    let flags = isolate.rd64(gp + GEN_FLAGS);
    let kind = flags & GF_KIND_MASK;
    let phase = (flags >> GF_PHASE_SHIFT) & GF_PHASE_MASK;
    let susp_pc = isolate.rd64(gp + GEN_SUSP_PC);
    let write_dst = false;
    let gw_override = false;
    let gw_start = 0;
    let gw_env = 0;
    let gw_ed = 0;
    let gw_has_env = false;
    let gw_reg = -1;
    let gw_regval = 0;
    let gw_pending = false;
    let gw_exc = 0;
    if state == 1 {
        if kind != 0 && phase == GF_PHASE_YIELDED {
            if mode <= 2 {
                // Resume the active yield* with next/return/throw forwarded.
                isolate.wr64(gp + GEN_FLAGS, (flags & 0xff) | (mode << GF_RESUME_SHIFT));
                write_dst = true;
            } else {
                // Async rejection while delegating: inject at suspension point.
                let hi0 = find_handler(iso, susp_pc, isolate.rd64(gp + GEN_CLOSURE));
                if hi0 >= 0 {
                    let e0 = iso.ex_base + hi0 * isolate.EX_STRIDE;
                    let env0 = isolate.rd64(gp + GEN_ENV);
                    let ed0 = isolate.rd64(gp + GEN_ENV_DEPTH);
                    let target0 = isolate.rd64(e0 + 32);
                    while ed0 > target0 && env0 != 0 { env0 = isolate.env_parent(iso, env0); ed0--; }
                    let c0 = isolate.rd64(e0 + 16);
                    let f0 = isolate.rd64(e0 + 24);
                    gw_override = true; gw_has_env = true; gw_env = env0; gw_ed = ed0;
                    if c0 >= 0 { gw_start = c0; gw_pending = true; gw_exc = sent_val; }
                    else if f0 >= 0 { gw_start = f0; gw_reg = isolate.rd64(e0 + 48); gw_regval = sent_val; }
                    else { gw_start = isolate.rd64(gp + GEN_PC); gw_pending = true; gw_exc = sent_val; }
                    isolate.wr64(gp + GEN_FLAGS, 0);
                } else {
                    isolate.wr64(gp + GEN_STATE, 3);
                    isolate.wr64(gp + GEN_VALUE, value.js_undef());
                    isolate.obj_meta_set(iso, gen_obj, 24, value.js_int(-2));
                    isolate.free_gen_frame(iso, idx);
                    iso.pending_exc = sent_val; iso.has_exc = true;
                    return value.js_undef()
                }
            }
        } else if kind != 0 && phase >= GF_PHASE_AWAIT_NEXT {
            if mode == 0 {
                // Fulfilled inner promise: handler reads the result from GEN_DST.
                write_dst = true;
            } else {
                let hi1 = find_handler(iso, susp_pc, isolate.rd64(gp + GEN_CLOSURE));
                if hi1 >= 0 {
                    let e1 = iso.ex_base + hi1 * isolate.EX_STRIDE;
                    let env1 = isolate.rd64(gp + GEN_ENV);
                    let ed1 = isolate.rd64(gp + GEN_ENV_DEPTH);
                    let target1 = isolate.rd64(e1 + 32);
                    while ed1 > target1 && env1 != 0 { env1 = isolate.env_parent(iso, env1); ed1--; }
                    let c1 = isolate.rd64(e1 + 16);
                    let f1 = isolate.rd64(e1 + 24);
                    gw_override = true; gw_has_env = true; gw_env = env1; gw_ed = ed1;
                    if c1 >= 0 { gw_start = c1; gw_pending = true; gw_exc = sent_val; }
                    else if f1 >= 0 { gw_start = f1; gw_reg = isolate.rd64(e1 + 48); gw_regval = sent_val; }
                    else { gw_start = isolate.rd64(gp + GEN_PC); gw_pending = true; gw_exc = sent_val; }
                    isolate.wr64(gp + GEN_FLAGS, 0);
                } else {
                    isolate.wr64(gp + GEN_STATE, 3);
                    isolate.wr64(gp + GEN_VALUE, value.js_undef());
                    isolate.obj_meta_set(iso, gen_obj, 24, value.js_int(-2));
                    isolate.free_gen_frame(iso, idx);
                    iso.pending_exc = sent_val; iso.has_exc = true;
                    return value.js_undef()
                }
            }
        } else {
            if mode == 1 {
                // External .return(): run enclosing finallys, or complete now.
                let hi = find_return_handler(iso, susp_pc, isolate.rd64(gp + GEN_CLOSURE));
                if hi < 0 {
                    isolate.wr64(gp + GEN_STATE, 3);
                    isolate.wr64(gp + GEN_VALUE, sent_val);
                    isolate.obj_meta_set(iso, gen_obj, 24, value.js_int(-2));
                    isolate.free_gen_frame(iso, idx);
                    return make_iter_result(iso, sent_val, true)
                }
                let e = iso.ex_base + hi * isolate.EX_STRIDE;
                let env0 = isolate.rd64(gp + GEN_ENV);
                let ed0 = isolate.rd64(gp + GEN_ENV_DEPTH);
                let target = isolate.rd64(e + 32);
                while ed0 > target && env0 != 0 { env0 = isolate.env_parent(iso, env0); ed0--; }
                gw_override = true;
                gw_start = isolate.rd64(e + 56);
                gw_has_env = true;
                gw_env = env0;
                gw_ed = ed0;
                gw_reg = isolate.rd64(e + 48);
                gw_regval = sent_val;
                isolate.wr64(gp + GEN_FLAGS, 0);
            } else if mode == 2 || mode == 3 {
                // External .throw() or rejected internal await.
                let hi = find_handler(iso, susp_pc, isolate.rd64(gp + GEN_CLOSURE));
                if hi >= 0 {
                    let e = iso.ex_base + hi * isolate.EX_STRIDE;
                    let env0 = isolate.rd64(gp + GEN_ENV);
                    let ed0 = isolate.rd64(gp + GEN_ENV_DEPTH);
                    let target = isolate.rd64(e + 32);
                    while ed0 > target && env0 != 0 { env0 = isolate.env_parent(iso, env0); ed0--; }
                    let cpc = isolate.rd64(e + 16);
                    let fpc = isolate.rd64(e + 24);
                    gw_override = true; gw_has_env = true; gw_env = env0; gw_ed = ed0;
                    if cpc >= 0 {
                        gw_start = cpc;
                        gw_pending = true;
                        gw_exc = sent_val;
                    } else if fpc >= 0 {
                        gw_start = fpc;
                        gw_reg = isolate.rd64(e + 48);
                        gw_regval = sent_val;
                    } else {
                        gw_start = isolate.rd64(gp + GEN_PC);
                        gw_pending = true;
                        gw_exc = sent_val;
                    }
                    isolate.wr64(gp + GEN_FLAGS, 0);
                } else {
                    isolate.wr64(gp + GEN_STATE, 3);
                    isolate.obj_meta_set(iso, gen_obj, 24, value.js_int(-2));
                    isolate.free_gen_frame(iso, idx);
                    if mode == 3 {
                        iso.pending_exc = sent_val;
                        iso.has_exc = true;
                        return value.js_undef()
                    }
                    raise_error_obj(iso, sent_val);
                    return value.js_undef()
                }
            } else {
                write_dst = true;
            }
        }
    }
    if CB_DEPTH >= 8 { raise_error_cstr(iso, 2, "generator recursion too deep"); return value.js_undef() }
    // Save outer VM stack.
    let reg_save = CB_DEPTH * 16384;
    let meta_save = CB_DEPTH * 20480;
    if active_depth >= 0 {
        let nregs = (active_depth + 1) * 64;
        for i in 0..nregs { CB_REGS[reg_save + i] = isolate.rd64(iso.reg_base + i * 8); }
        let nmeta = active_depth * 10;
        for i in 0..nmeta { CB_META[meta_save + i] = isolate.rd64(iso.frame_base + i * 8); }
    }
    let prev_this = VM_ENTRY_THIS;
    let prev_clo = VM_ENTRY_CLO;
    let prev_argc = VM_ENTRY_ARGC;
    let prev_end = VM_ENTRY_ENV_DEPTH;
    let prev_gen = VM_CURRENT_GEN;
    // Load generator registers.
    for i in 0..64 { reg_set(iso.reg_base, i, isolate.rd64(gp + GEN_REGS + i * 8)); }
    if gw_reg >= 0 && gw_reg < 64 { reg_set(iso.reg_base, gw_reg, gw_regval); }
    if state == 1 && write_dst {
        let rdst = isolate.rd64(gp + GEN_DST);
        if rdst >= 0 && rdst < 64 { reg_set(iso.reg_base, rdst, sent_val); }
    }
    if gw_pending {
        iso.pending_exc = gw_exc;
        iso.has_exc = false;
    } else if gw_override {
        iso.pending_exc = value.js_undef();
        iso.has_exc = false;
    } else if mode == 3 && state == 0 {
        iso.pending_exc = sent_val;
        iso.has_exc = true;
    }
    let fn_id = isolate.rd64(gp + 16);
    let start_pc = state == 0 ? isolate.rd64(iso.fn_base + fn_id * isolate.FN_STRIDE + 0) : isolate.rd64(gp + GEN_PC);
    let env = isolate.rd64(gp + GEN_ENV);
    if gw_override { start_pc = gw_start; }
    if gw_has_env { env = gw_env; }
    let this_v = isolate.rd64(gp + GEN_THIS);
    let clo = isolate.rd64(gp + GEN_CLOSURE);
    let argc = isolate.rd64(gp + GEN_ARGC);
    let ed = isolate.rd64(gp + GEN_ENV_DEPTH);
    if gw_has_env { ed = gw_ed; }
    isolate.wr64(gp + GEN_STATE, 2);
    VM_ENTRY_THIS = this_v;
    VM_ENTRY_CLO = clo;
    VM_ENTRY_ARGC = argc;
    VM_ENTRY_ENV_DEPTH = ed;
    VM_CURRENT_GEN = idx;
    VM_GEN_STOPPED = false;
    VM_GEN_DONE = false;
    VM_GEN_VALUE = value.js_undef();
    CB_DEPTH++;
    let st = run_from(iso, start_pc, env);
    CB_DEPTH--;
    VM_CURRENT_GEN = prev_gen;
    VM_ENTRY_THIS = prev_this;
    VM_ENTRY_CLO = prev_clo;
    VM_ENTRY_ARGC = prev_argc;
    VM_ENTRY_ENV_DEPTH = prev_end;
    if active_depth >= 0 {
        let nregs = (active_depth + 1) * 64;
        for i in 0..nregs { isolate.wr64(iso.reg_base + i * 8, CB_REGS[reg_save + i]); }
        let nmeta = active_depth * 10;
        for i in 0..nmeta { isolate.wr64(iso.frame_base + i * 8, CB_META[meta_save + i]); }
    }
    if VM_GEN_AWAITING {
        VM_GEN_AWAITING = false;
        let sp = VM_GEN_AWAIT_PROM;
        VM_GEN_AWAIT_PROM = 0;
        return sp
    }
    if iso.has_exc {
        isolate.wr64(gp + GEN_STATE, 3);
        isolate.wr64(gp + GEN_VALUE, value.js_undef());
        isolate.obj_meta_set(iso, gen_obj, 24, value.js_int(-2));
        isolate.free_gen_frame(iso, idx);
        iso.last_status = isolate.STATUS_OK;
        return value.js_undef()
    }
    if st != isolate.STATUS_OK && !VM_GEN_STOPPED {
        isolate.wr64(gp + GEN_STATE, 3);
        isolate.wr64(gp + GEN_VALUE, value.js_undef());
        isolate.obj_meta_set(iso, gen_obj, 24, value.js_int(-2));
        isolate.free_gen_frame(iso, idx);
        if !iso.has_exc { raise_error_cstr(iso, 1, "generator failed"); }
        iso.last_status = isolate.STATUS_OK;
        return value.js_undef()
    }
    let val = VM_GEN_VALUE;
    let done = VM_GEN_DONE;
    if done {
        isolate.wr64(gp + GEN_STATE, 3);
        isolate.wr64(gp + GEN_VALUE, val);
        isolate.obj_meta_set(iso, gen_obj, 24, value.js_int(-2));
        isolate.free_gen_frame(iso, idx);
    } else {
        isolate.wr64(gp + GEN_STATE, 1);
    }
    make_iter_result(iso, val, done)
}

def args_slice_from(iso: isolate.Isolate, args: long, start: long) noalloc -> long {
    let out = isolate.alloc_arr(iso, 8);
    let n = isolate.arr_len(iso, args);
    for i in start..n { let _ = isolate.arr_push(iso, out, isolate.arr_get(iso, args, i)); }
    out
}

const VM_ROOT_SLOT = 115;
const VM_ROOT_CAP = 256;
let VM_ROOT_IDX = 0;
def vm_roots_reset(iso: isolate.Isolate) noalloc -> void {
    let r = isolate.intr_get(iso, VM_ROOT_SLOT);
    if !(value.js_is_handle(r, value.TAG_ARR) && isolate.arr_alive(iso, r)) {
        r = isolate.alloc_arr(iso, VM_ROOT_CAP);
        for i in 0..VM_ROOT_CAP { let _ = isolate.arr_push(iso, r, value.js_undef()); }
        isolate.intr_set(iso, VM_ROOT_SLOT, r);
    } else {
        for i in 0..VM_ROOT_CAP { let _ = isolate.arr_set(iso, r, i, value.js_undef()); }
    }
    VM_ROOT_IDX = 0;
}
def vm_root_push(iso: isolate.Isolate, v: long) noalloc -> long {
    let idx = VM_ROOT_IDX;
    if idx >= VM_ROOT_CAP { return -1 }
    let r = isolate.intr_get(iso, VM_ROOT_SLOT);
    if value.js_is_handle(r, value.TAG_ARR) && isolate.arr_alive(iso, r) {
        let _ = isolate.arr_set(iso, r, idx, v);
        VM_ROOT_IDX = idx + 1;
        return idx
    }
    return -1
}
def vm_root_set(iso: isolate.Isolate, idx: long, v: long) noalloc -> void {
    if idx < 0 { return }
    let r = isolate.intr_get(iso, VM_ROOT_SLOT);
    if value.js_is_handle(r, value.TAG_ARR) && isolate.arr_alive(iso, r) { let _ = isolate.arr_set(iso, r, idx, v); }
}
def vm_root_restore(iso: isolate.Isolate, mark: long) noalloc -> void {
    let r = isolate.intr_get(iso, VM_ROOT_SLOT);
    if value.js_is_handle(r, value.TAG_ARR) && isolate.arr_alive(iso, r) {
        let i = mark;
        if i < 0 { i = 0; }
        while i < VM_ROOT_IDX && i < VM_ROOT_CAP {
            let _ = isolate.arr_set(iso, r, i, value.js_undef());
            i++;
        }
    }
    if mark >= 0 && mark < VM_ROOT_IDX { VM_ROOT_IDX = mark; }
    else if mark >= 0 { VM_ROOT_IDX = mark; }
}

def vm_array_like_snapshot(iso: isolate.Isolate, recv: long, active_depth: long) noalloc -> long {
    if value.js_is_null(recv) || value.js_is_undef(recv) {
        raise_error_cstr(iso, 1, "Array.prototype method called on null or undefined");
        return 0
    }
    if value.js_is_handle(recv, value.TAG_ARR) { return recv }
    if value.js_is_handle(recv, value.TAG_STR) {
        let n = isolate.str_u16_len(iso, recv);
        let out = isolate.alloc_arr(iso, n < 8 ? 8 : n);
        for i in 0..n { let _ = isolate.arr_push(iso, out, char_unit_string(iso, isolate.str_char_code_at(iso, recv, i))); }
        return out
    }
    let len = 0;
    let lv = vm_get_prop(iso, recv, isolate.intern_atom_str(iso, "length"), active_depth);
    if iso.has_exc { return 0 }
    if value.js_is_number(lv) {
        let f = value.js_to_f64(lv);
        if math.is_nan(f) || f <= 0.0 { len = 0; }
        else if !math.is_finite(f) || f > 1048576.0 { len = 1048576; }
        else { len = f as long; }
    }
    let out = isolate.alloc_arr(iso, len < 8 ? 8 : len);
    for i in 0..len {
        let k = ops.format_number_to_slab(iso, value.js_from_int(i));
        let key = isolate.key_from_string_handle(iso, k);
        let _ = isolate.release_str(iso, k);
        let v = vm_get_prop(iso, recv, key, active_depth);
        if iso.has_exc { break }
        let _ = isolate.arr_push(iso, out, v);
    }
    out
}

def vm_array_callback_native(iso: isolate.Isolate, id: long, arr: long, args: long, active_depth: long, handled: bool) noalloc -> long {
    let mark = vm_root_push(iso, arr);
    let res = vm_array_callback_body(iso, id, arr, args, active_depth, handled);
    vm_root_restore(iso, mark);
    res
}
def vm_array_callback_body(iso: isolate.Isolate, id: long, arr: long, args: long, active_depth: long, handled: bool) noalloc -> long {
    let cb = isolate.arr_get(iso, args, 0);
    let this_arg = isolate.arr_len(iso, args) >= 2 ? isolate.arr_get(iso, args, 1) : value.js_undef();
    if !value.js_is_handle(cb, value.TAG_CLOSURE) || !isolate.closure_alive(iso, cb) {
        raise_error_cstr(iso, 1, "callback is not a function");
        return value.js_undef()
    }
    let n = isolate.arr_len(iso, arr);
    if id == native_ids.N_ARR_FOR_EACH {
        for i in 0..n {
            let _ = invoke_closure(iso, cb, this_arg, alloc_cb_args3(iso, isolate.arr_get(iso, arr, i), value.js_from_int(i), arr), active_depth);
            if iso.has_exc { return value.js_undef() }
        }
        return value.js_undef()
    }
    if id == native_ids.N_ARR_MAP {
        let out = isolate.alloc_arr(iso, n < 8 ? 8 : n);
        let mark = vm_root_push(iso, out);
        for i in 0..n {
            let r = invoke_closure(iso, cb, this_arg, alloc_cb_args3(iso, isolate.arr_get(iso, arr, i), value.js_from_int(i), arr), active_depth);
            if iso.has_exc { vm_root_restore(iso, mark); return out }
            let _ = isolate.arr_push(iso, out, r);
        }
        vm_root_restore(iso, mark);
        return out
    }
    if id == native_ids.N_ARR_FILTER {
        let out = isolate.alloc_arr(iso, 8);
        let mark = vm_root_push(iso, out);
        for i in 0..n {
            let v = isolate.arr_get(iso, arr, i);
            let r = invoke_closure(iso, cb, this_arg, alloc_cb_args3(iso, v, value.js_from_int(i), arr), active_depth);
            if iso.has_exc { vm_root_restore(iso, mark); return out }
            if ops.to_boolean(iso, r) { let _ = isolate.arr_push(iso, out, v); }
        }
        vm_root_restore(iso, mark);
        return out
    }
    if id == native_ids.N_ARR_SOME || id == native_ids.N_ARR_EVERY {
        for i in 0..n {
            let r = invoke_closure(iso, cb, this_arg, alloc_cb_args3(iso, isolate.arr_get(iso, arr, i), value.js_from_int(i), arr), active_depth);
            if iso.has_exc { return value.js_undef() }
            let t = ops.to_boolean(iso, r);
            if id == native_ids.N_ARR_SOME && t { return value.js_bool(true) }
            if id == native_ids.N_ARR_EVERY && !t { return value.js_bool(false) }
        }
        return value.js_bool(id == native_ids.N_ARR_EVERY)
    }
    if id == native_ids.N_ARR_FIND || id == native_ids.N_ARR_FIND_INDEX || id == native_ids.N_ARR_FIND_LAST || id == native_ids.N_ARR_FIND_LAST_INDEX {
        let is_last = id == native_ids.N_ARR_FIND_LAST || id == native_ids.N_ARR_FIND_LAST_INDEX;
        let is_index = id == native_ids.N_ARR_FIND_INDEX || id == native_ids.N_ARR_FIND_LAST_INDEX;
        let i = is_last ? n - 1 : 0;
        while i >= 0 && i < n {
            let v = isolate.arr_get(iso, arr, i);
            let r = invoke_closure(iso, cb, this_arg, alloc_cb_args3(iso, v, value.js_from_int(i), arr), active_depth);
            if iso.has_exc { return value.js_undef() }
            if ops.to_boolean(iso, r) { return is_index ? value.js_from_int(i) : v }
            if is_last { i--; } else { i++; }
        }
        return value.js_int(-1)
    }
    if id == native_ids.N_ARR_REDUCE || id == native_ids.N_ARR_REDUCE_RIGHT {
        if n == 0 && isolate.arr_len(iso, args) < 2 { raise_error_cstr(iso, 1, "Reduce of empty array with no initial value"); return value.js_undef() }
        let right = id == native_ids.N_ARR_REDUCE_RIGHT;
        let has_init = isolate.arr_len(iso, args) >= 2;
        let acc = has_init ? isolate.arr_get(iso, args, 1) : isolate.arr_get(iso, arr, right ? n - 1 : 0);
        let mark = vm_root_push(iso, acc);
        let i = right ? n - 1 : 0;
        if !has_init { if right { i--; } else { i++; } }
        while i >= 0 && i < n {
            let cbargs = alloc_cb_args4(iso, acc, isolate.arr_get(iso, arr, i), value.js_from_int(i), arr);
            acc = invoke_closure(iso, cb, value.js_undef(), cbargs, active_depth);
            if iso.has_exc { vm_root_restore(iso, mark); return value.js_undef() }
            vm_root_set(iso, mark, acc);
            if right { i--; } else { i++; }
        }
        vm_root_restore(iso, mark);
        return acc
    }
    if id == native_ids.N_ARR_FLAT_MAP {
        let out = isolate.alloc_arr(iso, 8);
        let mark = vm_root_push(iso, out);
        for i in 0..n {
            let r = invoke_closure(iso, cb, this_arg, alloc_cb_args3(iso, isolate.arr_get(iso, arr, i), value.js_from_int(i), arr), active_depth);
            if iso.has_exc { vm_root_restore(iso, mark); return out }
            if value.js_is_handle(r, value.TAG_ARR) {
                let rn = isolate.arr_len(iso, r);
                for j in 0..rn { let _ = isolate.arr_push(iso, out, isolate.arr_get(iso, r, j)); }
            } else { let _ = isolate.arr_push(iso, out, r); }
        }
        vm_root_restore(iso, mark);
        return out
    }
    if id == native_ids.N_ARR_SORT {
        // Stable bottom-up merge sort with comparator over arbitrary length.
        if n <= 1 { return arr }
        let vals = isolate.alloc_arr(iso, n);
        let tmp = isolate.alloc_arr(iso, n);
        let rmark1 = vm_root_push(iso, vals);
        let _ = vm_root_push(iso, tmp);
        for i in 0..n {
            let _ = isolate.arr_push(iso, vals, isolate.arr_get(iso, arr, i));
            let _ = isolate.arr_push(iso, tmp, value.js_undef());
        }
        let width = 1;
        while width < n {
            let l = 0;
            while l < n {
                let mid = l + width;
                if mid > n { mid = n; }
                let right = l + width * 2;
                if right > n { right = n; }
                let i = l;
                let j = mid;
                let k = l;
                while k < right {
                    let take_left = false;
                    if i < mid && j < right {
                        let cmp = invoke_closure(iso, cb, value.js_undef(), alloc_cb_args2(iso, isolate.arr_get(iso, vals, i), isolate.arr_get(iso, vals, j)), active_depth);
                        if iso.has_exc { vm_root_restore(iso, rmark1); return arr }
                        let cf = value.js_to_f64(ops.to_number(iso, cmp));
                        if math.is_nan(cf) || cf <= 0.0 { take_left = true; }
                    } else if i < mid {
                        take_left = true;
                    }
                    if take_left {
                        let _ = isolate.arr_set(iso, tmp, k, isolate.arr_get(iso, vals, i));
                        i++;
                    } else {
                        let _ = isolate.arr_set(iso, tmp, k, isolate.arr_get(iso, vals, j));
                        j++;
                    }
                    k++;
                }
                let c = l;
                while c < right {
                    let _ = isolate.arr_set(iso, vals, c, isolate.arr_get(iso, tmp, c));
                    c++;
                }
                l = right;
            }
            width = width * 2;
        }
        for i in 0..n { let _ = isolate.arr_set(iso, arr, i, isolate.arr_get(iso, vals, i)); }
        vm_root_restore(iso, rmark1);
        return arr
    }
    raise_error_cstr(iso, 1, "Array callback method not implemented");
    value.js_undef()
}

def alloc_cb_args2(iso: isolate.Isolate, a0: long, a1: long) noalloc -> long {
    let a = isolate.alloc_arr(iso, 4);
    let _ = isolate.arr_push(iso, a, a0);
    let _ = isolate.arr_push(iso, a, a1);
    a
}
def alloc_cb_args3(iso: isolate.Isolate, a0: long, a1: long, a2: long) noalloc -> long {
    let a = isolate.alloc_arr(iso, 4);
    let _ = isolate.arr_push(iso, a, a0);
    let _ = isolate.arr_push(iso, a, a1);
    let _ = isolate.arr_push(iso, a, a2);
    a
}
def alloc_cb_args4(iso: isolate.Isolate, a0: long, a1: long, a2: long, a3: long) noalloc -> long {
    let a = isolate.alloc_arr(iso, 4);
    let _ = isolate.arr_push(iso, a, a0);
    let _ = isolate.arr_push(iso, a, a1);
    let _ = isolate.arr_push(iso, a, a2);
    let _ = isolate.arr_push(iso, a, a3);
    a
}

def vm_arg(iso: isolate.Isolate, args: long, i: long) noalloc -> long {
    if args == 0 || !value.js_is_handle(args, value.TAG_ARR) { return value.js_undef() }
    if i < 0 || i >= isolate.arr_len(iso, args) { return value.js_undef() }
    isolate.arr_get(iso, args, i)
}

def vm_str_replace_regex_cb(iso: isolate.Isolate, this_val: long, args: long, replace_all: bool, active_depth: long) noalloc -> long {
    let sh = ops.to_string(iso, this_val);
    let re = vm_arg(iso, args, 0);
    let repl = vm_arg(iso, args, 1);
    let global = replace_all || builtins.regexp_global_flag(iso, re);
    let matches = builtins.regexp_find_matches(iso, re, sh, global);
    let len = isolate.str_u16_len(iso, sh);
    let out = isolate.alloc_str_from_y(iso, "", false);
    let pos = 0;
    let n = isolate.arr_len(iso, matches);
    for mi in 0..n {
        let m = isolate.arr_get(iso, matches, mi);
        let full = isolate.arr_get(iso, m, 0);
        let idx = value.js_as_int(isolate.obj_get_prop(iso, m, isolate.intern_atom_str(iso, "index")));
        let mlen = isolate.str_u16_len(iso, full);
        if idx < pos { continue }
        let before = builtins.str_slice_u16(iso, sh, pos, idx);
        let t = isolate.str_concat(iso, out, before);
        let _ = isolate.release_str(iso, out); let _ = isolate.release_str(iso, before);
        out = t;
        let cbargs = isolate.alloc_arr(iso, 8);
        let mcount = isolate.arr_len(iso, m);
        for j in 0..mcount { let _ = isolate.arr_push(iso, cbargs, isolate.arr_get(iso, m, j)); }
        let _ = isolate.arr_push(iso, cbargs, value.js_from_int(idx));
        let _ = isolate.arr_push(iso, cbargs, sh);
        let r = invoke_closure(iso, repl, value.js_undef(), cbargs, active_depth);
        let _ = isolate.release_arr(iso, cbargs);
        if iso.has_exc { let _ = isolate.release_str(iso, out); return isolate.alloc_str_from_y(iso, "", false) }
        let rs = ops.to_string(iso, r);
        let t2 = isolate.str_concat(iso, out, rs);
        let _ = isolate.release_str(iso, out);
        out = t2;
        pos = idx + mlen;
    }
    if pos < len {
        let tail = builtins.str_slice_u16(iso, sh, pos, len);
        let t = isolate.str_concat(iso, out, tail);
        let _ = isolate.release_str(iso, out); let _ = isolate.release_str(iso, tail);
        out = t;
    }
    out
}

def vm_str_replace_cb(iso: isolate.Isolate, this_val: long, args: long, replace_all: bool, active_depth: long) noalloc -> long {
    let sh = ops.to_string(iso, this_val);
    let search = ops.to_string(iso, vm_arg(iso, args, 0));
    let repl = vm_arg(iso, args, 1);
    if !value.js_is_handle(repl, value.TAG_CLOSURE) {
        let out = builtins.call_native(iso, replace_all ? native_ids.N_STR_REPLACE_ALL : native_ids.N_STR_REPLACE, sh, args);
        return out
    }
    let len = isolate.str_u16_len(iso, sh);
    let out = isolate.alloc_str_from_y(iso, "", false);
    let pos = 0;
    let done = false;
    while !done {
        // Use string indexOf via builtins.
        let ioargs = isolate.alloc_arr(iso, 2);
        let _ = isolate.arr_push(iso, ioargs, search);
        let _ = isolate.arr_push(iso, ioargs, value.js_from_int(pos));
        let idxv = builtins.call_native(iso, native_ids.N_STR_INDEX_OF, sh, ioargs);
        let _ = isolate.release_arr(iso, ioargs);
        if !value.js_is_int(idxv) || value.js_as_int(idxv) < 0 { break }
        let idx = value.js_as_int(idxv);
        let before = builtins.str_slice_u16(iso, sh, pos, idx);
        let t = isolate.str_concat(iso, out, before);
        let _ = isolate.release_str(iso, out); let _ = isolate.release_str(iso, before);
        let cbargs = alloc_cb_args3(iso, search, value.js_from_int(idx), sh);
        let r = invoke_closure(iso, repl, value.js_undef(), cbargs, active_depth);
        let _ = isolate.release_arr(iso, cbargs);
        if iso.has_exc { let _ = isolate.release_str(iso, t); return 0 }
        let rs = ops.to_string(iso, r);
        let t2 = isolate.str_concat(iso, t, rs);
        let _ = isolate.release_str(iso, t);
        out = t2;
        pos = idx + isolate.str_u16_len(iso, search);
        if isolate.str_u16_len(iso, search) == 0 { pos = idx + 1; }
        if !replace_all { done = true; }
    }
    if pos <= len {
        let tail = builtins.str_slice_u16(iso, sh, pos, len);
        let t = isolate.str_concat(iso, out, tail);
        let _ = isolate.release_str(iso, out);
        let _ = isolate.release_str(iso, tail);
        out = t;
    }
    out
}

const NATIVE_PROM_COMBO_OK = 9010;
const NATIVE_PROM_COMBO_ERR = 9011;

def state_get(iso: isolate.Isolate, state: long, name: str) noalloc -> long {
    isolate.obj_get_prop(iso, state, isolate.intern_atom_str(iso, name))
}
def state_set(iso: isolate.Isolate, state: long, name: str, v: long) noalloc -> void {
    let _ = isolate.obj_set_prop(iso, state, isolate.intern_atom_str(iso, name), v);
}

const NATIVE_PROM_CAP_EXEC = 9012;

def vm_combo_is_callable(iso: isolate.Isolate, v: long) noalloc -> bool {
    value.js_is_handle(v, value.TAG_CLOSURE) && isolate.closure_alive(iso, v)
}

def vm_resolver_make_box(iso: isolate.Isolate, p: long) noalloc -> long {
    let box = isolate.alloc_arr(iso, 2);
    if box == 0 { return 0 }
    let _ = isolate.arr_push(iso, box, p);
    let _ = isolate.arr_push(iso, box, value.js_bool(false));
    box
}

def vm_resolver_take(iso: isolate.Isolate, fn: long, active_depth: long) noalloc -> long {
    let _ = active_depth;
    let box = isolate.closure_env(iso, fn);
    if value.js_is_handle(box, value.TAG_ARR) && isolate.arr_len(iso, box) >= 2 {
        if ops.to_boolean(iso, isolate.arr_get(iso, box, 1)) { return 0 }
        let _ = isolate.arr_set(iso, box, 1, value.js_bool(true));
        let pv = isolate.arr_get(iso, box, 0);
        if value.js_is_handle(pv, value.TAG_PROMISE) && isolate.prom_alive(iso, pv) { return pv }
        return 0
    }
    if value.js_is_handle(box, value.TAG_PROMISE) && isolate.prom_alive(iso, box) { return box }
    0
}

def vm_combo_reject(iso: isolate.Isolate, cap: long, err: long, active_depth: long) noalloc -> void {
    let rej = state_get(iso, cap, "_reject");
    if !vm_combo_is_callable(iso, rej) {
        iso.pending_exc = err;
        iso.has_exc = true;
        return
    }
    let a = isolate.alloc_arr(iso, 4);
    if a == 0 { iso.pending_exc = err; iso.has_exc = true; return }
    let _ = isolate.arr_push(iso, a, err);
    let _ = invoke_closure(iso, rej, value.js_undef(), a, active_depth);
    let _ = isolate.release_arr(iso, a);
}

def vm_combo_call_resolve_value(iso: isolate.Isolate, cap: long, val: long, active_depth: long) noalloc -> void {
    let res = state_get(iso, cap, "_resolve");
    if !vm_combo_is_callable(iso, res) {
        raise_error_cstr(iso, 1, "Promise capability resolve is not callable");
        return
    }
    let a = isolate.alloc_arr(iso, 4);
    if a == 0 { return }
    let _ = isolate.arr_push(iso, a, val);
    let _ = invoke_closure(iso, res, value.js_undef(), a, active_depth);
    let _ = isolate.release_arr(iso, a);
    if iso.has_exc {
        let exc = vm_take_exc(iso);
        vm_combo_reject(iso, cap, exc, active_depth)
    }
}

def vm_combo_finish_resolve(iso: isolate.Isolate, state: long, active_depth: long) noalloc -> void {
    if ops.to_boolean(iso, state_get(iso, state, "_finished")) { return }
    state_set(iso, state, "_finished", value.js_bool(true));
    let cap = state_get(iso, state, "_cap");
    let values = state_get(iso, state, "_values");
    vm_combo_call_resolve_value(iso, cap, values, active_depth)
}

def vm_combo_finish_aggregate(iso: isolate.Isolate, state: long, active_depth: long) noalloc -> void {
    if ops.to_boolean(iso, state_get(iso, state, "_finished")) { return }
    state_set(iso, state, "_finished", value.js_bool(true));
    let cap = state_get(iso, state, "_cap");
    let errors = state_get(iso, state, "_errors");
    let e = builtins.aggregate_error_create(iso, errors, "All promises were rejected");
    vm_combo_reject(iso, cap, e, active_depth)
}

def vm_new_promise_capability(iso: isolate.Isolate, ctor: long, active_depth: long) noalloc -> long {
    let cap = isolate.alloc_obj(iso);
    if cap == 0 { return 0 }
    let is_intrinsic = value.js_is_handle(ctor, value.TAG_CLOSURE) && isolate.closure_alive(iso, ctor)
        && isolate.closure_fn_id(iso, ctor) == native_ids.N_CTOR_PROMISE;
    if is_intrinsic {
        let p = isolate.alloc_prom(iso, isolate.PROM_PENDING, 0);
        if p == 0 { return 0 }
        let rbox = vm_resolver_make_box(iso, p);
        let res = isolate.alloc_closure_flags(iso, isolate.FN_PROM_RESOLVE, rbox, isolate.CLO_FLAG_NATIVE);
        let rej = isolate.alloc_closure_flags(iso, isolate.FN_PROM_REJECT, rbox, isolate.CLO_FLAG_NATIVE);
        let _ = builtins.init_resolver_closure(iso, res, false);
        let _ = builtins.init_resolver_closure(iso, rej, true);
        state_set(iso, cap, "_promise", p);
        state_set(iso, cap, "_resolve", res);
        state_set(iso, cap, "_reject", rej);
        return cap
    }
    let env = isolate.alloc_env(iso, 0);
    if env == 0 { return 0 }
    isolate.env_set(iso, env, 0, 0, cap);
    let ex = isolate.alloc_closure_flags(iso, NATIVE_PROM_CAP_EXEC, env, isolate.CLO_FLAG_NATIVE);
    if ex == 0 { return 0 }
    let _ = builtins.init_capability_executor(iso, ex);
    let cargs = isolate.alloc_arr(iso, 4);
    if cargs == 0 { return 0 }
    let _ = isolate.arr_push(iso, cargs, ex);
    let prom = vm_construct_value(iso, ctor, cargs, active_depth);
    let _ = isolate.release_arr(iso, cargs);
    if iso.has_exc || prom == 0 { return 0 }
    let res = state_get(iso, cap, "_resolve");
    let rej = state_get(iso, cap, "_reject");
    if !vm_combo_is_callable(iso, res) || !vm_combo_is_callable(iso, rej) {
        raise_error_cstr(iso, 1, "Promise capability executor did not provide callable functions");
        return 0
    }
    state_set(iso, cap, "_promise", prom);
    cap
}

def vm_combo_cb_v2(iso: isolate.Isolate, id: long, callee: long, args: long, active_depth: long) noalloc -> void {
    let env = isolate.closure_env(iso, callee);
    let state = isolate.env_get(iso, env, 0, 0);
    let idx = value.js_as_int(isolate.env_get(iso, env, 0, 1));
    let box = isolate.env_get(iso, env, 0, 2);
    let val = vm_arg(iso, args, 0);
    let mode = value.js_as_int(state_get(iso, state, "_mode"));
    let is_ok = id == NATIVE_PROM_COMBO_OK;
    if !(mode == 3 && is_ok) {
        if value.js_is_handle(box, value.TAG_ARR) && ops.to_boolean(iso, isolate.arr_get(iso, box, 0)) { return }
        if value.js_is_handle(box, value.TAG_ARR) { let _ = isolate.arr_set(iso, box, 0, value.js_bool(true)); }
    }
    let cap = state_get(iso, state, "_cap");
    let values = state_get(iso, state, "_values");
    let errors = state_get(iso, state, "_errors");
    if mode == 0 {
        if !is_ok { vm_combo_reject(iso, cap, val, active_depth); return }
        let _ = isolate.arr_set(iso, values, idx, val);
        let pending = value.js_as_int(state_get(iso, state, "_pending")) - 1;
        state_set(iso, state, "_pending", value.js_from_int(pending));
        if pending <= 0 { vm_combo_finish_resolve(iso, state, active_depth) }
        return
    }
    if mode == 2 {
        let item = isolate.alloc_obj(iso);
        if item == 0 { return }
        if is_ok {
            state_set(iso, item, "status", isolate.alloc_str_from_y(iso, "fulfilled", true));
            state_set(iso, item, "value", val);
        } else {
            state_set(iso, item, "status", isolate.alloc_str_from_y(iso, "rejected", true));
            state_set(iso, item, "reason", val);
        }
        let _ = isolate.arr_set(iso, values, idx, item);
        let pending = value.js_as_int(state_get(iso, state, "_pending")) - 1;
        state_set(iso, state, "_pending", value.js_from_int(pending));
        if pending <= 0 { vm_combo_finish_resolve(iso, state, active_depth) }
        return
    }
    if mode == 3 {
        if is_ok {
            vm_combo_call_resolve_value(iso, cap, val, active_depth);
            return
        }
        let _ = isolate.arr_set(iso, errors, idx, val);
        let pending = value.js_as_int(state_get(iso, state, "_pending")) - 1;
        state_set(iso, state, "_pending", value.js_from_int(pending));
        if pending <= 0 { vm_combo_finish_aggregate(iso, state, active_depth) }
        return
    }
}

def vm_promise_combo_v2(iso: isolate.Isolate, mode: long, this_val: long, args: long, active_depth: long) noalloc -> long {
    if !value.js_is_handle(this_val, value.TAG_CLOSURE) || !isolate.closure_alive(iso, this_val)
        || (isolate.closure_flags(iso, this_val) & isolate.CLO_FLAG_CONSTRUCT) == 0 {
        raise_error_cstr(iso, 1, "Promise combinator called on a non-constructor");
        return value.js_undef()
    }
    let cap = vm_new_promise_capability(iso, this_val, active_depth);
    if iso.has_exc { return value.js_undef() }
    if cap == 0 { return 0 }
    let promise = state_get(iso, cap, "_promise");
    let rkey = isolate.intern_atom_str(iso, "resolve");
    let promise_resolve = vm_get_prop(iso, this_val, rkey, active_depth);
    if iso.has_exc {
        let exc = vm_take_exc(iso);
        vm_combo_reject(iso, cap, exc, active_depth);
        return promise
    }
    if !vm_combo_is_callable(iso, promise_resolve) {
        let e = isolate.alloc_error_cstr(iso, 1, "Promise resolve is not callable");
        vm_combo_reject(iso, cap, e, active_depth);
        return promise
    }
    let iterable = vm_arg(iso, args, 0);
    let items = vm_iterate_strict(iso, iterable, active_depth);
    if iso.has_exc {
        let exc = vm_take_exc(iso);
        if items != 0 { let _ = isolate.release_arr(iso, items); }
        vm_combo_reject(iso, cap, exc, active_depth);
        return promise
    }
    if items == 0 { return 0 }
    let n = isolate.arr_len(iso, items);
    let values = isolate.alloc_arr(iso, n < 8 ? 8 : n);
    let _ = isolate.arr_set_len(iso, values, n);
    let errors = isolate.alloc_arr(iso, n < 8 ? 8 : n);
    let _ = isolate.arr_set_len(iso, errors, n);
    let state = isolate.alloc_obj(iso);
    if state == 0 { let _ = isolate.release_arr(iso, items); return 0 }
    state_set(iso, state, "_mode", value.js_from_int(mode));
    state_set(iso, state, "_cap", cap);
    state_set(iso, state, "_values", values);
    state_set(iso, state, "_errors", errors);
    state_set(iso, state, "_pending", value.js_from_int(n + 1));
    state_set(iso, state, "_finished", value.js_bool(false));
    let then_key = isolate.intern_atom_str(iso, "then");
    for i in 0..n {
        let item = isolate.arr_get(iso, items, i);
        let one = isolate.alloc_arr(iso, 4);
        if one == 0 { let _ = isolate.release_arr(iso, items); return 0 }
        let _ = isolate.arr_push(iso, one, item);
        let next_promise = invoke_closure(iso, promise_resolve, this_val, one, active_depth);
        let _ = isolate.release_arr(iso, one);
        if iso.has_exc {
            let exc = vm_take_exc(iso);
            let _ = isolate.release_arr(iso, items);
            vm_combo_reject(iso, cap, exc, active_depth);
            return promise
        }
        let then_fn = vm_get_prop(iso, next_promise, then_key, active_depth);
        if iso.has_exc {
            let exc = vm_take_exc(iso);
            let _ = isolate.release_arr(iso, items);
            vm_combo_reject(iso, cap, exc, active_depth);
            return promise
        }
        if !vm_combo_is_callable(iso, then_fn) {
            let e = isolate.alloc_error_cstr(iso, 1, "Promise then is not a function");
            let _ = isolate.release_arr(iso, items);
            vm_combo_reject(iso, cap, e, active_depth);
            return promise
        }
        let onf = 0;
        let onr = 0;
        if mode == 1 {
            onf = state_get(iso, cap, "_resolve");
            onr = state_get(iso, cap, "_reject");
        } else {
            let box = isolate.alloc_arr(iso, 2);
            let _ = isolate.arr_push(iso, box, value.js_bool(false));
            let env = isolate.alloc_env(iso, 0);
            isolate.env_set(iso, env, 0, 0, state);
            isolate.env_set(iso, env, 0, 1, value.js_from_int(i));
            isolate.env_set(iso, env, 0, 2, box);
            onf = isolate.alloc_closure_flags(iso, NATIVE_PROM_COMBO_OK, env, isolate.CLO_FLAG_NATIVE);
            let _ = builtins.init_resolver_closure(iso, onf, false);
            if mode == 2 || mode == 3 {
                let box2 = isolate.alloc_arr(iso, 2);
                let _ = isolate.arr_push(iso, box2, value.js_bool(false));
                let env2 = isolate.alloc_env(iso, 0);
                isolate.env_set(iso, env2, 0, 0, state);
                isolate.env_set(iso, env2, 0, 1, value.js_from_int(i));
                isolate.env_set(iso, env2, 0, 2, box2);
                onr = isolate.alloc_closure_flags(iso, NATIVE_PROM_COMBO_ERR, env2, isolate.CLO_FLAG_NATIVE);
                let _ = builtins.init_resolver_closure(iso, onr, true);
            } else {
                onr = state_get(iso, cap, "_reject");
            }
        }
        let targs = isolate.alloc_arr(iso, 4);
        if targs == 0 { let _ = isolate.release_arr(iso, items); return 0 }
        let _ = isolate.arr_push(iso, targs, onf);
        let _ = isolate.arr_push(iso, targs, onr);
        let _ = invoke_closure(iso, then_fn, next_promise, targs, active_depth);
        let _ = isolate.release_arr(iso, targs);
        if iso.has_exc {
            let exc = vm_take_exc(iso);
            let _ = isolate.release_arr(iso, items);
            vm_combo_reject(iso, cap, exc, active_depth);
            return promise
        }
    }
    let _ = isolate.release_arr(iso, items);
    let pending = value.js_as_int(state_get(iso, state, "_pending")) - 1;
    state_set(iso, state, "_pending", value.js_from_int(pending));
    if pending <= 0 {
        if mode == 0 || mode == 2 { vm_combo_finish_resolve(iso, state, active_depth); }
        else if mode == 3 { vm_combo_finish_aggregate(iso, state, active_depth); }
    }
    promise
}

def vm_species_constructor(iso: isolate.Isolate, promise: long, active_depth: long) noalloc -> long {
    let ck = isolate.intern_atom_str(iso, "constructor");
    let cons = vm_get_prop(iso, promise, ck, active_depth);
    if iso.has_exc { return 0 }
    let g = isolate.intr_get(iso, isolate.INTR_GLOBAL);
    let pctor = 0;
    if g != 0 {
        let pk = isolate.intern_atom_str(iso, "Promise");
        pctor = vm_get_prop(iso, g, pk, active_depth);
        if iso.has_exc { return 0 }
    }
    let C = 0;
    if value.js_is_undef(cons) {
        C = pctor;
    } else if value.js_is_handle(cons, value.TAG_OBJ) || value.js_is_handle(cons, value.TAG_CLOSURE)
        || value.js_is_handle(cons, value.TAG_ARR) || value.js_is_handle(cons, value.TAG_PROMISE) {
        let sym = isolate.intr_get(iso, isolate.INTR_SYMBOL_SPECIES);
        if sym == 0 { C = pctor; }
        else {
            let skey = ops.op_key(iso, sym);
            let S = vm_get_prop(iso, cons, skey, active_depth);
            if iso.has_exc { return 0 }
            if value.js_is_undef(S) || value.js_is_null(S) { C = pctor; }
            else { C = S; }
        }
    } else {
        raise_error_cstr(iso, 1, "Promise constructor is not an object");
        return 0
    }
    let ctor_ok = value.js_is_handle(C, value.TAG_CLOSURE) && isolate.closure_alive(iso, C)
        && (isolate.closure_flags(iso, C) & isolate.CLO_FLAG_CONSTRUCT) != 0;
    if !ctor_ok {
        raise_error_cstr(iso, 1, "Promise species is not a constructor");
        return 0
    }
    C
}

def vm_promise_resolve_for(iso: isolate.Isolate, C: long, val: long, active_depth: long) noalloc -> long {
    if value.js_is_handle(val, value.TAG_PROMISE) && isolate.prom_alive(iso, val) {
        let ck = isolate.intern_atom_str(iso, "constructor");
        let vc = vm_get_prop(iso, val, ck, active_depth);
        if iso.has_exc { return value.js_undef() }
        if vc == C { return val }
    }
    let cap = vm_new_promise_capability(iso, C, active_depth);
    if iso.has_exc { return value.js_undef() }
    if cap == 0 { return 0 }
    let res = state_get(iso, cap, "_resolve");
    if !vm_combo_is_callable(iso, res) {
        raise_error_cstr(iso, 1, "Promise resolve capability is not callable");
        return value.js_undef()
    }
    let a = isolate.alloc_arr(iso, 4);
    if a != 0 {
        let _ = isolate.arr_push(iso, a, val);
        let _ = invoke_closure(iso, res, value.js_undef(), a, active_depth);
        let _ = isolate.release_arr(iso, a);
    }
    if iso.has_exc { return value.js_undef() }
    state_get(iso, cap, "_promise")
}

def vm_promise_finally_v2(iso: isolate.Isolate, this_val: long, args: long, active_depth: long) noalloc -> long {
    let is_obj = value.js_is_handle(this_val, value.TAG_OBJ) || value.js_is_handle(this_val, value.TAG_CLOSURE)
        || value.js_is_handle(this_val, value.TAG_ARR) || value.js_is_handle(this_val, value.TAG_PROMISE);
    if !is_obj {
        raise_error_cstr(iso, 1, "Promise.prototype.finally called on non-object");
        return value.js_undef()
    }
    let C = vm_species_constructor(iso, this_val, active_depth);
    if iso.has_exc { return value.js_undef() }
    let onfin = vm_arg(iso, args, 0);
    let then_f = onfin;
    let catch_f = onfin;
    if vm_combo_is_callable(iso, onfin) {
        let e1 = isolate.alloc_env(iso, 0);
        isolate.env_set(iso, e1, 0, 0, onfin);
        isolate.env_set(iso, e1, 0, 1, C);
        isolate.env_set(iso, e1, 0, 2, value.js_int(0));
        then_f = isolate.alloc_closure_flags(iso, 9020, e1, isolate.CLO_FLAG_NATIVE);
        let _ = builtins.init_resolver_closure(iso, then_f, false);
        let e2 = isolate.alloc_env(iso, 0);
        isolate.env_set(iso, e2, 0, 0, onfin);
        isolate.env_set(iso, e2, 0, 1, C);
        isolate.env_set(iso, e2, 0, 2, value.js_int(1));
        catch_f = isolate.alloc_closure_flags(iso, 9020, e2, isolate.CLO_FLAG_NATIVE);
        let _ = builtins.init_resolver_closure(iso, catch_f, false);
    }
    let tk = isolate.intern_atom_str(iso, "then");
    let then_fn = vm_get_prop(iso, this_val, tk, active_depth);
    if iso.has_exc { return value.js_undef() }
    if !vm_combo_is_callable(iso, then_fn) {
        raise_error_cstr(iso, 1, "Promise.prototype.finally receiver has no callable then");
        return value.js_undef()
    }
    let a = isolate.alloc_arr(iso, 4);
    if a == 0 { return 0 }
    let _ = isolate.arr_push(iso, a, then_f);
    let _ = isolate.arr_push(iso, a, catch_f);
    let r = invoke_closure(iso, then_fn, this_val, a, active_depth);
    let _ = isolate.release_arr(iso, a);
    r
}

def vm_promise_then_method(iso: isolate.Isolate, promise: long, args: long, active_depth: long, is_catch: bool) noalloc -> long {
    if !value.js_is_handle(promise, value.TAG_PROMISE) || !isolate.prom_alive(iso, promise) {
        raise_error_cstr(iso, 1, "Promise.prototype.then called on non-promise");
        return value.js_undef()
    }
    let onf = is_catch ? value.js_undef() : vm_arg(iso, args, 0);
    let onr = is_catch ? vm_arg(iso, args, 0) : vm_arg(iso, args, 1);
    if !vm_combo_is_callable(iso, onf) { onf = value.js_undef(); }
    if !vm_combo_is_callable(iso, onr) { onr = value.js_undef(); }
    let ck = isolate.intern_atom_str(iso, "constructor");
    let cons = vm_get_prop(iso, promise, ck, active_depth);
    if iso.has_exc { return value.js_undef() }
    let g = isolate.intr_get(iso, isolate.INTR_GLOBAL);
    let pctor = 0;
    if g != 0 {
        let pk = isolate.intern_atom_str(iso, "Promise");
        pctor = vm_get_prop(iso, g, pk, active_depth);
        if iso.has_exc { return value.js_undef() }
    }
    let C = 0;
    if value.js_is_undef(cons) {
        C = pctor;
    } else if value.js_is_handle(cons, value.TAG_OBJ) || value.js_is_handle(cons, value.TAG_CLOSURE)
        || value.js_is_handle(cons, value.TAG_ARR) || value.js_is_handle(cons, value.TAG_PROMISE) {
        let sym = isolate.intr_get(iso, isolate.INTR_SYMBOL_SPECIES);
        if sym == 0 { C = pctor; }
        else {
            let skey = ops.op_key(iso, sym);
            let S = vm_get_prop(iso, cons, skey, active_depth);
            if iso.has_exc { return value.js_undef() }
            if value.js_is_undef(S) || value.js_is_null(S) { C = pctor; }
            else { C = S; }
        }
    } else {
        raise_error_cstr(iso, 1, "Promise constructor is not an object");
        return value.js_undef()
    }
    let ctor_ok = value.js_is_handle(C, value.TAG_CLOSURE) && isolate.closure_alive(iso, C)
        && (isolate.closure_flags(iso, C) & isolate.CLO_FLAG_CONSTRUCT) != 0;
    if !ctor_ok {
        raise_error_cstr(iso, 1, "Promise species is not a constructor");
        return value.js_undef()
    }
    let is_intrinsic = isolate.closure_fn_id(iso, C) == native_ids.N_CTOR_PROMISE;
    if is_intrinsic {
        return isolate.promise_then(iso, promise, onf, onr)
    }
    let cap = vm_new_promise_capability(iso, C, active_depth);
    if iso.has_exc { return value.js_undef() }
    if cap == 0 { return 0 }
    let np = isolate.promise_then(iso, promise, onf, onr);
    if np == 0 {
        raise_error_cstr(iso, 1, "Promise reaction allocation failed");
        return value.js_undef()
    }
    let cap_res = state_get(iso, cap, "_resolve");
    let cap_rej = state_get(iso, cap, "_reject");
    let _ = isolate.promise_then(iso, np, cap_res, cap_rej);
    state_get(iso, cap, "_promise")
}

def vm_promise_catch_method(iso: isolate.Isolate, this_val: long, args: long, active_depth: long) noalloc -> long {
    let tk = isolate.intern_atom_str(iso, "then");
    let then_fn = vm_get_prop(iso, this_val, tk, active_depth);
    if iso.has_exc { return value.js_undef() }
    if !vm_combo_is_callable(iso, then_fn) {
        raise_error_cstr(iso, 1, "Promise.prototype.catch called on non-thenable");
        return value.js_undef()
    }
    let a = isolate.alloc_arr(iso, 4);
    if a == 0 { return 0 }
    let _ = isolate.arr_push(iso, a, value.js_undef());
    let _ = isolate.arr_push(iso, a, vm_arg(iso, args, 0));
    let r = invoke_closure(iso, then_fn, this_val, a, active_depth);
    let _ = isolate.release_arr(iso, a);
    r
}

def vm_promise_combo_cb(iso: isolate.Isolate, id: long, callee: long, args: long, active_depth: long) noalloc -> void {
    vm_combo_cb_v2(iso, id, callee, args, active_depth);
}

def vm_combo_get_iterator(iso: isolate.Isolate, iterable: long, active_depth: long) noalloc -> long {
    let sym = isolate.intr_get(iso, isolate.INTR_SYMBOL_ITERATOR);
    if sym == 0 { raise_error_cstr(iso, 1, "value is not iterable"); return 0 }
    let skey = ops.op_key(iso, sym);
    let meth = vm_get_prop(iso, iterable, skey, active_depth);
    if iso.has_exc { return 0 }
    if value.js_is_null(meth) || value.js_is_undef(meth) {
        raise_error_cstr(iso, 1, "value is not iterable");
        return 0
    }
    if !vm_combo_is_callable(iso, meth) {
        raise_error_cstr(iso, 1, "Symbol.iterator is not a function");
        return 0
    }
    let empty = isolate.alloc_arr(iso, 4);
    if empty == 0 { return 0 }
    let it = invoke_closure(iso, meth, iterable, empty, active_depth);
    let _ = isolate.release_arr(iso, empty);
    if iso.has_exc { return 0 }
    if !value.js_is_handle(it, value.TAG_OBJ) && !value.js_is_handle(it, value.TAG_CLOSURE) {
        raise_error_cstr(iso, 1, "iterator result is not an object");
        return 0
    }
    it
}

def vm_combo_close_on_error(iso: isolate.Isolate, it: long, err: long, active_depth: long) noalloc -> long {
    let ret_key = isolate.intern_atom_str(iso, "return");
    let ret = vm_get_prop(iso, it, ret_key, active_depth);
    if iso.has_exc { let _ = vm_take_exc(iso); return err }
    if value.js_is_null(ret) || value.js_is_undef(ret) { return err }
    if !vm_combo_is_callable(iso, ret) { return err }
    let empty = isolate.alloc_arr(iso, 4);
    if empty == 0 { return err }
    let r = invoke_closure(iso, ret, it, empty, active_depth);
    let _ = isolate.release_arr(iso, empty);
    if iso.has_exc { let _ = vm_take_exc(iso); }
    let _ = r;
    err
}

def vm_promise_combo_v3(iso: isolate.Isolate, mode: long, this_val: long, args: long, active_depth: long) noalloc -> long {
    if !value.js_is_handle(this_val, value.TAG_CLOSURE) || !isolate.closure_alive(iso, this_val)
        || (isolate.closure_flags(iso, this_val) & isolate.CLO_FLAG_CONSTRUCT) == 0 {
        raise_error_cstr(iso, 1, "Promise combinator called on a non-constructor");
        return value.js_undef()
    }
    let cap = vm_new_promise_capability(iso, this_val, active_depth);
    if iso.has_exc { return value.js_undef() }
    if cap == 0 { return 0 }
    let promise = state_get(iso, cap, "_promise");
    let rkey = isolate.intern_atom_str(iso, "resolve");
    let promise_resolve = vm_get_prop(iso, this_val, rkey, active_depth);
    if iso.has_exc {
        let exc = vm_take_exc(iso);
        vm_combo_reject(iso, cap, exc, active_depth);
        return promise
    }
    if !vm_combo_is_callable(iso, promise_resolve) {
        let e = isolate.alloc_error_cstr(iso, 1, "Promise resolve is not callable");
        vm_combo_reject(iso, cap, e, active_depth);
        return promise
    }
    let iterable = vm_arg(iso, args, 0);
    let it = vm_combo_get_iterator(iso, iterable, active_depth);
    if iso.has_exc {
        let exc = vm_take_exc(iso);
        vm_combo_reject(iso, cap, exc, active_depth);
        return promise
    }
    if it == 0 {
        let e = isolate.alloc_error_cstr(iso, 1, "value is not iterable");
        vm_combo_reject(iso, cap, e, active_depth);
        return promise
    }
    let next_key = isolate.intern_atom_str(iso, "next");
    let next_fn = vm_get_prop(iso, it, next_key, active_depth);
    if iso.has_exc {
        let exc = vm_take_exc(iso);
        vm_combo_reject(iso, cap, exc, active_depth);
        return promise
    }
    if !vm_combo_is_callable(iso, next_fn) {
        let e = isolate.alloc_error_cstr(iso, 1, "iterator next is not a function");
        vm_combo_reject(iso, cap, e, active_depth);
        return promise
    }
    let values = isolate.alloc_arr(iso, 8);
    let errors = isolate.alloc_arr(iso, 8);
    let state = isolate.alloc_obj(iso);
    if state == 0 { return 0 }
    state_set(iso, state, "_mode", value.js_from_int(mode));
    state_set(iso, state, "_cap", cap);
    state_set(iso, state, "_values", values);
    state_set(iso, state, "_errors", errors);
    state_set(iso, state, "_pending", value.js_from_int(1));
    state_set(iso, state, "_finished", value.js_bool(false));
    let done_key = isolate.intern_atom_str(iso, "done");
    let value_key = isolate.intern_atom_str(iso, "value");
    let then_key = isolate.intern_atom_str(iso, "then");
    let done = false;
    let count = 0;
    while !done && count < 1048576 {
        let empty = isolate.alloc_arr(iso, 4);
        if empty == 0 { return 0 }
        let step = invoke_closure(iso, next_fn, it, empty, active_depth);
        let _ = isolate.release_arr(iso, empty);
        if iso.has_exc {
            let exc = vm_take_exc(iso);
            let err = vm_combo_close_on_error(iso, it, exc, active_depth);
            vm_combo_reject(iso, cap, err, active_depth);
            return promise
        }
        let donev = vm_get_prop(iso, step, done_key, active_depth);
        if iso.has_exc {
            let exc = vm_take_exc(iso);
            vm_combo_reject(iso, cap, exc, active_depth);
            return promise
        }
        if ops.to_boolean(iso, donev) {
            done = true;
        } else {
            let val = vm_get_prop(iso, step, value_key, active_depth);
            if iso.has_exc {
                let exc = vm_take_exc(iso);
                vm_combo_reject(iso, cap, exc, active_depth);
                return promise
            }
            let idx = isolate.arr_len(iso, values);
            let _ = isolate.arr_push(iso, values, value.js_undef());
            let _ = isolate.arr_push(iso, errors, value.js_undef());
            let pending = value.js_as_int(state_get(iso, state, "_pending")) + 1;
            state_set(iso, state, "_pending", value.js_from_int(pending));
            let one = isolate.alloc_arr(iso, 4);
            if one == 0 { return 0 }
            let _ = isolate.arr_push(iso, one, val);
            let next_promise = invoke_closure(iso, promise_resolve, this_val, one, active_depth);
            let _ = isolate.release_arr(iso, one);
            if iso.has_exc {
                let exc = vm_take_exc(iso);
                let err = vm_combo_close_on_error(iso, it, exc, active_depth);
                vm_combo_reject(iso, cap, err, active_depth);
                return promise
            }
            let then_fn = vm_get_prop(iso, next_promise, then_key, active_depth);
            if iso.has_exc {
                let exc = vm_take_exc(iso);
                let err = vm_combo_close_on_error(iso, it, exc, active_depth);
                vm_combo_reject(iso, cap, err, active_depth);
                return promise
            }
            if !vm_combo_is_callable(iso, then_fn) {
                let e = isolate.alloc_error_cstr(iso, 1, "Promise then is not a function");
                let err = vm_combo_close_on_error(iso, it, e, active_depth);
                vm_combo_reject(iso, cap, err, active_depth);
                return promise
            }
            let onf = 0;
            let onr = 0;
            if mode == 1 {
                onf = state_get(iso, cap, "_resolve");
                onr = state_get(iso, cap, "_reject");
            } else {
                let box = isolate.alloc_arr(iso, 2);
                let _ = isolate.arr_push(iso, box, value.js_bool(false));
                let env = isolate.alloc_env(iso, 0);
                isolate.env_set(iso, env, 0, 0, state);
                isolate.env_set(iso, env, 0, 1, value.js_from_int(idx));
                isolate.env_set(iso, env, 0, 2, box);
                onf = isolate.alloc_closure_flags(iso, NATIVE_PROM_COMBO_OK, env, isolate.CLO_FLAG_NATIVE);
                let _ = builtins.init_resolver_closure(iso, onf, false);
                if mode == 2 || mode == 3 {
                    let box2 = isolate.alloc_arr(iso, 2);
                    let _ = isolate.arr_push(iso, box2, value.js_bool(false));
                    let env2 = isolate.alloc_env(iso, 0);
                    isolate.env_set(iso, env2, 0, 0, state);
                    isolate.env_set(iso, env2, 0, 1, value.js_from_int(idx));
                    isolate.env_set(iso, env2, 0, 2, box2);
                    onr = isolate.alloc_closure_flags(iso, NATIVE_PROM_COMBO_ERR, env2, isolate.CLO_FLAG_NATIVE);
                    let _ = builtins.init_resolver_closure(iso, onr, true);
                } else {
                    onr = state_get(iso, cap, "_reject");
                }
            }
            let targs = isolate.alloc_arr(iso, 4);
            if targs == 0 { return 0 }
            let _ = isolate.arr_push(iso, targs, onf);
            let _ = isolate.arr_push(iso, targs, onr);
            let _ = invoke_closure(iso, then_fn, next_promise, targs, active_depth);
            let _ = isolate.release_arr(iso, targs);
            if iso.has_exc {
                let exc = vm_take_exc(iso);
                let err = vm_combo_close_on_error(iso, it, exc, active_depth);
                vm_combo_reject(iso, cap, err, active_depth);
                return promise
            }
            count++;
        }
    }
    let pending = value.js_as_int(state_get(iso, state, "_pending")) - 1;
    state_set(iso, state, "_pending", value.js_from_int(pending));
    if pending <= 0 {
        if mode == 0 || mode == 2 { vm_combo_finish_resolve(iso, state, active_depth); }
        else if mode == 3 { vm_combo_finish_aggregate(iso, state, active_depth); }
    }
    promise
}

def vm_promise_combo(iso: isolate.Isolate, mode: long, args: long, active_depth: long) noalloc -> long {
    let iterable = vm_arg(iso, args, 0);
    let items = vm_iterate_strict(iso, iterable, active_depth);
    if iso.has_exc {
        let exc = iso.pending_exc;
        iso.has_exc = false;
        iso.pending_exc = value.js_undef();
        if items != 0 { let _ = isolate.release_arr(iso, items); }
        let rp = isolate.alloc_prom(iso, isolate.PROM_PENDING, 0);
        if rp != 0 { let _ = isolate.promise_settle(iso, rp, isolate.PROM_REJECTED, exc); }
        return rp
    }
    if items == 0 { return 0 }
    let n = isolate.arr_len(iso, items);
    let result = isolate.alloc_prom(iso, isolate.PROM_PENDING, 0);
    if result == 0 { let _ = isolate.release_arr(iso, items); return 0 }
    let values = isolate.alloc_arr(iso, 8);
    let _ = isolate.arr_set_len(iso, values, n);
    let errors = isolate.alloc_arr(iso, 8);
    let _ = isolate.arr_set_len(iso, errors, n);
    let state = isolate.alloc_obj(iso);
    state_set(iso, state, "_prom", result);
    state_set(iso, state, "_values", values);
    state_set(iso, state, "_errors", errors);
    state_set(iso, state, "_pending", value.js_from_int(n));
    state_set(iso, state, "_mode", value.js_from_int(mode));
    state_set(iso, state, "_settled", value.js_bool(false));
    if n == 0 {
        if mode == 0 || mode == 2 { vm_resolve_promise(iso, result, values, active_depth); }
        else if mode == 3 {
            let e = builtins.aggregate_error_create(iso, errors, "All promises were rejected");
            let _ = isolate.promise_settle(iso, result, isolate.PROM_REJECTED, e);
        }
        let _ = isolate.release_arr(iso, items);
        return result
    }
    for i in 0..n {
        let item = isolate.arr_get(iso, items, i);
        let p = 0;
        if value.js_is_handle(item, value.TAG_PROMISE) && isolate.prom_alive(iso, item) { p = item; }
        else {
            p = isolate.alloc_prom(iso, isolate.PROM_PENDING, 0);
            vm_resolve_promise(iso, p, item, active_depth);
        }
        let e = isolate.alloc_env(iso, 0);
        isolate.env_set(iso, e, 0, 0, state);
        isolate.env_set(iso, e, 0, 1, value.js_from_int(i));
        let onf = isolate.alloc_closure_flags(iso, NATIVE_PROM_COMBO_OK, e, isolate.CLO_FLAG_NATIVE);
        let onr = isolate.alloc_closure_flags(iso, NATIVE_PROM_COMBO_ERR, e, isolate.CLO_FLAG_NATIVE);
        let _ = isolate.promise_then(iso, p, onf, onr);
    }
    let _ = isolate.release_arr(iso, items);
    result
}

def vm_get_with_receiver(iso: isolate.Isolate, target: long, key: long, receiver: long, active_depth: long) noalloc -> long {
    if value.js_is_handle(target, value.TAG_OBJ) {
        if isolate.obj_class(iso, target) == isolate.CLS_PROXY { return vm_proxy_get_recv(iso, target, key, receiver, active_depth) }
        let cur = target;
        let d = 0;
        while value.js_is_handle(cur, value.TAG_OBJ) && d < 256 {
            if isolate.obj_class(iso, cur) == isolate.CLS_PROXY { return vm_proxy_get_recv(iso, cur, key, receiver, active_depth) }
            let attrs = isolate.obj_get_own_attrs(iso, cur, key);
            if attrs >= 0 {
                if (attrs & isolate.ATTR_ACCESSOR) != 0 {
                    let g = isolate.obj_get_own_getter(iso, cur, key);
                    if g != 0 {
                        let empty = isolate.alloc_arr(iso, 4);
                        let r = invoke_closure(iso, g, receiver, empty, active_depth);
                        let _ = isolate.release_arr(iso, empty);
                        return r
                    }
                    return value.js_undef()
                }
                return isolate.obj_get_own_raw(iso, cur, key)
            }
            let nxt = isolate.obj_proto(iso, cur);
            if !value.js_is_handle(nxt, value.TAG_OBJ) { break }
            cur = nxt;
            d++;
        }
        return value.js_undef()
    }
    vm_get_prop(iso, target, key, active_depth)
}
def vm_set_with_receiver(iso: isolate.Isolate, target: long, key: long, val: long, receiver: long, active_depth: long) noalloc -> bool {
    if value.js_is_handle(target, value.TAG_OBJ) {
        if isolate.obj_class(iso, target) == isolate.CLS_PROXY { return vm_proxy_set_recv(iso, target, key, val, receiver, active_depth) }
        let cur = target;
        let d = 0;
        while value.js_is_handle(cur, value.TAG_OBJ) && d < 256 {
            if isolate.obj_class(iso, cur) == isolate.CLS_PROXY { return vm_proxy_set_recv(iso, cur, key, val, receiver, active_depth) }
            let attrs = isolate.obj_get_own_attrs(iso, cur, key);
            if attrs >= 0 {
                if (attrs & isolate.ATTR_ACCESSOR) != 0 {
                    let st = isolate.obj_get_own_setter(iso, cur, key);
                    if st == 0 { return false }
                    let a = isolate.alloc_arr(iso, 4);
                    let _ = isolate.arr_push(iso, a, val);
                    let _ = invoke_closure(iso, st, receiver, a, active_depth);
                    let _ = isolate.release_arr(iso, a);
                    return !iso.has_exc
                }
                if (attrs & 1) == 0 { return false }
                if receiver == target { return vm_set_prop(iso, target, key, val, active_depth) }
                if value.js_is_handle(receiver, value.TAG_OBJ) || value.js_is_handle(receiver, value.TAG_ARR) { return vm_set_prop(iso, receiver, key, val, active_depth) }
                return false
            }
            let nxt = isolate.obj_proto(iso, cur);
            if !value.js_is_handle(nxt, value.TAG_OBJ) { break }
            cur = nxt;
            d++;
        }
        if value.js_is_handle(receiver, value.TAG_OBJ) || value.js_is_handle(receiver, value.TAG_ARR) { return vm_set_prop(iso, receiver, key, val, active_depth) }
        return false
    }
    vm_set_prop(iso, target, key, val, active_depth)
}
def vm_construct_newtarget(iso: isolate.Isolate, target: long, args_arr: long, new_target: long, active_depth: long) noalloc -> long {
    if value.js_is_handle(target, value.TAG_CLOSURE) && isolate.closure_alive(iso, target)
        && isolate.closure_fn_id(iso, target) == native_ids.N_CTOR_PROMISE {
        let ex = isolate.arr_len(iso, args_arr) > 0 ? isolate.arr_get(iso, args_arr, 0) : value.js_undef();
        if !value.js_is_handle(ex, value.TAG_CLOSURE) || !isolate.closure_alive(iso, ex) {
            raise_error_cstr(iso, 1, "Promise resolver is not a function");
            return value.js_undef()
        }
        let proto = isolate.intr_get(iso, isolate.INTR_PROM_PROTO);
        let pk = isolate.intern_atom_str(iso, "prototype");
        let pv = vm_get_prop(iso, new_target, pk, active_depth);
        if iso.has_exc { return value.js_undef() }
        if value.js_is_handle(pv, value.TAG_OBJ) { proto = pv; }
        return vm_promise_construct_exec(iso, ex, active_depth, proto)
    }
    if new_target == target { return vm_construct_value(iso, target, args_arr, active_depth) }
    if !value.js_is_handle(target, value.TAG_CLOSURE) || !isolate.closure_alive(iso, target) {
        return vm_construct_value(iso, target, args_arr, active_depth)
    }
    let proto_key = isolate.intern_atom_str(iso, "prototype");
    let pv = vm_get_prop(iso, new_target, proto_key, active_depth);
    let proto = value.js_is_handle(pv, value.TAG_OBJ) ? pv : isolate.intr_get(iso, isolate.INTR_OBJ_PROTO);
    let obj = isolate.alloc_obj_proto(iso, proto, isolate.CLS_ORDINARY);
    if obj == 0 { return 0 }
    let fields = isolate.closure_fields(iso, target);
    if fields != 0 {
        let fa = isolate.alloc_arr(iso, 8);
        let _ = invoke_closure(iso, fields, obj, fa, active_depth);
        let _ = isolate.release_arr(iso, fa);
        if iso.has_exc { return value.js_undef() }
    }
    let r = invoke_closure(iso, target, obj, args_arr, active_depth);
    if iso.has_exc { return value.js_undef() }
    if value.js_is_handle(r, value.TAG_OBJ) || value.js_is_handle(r, value.TAG_ARR) || value.js_is_handle(r, value.TAG_CLOSURE)
        || value.js_is_handle(r, value.TAG_PROMISE) { return r }
    obj
}
def vm_reflect_op(iso: isolate.Isolate, id: long, args: long, active_depth: long) noalloc -> long {
    let target = vm_arg(iso, args, 0);
    if id == native_ids.N_REF_APPLY {
        let this_arg = vm_arg(iso, args, 1);
        let list = vm_arg(iso, args, 2);
        let alist = list;
        let temp_list = 0;
        if !value.js_is_handle(list, value.TAG_ARR) {
            if value.js_is_handle(list, value.TAG_OBJ) {
                temp_list = vm_array_like_snapshot(iso, list, active_depth);
                if temp_list == 0 || iso.has_exc { raise_error_cstr(iso, 1, "CreateListFromArrayLike called on non-object"); return value.js_undef() }
                alist = temp_list;
            } else {
                raise_error_cstr(iso, 1, "CreateListFromArrayLike called on non-object");
                return value.js_undef()
            }
        }
        let r = 0;
        if value.js_is_handle(target, value.TAG_OBJ) && isolate.obj_class(iso, target) == isolate.CLS_PROXY {
            r = vm_proxy_call(iso, target, this_arg, alist, false, active_depth);
        } else if !value.js_is_handle(target, value.TAG_CLOSURE) || !isolate.closure_alive(iso, target) {
            raise_error_cstr(iso, 1, "target is not callable");
            r = value.js_undef();
        } else {
            r = invoke_closure(iso, target, this_arg, alist, active_depth);
        }
        if temp_list != 0 { let _ = isolate.release_arr(iso, temp_list); }
        return r
    }
    if id == native_ids.N_REF_CONSTRUCT {
        if !value.js_is_handle(target, value.TAG_CLOSURE) || !isolate.closure_alive(iso, target)
            || (isolate.closure_flags(iso, target) & isolate.CLO_FLAG_CONSTRUCT) == 0 {
            raise_error_cstr(iso, 1, "target is not a constructor");
            return value.js_undef()
        }
        let list = vm_arg(iso, args, 1);
        if !value.js_is_handle(list, value.TAG_ARR) { raise_error_cstr(iso, 1, "CreateListFromArrayLike called on non-object"); return value.js_undef() }
        let nt = isolate.arr_len(iso, args) > 2 ? vm_arg(iso, args, 2) : target;
        if value.js_is_undef(nt) { nt = target; }
        if !value.js_is_handle(nt, value.TAG_CLOSURE) || !isolate.closure_alive(iso, nt)
            || (isolate.closure_flags(iso, nt) & isolate.CLO_FLAG_CONSTRUCT) == 0 {
            raise_error_cstr(iso, 1, "newTarget is not a constructor");
            return value.js_undef()
        }
        return vm_construct_newtarget(iso, target, list, nt, active_depth)
    }
    if id == native_ids.N_REF_GET {
        let keyv = vm_arg(iso, args, 1);
        let key = vm_key_value(iso, keyv, active_depth);
        if key == -1 || iso.has_exc { return value.js_undef() }
        let rcv = isolate.arr_len(iso, args) > 2 ? vm_arg(iso, args, 2) : target;
        return vm_get_with_receiver(iso, target, key, rcv, active_depth)
    }
    if id == native_ids.N_REF_SET {
        let keyv = vm_arg(iso, args, 1);
        let val = vm_arg(iso, args, 2);
        let key = vm_key_value(iso, keyv, active_depth);
        if key == -1 || iso.has_exc { return value.js_bool(false) }
        let rcv = isolate.arr_len(iso, args) > 3 ? vm_arg(iso, args, 3) : target;
        return value.js_bool(vm_set_with_receiver(iso, target, key, val, rcv, active_depth))
    }
    if id == native_ids.N_REF_HAS {
        let keyv = vm_arg(iso, args, 1);
        let key = ops.op_key(iso, keyv);
        return value.js_bool(vm_has_prop(iso, target, key, keyv, active_depth))
    }
    if id == native_ids.N_REF_DELETE {
        let keyv = vm_arg(iso, args, 1);
        let key = ops.op_key(iso, keyv);
        if value.js_is_handle(target, value.TAG_OBJ) && isolate.obj_class(iso, target) == isolate.CLS_PROXY {
            return value.js_bool(vm_proxy_delete(iso, target, key, keyv, active_depth) != 0)
        }
        let r = isolate.obj_del_prop(iso, target, key);
        return value.js_bool(r > 0)
    }
    if id == native_ids.N_REF_OWN_KEYS {
        if value.js_is_handle(target, value.TAG_OBJ) && isolate.obj_class(iso, target) == isolate.CLS_PROXY {
            let trap = proxy_trap(iso, target, "ownKeys", active_depth);
            if trap != 0 {
                let a = isolate.alloc_arr(iso, 2);
                let _ = isolate.arr_push(iso, a, target);
                let r = invoke_closure(iso, trap, isolate.arr_get(iso, proxy_parts(iso, target), 1), a, active_depth);
                let _ = isolate.release_arr(iso, a);
                return r
            }
            let parts = proxy_parts(iso, target);
            if parts != 0 { target = isolate.arr_get(iso, parts, 0); }
        }
        return builtins.own_keys_all(iso, target)
    }
    if id == native_ids.N_REF_GET_PROTO {
        if value.js_is_handle(target, value.TAG_OBJ) && isolate.obj_class(iso, target) == isolate.CLS_PROXY {
            let trap = proxy_trap(iso, target, "getPrototypeOf", active_depth);
            if trap != 0 {
                let a = isolate.alloc_arr(iso, 2);
                let _ = isolate.arr_push(iso, a, target);
                let r = invoke_closure(iso, trap, isolate.arr_get(iso, proxy_parts(iso, target), 1), a, active_depth);
                let _ = isolate.release_arr(iso, a);
                return r
            }
            let parts = proxy_parts(iso, target);
            if parts != 0 { target = isolate.arr_get(iso, parts, 0); }
        }
        if value.js_is_handle(target, value.TAG_OBJ) { return isolate.obj_proto(iso, target) }
        return value.js_null()
    }
    if id == native_ids.N_REF_SET_PROTO {
        let proto = vm_arg(iso, args, 1);
        if value.js_is_handle(target, value.TAG_OBJ) && isolate.obj_class(iso, target) == isolate.CLS_PROXY {
            let trap = proxy_trap(iso, target, "setPrototypeOf", active_depth);
            if trap != 0 {
                let a = alloc_cb_args2(iso, target, proto);
                let r = invoke_closure(iso, trap, isolate.arr_get(iso, proxy_parts(iso, target), 1), a, active_depth);
                let _ = isolate.release_arr(iso, a);
                return value.js_bool(ops.to_boolean(iso, r))
            }
            let parts = proxy_parts(iso, target);
            if parts != 0 { target = isolate.arr_get(iso, parts, 0); }
        }
        if value.js_is_handle(target, value.TAG_OBJ) {
            return value.js_bool(isolate.obj_set_proto(iso, target, proto))
        }
        return value.js_bool(false)
    }
    if id == native_ids.N_REF_DEFINE_PROP || id == native_ids.N_REF_GET_OWN_DESC {
        if value.js_is_handle(target, value.TAG_OBJ) && isolate.obj_class(iso, target) == isolate.CLS_PROXY {
            if id == native_ids.N_REF_DEFINE_PROP { return value.js_bool(vm_proxy_define_prop(iso, target, vm_arg(iso, args, 1), vm_arg(iso, args, 2), active_depth)) }
            return vm_proxy_get_own_desc(iso, target, vm_arg(iso, args, 1), active_depth)
        }
        let callargs = isolate.alloc_arr(iso, 4);
        let _ = isolate.arr_push(iso, callargs, target);
        let _ = isolate.arr_push(iso, callargs, vm_arg(iso, args, 1));
        let _ = isolate.arr_push(iso, callargs, vm_arg(iso, args, 2));
        let nid = id == native_ids.N_REF_DEFINE_PROP ? native_ids.N_OBJ_DEFINE_PROP : native_ids.N_OBJ_GET_OWN_DESC;
        let r = builtins.call_native(iso, nid, value.js_undef(), callargs);
        let _ = isolate.release_arr(iso, callargs);
        if id == native_ids.N_REF_DEFINE_PROP && iso.has_exc {
            iso.has_exc = false; iso.pending_exc = value.js_undef();
            return value.js_bool(false)
        }
        return r
    }
    if id == native_ids.N_REF_IS_EXT {
        if value.js_is_handle(target, value.TAG_OBJ) && isolate.obj_class(iso, target) == isolate.CLS_PROXY {
            return value.js_bool(vm_proxy_is_ext(iso, target, active_depth))
        }
        if value.js_is_handle(target, value.TAG_OBJ) {
            let flags = isolate.obj_flags(iso, target);
            return value.js_bool((flags & (isolate.OBJ_FLAG_FROZEN | isolate.OBJ_FLAG_SEALED | isolate.OBJ_FLAG_NONEXT)) == 0)
        }
        return value.js_bool(true)
    }
    if id == native_ids.N_REF_PREVENT_EXT {
        if value.js_is_handle(target, value.TAG_OBJ) && isolate.obj_class(iso, target) == isolate.CLS_PROXY {
            return value.js_bool(vm_proxy_prevent_ext(iso, target, active_depth))
        }
        if value.js_is_handle(target, value.TAG_OBJ) { isolate.obj_or_flags(iso, target, isolate.OBJ_FLAG_NONEXT); }
        return value.js_bool(true)
    }
    value.js_undef()
}

def vm_json_revive_holder(iso: isolate.Isolate, holder: long, keyv: long, reviver: long, depth: long, active_depth: long) noalloc -> long {
    if depth > 128 { raise_error_cstr(iso, 1, "JSON reviver depth exceeded"); return value.js_undef() }
    let key_atom = ops.op_key(iso, keyv);
    let val = get_prop_value(iso, holder, key_atom);
    if value.js_is_handle(val, value.TAG_OBJ) {
        let keys = builtins.keys_array(iso, val);
        let n = isolate.arr_len(iso, keys);
        for i in 0..n {
            let kv = isolate.arr_get(iso, keys, i);
            let nv = vm_json_revive_holder(iso, val, kv, reviver, depth + 1, active_depth);
            if iso.has_exc { let _ = isolate.release_arr(iso, keys); return value.js_undef() }
            let ka = ops.op_key(iso, kv);
            if value.js_is_undef(nv) { let _ = isolate.obj_del_prop(iso, val, ka); }
            else { let _ = isolate.obj_set_prop(iso, val, ka, nv); }
        }
        let _ = isolate.release_arr(iso, keys);
    } else if value.js_is_handle(val, value.TAG_ARR) {
        let n = isolate.arr_len(iso, val);
        for i in 0..n {
            let ks = ops.format_number_to_slab(iso, value.js_from_int(i));
            let nv = vm_json_revive_holder(iso, val, ks, reviver, depth + 1, active_depth);
            let _ = isolate.release_str(iso, ks);
            if iso.has_exc { return value.js_undef() }
            if value.js_is_undef(nv) { let _ = isolate.arr_set(iso, val, i, value.js_undef()); }
            else { let _ = isolate.arr_set(iso, val, i, nv); }
        }
    }
    let a = alloc_cb_args2(iso, keyv, val);
    let r = invoke_closure(iso, reviver, holder, a, active_depth);
    let _ = isolate.release_arr(iso, a);
    r
}

const NATIVE_SIGNAL_TIMEOUT_FIRE = 9035;
const NATIVE_SIGNAL_ANY_PROPAGATE = 9036;
const NATIVE_ASYNC_GEN_FULFILLED = 9033;
const NATIVE_ASYNC_GEN_REJECTED = 9034;
const NATIVE_THENABLE_JOB = 9030;
const NATIVE_THENABLE_RESOLVE = 9031;
const NATIVE_THENABLE_REJECT = 9032;

const NATIVE_PROM_FINALLY_WRAP = 9020;
const NATIVE_PROM_FINALLY_OK = 9021;
const NATIVE_PROM_FINALLY_ERR = 9022;
const NATIVE_FROM_ASYNC_VALUE = 9040;
const NATIVE_FROM_ASYNC_NEXT = 9041;
const NATIVE_FROM_ASYNC_REJECT = 9042;
const NATIVE_FROM_ASYNC_CLOSE_DONE = 9043;
const NATIVE_ASYNC_RET_START = 9044;
const NATIVE_ASYNC_RET_OK = 9045;
const NATIVE_ASYNC_RET_ERR = 9046;
const NATIVE_ASYNC_GEN_UNWRAP_OK = 9047;
const NATIVE_ASYNC_GEN_UNWRAP_ERR = 9048;

def vm_promise_finally(iso: isolate.Isolate, this_val: long, args: long, active_depth: long) noalloc -> long {
    if !value.js_is_handle(this_val, value.TAG_PROMISE) || !isolate.prom_alive(iso, this_val) {
        raise_error_cstr(iso, 1, "Promise.prototype.finally called on non-promise");
        return 0
    }
    let onfin = vm_arg(iso, args, 0);
    if !value.js_is_handle(onfin, value.TAG_CLOSURE) || !isolate.closure_alive(iso, onfin) {
        return isolate.promise_then(iso, this_val, value.js_undef(), value.js_undef())
    }
    let e1 = isolate.alloc_env(iso, 0);
    isolate.env_set(iso, e1, 0, 0, onfin);
    isolate.env_set(iso, e1, 0, 1, value.js_int(0));
    let wf = isolate.alloc_closure_flags(iso, NATIVE_PROM_FINALLY_WRAP, e1, isolate.CLO_FLAG_NATIVE);
    let e2 = isolate.alloc_env(iso, 0);
    isolate.env_set(iso, e2, 0, 0, onfin);
    isolate.env_set(iso, e2, 0, 1, value.js_int(1));
    let wr = isolate.alloc_closure_flags(iso, NATIVE_PROM_FINALLY_WRAP, e2, isolate.CLO_FLAG_NATIVE);
    isolate.promise_then(iso, this_val, wf, wr)
}

def async_gen_attach(iso: isolate.Isolate, gen_obj: long, nextp: long, awaited: long, active_depth: long) noalloc -> void {
    let env = isolate.alloc_env(iso, 0);
    isolate.env_set(iso, env, 0, 0, gen_obj);
    isolate.env_set(iso, env, 0, 1, nextp);
    let cbf = isolate.alloc_closure_flags(iso, NATIVE_ASYNC_GEN_FULFILLED, env, isolate.CLO_FLAG_NATIVE);
    let cbr = isolate.alloc_closure_flags(iso, NATIVE_ASYNC_GEN_REJECTED, env, isolate.CLO_FLAG_NATIVE);
    let _ = active_depth;
    let _ = isolate.promise_then(iso, awaited, cbf, cbr);
}
def async_gen_is_suspended_yield(iso: isolate.Isolate, gen_obj: long) noalloc -> bool {
    let raw_idx = isolate.obj_meta_get(iso, gen_obj, 24);
    let idx = value.js_as_int(raw_idx);
    if idx < 0 || idx >= isolate.GEN_CAP { return false }
    let gp = iso.gen_base + idx * isolate.GEN_STRIDE;
    isolate.rd64(gp + GEN_STATE) == 1 && (isolate.rd64(gp + GEN_FLAGS) & GF_KIND_MASK) != 0
}

def async_gen_finish_and_drain(iso: isolate.Isolate, gen_obj: long, active_depth: long) noalloc -> void {
    let busy_k = isolate.intern_atom_str(iso, "__async_busy");
    let q_k = isolate.intern_atom_str(iso, "__async_q");
    let _ = isolate.obj_set_prop(iso, gen_obj, busy_k, value.js_bool(false));
    let q = isolate.obj_get_prop(iso, gen_obj, q_k);
    if !value.js_is_handle(q, value.TAG_ARR) { return }
    let qlen = isolate.arr_len(iso, q);
    if qlen <= 0 { return }
    let req = isolate.arr_get(iso, q, 0);
    for i in 1..qlen {
        let _ = isolate.arr_set(iso, q, i - 1, isolate.arr_get(iso, q, i));
    }
    isolate.arr_set_len(iso, q, qlen - 1);
    if !value.js_is_handle(req, value.TAG_ARR) || isolate.arr_len(iso, req) < 3 { return }
    let rp = isolate.arr_get(iso, req, 0);
    let rmode = value.js_as_int(isolate.arr_get(iso, req, 1));
    let rsent = isolate.arr_get(iso, req, 2);
    async_gen_run_request(iso, gen_obj, rp, rmode, rsent, active_depth);
}

def async_gen_run_request(iso: isolate.Isolate, gen_obj: long, p: long, mode: long, sent: long, active_depth: long) noalloc -> void {
    let busy_k = isolate.intern_atom_str(iso, "__async_busy");
    let _ = isolate.obj_set_prop(iso, gen_obj, busy_k, value.js_bool(true));
    // ES2025 27.6.3.7 AsyncGeneratorUnwrapYieldResumption: await return value before resuming suspended yield/yield*
    if mode == 1 && async_gen_is_suspended_yield(iso, gen_obj) {
        let pi = isolate.alloc_prom(iso, isolate.PROM_PENDING, 0);
        if pi != 0 {
            vm_resolve_promise(iso, pi, sent, active_depth);
            if iso.has_exc {
                let exc = vm_take_exc(iso);
                let _ = isolate.promise_settle(iso, p, isolate.PROM_REJECTED, exc);
                async_gen_finish_and_drain(iso, gen_obj, active_depth);
                return
            }
            let ue = isolate.alloc_env(iso, 0);
            isolate.env_set(iso, ue, 0, 0, gen_obj);
            isolate.env_set(iso, ue, 0, 1, p);
            let ok = isolate.alloc_closure_flags(iso, NATIVE_ASYNC_GEN_UNWRAP_OK, ue, isolate.CLO_FLAG_NATIVE);
            let er = isolate.alloc_closure_flags(iso, NATIVE_ASYNC_GEN_UNWRAP_ERR, ue, isolate.CLO_FLAG_NATIVE);
            let _ = isolate.promise_then(iso, pi, ok, er);
            return
        }
    }
    let res = resume_generator(iso, gen_obj, sent, mode, active_depth);
    if mode == 1 && !iso.has_exc && value.js_is_handle(res, value.TAG_OBJ) {
        let dv = isolate.obj_get_prop(iso, res, isolate.intern_atom_str(iso, "done"));
        if ops.to_boolean(iso, dv) {
            let rv = isolate.obj_get_prop(iso, res, isolate.intern_atom_str(iso, "value"));
            let je = isolate.alloc_env(iso, 0);
            isolate.env_set(iso, je, 0, 0, p);
            isolate.env_set(iso, je, 0, 1, rv);
            isolate.env_set(iso, je, 0, 2, gen_obj);
            let job = isolate.alloc_closure_flags(iso, NATIVE_ASYNC_RET_START, je, isolate.CLO_FLAG_NATIVE);
            let dummy = isolate.alloc_prom(iso, isolate.PROM_FULFILLED, value.js_undef());
            let _ = isolate.promise_then(iso, dummy, job, value.js_undef());
            return
        }
    }
    if !iso.has_exc && value.js_is_handle(res, value.TAG_PROMISE) && isolate.prom_alive(iso, res) {
        async_gen_attach(iso, gen_obj, p, res, active_depth);
        return
    }
    if iso.has_exc {
        let exc = vm_take_exc(iso);
        let _ = isolate.promise_settle(iso, p, isolate.PROM_REJECTED, exc);
    } else {
        let _ = isolate.promise_settle(iso, p, isolate.PROM_FULFILLED, res);
    }
    async_gen_finish_and_drain(iso, gen_obj, active_depth);
}

def vm_gen_method(iso: isolate.Isolate, this_val: long, args: long, mode: long, active_depth: long) noalloc -> long {
    let sent = vm_arg(iso, args, 0);
    let is_async = false;
    if value.js_is_handle(this_val, value.TAG_OBJ) {
        let pv = isolate.obj_get_prop(iso, this_val, isolate.intern_atom_str(iso, "__async_gen"));
        is_async = ops.to_boolean(iso, pv);
    }
    if !is_async { return resume_generator(iso, this_val, sent, mode, active_depth) }
    let p = isolate.alloc_prom(iso, isolate.PROM_PENDING, 0);
    let busy_k = isolate.intern_atom_str(iso, "__async_busy");
    if ops.to_boolean(iso, isolate.obj_get_prop(iso, this_val, busy_k)) {
        let q_k = isolate.intern_atom_str(iso, "__async_q");
        let q = isolate.obj_get_prop(iso, this_val, q_k);
        if !value.js_is_handle(q, value.TAG_ARR) {
            q = isolate.alloc_arr(iso, 4);
            let _ = isolate.obj_set_prop(iso, this_val, q_k, q);
        }
        let req = isolate.alloc_arr(iso, 4);
        let _ = isolate.arr_push(iso, req, p);
        let _ = isolate.arr_push(iso, req, value.js_int(mode));
        let _ = isolate.arr_push(iso, req, sent);
        let _ = isolate.arr_push(iso, q, req);
        return p
    }
    async_gen_run_request(iso, this_val, p, mode, sent, active_depth);
    p
}

def vm_json_apply(iso: isolate.Isolate, val: long, holder: long, key_str: long, repl: long, depth: long) noalloc -> long {
    if depth > 128 {
        raise_error_cstr(iso, 1, "Converting circular structure to JSON");
        return value.js_undef()
    }
    let v = val;
    if value.js_is_handle(v, value.TAG_OBJ) || value.js_is_handle(v, value.TAG_ARR) || value.js_is_handle(v, value.TAG_CLOSURE) {
        let tj = vm_get_prop(iso, v, isolate.intern_atom_str(iso, "toJSON"), depth);
        if iso.has_exc { return value.js_undef() }
        if value.js_is_handle(tj, value.TAG_CLOSURE) && isolate.closure_alive(iso, tj) {
            let ka = isolate.alloc_arr(iso, 4);
            let _ = isolate.arr_push(iso, ka, key_str);
            let r = invoke_closure(iso, tj, v, ka, depth);
            if iso.has_exc { return value.js_undef() }
            v = r;
        }
    }
    if value.js_is_handle(repl, value.TAG_CLOSURE) && isolate.closure_alive(iso, repl) {
        let ra = isolate.alloc_arr(iso, 4);
        let _ = isolate.arr_push(iso, ra, key_str);
        let _ = isolate.arr_push(iso, ra, v);
        let r2 = invoke_closure(iso, repl, holder, ra, depth);
        if iso.has_exc { return value.js_undef() }
        v = r2;
    }
    if value.js_is_handle(v, value.TAG_ARR) {
        let n = isolate.arr_len(iso, v);
        let out = isolate.alloc_arr(iso, n < 8 ? 8 : n);
        let mark = vm_root_push(iso, out);
        for i in 0..n {
            let ev = isolate.arr_get(iso, v, i);
            let ks = ops.format_number_to_slab(iso, value.js_from_int(i));
            let tv = vm_json_apply(iso, ev, v, ks, repl, depth + 1);
            let _ = isolate.release_str(iso, ks);
            if iso.has_exc { vm_root_restore(iso, mark); return value.js_undef() }
            let _ = isolate.arr_push(iso, out, tv);
        }
        vm_root_restore(iso, mark);
        return out
    }
    if value.js_is_handle(v, value.TAG_OBJ) {
        let out = isolate.alloc_obj(iso);
        let mark = vm_root_push(iso, out);
        let keys = builtins.keys_array(iso, v);
        let n = isolate.arr_len(iso, keys);
        for i in 0..n {
            let kv = isolate.arr_get(iso, keys, i);
            if !value.js_is_handle(kv, value.TAG_STR) { continue }
            let key = ops.op_key(iso, kv);
            let attrs = isolate.obj_get_own_attrs(iso, v, key);
            if attrs < 0 || (attrs & 2) == 0 { continue }
            let ev = vm_get_prop(iso, v, key, depth);
            if iso.last_status != isolate.STATUS_OK {
                iso.last_status = isolate.STATUS_OK;
                if !iso.has_exc { iso.has_exc = true; iso.pending_exc = isolate.alloc_error_cstr(iso, 1, "Cannot read properties of null or undefined"); }
                vm_root_restore(iso, mark); return value.js_undef()
            }
            let tv = vm_json_apply(iso, ev, v, kv, repl, depth + 1);
            if iso.has_exc { vm_root_restore(iso, mark); return value.js_undef() }
            if value.js_is_undef(tv) || value.js_is_handle(tv, value.TAG_CLOSURE) || value.js_is_symbol(tv) { continue }
            let _ = isolate.obj_set_prop(iso, out, key, tv);
        }
        let _ = isolate.release_arr(iso, keys);
        vm_root_restore(iso, mark);
        return out
    }
    v
}
def vm_abort_signal(iso: isolate.Isolate, sig: long, reason: long, active_depth: long) noalloc -> void {
    if !value.js_is_handle(sig, value.TAG_OBJ) { return }
    let abv = isolate.obj_get_prop(iso, sig, isolate.intern_atom_str(iso, "aborted"));
    if ops.to_boolean(iso, abv) { return }
    let _ = isolate.obj_set_prop(iso, sig, isolate.intern_atom_str(iso, "aborted"), value.js_bool(true));
    let rv = reason;
    if value.js_is_undef(rv) { rv = isolate.alloc_error_cstr(iso, 0, "This operation was aborted"); }
    let _ = isolate.obj_set_prop(iso, sig, isolate.intern_atom_str(iso, "reason"), rv);
    let list = isolate.obj_internal_get(iso, sig);
    let empty = isolate.alloc_arr(iso, 8);
    let oa = isolate.obj_get_prop(iso, sig, isolate.intern_atom_str(iso, "onabort"));
    if value.js_is_handle(oa, value.TAG_CLOSURE) && isolate.closure_alive(iso, oa) {
        let _ = invoke_closure(iso, oa, sig, empty, active_depth);
        if iso.has_exc { iso.has_exc = false; iso.pending_exc = value.js_undef(); }
    }
    if value.js_is_handle(list, value.TAG_ARR) {
        let n = isolate.arr_len(iso, list);
        for i in 0..n {
            let fn = isolate.arr_get(iso, list, i);
            if value.js_is_handle(fn, value.TAG_CLOSURE) && isolate.closure_alive(iso, fn) {
                let _ = invoke_closure(iso, fn, sig, empty, active_depth);
                if iso.has_exc { iso.has_exc = false; iso.pending_exc = value.js_undef(); }
            }
        }
        let _ = isolate.arr_set_len(iso, list, 0);
    }
    let _ = isolate.release_arr(iso, empty);
}
def vm_proxy_enum_keys(iso: isolate.Isolate, p: long, active_depth: long) noalloc -> long {
    let parts = proxy_parts(iso, p);
    let out = isolate.alloc_arr(iso, 8);
    if parts == 0 { return out }
    let target = isolate.arr_get(iso, parts, 0);
    let handler = isolate.arr_get(iso, parts, 1);
    let keys = 0;
    let otrap = proxy_trap(iso, p, "ownKeys", active_depth);
    if otrap != 0 {
        let oa = isolate.alloc_arr(iso, 4);
        let _ = isolate.arr_push(iso, oa, target);
        keys = invoke_closure(iso, otrap, handler, oa, active_depth);
        let _ = isolate.release_arr(iso, oa);
        if iso.has_exc { return out }
    } else {
        keys = isolate.obj_own_keys(iso, target);
    }
    if !value.js_is_handle(keys, value.TAG_ARR) { return out }
    let n = isolate.arr_len(iso, keys);
    let gopt = proxy_trap(iso, p, "getOwnPropertyDescriptor", active_depth);
    for i in 0..n {
        let kv = isolate.arr_get(iso, keys, i);
        if !value.js_is_handle(kv, value.TAG_STR) && !value.js_is_symbol(kv) { continue }
        let desc = value.js_undef();
        if gopt != 0 {
            let ga = isolate.alloc_arr(iso, 4);
            let _ = isolate.arr_push(iso, ga, target);
            let _ = isolate.arr_push(iso, ga, kv);
            desc = invoke_closure(iso, gopt, handler, ga, active_depth);
            let _ = isolate.release_arr(iso, ga);
            if iso.has_exc { return out }
        } else {
            let key = ops.op_key(iso, kv);
            desc = builtins.get_own_descriptor(iso, target, key);
        }
        if value.js_is_undef(desc) || value.js_is_null(desc) { continue }
        let en = vm_get_prop(iso, desc, isolate.intern_atom_str(iso, "enumerable"), active_depth);
        if iso.has_exc { return out }
        if ops.to_boolean(iso, en) { let _ = isolate.arr_push(iso, out, kv); }
    }
    out
}
def vm_array_writeback(iso: isolate.Isolate, recv: long, arr: long, active_depth: long) noalloc -> void {
    if !value.js_is_handle(recv, value.TAG_OBJ) && !value.js_is_handle(recv, value.TAG_CLOSURE) { return }
    let n = isolate.arr_len(iso, arr);
    for i in 0..n {
        let k = ops.format_number_to_slab(iso, value.js_from_int(i));
        let key = isolate.key_from_string_handle(iso, k);
        let _ = isolate.release_str(iso, k);
        let _ = vm_set_prop(iso, recv, key, isolate.arr_get(iso, arr, i), active_depth);
    }
    let _ = vm_set_prop(iso, recv, isolate.intern_atom_str(iso, "length"), value.js_from_int(n), active_depth);
}

def vm_take_exc(iso: isolate.Isolate) noalloc -> long {
    let exc = iso.pending_exc;
    iso.has_exc = false;
    iso.pending_exc = value.js_undef();
    iso.last_status = isolate.STATUS_OK;
    exc
}

def vm_str_eq_lit(iso: isolate.Isolate, sh: long, lit: str) noalloc -> bool {
    if !value.js_is_handle(sh, value.TAG_STR) { return false }
    let n = isolate.str_byte_len(iso, sh);
    if n != len(lit) { return false }
    let a = isolate.str_data_addr(iso, sh);
    for i in 0..n {
        if isolate.rd8(a + i) != (lit[i] as long) { return false }
    }
    true
}

def vm_from_async_reject(iso: isolate.Isolate, st: long, exc: long) noalloc -> void {
    let _ = isolate.promise_settle(iso, isolate.arr_get(iso, st, 7), isolate.PROM_REJECTED, exc);
}

def vm_from_async_await(iso: isolate.Isolate, st: long, val: long, kind: long, active_depth: long) noalloc -> void {
    let p = isolate.alloc_prom(iso, isolate.PROM_PENDING, 0);
    if p == 0 { return }
    vm_resolve_promise(iso, p, val, active_depth);
    if iso.has_exc {
        let exc = vm_take_exc(iso);
        vm_from_async_reject(iso, st, exc);
        return
    }
    let env = isolate.alloc_env(iso, 0);
    if env == 0 { return }
    isolate.env_set(iso, env, 0, 0, st);
    let id = kind == 1 ? NATIVE_FROM_ASYNC_NEXT : NATIVE_FROM_ASYNC_VALUE;
    let okc = isolate.alloc_closure_flags(iso, id, env, isolate.CLO_FLAG_NATIVE);
    let errc = isolate.alloc_closure_flags(iso, NATIVE_FROM_ASYNC_REJECT, env, isolate.CLO_FLAG_NATIVE);
    let _ = isolate.promise_then(iso, p, okc, errc);
}

def vm_from_async_process(iso: isolate.Isolate, st: long, val: long, active_depth: long) noalloc -> void {
    let mapv = isolate.arr_get(iso, st, 1);
    let r = val;
    if value.js_is_handle(mapv, value.TAG_CLOSURE) && isolate.closure_alive(iso, mapv) {
        let idx = value.js_as_int(isolate.arr_get(iso, st, 4));
        let args = alloc_cb_args2(iso, val, value.js_from_int(idx));
        r = invoke_closure(iso, mapv, isolate.arr_get(iso, st, 2), args, active_depth);
        let _ = isolate.release_arr(iso, args);
        if iso.has_exc {
            let exc = vm_take_exc(iso);
            vm_from_async_reject(iso, st, exc);
            return
        }
    }
    vm_from_async_await(iso, st, r, 0, active_depth);
}

def vm_from_async_advance(iso: isolate.Isolate, st: long, active_depth: long) noalloc -> void {
    let mode = value.js_as_int(isolate.arr_get(iso, st, 3));
    let idx = value.js_as_int(isolate.arr_get(iso, st, 4));
    if mode == 0 {
        let total = value.js_as_int(isolate.arr_get(iso, st, 6));
        if idx >= total {
            let _ = isolate.promise_settle(iso, isolate.arr_get(iso, st, 7), isolate.PROM_FULFILLED, isolate.arr_get(iso, st, 0));
            return
        }
        let items = isolate.arr_get(iso, st, 5);
        vm_from_async_process(iso, st, isolate.arr_get(iso, items, idx), active_depth);
        return
    }
    let it = isolate.arr_get(iso, st, 5);
    let nextfn = vm_get_prop(iso, it, isolate.intern_atom_str(iso, "next"), active_depth);
    if iso.has_exc {
        let exc = vm_take_exc(iso);
        vm_from_async_reject(iso, st, exc);
        return
    }
    if !value.js_is_handle(nextfn, value.TAG_CLOSURE) || !isolate.closure_alive(iso, nextfn) {
        let e = isolate.alloc_error_cstr(iso, 1, "iterator next is not a function");
        vm_from_async_reject(iso, st, e);
        return
    }
    let empty = isolate.alloc_arr(iso, 8);
    let res = invoke_closure(iso, nextfn, it, empty, active_depth);
    let _ = isolate.release_arr(iso, empty);
    if iso.has_exc {
        let exc = vm_take_exc(iso);
        vm_from_async_reject(iso, st, exc);
        return
    }
    vm_from_async_await(iso, st, res, 1, active_depth);
}

def vm_from_async_start(iso: isolate.Isolate, this_val: long, args: long, active_depth: long) noalloc -> long {
    let src = vm_arg(iso, args, 0);
    let res_p = isolate.alloc_prom(iso, isolate.PROM_PENDING, 0);
    if res_p == 0 {
        raise_error_cstr(iso, 2, "out of memory");
        return 0
    }
    let mapv = vm_arg(iso, args, 1);
    if !value.js_is_undef(mapv) {
        if !value.js_is_handle(mapv, value.TAG_CLOSURE) || !isolate.closure_alive(iso, mapv) {
            let e = isolate.alloc_error_cstr(iso, 1, "mapfn is not a function");
            let _ = isolate.promise_settle(iso, res_p, isolate.PROM_REJECTED, e);
            return res_p
        }
    }
    if value.js_is_null(src) || value.js_is_undef(src) {
        let e = isolate.alloc_error_cstr(iso, 1, "items is not iterable");
        let _ = isolate.promise_settle(iso, res_p, isolate.PROM_REJECTED, e);
        return res_p
    }
    let mode = 0;
    let items = 0;
    let total = 0;
    let is_async = false;
    if value.js_is_handle(src, value.TAG_OBJ) {
        let ag = vm_get_prop(iso, src, isolate.intern_atom_str(iso, "__async_gen"), active_depth);
        if iso.has_exc {
            let exc = vm_take_exc(iso);
            let _ = isolate.promise_settle(iso, res_p, isolate.PROM_REJECTED, exc);
            return res_p
        }
        if !iso.has_exc && ops.to_boolean(iso, ag) { is_async = true; }
        if !is_async {
            let asym = isolate.intr_get(iso, isolate.INTR_SYMBOL_ASYNC_ITERATOR);
            if asym != 0 {
                let am = vm_get_prop(iso, src, ops.op_key(iso, asym), active_depth);
                if iso.has_exc {
                    let exc = vm_take_exc(iso);
                    let _ = isolate.promise_settle(iso, res_p, isolate.PROM_REJECTED, exc);
                    return res_p
                }
                if !value.js_is_null(am) && !value.js_is_undef(am) {
                    if value.js_is_handle(am, value.TAG_CLOSURE) && isolate.closure_alive(iso, am) { is_async = true; }
                    else {
                        let e = isolate.alloc_error_cstr(iso, 1, "Symbol.asyncIterator is not callable");
                        let _ = isolate.promise_settle(iso, res_p, isolate.PROM_REJECTED, e);
                        return res_p
                    }
                }
            }
        }
    }
    if is_async {
        let it = vm_get_async_iterator(iso, src, active_depth);
        if iso.has_exc {
            let exc = vm_take_exc(iso);
            let _ = isolate.promise_settle(iso, res_p, isolate.PROM_REJECTED, exc);
            return res_p
        }
        if it == 0 {
            let e = isolate.alloc_error_cstr(iso, 1, "value is not async iterable");
            let _ = isolate.promise_settle(iso, res_p, isolate.PROM_REJECTED, e);
            return res_p
        }
        mode = 1;
        items = it;
    } else {
        let arr = vm_iterate_to_array(iso, src, active_depth);
        if iso.has_exc {
            let exc = vm_take_exc(iso);
            let _ = isolate.promise_settle(iso, res_p, isolate.PROM_REJECTED, exc);
            return res_p
        }
        if arr == 0 {
            let e = isolate.alloc_error_cstr(iso, 2, "out of memory");
            let _ = isolate.promise_settle(iso, res_p, isolate.PROM_REJECTED, e);
            return res_p
        }
        mode = 0;
        items = arr;
        total = isolate.arr_len(iso, arr);
    }
    let out = isolate.alloc_arr(iso, 8);
    let st = isolate.alloc_arr(iso, 16);
    if out == 0 || st == 0 {
        let e = isolate.alloc_error_cstr(iso, 2, "out of memory");
        let _ = isolate.promise_settle(iso, res_p, isolate.PROM_REJECTED, e);
        return res_p
    }
    let _ = isolate.arr_push(iso, st, out);
    let _ = isolate.arr_push(iso, st, mapv);
    let _ = isolate.arr_push(iso, st, vm_arg(iso, args, 2));
    let _ = isolate.arr_push(iso, st, value.js_from_int(mode));
    let _ = isolate.arr_push(iso, st, value.js_from_int(0));
    let _ = isolate.arr_push(iso, st, items);
    let _ = isolate.arr_push(iso, st, value.js_from_int(total));
    let _ = isolate.arr_push(iso, st, res_p);
    let _ = isolate.release_arr(iso, out);
    if mode == 0 { let _ = isolate.release_arr(iso, items); }
    vm_from_async_advance(iso, st, active_depth);
    let _ = isolate.release_arr(iso, st);
    let _ = this_val;
    res_p
}

def vm_from_async2_reject(iso: isolate.Isolate, st: long, exc: long) noalloc -> void {
    let _ = isolate.promise_settle(iso, isolate.arr_get(iso, st, 7), isolate.PROM_REJECTED, exc);
}

def vm_from_async2_await(iso: isolate.Isolate, st: long, val: long, kind: long, active_depth: long) noalloc -> void {
    let p = isolate.alloc_prom(iso, isolate.PROM_PENDING, 0);
    if p == 0 { return }
    vm_resolve_promise(iso, p, val, active_depth);
    if iso.has_exc {
        let exc = vm_take_exc(iso);
        vm_from_async2_reject(iso, st, exc);
        return
    }
    let env = isolate.alloc_env(iso, 0);
    if env == 0 { return }
    isolate.env_set(iso, env, 0, 0, st);
    isolate.env_set(iso, env, 0, 1, value.js_from_int(kind));
    let id = kind == 1 ? NATIVE_FROM_ASYNC_NEXT : NATIVE_FROM_ASYNC_VALUE;
    let okc = isolate.alloc_closure_flags(iso, id, env, isolate.CLO_FLAG_NATIVE);
    let errc = isolate.alloc_closure_flags(iso, NATIVE_FROM_ASYNC_REJECT, env, isolate.CLO_FLAG_NATIVE);
    let _ = isolate.promise_then(iso, p, okc, errc);
}

def vm_from_async2_to_length(iso: isolate.Isolate, lv: long, active_depth: long) noalloc -> long {
    let pv = vm_to_primitive(iso, lv, 1, active_depth);
    if iso.has_exc { return -1 }
    let n = ops.to_number(iso, pv);
    if iso.has_exc { return -1 }
    if value.js_is_nan(n) { return 0 }
    let f = value.js_to_f64(n);
    if f <= 0.0 { return 0 }
    if f > 9007199254740991.0 { return 9007199254740991 }
    f as long
}

def vm_from_async2_close(iso: isolate.Isolate, st: long, active_depth: long) noalloc -> void {
    let mode = value.js_as_int(isolate.arr_get(iso, st, 3));
    if mode != 0 && mode != 1 { return }
    let it = isolate.arr_get(iso, st, 5);
    if !value.js_is_handle(it, value.TAG_OBJ) && !value.js_is_handle(it, value.TAG_CLOSURE) { return }
    let rk = isolate.intern_atom_str(iso, "return");
    let ret = vm_get_prop(iso, it, rk, active_depth);
    if iso.has_exc { let _ = vm_take_exc(iso); return }
    if value.js_is_null(ret) || value.js_is_undef(ret) { return }
    if !vm_combo_is_callable(iso, ret) { return }
    let empty = isolate.alloc_arr(iso, 4);
    if empty == 0 { return }
    let r = invoke_closure(iso, ret, it, empty, active_depth);
    let _ = isolate.release_arr(iso, empty);
    if iso.has_exc { let _ = vm_take_exc(iso); }
    let _ = r;
}

def vm_from_async2_abort(iso: isolate.Isolate, st: long, err: long, active_depth: long) noalloc -> void {
    let mode = value.js_as_int(isolate.arr_get(iso, st, 3));
    if mode == 0 || mode == 1 {
        let it = isolate.arr_get(iso, st, 5);
        if value.js_is_handle(it, value.TAG_OBJ) || value.js_is_handle(it, value.TAG_CLOSURE) {
            let rk = isolate.intern_atom_str(iso, "return");
            let ret = vm_get_prop(iso, it, rk, active_depth);
            if iso.has_exc {
                let _ = vm_take_exc(iso);
            } else if !value.js_is_null(ret) && !value.js_is_undef(ret) && vm_combo_is_callable(iso, ret) {
                let empty = isolate.alloc_arr(iso, 4);
                if empty == 0 { vm_from_async2_reject(iso, st, err); return }
                let r = invoke_closure(iso, ret, it, empty, active_depth);
                let _ = isolate.release_arr(iso, empty);
                if iso.has_exc {
                    let _ = vm_take_exc(iso);
                    vm_from_async2_reject(iso, st, err);
                    return
                }
                if value.js_is_handle(r, value.TAG_PROMISE) || value.js_is_handle(r, value.TAG_OBJ)
                    || value.js_is_handle(r, value.TAG_ARR) || value.js_is_handle(r, value.TAG_CLOSURE) {
                    let pw = isolate.alloc_prom(iso, isolate.PROM_PENDING, 0);
                    if pw != 0 {
                        vm_resolve_promise(iso, pw, r, active_depth);
                        if iso.has_exc {
                            let _ = vm_take_exc(iso);
                            vm_from_async2_reject(iso, st, err);
                            return
                        }
                        let env = isolate.alloc_env(iso, 0);
                        if env != 0 {
                            isolate.env_set(iso, env, 0, 0, st);
                            isolate.env_set(iso, env, 0, 1, err);
                            let done = isolate.alloc_closure_flags(iso, NATIVE_FROM_ASYNC_CLOSE_DONE, env, isolate.CLO_FLAG_NATIVE);
                            let _ = isolate.promise_then(iso, pw, done, done);
                            return
                        }
                    }
                }
            }
        }
    }
    vm_from_async2_reject(iso, st, err)
}

def vm_from_async2_define(iso: isolate.Isolate, st: long, val: long, active_depth: long) noalloc -> bool {
    let out = isolate.arr_get(iso, st, 0);
    let idx = value.js_as_int(isolate.arr_get(iso, st, 4));
    if value.js_is_handle(out, value.TAG_ARR) {
        if isolate.arr_set(iso, out, idx, val) { return true }
        let e = isolate.alloc_error_cstr(iso, 1, "Cannot define property");
        vm_from_async2_abort(iso, st, e, active_depth);
        return false
    }
    let ks = ops.format_number_to_slab(iso, value.js_from_int(idx));
    let key = isolate.key_from_string_handle(iso, ks);
    let desc = isolate.alloc_obj(iso);
    if desc == 0 {
        let _ = isolate.release_str(iso, ks);
        let e = isolate.alloc_error_cstr(iso, 2, "out of memory");
        vm_from_async2_reject(iso, st, e);
        return false
    }
    let _ = isolate.obj_set_prop(iso, desc, isolate.intern_atom_str(iso, "value"), val);
    let _ = isolate.obj_set_prop(iso, desc, isolate.intern_atom_str(iso, "writable"), value.js_bool(true));
    let _ = isolate.obj_set_prop(iso, desc, isolate.intern_atom_str(iso, "enumerable"), value.js_bool(true));
    let _ = isolate.obj_set_prop(iso, desc, isolate.intern_atom_str(iso, "configurable"), value.js_bool(true));
    let ok = false;
    if value.js_is_handle(out, value.TAG_OBJ) && isolate.obj_class(iso, out) == isolate.CLS_PROXY {
        let parts = proxy_parts(iso, out);
        if parts != 0 {
            let target = isolate.arr_get(iso, parts, 0);
            let handler = isolate.arr_get(iso, parts, 1);
            let trap = proxy_trap(iso, out, "defineProperty", active_depth);
            if trap != 0 {
                let a = alloc_cb_args3(iso, target, ks, desc);
                let r = invoke_closure(iso, trap, handler, a, active_depth);
                let _ = isolate.release_arr(iso, a);
                if iso.has_exc {
                    ok = false;
                } else if !ops.to_boolean(iso, r) {
                    raise_error_cstr(iso, 1, "Cannot define property");
                    ok = false;
                } else {
                    ok = true;
                }
            } else {
                ok = builtins.define_data_prop_desc(iso, target, key, desc);
            }
        }
    } else {
        ok = builtins.define_data_prop_desc(iso, out, key, desc);
    }
    let _ = isolate.release_str(iso, ks);
    if iso.has_exc {
        let exc = vm_take_exc(iso);
        vm_from_async2_abort(iso, st, exc, active_depth);
        return false
    }
    if !ok {
        let e = isolate.alloc_error_cstr(iso, 1, "Cannot define property");
        vm_from_async2_abort(iso, st, e, active_depth);
        return false
    }
    true
}

def vm_from_async2_finalize(iso: isolate.Isolate, st: long, active_depth: long) noalloc -> void {
    let out = isolate.arr_get(iso, st, 0);
    let idx = value.js_as_int(isolate.arr_get(iso, st, 4));
    if value.js_is_handle(out, value.TAG_ARR) {
        if !isolate.arr_set_len_checked(iso, out, idx) {
            let e = isolate.alloc_error_cstr(iso, 1, "Cannot set length");
            vm_from_async2_reject(iso, st, e);
            return
        }
    } else {
        let lk = isolate.intern_atom_str(iso, "length");
        let ok = vm_set_prop(iso, out, lk, value.js_from_int(idx), active_depth);
        if iso.has_exc {
            let exc = vm_take_exc(iso);
            vm_from_async2_reject(iso, st, exc);
            return
        }
        if !ok {
            let e = isolate.alloc_error_cstr(iso, 1, "Cannot set length");
            vm_from_async2_reject(iso, st, e);
            return
        }
    }
    let _ = isolate.promise_settle(iso, isolate.arr_get(iso, st, 7), isolate.PROM_FULFILLED, out);
}

def vm_from_async2_advance(iso: isolate.Isolate, st: long, active_depth: long) noalloc -> void {
    let mode = value.js_as_int(isolate.arr_get(iso, st, 3));
    let idx = value.js_as_int(isolate.arr_get(iso, st, 4));
    if mode == 2 {
        let total = value.js_as_int(isolate.arr_get(iso, st, 6));
        if idx >= total { vm_from_async2_finalize(iso, st, active_depth); return }
        let src = isolate.arr_get(iso, st, 9);
        let kv = ops.format_number_to_slab(iso, value.js_from_int(idx));
        let key = ops.op_key(iso, kv);
        let _ = isolate.release_str(iso, kv);
        let val = vm_get_prop(iso, src, key, active_depth);
        if iso.has_exc {
            let exc = vm_take_exc(iso);
            vm_from_async2_reject(iso, st, exc);
            return
        }
        vm_from_async2_await(iso, st, val, 0, active_depth);
        return
    }
    let it = isolate.arr_get(iso, st, 5);
    let nextfn = isolate.arr_get(iso, st, 8);
    let empty = isolate.alloc_arr(iso, 4);
    if empty == 0 { return }
    let res = invoke_closure(iso, nextfn, it, empty, active_depth);
    let _ = isolate.release_arr(iso, empty);
    if iso.has_exc {
        let exc = vm_take_exc(iso);
        vm_from_async2_reject(iso, st, exc);
        return
    }
    if mode == 1 {
        vm_from_async2_await(iso, st, res, 1, active_depth);
        return
    }
    if !value.js_is_handle(res, value.TAG_OBJ) && !value.js_is_handle(res, value.TAG_ARR)
        && !value.js_is_handle(res, value.TAG_CLOSURE) {
        let e = isolate.alloc_error_cstr(iso, 1, "iterator result is not an object");
        vm_from_async2_reject(iso, st, e);
        return
    }
    let dk = isolate.intern_atom_str(iso, "done");
    let donev = vm_get_prop(iso, res, dk, active_depth);
    if iso.has_exc {
        let exc = vm_take_exc(iso);
        vm_from_async2_reject(iso, st, exc);
        return
    }
    if ops.to_boolean(iso, donev) {
        vm_from_async2_finalize(iso, st, active_depth);
        return
    }
    let vk = isolate.intern_atom_str(iso, "value");
    let val = vm_get_prop(iso, res, vk, active_depth);
    if iso.has_exc {
        let exc = vm_take_exc(iso);
        vm_from_async2_reject(iso, st, exc);
        return
    }
    vm_from_async2_await(iso, st, val, 0, active_depth);
}

def vm_from_async2_after_value(iso: isolate.Isolate, st: long, val: long, active_depth: long) noalloc -> void {
    let mapv = isolate.arr_get(iso, st, 1);
    if vm_combo_is_callable(iso, mapv) {
        let idx = value.js_as_int(isolate.arr_get(iso, st, 4));
        let args = alloc_cb_args2(iso, val, value.js_from_int(idx));
        let r = invoke_closure(iso, mapv, isolate.arr_get(iso, st, 2), args, active_depth);
        let _ = isolate.release_arr(iso, args);
        if iso.has_exc {
            let exc = vm_take_exc(iso);
            vm_from_async2_abort(iso, st, exc, active_depth);
            return
        }
        vm_from_async2_await(iso, st, r, 2, active_depth);
        return
    }
    if !vm_from_async2_define(iso, st, val, active_depth) { return }
    let idx = value.js_as_int(isolate.arr_get(iso, st, 4)) + 1;
    let _ = isolate.arr_set(iso, st, 4, value.js_from_int(idx));
    vm_from_async2_advance(iso, st, active_depth);
}

def vm_from_async2_cb_next(iso: isolate.Isolate, callee: long, args: long, active_depth: long) noalloc -> void {
    let env = isolate.closure_env(iso, callee);
    let st = isolate.env_get(iso, env, 0, 0);
    let res = vm_arg(iso, args, 0);
    if !value.js_is_handle(res, value.TAG_OBJ) && !value.js_is_handle(res, value.TAG_ARR)
        && !value.js_is_handle(res, value.TAG_CLOSURE) {
        let e = isolate.alloc_error_cstr(iso, 1, "iterator result is not an object");
        vm_from_async2_reject(iso, st, e);
        return
    }
    let dk = isolate.intern_atom_str(iso, "done");
    let donev = vm_get_prop(iso, res, dk, active_depth);
    if iso.has_exc {
        let exc = vm_take_exc(iso);
        vm_from_async2_reject(iso, st, exc);
        return
    }
    if ops.to_boolean(iso, donev) {
        vm_from_async2_finalize(iso, st, active_depth);
        return
    }
    let vk = isolate.intern_atom_str(iso, "value");
    let val = vm_get_prop(iso, res, vk, active_depth);
    if iso.has_exc {
        let exc = vm_take_exc(iso);
        vm_from_async2_reject(iso, st, exc);
        return
    }
    let mode = value.js_as_int(isolate.arr_get(iso, st, 3));
    if mode == 1 {
        vm_from_async2_after_value(iso, st, val, active_depth);
    } else {
        vm_from_async2_await(iso, st, val, 0, active_depth);
    }
}

def vm_from_async2_cb_value(iso: isolate.Isolate, callee: long, args: long, active_depth: long) noalloc -> void {
    let env = isolate.closure_env(iso, callee);
    let st = isolate.env_get(iso, env, 0, 0);
    let kind = value.js_as_int(isolate.env_get(iso, env, 0, 1));
    let val = vm_arg(iso, args, 0);
    if kind == 0 {
        vm_from_async2_after_value(iso, st, val, active_depth);
        return
    }
    if !vm_from_async2_define(iso, st, val, active_depth) { return }
    let idx = value.js_as_int(isolate.arr_get(iso, st, 4)) + 1;
    let _ = isolate.arr_set(iso, st, 4, value.js_from_int(idx));
    vm_from_async2_advance(iso, st, active_depth);
}

def vm_from_async2_cb_reject(iso: isolate.Isolate, callee: long, args: long, active_depth: long) noalloc -> void {
    let env = isolate.closure_env(iso, callee);
    let st = isolate.env_get(iso, env, 0, 0);
    vm_from_async2_abort(iso, st, vm_arg(iso, args, 0), active_depth);
}

def vm_from_async2_start(iso: isolate.Isolate, this_val: long, args: long, active_depth: long) noalloc -> long {
    let src = vm_arg(iso, args, 0);
    let res_p = isolate.alloc_prom(iso, isolate.PROM_PENDING, 0);
    if res_p == 0 {
        raise_error_cstr(iso, 2, "out of memory");
        return 0
    }
    let mapv = vm_arg(iso, args, 1);
    if !value.js_is_undef(mapv) {
        if !vm_combo_is_callable(iso, mapv) {
            let e = isolate.alloc_error_cstr(iso, 1, "mapfn is not a function");
            let _ = isolate.promise_settle(iso, res_p, isolate.PROM_REJECTED, e);
            return res_p
        }
    }
    if value.js_is_null(src) || value.js_is_undef(src) {
        let e = isolate.alloc_error_cstr(iso, 1, "items is not iterable");
        let _ = isolate.promise_settle(iso, res_p, isolate.PROM_REJECTED, e);
        return res_p
    }
    let mode = 2;
    let it = 0;
    let len = 0;
    let used = false;
    if value.js_is_handle(src, value.TAG_OBJ) && isolate.obj_class(iso, src) == isolate.CLS_GENERATOR {
        let ag = isolate.obj_get_prop(iso, src, isolate.intern_atom_str(iso, "__async_gen"));
        if !value.js_is_undef(ag) && ops.to_boolean(iso, ag) {
            mode = 1;
            it = src;
            used = true;
        }
    }
    if !used {
        let asym = isolate.intr_get(iso, isolate.INTR_SYMBOL_ASYNC_ITERATOR);
        if asym != 0 {
            let am = vm_get_prop(iso, src, ops.op_key(iso, asym), active_depth);
            if iso.has_exc {
                let exc = vm_take_exc(iso);
                let _ = isolate.promise_settle(iso, res_p, isolate.PROM_REJECTED, exc);
                return res_p
            }
            if !value.js_is_null(am) && !value.js_is_undef(am) {
                if !vm_combo_is_callable(iso, am) {
                    let e = isolate.alloc_error_cstr(iso, 1, "Symbol.asyncIterator is not callable");
                    let _ = isolate.promise_settle(iso, res_p, isolate.PROM_REJECTED, e);
                    return res_p
                }
                let empty = isolate.alloc_arr(iso, 4);
                let r = invoke_closure(iso, am, src, empty, active_depth);
                let _ = isolate.release_arr(iso, empty);
                if iso.has_exc {
                    let exc = vm_take_exc(iso);
                    let _ = isolate.promise_settle(iso, res_p, isolate.PROM_REJECTED, exc);
                    return res_p
                }
                if !value.js_is_handle(r, value.TAG_OBJ) && !value.js_is_handle(r, value.TAG_ARR)
                    && !value.js_is_handle(r, value.TAG_CLOSURE) {
                    let e = isolate.alloc_error_cstr(iso, 1, "iterator result is not an object");
                    let _ = isolate.promise_settle(iso, res_p, isolate.PROM_REJECTED, e);
                    return res_p
                }
                mode = 1;
                it = r;
                used = true;
            }
        }
    }
    if !used {
        let sym = isolate.intr_get(iso, isolate.INTR_SYMBOL_ITERATOR);
        if sym != 0 {
            let im = vm_get_prop(iso, src, ops.op_key(iso, sym), active_depth);
            if iso.has_exc {
                let exc = vm_take_exc(iso);
                let _ = isolate.promise_settle(iso, res_p, isolate.PROM_REJECTED, exc);
                return res_p
            }
            if !value.js_is_null(im) && !value.js_is_undef(im) {
                if !vm_combo_is_callable(iso, im) {
                    let e = isolate.alloc_error_cstr(iso, 1, "Symbol.iterator is not callable");
                    let _ = isolate.promise_settle(iso, res_p, isolate.PROM_REJECTED, e);
                    return res_p
                }
                let empty = isolate.alloc_arr(iso, 4);
                let r = invoke_closure(iso, im, src, empty, active_depth);
                let _ = isolate.release_arr(iso, empty);
                if iso.has_exc {
                    let exc = vm_take_exc(iso);
                    let _ = isolate.promise_settle(iso, res_p, isolate.PROM_REJECTED, exc);
                    return res_p
                }
                if !value.js_is_handle(r, value.TAG_OBJ) && !value.js_is_handle(r, value.TAG_ARR)
                    && !value.js_is_handle(r, value.TAG_CLOSURE) {
                    let e = isolate.alloc_error_cstr(iso, 1, "iterator result is not an object");
                    let _ = isolate.promise_settle(iso, res_p, isolate.PROM_REJECTED, e);
                    return res_p
                }
                mode = 0;
                it = r;
                used = true;
            }
        }
    }
    if !used {
        mode = 2;
        let lv = vm_get_prop(iso, src, isolate.intern_atom_str(iso, "length"), active_depth);
        if iso.has_exc {
            let exc = vm_take_exc(iso);
            let _ = isolate.promise_settle(iso, res_p, isolate.PROM_REJECTED, exc);
            return res_p
        }
        len = vm_from_async2_to_length(iso, lv, active_depth);
        if iso.has_exc || len < 0 {
            let exc = iso.has_exc ? vm_take_exc(iso) : isolate.alloc_error_cstr(iso, 1, "Invalid length");
            let _ = isolate.promise_settle(iso, res_p, isolate.PROM_REJECTED, exc);
            return res_p
        }
    }
    let ctor_ok = value.js_is_handle(this_val, value.TAG_CLOSURE) && isolate.closure_alive(iso, this_val)
        && (isolate.closure_flags(iso, this_val) & isolate.CLO_FLAG_CONSTRUCT) != 0;
    let is_arr_ctor = ctor_ok && isolate.closure_fn_id(iso, this_val) == native_ids.N_CTOR_ARRAY;
    let out = 0;
    if ctor_ok && !is_arr_ctor {
        let cargs = isolate.alloc_arr(iso, 4);
        if cargs == 0 { return res_p }
        if mode == 2 { let _ = isolate.arr_push(iso, cargs, value.js_from_int(len)); }
        out = vm_construct_value(iso, this_val, cargs, active_depth);
        let _ = isolate.release_arr(iso, cargs);
        if iso.has_exc {
            let exc = vm_take_exc(iso);
            let _ = isolate.promise_settle(iso, res_p, isolate.PROM_REJECTED, exc);
            return res_p
        }
        if out == 0 {
            let e = isolate.alloc_error_cstr(iso, 1, "Cannot construct result");
            let _ = isolate.promise_settle(iso, res_p, isolate.PROM_REJECTED, e);
            return res_p
        }
    } else {
        if mode == 2 && len > 4294967295 {
            let e = isolate.alloc_error_cstr(iso, 2, "Invalid array length");
            let _ = isolate.promise_settle(iso, res_p, isolate.PROM_REJECTED, e);
            return res_p
        }
        out = isolate.alloc_arr(iso, 8);
        if out == 0 {
            let e = isolate.alloc_error_cstr(iso, 2, "out of memory");
            let _ = isolate.promise_settle(iso, res_p, isolate.PROM_REJECTED, e);
            return res_p
        }
    }
    let nextfn = 0;
    if mode != 2 {
        let nk = isolate.intern_atom_str(iso, "next");
        nextfn = vm_get_prop(iso, it, nk, active_depth);
        if iso.has_exc {
            let exc = vm_take_exc(iso);
            let _ = isolate.promise_settle(iso, res_p, isolate.PROM_REJECTED, exc);
            return res_p
        }
        if !vm_combo_is_callable(iso, nextfn) {
            let e = isolate.alloc_error_cstr(iso, 1, "iterator next is not a function");
            let _ = isolate.promise_settle(iso, res_p, isolate.PROM_REJECTED, e);
            return res_p
        }
    }
    let st = isolate.alloc_arr(iso, 16);
    if st == 0 {
        let e = isolate.alloc_error_cstr(iso, 2, "out of memory");
        let _ = isolate.promise_settle(iso, res_p, isolate.PROM_REJECTED, e);
        return res_p
    }
    let _ = isolate.arr_push(iso, st, out);
    let _ = isolate.arr_push(iso, st, mapv);
    let _ = isolate.arr_push(iso, st, vm_arg(iso, args, 2));
    let _ = isolate.arr_push(iso, st, value.js_from_int(mode));
    let _ = isolate.arr_push(iso, st, value.js_from_int(0));
    let _ = isolate.arr_push(iso, st, mode == 2 ? 0 : it);
    let _ = isolate.arr_push(iso, st, value.js_from_int(mode == 2 ? len : 0));
    let _ = isolate.arr_push(iso, st, res_p);
    let _ = isolate.arr_push(iso, st, nextfn);
    let _ = isolate.arr_push(iso, st, src);
    let _ = isolate.release_arr(iso, out);
    vm_from_async2_advance(iso, st, active_depth);
    let _ = isolate.release_arr(iso, st);
    res_p
}

def vm_src_put_cstr(iso: isolate.Isolate, pos: long, s: str) noalloc -> long {
    let n = len(s);
    if pos + n >= isolate.SRC_CAP { return -1 }
    for i in 0..n { isolate.wr8(iso.src_base + pos + i, s[i] as long); }
    pos + n
}

def vm_src_put_js_str(iso: isolate.Isolate, pos: long, sh: long) noalloc -> long {
    let n = isolate.str_byte_len(iso, sh);
    if pos + n >= isolate.SRC_CAP { return -1 }
    let p = isolate.str_data_ptr(iso, sh);
    for i in 0..n { isolate.wr8(iso.src_base + pos + i, isolate.rd8(p + i)); }
    pos + n
}

def vm_ctor_function(iso: isolate.Isolate, args: long, active_depth: long) noalloc -> long {
    let argc = value.js_is_handle(args, value.TAG_ARR) ? isolate.arr_len(iso, args) : 0;
    let pos = 0;
    pos = vm_src_put_cstr(iso, pos, "(function anonymous(");
    if pos < 0 { raise_error_cstr(iso, 2, "Function source too large"); return value.js_undef() }
    if argc > 1 {
        for i in 0..(argc - 1) {
            if i > 0 { pos = vm_src_put_cstr(iso, pos, ","); }
            let pv = ops.to_string(iso, isolate.arr_get(iso, args, i));
            if iso.has_exc { return value.js_undef() }
            if value.js_is_handle(pv, value.TAG_STR) {
                pos = vm_src_put_js_str(iso, pos, pv);
                let _ = isolate.release_str(iso, pv);
            }
            if pos < 0 { raise_error_cstr(iso, 2, "Function source too large"); return value.js_undef() }
        }
    }
    pos = vm_src_put_cstr(iso, pos, ") {
");
    if argc >= 1 {
        let bv = ops.to_string(iso, isolate.arr_get(iso, args, argc - 1));
        if iso.has_exc { return value.js_undef() }
        if value.js_is_handle(bv, value.TAG_STR) {
            pos = vm_src_put_js_str(iso, pos, bv);
            let _ = isolate.release_str(iso, bv);
        }
        if pos < 0 { raise_error_cstr(iso, 2, "Function source too large"); return value.js_undef() }
    }
    pos = vm_src_put_cstr(iso, pos, "
})");
    if pos < 0 { raise_error_cstr(iso, 2, "Function source too large"); return value.js_undef() }
    iso.src_len = pos;
    let fid = compiler.compile_dynamic(iso, -1);
    if fid < 0 {
        raise_error_cstr(iso, 3, "SyntaxError in Function constructor");
        return value.js_undef()
    }
    let wrap = make_closure_from_fn(iso, fid, 0, 0);
    if wrap == 0 { raise_error_cstr(iso, 2, "out of memory"); return value.js_undef() }
    let empty = isolate.alloc_arr(iso, 4);
    let r = invoke_closure(iso, wrap, isolate.intr_get(iso, isolate.INTR_GLOBAL), empty, active_depth);
    let _ = isolate.release_arr(iso, empty);
    r
}

def vm_eval_call(iso: isolate.Isolate, args: long, active_depth: long) noalloc -> long {
    let a0 = vm_arg(iso, args, 0);
    if !value.js_is_handle(a0, value.TAG_STR) { return a0 }
    let pos = vm_src_put_js_str(iso, 0, a0);
    if pos < 0 { raise_error_cstr(iso, 2, "eval source too large"); return value.js_undef() }
    iso.src_len = pos;
    let fid = compiler.compile_dynamic(iso, VM_EVAL_FORBID_ATOM);
    if fid < 0 {
        raise_error_cstr(iso, 3, "SyntaxError in eval");
        return value.js_undef()
    }
    let wrap = make_closure_from_fn(iso, fid, 0, 0);
    if wrap == 0 { raise_error_cstr(iso, 2, "out of memory"); return value.js_undef() }
    let empty = isolate.alloc_arr(iso, 4);
    let r = invoke_closure(iso, wrap, isolate.intr_get(iso, isolate.INTR_GLOBAL), empty, active_depth);
    let _ = isolate.release_arr(iso, empty);
    r
}

def vm_special_native(iso: isolate.Isolate, id: long, callee: long, this_val: long, args: long, active_depth: long, is_construct: bool) noalloc -> bool {
    VM_SPECIAL_HANDLED = false;
    if id == native_ids.N_PROM_THEN {
        VM_SPECIAL_RESULT = vm_promise_then_method(iso, this_val, args, active_depth, false);
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == native_ids.N_PROM_CATCH {
        VM_SPECIAL_RESULT = vm_promise_catch_method(iso, this_val, args, active_depth);
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == native_ids.N_PROM_WITH_RESOLVERS {
        let ctor_ok = value.js_is_handle(this_val, value.TAG_CLOSURE) && isolate.closure_alive(iso, this_val)
            && (isolate.closure_flags(iso, this_val) & isolate.CLO_FLAG_CONSTRUCT) != 0;
        if !ctor_ok {
            raise_error_cstr(iso, 1, "Promise.withResolvers called on a non-constructor");
            VM_SPECIAL_RESULT = value.js_undef();
            VM_SPECIAL_HANDLED = true;
            return true
        }
        let cap = vm_new_promise_capability(iso, this_val, active_depth);
        if iso.has_exc {
            VM_SPECIAL_RESULT = value.js_undef();
        } else if cap == 0 {
            VM_SPECIAL_RESULT = 0;
        } else {
            let out = isolate.alloc_obj(iso);
            if out == 0 {
                VM_SPECIAL_RESULT = 0;
            } else {
                let _ = isolate.obj_set_prop(iso, out, isolate.intern_atom_str(iso, "promise"), state_get(iso, cap, "_promise"));
                let _ = isolate.obj_set_prop(iso, out, isolate.intern_atom_str(iso, "resolve"), state_get(iso, cap, "_resolve"));
                let _ = isolate.obj_set_prop(iso, out, isolate.intern_atom_str(iso, "reject"), state_get(iso, cap, "_reject"));
                VM_SPECIAL_RESULT = out;
            }
        }
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == native_ids.N_PROM_TRY {
        let ctor_ok = value.js_is_handle(this_val, value.TAG_CLOSURE) && isolate.closure_alive(iso, this_val)
            && (isolate.closure_flags(iso, this_val) & isolate.CLO_FLAG_CONSTRUCT) != 0;
        if !ctor_ok {
            raise_error_cstr(iso, 1, "Promise.try called on a non-constructor");
            VM_SPECIAL_RESULT = value.js_undef();
            VM_SPECIAL_HANDLED = true;
            return true
        }
        let cb = vm_arg(iso, args, 0);
        let out = 0;
        let resolved_out = false;
        if !value.js_is_handle(cb, value.TAG_CLOSURE) || !isolate.closure_alive(iso, cb) {
            let cap = vm_new_promise_capability(iso, this_val, active_depth);
            if iso.has_exc {
                out = value.js_undef();
            } else if cap == 0 {
                out = 0;
            } else {
                let e = isolate.alloc_error_cstr(iso, 1, "Promise.try callback is not a function");
                vm_combo_reject(iso, cap, e, active_depth);
                if iso.has_exc { out = value.js_undef(); }
                else { out = state_get(iso, cap, "_promise"); }
            }
        } else {
            let n = isolate.arr_len(iso, args);
            let cbargs = isolate.alloc_arr(iso, n < 4 ? 4 : n);
            for i in 1..n { let _ = isolate.arr_push(iso, cbargs, isolate.arr_get(iso, args, i)); }
            let r = invoke_closure(iso, cb, value.js_undef(), cbargs, active_depth);
            let _ = isolate.release_arr(iso, cbargs);
            if iso.has_exc {
                let exc = vm_take_exc(iso);
                let cap = vm_new_promise_capability(iso, this_val, active_depth);
                if iso.has_exc {
                    out = value.js_undef();
                } else if cap == 0 {
                    out = 0;
                } else {
                    vm_combo_reject(iso, cap, exc, active_depth);
                    if iso.has_exc { out = value.js_undef(); }
                    else { out = state_get(iso, cap, "_promise"); }
                }
            } else if value.js_is_handle(r, value.TAG_PROMISE) && isolate.prom_alive(iso, r) {
                let ck = isolate.intern_atom_str(iso, "constructor");
                let vc = vm_get_prop(iso, r, ck, active_depth);
                if iso.has_exc {
                    out = value.js_undef();
                } else if vc == this_val {
                    out = r;
                    resolved_out = true;
                } else {
                    let cap = vm_new_promise_capability(iso, this_val, active_depth);
                    if iso.has_exc {
                        out = value.js_undef();
                    } else if cap == 0 {
                        out = 0;
                    } else {
                        vm_combo_call_resolve_value(iso, cap, r, active_depth);
                        if iso.has_exc { out = value.js_undef(); }
                        else { out = state_get(iso, cap, "_promise"); }
                    }
                }
            } else {
                let cap = vm_new_promise_capability(iso, this_val, active_depth);
                if iso.has_exc {
                    out = value.js_undef();
                } else if cap == 0 {
                    out = 0;
                } else {
                    vm_combo_call_resolve_value(iso, cap, r, active_depth);
                    if iso.has_exc { out = value.js_undef(); }
                    else { out = state_get(iso, cap, "_promise"); }
                }
            }
        }
        let _ = resolved_out;
        VM_SPECIAL_RESULT = out;
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == native_ids.N_U8_FROM_BASE64 || id == native_ids.N_U8_SET_FROM_BASE64 || id == native_ids.N_U8_TO_BASE64 {
        let is_to = id == native_ids.N_U8_TO_BASE64;
        let a0 = vm_arg(iso, args, 0);
        let opt = is_to ? a0 : vm_arg(iso, args, 1);
        let valid = value.js_is_handle(opt, value.TAG_OBJ);
        if is_to || id == native_ids.N_U8_SET_FROM_BASE64 {
            let recv_ok = false;
            if value.js_is_handle(this_val, value.TAG_OBJ) && isolate.obj_class(iso, this_val) == isolate.CLS_TYPED_ARRAY {
                let tm = isolate.obj_internal_get(iso, this_val);
                if value.js_is_handle(tm, value.TAG_ARR) && isolate.arr_len(iso, tm) >= 4
                    && value.js_as_int(isolate.arr_get(iso, tm, 3)) == 1 {
                    recv_ok = true;
                }
            }
            if !recv_ok { valid = false; }
        }
        if !is_to && !value.js_is_handle(a0, value.TAG_STR) { valid = false; }
        if valid {
            let plain = isolate.alloc_obj(iso);
            if plain != 0 {
                let av = vm_get_prop(iso, opt, isolate.intern_atom_str(iso, "alphabet"), active_depth);
                if iso.has_exc { VM_SPECIAL_RESULT = value.js_undef(); VM_SPECIAL_HANDLED = true; return true }
                let alpha_ok = value.js_is_undef(av);
                if value.js_is_handle(av, value.TAG_STR) {
                    alpha_ok = vm_str_eq_lit(iso, av, "base64") || vm_str_eq_lit(iso, av, "base64url");
                }
                if !value.js_is_undef(av) {
                    let _ = isolate.obj_set_prop(iso, plain, isolate.intern_atom_str(iso, "alphabet"), av);
                }
                if alpha_ok {
                    if is_to {
                        let ov = vm_get_prop(iso, opt, isolate.intern_atom_str(iso, "omitPadding"), active_depth);
                        if iso.has_exc {
                            let _ = isolate.release_obj(iso, plain);
                            VM_SPECIAL_RESULT = value.js_undef(); VM_SPECIAL_HANDLED = true; return true
                        }
                        if !value.js_is_undef(ov) {
                            let _ = isolate.obj_set_prop(iso, plain, isolate.intern_atom_str(iso, "omitPadding"), ov);
                        }
                    } else {
                        let lv = vm_get_prop(iso, opt, isolate.intern_atom_str(iso, "lastChunkHandling"), active_depth);
                        if iso.has_exc {
                            let _ = isolate.release_obj(iso, plain);
                            VM_SPECIAL_RESULT = value.js_undef(); VM_SPECIAL_HANDLED = true; return true
                        }
                        if !value.js_is_undef(lv) {
                            let _ = isolate.obj_set_prop(iso, plain, isolate.intern_atom_str(iso, "lastChunkHandling"), lv);
                        }
                    }
                }
                let na = isolate.alloc_arr(iso, 4);
                if na != 0 {
                    if is_to {
                        let _ = isolate.arr_push(iso, na, plain);
                    } else {
                        let _ = isolate.arr_push(iso, na, a0);
                        let _ = isolate.arr_push(iso, na, plain);
                    }
                }
                let _ = isolate.release_obj(iso, plain);
                if na != 0 {
                    let res = builtins.call_native(iso, id, this_val, na);
                    let _ = isolate.release_arr(iso, na);
                    VM_SPECIAL_RESULT = res;
                    VM_SPECIAL_HANDLED = true;
                    return true
                }
            }
        }
    }
    if ((id == native_ids.N_CTOR_UINT8_ARRAY || id == native_ids.N_CTOR_INT32_ARRAY || id == native_ids.N_CTOR_FLOAT64_ARRAY
        || id == native_ids.N_CTOR_INT8_ARRAY || id == native_ids.N_CTOR_UINT8_CLAMPED_ARRAY || id == native_ids.N_CTOR_INT16_ARRAY
        || id == native_ids.N_CTOR_UINT16_ARRAY || id == native_ids.N_CTOR_UINT32_ARRAY || id == native_ids.N_CTOR_FLOAT32_ARRAY)
        && isolate.arr_len(iso, args) > 0) {
        let a0 = vm_arg(iso, args, 0);
        if (value.js_is_handle(a0, value.TAG_OBJ) || value.js_is_handle(a0, value.TAG_CLOSURE))
            && !(value.js_is_handle(a0, value.TAG_OBJ) && isolate.obj_class(iso, a0) == isolate.CLS_ARRAYBUFFER) {
            let it = vm_get_iterator(iso, a0, active_depth);
            if it != 0 && !iso.has_exc {
                let vals = vm_iterate_strict(iso, a0, active_depth);
                if !iso.has_exc {
                    let na = isolate.alloc_arr(iso, 4);
                    let _ = isolate.arr_push(iso, na, vals);
                    VM_SPECIAL_RESULT = builtins.construct_native(iso, id, na);
                    let _ = isolate.release_arr(iso, na);
                    let _ = isolate.release_arr(iso, vals);
                } else { VM_SPECIAL_RESULT = value.js_undef(); }
                VM_SPECIAL_HANDLED = true;
                return true
            }
        }
    }
    if (id == native_ids.N_CTOR_DATE || id == native_ids.N_DATE_PARSE || id == native_ids.N_DATE_UTC
        || (id >= native_ids.N_DATE_SET_TIME && id <= native_ids.N_DATE_SET_UTCMS)) {
        let n = isolate.arr_len(iso, args);
        let need = false;
        for i in 0..n {
            let av = isolate.arr_get(iso, args, i);
            if !vm_is_primitive_val(av) && !(id == native_ids.N_CTOR_DATE && n == 1 && value.js_is_handle(av, value.TAG_OBJ) && isolate.obj_class(iso, av) == isolate.CLS_DATE) { need = true; }
        }
        if need {
            let na = isolate.alloc_arr(iso, n < 4 ? 4 : n);
            let failed = false;
            let hint = 1;
            if id == native_ids.N_DATE_PARSE { hint = 2; }
            else if id == native_ids.N_CTOR_DATE && n == 1 { hint = 0; }
            for i in 0..n {
                let av = isolate.arr_get(iso, args, i);
                if !vm_is_primitive_val(av) {
                    if id == native_ids.N_CTOR_DATE && n == 1 && value.js_is_handle(av, value.TAG_OBJ) && isolate.obj_class(iso, av) == isolate.CLS_DATE {
                        // keep Date object as-is
                    } else {
                        av = vm_to_primitive(iso, av, hint, active_depth);
                        if iso.has_exc { failed = true; break; }
                    }
                }
                let _ = isolate.arr_push(iso, na, av);
            }
            if !failed {
                if is_construct { VM_SPECIAL_RESULT = builtins.construct_native(iso, id, na); }
                else { VM_SPECIAL_RESULT = builtins.call_native(iso, id, this_val, na); }
            } else { VM_SPECIAL_RESULT = value.js_undef(); }
            let _ = isolate.release_arr(iso, na);
            VM_SPECIAL_HANDLED = true;
            return true
        }
    }
    if ((id == native_ids.N_IS_NAN || id == native_ids.N_GLOBAL_IS_NAN || id == native_ids.N_IS_FINITE
        || id == native_ids.N_GLOBAL_IS_FINITE) && isolate.arr_len(iso, args) > 0) {
        let a0 = vm_arg(iso, args, 0);
        if !vm_is_primitive_val(a0) {
            let pv = vm_to_primitive(iso, a0, 1, active_depth);
            if !iso.has_exc {
                let na = isolate.alloc_arr(iso, 4);
                let _ = isolate.arr_push(iso, na, pv);
                VM_SPECIAL_RESULT = builtins.call_native(iso, id, this_val, na);
                let _ = isolate.release_arr(iso, na);
            } else { VM_SPECIAL_RESULT = value.js_undef(); }
            VM_SPECIAL_HANDLED = true;
            return true
        }
    }
    if (id == native_ids.N_ENCODE_URI || id == native_ids.N_DECODE_URI || id == native_ids.N_ENCODE_URI_COMPONENT
        || id == native_ids.N_DECODE_URI_COMPONENT) && isolate.arr_len(iso, args) > 0 {
        let a0 = vm_arg(iso, args, 0);
        if !vm_is_primitive_val(a0) {
            let pv = vm_to_primitive(iso, a0, 2, active_depth);
            if !iso.has_exc {
                let na = isolate.alloc_arr(iso, 4);
                let _ = isolate.arr_push(iso, na, pv);
                VM_SPECIAL_RESULT = builtins.call_native(iso, id, this_val, na);
                let _ = isolate.release_arr(iso, na);
            } else { VM_SPECIAL_RESULT = value.js_undef(); }
            VM_SPECIAL_HANDLED = true;
            return true
        }
    }
    if ((id == native_ids.N_CTOR_ERROR || id == native_ids.N_CTOR_TYPE_ERROR || id == native_ids.N_CTOR_RANGE_ERROR
        || id == native_ids.N_CTOR_SYNTAX_ERROR || id == native_ids.N_CTOR_REFERENCE_ERROR || id == native_ids.N_CTOR_EVAL_ERROR
        || id == native_ids.N_CTOR_URI_ERROR || id == native_ids.N_CTOR_AGGREGATE_ERROR) && isolate.arr_len(iso, args) > 0) {
        let n = isolate.arr_len(iso, args);
        let idx = id == native_ids.N_CTOR_AGGREGATE_ERROR ? 1 : 0;
        let av = idx < n ? isolate.arr_get(iso, args, idx) : value.js_undef();
        if !vm_is_primitive_val(av) {
            let pv = vm_to_primitive(iso, av, 2, active_depth);
            if !iso.has_exc {
                let na = isolate.alloc_arr(iso, n < 4 ? 4 : n);
                for i in 0..n {
                    if i == idx { let _ = isolate.arr_push(iso, na, pv); }
                    else { let _ = isolate.arr_push(iso, na, isolate.arr_get(iso, args, i)); }
                }
                VM_SPECIAL_RESULT = builtins.construct_native(iso, id, na);
                let _ = isolate.release_arr(iso, na);
            } else { VM_SPECIAL_RESULT = value.js_undef(); }
            VM_SPECIAL_HANDLED = true;
            return true
        }
    }
    let str_coerce_id = id == native_ids.N_STR_CONCAT || id == native_ids.N_STR_INCLUDES || id == native_ids.N_STR_STARTS_WITH
        || id == native_ids.N_STR_ENDS_WITH || id == native_ids.N_STR_INDEX_OF || id == native_ids.N_STR_LAST_INDEX_OF
        || id == native_ids.N_STR_PAD_START || id == native_ids.N_STR_PAD_END || id == native_ids.N_STR_REPEAT
        || id == native_ids.N_STR_SLICE || id == native_ids.N_STR_SUBSTRING || id == native_ids.N_STR_SUBSTR
        || id == native_ids.N_STR_AT || id == native_ids.N_STR_CHAR_AT || id == native_ids.N_STR_CHAR_CODE_AT
        || id == native_ids.N_STR_CODE_POINT_AT || id == native_ids.N_STR_REPLACE || id == native_ids.N_STR_REPLACE_ALL
        || id == native_ids.N_STR_SPLIT || id == native_ids.N_STR_MATCH || id == native_ids.N_STR_SEARCH
        || id == native_ids.N_STR_MATCH_ALL || id == native_ids.N_STR_LOCALE_COMPARE;
    let math_coerce_id = (id >= native_ids.N_MATH_ABS && id <= native_ids.N_MATH_IMUL) || (id >= native_ids.N_MATH_FROUND && id <= native_ids.N_MATH_ATANH);
    if str_coerce_id || math_coerce_id {
        let n = isolate.arr_len(iso, args);
        let skip_conv = false;
        if (id == native_ids.N_STR_REPLACE || id == native_ids.N_STR_REPLACE_ALL) && n > 1
            && value.js_is_handle(isolate.arr_get(iso, args, 1), value.TAG_CLOSURE) { skip_conv = true; }
        let need_conv = false;
        if !skip_conv {
            for i in 0..n { if !vm_is_primitive_val(isolate.arr_get(iso, args, i)) { need_conv = true; } }
        }
        if need_conv {
            let na = isolate.alloc_arr(iso, n < 4 ? 4 : n);
            let failed = false;
            for i in 0..n {
                let av = isolate.arr_get(iso, args, i);
                if !vm_is_primitive_val(av) {
                    let conv = true;
                    let hint = 1;
                    if math_coerce_id { hint = 1; }
                    else if id == native_ids.N_STR_CONCAT || id == native_ids.N_STR_LOCALE_COMPARE { hint = 2; }
                    else if id == native_ids.N_STR_INCLUDES || id == native_ids.N_STR_STARTS_WITH || id == native_ids.N_STR_ENDS_WITH
                        || id == native_ids.N_STR_INDEX_OF || id == native_ids.N_STR_LAST_INDEX_OF { hint = i == 0 ? 2 : 1; }
                    else if id == native_ids.N_STR_PAD_START || id == native_ids.N_STR_PAD_END { hint = i == 0 ? 1 : 2; }
                    else if id == native_ids.N_STR_SPLIT { hint = i == 0 ? 2 : 1; if i == 0 && builtins.regexp_class_check(iso, av) { conv = false; } }
                    else if id == native_ids.N_STR_REPLACE || id == native_ids.N_STR_REPLACE_ALL { hint = 2; if i == 0 && builtins.regexp_class_check(iso, av) { conv = false; } }
                    else if id == native_ids.N_STR_MATCH || id == native_ids.N_STR_SEARCH || id == native_ids.N_STR_MATCH_ALL { hint = 2; if i == 0 && builtins.regexp_class_check(iso, av) { conv = false; } }
                    else { hint = 1; }
                    if conv {
                        av = vm_to_primitive(iso, av, hint, active_depth);
                        if iso.has_exc { failed = true; break; }
                    }
                }
                let _ = isolate.arr_push(iso, na, av);
            }
            if !failed {
                VM_SPECIAL_RESULT = builtins.call_native(iso, id, this_val, na);
            } else { VM_SPECIAL_RESULT = value.js_undef(); }
            let _ = isolate.release_arr(iso, na);
            VM_SPECIAL_HANDLED = true;
            return true
        }
    }
    if id == native_ids.N_OBJ_TO_STRING && value.js_is_handle(this_val, value.TAG_OBJ) {
        let sym = isolate.intr_get(iso, isolate.INTR_SYMBOL_TO_STRING_TAG);
        if sym != 0 {
            let tkey = ops.op_key(iso, sym);
            let tv = vm_get_prop(iso, this_val, tkey, active_depth);
            if iso.has_exc {
                VM_SPECIAL_RESULT = value.js_undef();
                VM_SPECIAL_HANDLED = true;
                return true
            }
            if value.js_is_handle(tv, value.TAG_STR) {
                let a = isolate.alloc_str_from_y(iso, "[object ", false);
                let b = isolate.str_concat(iso, a, tv);
                let _ = isolate.release_str(iso, a);
                let c = isolate.str_concat(iso, b, isolate.alloc_str_from_y(iso, "]", true));
                let _ = isolate.release_str(iso, b);
                VM_SPECIAL_RESULT = c;
                VM_SPECIAL_HANDLED = true;
                return true
            }
        }
    }
    if ((id == native_ids.N_CTOR_STRING || id == native_ids.N_CTOR_NUMBER) && isolate.arr_len(iso, args) > 0) {
        let a0 = vm_arg(iso, args, 0);
        if !vm_is_primitive_val(a0) {
            let hint = id == native_ids.N_CTOR_STRING ? 2 : 1;
            let pv = vm_to_primitive(iso, a0, hint, active_depth);
            if !iso.has_exc {
                let na = isolate.alloc_arr(iso, 4);
                let _ = isolate.arr_push(iso, na, pv);
                if is_construct { VM_SPECIAL_RESULT = builtins.construct_native(iso, id, na); }
                else { VM_SPECIAL_RESULT = builtins.call_native(iso, id, value.js_undef(), na); }
                let _ = isolate.release_arr(iso, na);
            } else { VM_SPECIAL_RESULT = value.js_undef(); }
            VM_SPECIAL_HANDLED = true;
            return true
        }
    }
    if ((id == native_ids.N_PARSE_INT || id == native_ids.N_PARSE_FLOAT) && isolate.arr_len(iso, args) > 0) {
        let a0 = vm_arg(iso, args, 0);
        if !vm_is_primitive_val(a0) {
            let pv = vm_to_primitive(iso, a0, 2, active_depth);
            if !iso.has_exc {
                let na = isolate.alloc_arr(iso, 4);
                let _ = isolate.arr_push(iso, na, pv);
                if isolate.arr_len(iso, args) > 1 { let _ = isolate.arr_push(iso, na, isolate.arr_get(iso, args, 1)); }
                VM_SPECIAL_RESULT = builtins.call_native(iso, id, value.js_undef(), na);
                let _ = isolate.release_arr(iso, na);
            } else { VM_SPECIAL_RESULT = value.js_undef(); }
            VM_SPECIAL_HANDLED = true;
            return true
        }
    }
    if (id == native_ids.N_OBJ_GET_PROTO || id == native_ids.N_OBJ_SET_PROTO || id == native_ids.N_OBJ_GET_OWN_DESC
        || id == native_ids.N_OBJ_DEFINE_PROP || id == native_ids.N_OBJ_IS_EXT || id == native_ids.N_OBJ_PREVENT_EXT
        || id == native_ids.N_OBJ_GET_OWN_NAMES || id == native_ids.N_OBJ_GET_OWN_SYMBOLS) {
        let pv = vm_arg(iso, args, 0);
        if value.js_is_handle(pv, value.TAG_OBJ) && isolate.obj_class(iso, pv) == isolate.CLS_PROXY {
            let res = value.js_undef();
            let bad = false;
            if id == native_ids.N_OBJ_GET_PROTO { res = vm_proxy_get_proto(iso, pv, active_depth); }
            else if id == native_ids.N_OBJ_SET_PROTO {
                let proto = vm_arg(iso, args, 1);
                if !vm_proxy_set_proto(iso, pv, proto, active_depth) { if !iso.has_exc { raise_error_cstr(iso, 1, "Cannot set prototype"); bad = true; } }
                res = pv;
            } else if id == native_ids.N_OBJ_GET_OWN_DESC {
                res = vm_proxy_get_own_desc(iso, pv, vm_arg(iso, args, 1), active_depth);
            } else if id == native_ids.N_OBJ_DEFINE_PROP {
                let desc = vm_arg(iso, args, 2);
                if !value.js_is_handle(desc, value.TAG_OBJ) { raise_error_cstr(iso, 1, "Property description must be an object"); bad = true; }
                else if !vm_proxy_define_prop(iso, pv, vm_arg(iso, args, 1), desc, active_depth) { if !iso.has_exc { raise_error_cstr(iso, 1, "Cannot define property"); bad = true; } }
                res = pv;
            } else if id == native_ids.N_OBJ_IS_EXT {
                res = value.js_bool(vm_proxy_is_ext(iso, pv, active_depth));
            } else if id == native_ids.N_OBJ_PREVENT_EXT {
                if !vm_proxy_prevent_ext(iso, pv, active_depth) { if !iso.has_exc { raise_error_cstr(iso, 1, "Cannot prevent extensions"); bad = true; } }
                res = pv;
            } else {
                let keys = vm_proxy_own_keys_raw(iso, pv, active_depth);
                if iso.has_exc { bad = true; }
                else if !value.js_is_handle(keys, value.TAG_ARR) { raise_error_cstr(iso, 1, "ownKeys trap must return an array"); bad = true; }
                else {
                    let out = isolate.alloc_arr(iso, 8);
                    let kn = isolate.arr_len(iso, keys);
                    for ki in 0..kn {
                        let kv = isolate.arr_get(iso, keys, ki);
                        if id == native_ids.N_OBJ_GET_OWN_NAMES {
                            if value.js_is_handle(kv, value.TAG_STR) { let _ = isolate.arr_push(iso, out, kv); }
                        } else {
                            if value.js_is_symbol(kv) { let _ = isolate.arr_push(iso, out, kv); }
                        }
                    }
                    res = out;
                }
            }
            VM_SPECIAL_RESULT = bad ? value.js_undef() : res;
            VM_SPECIAL_HANDLED = true;
            return true
        }
    }
    if (id == native_ids.N_OBJ_VALUES || id == native_ids.N_OBJ_ENTRIES) {
        let o0 = vm_arg(iso, args, 0);
        if value.js_is_handle(o0, value.TAG_OBJ) || value.js_is_handle(o0, value.TAG_ARR) || value.js_is_handle(o0, value.TAG_STR) {
            let keys = (value.js_is_handle(o0, value.TAG_OBJ) && isolate.obj_class(iso, o0) != isolate.CLS_PROXY) ? builtins.own_keys_sorted_order(iso, o0) : builtins.keys_array(iso, o0);
            let mk = vm_root_push(iso, keys);
            let out = isolate.alloc_arr(iso, 8);
            let mo = vm_root_push(iso, out);
            let kn = isolate.arr_len(iso, keys);
            let failed = false;
            for i in 0..kn {
                let kv = isolate.arr_get(iso, keys, i);
                let key = ops.op_key(iso, kv);
                let v = vm_get_prop(iso, o0, key, active_depth);
                if iso.has_exc { failed = true; break }
                if id == native_ids.N_OBJ_VALUES { let _ = isolate.arr_push(iso, out, v); }
                else {
                    let pair = isolate.alloc_arr(iso, 2);
                    let _ = isolate.arr_push(iso, pair, kv);
                    let _ = isolate.arr_push(iso, pair, v);
                    let _ = isolate.arr_push(iso, out, pair);
                }
            }
            vm_root_restore(iso, mo);
            vm_root_restore(iso, mk);
            VM_SPECIAL_RESULT = failed ? value.js_undef() : out;
            VM_SPECIAL_HANDLED = true;
            return true
        }
    }
    if id == native_ids.N_OBJ_ASSIGN {
        let target = vm_arg(iso, args, 0);
        if value.js_is_null(target) || value.js_is_undef(target) {
            raise_error_cstr(iso, 1, "Cannot convert undefined or null to object");
            VM_SPECIAL_RESULT = value.js_undef(); VM_SPECIAL_HANDLED = true; return true
        }
        if vm_is_primitive_val(target) { target = vm_box_primitive(iso, target); }
        let anch = isolate.arr_len(iso, args);
        for ai in 1..anch {
            let src = isolate.arr_get(iso, args, ai);
            if value.js_is_null(src) || value.js_is_undef(src) { continue }
            if value.js_is_handle(src, value.TAG_STR) {
                // string chars
                let sl = isolate.str_u16_len(iso, src);
                for ci in 0..sl {
                    let k = ops.format_number_to_slab(iso, value.js_from_int(ci));
                    let key = isolate.key_from_string_handle(iso, k);
                    let _ = isolate.release_str(iso, k);
                    let chs2 = builtins.str_slice_u16(iso, src, ci, ci + 1);
                    if value.js_is_handle(target, value.TAG_OBJ) { let _ = isolate.obj_set_prop(iso, target, key, chs2); }
                    else if value.js_is_handle(target, value.TAG_ARR) { let _ = isolate.arr_set(iso, target, ci, chs2); }
                    let _ = isolate.release_str(iso, chs2);
                }
                continue
            }
            if !(value.js_is_handle(src, value.TAG_OBJ) || value.js_is_handle(src, value.TAG_ARR) || value.js_is_handle(src, value.TAG_CLOSURE)) { continue }
            let keys = (value.js_is_handle(src, value.TAG_OBJ) && isolate.obj_class(iso, src) != isolate.CLS_PROXY) ? builtins.own_keys_sorted_order(iso, src) : builtins.keys_array(iso, src);
            let mk = vm_root_push(iso, keys);
            let kn = isolate.arr_len(iso, keys);
            for ki in 0..kn {
                let kv = isolate.arr_get(iso, keys, ki);
                let key = ops.op_key(iso, kv);
                let val = vm_get_prop(iso, src, key, active_depth);
                if iso.has_exc { break }
                if value.js_is_handle(target, value.TAG_OBJ) { let _ = isolate.obj_set_prop(iso, target, key, val); }
                else if value.js_is_handle(target, value.TAG_ARR) { let _ = set_prop_value(iso, target, key, val); }
            }
            let raw = isolate.obj_own_keys(iso, src);
            if raw != 0 {
                let rn = isolate.arr_len(iso, raw);
                for ri in 0..rn {
                    let kv = isolate.arr_get(iso, raw, ri);
                    if value.js_is_symbol(kv) {
                        let key = ops.op_key(iso, kv);
                        let val = vm_get_prop(iso, src, key, active_depth);
                        if iso.has_exc { break }
                        if value.js_is_handle(target, value.TAG_OBJ) { let _ = isolate.obj_set_prop(iso, target, key, val); }
                        else if value.js_is_handle(target, value.TAG_ARR) { let _ = set_prop_value(iso, target, key, val); }
                    }
                }
                let _ = isolate.release_arr(iso, raw);
            }
            vm_root_restore(iso, mk);
            if iso.has_exc { VM_SPECIAL_RESULT = value.js_undef(); VM_SPECIAL_HANDLED = true; return true }
        }
        VM_SPECIAL_RESULT = target;
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if (id == native_ids.N_OBJ_KEYS || id == native_ids.N_OBJ_VALUES || id == native_ids.N_OBJ_ENTRIES) {
        let o0 = vm_arg(iso, args, 0);
        if value.js_is_handle(o0, value.TAG_OBJ) && isolate.obj_class(iso, o0) == isolate.CLS_PROXY {
            let keys = vm_proxy_enum_keys(iso, o0, active_depth);
            if id == native_ids.N_OBJ_KEYS {
                VM_SPECIAL_RESULT = keys;
            } else if iso.has_exc {
                VM_SPECIAL_RESULT = value.js_undef();
            } else {
                let mk = vm_root_push(iso, keys);
                let out = isolate.alloc_arr(iso, 8);
                let mo = vm_root_push(iso, out);
                let kn = isolate.arr_len(iso, keys);
                for i in 0..kn {
                    let kv = isolate.arr_get(iso, keys, i);
                    let key = ops.op_key(iso, kv);
                    let v = vm_get_prop(iso, o0, key, active_depth);
                    if iso.has_exc { break }
                    if id == native_ids.N_OBJ_VALUES { let _ = isolate.arr_push(iso, out, v); }
                    else {
                        let pair = isolate.alloc_arr(iso, 2);
                        let _ = isolate.arr_push(iso, pair, kv);
                        let _ = isolate.arr_push(iso, pair, v);
                        let _ = isolate.arr_push(iso, out, pair);
                    }
                }
                vm_root_restore(iso, mo);
                vm_root_restore(iso, mk);
                VM_SPECIAL_RESULT = out;
            }
            VM_SPECIAL_HANDLED = true;
            return true
        }
    }
    if id == native_ids.N_JSON_STRINGIFY {
        let jv = vm_arg(iso, args, 0);
        let jr = vm_arg(iso, args, 1);
        let js = vm_arg(iso, args, 2);
        let is_repl_fn = value.js_is_handle(jr, value.TAG_CLOSURE) && isolate.closure_alive(iso, jr);
        let is_obj = value.js_is_handle(jv, value.TAG_OBJ) || value.js_is_handle(jv, value.TAG_ARR) || value.js_is_handle(jv, value.TAG_CLOSURE);
        if is_repl_fn || is_obj {
            let wrapper = isolate.alloc_obj(iso);
            let ek = isolate.alloc_str_from_y(iso, "", false);
            let ek_key = ops.op_key(iso, ek);
            let _ = isolate.obj_set_prop(iso, wrapper, ek_key, jv);
            let mark = vm_root_push(iso, wrapper);
            let tv = vm_json_apply(iso, jv, wrapper, ek, jr, 0);
            let _ = isolate.release_str(iso, ek);
            if !iso.has_exc {
                let na = isolate.alloc_arr(iso, 8);
                let _ = isolate.arr_push(iso, na, tv);
                if is_repl_fn { let _ = isolate.arr_push(iso, na, value.js_undef()); }
                else { let _ = isolate.arr_push(iso, na, jr); }
                let _ = isolate.arr_push(iso, na, js);
                VM_SPECIAL_RESULT = builtins.json_stringify_full(iso, na);
                let _ = isolate.release_arr(iso, na);
            } else { VM_SPECIAL_RESULT = value.js_undef(); }
            vm_root_restore(iso, mark);
            VM_SPECIAL_HANDLED = true;
            return true
        }
    }
    if id == NATIVE_BOUND_CALL {
        if is_construct {
            let env = isolate.closure_env(iso, callee);
            let target = isolate.env_get(iso, env, 0, 0);
            let bargs = isolate.env_get(iso, env, 0, 2);
            let bcount = (value.js_is_handle(bargs, value.TAG_ARR)) ? isolate.arr_len(iso, bargs) : 0;
            let ncount = isolate.arr_len(iso, args);
            let merged = isolate.alloc_arr(iso, bcount + ncount);
            for i in 0..bcount { let _ = isolate.arr_push(iso, merged, isolate.arr_get(iso, bargs, i)); }
            for i in 0..ncount { let _ = isolate.arr_push(iso, merged, isolate.arr_get(iso, args, i)); }
            let r = vm_construct_value(iso, target, merged, active_depth);
            let _ = isolate.release_arr(iso, merged);
            VM_SPECIAL_RESULT = r;
        } else {
            VM_SPECIAL_RESULT = vm_bound_call(iso, callee, args, active_depth);
        }
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == native_ids.N_JSON_PARSE {
        let rev = vm_arg(iso, args, 1);
        if value.js_is_handle(rev, value.TAG_CLOSURE) && isolate.closure_alive(iso, rev) {
            let na = isolate.alloc_arr(iso, 2);
            let _ = isolate.arr_push(iso, na, vm_arg(iso, args, 0));
            let parsed = builtins.call_native(iso, native_ids.N_JSON_PARSE, value.js_undef(), na);
            let _ = isolate.release_arr(iso, na);
            if iso.has_exc { VM_SPECIAL_RESULT = value.js_undef(); VM_SPECIAL_HANDLED = true; return true }
            let holder = isolate.alloc_obj(iso);
            let _ = isolate.obj_set_prop(iso, holder, isolate.intern_atom_str(iso, ""), parsed);
            let empty_key = isolate.alloc_str_from_y(iso, "", true);
            let r = vm_json_revive_holder(iso, holder, empty_key, rev, 0, active_depth);
            VM_SPECIAL_RESULT = r;
            VM_SPECIAL_HANDLED = true;
            return true
        }
    }
    if id == native_ids.N_PROM_FINALLY {
        VM_SPECIAL_RESULT = vm_promise_finally_v2(iso, this_val, args, active_depth);
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == NATIVE_ASYNC_GEN_FULFILLED || id == NATIVE_ASYNC_GEN_REJECTED {
        let env = isolate.closure_env(iso, callee);
        let gen_obj = isolate.env_get(iso, env, 0, 0);
        let nextp = isolate.env_get(iso, env, 0, 1);
        let v = vm_arg(iso, args, 0);
        let mode = (id == NATIVE_ASYNC_GEN_REJECTED) ? 3 : 0;
        let res = resume_generator(iso, gen_obj, v, mode, active_depth);
        if !iso.has_exc && value.js_is_handle(res, value.TAG_PROMISE) && isolate.prom_alive(iso, res) {
            async_gen_attach(iso, gen_obj, nextp, res, active_depth);
        } else if iso.has_exc {
            let exc = vm_take_exc(iso);
            let _ = isolate.promise_settle(iso, nextp, isolate.PROM_REJECTED, exc);
            async_gen_finish_and_drain(iso, gen_obj, active_depth);
        } else {
            let _ = isolate.promise_settle(iso, nextp, isolate.PROM_FULFILLED, res);
            async_gen_finish_and_drain(iso, gen_obj, active_depth);
        }
        VM_SPECIAL_RESULT = value.js_undef();
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == NATIVE_ASYNC_GEN_UNWRAP_OK || id == NATIVE_ASYNC_GEN_UNWRAP_ERR {
        let env = isolate.closure_env(iso, callee);
        let gen_obj = isolate.env_get(iso, env, 0, 0);
        let nextp = isolate.env_get(iso, env, 0, 1);
        let v = vm_arg(iso, args, 0);
        let rmode = (id == NATIVE_ASYNC_GEN_UNWRAP_ERR) ? 2 : 1;
        let res = resume_generator(iso, gen_obj, v, rmode, active_depth);
        if !iso.has_exc && value.js_is_handle(res, value.TAG_PROMISE) && isolate.prom_alive(iso, res) {
            async_gen_attach(iso, gen_obj, nextp, res, active_depth);
        } else if iso.has_exc {
            let exc = vm_take_exc(iso);
            let _ = isolate.promise_settle(iso, nextp, isolate.PROM_REJECTED, exc);
            async_gen_finish_and_drain(iso, gen_obj, active_depth);
        } else {
            let _ = isolate.promise_settle(iso, nextp, isolate.PROM_FULFILLED, res);
            async_gen_finish_and_drain(iso, gen_obj, active_depth);
        }
        VM_SPECIAL_RESULT = value.js_undef();
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == NATIVE_ASYNC_RET_START {
        let env = isolate.closure_env(iso, callee);
        let outp = isolate.env_get(iso, env, 0, 0);
        let rv = isolate.env_get(iso, env, 0, 1);
        let pi = isolate.alloc_prom(iso, isolate.PROM_PENDING, 0);
        if pi == 0 {
            let e = isolate.alloc_error_cstr(iso, 2, "out of memory");
            let _ = isolate.promise_settle(iso, outp, isolate.PROM_REJECTED, e);
        } else {
            vm_resolve_promise(iso, pi, rv, active_depth);
            if iso.has_exc {
                let exc = vm_take_exc(iso);
                let _ = isolate.promise_settle(iso, outp, isolate.PROM_REJECTED, exc);
            } else {
                let gen_obj_r = isolate.env_get(iso, env, 0, 2);
                let je = isolate.alloc_env(iso, 0);
                isolate.env_set(iso, je, 0, 0, outp);
                isolate.env_set(iso, je, 0, 1, gen_obj_r);
                let ok = isolate.alloc_closure_flags(iso, NATIVE_ASYNC_RET_OK, je, isolate.CLO_FLAG_NATIVE);
                let er = isolate.alloc_closure_flags(iso, NATIVE_ASYNC_RET_ERR, je, isolate.CLO_FLAG_NATIVE);
                let _ = isolate.promise_then(iso, pi, ok, er);
            }
        }
        VM_SPECIAL_RESULT = value.js_undef();
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == NATIVE_ASYNC_RET_OK || id == NATIVE_ASYNC_RET_ERR {
        let env = isolate.closure_env(iso, callee);
        let outp = isolate.env_get(iso, env, 0, 0);
        let gen_obj = isolate.env_get(iso, env, 0, 1);
        let v = vm_arg(iso, args, 0);
        if id == NATIVE_ASYNC_RET_OK {
            let r = make_iter_result(iso, v, true);
            let _ = isolate.promise_settle(iso, outp, isolate.PROM_FULFILLED, r);
        } else {
            let _ = isolate.promise_settle(iso, outp, isolate.PROM_REJECTED, v);
        }
        if value.js_is_handle(gen_obj, value.TAG_OBJ) {
            async_gen_finish_and_drain(iso, gen_obj, active_depth);
        }
        VM_SPECIAL_RESULT = value.js_undef();
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == NATIVE_THENABLE_JOB {
        let env = isolate.closure_env(iso, callee);
        let thenfn = isolate.env_get(iso, env, 0, 0);
        let thenable = isolate.env_get(iso, env, 0, 1);
        let prom = isolate.env_get(iso, env, 0, 2);
        let re = isolate.alloc_env(iso, 0);
        isolate.env_set(iso, re, 0, 0, prom);
        isolate.env_set(iso, re, 0, 1, thenable);
        isolate.env_set(iso, re, 0, 2, value.js_bool(false));
        let res_c = isolate.alloc_closure_flags(iso, NATIVE_THENABLE_RESOLVE, re, isolate.CLO_FLAG_NATIVE);
        let rej_c = isolate.alloc_closure_flags(iso, NATIVE_THENABLE_REJECT, re, isolate.CLO_FLAG_NATIVE);
        let _ = builtins.init_resolver_closure(iso, res_c, false);
        let _ = builtins.init_resolver_closure(iso, rej_c, true);
        let a = isolate.alloc_arr(iso, 4);
        let _ = isolate.arr_push(iso, a, res_c);
        let _ = isolate.arr_push(iso, a, rej_c);
        let _ = invoke_closure(iso, thenfn, thenable, a, active_depth);
        let _ = isolate.release_arr(iso, a);
        if iso.has_exc {
            let exc = vm_take_exc(iso);
            if !ops.to_boolean(iso, isolate.env_get(iso, re, 0, 2)) {
                isolate.env_set(iso, re, 0, 2, value.js_bool(true));
                let _ = isolate.promise_settle(iso, prom, isolate.PROM_REJECTED, exc);
            }
        }
        VM_SPECIAL_RESULT = value.js_undef();
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == NATIVE_THENABLE_RESOLVE {
        let env = isolate.closure_env(iso, callee);
        let prom = isolate.env_get(iso, env, 0, 0);
        let thenable = isolate.env_get(iso, env, 0, 1);
        if ops.to_boolean(iso, isolate.env_get(iso, env, 0, 2)) {
            VM_SPECIAL_RESULT = value.js_undef();
            VM_SPECIAL_HANDLED = true;
            return true
        }
        isolate.env_set(iso, env, 0, 2, value.js_bool(true));
        let v = vm_arg(iso, args, 0);
        if v == thenable {
            let e = isolate.alloc_error_cstr(iso, 1, "Chaining cycle detected for promise");
            let _ = isolate.promise_settle(iso, prom, isolate.PROM_REJECTED, e);
        } else {
            vm_resolve_promise(iso, prom, v, active_depth);
        }
        VM_SPECIAL_RESULT = value.js_undef();
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == NATIVE_THENABLE_REJECT {
        let env = isolate.closure_env(iso, callee);
        let prom = isolate.env_get(iso, env, 0, 0);
        if ops.to_boolean(iso, isolate.env_get(iso, env, 0, 2)) {
            VM_SPECIAL_RESULT = value.js_undef();
            VM_SPECIAL_HANDLED = true;
            return true
        }
        isolate.env_set(iso, env, 0, 2, value.js_bool(true));
        let _ = isolate.promise_settle(iso, prom, isolate.PROM_REJECTED, vm_arg(iso, args, 0));
        VM_SPECIAL_RESULT = value.js_undef();
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == NATIVE_PROM_FINALLY_WRAP {
        let env = isolate.closure_env(iso, callee);
        let onfin = isolate.env_get(iso, env, 0, 0);
        let C = isolate.env_get(iso, env, 0, 1);
        let mode = value.js_as_int(isolate.env_get(iso, env, 0, 2));
        let orig = vm_arg(iso, args, 0);
        let empty = isolate.alloc_arr(iso, 8);
        let r = invoke_closure(iso, onfin, value.js_undef(), empty, active_depth);
        let _ = isolate.release_arr(iso, empty);
        if iso.has_exc { VM_SPECIAL_RESULT = value.js_undef(); VM_SPECIAL_HANDLED = true; return true }
        let p2 = vm_promise_resolve_for(iso, C, r, active_depth);
        if iso.has_exc { VM_SPECIAL_RESULT = value.js_undef(); VM_SPECIAL_HANDLED = true; return true }
        if p2 == 0 { VM_SPECIAL_RESULT = 0; VM_SPECIAL_HANDLED = true; return true }
        let e2 = isolate.alloc_env(iso, 0);
        isolate.env_set(iso, e2, 0, 0, orig);
        isolate.env_set(iso, e2, 0, 1, value.js_int(mode));
        let okc = isolate.alloc_closure_flags(iso, NATIVE_PROM_FINALLY_OK, e2, isolate.CLO_FLAG_NATIVE);
        let sh = isolate.closure_ensure_own_obj(iso, okc);
        if value.js_is_handle(sh, value.TAG_OBJ) {
            let _ = isolate.obj_set_prop_attrs(iso, sh, isolate.intern_atom_str(iso, "length"), value.js_from_int(0), 4, 0, 0);
            let _ = isolate.obj_set_prop_attrs(iso, sh, isolate.intern_atom_str(iso, "name"), isolate.alloc_str_from_y(iso, "", true), 4, 0, 0);
        }
        let tk = isolate.intern_atom_str(iso, "then");
        let then_fn = vm_get_prop(iso, p2, tk, active_depth);
        if iso.has_exc { VM_SPECIAL_RESULT = value.js_undef(); VM_SPECIAL_HANDLED = true; return true }
        if !value.js_is_handle(then_fn, value.TAG_CLOSURE) || !isolate.closure_alive(iso, then_fn) {
            raise_error_cstr(iso, 1, "Promise then is not a function");
            VM_SPECIAL_RESULT = value.js_undef();
            VM_SPECIAL_HANDLED = true;
            return true
        }
        let ta = isolate.alloc_arr(iso, 4);
        let _ = isolate.arr_push(iso, ta, okc);
        let out = invoke_closure(iso, then_fn, p2, ta, active_depth);
        let _ = isolate.release_arr(iso, ta);
        VM_SPECIAL_RESULT = out;
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == NATIVE_PROM_FINALLY_OK {
        let env = isolate.closure_env(iso, callee);
        let orig = isolate.env_get(iso, env, 0, 0);
        let mode = value.js_as_int(isolate.env_get(iso, env, 0, 1));
        if mode == 0 { VM_SPECIAL_RESULT = orig; }
        else { iso.pending_exc = orig; iso.has_exc = true; VM_SPECIAL_RESULT = value.js_undef(); }
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == NATIVE_PROM_FINALLY_ERR {
        iso.pending_exc = vm_arg(iso, args, 0);
        iso.has_exc = true;
        VM_SPECIAL_RESULT = value.js_undef();
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == NATIVE_PROM_COMBO_OK || id == NATIVE_PROM_COMBO_ERR {
        vm_promise_combo_cb(iso, id, callee, args, active_depth);
        VM_SPECIAL_RESULT = value.js_undef();
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == NATIVE_PROM_CAP_EXEC {
        let env = isolate.closure_env(iso, callee);
        let cap = isolate.env_get(iso, env, 0, 0);
        let cur_res = state_get(iso, cap, "_resolve");
        let cur_rej = state_get(iso, cap, "_reject");
        if !value.js_is_undef(cur_res) || !value.js_is_undef(cur_rej) {
            raise_error_cstr(iso, 1, "Promise capability executor already called");
            VM_SPECIAL_RESULT = value.js_undef();
            VM_SPECIAL_HANDLED = true;
            return true
        }
        state_set(iso, cap, "_resolve", vm_arg(iso, args, 0));
        state_set(iso, cap, "_reject", vm_arg(iso, args, 1));
        VM_SPECIAL_RESULT = value.js_undef();
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == native_ids.N_ABORT_ABORT {
        let sig = isolate.obj_get_prop(iso, this_val, isolate.intern_atom_str(iso, "signal"));
        vm_abort_signal(iso, sig, vm_arg(iso, args, 0), active_depth);
        VM_SPECIAL_RESULT = value.js_undef();
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == native_ids.N_HEADERS_FOR_EACH {
        let cb = vm_arg(iso, args, 0);
        let thisarg = vm_arg(iso, args, 1);
        if !value.js_is_handle(cb, value.TAG_CLOSURE) || !isolate.closure_alive(iso, cb) {
            raise_error_cstr(iso, 1, "callback is not a function");
        } else {
            let p = builtins.headers_sorted_pairs(iso, this_val);
            if p != 0 && value.js_is_handle(p, value.TAG_ARR) {
                let n = isolate.arr_len(iso, p);
                for i in 0..n {
                    let pair = isolate.arr_get(iso, p, i);
                    let k = isolate.arr_get(iso, pair, 0); let v = isolate.arr_get(iso, pair, 1);
                    let a = alloc_cb_args3(iso, v, k, this_val);
                    let _ = invoke_closure(iso, cb, thisarg, a, active_depth);
                    let _ = isolate.release_arr(iso, a);
                    if iso.has_exc { break }
                }
                let _ = isolate.release_arr(iso, p);
            }
        }
        VM_SPECIAL_RESULT = value.js_undef();
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == native_ids.N_USP_FOR_EACH {
        let cb = vm_arg(iso, args, 0);
        let thisarg = vm_arg(iso, args, 1);
        if !value.js_is_handle(cb, value.TAG_CLOSURE) || !isolate.closure_alive(iso, cb) {
            raise_error_cstr(iso, 1, "callback is not a function");
        } else {
            let p = isolate.obj_internal_get(iso, this_val);
            if value.js_is_handle(p, value.TAG_ARR) {
                let n = isolate.arr_len(iso, p);
                for i in 0..n {
                    let pair = isolate.arr_get(iso, p, i);
                    let k = isolate.arr_get(iso, pair, 0); let v = isolate.arr_get(iso, pair, 1);
                    let a = alloc_cb_args3(iso, v, k, this_val);
                    let _ = invoke_closure(iso, cb, thisarg, a, active_depth);
                    let _ = isolate.release_arr(iso, a);
                    if iso.has_exc { break }
                }
            }
        }
        VM_SPECIAL_RESULT = value.js_undef();
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if (id == native_ids.N_CTOR_MAP || id == native_ids.N_CTOR_SET || id == native_ids.N_CTOR_WEAK_MAP || id == native_ids.N_CTOR_WEAK_SET) && isolate.arr_len(iso, args) > 0 {
        let a0 = isolate.arr_get(iso, args, 0);
        if value.js_is_null(a0) || value.js_is_undef(a0) || value.js_is_handle(a0, value.TAG_ARR) {
            // fall through to native constructor
        } else {
            if value.js_is_bool(a0) || value.js_is_symbol(a0) || value.js_is_bigint(a0) {
                raise_error_cstr(iso, 1, "constructor argument is not iterable");
                VM_SPECIAL_RESULT = value.js_undef();
                VM_SPECIAL_HANDLED = true;
                return true
            }
            let items = vm_iterate_strict(iso, a0, active_depth);
            if iso.has_exc {
                VM_SPECIAL_RESULT = value.js_undef();
                VM_SPECIAL_HANDLED = true;
                return true
            }
            if items == 0 {
                raise_error_cstr(iso, 1, "constructor argument is not iterable");
                VM_SPECIAL_RESULT = value.js_undef();
                VM_SPECIAL_HANDLED = true;
                return true
            }
            let na = isolate.alloc_arr(iso, 4);
            let _ = isolate.arr_push(iso, na, items);
            let r = builtins.construct_native(iso, id, na);
            let _ = isolate.release_arr(iso, na);
            let _ = isolate.release_arr(iso, items);
            VM_SPECIAL_RESULT = r;
            VM_SPECIAL_HANDLED = true;
            return true
        }
    }
    if id == native_ids.N_SIGNAL_TIMEOUT {
        let msf = value.js_to_f64(ops.to_number(iso, vm_arg(iso, args, 0)));
        let delay = (math.is_finite(msf) && msf > 0.0) ? (msf as long) : 0;
        let sig = builtins.abort_signal_new(iso);
        let env = isolate.alloc_env(iso, 0);
        isolate.env_set(iso, env, 0, 0, sig);
        let clo = isolate.alloc_closure_flags(iso, NATIVE_SIGNAL_TIMEOUT_FIRE, env, isolate.CLO_FLAG_NATIVE);
        let empty = isolate.alloc_arr(iso, 8);
        let _ = builtins.timer_add(iso, clo, empty, delay, false);
        let _ = isolate.release_arr(iso, empty);
        VM_SPECIAL_RESULT = sig;
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == native_ids.N_SIGNAL_ANY {
        let dst = builtins.abort_signal_new(iso);
        let srcs = vm_iterate_strict(iso, vm_arg(iso, args, 0), active_depth);
        if srcs != 0 {
            let n = isolate.arr_len(iso, srcs);
            for i in 0..n {
                let s = isolate.arr_get(iso, srcs, i);
                if !value.js_is_handle(s, value.TAG_OBJ) { continue }
                let ab = isolate.obj_get_prop(iso, s, isolate.intern_atom_str(iso, "aborted"));
                if ops.to_boolean(iso, ab) {
                    let reason = isolate.obj_get_prop(iso, s, isolate.intern_atom_str(iso, "reason"));
                    vm_abort_signal(iso, dst, reason, active_depth);
                    break
                }
                let env = isolate.alloc_env(iso, 0);
                isolate.env_set(iso, env, 0, 0, dst);
                isolate.env_set(iso, env, 0, 1, s);
                let clo = isolate.alloc_closure_flags(iso, NATIVE_SIGNAL_ANY_PROPAGATE, env, isolate.CLO_FLAG_NATIVE);
                let list = isolate.obj_internal_get(iso, s);
                if value.js_is_handle(list, value.TAG_ARR) { let _ = isolate.arr_push(iso, list, clo); }
            }
        }
        VM_SPECIAL_RESULT = dst;
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == NATIVE_SIGNAL_TIMEOUT_FIRE {
        let env = isolate.closure_env(iso, callee);
        let sig = isolate.env_get(iso, env, 0, 0);
        let e = isolate.alloc_error_cstr(iso, 0, "The operation was aborted due to timeout");
        vm_abort_signal(iso, sig, e, active_depth);
        VM_SPECIAL_RESULT = value.js_undef();
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == NATIVE_SIGNAL_ANY_PROPAGATE {
        let env = isolate.closure_env(iso, callee);
        let dst = isolate.env_get(iso, env, 0, 0);
        let src = isolate.env_get(iso, env, 0, 1);
        let reason = isolate.obj_get_prop(iso, src, isolate.intern_atom_str(iso, "reason"));
        vm_abort_signal(iso, dst, reason, active_depth);
        VM_SPECIAL_RESULT = value.js_undef();
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == native_ids.N_OBJ_GROUP_BY || id == native_ids.N_MAP_GROUP_BY {
        let items = vm_arg(iso, args, 0);
        let cb = vm_arg(iso, args, 1);
        if !value.js_is_handle(cb, value.TAG_CLOSURE) || !isolate.closure_alive(iso, cb) {
            raise_error_cstr(iso, 1, "callback is not a function");
        } else {
            let arr = 0;
            if value.js_is_handle(items, value.TAG_ARR) { arr = items; }
            else { arr = vm_iterate_strict(iso, items, active_depth); }
            if arr == 0 || iso.has_exc {
                if !iso.has_exc { raise_error_cstr(iso, 1, "groupBy items must be iterable"); }
            } else {
                let mark1 = vm_root_push(iso, arr);
                let out = 0;
                if id == native_ids.N_OBJ_GROUP_BY {
                    out = isolate.alloc_obj(iso);
                    if out != 0 { let _ = isolate.obj_set_proto(iso, out, value.js_null()); }
                } else {
                    out = builtins.map_new(iso, isolate.CLS_MAP);
                }
                if out == 0 { raise_error_cstr(iso, 2, "out of memory"); }
                else {
                    let mark2 = vm_root_push(iso, out);
                    let n = isolate.arr_len(iso, arr);
                    let i = 0;
                    while i < n && !iso.has_exc {
                        let item = isolate.arr_get(iso, arr, i);
                        let r = invoke_closure(iso, cb, value.js_undef(), alloc_cb_args2(iso, item, value.js_from_int(i)), active_depth);
                        if !iso.has_exc {
                            if id == native_ids.N_OBJ_GROUP_BY {
                                let keyv = ops.op_key(iso, r);
                                if !iso.has_exc {
                                    let gv = isolate.obj_get_prop(iso, out, keyv);
                                    if value.js_is_undef(gv) {
                                        gv = isolate.alloc_arr(iso, 8);
                                        let _ = isolate.obj_set_prop(iso, out, keyv, gv);
                                        let _ = isolate.release_arr(iso, gv);
                                    }
                                    let _ = isolate.arr_push(iso, gv, item);
                                }
                            } else {
                                let gv = value.js_undef();
                                if builtins.map_has_entry(iso, out, r) {
                                    gv = builtins.map_get_entry(iso, out, r);
                                } else {
                                    gv = isolate.alloc_arr(iso, 8);
                                    let _ = builtins.map_set_entry(iso, out, r, gv);
                                    let _ = isolate.release_arr(iso, gv);
                                }
                                let _ = isolate.arr_push(iso, gv, item);
                            }
                        }
                        i++;
                    }
                    vm_root_restore(iso, mark2);
                    VM_SPECIAL_RESULT = out;
                    VM_SPECIAL_HANDLED = true;
                }
                vm_root_restore(iso, mark1);
            }
        }
        if !VM_SPECIAL_HANDLED { VM_SPECIAL_RESULT = value.js_undef(); VM_SPECIAL_HANDLED = true; }
        return true
    }
    if id >= native_ids.N_TYPED_FOREACH && id <= native_ids.N_TYPED_FIND_INDEX {
        if !value.js_is_handle(this_val, value.TAG_OBJ) || isolate.obj_class(iso, this_val) != isolate.CLS_TYPED_ARRAY {
            raise_error_cstr(iso, 1, "TypedArray method called on incompatible receiver");
        } else {
            let snap = builtins.typed_snapshot_array(iso, this_val);
            let aid = native_ids.N_ARR_FOR_EACH;
            if id == native_ids.N_TYPED_MAP { aid = native_ids.N_ARR_MAP; }
            else if id == native_ids.N_TYPED_FILTER { aid = native_ids.N_ARR_FILTER; }
            else if id == native_ids.N_TYPED_REDUCE { aid = native_ids.N_ARR_REDUCE; }
            else if id == native_ids.N_TYPED_REDUCE_RIGHT { aid = native_ids.N_ARR_REDUCE_RIGHT; }
            else if id == native_ids.N_TYPED_SOME { aid = native_ids.N_ARR_SOME; }
            else if id == native_ids.N_TYPED_EVERY { aid = native_ids.N_ARR_EVERY; }
            else if id == native_ids.N_TYPED_FIND { aid = native_ids.N_ARR_FIND; }
            else if id == native_ids.N_TYPED_FIND_INDEX { aid = native_ids.N_ARR_FIND_INDEX; }
            let r = vm_array_callback_native(iso, aid, snap, args, active_depth, true);
            if id == native_ids.N_TYPED_MAP || id == native_ids.N_TYPED_FILTER {
                if !iso.has_exc { r = builtins.typed_from_values(iso, this_val, r); }
            } else if id == native_ids.N_TYPED_FOREACH { r = value.js_undef(); }
            let _ = isolate.release_arr(iso, snap);
            VM_SPECIAL_RESULT = r;
            VM_SPECIAL_HANDLED = true;
            return true
        }
    }
    if id == native_ids.N_TYPED_SORT {
        let cb = vm_arg(iso, args, 0);
        if value.js_is_handle(cb, value.TAG_CLOSURE) && value.js_is_handle(this_val, value.TAG_OBJ) && isolate.obj_class(iso, this_val) == isolate.CLS_TYPED_ARRAY {
            let snap = builtins.typed_snapshot_array(iso, this_val);
            let r = vm_array_callback_native(iso, native_ids.N_ARR_SORT, snap, args, active_depth, true);
            let _ = r;
            let m = builtins.ta_meta(iso, this_val);
            let len = value.js_as_int(isolate.arr_get(iso, m, 2));
            for i in 0..len { let _ = builtins.ta_write_index(iso, this_val, i, isolate.arr_get(iso, snap, i)); }
            let _ = isolate.release_arr(iso, snap);
            VM_SPECIAL_RESULT = this_val;
            VM_SPECIAL_HANDLED = true;
            return true
        }
    }
    if id == native_ids.N_QUEUE_MICROTASK {
        let cb = vm_arg(iso, args, 0);
        if !value.js_is_handle(cb, value.TAG_CLOSURE) || !isolate.closure_alive(iso, cb) {
            raise_error_cstr(iso, 1, "callback is not a function");
        } else {
            let p = isolate.alloc_prom(iso, isolate.PROM_FULFILLED, value.js_undef());
            if p != 0 { let _ = isolate.promise_then(iso, p, cb, value.js_undef()); }
        }
        VM_SPECIAL_RESULT = value.js_undef();
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id >= native_ids.N_REF_GET && id <= native_ids.N_REF_PREVENT_EXT {
        VM_SPECIAL_RESULT = vm_reflect_op(iso, id, args, active_depth);
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == native_ids.N_PROM_ALL || id == native_ids.N_PROM_RACE || id == native_ids.N_PROM_ALL_SETTLED || id == native_ids.N_PROM_ANY {
        let mode = 0;
        if id == native_ids.N_PROM_RACE { mode = 1; }
        else if id == native_ids.N_PROM_ALL_SETTLED { mode = 2; }
        else if id == native_ids.N_PROM_ANY { mode = 3; }
        VM_SPECIAL_RESULT = vm_promise_combo_v3(iso, mode, this_val, args, active_depth);
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == native_ids.N_PROM_RESOLVE {
        let ctor_ok = value.js_is_handle(this_val, value.TAG_CLOSURE) && isolate.closure_alive(iso, this_val)
            && (isolate.closure_flags(iso, this_val) & isolate.CLO_FLAG_CONSTRUCT) != 0;
        if !ctor_ok {
            raise_error_cstr(iso, 1, "Promise.resolve called on a non-constructor");
            VM_SPECIAL_RESULT = value.js_undef();
            VM_SPECIAL_HANDLED = true;
            return true
        }
        let v = isolate.arr_len(iso, args) > 0 ? isolate.arr_get(iso, args, 0) : value.js_undef();
        if value.js_is_handle(v, value.TAG_PROMISE) && isolate.prom_alive(iso, v) {
            let ck = isolate.intern_atom_str(iso, "constructor");
            let vc = vm_get_prop(iso, v, ck, active_depth);
            if iso.has_exc {
                VM_SPECIAL_RESULT = value.js_undef();
                VM_SPECIAL_HANDLED = true;
                return true
            }
            if vc == this_val {
                VM_SPECIAL_RESULT = v;
                VM_SPECIAL_HANDLED = true;
                return true
            }
        }
        let is_intrinsic = isolate.closure_fn_id(iso, this_val) == native_ids.N_CTOR_PROMISE;
        if is_intrinsic {
            let p = isolate.alloc_prom(iso, isolate.PROM_PENDING, 0);
            if p != 0 { vm_resolve_promise(iso, p, v, active_depth); }
            VM_SPECIAL_RESULT = p;
        } else {
            let cap = vm_new_promise_capability(iso, this_val, active_depth);
            if iso.has_exc {
                VM_SPECIAL_RESULT = value.js_undef();
            } else if cap == 0 {
                VM_SPECIAL_RESULT = 0;
            } else {
                let res = state_get(iso, cap, "_resolve");
                if !vm_combo_is_callable(iso, res) {
                    raise_error_cstr(iso, 1, "Promise resolve capability is not callable");
                    VM_SPECIAL_RESULT = value.js_undef();
                } else {
                    let a = isolate.alloc_arr(iso, 4);
                    if a != 0 {
                        let _ = isolate.arr_push(iso, a, v);
                        let _ = invoke_closure(iso, res, value.js_undef(), a, active_depth);
                        let _ = isolate.release_arr(iso, a);
                    }
                    if iso.has_exc { VM_SPECIAL_RESULT = value.js_undef(); }
                    else { VM_SPECIAL_RESULT = state_get(iso, cap, "_promise"); }
                }
            }
        }
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == native_ids.N_PROM_REJECT {
        let ctor_ok = value.js_is_handle(this_val, value.TAG_CLOSURE) && isolate.closure_alive(iso, this_val)
            && (isolate.closure_flags(iso, this_val) & isolate.CLO_FLAG_CONSTRUCT) != 0;
        if !ctor_ok {
            raise_error_cstr(iso, 1, "Promise.reject called on a non-constructor");
            VM_SPECIAL_RESULT = value.js_undef();
            VM_SPECIAL_HANDLED = true;
            return true
        }
        let v = isolate.arr_len(iso, args) > 0 ? isolate.arr_get(iso, args, 0) : value.js_undef();
        let is_intrinsic = isolate.closure_fn_id(iso, this_val) == native_ids.N_CTOR_PROMISE;
        if is_intrinsic {
            let p = isolate.alloc_prom(iso, isolate.PROM_PENDING, 0);
            if p != 0 { let _ = isolate.promise_settle(iso, p, isolate.PROM_REJECTED, v); }
            VM_SPECIAL_RESULT = p;
        } else {
            let cap = vm_new_promise_capability(iso, this_val, active_depth);
            if iso.has_exc {
                VM_SPECIAL_RESULT = value.js_undef();
            } else if cap == 0 {
                VM_SPECIAL_RESULT = 0;
            } else {
                let rej = state_get(iso, cap, "_reject");
                if !vm_combo_is_callable(iso, rej) {
                    raise_error_cstr(iso, 1, "Promise reject capability is not callable");
                    VM_SPECIAL_RESULT = value.js_undef();
                } else {
                    let a = isolate.alloc_arr(iso, 4);
                    if a != 0 {
                        let _ = isolate.arr_push(iso, a, v);
                        let _ = invoke_closure(iso, rej, value.js_undef(), a, active_depth);
                        let _ = isolate.release_arr(iso, a);
                    }
                    if iso.has_exc { VM_SPECIAL_RESULT = value.js_undef(); }
                    else { VM_SPECIAL_RESULT = state_get(iso, cap, "_promise"); }
                }
            }
        }
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == native_ids.N_CTOR_FUNCTION {
        VM_SPECIAL_RESULT = vm_ctor_function(iso, args, active_depth);
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == native_ids.N_EVAL {
        VM_SPECIAL_RESULT = vm_eval_call(iso, args, active_depth);
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == native_ids.N_GEN_NEXT {
        VM_SPECIAL_RESULT = vm_gen_method(iso, this_val, args, 0, active_depth);
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == native_ids.N_GEN_RETURN {
        VM_SPECIAL_RESULT = vm_gen_method(iso, this_val, args, 1, active_depth);
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == native_ids.N_GEN_THROW {
        VM_SPECIAL_RESULT = vm_gen_method(iso, this_val, args, 2, active_depth);
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == native_ids.N_GEN_ITER_SELF {
        VM_SPECIAL_RESULT = this_val;
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == native_ids.N_FUN_CALL {
        let targs = args_slice_from(iso, args, 1);
        let tv = isolate.arr_len(iso, args) > 0 ? isolate.arr_get(iso, args, 0) : value.js_undef();
        VM_SPECIAL_RESULT = invoke_closure(iso, this_val, tv, targs, active_depth);
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == native_ids.N_FUN_APPLY {
        let tv = isolate.arr_len(iso, args) > 0 ? isolate.arr_get(iso, args, 0) : value.js_undef();
        let arr = isolate.arr_len(iso, args) > 1 ? isolate.arr_get(iso, args, 1) : value.js_undef();
        let targs = isolate.alloc_arr(iso, 8);
        if value.js_is_handle(arr, value.TAG_ARR) {
            let n = isolate.arr_len(iso, arr);
            for i in 0..n { let _ = isolate.arr_push(iso, targs, isolate.arr_get(iso, arr, i)); }
        } else if value.js_is_handle(arr, value.TAG_OBJ) {
            let len_key = isolate.intern_atom_str(iso, "length");
            let lv = isolate.obj_get_prop(iso, arr, len_key);
            if value.js_is_number(lv) {
                let n = value.js_as_int(value.js_from_int(value.js_to_f64(lv) as long));
                for i in 0..n {
                    let k = ops.format_number_to_slab(iso, value.js_from_int(i));
                    let key = isolate.key_from_string_handle(iso, k);
                    let _ = isolate.release_str(iso, k);
                    let _ = isolate.arr_push(iso, targs, isolate.obj_get_prop(iso, arr, key));
                }
            }
        }
        VM_SPECIAL_RESULT = invoke_closure(iso, this_val, tv, targs, active_depth);
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == native_ids.N_FUN_BIND {
        let tv = isolate.arr_len(iso, args) > 0 ? isolate.arr_get(iso, args, 0) : value.js_undef();
        let bargs = args_slice_from(iso, args, 1);
        let env = isolate.alloc_env(iso, 0);
        isolate.env_set(iso, env, 0, 0, this_val);
        isolate.env_set(iso, env, 0, 1, tv);
        isolate.env_set(iso, env, 0, 2, bargs);
        let bflags = isolate.CLO_FLAG_NATIVE;
        if value.js_is_handle(this_val, value.TAG_CLOSURE) && isolate.closure_alive(iso, this_val)
            && (isolate.closure_flags(iso, this_val) & isolate.CLO_FLAG_CONSTRUCT) != 0 {
            bflags = bflags | isolate.CLO_FLAG_CONSTRUCT;
        }
        VM_SPECIAL_RESULT = isolate.alloc_closure_flags(iso, NATIVE_BOUND_CALL, env, bflags);
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == native_ids.N_FUN_TO_STRING {
        VM_SPECIAL_RESULT = isolate.alloc_str_from_y(iso, "function () { [native code] }", false);
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == native_ids.N_MAP_FOR_EACH || id == native_ids.N_SET_FOR_EACH {
        let cb = isolate.arr_len(iso, args) > 0 ? isolate.arr_get(iso, args, 0) : value.js_undef();
        if !value.js_is_handle(cb, value.TAG_CLOSURE) || !isolate.closure_alive(iso, cb) {
            raise_error_cstr(iso, 1, "callback is not a function");
            VM_SPECIAL_HANDLED = true;
            VM_SPECIAL_RESULT = value.js_undef();
            return true
        }
        let this_arg = isolate.arr_len(iso, args) > 1 ? isolate.arr_get(iso, args, 1) : value.js_undef();
        let entries = isolate.obj_internal_get(iso, this_val);
        let is_map = id == native_ids.N_MAP_FOR_EACH;
        if value.js_is_handle(entries, value.TAG_ARR) {
            let n = isolate.arr_len(iso, entries);
            for i in 0..n {
                let k = value.js_undef(); let v = value.js_undef();
                if is_map {
                    let pair = isolate.arr_get(iso, entries, i);
                    k = isolate.arr_get(iso, pair, 0);
                    v = isolate.arr_get(iso, pair, 1);
                } else { v = isolate.arr_get(iso, entries, i); k = v; }
                let cbargs = alloc_cb_args3(iso, v, k, this_val);
                let _ = invoke_closure(iso, cb, this_arg, cbargs, active_depth);
                let _ = isolate.release_arr(iso, cbargs);
                if iso.has_exc { break }
            }
        }
        VM_SPECIAL_RESULT = value.js_undef();
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if (id == native_ids.N_ARR_JOIN || id == native_ids.N_ARR_TO_STRING) && value.js_is_handle(this_val, value.TAG_ARR) {
        let sep = isolate.alloc_str_from_y(iso, ",", true);
        if id == native_ids.N_ARR_JOIN && isolate.arr_len(iso, args) > 0 {
            let sv = isolate.arr_get(iso, args, 0);
            if !value.js_is_undef(sv) {
                let pv = vm_to_primitive(iso, sv, 2, active_depth);
                if iso.has_exc { VM_SPECIAL_RESULT = value.js_undef(); VM_SPECIAL_HANDLED = true; return true }
                sep = ops.to_string(iso, pv);
            }
        }
        let n = isolate.arr_len(iso, this_val);
        let out = isolate.alloc_str_from_y(iso, "", false);
        for i in 0..n {
            if i > 0 { let t = isolate.str_concat(iso, out, sep); let _ = isolate.release_str(iso, out); out = t; }
            let ev = isolate.arr_get(iso, this_val, i);
            if value.js_is_undef(ev) || value.js_is_null(ev) { continue }
            let pv = ev;
            if !vm_is_primitive_val(ev) { pv = vm_to_primitive(iso, ev, 2, active_depth); if iso.has_exc { break } }
            let es = ops.to_string(iso, pv);
            let t = isolate.str_concat(iso, out, es); let _ = isolate.release_str(iso, out); out = t;
        }
        VM_SPECIAL_RESULT = out;
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if (id == native_ids.N_ARR_PUSH || id == native_ids.N_ARR_POP || id == native_ids.N_ARR_SHIFT || id == native_ids.N_ARR_UNSHIFT
        || id == native_ids.N_ARR_SLICE || id == native_ids.N_ARR_SPLICE || id == native_ids.N_ARR_CONCAT
        || id == native_ids.N_ARR_JOIN || id == native_ids.N_ARR_INDEX_OF || id == native_ids.N_ARR_LAST_INDEX_OF
        || id == native_ids.N_ARR_INCLUDES || id == native_ids.N_ARR_FLAT || id == native_ids.N_ARR_REVERSE
        || id == native_ids.N_ARR_AT || id == native_ids.N_ARR_FILL || id == native_ids.N_ARR_COPY_WITHIN
        || id == native_ids.N_ARR_KEYS || id == native_ids.N_ARR_VALUES || id == native_ids.N_ARR_ENTRIES
        || id == native_ids.N_ARR_TO_STRING || id == native_ids.N_ARR_TO_REVERSED || id == native_ids.N_ARR_TO_SORTED
        || id == native_ids.N_ARR_TO_SPLICED || id == native_ids.N_ARR_WITH) {
        if !value.js_is_handle(this_val, value.TAG_ARR) {
            let snap = vm_array_like_snapshot(iso, this_val, active_depth);
            if snap != 0 && !iso.has_exc {
                let mark = vm_root_push(iso, snap);
                let mutating = id == native_ids.N_ARR_PUSH || id == native_ids.N_ARR_POP || id == native_ids.N_ARR_SHIFT || id == native_ids.N_ARR_UNSHIFT
                    || id == native_ids.N_ARR_SPLICE || id == native_ids.N_ARR_REVERSE || id == native_ids.N_ARR_FILL
                    || id == native_ids.N_ARR_COPY_WITHIN;
                let res = builtins.call_native(iso, id, snap, args);
                if mutating && !iso.has_exc {
                    vm_array_writeback(iso, this_val, snap, active_depth);
                    if id == native_ids.N_ARR_REVERSE || id == native_ids.N_ARR_FILL || id == native_ids.N_ARR_COPY_WITHIN { res = this_val; }
                }
                vm_root_restore(iso, mark);
                VM_SPECIAL_RESULT = res;
                VM_SPECIAL_HANDLED = true;
                return true
            } else {
                VM_SPECIAL_RESULT = value.js_undef();
                VM_SPECIAL_HANDLED = true;
                return true
            }
        }
    }
    if id == native_ids.N_ARR_TO_SORTED {
        if !value.js_is_null(this_val) && !value.js_is_undef(this_val) {
            let cb = isolate.arr_len(iso, args) > 0 ? isolate.arr_get(iso, args, 0) : value.js_undef();
            if !value.js_is_undef(cb) {
                if !value.js_is_handle(cb, value.TAG_CLOSURE) {
                    raise_error_cstr(iso, 1, "The comparison function must be either a function or undefined");
                    VM_SPECIAL_RESULT = value.js_undef();
                    VM_SPECIAL_HANDLED = true;
                    return true
                }
                let is_arr_t = value.js_is_handle(this_val, value.TAG_ARR);
                let src_t = is_arr_t ? this_val : vm_array_like_snapshot(iso, this_val, active_depth);
                if src_t != 0 && !iso.has_exc {
                    let n_t = isolate.arr_len(iso, src_t);
                    let copy = isolate.alloc_arr(iso, n_t > 0 ? n_t : 8);
                    let mark_c = vm_root_push(iso, copy);
                    for ci in 0..n_t { let _ = isolate.arr_push(iso, copy, isolate.arr_get(iso, src_t, ci)); }
                    if !is_arr_t { let _ = isolate.release_arr(iso, src_t); }
                    VM_SPECIAL_RESULT = vm_array_callback_native(iso, native_ids.N_ARR_SORT, copy, args, active_depth, true);
                    vm_root_restore(iso, mark_c);
                    VM_SPECIAL_HANDLED = true;
                    return true
                }
            }
        }
    }
    if id == native_ids.N_ITER_FROM || id == native_ids.N_ITER_NEXT_HELPER
        || id == native_ids.N_ITER_MAP || id == native_ids.N_ITER_FILTER
        || id == native_ids.N_ITER_TAKE || id == native_ids.N_ITER_DROP
        || id == native_ids.N_ITER_TO_ARRAY || id == native_ids.N_ITER_FOR_EACH
        || id == native_ids.N_ITER_REDUCE || id == native_ids.N_ITER_SOME
        || id == native_ids.N_ITER_EVERY || id == native_ids.N_ITER_FIND {
        VM_SPECIAL_RESULT = vm_iter_helper_dispatch(iso, id, this_val, args, active_depth);
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == native_ids.N_ARR_MAP || id == native_ids.N_ARR_FILTER || id == native_ids.N_ARR_FOR_EACH
        || id == native_ids.N_ARR_SOME || id == native_ids.N_ARR_EVERY || id == native_ids.N_ARR_FIND
        || id == native_ids.N_ARR_FIND_INDEX || id == native_ids.N_ARR_FIND_LAST || id == native_ids.N_ARR_FIND_LAST_INDEX
        || id == native_ids.N_ARR_REDUCE || id == native_ids.N_ARR_REDUCE_RIGHT
        || id == native_ids.N_ARR_FLAT_MAP || id == native_ids.N_ARR_SORT {
        if !value.js_is_null(this_val) && !value.js_is_undef(this_val) {
            let cb = isolate.arr_len(iso, args) > 0 ? isolate.arr_get(iso, args, 0) : value.js_undef();
            if value.js_is_handle(cb, value.TAG_CLOSURE) {
                let is_arr_t = value.js_is_handle(this_val, value.TAG_ARR);
                let arr_t = is_arr_t ? this_val : vm_array_like_snapshot(iso, this_val, active_depth);
                if arr_t != 0 {
                    let mark_t = vm_root_push(iso, arr_t);
                    VM_SPECIAL_RESULT = vm_array_callback_native(iso, id, arr_t, args, active_depth, true);
                    if id == native_ids.N_ARR_SORT && !is_arr_t && !iso.has_exc {
                        let n_t = isolate.arr_len(iso, arr_t);
                        for i in 0..n_t {
                            let k = ops.format_number_to_slab(iso, value.js_from_int(i));
                            let key = isolate.key_from_string_handle(iso, k);
                            let _ = isolate.release_str(iso, k);
                            let _ = vm_set_prop(iso, this_val, key, isolate.arr_get(iso, arr_t, i), active_depth);
                        }
                        VM_SPECIAL_RESULT = this_val;
                    }
                    vm_root_restore(iso, mark_t);
                    VM_SPECIAL_HANDLED = true;
                    return true
                }
            }
            if id == native_ids.N_ARR_SORT && isolate.arr_len(iso, args) > 0 && !value.js_is_undef(cb) {
                raise_error_cstr(iso, 1, "The comparison function must be either a function or undefined");
                VM_SPECIAL_HANDLED = true;
                VM_SPECIAL_RESULT = value.js_undef();
                return true
            }
            if id != native_ids.N_ARR_SORT && isolate.arr_len(iso, args) == 0 {
                raise_error_cstr(iso, 1, "callback is not a function");
                VM_SPECIAL_HANDLED = true;
                VM_SPECIAL_RESULT = value.js_undef();
                return true
            }
        }
    }
    if id == native_ids.N_ARR_SORT && !value.js_is_handle(this_val, value.TAG_ARR) && !value.js_is_null(this_val) && !value.js_is_undef(this_val) {
        let cb = isolate.arr_len(iso, args) > 0 ? isolate.arr_get(iso, args, 0) : value.js_undef();
        if value.js_is_undef(cb) {
            let snap = vm_array_like_snapshot(iso, this_val, active_depth);
            if snap != 0 && !iso.has_exc {
                let mark = vm_root_push(iso, snap);
                let _ = builtins.call_native(iso, id, snap, args);
                if !iso.has_exc { vm_array_writeback(iso, this_val, snap, active_depth); }
                vm_root_restore(iso, mark);
            }
            VM_SPECIAL_RESULT = this_val;
            VM_SPECIAL_HANDLED = true;
            return true
        }
    }
    if id == native_ids.N_STR_REPLACE || id == native_ids.N_STR_REPLACE_ALL {
        let repl = isolate.arr_len(iso, args) > 1 ? isolate.arr_get(iso, args, 1) : value.js_undef();
        if value.js_is_handle(repl, value.TAG_CLOSURE) {
            let pat0 = isolate.arr_len(iso, args) > 0 ? isolate.arr_get(iso, args, 0) : value.js_undef();
            if builtins.regexp_class_check(iso, pat0) {
                if id == native_ids.N_STR_REPLACE_ALL && !builtins.regexp_global_flag(iso, pat0) {
                    raise_error_cstr(iso, 1, "String.prototype.replaceAll called with a non-global RegExp argument");
                    VM_SPECIAL_RESULT = value.js_undef();
                    VM_SPECIAL_HANDLED = true;
                    return true
                }
                VM_SPECIAL_RESULT = vm_str_replace_regex_cb(iso, this_val, args, id == native_ids.N_STR_REPLACE_ALL, active_depth);
            } else {
                VM_SPECIAL_RESULT = vm_str_replace_cb(iso, this_val, args, id == native_ids.N_STR_REPLACE_ALL, active_depth);
            }
            VM_SPECIAL_HANDLED = true;
            return true
        }
    }
    if id == native_ids.N_OBJ_FROM_ENTRIES {
        let src = isolate.arr_len(iso, args) > 0 ? isolate.arr_get(iso, args, 0) : value.js_undef();
        if !value.js_is_handle(src, value.TAG_ARR) {
            let it = vm_iterate_strict(iso, src, active_depth);
            if iso.has_exc { VM_SPECIAL_RESULT = value.js_undef(); VM_SPECIAL_HANDLED = true; return true }
            let na = isolate.alloc_arr(iso, 2);
            let _ = isolate.arr_push(iso, na, it);
            let r = builtins.call_native(iso, native_ids.N_OBJ_FROM_ENTRIES, value.js_undef(), na);
            let _ = isolate.release_arr(iso, na);
            let _ = isolate.release_arr(iso, it);
            VM_SPECIAL_RESULT = r;
            VM_SPECIAL_HANDLED = true;
            return true
        }
    }
    if id == NATIVE_FROM_ASYNC_VALUE {
        vm_from_async2_cb_value(iso, callee, args, active_depth);
        VM_SPECIAL_RESULT = value.js_undef();
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == NATIVE_FROM_ASYNC_NEXT {
        vm_from_async2_cb_next(iso, callee, args, active_depth);
        VM_SPECIAL_RESULT = value.js_undef();
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == NATIVE_FROM_ASYNC_REJECT {
        vm_from_async2_cb_reject(iso, callee, args, active_depth);
        VM_SPECIAL_RESULT = value.js_undef();
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == NATIVE_FROM_ASYNC_CLOSE_DONE {
        let env = isolate.closure_env(iso, callee);
        let st = isolate.env_get(iso, env, 0, 0);
        let err = isolate.env_get(iso, env, 0, 1);
        vm_from_async2_reject(iso, st, err);
        VM_SPECIAL_RESULT = value.js_undef();
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == native_ids.N_ARR_FROM_ASYNC {
        VM_SPECIAL_RESULT = vm_from_async2_start(iso, this_val, args, active_depth);
        VM_SPECIAL_HANDLED = true;
        return true
    }
    if id == native_ids.N_ARR_FROM {
        let src = isolate.arr_len(iso, args) > 0 ? isolate.arr_get(iso, args, 0) : value.js_undef();
        let mapper = isolate.arr_len(iso, args) > 1 ? isolate.arr_get(iso, args, 1) : value.js_undef();
        let has_mapper = value.js_is_handle(mapper, value.TAG_CLOSURE);
        let needs_iter = !value.js_is_handle(src, value.TAG_ARR) && !value.js_is_handle(src, value.TAG_STR);
        if has_mapper || needs_iter {
            let base = vm_iterate_to_array(iso, src, active_depth);
            if has_mapper && base != 0 {
                let n = isolate.arr_len(iso, base);
                for i in 0..n {
                    let v = isolate.arr_get(iso, base, i);
                    let r = invoke_closure(iso, mapper, value.js_undef(), alloc_cb_args2(iso, v, value.js_from_int(i)), active_depth);
                    if iso.has_exc { break }
                    let _ = isolate.arr_set(iso, base, i, r);
                }
            }
            VM_SPECIAL_RESULT = base;
            VM_SPECIAL_HANDLED = true;
            return true
        }
    }
    false
}


def vm_iter_make_helper(iso: isolate.Isolate, kind: long, inner: long, fn_or_lim: long, counter: long) noalloc -> long {
    let proto = isolate.intr_get(iso, 120);
    let obj = isolate.alloc_obj_proto(iso, proto != 0 ? proto : isolate.intr_get(iso, isolate.INTR_OBJ_PROTO), isolate.CLS_ORDINARY);
    if obj == 0 { return 0 }
    let st = isolate.alloc_arr(iso, 5);
    let _ = isolate.arr_push(iso, st, value.js_int(kind));
    let _ = isolate.arr_push(iso, st, inner);
    let _ = isolate.arr_push(iso, st, fn_or_lim);
    let _ = isolate.arr_push(iso, st, value.js_int(counter));
    let _ = isolate.arr_push(iso, st, value.js_int(0));
    isolate.obj_internal_set(iso, obj, st);
    let _ = isolate.release_arr(iso, st);
    obj
}

def vm_iter_step_any(iso: isolate.Isolate, it: long, active_depth: long) noalloc -> long {
    if value.js_is_handle(it, value.TAG_OBJ) {
        let st = isolate.obj_internal_get(iso, it);
        if value.js_is_handle(st, value.TAG_ARR) && isolate.arr_len(iso, st) == 5 {
            let kind = value.js_as_int(isolate.arr_get(iso, st, 0));
            if kind >= 100 && kind <= 105 {
                return vm_iter_helper_next(iso, it, active_depth)
            }
        }
    }
    let next_fn = vm_get_prop(iso, it, isolate.intern_atom_str(iso, "next"), active_depth);
    if iso.has_exc { return 0 }
    if !value.js_is_handle(next_fn, value.TAG_CLOSURE) {
        raise_error_cstr(iso, 1, "Iterator next is not callable");
        return 0
    }
    let empty = isolate.alloc_arr(iso, 8);
    let res = invoke_closure(iso, next_fn, it, empty, active_depth);
    let _ = isolate.release_arr(iso, empty);
    res
}

def vm_iter_helper_next(iso: isolate.Isolate, self_obj: long, active_depth: long) noalloc -> long {
    if !value.js_is_handle(self_obj, value.TAG_OBJ) {
        raise_error_cstr(iso, 1, "Iterator helper requires an object");
        return value.js_undef()
    }
    let st = isolate.obj_internal_get(iso, self_obj);
    if !value.js_is_handle(st, value.TAG_ARR) || isolate.arr_len(iso, st) < 5 {
        return make_iter_result(iso, value.js_undef(), true)
    }
    if value.js_as_int(isolate.arr_get(iso, st, 4)) != 0 {
        return make_iter_result(iso, value.js_undef(), true)
    }
    let kind = value.js_as_int(isolate.arr_get(iso, st, 0));
    let inner = isolate.arr_get(iso, st, 1);
    let fn_v = isolate.arr_get(iso, st, 2);
    let cnt = value.js_as_int(isolate.arr_get(iso, st, 3));

    if kind == 100 {
        if value.js_is_handle(inner, value.TAG_ARR) {
            let n = isolate.arr_len(iso, inner);
            if cnt >= n {
                let _ = isolate.arr_set(iso, st, 4, value.js_int(1));
                return make_iter_result(iso, value.js_undef(), true)
            }
            let _ = isolate.arr_set(iso, st, 3, value.js_int(cnt + 1));
            return make_iter_result(iso, isolate.arr_get(iso, inner, cnt), false)
        }
        if value.js_is_handle(inner, value.TAG_STR) {
            let n = isolate.str_u16_len(iso, inner);
            if cnt >= n {
                let _ = isolate.arr_set(iso, st, 4, value.js_int(1));
                return make_iter_result(iso, value.js_undef(), true)
            }
            let _ = isolate.arr_set(iso, st, 3, value.js_int(cnt + 1));
            let ch = char_unit_string(iso, isolate.str_char_code_at(iso, inner, cnt));
            let r = make_iter_result(iso, ch, false);
            let _ = isolate.release_str(iso, ch);
            return r
        }
        let r = vm_iter_step_any(iso, inner, active_depth);
        if iso.has_exc || !value.js_is_handle(r, value.TAG_OBJ) { return r }
        let d = vm_get_prop(iso, r, isolate.intern_atom_str(iso, "done"), active_depth);
        if ops.to_boolean(iso, d) { let _ = isolate.arr_set(iso, st, 4, value.js_int(1)); }
        return r
    }
    if kind == 101 {
        let r = vm_iter_step_any(iso, inner, active_depth);
        if iso.has_exc { return value.js_undef() }
        let d = vm_get_prop(iso, r, isolate.intern_atom_str(iso, "done"), active_depth);
        if iso.has_exc || ops.to_boolean(iso, d) {
            let _ = isolate.arr_set(iso, st, 4, value.js_int(1));
            return make_iter_result(iso, value.js_undef(), true)
        }
        let v = vm_get_prop(iso, r, isolate.intern_atom_str(iso, "value"), active_depth);
        let _ = isolate.arr_set(iso, st, 3, value.js_int(cnt + 1));
        let mv = invoke_closure(iso, fn_v, value.js_undef(), alloc_cb_args2(iso, v, value.js_from_int(cnt)), active_depth);
        if iso.has_exc { return value.js_undef() }
        return make_iter_result(iso, mv, false)
    }
    if kind == 102 {
        let guard = 0;
        while guard < 1000000 {
            guard++;
            let r = vm_iter_step_any(iso, inner, active_depth);
            if iso.has_exc { return value.js_undef() }
            let d = vm_get_prop(iso, r, isolate.intern_atom_str(iso, "done"), active_depth);
            if iso.has_exc || ops.to_boolean(iso, d) {
                let _ = isolate.arr_set(iso, st, 4, value.js_int(1));
                return make_iter_result(iso, value.js_undef(), true)
            }
            let v = vm_get_prop(iso, r, isolate.intern_atom_str(iso, "value"), active_depth);
            let cur_i = cnt;
            cnt++;
            let _ = isolate.arr_set(iso, st, 3, value.js_int(cnt));
            let keep = invoke_closure(iso, fn_v, value.js_undef(), alloc_cb_args2(iso, v, value.js_from_int(cur_i)), active_depth);
            if iso.has_exc { return value.js_undef() }
            if ops.to_boolean(iso, keep) {
                return make_iter_result(iso, v, false)
            }
        }
        return make_iter_result(iso, value.js_undef(), true)
    }
    if kind == 103 {
        let lim = value.js_as_int(fn_v);
        if cnt >= lim {
            let _ = isolate.arr_set(iso, st, 4, value.js_int(1));
            return make_iter_result(iso, value.js_undef(), true)
        }
        let r = vm_iter_step_any(iso, inner, active_depth);
        if iso.has_exc { return value.js_undef() }
        let d = vm_get_prop(iso, r, isolate.intern_atom_str(iso, "done"), active_depth);
        if iso.has_exc || ops.to_boolean(iso, d) {
            let _ = isolate.arr_set(iso, st, 4, value.js_int(1));
            return make_iter_result(iso, value.js_undef(), true)
        }
        let v = vm_get_prop(iso, r, isolate.intern_atom_str(iso, "value"), active_depth);
        let _ = isolate.arr_set(iso, st, 3, value.js_int(cnt + 1));
        return make_iter_result(iso, v, false)
    }
    if kind == 104 {
        let lim = value.js_as_int(fn_v);
        while cnt < lim {
            let r = vm_iter_step_any(iso, inner, active_depth);
            if iso.has_exc { return value.js_undef() }
            let d = vm_get_prop(iso, r, isolate.intern_atom_str(iso, "done"), active_depth);
            if iso.has_exc || ops.to_boolean(iso, d) {
                let _ = isolate.arr_set(iso, st, 4, value.js_int(1));
                return make_iter_result(iso, value.js_undef(), true)
            }
            cnt++;
            let _ = isolate.arr_set(iso, st, 3, value.js_int(cnt));
        }
        let r = vm_iter_step_any(iso, inner, active_depth);
        if iso.has_exc { return value.js_undef() }
        let d = vm_get_prop(iso, r, isolate.intern_atom_str(iso, "done"), active_depth);
        if iso.has_exc || ops.to_boolean(iso, d) {
            let _ = isolate.arr_set(iso, st, 4, value.js_int(1));
            return make_iter_result(iso, value.js_undef(), true)
        }
        let v = vm_get_prop(iso, r, isolate.intern_atom_str(iso, "value"), active_depth);
        return make_iter_result(iso, v, false)
    }
    make_iter_result(iso, value.js_undef(), true)
}

def vm_iter_helper_dispatch(iso: isolate.Isolate, id: long, this_val: long, args: long, active_depth: long) noalloc -> long {
    if id == native_ids.N_ITER_FROM {
        let src = vm_arg(iso, args, 0);
        if value.js_is_handle(src, value.TAG_ARR) || value.js_is_handle(src, value.TAG_STR) {
            return vm_iter_make_helper(iso, 100, src, value.js_undef(), 0)
        }
        if value.js_is_handle(src, value.TAG_OBJ) {
            let it = vm_get_iterator(iso, src, active_depth);
            if iso.has_exc { return value.js_undef() }
            let target = it != 0 ? it : src;
            let iproto = isolate.intr_get(iso, 120);
            if value.js_is_handle(target, value.TAG_OBJ) && isolate.obj_proto(iso, target) == iproto {
                return target
            }
            return vm_iter_make_helper(iso, 100, target, value.js_undef(), 0)
        }
        raise_error_cstr(iso, 1, "Iterator.from requires an iterable or iterator object");
        return value.js_undef()
    }
    if id == native_ids.N_ITER_NEXT_HELPER {
        return vm_iter_helper_next(iso, this_val, active_depth)
    }
    if id == native_ids.N_ITER_MAP {
        let cb = vm_arg(iso, args, 0);
        if !value.js_is_handle(cb, value.TAG_CLOSURE) { raise_error_cstr(iso, 1, "Iterator.prototype.map requires a function"); return value.js_undef() }
        return vm_iter_make_helper(iso, 101, this_val, cb, 0)
    }
    if id == native_ids.N_ITER_FILTER {
        let cb = vm_arg(iso, args, 0);
        if !value.js_is_handle(cb, value.TAG_CLOSURE) { raise_error_cstr(iso, 1, "Iterator.prototype.filter requires a function"); return value.js_undef() }
        return vm_iter_make_helper(iso, 102, this_val, cb, 0)
    }
    if id == native_ids.N_ITER_TAKE || id == native_ids.N_ITER_DROP {
        let lv = value.js_to_f64(ops.to_number(iso, vm_arg(iso, args, 0)));
        if iso.has_exc { return value.js_undef() }
        if math.is_nan(lv) || lv < 0.0 { raise_error_cstr(iso, 2, "Iterator limit must be non-negative"); return value.js_undef() }
        let lim = lv as long;
        return vm_iter_make_helper(iso, id == native_ids.N_ITER_TAKE ? 103 : 104, this_val, value.js_int(lim), 0)
    }
    if id == native_ids.N_ITER_TO_ARRAY {
        let out = isolate.alloc_arr(iso, 8);
        let mark = vm_root_push(iso, out);
        let guard = 0;
        while guard < 1000000 {
            guard++;
            let r = vm_iter_step_any(iso, this_val, active_depth);
            if iso.has_exc { vm_root_restore(iso, mark); return out }
            let d = vm_get_prop(iso, r, isolate.intern_atom_str(iso, "done"), active_depth);
            if iso.has_exc || ops.to_boolean(iso, d) { break }
            let v = vm_get_prop(iso, r, isolate.intern_atom_str(iso, "value"), active_depth);
            if iso.has_exc { break }
            let _ = isolate.arr_push(iso, out, v);
        }
        vm_root_restore(iso, mark);
        return out
    }
    if id == native_ids.N_ITER_FOR_EACH || id == native_ids.N_ITER_SOME || id == native_ids.N_ITER_EVERY || id == native_ids.N_ITER_FIND {
        let cb = vm_arg(iso, args, 0);
        if !value.js_is_handle(cb, value.TAG_CLOSURE) { raise_error_cstr(iso, 1, "Iterator helper requires a function"); return value.js_undef() }
        let idx = 0;
        while idx < 1000000 {
            let r = vm_iter_step_any(iso, this_val, active_depth);
            if iso.has_exc { return value.js_undef() }
            let d = vm_get_prop(iso, r, isolate.intern_atom_str(iso, "done"), active_depth);
            if iso.has_exc || ops.to_boolean(iso, d) { break }
            let v = vm_get_prop(iso, r, isolate.intern_atom_str(iso, "value"), active_depth);
            let res = invoke_closure(iso, cb, value.js_undef(), alloc_cb_args2(iso, v, value.js_from_int(idx)), active_depth);
            if iso.has_exc { return value.js_undef() }
            let truthy = ops.to_boolean(iso, res);
            if id == native_ids.N_ITER_SOME && truthy { return value.js_bool(true) }
            if id == native_ids.N_ITER_EVERY && !truthy { return value.js_bool(false) }
            if id == native_ids.N_ITER_FIND && truthy { return v }
            idx++;
        }
        if id == native_ids.N_ITER_SOME { return value.js_bool(false) }
        if id == native_ids.N_ITER_EVERY { return value.js_bool(true) }
        return value.js_undef()
    }
    if id == native_ids.N_ITER_REDUCE {
        let cb = vm_arg(iso, args, 0);
        if !value.js_is_handle(cb, value.TAG_CLOSURE) { raise_error_cstr(iso, 1, "Iterator.prototype.reduce requires a function"); return value.js_undef() }
        let has_acc = isolate.arr_len(iso, args) >= 2;
        let acc = has_acc ? isolate.arr_get(iso, args, 1) : value.js_undef();
        let idx = 0;
        while idx < 1000000 {
            let r = vm_iter_step_any(iso, this_val, active_depth);
            if iso.has_exc { return value.js_undef() }
            let d = vm_get_prop(iso, r, isolate.intern_atom_str(iso, "done"), active_depth);
            if iso.has_exc || ops.to_boolean(iso, d) { break }
            let v = vm_get_prop(iso, r, isolate.intern_atom_str(iso, "value"), active_depth);
            if !has_acc {
                acc = v;
                has_acc = true;
            } else {
                acc = invoke_closure(iso, cb, value.js_undef(), alloc_cb_args3(iso, acc, v, value.js_from_int(idx)), active_depth);
                if iso.has_exc { return value.js_undef() }
            }
            idx++;
        }
        if !has_acc { raise_error_cstr(iso, 1, "Reduce of empty iterator with no initial value"); return value.js_undef() }
        return acc
    }
    value.js_undef()
}

def vm_get_iterator(iso: isolate.Isolate, src: long, active_depth: long) noalloc -> long {
    if value.js_is_handle(src, value.TAG_OBJ) {
        let sym = isolate.intr_get(iso, isolate.INTR_SYMBOL_ITERATOR);
        if sym != 0 {
            let skey = ops.op_key(iso, sym);
            let meth = vm_get_prop(iso, src, skey, active_depth);
            if value.js_is_handle(meth, value.TAG_CLOSURE) && isolate.closure_alive(iso, meth) {
                let empty = isolate.alloc_arr(iso, 8);
                let r = invoke_closure(iso, meth, src, empty, active_depth);
                let _ = isolate.release_arr(iso, empty);
                if value.js_is_handle(r, value.TAG_OBJ) || value.js_is_handle(r, value.TAG_CLOSURE) { return r }
            }
        }
    }
    0
}

def vm_iterate_to_array(iso: isolate.Isolate, src: long, active_depth: long) noalloc -> long {
    let out = isolate.alloc_arr(iso, 8);
    if out == 0 { return 0 }
    if value.js_is_handle(src, value.TAG_ARR) {
        let n = isolate.arr_len(iso, src);
        for i in 0..n { let _ = isolate.arr_push(iso, out, isolate.arr_get(iso, src, i)); }
        return out
    }
    if value.js_is_handle(src, value.TAG_STR) {
        let n = isolate.str_u16_len(iso, src);
        for i in 0..n { let _ = isolate.arr_push(iso, out, char_unit_string(iso, isolate.str_char_code_at(iso, src, i))); }
        return out
    }
    let it = vm_get_iterator(iso, src, active_depth);
    if it == 0 {
        // Array-like fallback using length.
        let len_key = isolate.intern_atom_str(iso, "length");
        let lv = vm_get_prop(iso, src, len_key, active_depth);
        if value.js_is_number(lv) {
            let f = value.js_to_f64(lv);
            if f > 0.0 && f <= 1048576.0 {
                let n = f as long;
                for i in 0..n {
                    let k = ops.format_number_to_slab(iso, value.js_from_int(i));
                    let key = isolate.key_from_string_handle(iso, k);
                    let _ = isolate.release_str(iso, k);
                    let _ = isolate.arr_push(iso, out, vm_get_prop(iso, src, key, active_depth));
                }
            }
        }
        return out
    }
    let next_key = isolate.intern_atom_str(iso, "next");
    let done_key = isolate.intern_atom_str(iso, "done");
    let value_key = isolate.intern_atom_str(iso, "value");
    let empty = isolate.alloc_arr(iso, 8);
    let count = 0;
    while count < 1048576 {
        let nextfn = vm_get_prop(iso, it, next_key, active_depth);
        if !value.js_is_handle(nextfn, value.TAG_CLOSURE) || !isolate.closure_alive(iso, nextfn) {
            raise_error_cstr(iso, 1, "iterator next is not a function");
            break
        }
        let res = invoke_closure(iso, nextfn, it, empty, active_depth);
        if iso.has_exc { break }
        let donev = vm_get_prop(iso, res, done_key, active_depth);
        if ops.to_boolean(iso, donev) { break }
        let val = vm_get_prop(iso, res, value_key, active_depth);
        let _ = isolate.arr_push(iso, out, val);
        count++;
    }
    let _ = isolate.release_arr(iso, empty);
    out
}

def vm_iterate_strict(iso: isolate.Isolate, src: long, active_depth: long) noalloc -> long {
    let out = isolate.alloc_arr(iso, 8);
    if out == 0 { return 0 }
    if value.js_is_handle(src, value.TAG_ARR) {
        let n = isolate.arr_len(iso, src);
        for i in 0..n { let _ = isolate.arr_push(iso, out, isolate.arr_get(iso, src, i)); }
        return out
    }
    if value.js_is_handle(src, value.TAG_STR) {
        let n = isolate.str_u16_len(iso, src);
        for i in 0..n { let _ = isolate.arr_push(iso, out, char_unit_string(iso, isolate.str_char_code_at(iso, src, i))); }
        return out
    }
    let it = vm_get_iterator(iso, src, active_depth);
    if it == 0 {
        if !iso.has_exc { raise_error_cstr(iso, 1, "value is not iterable"); }
        return out
    }
    let next_key = isolate.intern_atom_str(iso, "next");
    let done_key = isolate.intern_atom_str(iso, "done");
    let value_key = isolate.intern_atom_str(iso, "value");
    let empty = isolate.alloc_arr(iso, 4);
    let count = 0;
    while count < 1048576 {
        let nextfn = vm_get_prop(iso, it, next_key, active_depth);
        if !value.js_is_handle(nextfn, value.TAG_CLOSURE) || !isolate.closure_alive(iso, nextfn) {
            raise_error_cstr(iso, 1, "iterator next is not a function");
            break
        }
        let res = invoke_closure(iso, nextfn, it, empty, active_depth);
        if iso.has_exc { break }
        let donev = vm_get_prop(iso, res, done_key, active_depth);
        if ops.to_boolean(iso, donev) { break }
        let val = vm_get_prop(iso, res, value_key, active_depth);
        let _ = isolate.arr_push(iso, out, val);
        count++;
    }
    let _ = isolate.release_arr(iso, empty);
    out
}

def vm_get_super(iso: isolate.Isolate, proto: long, key: long, this_val: long, active_depth: long) noalloc -> long {
    if value.js_is_handle(proto, value.TAG_OBJ) {
        let g = isolate.obj_find_getter(iso, proto, key);
        if g != 0 {
            let empty = isolate.alloc_arr(iso, 8);
            let r = invoke_closure(iso, g, this_val, empty, active_depth);
            let _ = isolate.release_arr(iso, empty);
            return r
        }
    }
    get_prop_value(iso, proto, key)
}

def get_super_base(iso: isolate.Isolate, home: long) noalloc -> long {
    if value.js_is_handle(home, value.TAG_CLOSURE) {
        let par = isolate.closure_parent(iso, home);
        if par != 0 { return par }
        let sh = isolate.closure_obj(iso, home);
        if sh != 0 { return isolate.obj_proto(iso, sh) }
        return isolate.intr_get(iso, isolate.INTR_FUN_PROTO)
    }
    if value.js_is_handle(home, value.TAG_OBJ) { return isolate.obj_proto(iso, home) }
    return value.js_null()
}

def proxy_parts(iso: isolate.Isolate, p: long) noalloc -> long {
    if !value.js_is_handle(p, value.TAG_OBJ) || isolate.obj_class(iso, p) != isolate.CLS_PROXY { return 0 }
    let m = isolate.obj_internal_get(iso, p);
    if value.js_is_handle(m, value.TAG_ARR) && isolate.arr_len(iso, m) >= 2 { return m }
    0
}

def proxy_trap(iso: isolate.Isolate, p: long, name: str, active_depth: long) noalloc -> long {
    let parts = proxy_parts(iso, p);
    if parts == 0 { return 0 }
    let handler = isolate.arr_get(iso, parts, 1);
    let key = isolate.intern_atom_str(iso, name);
    let tv = get_prop_value(iso, handler, key);
    if value.js_is_handle(tv, value.TAG_CLOSURE) && isolate.closure_alive(iso, tv) { return tv }
    0
}

def key_to_value(iso: isolate.Isolate, key: long) noalloc -> long {
    if key < 0 { return key }
    isolate.key_to_value(iso, key)
}

def vm_has_prop(iso: isolate.Isolate, obj: long, key: long, keyv: long, active_depth: long) noalloc -> bool {
    if value.js_is_handle(obj, value.TAG_ARR) {
        let idx = elem_index_from_value(iso, keyv);
        if idx >= 0 && idx < isolate.arr_len(iso, obj) { return true }
        if key >= 0 && key == isolate.ATOM_LENGTH { return true }
        let exp = isolate.arr_expando(iso, obj, false);
        if exp != 0 && isolate.obj_has_prop(iso, exp, key) { return true }
        let ap = isolate.intr_get(iso, isolate.INTR_ARR_PROTO);
        return ap != 0 && isolate.obj_has_prop(iso, ap, key)
    }
    if value.js_is_handle(obj, value.TAG_STR) {
        let idx = elem_index_from_value(iso, keyv);
        if idx >= 0 && idx < isolate.str_u16_len(iso, obj) { return true }
        if key >= 0 && key == isolate.ATOM_LENGTH { return true }
        return false
    }
    if value.js_is_handle(obj, value.TAG_OBJ) {
        if isolate.obj_class(iso, obj) == isolate.CLS_PROXY { return vm_proxy_has(iso, obj, key, keyv, active_depth) }
        return isolate.obj_has_prop(iso, obj, key)
    }
    if value.js_is_handle(obj, value.TAG_CLOSURE) {
        let sh = isolate.closure_obj(iso, obj);
        if sh != 0 && isolate.obj_has_prop(iso, sh, key) { return true }
        let fp = isolate.intr_get(iso, isolate.INTR_FUN_PROTO);
        return fp != 0 && isolate.obj_has_prop(iso, fp, key)
    }
    false
}

def vm_proxy_get_recv(iso: isolate.Isolate, p: long, key: long, receiver: long, active_depth: long) noalloc -> long {
    let parts = proxy_parts(iso, p);
    if parts == 0 { return value.js_undef() }
    let target = isolate.arr_get(iso, parts, 0);
    let trap = proxy_trap(iso, p, "get", active_depth);
    if trap != 0 {
        let a = alloc_cb_args3(iso, target, key_to_value(iso, key), receiver);
        let r = invoke_closure(iso, trap, isolate.arr_get(iso, parts, 1), a, active_depth);
        let _ = isolate.release_arr(iso, a);
        return r
    }
    vm_get_prop(iso, target, key, active_depth)
}
def vm_proxy_get(iso: isolate.Isolate, p: long, key: long, active_depth: long) noalloc -> long {
    vm_proxy_get_recv(iso, p, key, p, active_depth)
}

def vm_proxy_set_recv(iso: isolate.Isolate, p: long, key: long, val: long, receiver: long, active_depth: long) noalloc -> bool {
    let parts = proxy_parts(iso, p);
    if parts == 0 { return false }
    let target = isolate.arr_get(iso, parts, 0);
    let trap = proxy_trap(iso, p, "set", active_depth);
    if trap != 0 {
        let a = alloc_cb_args4(iso, target, key_to_value(iso, key), val, receiver);
        let r = invoke_closure(iso, trap, isolate.arr_get(iso, parts, 1), a, active_depth);
        let _ = isolate.release_arr(iso, a);
        if iso.has_exc { return false }
        return ops.to_boolean(iso, r)
    }
    vm_set_prop(iso, target, key, val, active_depth)
}
def vm_proxy_set(iso: isolate.Isolate, p: long, key: long, val: long, active_depth: long) noalloc -> bool {
    vm_proxy_set_recv(iso, p, key, val, p, active_depth)
}

def vm_proxy_has(iso: isolate.Isolate, p: long, key: long, keyv: long, active_depth: long) noalloc -> bool {
    let parts = proxy_parts(iso, p);
    if parts == 0 { return false }
    let target = isolate.arr_get(iso, parts, 0);
    let trap = proxy_trap(iso, p, "has", active_depth);
    if trap != 0 {
        let a = alloc_cb_args2(iso, target, key_to_value(iso, key));
        let r = invoke_closure(iso, trap, isolate.arr_get(iso, parts, 1), a, active_depth);
        let _ = isolate.release_arr(iso, a);
        return ops.to_boolean(iso, r)
    }
    vm_has_prop(iso, target, key, keyv, active_depth)
}

def vm_proxy_delete(iso: isolate.Isolate, p: long, key: long, keyv: long, active_depth: long) noalloc -> long {
    let parts = proxy_parts(iso, p);
    if parts == 0 { return 1 }
    let target = isolate.arr_get(iso, parts, 0);
    let trap = proxy_trap(iso, p, "deleteProperty", active_depth);
    if trap != 0 {
        let a = alloc_cb_args2(iso, target, key_to_value(iso, key));
        let r = invoke_closure(iso, trap, isolate.arr_get(iso, parts, 1), a, active_depth);
        let _ = isolate.release_arr(iso, a);
        return ops.to_boolean(iso, r) ? 1 : 0
    }
    if value.js_is_handle(target, value.TAG_ARR) {
        let k = value.js_is_handle(keyv, value.TAG_STR) || value.js_is_number(keyv) ? keyv : key_to_value(iso, key);
        let idx = elem_index_from_value(iso, k);
        if idx >= 0 { let _ = isolate.arr_set(iso, target, idx, value.js_undef()); return 1 }
        let exp = isolate.arr_expando(iso, target, false);
        if exp != 0 { let r = isolate.obj_del_prop(iso, exp, key); return r >= 0 ? r : 0 }
        return 1
    }
    isolate.obj_del_prop(iso, target, key)
}

def vm_proxy_get_proto(iso: isolate.Isolate, p: long, active_depth: long) noalloc -> long {
    let parts = proxy_parts(iso, p);
    if parts == 0 { return value.js_null() }
    let target = isolate.arr_get(iso, parts, 0);
    let trap = proxy_trap(iso, p, "getPrototypeOf", active_depth);
    if trap != 0 {
        let a = isolate.alloc_arr(iso, 2);
        let _ = isolate.arr_push(iso, a, target);
        let r = invoke_closure(iso, trap, isolate.arr_get(iso, parts, 1), a, active_depth);
        let _ = isolate.release_arr(iso, a);
        return r
    }
    let pr = isolate.obj_proto(iso, target);
    if value.js_is_handle(pr, value.TAG_OBJ) { return pr }
    value.js_null()
}
def vm_proxy_set_proto(iso: isolate.Isolate, p: long, proto: long, active_depth: long) noalloc -> bool {
    let parts = proxy_parts(iso, p);
    if parts == 0 { return false }
    let target = isolate.arr_get(iso, parts, 0);
    let trap = proxy_trap(iso, p, "setPrototypeOf", active_depth);
    if trap != 0 {
        let a = alloc_cb_args2(iso, target, proto);
        let r = invoke_closure(iso, trap, isolate.arr_get(iso, parts, 1), a, active_depth);
        let _ = isolate.release_arr(iso, a);
        if iso.has_exc { return false }
        return ops.to_boolean(iso, r)
    }
    if value.js_is_handle(target, value.TAG_OBJ) { return isolate.obj_set_proto(iso, target, proto) }
    false
}
def vm_proxy_get_own_desc(iso: isolate.Isolate, p: long, keyv: long, active_depth: long) noalloc -> long {
    let parts = proxy_parts(iso, p);
    if parts == 0 { return value.js_undef() }
    let target = isolate.arr_get(iso, parts, 0);
    let trap = proxy_trap(iso, p, "getOwnPropertyDescriptor", active_depth);
    if trap != 0 {
        let a = alloc_cb_args2(iso, target, keyv);
        let r = invoke_closure(iso, trap, isolate.arr_get(iso, parts, 1), a, active_depth);
        let _ = isolate.release_arr(iso, a);
        return r
    }
    builtins.get_own_descriptor(iso, target, ops.op_key(iso, keyv))
}
def vm_proxy_define_prop(iso: isolate.Isolate, p: long, keyv: long, desc: long, active_depth: long) noalloc -> bool {
    let parts = proxy_parts(iso, p);
    if parts == 0 { return false }
    let target = isolate.arr_get(iso, parts, 0);
    let trap = proxy_trap(iso, p, "defineProperty", active_depth);
    if trap != 0 {
        let a = alloc_cb_args3(iso, target, keyv, desc);
        let r = invoke_closure(iso, trap, isolate.arr_get(iso, parts, 1), a, active_depth);
        let _ = isolate.release_arr(iso, a);
        if iso.has_exc { return false }
        return ops.to_boolean(iso, r)
    }
    let a = alloc_cb_args3(iso, target, keyv, desc);
    let _ = builtins.call_native(iso, native_ids.N_OBJ_DEFINE_PROP, value.js_undef(), a);
    let _ = isolate.release_arr(iso, a);
    !iso.has_exc
}
def vm_proxy_is_ext(iso: isolate.Isolate, p: long, active_depth: long) noalloc -> bool {
    let parts = proxy_parts(iso, p);
    if parts == 0 { return false }
    let target = isolate.arr_get(iso, parts, 0);
    let trap = proxy_trap(iso, p, "isExtensible", active_depth);
    if trap != 0 {
        let a = isolate.alloc_arr(iso, 2);
        let _ = isolate.arr_push(iso, a, target);
        let r = invoke_closure(iso, trap, isolate.arr_get(iso, parts, 1), a, active_depth);
        let _ = isolate.release_arr(iso, a);
        return ops.to_boolean(iso, r)
    }
    if value.js_is_handle(target, value.TAG_OBJ) {
        let flags = isolate.obj_flags(iso, target);
        return (flags & (isolate.OBJ_FLAG_FROZEN | isolate.OBJ_FLAG_SEALED | isolate.OBJ_FLAG_NONEXT)) == 0
    }
    true
}
def vm_proxy_prevent_ext(iso: isolate.Isolate, p: long, active_depth: long) noalloc -> bool {
    let parts = proxy_parts(iso, p);
    if parts == 0 { return false }
    let target = isolate.arr_get(iso, parts, 0);
    let trap = proxy_trap(iso, p, "preventExtensions", active_depth);
    if trap != 0 {
        let a = isolate.alloc_arr(iso, 2);
        let _ = isolate.arr_push(iso, a, target);
        let r = invoke_closure(iso, trap, isolate.arr_get(iso, parts, 1), a, active_depth);
        let _ = isolate.release_arr(iso, a);
        return ops.to_boolean(iso, r)
    }
    if value.js_is_handle(target, value.TAG_OBJ) { isolate.obj_or_flags(iso, target, isolate.OBJ_FLAG_NONEXT); }
    true
}
def vm_proxy_own_keys_raw(iso: isolate.Isolate, p: long, active_depth: long) noalloc -> long {
    let parts = proxy_parts(iso, p);
    if parts == 0 { return isolate.alloc_arr(iso, 4) }
    let target = isolate.arr_get(iso, parts, 0);
    let trap = proxy_trap(iso, p, "ownKeys", active_depth);
    if trap != 0 {
        let a = isolate.alloc_arr(iso, 2);
        let _ = isolate.arr_push(iso, a, target);
        let r = invoke_closure(iso, trap, isolate.arr_get(iso, parts, 1), a, active_depth);
        let _ = isolate.release_arr(iso, a);
        return r
    }
    if value.js_is_handle(target, value.TAG_OBJ) { return isolate.obj_own_all_keys(iso, target) }
    builtins.own_keys_all(iso, target)
}

def vm_promise_construct_exec(iso: isolate.Isolate, ex: long, active_depth: long, proto: long) noalloc -> long {
    if !value.js_is_handle(ex, value.TAG_CLOSURE) || !isolate.closure_alive(iso, ex) {
        raise_error_cstr(iso, 1, "Promise resolver is not a function");
        return value.js_undef()
    }
    let p = isolate.alloc_prom(iso, isolate.PROM_PENDING, 0);
    if p == 0 { return 0 }
    if value.js_is_handle(proto, value.TAG_OBJ) {
        let _ = isolate.prom_set_proto(iso, p, proto);
    }
    let rbox = vm_resolver_make_box(iso, p);
    isolate.prom_set_ctor_box(iso, p, rbox);
    let res_c = isolate.alloc_closure_flags(iso, isolate.FN_PROM_RESOLVE, rbox, isolate.CLO_FLAG_NATIVE);
    let rej_c = isolate.alloc_closure_flags(iso, isolate.FN_PROM_REJECT, rbox, isolate.CLO_FLAG_NATIVE);
    let _ = builtins.init_resolver_closure(iso, res_c, false);
    let _ = builtins.init_resolver_closure(iso, rej_c, true);
    let ea = isolate.alloc_arr(iso, 4);
    if ea != 0 {
        let _ = isolate.arr_push(iso, ea, res_c);
        let _ = isolate.arr_push(iso, ea, rej_c);
        let _ = invoke_closure(iso, ex, value.js_undef(), ea, active_depth);
        let _ = isolate.release_arr(iso, ea);
    }
    if iso.has_exc {
        let exc = vm_take_exc(iso);
        let already = false;
        if rbox != 0 && isolate.arr_len(iso, rbox) >= 2 {
            already = ops.to_boolean(iso, isolate.arr_get(iso, rbox, 1));
            if !already { let _ = isolate.arr_set(iso, rbox, 1, value.js_bool(true)); }
        }
        if !already {
            let _ = isolate.promise_settle(iso, p, isolate.PROM_REJECTED, exc);
        }
    }
    p
}

def vm_construct_value(iso: isolate.Isolate, target: long, args_arr: long, active_depth: long) noalloc -> long {
    if value.js_is_handle(target, value.TAG_OBJ) && isolate.obj_class(iso, target) == isolate.CLS_PROXY {
        return vm_proxy_call(iso, target, value.js_undef(), args_arr, true, active_depth)
    }
    if !value.js_is_handle(target, value.TAG_CLOSURE) || !isolate.closure_alive(iso, target) {
        raise_error_cstr(iso, 1, "target is not a constructor");
        return value.js_undef()
    }
    let proto_key = isolate.intern_atom_str(iso, "prototype");
    let pv = isolate.obj_get_prop(iso, target, proto_key);
    let proto = value.js_is_handle(pv, value.TAG_OBJ) ? pv : isolate.intr_get(iso, isolate.INTR_OBJ_PROTO);
    let obj = isolate.alloc_obj_proto(iso, proto, isolate.CLS_ORDINARY);
    if obj == 0 { return 0 }
    let fields = isolate.closure_fields(iso, target);
    if fields != 0 {
        let fa = isolate.alloc_arr(iso, 8);
        let _ = invoke_closure(iso, fields, obj, fa, active_depth);
        let _ = isolate.release_arr(iso, fa);
        if iso.has_exc { return value.js_undef() }
    }
    let prev_super = VM_SUPER_PROMISE_OBJ;
    VM_SUPER_PROMISE_OBJ = 0;
    let r = invoke_closure(iso, target, obj, args_arr, active_depth);
    let super_p = VM_SUPER_PROMISE_OBJ;
    VM_SUPER_PROMISE_OBJ = prev_super;
    if iso.has_exc { return value.js_undef() }
    if super_p != 0 { return super_p }
    if value.js_is_handle(r, value.TAG_OBJ) || value.js_is_handle(r, value.TAG_ARR) || value.js_is_handle(r, value.TAG_CLOSURE)
        || value.js_is_handle(r, value.TAG_PROMISE) { return r }
    obj
}

def vm_proxy_call(iso: isolate.Isolate, p: long, this_val: long, args_arr: long, is_construct: bool, active_depth: long) noalloc -> long {
    let parts = proxy_parts(iso, p);
    if parts == 0 { raise_error_cstr(iso, 1, "not a proxy"); return value.js_undef() }
    let target = isolate.arr_get(iso, parts, 0);
    let handler = isolate.arr_get(iso, parts, 1);
    let name = is_construct ? "construct" : "apply";
    let trap = proxy_trap(iso, p, name, active_depth);
    if trap != 0 {
        let a = is_construct ? alloc_cb_args3(iso, target, args_arr, p) : alloc_cb_args3(iso, target, this_val, args_arr);
        let r = invoke_closure(iso, trap, handler, a, active_depth);
        let _ = isolate.release_arr(iso, a);
        return r
    }
    if is_construct { return vm_construct_value(iso, target, args_arr, active_depth) }
    if value.js_is_handle(target, value.TAG_OBJ) && isolate.obj_class(iso, target) == isolate.CLS_PROXY {
        return vm_proxy_call(iso, target, this_val, args_arr, false, active_depth)
    }
    if value.js_is_handle(target, value.TAG_CLOSURE) { return invoke_closure(iso, target, this_val, args_arr, active_depth) }
    raise_error_cstr(iso, 1, "target is not a function");
    value.js_undef()
}

def vm_get_prop_chain(iso: isolate.Isolate, start: long, recv: long, key: long, active_depth: long) noalloc -> long {
    let cur = start;
    let chain_d = 0;
    while value.js_is_handle(cur, value.TAG_OBJ) && chain_d < 256 {
        if isolate.obj_class(iso, cur) == isolate.CLS_PROXY {
            return vm_proxy_get_recv(iso, cur, key, recv, active_depth)
        }
        let attrs = isolate.obj_get_own_attrs(iso, cur, key);
        if attrs >= 0 {
            if (attrs & isolate.ATTR_ACCESSOR) != 0 {
                let g = isolate.obj_get_own_getter(iso, cur, key);
                if g != 0 {
                    let empty = isolate.alloc_arr(iso, 4);
                    let gr = invoke_closure(iso, g, recv, empty, active_depth);
                    let _ = isolate.release_arr(iso, empty);
                    return gr
                }
                return value.js_undef()
            }
            return isolate.obj_get_own_raw(iso, cur, key)
        }
        let nxt = isolate.obj_proto(iso, cur);
        if !value.js_is_handle(nxt, value.TAG_OBJ) { break }
        cur = nxt;
        chain_d++;
    }
    value.js_undef()
}

def vm_get_prop(iso: isolate.Isolate, recv: long, key: long, active_depth: long) noalloc -> long {
    if value.js_is_handle(recv, value.TAG_OBJ) && isolate.obj_class(iso, recv) == isolate.CLS_PROXY {
        return vm_proxy_get(iso, recv, key, active_depth)
    }
    if value.js_is_handle(recv, value.TAG_OBJ) {
        let cur = recv;
        let chain_d = 0;
        while value.js_is_handle(cur, value.TAG_OBJ) && chain_d < 256 {
            if isolate.obj_class(iso, cur) == isolate.CLS_PROXY {
                return vm_proxy_get_recv(iso, cur, key, recv, active_depth)
            }
            let attrs = isolate.obj_get_own_attrs(iso, cur, key);
            if attrs >= 0 {
                if (attrs & isolate.ATTR_ACCESSOR) != 0 {
                    let g = isolate.obj_get_own_getter(iso, cur, key);
                    if g != 0 {
                        let empty = isolate.alloc_arr(iso, 4);
                        let gr = invoke_closure(iso, g, recv, empty, active_depth);
                        let _ = isolate.release_arr(iso, empty);
                        return gr
                    }
                    return value.js_undef()
                }
                return isolate.obj_get_own_raw(iso, cur, key)
            }
            let nxt = isolate.obj_proto(iso, cur);
            if !value.js_is_handle(nxt, value.TAG_OBJ) { break }
            cur = nxt;
            chain_d++;
        }
        return value.js_undef()
    } else if value.js_is_handle(recv, value.TAG_CLOSURE) {
        if (isolate.closure_flags(iso, recv) & isolate.CLO_FLAG_NATIVE) != 0 {
            let sh0 = isolate.closure_obj(iso, recv);
            if !value.js_is_handle(sh0, value.TAG_OBJ)
                && key >= 0 && (key == isolate.intern_atom_str(iso, "name") || key == isolate.intern_atom_str(iso, "length")) {
                let mv = builtins.native_fn_meta_get(iso, isolate.closure_fn_id(iso, recv), key == isolate.intern_atom_str(iso, "length"), recv);
                if !value.js_is_undef(mv) { return mv }
            }
        }
        let curf = recv;
        let cfd = 0;
        while cfd < 256 && value.js_is_handle(curf, value.TAG_CLOSURE) && isolate.closure_alive(iso, curf) {
            let sh = isolate.closure_obj(iso, curf);
            if sh != 0 && value.js_is_handle(sh, value.TAG_OBJ) {
                let attrs = isolate.obj_get_own_attrs(iso, sh, key);
                if attrs >= 0 {
                    if (attrs & 8) != 0 {
                        let g = isolate.obj_get_own_getter(iso, sh, key);
                        if g != 0 {
                            let empty = isolate.alloc_arr(iso, 8);
                            let gr = invoke_closure(iso, g, recv, empty, active_depth);
                            let _ = isolate.release_arr(iso, empty);
                            return gr
                        }
                        return value.js_undef()
                    }
                    return isolate.obj_get_own_raw(iso, sh, key)
                }
            }
            let par = isolate.closure_parent(iso, curf);
            if par == 0 { break }
            if value.js_is_handle(par, value.TAG_OBJ) {
                return vm_get_prop_chain(iso, par, recv, key, active_depth)
            }
            curf = par;
            cfd++;
        }
        let fp = isolate.intr_get(iso, isolate.INTR_FUN_PROTO);
        if fp != 0 { return vm_get_prop_chain(iso, fp, recv, key, active_depth) }
        return value.js_undef()
    }
    if value.js_is_symbol(recv) || value.js_is_bool(recv) || value.js_is_number(recv) || value.js_is_bigint(recv) {
        let pp = isolate.primitive_proto(iso, recv);
        if value.js_is_handle(pp, value.TAG_OBJ) {
            let curp = pp;
            let dp = 0;
            while value.js_is_handle(curp, value.TAG_OBJ) && dp < 256 {
                if isolate.obj_class(iso, curp) == isolate.CLS_PROXY { return vm_proxy_get_recv(iso, curp, key, recv, active_depth) }
                let attrs = isolate.obj_get_own_attrs(iso, curp, key);
                if attrs >= 0 {
                    if (attrs & isolate.ATTR_ACCESSOR) != 0 {
                        let g = isolate.obj_get_own_getter(iso, curp, key);
                        if g != 0 {
                            let empty = isolate.alloc_arr(iso, 4);
                            let gr = invoke_closure(iso, g, recv, empty, active_depth);
                            let _ = isolate.release_arr(iso, empty);
                            return gr
                        }
                        return value.js_undef()
                    }
                    return isolate.obj_get_own_raw(iso, curp, key)
                }
                let nxt = isolate.obj_proto(iso, curp);
                if !value.js_is_handle(nxt, value.TAG_OBJ) { break }
                curp = nxt;
                dp++;
            }
            return value.js_undef()
        }
    }
    if value.js_is_handle(recv, value.TAG_ARR) {
        if key >= 0 && key == isolate.ATOM_LENGTH { return value.js_from_int(isolate.arr_len(iso, recv)) }
        let idx = elem_index_from_value(iso, isolate.key_to_value(iso, key));
        if idx >= 0 { return isolate.arr_get(iso, recv, idx) }
        let exp = isolate.arr_expando(iso, recv, false);
        if exp != 0 {
            let attrs = isolate.obj_get_own_attrs(iso, exp, key);
            if attrs >= 0 {
                if (attrs & isolate.ATTR_ACCESSOR) != 0 {
                    let g = isolate.obj_get_own_getter(iso, exp, key);
                    if g != 0 {
                        let empty = isolate.alloc_arr(iso, 4);
                        let gr = invoke_closure(iso, g, recv, empty, active_depth);
                        let _ = isolate.release_arr(iso, empty);
                        return gr
                    }
                    return value.js_undef()
                }
                return isolate.obj_get_own_raw(iso, exp, key)
            }
        }
        let ap = isolate.intr_get(iso, isolate.INTR_ARR_PROTO);
        return vm_get_prop_chain(iso, ap, recv, key, active_depth)
    }
    if value.js_is_handle(recv, value.TAG_PROMISE) {
        let exp = isolate.prom_expando(iso, recv, false);
        if exp != 0 {
            let attrs = isolate.obj_get_own_attrs(iso, exp, key);
            if attrs >= 0 {
                if (attrs & isolate.ATTR_ACCESSOR) != 0 {
                    let g = isolate.obj_get_own_getter(iso, exp, key);
                    if g != 0 {
                        let empty = isolate.alloc_arr(iso, 4);
                        let gr = invoke_closure(iso, g, recv, empty, active_depth);
                        let _ = isolate.release_arr(iso, empty);
                        return gr
                    }
                    return value.js_undef()
                }
                return isolate.obj_get_own_raw(iso, exp, key)
            }
        }
        let pp = isolate.prom_proto(iso, recv);
        return vm_get_prop_chain(iso, pp, recv, key, active_depth)
    }
    get_prop_value(iso, recv, key)
}

def vm_is_primitive_val(v: long) noalloc -> bool {
    !(value.js_is_handle(v, value.TAG_OBJ) || value.js_is_handle(v, value.TAG_ARR)
        || value.js_is_handle(v, value.TAG_CLOSURE) || value.js_is_handle(v, value.TAG_PROMISE))
}
def vm_box_primitive(iso: isolate.Isolate, v: long) noalloc -> long {
    builtins.box_primitive_obj(iso, v)
}

def vm_to_primitive(iso: isolate.Isolate, v: long, hint: long, active_depth: long) noalloc -> long {
    if vm_is_primitive_val(v) { return v }
    let h = hint;
    if h == 0 && value.js_is_handle(v, value.TAG_OBJ) && isolate.obj_class(iso, v) == isolate.CLS_DATE { h = 2; }
    let sym = isolate.intr_get(iso, isolate.INTR_SYMBOL_TO_PRIMITIVE);
    if sym != 0 {
        let k = ops.op_key(iso, sym);
        let ex = vm_get_prop(iso, v, k, active_depth);
        if iso.has_exc { return value.js_undef() }
        if value.js_is_handle(ex, value.TAG_CLOSURE) && isolate.closure_alive(iso, ex) {
            let hs = isolate.alloc_str_from_y(iso, h == 1 ? "number" : (h == 2 ? "string" : "default"), true);
            let a = isolate.alloc_arr(iso, 4);
            let _ = isolate.arr_push(iso, a, hs);
            let r = invoke_closure(iso, ex, v, a, active_depth);
            let _ = isolate.release_arr(iso, a);
            if iso.has_exc { return value.js_undef() }
            if vm_is_primitive_val(r) { return r }
            raise_error_cstr(iso, 1, "Cannot convert object to primitive value");
            return value.js_undef()
        }
    }
    let first = h == 2 ? "toString" : "valueOf";
    let second = h == 2 ? "valueOf" : "toString";
    for pass in 0..2 {
        let mname = pass == 0 ? first : second;
        let mkey = isolate.intern_atom_str(iso, mname);
        let m = vm_get_prop(iso, v, mkey, active_depth);
        if iso.has_exc { return value.js_undef() }
        if value.js_is_handle(m, value.TAG_CLOSURE) && isolate.closure_alive(iso, m) {
            let empty = isolate.alloc_arr(iso, 4);
            let r = invoke_closure(iso, m, v, empty, active_depth);
            let _ = isolate.release_arr(iso, empty);
            if iso.has_exc { return value.js_undef() }
            if vm_is_primitive_val(r) { return r }
        }
    }
    raise_error_cstr(iso, 1, "Cannot convert object to primitive value");
    value.js_undef()
}

def vm_key_value(iso: isolate.Isolate, keyv: long, active_depth: long) noalloc -> long {
    let p = vm_to_primitive(iso, keyv, 2, active_depth);
    if iso.has_exc { return -1 }
    ops.op_key(iso, p)
}

def vm_set_prop(iso: isolate.Isolate, recv: long, key: long, val: long, active_depth: long) noalloc -> bool {
    if value.js_is_handle(recv, value.TAG_OBJ) && isolate.obj_class(iso, recv) == isolate.CLS_PROXY {
        return vm_proxy_set(iso, recv, key, val, active_depth)
    }
    if value.js_is_handle(recv, value.TAG_OBJ) || value.js_is_handle(recv, value.TAG_CLOSURE) {
        let target = recv;
        if value.js_is_handle(target, value.TAG_CLOSURE) { target = isolate.closure_obj(iso, recv); }
        if value.js_is_handle(target, value.TAG_OBJ) {
            let setter = isolate.obj_find_setter(iso, target, key);
            if setter != 0 {
                let a = isolate.alloc_arr(iso, 4);
                let _ = isolate.arr_push(iso, a, val);
                let _ = invoke_closure(iso, setter, recv, a, active_depth);
                let _ = isolate.release_arr(iso, a);
                return !iso.has_exc
            }
            if isolate.obj_find_accessor(iso, target, key) {
                return true
            }
        }
    }
    set_prop_value(iso, recv, key, val)
}

def raise_error_cstr(iso: isolate.Isolate, kind: long, msg: str) noalloc -> void {
    let e = isolate.alloc_error_cstr(iso, kind, msg);
    if e == 0 { iso.pending_exc = value.js_undef(); iso.has_exc = true; return; }
    iso.pending_exc = e;
    iso.has_exc = true;
}

def raise_error_obj(iso: isolate.Isolate, e: long) noalloc -> void {
    iso.pending_exc = e;
    iso.has_exc = true;
}

def delete_apply_result(iso: isolate.Isolate, frame_ptr: long, dst: long, ok: bool, strict: bool) noalloc -> void {
    if ok {
        reg_set(frame_ptr, dst, value.js_bool(true));
    } else if strict {
        raise_error_cstr(iso, 1, "Cannot delete property");
    } else {
        reg_set(frame_ptr, dst, value.js_bool(false));
    }
}

def vm_resolve_promise(iso: isolate.Isolate, prom: long, val: long, active_depth: long) noalloc -> void {
    if !value.js_is_handle(prom, value.TAG_PROMISE) || !isolate.prom_alive(iso, prom) { return }
    if val == prom {
        let e = isolate.alloc_error_cstr(iso, 1, "Chaining cycle detected for promise");
        let _ = isolate.promise_settle(iso, prom, isolate.PROM_REJECTED, e);
        return
    }
    if value.js_is_handle(val, value.TAG_PROMISE) && isolate.prom_alive(iso, val) {
        let tk = isolate.intern_atom_str(iso, "then");
        let tv = vm_get_prop(iso, val, tk, active_depth);
        if iso.has_exc {
            let exc = vm_take_exc(iso);
            let _ = isolate.promise_settle(iso, prom, isolate.PROM_REJECTED, exc);
            return
        }
        if value.js_is_handle(tv, value.TAG_CLOSURE) && isolate.closure_alive(iso, tv)
            && isolate.closure_fn_id(iso, tv) == native_ids.N_PROM_THEN
            && isolate.prom_proto(iso, val) == isolate.intr_get(iso, isolate.INTR_PROM_PROTO)
            && isolate.prom_expando(iso, val, false) == 0 {
            let _ = isolate.promise_settle(iso, prom, isolate.PROM_FULFILLED, val);
            return
        }
        if value.js_is_handle(tv, value.TAG_CLOSURE) && isolate.closure_alive(iso, tv) {
            let je = isolate.alloc_env(iso, 0);
            isolate.env_set(iso, je, 0, 0, tv);
            isolate.env_set(iso, je, 0, 1, val);
            isolate.env_set(iso, je, 0, 2, prom);
            let job = isolate.alloc_closure_flags(iso, NATIVE_THENABLE_JOB, je, isolate.CLO_FLAG_NATIVE);
            let dummy = isolate.alloc_prom(iso, isolate.PROM_FULFILLED, value.js_undef());
            let _ = isolate.promise_then(iso, dummy, job, value.js_undef());
            return
        }
        let _ = isolate.promise_settle(iso, prom, isolate.PROM_FULFILLED, val);
        return
    }
    if value.js_is_handle(val, value.TAG_OBJ) || value.js_is_handle(val, value.TAG_ARR)
        || value.js_is_handle(val, value.TAG_CLOSURE) {
        let tk = isolate.intern_atom_str(iso, "then");
        let tv = vm_get_prop(iso, val, tk, active_depth);
        if iso.has_exc {
            let exc = vm_take_exc(iso);
            let _ = isolate.promise_settle(iso, prom, isolate.PROM_REJECTED, exc);
            return
        }
        if value.js_is_handle(tv, value.TAG_CLOSURE) && isolate.closure_alive(iso, tv) {
            let je = isolate.alloc_env(iso, 0);
            isolate.env_set(iso, je, 0, 0, tv);
            isolate.env_set(iso, je, 0, 1, val);
            isolate.env_set(iso, je, 0, 2, prom);
            let job = isolate.alloc_closure_flags(iso, NATIVE_THENABLE_JOB, je, isolate.CLO_FLAG_NATIVE);
            let dummy = isolate.alloc_prom(iso, isolate.PROM_FULFILLED, value.js_undef());
            let _ = isolate.promise_then(iso, dummy, job, value.js_undef());
            return
        }
    }
    let _ = isolate.promise_settle(iso, prom, isolate.PROM_FULFILLED, val);
}

def error_status_from_exc(iso: isolate.Isolate, exc: long) noalloc -> long {
    if !value.js_is_handle(exc, value.TAG_OBJ) { return isolate.STATUS_ERR }
    let proto = isolate.obj_proto(iso, exc);
    if proto == isolate.intr_get(iso, isolate.INTR_TYPE_ERR_PROTO) { return isolate.STATUS_TYPE_ERR }
    if proto == isolate.intr_get(iso, isolate.INTR_RANGE_ERR_PROTO) { return isolate.STATUS_RANGE_ERR }
    if proto == isolate.intr_get(iso, isolate.INTR_SYNTAX_ERR_PROTO) { return isolate.STATUS_SYNTAX_ERR }
    if proto == isolate.intr_get(iso, isolate.INTR_REF_ERR_PROTO) { return isolate.STATUS_REF_ERR }
    if proto == isolate.intr_get(iso, isolate.INTR_ERR_PROTO) { return isolate.STATUS_TYPE_ERR }
    isolate.STATUS_ERR
}

def find_handler(iso: isolate.Isolate, pc: long, clo: long) noalloc -> long {
    let fs = 0;
    let fe = iso.bc_len;
    if clo != 0 && isolate.closure_alive(iso, clo) {
        let fid = isolate.closure_fn_id(iso, clo);
        let fp = iso.fn_base + fid * isolate.FN_STRIDE;
        fs = isolate.rd64(fp + 0);
        fe = fs + isolate.rd64(fp + 8);
    }
    let best = -1;
    let best_start = -1;
    let best_end = 0;
    for i in 0..iso.ex_len {
        let e = iso.ex_base + i * isolate.EX_STRIDE;
        let ts = isolate.rd64(e + 0);
        let te = isolate.rd64(e + 8);
        if ts >= fs && te <= fe && pc >= ts && pc < te {
            if best < 0 || ts > best_start || (ts == best_start && te < best_end) {
                best_start = ts;
                best_end = te;
                best = i;
            }
        }
    }
    best
}

def find_return_handler(iso: isolate.Isolate, pc: long, clo: long) noalloc -> long {
    let fs = 0;
    let fe = iso.bc_len;
    if clo != 0 && isolate.closure_alive(iso, clo) {
        let fid = isolate.closure_fn_id(iso, clo);
        let fp = iso.fn_base + fid * isolate.FN_STRIDE;
        fs = isolate.rd64(fp + 0);
        fe = fs + isolate.rd64(fp + 8);
    }
    let best = -1;
    let best_start = -1;
    let best_end = 0;
    for i in 0..iso.ex_len {
        let e = iso.ex_base + i * isolate.EX_STRIDE;
        let rf = isolate.rd64(e + 56);
        if rf >= 0 {
            let ts = isolate.rd64(e + 0);
            let te = isolate.rd64(e + 8);
            if ts >= fs && te <= fe && pc >= ts && pc < te {
                if best < 0 || ts > best_start || (ts == best_start && te < best_end) {
                    best_start = ts;
                    best_end = te;
                    best = i;
                }
            }
        }
    }
    best
}

def vm_iter_method(iso: isolate.Isolate, it: long, name: str, depth: long) noalloc -> long {
    let key = isolate.intern_atom_str(iso, name);
    let m = vm_get_prop(iso, it, key, depth);
    if iso.has_exc { return 0 }
    if value.js_is_undef(m) || value.js_is_null(m) { return 0 }
    if !value.js_is_handle(m, value.TAG_CLOSURE) || !isolate.closure_alive(iso, m) {
        raise_error_cstr(iso, 1, "iterator method is not a function");
        return 0
    }
    m
}

def vm_iter_invoke(iso: isolate.Isolate, it: long, fn: long, has_arg: bool, arg: long, depth: long) noalloc -> long {
    let args = isolate.alloc_arr(iso, 4);
    if args == 0 {
        iso.last_status = isolate.STATUS_OOM;
        iso.pending_exc = value.js_undef();
        iso.has_exc = true;
        return value.js_undef()
    }
    if has_arg { let _ = isolate.arr_push(iso, args, arg); }
    let r = invoke_closure(iso, fn, it, args, depth);
    let _ = isolate.release_arr(iso, args);
    r
}

def vm_yield_star_make_await(iso: isolate.Isolate, rawres: long, depth: long) noalloc -> long {
    let p = isolate.alloc_prom(iso, isolate.PROM_PENDING, 0);
    if p == 0 { return 0 }
    vm_resolve_promise(iso, p, rawres, depth);
    if iso.has_exc {
        let exc = vm_take_exc(iso);
        let _ = isolate.promise_settle(iso, p, isolate.PROM_REJECTED, exc);
    }
    p
}

def vm_gen_save(iso: isolate.Isolate, gp: long, dst: long, value: long, next_pc: long, susp_pc: long, flags: long,
    frame_ptr: long, env: long, ed: long, this_v: long, clo: long, argc: long) noalloc -> void {
    isolate.wr64(gp + GEN_PC, next_pc);
    isolate.wr64(gp + GEN_DST, dst);
    isolate.wr64(gp + GEN_ENV, env);
    isolate.wr64(gp + GEN_ENV_DEPTH, ed);
    isolate.wr64(gp + GEN_THIS, this_v);
    isolate.wr64(gp + GEN_CLOSURE, clo);
    isolate.wr64(gp + GEN_ARGC, argc);
    isolate.wr64(gp + GEN_STATE, 1);
    isolate.wr64(gp + GEN_FLAGS, flags);
    isolate.wr64(gp + GEN_SUSP_PC, susp_pc);
    isolate.wr64(gp + GEN_VALUE, value);
    for i in 0..64 { isolate.wr64(gp + GEN_REGS + i * 8, isolate.rd64(frame_ptr + i * 8)); }
}

def vm_get_async_iterator(iso: isolate.Isolate, src: long, active_depth: long) noalloc -> long {
    let it = 0;
    if value.js_is_handle(src, value.TAG_OBJ) {
        let nv = vm_get_prop(iso, src, isolate.intern_atom_str(iso, "next"), active_depth);
        if !iso.has_exc {
            let ag = vm_get_prop(iso, src, isolate.intern_atom_str(iso, "__async_gen"), active_depth);
            if !iso.has_exc && value.js_is_handle(nv, value.TAG_CLOSURE) && ops.to_boolean(iso, ag) { it = src; }
        }
        if it == 0 && !iso.has_exc {
            let asym = isolate.intr_get(iso, isolate.INTR_SYMBOL_ASYNC_ITERATOR);
            if asym != 0 {
                let meth = vm_get_prop(iso, src, ops.op_key(iso, asym), active_depth);
                if !iso.has_exc && !value.js_is_null(meth) && !value.js_is_undef(meth) {
                    if value.js_is_handle(meth, value.TAG_CLOSURE) && isolate.closure_alive(iso, meth) {
                        let r = vm_iter_invoke(iso, src, meth, false, value.js_undef(), active_depth);
                        if !iso.has_exc {
                            if value.js_is_handle(r, value.TAG_OBJ) || value.js_is_handle(r, value.TAG_CLOSURE)
                                || value.js_is_handle(r, value.TAG_ARR) {
                                it = r;
                            } else {
                                raise_error_cstr(iso, 1, "iterator result is not an object");
                            }
                        }
                    } else {
                        raise_error_cstr(iso, 1, "Symbol.asyncIterator is not callable");
                    }
                }
            }
        }
        if it == 0 && !iso.has_exc {
            let sym = isolate.intr_get(iso, isolate.INTR_SYMBOL_ITERATOR);
            if sym != 0 {
                let meth = vm_get_prop(iso, src, ops.op_key(iso, sym), active_depth);
                if !iso.has_exc && value.js_is_handle(meth, value.TAG_CLOSURE) && isolate.closure_alive(iso, meth) {
                    let r = vm_iter_invoke(iso, src, meth, false, value.js_undef(), active_depth);
                    if !iso.has_exc && (value.js_is_handle(r, value.TAG_OBJ) || value.js_is_handle(r, value.TAG_CLOSURE)) { it = r; }
                }
            }
        }
    } else if value.js_is_handle(src, value.TAG_ARR) || value.js_is_handle(src, value.TAG_STR) {
        it = make_iterator(iso, src);
    }
    if it == 0 && !iso.has_exc { raise_error_cstr(iso, 1, "value is not async iterable"); }
    it
}

def global_get(iso: isolate.Isolate, key: long) noalloc -> long {
    let g = isolate.intr_get(iso, isolate.INTR_GLOBAL);
    if g == 0 { return value.js_undef() }
    isolate.obj_get_prop(iso, g, key)
}

def global_set(iso: isolate.Isolate, key: long, val: long) noalloc -> bool {
    let g = isolate.intr_get(iso, isolate.INTR_GLOBAL);
    if g == 0 { return false }
    isolate.obj_set_prop(iso, g, key, val)
}

def make_array_slice(iso: isolate.Isolate, src: long, start: long) noalloc -> long {
    if value.js_is_handle(src, value.TAG_ARR) {
        let n = isolate.arr_len(iso, src);
        let out = isolate.alloc_arr(iso, 8);
        if out == 0 { return 0 }
        if start < 0 { start = 0; }
        for i in start..n {
            let _ = isolate.arr_push(iso, out, isolate.arr_get(iso, src, i));
        }
        return out
    }
    if value.js_is_handle(src, value.TAG_STR) {
        let n = isolate.str_u16_len(iso, src);
        if start < 0 { start = 0; }
        let out_h = isolate.alloc_str_from_y(iso, "", false);
        if out_h == 0 { return 0 }
        for i in start..n {
            let cu = isolate.str_char_code_at(iso, src, i);
            if cu < 0 { break; }
            let ch = char_unit_string(iso, cu);
            let tmp = isolate.str_concat(iso, out_h, ch);
            isolate.release_str(iso, out_h);
            isolate.release_str(iso, ch);
            out_h = tmp;
            if out_h == 0 { break; }
        }
        return out_h
    }
    // Generic array-like
    let len_key = isolate.intern_atom_str(iso, "length");
    let lv = get_prop_value(iso, src, len_key);
    let n = 0;
    if value.js_is_int(lv) { n = value.js_as_int(lv); }
    let out = isolate.alloc_arr(iso, 8);
    if out == 0 { return 0 }
    for i in start..n {
        let k = ops.format_number_to_slab(iso, value.js_from_int(i));
        let key = isolate.key_from_string_handle(iso, k);
        let ev = get_prop_value(iso, src, key);
        isolate.release_str(iso, k);
        let _ = isolate.arr_push(iso, out, ev);
    }
    out
}

def append_spread(iso: isolate.Isolate, arr: long, src: long) noalloc -> bool {
    if value.js_is_handle(src, value.TAG_ARR) {
        let n = isolate.arr_len(iso, src);
        for i in 0..n {
            if isolate.arr_push(iso, arr, isolate.arr_get(iso, src, i)) < 0 { return false }
        }
        return true
    }
    if value.js_is_handle(src, value.TAG_STR) {
        let n = isolate.str_u16_len(iso, src);
        for i in 0..n {
            let cu = isolate.str_char_code_at(iso, src, i);
            let ch = char_unit_string(iso, cu);
            if isolate.arr_push(iso, arr, ch) < 0 { return false }
            if ch != 0 { isolate.release_str(iso, ch); }
        }
        return true
    }
    // Array-like fallback
    let len_key = isolate.intern_atom_str(iso, "length");
    let lv = get_prop_value(iso, src, len_key);
    if value.js_is_int(lv) {
        let n = value.js_as_int(lv);
        for i in 0..n {
            let k = ops.format_number_to_slab(iso, value.js_from_int(i));
            let key = isolate.key_from_string_handle(iso, k);
            let ev = get_prop_value(iso, src, key);
            isolate.release_str(iso, k);
            if isolate.arr_push(iso, arr, ev) < 0 { return false }
        }
        return true
    }
    raise_error_cstr(iso, 1, "value is not iterable");
    false
}

def copy_data_props(iso: isolate.Isolate, dst: long, src: long, active_depth: long) noalloc -> void {
    if value.js_is_handle(src, value.TAG_STR) {
        let n = isolate.str_u16_len(iso, src);
        for i in 0..n {
            let cu = isolate.str_char_code_at(iso, src, i);
            let ch = char_unit_string(iso, cu);
            let k = ops.format_number_to_slab(iso, value.js_from_int(i));
            let key = isolate.key_from_string_handle(iso, k);
            isolate.release_str(iso, k);
            isolate.obj_set_prop(iso, dst, key, ch);
            if ch != 0 { isolate.release_str(iso, ch); }
        }
        return
    }
    if !value.js_is_handle(src, value.TAG_OBJ) && !value.js_is_handle(src, value.TAG_ARR) && !value.js_is_handle(src, value.TAG_CLOSURE) {
        return
    }
    let keys = (value.js_is_handle(src, value.TAG_OBJ) && isolate.obj_class(iso, src) != isolate.CLS_PROXY) ? builtins.own_keys_sorted_order(iso, src) : builtins.keys_array(iso, src);
    if keys == 0 { return; }
    let n = isolate.arr_len(iso, keys);
    for i in 0..n {
        let kv = isolate.arr_get(iso, keys, i);
        let key = ops.op_key(iso, kv);
        let val = vm_get_prop(iso, src, key, active_depth);
        if iso.has_exc { break }
        if value.js_is_handle(dst, value.TAG_OBJ) || value.js_is_handle(dst, value.TAG_CLOSURE) {
            if value.js_is_handle(dst, value.TAG_CLOSURE) { let sh = isolate.closure_obj(iso, dst); if sh != 0 { let _ = isolate.obj_set_prop(iso, sh, key, val); } }
            else { let _ = isolate.obj_set_prop(iso, dst, key, val); }
        }
    }
    let raw = isolate.obj_own_keys(iso, src);
    if raw != 0 {
        let rn = isolate.arr_len(iso, raw);
        for i in 0..rn {
            let kv = isolate.arr_get(iso, raw, i);
            if value.js_is_symbol(kv) {
                let key = ops.op_key(iso, kv);
                let val = vm_get_prop(iso, src, key, active_depth);
                if iso.has_exc { break }
                if value.js_is_handle(dst, value.TAG_OBJ) { let _ = isolate.obj_set_prop(iso, dst, key, val); }
            }
        }
        let _ = isolate.release_arr(iso, raw);
    }
    let _ = isolate.release_arr(iso, keys);
}

def own_keys_for_in(iso: isolate.Isolate, src: long) noalloc -> long {
    if value.js_is_handle(src, value.TAG_ARR) {
        let out = isolate.alloc_arr(iso, 8);
        if out == 0 { return 0; }
        let n = isolate.arr_len(iso, src);
        for i in 0..n {
            let s = ops.format_number_to_slab(iso, value.js_from_int(i));
            if s != 0 { let _ = isolate.arr_push(iso, out, s); isolate.release_str(iso, s); }
        }
        return out
    }
    if value.js_is_handle(src, value.TAG_STR) {
        let out = isolate.alloc_arr(iso, 8);
        if out == 0 { return 0; }
        let n = isolate.str_u16_len(iso, src);
        for i in 0..n {
            let s = ops.format_number_to_slab(iso, value.js_from_int(i));
            if s != 0 { let _ = isolate.arr_push(iso, out, s); isolate.release_str(iso, s); }
        }
        return out
    }
    let keys = isolate.obj_own_keys(iso, src);
    if keys == 0 { return 0; }
    let out = isolate.alloc_arr(iso, 8);
    if out == 0 { isolate.release_arr(iso, keys); return 0; }
    let n = isolate.arr_len(iso, keys);
    for i in 0..n {
        let kv = isolate.arr_get(iso, keys, i);
        if value.js_is_handle(kv, value.TAG_STR) { let _ = isolate.arr_push(iso, out, kv); }
    }
    isolate.release_arr(iso, keys);
    out
}

def object_rest_build(iso: isolate.Isolate, src: long, excl: long, active_depth: long) noalloc -> long {
    if value.js_is_null(src) || value.js_is_undef(src) {
        raise_error_cstr(iso, 1, "Cannot destructure null or undefined");
        return 0
    }
    let out = isolate.alloc_obj(iso);
    if out == 0 { return 0; }
    let keys = isolate.obj_own_keys(iso, src);
    if keys == 0 { return out; }
    let en = 0;
    if value.js_is_handle(excl, value.TAG_ARR) { en = isolate.arr_len(iso, excl); }
    let n = isolate.arr_len(iso, keys);
    for i in 0..n {
        let kv = isolate.arr_get(iso, keys, i);
        let skip = false;
        for j in 0..en {
            if ops.strict_eq(iso, kv, isolate.arr_get(iso, excl, j)) { skip = true; break; }
        }
        if !skip {
            let key = ops.op_key(iso, kv);
            let val = vm_get_prop(iso, src, key, active_depth);
            if iso.has_exc {
                isolate.release_arr(iso, keys);
                return 0
            }
            let _ = isolate.obj_set_prop(iso, out, key, val);
        }
    }
    isolate.release_arr(iso, keys);
    out
}


def make_iterator(iso: isolate.Isolate, src: long) noalloc -> long {
    let st_env = isolate.alloc_env(iso, 0);
    if st_env == 0 { return 0; }
    isolate.env_set(iso, st_env, 0, 0, src);
    isolate.env_set(iso, st_env, 0, 1, value.js_from_int(0));
    isolate.env_set(iso, st_env, 0, 2, value.js_from_int(0));
    let clo = isolate.alloc_closure_flags(iso, NATIVE_ITER_NEXT, st_env, isolate.CLO_FLAG_NATIVE);
    if clo == 0 { return 0; }
    let proto = isolate.intr_get(iso, isolate.INTR_ITER_PROTO);
    let it = isolate.alloc_obj_proto(iso, proto, isolate.CLS_ORDINARY);
    if it == 0 { return 0; }
    let next_key = isolate.intern_atom_str(iso, "next");
    isolate.obj_set_prop(iso, it, next_key, clo);
    it
}

def finish_iterator_step(iso: isolate.Isolate, source: long, idx: long, kind: long) noalloc -> long {
    let len = 0;
    if value.js_is_handle(source, value.TAG_ARR) { len = isolate.arr_len(iso, source); }
    else if value.js_is_handle(source, value.TAG_STR) { len = isolate.str_u16_len(iso, source); }
    else {
        let len_key = isolate.intern_atom_str(iso, "length");
        let lv = get_prop_value(iso, source, len_key);
        if value.js_is_int(lv) { len = value.js_as_int(lv); }
    }
    let res = isolate.alloc_obj(iso);
    if res == 0 { return 0; }
    let done_key = isolate.intern_atom_str(iso, "done");
    let value_key = isolate.intern_atom_str(iso, "value");
    if idx >= len {
        isolate.obj_set_prop(iso, res, done_key, value.js_bool(true));
        isolate.obj_set_prop(iso, res, value_key, value.js_undef());
        return res
    }
    let val = value.js_undef();
    if kind == 1 {
        val = value.js_from_int(idx);
    } else if kind == 2 {
        let raw = value.js_undef();
        if value.js_is_handle(source, value.TAG_ARR) { raw = isolate.arr_get(iso, source, idx); }
        else if value.js_is_handle(source, value.TAG_STR) {
            let cu = isolate.str_char_code_at(iso, source, idx);
            raw = char_unit_string(iso, cu);
        } else {
            let k = ops.format_number_to_slab(iso, value.js_from_int(idx));
            let key = isolate.key_from_string_handle(iso, k);
            isolate.release_str(iso, k);
            raw = get_prop_value(iso, source, key);
        }
        val = isolate.alloc_arr(iso, 2);
        let _ = isolate.arr_push(iso, val, value.js_from_int(idx));
        let _ = isolate.arr_push(iso, val, raw);
    } else {
        if value.js_is_handle(source, value.TAG_ARR) { val = isolate.arr_get(iso, source, idx); }
        else if value.js_is_handle(source, value.TAG_STR) {
            let cu = isolate.str_char_code_at(iso, source, idx);
            val = char_unit_string(iso, cu);
        } else {
            let k = ops.format_number_to_slab(iso, value.js_from_int(idx));
            let key = isolate.key_from_string_handle(iso, k);
            isolate.release_str(iso, k);
            val = get_prop_value(iso, source, key);
        }
    }
    isolate.obj_set_prop(iso, res, done_key, value.js_bool(false));
    isolate.obj_set_prop(iso, res, value_key, val);
    res
}

def raise_error_value(iso: isolate.Isolate, kind: long, msgv: long) noalloc -> void {
    let msg_h = 0;
    if value.js_is_handle(msgv, value.TAG_STR) { msg_h = msgv; }
    else { msg_h = ops.to_string(iso, msgv); }
    let e = isolate.alloc_error(iso, kind, msg_h);
    if e == 0 {
        // Allocation failure while constructing an error: fall back to OOM trap.
        iso.pending_exc = value.js_undef();
        iso.has_exc = true;
        return
    }
    raise_error_obj(iso, e);
}

def run_from(iso: isolate.Isolate, start_pc: long, start_env: long) noalloc -> long {
    let pc = start_pc;
    let depth = VM_ENTRY_DEPTH;
    VM_ENTRY_DEPTH = 0;
    let keep_start_env = VM_KEEP_START_ENV;
    VM_KEEP_START_ENV = false;
    let frame_ptr = iso.reg_base + depth * isolate.FRAME_STRIDE;
    let cur_env = start_env;
    let cur_this = VM_ENTRY_THIS;
    if cur_this == 0 { cur_this = isolate.intr_get(iso, isolate.INTR_GLOBAL); }
    if cur_this == 0 { cur_this = value.js_undef(); }
    let cur_clo = VM_ENTRY_CLO;
    let cur_argc = VM_ENTRY_ARGC;
    let env_depth = VM_ENTRY_ENV_DEPTH;
    let fuel = VM_FUEL;
    let unwind_pc = pc;

    while pc >= 0 && pc < iso.bc_len {
        if VM_PAUSE_PC >= 0 && !iso.has_exc && depth == 0 && pc == VM_PAUSE_PC {
            if VM_PAUSE_SKIP > 0 {
                VM_PAUSE_SKIP--;
            } else {
                VM_PAUSE_PC = -1;
                VM_PAUSED_ENV = cur_env;
                VM_PAUSED_ENV_DEPTH = env_depth;
                VM_FUEL = fuel;
                iso.last_status = isolate.STATUS_PAUSED;
                return isolate.STATUS_PAUSED
            }
        }
        VM_GC_TICK++;
        if (VM_GC_TICK & 255) == 0 {
            let live_now = iso.obj_live + iso.arr_live + iso.clo_live + iso.env_live + iso.str_live + iso.prom_live;
            if live_now > VM_GC_HIGH {
                isolate.gc_sweep_active(iso, depth, frame_ptr, cur_env, cur_this, cur_clo);
                let after = iso.obj_live + iso.arr_live + iso.clo_live + iso.env_live + iso.str_live + iso.prom_live;
                if after > 6000 { VM_GC_HIGH = after * 2; } else { VM_GC_HIGH = 6000; }
            } else if VM_GC_HIGH > 6000 && live_now < VM_GC_HIGH / 2 {
                VM_GC_HIGH = 6000;
            }
        }
        if iso.has_exc {
            let exc = iso.pending_exc;
            let hi = find_handler(iso, unwind_pc, cur_clo);
            if hi >= 0 {
                let e = iso.ex_base + hi * isolate.EX_STRIDE;
                let target = isolate.rd64(e + 32);
                while env_depth > target && cur_env != 0 {
                    cur_env = isolate.env_parent(iso, cur_env);
                    env_depth--;
                }
                let catch_pc = isolate.rd64(e + 16);
                let fin_pc = isolate.rd64(e + 24);
                if catch_pc >= 0 {
                    iso.pending_exc = exc;
                    iso.has_exc = false;
                    pc = catch_pc;
                    continue
                }
                if fin_pc >= 0 {
                    let resreg = isolate.rd64(e + 48);
                    reg_set(frame_ptr, resreg, exc);
                    iso.pending_exc = value.js_undef();
                    iso.has_exc = false;
                    pc = fin_pc;
                    continue
                }
                iso.has_exc = false;
            }
            // Async frame boundary: reject the async function's promise and return it.
            if cur_clo != 0 {
                let cf = isolate.closure_flags(iso, cur_clo);
                if (cf & isolate.CLO_FLAG_ASYNC) != 0 && (cf & isolate.CLO_FLAG_GENERATOR) == 0 {
                    let rprom = reg_get(frame_ptr, compiler.ASYNC_PROM_REG);
                    if rprom != 0 {
                        let _ = isolate.promise_settle(iso, rprom, isolate.PROM_REJECTED, exc);
                        iso.has_exc = false;
                        iso.pending_exc = value.js_undef();
                        if depth == 0 {
                            reg_set(frame_ptr, 0, rprom);
                            VM_FUEL = fuel;
                            iso.last_status = isolate.STATUS_OK;
                            return isolate.STATUS_OK
                        }
                        let meta = iso.frame_base + (depth - 1) * isolate.FRAME_META_STRIDE;
                        let ret_dst = isolate.rd64(meta + 8);
                        let ret_pc = isolate.rd64(meta + 0);
                        let caller_env = isolate.rd64(meta + 24);
                        let caller_args = isolate.rd64(meta + 40);
                        let caller_this = isolate.rd64(meta + 48);
                        let caller_clo = isolate.rd64(meta + 56);
                        let caller_depth = isolate.rd64(meta + 64);
                        depth--;
                        frame_ptr = iso.reg_base + depth * isolate.FRAME_STRIDE;
                        cur_env = caller_env; cur_this = caller_this; cur_clo = caller_clo;
                        cur_argc = caller_args; env_depth = caller_depth;
                        reg_set(frame_ptr, ret_dst, rprom);
                        pc = ret_pc;
                        continue
                    }
                }
            }
            if depth == 0 {
                iso.last_status = error_status_from_exc(iso, exc);
                record_loc(iso, unwind_pc);
                return iso.last_status
            }
            let meta = iso.frame_base + (depth - 1) * isolate.FRAME_META_STRIDE;
            let construct_obj = isolate.rd64(meta + 72);
            if value.js_is_handle(construct_obj, value.TAG_PROMISE) {
                // Exception thrown by a Promise executor: reject the promise instead of propagating.
                let cbox = isolate.prom_ctor_box(iso, construct_obj);
                let already = false;
                if cbox != 0 && value.js_is_handle(cbox, value.TAG_ARR) && isolate.arr_len(iso, cbox) >= 2 {
                    already = ops.to_boolean(iso, isolate.arr_get(iso, cbox, 1));
                    if !already { let _ = isolate.arr_set(iso, cbox, 1, value.js_bool(true)); }
                }
                if !already {
                    let _ = isolate.promise_settle(iso, construct_obj, isolate.PROM_REJECTED, exc);
                }
                iso.has_exc = false;
                iso.pending_exc = value.js_undef();
                let ret_pc = isolate.rd64(meta + 0);
                let ret_dst = isolate.rd64(meta + 8);
                let caller_env = isolate.rd64(meta + 24);
                let caller_args = isolate.rd64(meta + 40);
                let caller_this = isolate.rd64(meta + 48);
                let caller_clo = isolate.rd64(meta + 56);
                let caller_depth = isolate.rd64(meta + 64);
                depth--;
                frame_ptr = iso.reg_base + depth * isolate.FRAME_STRIDE;
                cur_env = caller_env; cur_argc = caller_args; cur_this = caller_this; cur_clo = caller_clo; env_depth = caller_depth;
                reg_set(frame_ptr, ret_dst, construct_obj);
                pc = ret_pc;
                continue
            }
            let call_pc = isolate.rd64(meta + 32);
            let ret_pc = isolate.rd64(meta + 0);
            cur_env = isolate.rd64(meta + 24);
            cur_argc = isolate.rd64(meta + 40);
            cur_this = isolate.rd64(meta + 48);
            cur_clo = isolate.rd64(meta + 56);
            env_depth = isolate.rd64(meta + 64);
            depth--;
            frame_ptr = iso.reg_base + depth * isolate.FRAME_STRIDE;
            unwind_pc = call_pc;
            pc = ret_pc;
            continue
        }

        let cur_pc = pc;
        let ins = isolate.rd64(iso.bc_base + pc * 8);
        let op  = ins & 255;
        let dst = (ins >> 8) & 255;
        let a   = (ins >> 16) & 255;
        let b   = (ins >> 24) & 255;
        let imm = (ins >> 32) & 0xffffffff;
        if (imm & 0x80000000) != 0 { imm = imm | -4294967296; }
        pc++;

        if op == compiler.OP_MOVI {
            reg_set(frame_ptr, dst, value.js_from_int(imm));
        } else if op == compiler.OP_MOV {
            reg_set(frame_ptr, dst, reg_get(frame_ptr, a));
        } else if op == compiler.OP_LOAD_CONST {
            reg_set(frame_ptr, dst, isolate.get_const(iso, imm));
        } else if op == compiler.OP_NEW_OBJ {
            let oh = isolate.alloc_obj(iso);
            if !value.js_is_handle(oh, value.TAG_OBJ) {
                iso.last_status = isolate.STATUS_OOM; record_loc(iso, cur_pc); return isolate.STATUS_OOM
            }
            reg_set(frame_ptr, dst, oh);
        } else if op == compiler.OP_GET_PROP {
            let recv = reg_get(frame_ptr, a);
            iso.last_status = isolate.STATUS_OK;
            let pv = 0;
            let ic_hit = false;
            if value.js_is_handle(recv, value.TAG_OBJ) && cur_pc < IC_CAP {
                let enc = IC_SHAPE[cur_pc];
                if enc != 0 {
                    let sid = isolate.obj_shape(iso, recv);
                    if sid >= 0 && sid + 1 == enc && (isolate.obj_flags(iso, recv) & isolate.OBJ_FLAG_DICT) == 0 {
                        pv = isolate.rd64(iso.obj_base + value.js_handle_idx(recv) * isolate.OBJ_STRIDE + 32 + IC_SLOT[cur_pc] * 8);
                        ic_hit = true;
                        IC_HITS++;
                    }
                }
            }
            if !ic_hit {
                IC_MISSES++;
                pv = vm_get_prop(iso, recv, imm, depth);
                if iso.last_status == isolate.STATUS_OK && !iso.has_exc && value.js_is_handle(recv, value.TAG_OBJ)
                    && isolate.obj_class(iso, recv) != isolate.CLS_PROXY && cur_pc < IC_CAP && IC_SHAPE[cur_pc] == 0 {
                    let sid = isolate.obj_shape(iso, recv);
                    if sid >= 0 && (isolate.obj_flags(iso, recv) & isolate.OBJ_FLAG_DICT) == 0 {
                        let loc = isolate.obj_lookup(iso, recv, imm);
                        if loc >= 0 && (isolate.obj_get_own_attrs(iso, recv, imm) & isolate.ATTR_ACCESSOR) == 0 {
                            if IC_USED_N < IC_USED_CAP {
                                IC_USED[IC_USED_N] = cur_pc;
                                IC_USED_N++;
                                IC_SHAPE[cur_pc] = sid + 1;
                                IC_SLOT[cur_pc] = loc;
                            }
                        }
                    }
                }
            }
            if iso.last_status != isolate.STATUS_OK {
                iso.last_status = isolate.STATUS_OK;
                if !iso.has_exc { raise_error_cstr(iso, 1, "Cannot read properties of null or undefined"); }
            } else if !iso.has_exc { reg_set(frame_ptr, dst, pv); }
        } else if op == compiler.OP_SET_PROP {
            let recv = reg_get(frame_ptr, dst);
            let pv = reg_get(frame_ptr, a);
            iso.last_status = isolate.STATUS_OK;
            let set_ok = vm_set_prop(iso, recv, imm, pv, depth);
            if !set_ok {
                iso.last_status = isolate.STATUS_OK;
                if !iso.has_exc && (value.js_is_null(recv) || value.js_is_undef(recv)) { raise_error_cstr(iso, 1, "Cannot set properties of null or undefined"); }
            } else if !iso.has_exc && value.js_is_handle(recv, value.TAG_OBJ)
                && isolate.obj_class(iso, recv) != isolate.CLS_PROXY && cur_pc < IC_CAP && IC_SHAPE[cur_pc] == 0 {
                let sid = isolate.obj_shape(iso, recv);
                let fl = isolate.obj_flags(iso, recv);
                if sid >= 0 && (fl & (isolate.OBJ_FLAG_DICT | isolate.OBJ_FLAG_FROZEN)) == 0 {
                    let loc = isolate.obj_lookup(iso, recv, imm);
                    if loc >= 0 && loc < isolate.OBJ_SLOTS {
                        let attrs = isolate.obj_get_own_attrs(iso, recv, imm);
                        if attrs >= 0 && (attrs & isolate.ATTR_ACCESSOR) == 0 && (attrs & isolate.ATTR_WRITABLE) != 0 {
                            if IC_USED_N < IC_USED_CAP {
                                IC_USED[IC_USED_N] = cur_pc;
                                IC_USED_N++;
                                IC_SHAPE[cur_pc] = sid + 1;
                                IC_SLOT[cur_pc] = loc;
                            }
                        }
                    }
                }
            }
        } else if op == compiler.OP_GET_PROP_DYN {
            let recv = reg_get(frame_ptr, a);
            let keyv = reg_get(frame_ptr, b);
            iso.last_status = isolate.STATUS_OK;
            let pv = 0;
            let ta_handled = false;
            if value.js_is_handle(recv, value.TAG_OBJ) && isolate.obj_class(iso, recv) == isolate.CLS_TYPED_ARRAY && value.js_is_number(keyv) {
                let f = value.js_to_f64(keyv);
                if math.is_finite(f) && f >= 0.0 && f < 2147483647.0 && (f as long as float) == f {
                    pv = builtins.ta_read_index(iso, recv, f as long);
                    ta_handled = true;
                }
            }
            if !ta_handled && (value.js_is_handle(recv, value.TAG_OBJ) || value.js_is_handle(recv, value.TAG_CLOSURE)) {
                let key = vm_key_value(iso, keyv, depth);
                if !iso.has_exc { pv = vm_get_prop(iso, recv, key, depth); }
            } else if !ta_handled { pv = get_elem_value(iso, recv, keyv); }
            if iso.last_status != isolate.STATUS_OK {
                iso.last_status = isolate.STATUS_OK;
                if !iso.has_exc { raise_error_cstr(iso, 1, "Cannot read properties of null or undefined"); }
            } else if !iso.has_exc { reg_set(frame_ptr, dst, pv); }
        } else if op == compiler.OP_SET_PROP_DYN {
            let recv = reg_get(frame_ptr, dst);
            let keyv = reg_get(frame_ptr, a);
            let pv = reg_get(frame_ptr, b);
            iso.last_status = isolate.STATUS_OK;
            let ok = false;
            let ta_handled = false;
            if value.js_is_handle(recv, value.TAG_OBJ) && isolate.obj_class(iso, recv) == isolate.CLS_TYPED_ARRAY && value.js_is_number(keyv) {
                let f = value.js_to_f64(keyv);
                if math.is_finite(f) && f >= 0.0 && f < 2147483647.0 && (f as long as float) == f {
                    ok = builtins.ta_write_index(iso, recv, f as long, pv);
                    ta_handled = true;
                }
            }
            if !ta_handled && (value.js_is_handle(recv, value.TAG_OBJ) || value.js_is_handle(recv, value.TAG_CLOSURE)) {
                let key = vm_key_value(iso, keyv, depth);
                if !iso.has_exc { ok = vm_set_prop(iso, recv, key, pv, depth); }
            } else if !ta_handled { ok = set_elem_value(iso, recv, keyv, pv); }
            if !ok {
                iso.last_status = isolate.STATUS_OK;
                if !iso.has_exc && (value.js_is_null(recv) || value.js_is_undef(recv)) { raise_error_cstr(iso, 1, "Cannot set properties of null or undefined"); }
            }
        } else if op == compiler.OP_DEFINE_DATA {
            let obj = reg_get(frame_ptr, dst);
            if value.js_is_handle(obj, value.TAG_CLOSURE) { obj = isolate.closure_obj(iso, obj); }
            let v = reg_get(frame_ptr, a);
            if !isolate.obj_set_prop_attrs(iso, obj, imm, v, b, 0, 0) {
                raise_error_cstr(iso, 1, "Cannot define property");
            }
        } else if op == compiler.OP_SET_OWN_DATA {
            let obj = reg_get(frame_ptr, dst);
            let v = reg_get(frame_ptr, a);
            let ok = isolate.obj_set_own_raw(iso, obj, imm, v, b, 0, 0);
            if !ok {
                let attrs = isolate.obj_get_own_attrs(iso, obj, imm);
                if attrs >= 0 && (attrs & isolate.ATTR_ACCESSOR) != 0 && (attrs & 4) != 0 {
                    ok = isolate.obj_set_prop_attrs(iso, obj, imm, v, b, 0, 0);
                }
            }
            if !ok { raise_error_cstr(iso, 1, "Cannot define property"); }
        } else if op == compiler.OP_DEFINE_DATA_DYN {
            let obj = reg_get(frame_ptr, dst);
            if value.js_is_handle(obj, value.TAG_CLOSURE) { obj = isolate.closure_obj(iso, obj); }
            let key = vm_key_value(iso, reg_get(frame_ptr, a), depth);
            let v = reg_get(frame_ptr, b);
            let ok2 = (key != -1 && !iso.has_exc) ? isolate.obj_set_own_raw(iso, obj, key, v, imm, 0, 0) : false;
            if !ok2 {
                let attrs2 = isolate.obj_get_own_attrs(iso, obj, key);
                if attrs2 >= 0 && (attrs2 & isolate.ATTR_ACCESSOR) != 0 && (attrs2 & 4) != 0 {
                    ok2 = isolate.obj_set_prop_attrs(iso, obj, key, v, imm, 0, 0);
                }
            }
            if !ok2 { raise_error_cstr(iso, 1, "Cannot define property"); }
        } else if op == compiler.OP_DEFINE_ACCESSOR_DYN {
            let obj = reg_get(frame_ptr, dst);
            if value.js_is_handle(obj, value.TAG_CLOSURE) { obj = isolate.closure_obj(iso, obj); }
            let key = vm_key_value(iso, reg_get(frame_ptr, a), depth);
            let getter = b == 255 ? 0 : reg_get(frame_ptr, b);
            let sreg = (imm >> 8) & 0xff;
            let setter = sreg == 255 ? 0 : reg_get(frame_ptr, sreg);
            let attrs = imm & 0xff;
            if attrs == 0 { attrs = 14; }
            if key != -1 && !iso.has_exc {
                let old_g = isolate.obj_get_own_getter(iso, obj, key);
                let old_s = isolate.obj_get_own_setter(iso, obj, key);
                if getter == 0 && old_g != 0 { isolate.retain_val(iso, old_g); getter = old_g; }
                if setter == 0 && old_s != 0 { isolate.retain_val(iso, old_s); setter = old_s; }
                if !isolate.obj_set_prop_attrs(iso, obj, key, value.js_undef(), attrs, getter, setter) {
                    raise_error_cstr(iso, 1, "Cannot define accessor");
                }
            }
        } else if op == compiler.OP_DEFINE_ACCESSOR {
            let obj = reg_get(frame_ptr, dst);
            if value.js_is_handle(obj, value.TAG_CLOSURE) { obj = isolate.closure_obj(iso, obj); }
            let key = imm & 0xffff;
            let attrs = (imm >> 16) & 0xff;
            if attrs == 0 { attrs = 14; }
            let getter = a == 255 ? 0 : reg_get(frame_ptr, a);
            let setter = b == 255 ? 0 : reg_get(frame_ptr, b);
            let old_g = isolate.obj_get_own_getter(iso, obj, key);
            let old_s = isolate.obj_get_own_setter(iso, obj, key);
            if getter == 0 && old_g != 0 { isolate.retain_val(iso, old_g); getter = old_g; }
            if setter == 0 && old_s != 0 { isolate.retain_val(iso, old_s); setter = old_s; }
            if !isolate.obj_set_prop_attrs(iso, obj, key, value.js_undef(), attrs, getter, setter) {
                raise_error_cstr(iso, 1, "Cannot define accessor");
            }
        } else if op == compiler.OP_DELETE_PROP {
            let recv = reg_get(frame_ptr, a);
            let strict = b != 0;
            let ok = false;
            if value.js_is_handle(recv, value.TAG_OBJ) && isolate.obj_class(iso, recv) == isolate.CLS_PROXY {
                let r = vm_proxy_delete(iso, recv, imm, value.js_undef(), depth);
                if !iso.has_exc { ok = r != 0; }
            } else if value.js_is_null(recv) || value.js_is_undef(recv) {
                raise_error_cstr(iso, 1, "Cannot delete property");
            } else if value.js_is_handle(recv, value.TAG_ARR) {
                ok = true;
                if imm == isolate.ATOM_LENGTH {
                    ok = false;
                } else {
                    let exp = isolate.arr_expando(iso, recv, false);
                    if exp != 0 {
                        let d = isolate.obj_del_prop(iso, exp, imm);
                        if d == 0 || d == -2 { ok = false; }
                    }
                }
            } else if value.js_is_handle(recv, value.TAG_CLOSURE) {
                let sh = isolate.closure_obj(iso, recv);
                if sh == 0 && (isolate.closure_flags(iso, recv) & isolate.CLO_FLAG_NATIVE) != 0 {
                    let is_len = imm == isolate.intern_atom_str(iso, "length");
                    let is_name = imm == isolate.intern_atom_str(iso, "name");
                    if is_len || is_name {
                        let _mv = builtins.native_fn_meta_get(iso, isolate.closure_fn_id(iso, recv), is_len, recv);
                        sh = isolate.closure_obj(iso, recv);
                    }
                }
                ok = true;
                if sh != 0 {
                    let d = isolate.obj_del_prop(iso, sh, imm);
                    if d == 0 || d == -2 { ok = false; }
                }
            } else if value.js_is_handle(recv, value.TAG_PROMISE) {
                ok = true;
                let exp = isolate.prom_expando(iso, recv, false);
                if exp != 0 {
                    let d = isolate.obj_del_prop(iso, exp, imm);
                    if d == 0 || d == -2 { ok = false; }
                }
            } else if !value.js_is_handle(recv, value.TAG_OBJ) {
                ok = true;
            } else {
                let r = isolate.obj_del_prop(iso, recv, imm);
                if r == -2 { raise_error_cstr(iso, 1, "Cannot delete property"); }
                else { ok = r != 0; }
            }
            if !iso.has_exc { delete_apply_result(iso, frame_ptr, dst, ok, strict); }
        } else if op == compiler.OP_DELETE_ELEM {
            let recv = reg_get(frame_ptr, a);
            let keyv = reg_get(frame_ptr, b);
            let strict = imm != 0;
            let ok = false;
            if value.js_is_handle(recv, value.TAG_OBJ) && isolate.obj_class(iso, recv) == isolate.CLS_PROXY {
                let key = vm_key_value(iso, keyv, depth);
                if !iso.has_exc {
                    let r = vm_proxy_delete(iso, recv, key, isolate.key_to_value(iso, key), depth);
                    if !iso.has_exc { ok = r != 0; }
                }
            } else if value.js_is_handle(recv, value.TAG_ARR) {
                let idx = elem_index_from_value(iso, keyv);
                if idx >= 0 {
                    if idx < isolate.arr_len(iso, recv) {
                        ok = isolate.arr_delete_index(iso, recv, idx);
                    } else {
                        ok = true;
                    }
                } else {
                    let key = vm_key_value(iso, keyv, depth);
                    if !iso.has_exc {
                        if key >= 0 && key == isolate.ATOM_LENGTH {
                            ok = false;
                        } else {
                            ok = true;
                            let exp = isolate.arr_expando(iso, recv, false);
                            if exp != 0 {
                                let d = isolate.obj_del_prop(iso, exp, key);
                                if d == 0 || d == -2 { ok = false; }
                            }
                        }
                    }
                }
            } else if value.js_is_null(recv) || value.js_is_undef(recv) {
                raise_error_cstr(iso, 1, "Cannot delete property");
            } else if !value.js_is_handle(recv, value.TAG_OBJ) && !value.js_is_handle(recv, value.TAG_CLOSURE) {
                let _ = vm_key_value(iso, keyv, depth);
                if !iso.has_exc { ok = true; }
            } else if value.js_is_handle(recv, value.TAG_CLOSURE) {
                let key = vm_key_value(iso, keyv, depth);
                if !iso.has_exc {
                    let sh = isolate.closure_obj(iso, recv);
                    if sh == 0 && (isolate.closure_flags(iso, recv) & isolate.CLO_FLAG_NATIVE) != 0 {
                        let is_len = key >= 0 && key == isolate.intern_atom_str(iso, "length");
                        let is_name = key >= 0 && key == isolate.intern_atom_str(iso, "name");
                        if is_len || is_name {
                            let _mv = builtins.native_fn_meta_get(iso, isolate.closure_fn_id(iso, recv), is_len, recv);
                            sh = isolate.closure_obj(iso, recv);
                        }
                    }
                    ok = true;
                    if sh != 0 {
                        let d = isolate.obj_del_prop(iso, sh, key);
                        if d == 0 || d == -2 { ok = false; }
                    }
                }
            } else {
                let key = vm_key_value(iso, keyv, depth);
                if !iso.has_exc {
                    let r = isolate.obj_del_prop(iso, recv, key);
                    if r == -2 { raise_error_cstr(iso, 1, "Cannot delete property"); }
                    else { ok = r != 0; }
                }
            }
            if !iso.has_exc { delete_apply_result(iso, frame_ptr, dst, ok, strict); }
        } else if op == compiler.OP_NEW_ARR {
            let ah = isolate.alloc_arr(iso, imm);
            if !value.js_is_handle(ah, value.TAG_ARR) {
                iso.last_status = isolate.STATUS_OOM; record_loc(iso, cur_pc); return isolate.STATUS_OOM
            }
            reg_set(frame_ptr, dst, ah);
        } else if op == compiler.OP_GET_ELEM {
            let recv = reg_get(frame_ptr, a);
            let idx = reg_get(frame_ptr, b);
            iso.last_status = isolate.STATUS_OK;
            let ev = 0;
            let ta_handled = false;
            if !vm_is_primitive_val(idx) { idx = vm_to_primitive(iso, idx, 2, depth); }
            if !iso.has_exc {
            if value.js_is_handle(recv, value.TAG_OBJ) && isolate.obj_class(iso, recv) == isolate.CLS_TYPED_ARRAY && value.js_is_number(idx) {
                let f = value.js_to_f64(idx);
                if math.is_finite(f) && f >= 0.0 && f < 2147483647.0 && (f as long as float) == f {
                    ev = builtins.ta_read_index(iso, recv, f as long);
                    ta_handled = true;
                }
            }
            if !ta_handled && (value.js_is_handle(recv, value.TAG_OBJ) || value.js_is_handle(recv, value.TAG_CLOSURE)) {
                let key = ops.op_key(iso, idx);
                ev = vm_get_prop(iso, recv, key, depth);
            } else if !ta_handled { ev = get_elem_value(iso, recv, idx); }
            if iso.last_status != isolate.STATUS_OK {
                iso.last_status = isolate.STATUS_OK;
                if !iso.has_exc { raise_error_cstr(iso, 1, "Cannot read properties of null or undefined"); }
            } else if !iso.has_exc { reg_set(frame_ptr, dst, ev); }
            }
        } else if op == compiler.OP_SET_ELEM {
            let recv = reg_get(frame_ptr, dst);
            let idx = reg_get(frame_ptr, a);
            let ev = reg_get(frame_ptr, b);
            iso.last_status = isolate.STATUS_OK;
            let ok = false;
            let ta_handled = false;
            if !vm_is_primitive_val(idx) { idx = vm_to_primitive(iso, idx, 2, depth); }
            if !iso.has_exc {
            if value.js_is_handle(recv, value.TAG_OBJ) && isolate.obj_class(iso, recv) == isolate.CLS_TYPED_ARRAY && value.js_is_number(idx) {
                let f = value.js_to_f64(idx);
                if math.is_finite(f) && f >= 0.0 && f < 2147483647.0 && (f as long as float) == f {
                    ok = builtins.ta_write_index(iso, recv, f as long, ev);
                    ta_handled = true;
                }
            }
            if !ta_handled && (value.js_is_handle(recv, value.TAG_OBJ) || value.js_is_handle(recv, value.TAG_CLOSURE)) {
                let key = ops.op_key(iso, idx);
                ok = vm_set_prop(iso, recv, key, ev, depth);
            } else if !ta_handled { ok = set_elem_value(iso, recv, idx, ev); }
            if !ok {
                iso.last_status = isolate.STATUS_OK;
                if !iso.has_exc && (value.js_is_null(recv) || value.js_is_undef(recv)) { raise_error_cstr(iso, 1, "Cannot set properties of null or undefined"); }
            }
            }
        } else if op == compiler.OP_ARR_PUSH {
            let recv = reg_get(frame_ptr, a);
            let ev = reg_get(frame_ptr, b);
            iso.last_status = isolate.STATUS_OK;
            let nl = isolate.arr_push(iso, recv, ev);
            if nl < 0 { iso.last_status = isolate.STATUS_OK; raise_error_cstr(iso, 1, "Array.prototype.push called on non-array"); }
            else { reg_set(frame_ptr, dst, value.js_from_int(nl)); }
        } else if op == compiler.OP_ARR_SPREAD {
            let arr = reg_get(frame_ptr, dst);
            let src = reg_get(frame_ptr, a);
            if value.js_is_handle(src, value.TAG_ARR) || value.js_is_handle(src, value.TAG_STR) {
                let _ = append_spread(iso, arr, src);
            } else {
                let vals = vm_iterate_strict(iso, src, depth);
                if vals != 0 {
                    let n = isolate.arr_len(iso, vals);
                    for i in 0..n { let _ = isolate.arr_push(iso, arr, isolate.arr_get(iso, vals, i)); }
                    let _ = isolate.release_arr(iso, vals);
                }
            }
        } else if op == compiler.OP_OWN_KEYS {
            let src = reg_get(frame_ptr, a);
            let keys = own_keys_for_in(iso, src);
            if keys == 0 { iso.last_status = isolate.STATUS_OOM; record_loc(iso, cur_pc); return isolate.STATUS_OOM }
            reg_set(frame_ptr, dst, keys);
        } else if op == compiler.OP_COPY_PROPS {
            let obj = reg_get(frame_ptr, dst);
            let src = reg_get(frame_ptr, a);
            copy_data_props(iso, obj, src, depth);
        } else if op == compiler.OP_OBJECT_REST {
            let src = reg_get(frame_ptr, a);
            let excl = reg_get(frame_ptr, b);
            let out = object_rest_build(iso, src, excl, depth);
            if out == 0 {
                if !iso.has_exc {
                    iso.last_status = isolate.STATUS_OOM; record_loc(iso, cur_pc); return isolate.STATUS_OOM
                }
            } else {
                reg_set(frame_ptr, dst, out);
            }
        } else if op == compiler.OP_CHECK_OBJECT_COERCIBLE {
            let v = reg_get(frame_ptr, a);
            if value.js_is_null(v) || value.js_is_undef(v) {
                raise_error_cstr(iso, 1, "Cannot destructure null or undefined");
            }
        } else if op == compiler.OP_GET_ITERATOR {
            let src = reg_get(frame_ptr, a);
            let it = 0;
            if !value.js_is_null(src) && !value.js_is_undef(src) {
                let sym = isolate.intr_get(iso, isolate.INTR_SYMBOL_ITERATOR);
                if sym != 0 {
                    let skey = ops.op_key(iso, sym);
                    let meth = vm_get_prop(iso, src, skey, depth);
                    if !iso.has_exc {
                        if vm_combo_is_callable(iso, meth) {
                            let empty = isolate.alloc_arr(iso, 8);
                            if empty != 0 {
                                let r = invoke_closure(iso, meth, src, empty, depth);
                                let _ = isolate.release_arr(iso, empty);
                                if !iso.has_exc {
                                    if value.js_is_handle(r, value.TAG_OBJ) || value.js_is_handle(r, value.TAG_CLOSURE) || value.js_is_handle(r, value.TAG_ARR) {
                                        it = r;
                                    } else {
                                        raise_error_cstr(iso, 1, "iterator result is not an object");
                                    }
                                }
                            }
                        } else {
                            raise_error_cstr(iso, 1, "value is not iterable");
                        }
                    }
                } else {
                    raise_error_cstr(iso, 1, "value is not iterable");
                }
            } else {
                raise_error_cstr(iso, 1, "Cannot destructure null or undefined");
            }
            if it != 0 && !iso.has_exc { reg_set(frame_ptr, dst, it); }
        } else if op == compiler.OP_CHECK_CALLABLE {
            let v = reg_get(frame_ptr, a);
            if !vm_combo_is_callable(iso, v) {
                raise_error_cstr(iso, 1, "iterator next is not a function");
            }
        } else if op == compiler.OP_ITER_STEP {
            let it = reg_get(frame_ptr, a);
            let nf = reg_get(frame_ptr, b);
            let done_reg = imm;
            if done_reg >= 0 && done_reg < 64 && ops.to_boolean(iso, reg_get(frame_ptr, done_reg)) {
                reg_set(frame_ptr, dst, value.js_undef());
            } else if !vm_combo_is_callable(iso, nf) {
                if done_reg >= 0 && done_reg < 64 { reg_set(frame_ptr, done_reg, value.js_bool(true)); }
                raise_error_cstr(iso, 1, "iterator next is not a function");
            } else {
                let empty = isolate.alloc_arr(iso, 4);
                let res = empty != 0 ? invoke_closure(iso, nf, it, empty, depth) : value.js_undef();
                if empty != 0 { let _ = isolate.release_arr(iso, empty); }
                if iso.has_exc {
                    if done_reg >= 0 && done_reg < 64 { reg_set(frame_ptr, done_reg, value.js_bool(true)); }
                } else if !value.js_is_handle(res, value.TAG_OBJ) && !value.js_is_handle(res, value.TAG_ARR)
                    && !value.js_is_handle(res, value.TAG_CLOSURE) {
                    if done_reg >= 0 && done_reg < 64 { reg_set(frame_ptr, done_reg, value.js_bool(true)); }
                    raise_error_cstr(iso, 1, "iterator result is not an object");
                } else {
                    let dk = isolate.intern_atom_str(iso, "done");
                    let dv = vm_get_prop(iso, res, dk, depth);
                    if iso.has_exc {
                        if done_reg >= 0 && done_reg < 64 { reg_set(frame_ptr, done_reg, value.js_bool(true)); }
                    } else if ops.to_boolean(iso, dv) {
                        if done_reg >= 0 && done_reg < 64 { reg_set(frame_ptr, done_reg, value.js_bool(true)); }
                        reg_set(frame_ptr, dst, value.js_undef());
                    } else {
                        let vk = isolate.intern_atom_str(iso, "value");
                        let vv = vm_get_prop(iso, res, vk, depth);
                        if iso.has_exc {
                            if done_reg >= 0 && done_reg < 64 { reg_set(frame_ptr, done_reg, value.js_bool(true)); }
                        } else {
                            if done_reg >= 0 && done_reg < 64 { reg_set(frame_ptr, done_reg, value.js_bool(false)); }
                            reg_set(frame_ptr, dst, vv);
                        }
                    }
                }
            }
        } else if op == compiler.OP_ITER_CLOSE {
            let it = reg_get(frame_ptr, a);
            let donev = reg_get(frame_ptr, b);
            if !ops.to_boolean(iso, donev) && !value.js_is_null(it) && !value.js_is_undef(it) {
                let rk = isolate.intern_atom_str(iso, "return");
                let rf = vm_get_prop(iso, it, rk, depth);
                if !iso.has_exc && !value.js_is_null(rf) && !value.js_is_undef(rf) {
                    if !vm_combo_is_callable(iso, rf) {
                        raise_error_cstr(iso, 1, "iterator return is not a function");
                    } else {
                        let empty = isolate.alloc_arr(iso, 4);
                        if empty != 0 {
                            let _r = invoke_closure(iso, rf, it, empty, depth);
                            let _ = isolate.release_arr(iso, empty);
                        }
                    }
                }
            }
        } else if op == compiler.OP_ITER_REST {
            let it = reg_get(frame_ptr, a);
            let nf = reg_get(frame_ptr, b);
            let done_reg = imm;
            let out = isolate.alloc_arr(iso, 8);
            if out == 0 { iso.last_status = isolate.STATUS_OOM; record_loc(iso, cur_pc); return isolate.STATUS_OOM }
            let already = done_reg >= 0 && done_reg < 64 && ops.to_boolean(iso, reg_get(frame_ptr, done_reg));
            if !already && !vm_combo_is_callable(iso, nf) {
                if done_reg >= 0 && done_reg < 64 { reg_set(frame_ptr, done_reg, value.js_bool(true)); }
                raise_error_cstr(iso, 1, "iterator next is not a function");
            } else {
                let keep = !already;
                while keep && !iso.has_exc {
                    let empty = isolate.alloc_arr(iso, 4);
                    let res = empty != 0 ? invoke_closure(iso, nf, it, empty, depth) : value.js_undef();
                    if empty != 0 { let _ = isolate.release_arr(iso, empty); }
                    if iso.has_exc {
                        if done_reg >= 0 && done_reg < 64 { reg_set(frame_ptr, done_reg, value.js_bool(true)); }
                        keep = false;
                    } else if !value.js_is_handle(res, value.TAG_OBJ) && !value.js_is_handle(res, value.TAG_ARR)
                        && !value.js_is_handle(res, value.TAG_CLOSURE) {
                        if done_reg >= 0 && done_reg < 64 { reg_set(frame_ptr, done_reg, value.js_bool(true)); }
                        raise_error_cstr(iso, 1, "iterator result is not an object");
                        keep = false;
                    } else {
                        let dk = isolate.intern_atom_str(iso, "done");
                        let dv = vm_get_prop(iso, res, dk, depth);
                        if iso.has_exc {
                            if done_reg >= 0 && done_reg < 64 { reg_set(frame_ptr, done_reg, value.js_bool(true)); }
                            keep = false;
                        } else if ops.to_boolean(iso, dv) {
                            if done_reg >= 0 && done_reg < 64 { reg_set(frame_ptr, done_reg, value.js_bool(true)); }
                            keep = false;
                        } else {
                            let vk = isolate.intern_atom_str(iso, "value");
                            let vv = vm_get_prop(iso, res, vk, depth);
                            if iso.has_exc {
                                if done_reg >= 0 && done_reg < 64 { reg_set(frame_ptr, done_reg, value.js_bool(true)); }
                                keep = false;
                            } else {
                                let _ = isolate.arr_push(iso, out, vv);
                            }
                        }
                    }
                }
            }
            reg_set(frame_ptr, dst, out);
        } else if op == compiler.OP_GET_ASYNC_ITERATOR {
            let src = reg_get(frame_ptr, a);
            let it = 0;
            if value.js_is_handle(src, value.TAG_OBJ) {
                let next_key = isolate.intern_atom_str(iso, "next");
                let nv = get_prop_value(iso, src, next_key);
                let ag = get_prop_value(iso, src, isolate.intern_atom_str(iso, "__async_gen"));
                if value.js_is_handle(nv, value.TAG_CLOSURE) && ops.to_boolean(iso, ag) { it = src; }
                if it == 0 {
                    let asym = isolate.intr_get(iso, isolate.INTR_SYMBOL_ASYNC_ITERATOR);
                    if asym != 0 {
                        let skey = ops.op_key(iso, asym);
                        let meth = vm_get_prop(iso, src, skey, depth);
                        if value.js_is_handle(meth, value.TAG_CLOSURE) && isolate.closure_alive(iso, meth) {
                            let empty = isolate.alloc_arr(iso, 8);
                            let r = invoke_closure(iso, meth, src, empty, depth);
                            let _ = isolate.release_arr(iso, empty);
                            if value.js_is_handle(r, value.TAG_OBJ) || value.js_is_handle(r, value.TAG_CLOSURE) { it = r; }
                        }
                    }
                }
                if it == 0 {
                    let sym = isolate.intr_get(iso, isolate.INTR_SYMBOL_ITERATOR);
                    if sym != 0 {
                        let skey = ops.op_key(iso, sym);
                        let meth = vm_get_prop(iso, src, skey, depth);
                        if value.js_is_handle(meth, value.TAG_CLOSURE) && isolate.closure_alive(iso, meth) {
                            let empty = isolate.alloc_arr(iso, 8);
                            let r = invoke_closure(iso, meth, src, empty, depth);
                            let _ = isolate.release_arr(iso, empty);
                            if value.js_is_handle(r, value.TAG_OBJ) || value.js_is_handle(r, value.TAG_CLOSURE) { it = r; }
                        }
                    }
                }
            } else if value.js_is_handle(src, value.TAG_ARR) || value.js_is_handle(src, value.TAG_STR) {
                it = make_iterator(iso, src);
            }
            if it == 0 && !iso.has_exc { raise_error_cstr(iso, 1, "value is not async iterable"); }
            else if !iso.has_exc { reg_set(frame_ptr, dst, it); }
        } else if op == compiler.OP_ARR_FROM_ITER {
            let src = reg_get(frame_ptr, a);
            let out = vm_iterate_to_array(iso, src, depth);
            if out == 0 { iso.last_status = isolate.STATUS_OOM; record_loc(iso, cur_pc); return isolate.STATUS_OOM }
            reg_set(frame_ptr, dst, out);
        } else if op == compiler.OP_PROMISE_CREATE {
            let ph = isolate.alloc_prom(iso, isolate.PROM_PENDING, 0);
            if ph == 0 { iso.last_status = isolate.STATUS_OOM; record_loc(iso, cur_pc); return isolate.STATUS_OOM }
            reg_set(frame_ptr, dst, ph);
        } else if op == compiler.OP_PROMISE_RESOLVERS {
            let ph = reg_get(frame_ptr, a);
            let rbox = vm_resolver_make_box(iso, ph);
            isolate.prom_set_ctor_box(iso, ph, rbox);
            let res_c = isolate.alloc_closure_flags(iso, isolate.FN_PROM_RESOLVE, rbox, isolate.CLO_FLAG_NATIVE);
            let rej_c = isolate.alloc_closure_flags(iso, isolate.FN_PROM_REJECT, rbox, isolate.CLO_FLAG_NATIVE);
            if res_c == 0 || rej_c == 0 { iso.last_status = isolate.STATUS_OOM; record_loc(iso, cur_pc); return isolate.STATUS_OOM }
            let _ = builtins.init_resolver_closure(iso, res_c, false);
            let _ = builtins.init_resolver_closure(iso, rej_c, true);
            reg_set(frame_ptr, dst, res_c);
            reg_set(frame_ptr, dst + 1, rej_c);
        } else if op == compiler.OP_PROMISE_RESOLVE {
            let v = reg_get(frame_ptr, a);
            let ph = isolate.alloc_prom(iso, isolate.PROM_FULFILLED, v);
            if ph == 0 { iso.last_status = isolate.STATUS_OOM; record_loc(iso, cur_pc); return isolate.STATUS_OOM }
            reg_set(frame_ptr, dst, ph);
        } else if op == compiler.OP_PROMISE_REJECT {
            let v = reg_get(frame_ptr, a);
            let ph = isolate.alloc_prom(iso, isolate.PROM_REJECTED, v);
            if ph == 0 { iso.last_status = isolate.STATUS_OOM; record_loc(iso, cur_pc); return isolate.STATUS_OOM }
            reg_set(frame_ptr, dst, ph);
        } else if op == compiler.OP_PROMISE_THEN {
            let ph = reg_get(frame_ptr, a);
            let on_ful = reg_get(frame_ptr, b);
            let on_rej = reg_get(frame_ptr, imm);
            iso.last_status = isolate.STATUS_OK;
            let next_p = isolate.promise_then(iso, ph, on_ful, on_rej);
            if next_p == 0 { raise_error_cstr(iso, 1, "Promise.prototype.then called on non-promise"); }
            else { reg_set(frame_ptr, dst, next_p); }
        } else if op == compiler.OP_ASYNC_ENTER {
            let ph = isolate.alloc_prom(iso, isolate.PROM_PENDING, 0);
            if ph == 0 { iso.last_status = isolate.STATUS_OOM; record_loc(iso, cur_pc); return isolate.STATUS_OOM }
            reg_set(frame_ptr, compiler.ASYNC_PROM_REG, ph);
        } else if op == compiler.OP_AWAIT {
            let awaited = reg_get(frame_ptr, a);
            let in_gen_body = false;
            if VM_CURRENT_GEN >= 0 {
                let gp0 = iso.gen_base + VM_CURRENT_GEN * isolate.GEN_STRIDE;
                in_gen_body = cur_clo == isolate.rd64(gp0 + GEN_CLOSURE);
            }
            if in_gen_body {
                let gp0 = iso.gen_base + VM_CURRENT_GEN * isolate.GEN_STRIDE;
                if value.js_is_handle(awaited, value.TAG_PROMISE) && isolate.prom_alive(iso, awaited) {
                    let pst = isolate.prom_state(iso, awaited);
                    if pst == isolate.PROM_REJECTED {
                        iso.pending_exc = isolate.prom_value(iso, awaited);
                        iso.has_exc = true;
                    } else if pst == isolate.PROM_FULFILLED {
                        reg_set(frame_ptr, dst, isolate.prom_value(iso, awaited));
                    } else {
                        // Suspend the generator until the awaited promise settles.
                        isolate.wr64(gp0 + GEN_PC, pc);
                        isolate.wr64(gp0 + GEN_DST, dst);
                        isolate.wr64(gp0 + GEN_ENV, cur_env);
                        isolate.wr64(gp0 + GEN_ENV_DEPTH, env_depth);
                        isolate.wr64(gp0 + GEN_THIS, cur_this);
                        isolate.wr64(gp0 + GEN_CLOSURE, cur_clo);
                        isolate.wr64(gp0 + GEN_ARGC, cur_argc);
                        isolate.wr64(gp0 + GEN_STATE, 1);
                        isolate.wr64(gp0 + GEN_FLAGS, 0);
                        isolate.wr64(gp0 + GEN_SUSP_PC, cur_pc);
                        for gi in 0..64 { isolate.wr64(gp0 + GEN_REGS + gi * 8, reg_get(frame_ptr, gi)); }
                        VM_GEN_AWAITING = true;
                        VM_GEN_AWAIT_PROM = awaited;
                        VM_FUEL = fuel;
                        iso.last_status = isolate.STATUS_OK;
                        return isolate.STATUS_OK
                    }
                } else { reg_set(frame_ptr, dst, awaited); }
            } else {
            let rprom = reg_get(frame_ptr, compiler.ASYNC_PROM_REG);
            if depth == 0 && cur_clo == 0 && !(value.js_is_handle(rprom, value.TAG_PROMISE) && isolate.prom_alive(iso, rprom)) {
                rprom = isolate.alloc_prom(iso, isolate.PROM_PENDING, 0);
                if rprom == 0 { iso.last_status = isolate.STATUS_OOM; record_loc(iso, cur_pc); return isolate.STATUS_OOM }
                reg_set(frame_ptr, compiler.ASYNC_PROM_REG, rprom);
                isolate.intr_set(iso, 126, value.js_bool(true));
            }
            if !isolate.promise_await(iso, awaited, rprom, cur_env, cur_pc + 1, dst, frame_ptr, cur_this, cur_clo, cur_argc, env_depth) {
                iso.last_status = isolate.STATUS_OOM;
                record_loc(iso, cur_pc);
                return iso.last_status
            }
            if depth == 0 {
                reg_set(frame_ptr, 0, rprom);
                VM_FUEL = fuel;
                iso.last_status = isolate.STATUS_OK;
                return isolate.STATUS_OK
            }
            let meta = iso.frame_base + (depth - 1) * isolate.FRAME_META_STRIDE;
            let ret_pc = isolate.rd64(meta + 0);
            let ret_dst = isolate.rd64(meta + 8);
            cur_env = isolate.rd64(meta + 24);
            cur_argc = isolate.rd64(meta + 40);
            cur_this = isolate.rd64(meta + 48);
            cur_clo = isolate.rd64(meta + 56);
            env_depth = isolate.rd64(meta + 64);
            depth--;
            frame_ptr = iso.reg_base + depth * isolate.FRAME_STRIDE;
            pc = ret_pc;
            reg_set(frame_ptr, ret_dst, rprom);
            }
        } else if op == compiler.OP_AWAIT_ALWAYS {
            let awaited = reg_get(frame_ptr, a);
            if VM_CURRENT_GEN >= 0 {
                let gp0 = iso.gen_base + VM_CURRENT_GEN * isolate.GEN_STRIDE;
                let waitp = isolate.alloc_prom(iso, isolate.PROM_PENDING, 0);
                if waitp == 0 { iso.last_status = isolate.STATUS_OOM; record_loc(iso, cur_pc); return isolate.STATUS_OOM }
                vm_resolve_promise(iso, waitp, awaited, depth);
                if !iso.has_exc {
                    isolate.wr64(gp0 + GEN_PC, pc);
                    isolate.wr64(gp0 + GEN_DST, dst);
                    isolate.wr64(gp0 + GEN_ENV, cur_env);
                    isolate.wr64(gp0 + GEN_ENV_DEPTH, env_depth);
                    isolate.wr64(gp0 + GEN_THIS, cur_this);
                    isolate.wr64(gp0 + GEN_CLOSURE, cur_clo);
                    isolate.wr64(gp0 + GEN_ARGC, cur_argc);
                    isolate.wr64(gp0 + GEN_STATE, 1);
                    isolate.wr64(gp0 + GEN_FLAGS, 0);
                    isolate.wr64(gp0 + GEN_SUSP_PC, cur_pc);
                    for gi in 0..64 { isolate.wr64(gp0 + GEN_REGS + gi * 8, reg_get(frame_ptr, gi)); }
                    VM_GEN_AWAITING = true;
                    VM_GEN_AWAIT_PROM = waitp;
                    VM_FUEL = fuel;
                    iso.last_status = isolate.STATUS_OK;
                    return isolate.STATUS_OK
                }
            } else {
                reg_set(frame_ptr, dst, awaited);
            }
        } else if op == compiler.OP_PARAM_DONE {
            if VM_PARAM_ONLY && VM_CURRENT_GEN >= 0 {
                let gp = iso.gen_base + VM_CURRENT_GEN * isolate.GEN_STRIDE;
                isolate.wr64(gp + GEN_PC, pc);
                isolate.wr64(gp + GEN_DST, 0);
                isolate.wr64(gp + GEN_ENV, cur_env);
                isolate.wr64(gp + GEN_ENV_DEPTH, env_depth);
                isolate.wr64(gp + GEN_THIS, cur_this);
                isolate.wr64(gp + GEN_CLOSURE, cur_clo);
                isolate.wr64(gp + GEN_ARGC, cur_argc);
                isolate.wr64(gp + GEN_STATE, 1);
                isolate.wr64(gp + GEN_FLAGS, 0);
                isolate.wr64(gp + GEN_SUSP_PC, cur_pc);
                for i in 0..64 { isolate.wr64(gp + GEN_REGS + i * 8, reg_get(frame_ptr, i)); }
                VM_GEN_STOPPED = true;
                VM_GEN_DONE = false;
                VM_FUEL = fuel;
                iso.last_status = isolate.STATUS_OK;
                return isolate.STATUS_OK
            }
        } else if op == compiler.OP_RET || op == compiler.OP_ASYNC_RET || op == compiler.OP_ASYNC_THROW {
            let ret_val = reg_get(frame_ptr, a);
            if op == compiler.OP_ASYNC_RET || op == compiler.OP_ASYNC_THROW {
                let rprom = reg_get(frame_ptr, compiler.ASYNC_PROM_REG);
                let st_settle = op == compiler.OP_ASYNC_RET ? isolate.PROM_FULFILLED : isolate.PROM_REJECTED;
                if op == compiler.OP_ASYNC_RET { vm_resolve_promise(iso, rprom, ret_val, depth); }
                else { let _ = isolate.promise_settle(iso, rprom, st_settle, ret_val); }
                if iso.has_exc {
                    record_loc(iso, cur_pc);
                    return iso.last_status
                }
                ret_val = rprom;
            }
            // Retain the return value so releasing the callee's environment cannot free it.
            isolate.retain_val(iso, ret_val);
            if depth == 0 {
                if VM_CURRENT_GEN >= 0 && op == compiler.OP_RET {
                    let gp = iso.gen_base + VM_CURRENT_GEN * isolate.GEN_STRIDE;
                    isolate.wr64(gp + GEN_STATE, 3);
                    isolate.wr64(gp + GEN_VALUE, ret_val);
                    VM_GEN_STOPPED = true;
                    VM_GEN_DONE = true;
                    VM_GEN_VALUE = ret_val;
                    reg_set(frame_ptr, 0, ret_val);
                    VM_FUEL = fuel;
                    iso.last_status = isolate.STATUS_OK;
                    return isolate.STATUS_OK
                }
                if start_env != 0 && !keep_start_env && cur_env != 0 && cur_env != start_env {
                    let _ = isolate.release_env(iso, cur_env);
                }
                if op == compiler.OP_RET {
                    let top_p = reg_get(frame_ptr, compiler.ASYNC_PROM_REG);
                    if value.js_is_handle(top_p, value.TAG_PROMISE) && isolate.prom_alive(iso, top_p) {
                        vm_resolve_promise(iso, top_p, ret_val, depth);
                        ret_val = top_p;
                    }
                }
                reg_set(frame_ptr, 0, ret_val);
                VM_FUEL = fuel;
                iso.last_status = isolate.STATUS_OK;
                return isolate.STATUS_OK
            }
            let callee_env_h = cur_clo != 0 ? isolate.closure_env(iso, cur_clo) : 0;
            if cur_env != 0 && cur_env != callee_env_h {
                let _ = isolate.release_env(iso, cur_env);
            }
            let meta = iso.frame_base + (depth - 1) * isolate.FRAME_META_STRIDE;
            let construct_obj = isolate.rd64(meta + 72);
            if construct_obj != 0 && op == compiler.OP_RET {
                if value.js_is_handle(construct_obj, value.TAG_PROMISE) {
                    ret_val = construct_obj;
                } else if !(value.js_is_handle(ret_val, value.TAG_OBJ) || value.js_is_handle(ret_val, value.TAG_ARR)
                    || value.js_is_handle(ret_val, value.TAG_CLOSURE) || value.js_is_handle(ret_val, value.TAG_PROMISE)) {
                    ret_val = construct_obj;
                }
            }
            let ret_pc = isolate.rd64(meta + 0);
            let ret_dst = isolate.rd64(meta + 8);
            cur_env = isolate.rd64(meta + 24);
            cur_argc = isolate.rd64(meta + 40);
            cur_this = isolate.rd64(meta + 48);
            cur_clo = isolate.rd64(meta + 56);
            env_depth = isolate.rd64(meta + 64);
            depth--;
            frame_ptr = iso.reg_base + depth * isolate.FRAME_STRIDE;
            reg_set(frame_ptr, ret_dst, ret_val);
            pc = ret_pc;
        } else if op == compiler.OP_ADD {
            let pa = vm_to_primitive(iso, reg_get(frame_ptr, a), 0, depth);
            let pb = vm_to_primitive(iso, reg_get(frame_ptr, b), 0, depth);
            if !iso.has_exc {
                let rv = ops.num_add(iso, pa, pb);
                if iso.last_status != isolate.STATUS_OK { iso.last_status = isolate.STATUS_OK; if !iso.has_exc { raise_error_cstr(iso, 1, "Cannot convert value to string"); } }
                else if !iso.has_exc { reg_set(frame_ptr, dst, rv); }
            }
        } else if op == compiler.OP_SUB {
            let pa = vm_to_primitive(iso, reg_get(frame_ptr, a), 1, depth);
            let pb = vm_to_primitive(iso, reg_get(frame_ptr, b), 1, depth);
            if !iso.has_exc { reg_set(frame_ptr, dst, ops.num_sub(iso, pa, pb)); }
        } else if op == compiler.OP_INC {
            let pa = vm_to_primitive(iso, reg_get(frame_ptr, a), 1, depth);
            if !iso.has_exc { reg_set(frame_ptr, dst, ops.inc(iso, pa)); }
        } else if op == compiler.OP_DEC {
            let pa = vm_to_primitive(iso, reg_get(frame_ptr, a), 1, depth);
            if !iso.has_exc { reg_set(frame_ptr, dst, ops.dec(iso, pa)); }
        } else if op == compiler.OP_MUL {
            let pa = vm_to_primitive(iso, reg_get(frame_ptr, a), 1, depth);
            let pb = vm_to_primitive(iso, reg_get(frame_ptr, b), 1, depth);
            if !iso.has_exc { reg_set(frame_ptr, dst, ops.num_mul(iso, pa, pb)); }
        } else if op == compiler.OP_DIV {
            let pa = vm_to_primitive(iso, reg_get(frame_ptr, a), 1, depth);
            let pb = vm_to_primitive(iso, reg_get(frame_ptr, b), 1, depth);
            if !iso.has_exc { reg_set(frame_ptr, dst, ops.num_div(iso, pa, pb)); }
        } else if op == compiler.OP_MOD {
            let pa = vm_to_primitive(iso, reg_get(frame_ptr, a), 1, depth);
            let pb = vm_to_primitive(iso, reg_get(frame_ptr, b), 1, depth);
            if !iso.has_exc { reg_set(frame_ptr, dst, ops.num_mod(iso, pa, pb)); }
        } else if op == compiler.OP_POW {
            let pa = vm_to_primitive(iso, reg_get(frame_ptr, a), 1, depth);
            let pb = vm_to_primitive(iso, reg_get(frame_ptr, b), 1, depth);
            if !iso.has_exc { reg_set(frame_ptr, dst, ops.num_pow(iso, pa, pb)); }
        } else if op == compiler.OP_NEG {
            let pa = vm_to_primitive(iso, reg_get(frame_ptr, a), 1, depth);
            if !iso.has_exc { reg_set(frame_ptr, dst, ops.num_neg(iso, pa)); }
        } else if op == compiler.OP_NOT {
            reg_set(frame_ptr, dst, value.js_bool(!ops.to_boolean(iso, reg_get(frame_ptr, a))));
        } else if op == compiler.OP_BAND {
            let pa = vm_to_primitive(iso, reg_get(frame_ptr, a), 1, depth);
            let pb = vm_to_primitive(iso, reg_get(frame_ptr, b), 1, depth);
            if !iso.has_exc { reg_set(frame_ptr, dst, ops.bit_and(iso, pa, pb)); }
        } else if op == compiler.OP_BOR {
            let pa = vm_to_primitive(iso, reg_get(frame_ptr, a), 1, depth);
            let pb = vm_to_primitive(iso, reg_get(frame_ptr, b), 1, depth);
            if !iso.has_exc { reg_set(frame_ptr, dst, ops.bit_or(iso, pa, pb)); }
        } else if op == compiler.OP_BXOR {
            let pa = vm_to_primitive(iso, reg_get(frame_ptr, a), 1, depth);
            let pb = vm_to_primitive(iso, reg_get(frame_ptr, b), 1, depth);
            if !iso.has_exc { reg_set(frame_ptr, dst, ops.bit_xor(iso, pa, pb)); }
        } else if op == compiler.OP_BNOT {
            let pa = vm_to_primitive(iso, reg_get(frame_ptr, a), 1, depth);
            if !iso.has_exc { reg_set(frame_ptr, dst, ops.bit_not(iso, pa)); }
        } else if op == compiler.OP_SHL {
            let pa = vm_to_primitive(iso, reg_get(frame_ptr, a), 1, depth);
            let pb = vm_to_primitive(iso, reg_get(frame_ptr, b), 1, depth);
            if !iso.has_exc { reg_set(frame_ptr, dst, ops.bit_shl(iso, pa, pb)); }
        } else if op == compiler.OP_SHR {
            let pa = vm_to_primitive(iso, reg_get(frame_ptr, a), 1, depth);
            let pb = vm_to_primitive(iso, reg_get(frame_ptr, b), 1, depth);
            if !iso.has_exc { reg_set(frame_ptr, dst, ops.bit_shr(iso, pa, pb)); }
        } else if op == compiler.OP_USHR {
            let pa = vm_to_primitive(iso, reg_get(frame_ptr, a), 1, depth);
            let pb = vm_to_primitive(iso, reg_get(frame_ptr, b), 1, depth);
            if !iso.has_exc { reg_set(frame_ptr, dst, ops.bit_ushr(iso, pa, pb)); }
        } else if op == compiler.OP_TO_NUMBER {
            let pa = vm_to_primitive(iso, reg_get(frame_ptr, a), 1, depth);
            if !iso.has_exc { reg_set(frame_ptr, dst, ops.to_number(iso, pa)); }
        } else if op == compiler.OP_TO_STRING {
            let pa = vm_to_primitive(iso, reg_get(frame_ptr, a), 2, depth);
            if !iso.has_exc {
                let sh = ops.to_string(iso, pa);
                reg_set(frame_ptr, dst, sh);
            }
        } else if op == compiler.OP_EQ {
            reg_set(frame_ptr, dst, value.js_bool(ops.strict_eq(iso, reg_get(frame_ptr, a), reg_get(frame_ptr, b))));
        } else if op == compiler.OP_NE {
            reg_set(frame_ptr, dst, value.js_bool(!ops.strict_eq(iso, reg_get(frame_ptr, a), reg_get(frame_ptr, b))));
        } else if op == compiler.OP_LOOSE_EQ {
            let va = reg_get(frame_ptr, a); let vb = reg_get(frame_ptr, b);
            let ap = vm_is_primitive_val(va); let bp = vm_is_primitive_val(vb);
            let pa = va; let pb = vb;
            if !ap && bp { pa = vm_to_primitive(iso, va, 0, depth); }
            else if ap && !bp { pb = vm_to_primitive(iso, vb, 0, depth); }
            if !iso.has_exc { reg_set(frame_ptr, dst, value.js_bool(ops.loose_eq(iso, pa, pb))); }
        } else if op == compiler.OP_LOOSE_NE {
            let va = reg_get(frame_ptr, a); let vb = reg_get(frame_ptr, b);
            let ap = vm_is_primitive_val(va); let bp = vm_is_primitive_val(vb);
            let pa = va; let pb = vb;
            if !ap && bp { pa = vm_to_primitive(iso, va, 0, depth); }
            else if ap && !bp { pb = vm_to_primitive(iso, vb, 0, depth); }
            if !iso.has_exc { reg_set(frame_ptr, dst, value.js_bool(!ops.loose_eq(iso, pa, pb))); }
        } else if op == compiler.OP_LT {
            let pa = vm_to_primitive(iso, reg_get(frame_ptr, a), 1, depth);
            let pb = vm_to_primitive(iso, reg_get(frame_ptr, b), 1, depth);
            if !iso.has_exc { reg_set(frame_ptr, dst, value.js_bool(ops.cmp_lt(iso, pa, pb))); }
        } else if op == compiler.OP_LE {
            let pa = vm_to_primitive(iso, reg_get(frame_ptr, a), 1, depth);
            let pb = vm_to_primitive(iso, reg_get(frame_ptr, b), 1, depth);
            if !iso.has_exc { reg_set(frame_ptr, dst, value.js_bool(ops.cmp_le(iso, pa, pb))); }
        } else if op == compiler.OP_GT {
            let pa = vm_to_primitive(iso, reg_get(frame_ptr, a), 1, depth);
            let pb = vm_to_primitive(iso, reg_get(frame_ptr, b), 1, depth);
            if !iso.has_exc { reg_set(frame_ptr, dst, value.js_bool(ops.cmp_gt(iso, pa, pb))); }
        } else if op == compiler.OP_GE {
            let pa = vm_to_primitive(iso, reg_get(frame_ptr, a), 1, depth);
            let pb = vm_to_primitive(iso, reg_get(frame_ptr, b), 1, depth);
            if !iso.has_exc { reg_set(frame_ptr, dst, value.js_bool(ops.cmp_ge(iso, pa, pb))); }
        } else if op == compiler.OP_TYPEOF {
            let tv = reg_get(frame_ptr, a);
            if value.js_is_handle(tv, value.TAG_OBJ) && isolate.obj_class(iso, tv) == isolate.CLS_PROXY {
                let parts = proxy_parts(iso, tv);
                let tg = parts != 0 ? isolate.arr_get(iso, parts, 0) : value.js_undef();
                let sh = value.js_is_handle(tg, value.TAG_CLOSURE) ? isolate.alloc_str_from_y(iso, "function", true) : isolate.alloc_str_from_y(iso, "object", true);
                reg_set(frame_ptr, dst, sh);
            } else {
                let sh = ops.type_of(iso, reg_get(frame_ptr, a));
                reg_set(frame_ptr, dst, sh);
            }
        } else if op == compiler.OP_INSTANCEOF {
            let v = reg_get(frame_ptr, a);
            let ctor = reg_get(frame_ptr, b);
            reg_set(frame_ptr, dst, value.js_bool(isolate.obj_instanceof(iso, v, ctor)));
        } else if op == compiler.OP_IN {
            let keyv = reg_get(frame_ptr, a);
            let obj = reg_get(frame_ptr, b);
            if value.js_is_null(obj) || value.js_is_undef(obj) {
                raise_error_cstr(iso, 1, "Cannot use 'in' operator");
            } else {
                let key = vm_key_value(iso, keyv, depth);
                if !iso.has_exc { let found = vm_has_prop(iso, obj, key, isolate.key_to_value(iso, key), depth);
                    reg_set(frame_ptr, dst, value.js_bool(found)); }
            }
        } else if op == compiler.OP_JZ {
            if !ops.to_boolean(iso, reg_get(frame_ptr, a)) { pc = imm; }
        } else if op == compiler.OP_JNZ {
            if ops.to_boolean(iso, reg_get(frame_ptr, a)) { pc = imm; }
        } else if op == compiler.OP_JNULLISH {
            let v = reg_get(frame_ptr, a);
            if value.js_is_null(v) || value.js_is_undef(v) { pc = imm; }
        } else if op == compiler.OP_JNNULLISH {
            let v = reg_get(frame_ptr, a);
            if !(value.js_is_null(v) || value.js_is_undef(v)) { pc = imm; }
        } else if op == compiler.OP_JMP {
            fuel--;
            if fuel <= 0 {
                iso.last_status = isolate.STATUS_TIMEOUT;
                record_loc(iso, cur_pc);
                return isolate.STATUS_TIMEOUT
            }
            pc = imm;
        } else if op == compiler.OP_NEW_ENV {
            let env_h = isolate.alloc_env(iso, cur_env);
            if env_h == 0 {
                iso.last_status = isolate.STATUS_OOM; record_loc(iso, cur_pc); return isolate.STATUS_OOM
            }
            cur_env = env_h;
            env_depth++;
        } else if op == compiler.OP_POP_ENV {
            if cur_env != 0 {
                let parent = isolate.env_parent(iso, cur_env);
                let _ = isolate.release_env(iso, cur_env);
                if parent != 0 { cur_env = parent; }
                if env_depth > 0 { env_depth--; }
            }
        } else if op == compiler.OP_POP_ENV_KEEP {
            if cur_env != 0 {
                let parent = isolate.env_parent(iso, cur_env);
                if parent != 0 { cur_env = parent; }
                if env_depth > 0 { env_depth--; }
            }
        } else if op == compiler.OP_RELEASE_REG {
            let rv = reg_get(frame_ptr, a);
            reg_set(frame_ptr, a, value.js_undef());
            isolate.release_val(iso, rv);
        } else if op == compiler.OP_INIT_TDZ {
            isolate.env_set(iso, cur_env, a, b, value.js_tdz());
        } else if op == compiler.OP_INIT_BIND {
            isolate.env_set(iso, cur_env, a, b, reg_get(frame_ptr, dst));
        } else if op == compiler.OP_LOAD_ENV {
            let v = isolate.env_get(iso, cur_env, a, b);
            if value.js_is_tdz(v) {
                raise_error_cstr(iso, 4, "Cannot access lexical binding before initialization");
            } else {
                reg_set(frame_ptr, dst, v);
            }
        } else if op == compiler.OP_STORE_ENV {
            let old = isolate.env_get(iso, cur_env, a, b);
            if value.js_is_tdz(old) {
                raise_error_cstr(iso, 4, "Cannot access lexical binding before initialization");
            } else {
                isolate.env_set(iso, cur_env, a, b, reg_get(frame_ptr, dst));
            }
        } else if op == compiler.OP_LOAD_GLOBAL || op == compiler.OP_LOAD_GLOBAL_SOFT {
            let atom = imm;
            let g = isolate.intr_get(iso, isolate.INTR_GLOBAL);
            let v = value.js_undef();
            if g != 0 { v = isolate.obj_get_prop(iso, g, atom); }
            if op == compiler.OP_LOAD_GLOBAL && value.js_is_undef(v) && g != 0 && !isolate.obj_has_prop(iso, g, atom) {
                raise_error_cstr(iso, 4, "Identifier is not defined");
            } else { reg_set(frame_ptr, dst, v); }
        } else if op == compiler.OP_SET_GLOBAL {
            if !global_set(iso, imm, reg_get(frame_ptr, dst)) {
                raise_error_cstr(iso, 4, "Cannot assign to global");
            }
        } else if op == compiler.OP_SET_GLOBAL_STRICT {
            let g = isolate.intr_get(iso, isolate.INTR_GLOBAL);
            let atom = imm;
            let v = reg_get(frame_ptr, a);
            if g != 0 && !isolate.obj_has_prop(iso, g, atom) {
                raise_error_cstr(iso, 4, "Identifier is not defined");
            } else if !iso.has_exc && g != 0 {
                let _ = isolate.obj_set_prop(iso, g, atom, v);
            }
        } else if op == compiler.OP_MAKE_CLOSURE {
            let ch = make_closure_from_fn(iso, imm, cur_env, 0);
            if ch == 0 { iso.last_status = isolate.STATUS_OOM; record_loc(iso, cur_pc); return isolate.STATUS_OOM }
            reg_set(frame_ptr, dst, ch);
        } else if op == compiler.OP_MAKE_ARROW {
            let ch = make_closure_from_fn(iso, imm, cur_env, isolate.CLO_FLAG_ARROW);
            if ch == 0 { iso.last_status = isolate.STATUS_OOM; record_loc(iso, cur_pc); return isolate.STATUS_OOM }
            isolate.closure_set_arrow_this(iso, ch, cur_this);
            reg_set(frame_ptr, dst, ch);
        } else if op == compiler.OP_EVAL_GUARD {
            if a != 0 { VM_EVAL_FORBID_ATOM = imm; }
            else { VM_EVAL_FORBID_ATOM = -1; }
        } else if op == compiler.OP_PUSH_WITH {
            let wv = reg_get(frame_ptr, a);
            if value.js_is_null(wv) || value.js_is_undef(wv) {
                raise_error_cstr(iso, 1, "Cannot convert undefined or null to object");
            } else if VM_WITH_TOP >= 64 {
                raise_error_cstr(iso, 2, "with statement nesting too deep");
            } else {
                VM_WITH_STACK[VM_WITH_TOP] = wv;
                VM_WITH_TOP++;
            }
        } else if op == compiler.OP_POP_WITH {
            if VM_WITH_TOP > 0 { VM_WITH_TOP--; VM_WITH_STACK[VM_WITH_TOP] = 0; }
        } else if op == compiler.OP_WITH_LOOKUP {
            let found_w = false;
            let val_w = value.js_undef();
            let wi = VM_WITH_TOP - 1;
            let sym_unscop = isolate.intr_get(iso, isolate.INTR_SYMBOL_UNSCOPABLES);
            let unscop_key = ops.op_key(iso, sym_unscop);
            while wi >= 0 && !iso.has_exc {
                let wobj = VM_WITH_STACK[wi];
                if value.js_is_handle(wobj, value.TAG_OBJ) && isolate.obj_has_prop(iso, wobj, imm) {
                    let blocked = false;
                    let unscop = vm_get_prop(iso, wobj, unscop_key, depth);
                    if !iso.has_exc && (value.js_is_handle(unscop, value.TAG_OBJ) || value.js_is_handle(unscop, value.TAG_ARR) || value.js_is_handle(unscop, value.TAG_CLOSURE)) {
                        let bv = vm_get_prop(iso, unscop, imm, depth);
                        if !iso.has_exc && ops.to_boolean(iso, bv) { blocked = true; }
                    }
                    if !iso.has_exc && !blocked {
                        val_w = vm_get_prop(iso, wobj, imm, depth);
                        found_w = true;
                        break
                    }
                }
                wi--;
            }
            reg_set(frame_ptr, dst, value.js_bool(found_w));
            if found_w { reg_set(frame_ptr, a, val_w); }
        } else if op == compiler.OP_WITH_STORE {
            let found_w = false;
            let wval = reg_get(frame_ptr, a);
            let wi = VM_WITH_TOP - 1;
            let sym_unscop = isolate.intr_get(iso, isolate.INTR_SYMBOL_UNSCOPABLES);
            let unscop_key = ops.op_key(iso, sym_unscop);
            while wi >= 0 && !iso.has_exc {
                let wobj = VM_WITH_STACK[wi];
                if value.js_is_handle(wobj, value.TAG_OBJ) && isolate.obj_has_prop(iso, wobj, imm) {
                    let blocked = false;
                    let unscop = vm_get_prop(iso, wobj, unscop_key, depth);
                    if !iso.has_exc && (value.js_is_handle(unscop, value.TAG_OBJ) || value.js_is_handle(unscop, value.TAG_ARR) || value.js_is_handle(unscop, value.TAG_CLOSURE)) {
                        let bv = vm_get_prop(iso, unscop, imm, depth);
                        if !iso.has_exc && ops.to_boolean(iso, bv) { blocked = true; }
                    }
                    if !iso.has_exc && !blocked {
                        let _ = vm_set_prop(iso, wobj, imm, wval, depth);
                        found_w = true;
                        break
                    }
                }
                wi--;
            }
            reg_set(frame_ptr, dst, value.js_bool(found_w));
        } else if op == compiler.OP_SET_FN_NAME {
            let v = reg_get(frame_ptr, a);
            if value.js_is_handle(v, value.TAG_CLOSURE) && isolate.closure_alive(iso, v) && imm >= 0 {
                let sh = isolate.closure_obj(iso, v);
                if !value.js_is_handle(sh, value.TAG_OBJ) { sh = isolate.closure_ensure_own_obj(iso, v); }
                if value.js_is_handle(sh, value.TAG_OBJ) {
                    let ns = isolate.atom_str(iso, imm);
                    if ns != 0 {
                        let nk = isolate.intern_atom_str(iso, "name");
                        let skip = false;
                        if isolate.obj_has_own(iso, sh, nk) {
                            let cv = isolate.obj_get_prop(iso, sh, nk);
                            if !value.js_is_handle(cv, value.TAG_STR) || isolate.str_u16_len(iso, cv) != 0 { skip = true; }
                        }
                        if !skip {
                            let _ = isolate.obj_set_prop_attrs(iso, sh, nk, ns, 4, 0, 0);
                        }
                    }
                }
            }
        } else if op == compiler.OP_THIS {
            reg_set(frame_ptr, dst, cur_this);
        } else if op == compiler.OP_UNDEF {
            reg_set(frame_ptr, dst, value.js_undef());
        } else if op == compiler.OP_NOT_UNDEF {
            reg_set(frame_ptr, dst, value.js_bool(reg_get(frame_ptr, a) != value.js_undef()));
        } else if op == compiler.OP_CREATE_ARGUMENTS {
            let ar = isolate.alloc_arr(iso, cur_argc < 8 ? 8 : cur_argc);
            if ar == 0 { iso.last_status = isolate.STATUS_OOM; record_loc(iso, cur_pc); return isolate.STATUS_OOM }
            for i in 0..cur_argc { let _ = isolate.arr_push(iso, ar, reg_get(frame_ptr, 1 + i)); }
            let aexp = isolate.arr_expando(iso, ar, true);
            if aexp != 0 {
                let _ = isolate.obj_set_prop_attrs(iso, aexp, isolate.intern_atom_str(iso, "__is_arguments"), value.js_bool(true), 5, 0, 0);
                let cf = cur_clo != 0 ? isolate.closure_flags(iso, cur_clo) : 0;
                if cur_clo != 0 && (cf & isolate.CLO_FLAG_STRICT) != 0 {
                    let g = isolate.alloc_closure_flags(iso, native_ids.N_THROW_CALLEE_GETTER, 0, isolate.CLO_FLAG_NATIVE);
                    if g != 0 {
                        let _ = isolate.obj_set_prop_attrs(iso, aexp, isolate.intern_atom_str(iso, "callee"), value.js_undef(), 12, g, 0);
                        let _ = isolate.release_closure(iso, g);
                    }
                } else if cur_clo != 0 {
                    let _ = isolate.obj_set_prop_attrs(iso, aexp, isolate.intern_atom_str(iso, "callee"), cur_clo, 5, 0, 0);
                }
            }
            reg_set(frame_ptr, dst, ar);
        } else if op == compiler.OP_MAP_ARGUMENTS {
            let ar = reg_get(frame_ptr, dst);
            if a < cur_argc && cur_env != 0 {
                if !isolate.arguments_map_add(iso, ar, cur_env, a, b, cur_argc) {
                    iso.last_status = isolate.STATUS_OOM;
                    record_loc(iso, cur_pc);
                    return isolate.STATUS_OOM
                }
            }
        } else if op == compiler.OP_ARRAY_SLICE {
            let src = reg_get(frame_ptr, a);
            let startv = b == 255 ? value.js_from_int(imm) : reg_get(frame_ptr, b);
            let start = value.js_as_int(ops.to_number(iso, startv));
            let sl = make_array_slice(iso, src, start);
            if sl == 0 { iso.last_status = isolate.STATUS_OOM; record_loc(iso, cur_pc); return isolate.STATUS_OOM }
            reg_set(frame_ptr, dst, sl);
        } else if op == compiler.OP_PACK_REST {
            let ar = isolate.alloc_arr(iso, 8);
            if ar == 0 { iso.last_status = isolate.STATUS_OOM; record_loc(iso, cur_pc); return isolate.STATUS_OOM }
            for i in imm..cur_argc { let _ = isolate.arr_push(iso, ar, reg_get(frame_ptr, 1 + i)); }
            reg_set(frame_ptr, dst, ar);
        } else if op == compiler.OP_PACK_REST_ARR {
            let argarr = reg_get(frame_ptr, a);
            let start = value.js_as_int(ops.to_number(iso, reg_get(frame_ptr, b)));
            let sl = make_array_slice(iso, argarr, start);
            reg_set(frame_ptr, dst, sl);
        } else if op == compiler.OP_SET_PROTO {
            let obj = reg_get(frame_ptr, dst);
            let proto = reg_get(frame_ptr, a);
            if value.js_is_handle(obj, value.TAG_CLOSURE) {
                isolate.closure_set_parent(iso, obj, proto);
            } else if !isolate.obj_set_proto(iso, obj, proto) {
                raise_error_cstr(iso, 1, "Cannot set prototype");
            }
        } else if op == compiler.OP_GET_PROTO {
            let obj = reg_get(frame_ptr, a);
            let p = value.js_null();
            if value.js_is_handle(obj, value.TAG_ARR) { p = isolate.intr_get(iso, isolate.INTR_ARR_PROTO); }
            else if value.js_is_handle(obj, value.TAG_OBJ) { p = isolate.obj_proto(iso, obj); }
            else if value.js_is_handle(obj, value.TAG_CLOSURE) {
                let par = isolate.closure_parent(iso, obj);
                if par != 0 { p = par; }
                else {
                    let sh = isolate.closure_obj(iso, obj);
                    if sh != 0 { p = isolate.obj_proto(iso, sh); }
                }
            }
            reg_set(frame_ptr, dst, p);
        } else if op == compiler.OP_YIELD_STAR {
            let val = reg_get(frame_ptr, a);
            let gp = (VM_CURRENT_GEN >= 0) ? (iso.gen_base + VM_CURRENT_GEN * isolate.GEN_STRIDE) : 0;
            if gp == 0 {
                raise_error_cstr(iso, 1, "yield* outside generator");
            } else {
                let flags = isolate.rd64(gp + GEN_FLAGS);
                let kind = flags & GF_KIND_MASK;
                let phase = (flags >> GF_PHASE_SHIFT) & GF_PHASE_MASK;
                let rmode = (flags >> GF_RESUME_SHIFT) & GF_KIND_MASK;
                let first_call = false;
                let is_async_gen = (isolate.closure_flags(iso, cur_clo) & isolate.CLO_FLAG_ASYNC) != 0;
                if kind == 0 {
                    first_call = true;
                    let src0 = 0;
                    let k0 = 0;
                    if value.js_is_handle(val, value.TAG_ARR) || value.js_is_handle(val, value.TAG_STR) {
                        src0 = val; k0 = GF_KIND_SEQ;
                    } else if is_async_gen {
                        src0 = vm_get_async_iterator(iso, val, depth);
                        k0 = GF_KIND_ASYNC_ITER;
                    } else {
                        src0 = vm_get_iterator(iso, val, depth);
                        k0 = GF_KIND_ITER;
                        if src0 == 0 && !iso.has_exc { raise_error_cstr(iso, 1, "value is not iterable"); }
                    }
                    if !iso.has_exc {
                        isolate.wr64(gp + 96, src0);
                        isolate.wr64(gp + 104, 0);
                        isolate.wr64(gp + GEN_SUSP_PC, cur_pc);
                        kind = k0; phase = GF_PHASE_YIELDED; rmode = 0;
                        isolate.wr64(gp + GEN_FLAGS, kind | (phase << GF_PHASE_SHIFT));
                    }
                }
                if !iso.has_exc {
                    let outcome = 0;
                    let out_val = value.js_undef();
                    let await_prom = 0;
                    let await_phase = 0;
                    if kind == GF_KIND_SEQ {
                        if phase == GF_PHASE_AWAIT_YIELD {
                            outcome = 1; out_val = val;
                        } else if phase >= GF_PHASE_AWAIT_NEXT {
                            isolate.wr64(gp + GEN_FLAGS, kind | (GF_PHASE_YIELDED << GF_PHASE_SHIFT));
                        } else if rmode == 1 {
                            outcome = 3; out_val = val;
                        } else if rmode == 2 {
                            raise_error_cstr(iso, 1, "iterator does not have a throw method");
                        } else {
                            let src = isolate.rd64(gp + 96);
                            let idxv = isolate.rd64(gp + 104);
                            let len = 0;
                            if value.js_is_handle(src, value.TAG_ARR) { len = isolate.arr_len(iso, src); }
                            else if value.js_is_handle(src, value.TAG_STR) { len = isolate.str_u16_len(iso, src); }
                            if idxv >= len {
                                outcome = 2; out_val = value.js_undef();
                            } else {
                                let item = value.js_undef();
                                if value.js_is_handle(src, value.TAG_ARR) { item = isolate.arr_get(iso, src, idxv); }
                                else { item = char_unit_string(iso, isolate.str_char_code_at(iso, src, idxv)); }
                                isolate.wr64(gp + 104, idxv + 1);
                                outcome = 1; out_val = item;
                            }
                        }
                        if outcome == 1 && is_async_gen && phase != GF_PHASE_AWAIT_YIELD {
                            let ap = vm_yield_star_make_await(iso, out_val, depth);
                            if ap != 0 { await_prom = ap; await_phase = GF_PHASE_AWAIT_YIELD; }
                        }
                    } else if phase >= GF_PHASE_AWAIT_NEXT {
                        if phase == GF_PHASE_AWAIT_RETURN_UNDEF {
                            outcome = 3; out_val = val;
                        } else if phase == GF_PHASE_AWAIT_CLOSE {
                            raise_error_cstr(iso, 1, "iterator does not have a throw method");
                        } else if !(value.js_is_handle(val, value.TAG_OBJ) || value.js_is_handle(val, value.TAG_ARR) || value.js_is_handle(val, value.TAG_CLOSURE)) {
                            raise_error_cstr(iso, 1, "iterator result is not an object");
                        } else {
                            let donev = vm_get_prop(iso, val, isolate.intern_atom_str(iso, "done"), depth);
                            if !iso.has_exc {
                                let itemv = vm_get_prop(iso, val, isolate.intern_atom_str(iso, "value"), depth);
                                if !iso.has_exc {
                                    if ops.to_boolean(iso, donev) {
                                        if phase == GF_PHASE_AWAIT_RETURN { outcome = 3; out_val = itemv; }
                                        else { outcome = 2; out_val = itemv; }
                                    } else { outcome = 1; out_val = itemv; }
                                }
                            }
                        }
                    } else {
                        let it = isolate.rd64(gp + 96);
                        if rmode == 0 {
                            let nextfn = isolate.rd64(gp + 104);
                            if nextfn == 0 {
                                nextfn = vm_iter_method(iso, it, "next", depth);
                                if !iso.has_exc && nextfn != 0 { isolate.wr64(gp + 104, nextfn); }
                            }
                            if !iso.has_exc && nextfn == 0 { raise_error_cstr(iso, 1, "iterator next is not a function"); }
                            if !iso.has_exc {
                                let sent0 = first_call ? value.js_undef() : val;
                                let rawres = vm_iter_invoke(iso, it, nextfn, true, sent0, depth);
                                if !iso.has_exc {
                                    if value.js_is_handle(rawres, value.TAG_PROMISE) && isolate.prom_alive(iso, rawres) {
                                        let pst = isolate.prom_state(iso, rawres);
                                        if pst == isolate.PROM_FULFILLED { rawres = isolate.prom_value(iso, rawres); }
                                        else if pst == isolate.PROM_REJECTED {
                                            iso.pending_exc = isolate.prom_value(iso, rawres);
                                            iso.has_exc = true;
                                        } else { await_prom = rawres; await_phase = GF_PHASE_AWAIT_NEXT; }
                                    }
                                    if await_prom == 0 && !iso.has_exc && is_async_gen {
                                        await_prom = vm_yield_star_make_await(iso, rawres, depth);
                                        await_phase = GF_PHASE_AWAIT_NEXT;
                                    }
                                    if await_prom == 0 && !iso.has_exc {
                                        if !(value.js_is_handle(rawres, value.TAG_OBJ) || value.js_is_handle(rawres, value.TAG_ARR) || value.js_is_handle(rawres, value.TAG_CLOSURE)) {
                                            raise_error_cstr(iso, 1, "iterator result is not an object");
                                        } else {
                                            let donev = vm_get_prop(iso, rawres, isolate.intern_atom_str(iso, "done"), depth);
                                            if !iso.has_exc {
                                                let itemv = vm_get_prop(iso, rawres, isolate.intern_atom_str(iso, "value"), depth);
                                                if !iso.has_exc {
                                                    if ops.to_boolean(iso, donev) { outcome = 2; out_val = itemv; }
                                                    else { outcome = 1; out_val = itemv; }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        } else if rmode == 1 {
                            let retfn = vm_iter_method(iso, it, "return", depth);
                            if !iso.has_exc {
                                if retfn == 0 {
                                    if is_async_gen {
                                        await_prom = vm_yield_star_make_await(iso, val, depth);
                                        await_phase = GF_PHASE_AWAIT_RETURN_UNDEF;
                                    } else {
                                        outcome = 3; out_val = val;
                                    }
                                } else {
                                    let rawres = vm_iter_invoke(iso, it, retfn, true, val, depth);
                                    if !iso.has_exc {
                                        if value.js_is_handle(rawres, value.TAG_PROMISE) && isolate.prom_alive(iso, rawres) {
                                            let pst = isolate.prom_state(iso, rawres);
                                            if pst == isolate.PROM_FULFILLED { rawres = isolate.prom_value(iso, rawres); }
                                            else if pst == isolate.PROM_REJECTED {
                                                iso.pending_exc = isolate.prom_value(iso, rawres);
                                                iso.has_exc = true;
                                            } else { await_prom = rawres; await_phase = GF_PHASE_AWAIT_RETURN; }
                                        }
                                        if await_prom == 0 && !iso.has_exc && is_async_gen {
                                            await_prom = vm_yield_star_make_await(iso, rawres, depth);
                                            await_phase = GF_PHASE_AWAIT_RETURN;
                                        }
                                        if await_prom == 0 && !iso.has_exc {
                                            if !(value.js_is_handle(rawres, value.TAG_OBJ) || value.js_is_handle(rawres, value.TAG_ARR) || value.js_is_handle(rawres, value.TAG_CLOSURE)) {
                                                raise_error_cstr(iso, 1, "iterator result is not an object");
                                            } else {
                                                let donev = vm_get_prop(iso, rawres, isolate.intern_atom_str(iso, "done"), depth);
                                                if !iso.has_exc {
                                                    let itemv = vm_get_prop(iso, rawres, isolate.intern_atom_str(iso, "value"), depth);
                                                    if !iso.has_exc {
                                                        if ops.to_boolean(iso, donev) { outcome = 3; out_val = itemv; }
                                                        else { outcome = 1; out_val = itemv; }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        } else {
                            let throwfn = vm_iter_method(iso, it, "throw", depth);
                            if !iso.has_exc {
                                if throwfn != 0 {
                                    let rawres = vm_iter_invoke(iso, it, throwfn, true, val, depth);
                                    if !iso.has_exc {
                                        if value.js_is_handle(rawres, value.TAG_PROMISE) && isolate.prom_alive(iso, rawres) {
                                            let pst = isolate.prom_state(iso, rawres);
                                            if pst == isolate.PROM_FULFILLED { rawres = isolate.prom_value(iso, rawres); }
                                            else if pst == isolate.PROM_REJECTED {
                                                iso.pending_exc = isolate.prom_value(iso, rawres);
                                                iso.has_exc = true;
                                            } else { await_prom = rawres; await_phase = GF_PHASE_AWAIT_THROW; }
                                        }
                                        if await_prom == 0 && !iso.has_exc && is_async_gen {
                                            await_prom = vm_yield_star_make_await(iso, rawres, depth);
                                            await_phase = GF_PHASE_AWAIT_THROW;
                                        }
                                        if await_prom == 0 && !iso.has_exc {
                                            if !(value.js_is_handle(rawres, value.TAG_OBJ) || value.js_is_handle(rawres, value.TAG_ARR) || value.js_is_handle(rawres, value.TAG_CLOSURE)) {
                                                raise_error_cstr(iso, 1, "iterator result is not an object");
                                            } else {
                                                let donev = vm_get_prop(iso, rawres, isolate.intern_atom_str(iso, "done"), depth);
                                                if !iso.has_exc {
                                                    let itemv = vm_get_prop(iso, rawres, isolate.intern_atom_str(iso, "value"), depth);
                                                    if !iso.has_exc {
                                                        if ops.to_boolean(iso, donev) { outcome = 2; out_val = itemv; }
                                                        else { outcome = 1; out_val = itemv; }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                } else {
                                    let retfn = vm_iter_method(iso, it, "return", depth);
                                    if !iso.has_exc {
                                        if retfn == 0 {
                                            raise_error_cstr(iso, 1, "iterator does not have a throw method");
                                        } else {
                                            let rawres = vm_iter_invoke(iso, it, retfn, false, value.js_undef(), depth);
                                            if !iso.has_exc {
                                                if value.js_is_handle(rawres, value.TAG_PROMISE) && isolate.prom_alive(iso, rawres) {
                                                    let pst = isolate.prom_state(iso, rawres);
                                                    if pst == isolate.PROM_FULFILLED { rawres = isolate.prom_value(iso, rawres); }
                                                    else if pst == isolate.PROM_REJECTED {
                                                        iso.pending_exc = isolate.prom_value(iso, rawres);
                                                        iso.has_exc = true;
                                                    } else { await_prom = rawres; await_phase = GF_PHASE_AWAIT_CLOSE; }
                                                }
                                                if await_prom == 0 && !iso.has_exc {
                                                    if !(value.js_is_handle(rawres, value.TAG_OBJ) || value.js_is_handle(rawres, value.TAG_ARR) || value.js_is_handle(rawres, value.TAG_CLOSURE)) {
                                                        raise_error_cstr(iso, 1, "iterator result is not an object");
                                                    } else {
                                                        raise_error_cstr(iso, 1, "iterator does not have a throw method");
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    if iso.has_exc {
                        isolate.wr64(gp + 96, 0);
                        isolate.wr64(gp + 104, 0);
                        isolate.wr64(gp + GEN_FLAGS, 0);
                    } else if await_prom != 0 {
                        let nf = kind | (await_phase << GF_PHASE_SHIFT);
                        vm_gen_save(iso, gp, dst, value.js_undef(), cur_pc, cur_pc, nf, frame_ptr, cur_env, env_depth, cur_this, cur_clo, cur_argc);
                        VM_GEN_AWAITING = true;
                        VM_GEN_AWAIT_PROM = await_prom;
                        VM_FUEL = fuel;
                        iso.last_status = isolate.STATUS_OK;
                        return isolate.STATUS_OK
                    } else if outcome == 1 {
                        let nf = kind | (GF_PHASE_YIELDED << GF_PHASE_SHIFT);
                        vm_gen_save(iso, gp, dst, out_val, cur_pc, cur_pc, nf, frame_ptr, cur_env, env_depth, cur_this, cur_clo, cur_argc);
                        VM_GEN_STOPPED = true; VM_GEN_DONE = false; VM_GEN_VALUE = out_val;
                        reg_set(frame_ptr, 0, out_val);
                        VM_FUEL = fuel;
                        iso.last_status = isolate.STATUS_OK;
                        return isolate.STATUS_OK
                    } else if outcome == 2 {
                        isolate.wr64(gp + 96, 0);
                        isolate.wr64(gp + 104, 0);
                        isolate.wr64(gp + GEN_FLAGS, 0);
                        reg_set(frame_ptr, dst, out_val);
                    } else if outcome == 3 {
                        isolate.wr64(gp + 96, 0);
                        isolate.wr64(gp + 104, 0);
                        isolate.wr64(gp + GEN_FLAGS, 0);
                        let hi = find_return_handler(iso, cur_pc, cur_clo);
                        if hi >= 0 {
                            let e = iso.ex_base + hi * isolate.EX_STRIDE;
                            let target = isolate.rd64(e + 32);
                            while env_depth > target && cur_env != 0 { cur_env = isolate.env_parent(iso, cur_env); env_depth--; }
                            reg_set(frame_ptr, isolate.rd64(e + 48), out_val);
                            pc = isolate.rd64(e + 56);
                            continue
                        } else {
                            isolate.retain_val(iso, out_val);
                            reg_set(frame_ptr, 0, out_val);
                            VM_GEN_STOPPED = true; VM_GEN_DONE = true; VM_GEN_VALUE = out_val;
                            VM_FUEL = fuel;
                            iso.last_status = isolate.STATUS_OK;
                            return isolate.STATUS_OK
                        }
                    }
                } else {
                    isolate.wr64(gp + 96, 0);
                    isolate.wr64(gp + 104, 0);
                    isolate.wr64(gp + GEN_FLAGS, 0);
                }
            }
        } else if op == compiler.OP_YIELD || op == compiler.OP_YIELD_STAR {
            let val = reg_get(frame_ptr, a);
            if op == compiler.OP_YIELD_STAR {
                let gp = (VM_CURRENT_GEN >= 0) ? (iso.gen_base + VM_CURRENT_GEN * isolate.GEN_STRIDE) : 0;
                if gp == 0 { raise_error_cstr(iso, 1, "yield* outside generator"); }
                else {
                    let src = isolate.rd64(gp + 96);
                    let is_resume = isolate.rd64(gp + GEN_DELEG) != 0;
                    if src == 0 {
                        if value.js_is_handle(val, value.TAG_ARR) || value.js_is_handle(val, value.TAG_STR) {
                            src = val;
                        } else {
                            src = vm_get_iterator(iso, val, depth);
                            if src == 0 && !iso.has_exc { raise_error_cstr(iso, 1, "value is not iterable"); }
                            if src == 0 { src = value.js_undef(); }
                        }
                        isolate.wr64(gp + 96, src);
                        isolate.wr64(gp + 104, 0);
                        isolate.wr64(gp + GEN_DELEG, 0);
                        is_resume = false;
                    }
                    let is_seq = value.js_is_handle(src, value.TAG_ARR) || value.js_is_handle(src, value.TAG_STR);
                    if !is_seq {
                        // Delegating to an arbitrary iterator (generator, custom iterable, etc.)
                        if iso.has_exc { } else {
                        let it = src;
                        let next_key = isolate.intern_atom_str(iso, "next");
                        let nextfn = vm_get_prop(iso, it, next_key, depth);
                        if !iso.has_exc && (!value.js_is_handle(nextfn, value.TAG_CLOSURE) || !isolate.closure_alive(iso, nextfn)) {
                            raise_error_cstr(iso, 1, "iterator next is not a function");
                        }
                        if !iso.has_exc {
                            let args = isolate.alloc_arr(iso, 4);
                            if is_resume { let _ = isolate.arr_push(iso, args, val); }
                            let res = invoke_closure(iso, nextfn, it, args, depth);
                            let _ = isolate.release_arr(iso, args);
                            isolate.wr64(gp + GEN_DELEG, 0);
                            if !iso.has_exc {
                                if !value.js_is_handle(res, value.TAG_OBJ) {
                                    raise_error_cstr(iso, 1, "iterator result is not an object");
                                } else {
                                    let done_key = isolate.intern_atom_str(iso, "done");
                                    let val_key = isolate.intern_atom_str(iso, "value");
                                    let donev = vm_get_prop(iso, res, done_key, depth);
                                    if !iso.has_exc && ops.to_boolean(iso, donev) {
                                        let finalv = vm_get_prop(iso, res, val_key, depth);
                                        if !iso.has_exc {
                                            isolate.wr64(gp + 96, 0);
                                            isolate.wr64(gp + 104, 0);
                                            isolate.wr64(gp + GEN_DELEG, 0);
                                            reg_set(frame_ptr, dst, finalv);
                                        }
                                    } else if !iso.has_exc {
                                        let item = vm_get_prop(iso, res, val_key, depth);
                                        if !iso.has_exc {
                                            let sval2 = item;
                                            isolate.wr64(gp + GEN_DELEG, 1);
                                            isolate.wr64(gp + GEN_PC, cur_pc);
                                            isolate.wr64(gp + GEN_DST, dst);
                                            isolate.wr64(gp + GEN_ENV, cur_env);
                                            isolate.wr64(gp + GEN_ENV_DEPTH, env_depth);
                                            isolate.wr64(gp + GEN_THIS, cur_this);
                                            isolate.wr64(gp + GEN_CLOSURE, cur_clo);
                                            isolate.wr64(gp + GEN_ARGC, cur_argc);
                                            isolate.wr64(gp + GEN_STATE, 1);
                                            isolate.wr64(gp + GEN_VALUE, sval2);
                                            for i in 0..64 { isolate.wr64(gp + GEN_REGS + i * 8, reg_get(frame_ptr, i)); }
                                            VM_GEN_STOPPED = true; VM_GEN_DONE = false; VM_GEN_VALUE = sval2;
                                            if depth == 0 { reg_set(frame_ptr, 0, sval2); VM_FUEL = fuel; iso.last_status = isolate.STATUS_OK; return isolate.STATUS_OK }
                                        }
                                    }
                                }
                            }
                        }
                        }
                    } else {
                        let idxv = isolate.rd64(gp + 104);
                        let len = 0;
                        if value.js_is_handle(src, value.TAG_ARR) { len = isolate.arr_len(iso, src); }
                        else if value.js_is_handle(src, value.TAG_STR) { len = isolate.str_u16_len(iso, src); }
                        if idxv >= len {
                            isolate.wr64(gp + 96, 0);
                            isolate.wr64(gp + 104, 0);
                            reg_set(frame_ptr, dst, value.js_undef());
                        } else {
                            let item = value.js_undef();
                            if value.js_is_handle(src, value.TAG_ARR) { item = isolate.arr_get(iso, src, idxv); }
                            else { item = char_unit_string(iso, isolate.str_char_code_at(iso, src, idxv)); }
                            isolate.wr64(gp + 104, idxv + 1);
                            val = item;
                            // suspend at this same instruction
                            if VM_CURRENT_GEN >= 0 {
                                isolate.wr64(gp + GEN_PC, cur_pc);
                                isolate.wr64(gp + GEN_DST, dst);
                                isolate.wr64(gp + GEN_ENV, cur_env);
                                isolate.wr64(gp + GEN_ENV_DEPTH, env_depth);
                                isolate.wr64(gp + GEN_THIS, cur_this);
                                isolate.wr64(gp + GEN_CLOSURE, cur_clo);
                                isolate.wr64(gp + GEN_ARGC, cur_argc);
                                isolate.wr64(gp + GEN_STATE, 1);
                                isolate.wr64(gp + GEN_VALUE, val);
                                for i in 0..64 { isolate.wr64(gp + GEN_REGS + i * 8, reg_get(frame_ptr, i)); }
                                VM_GEN_STOPPED = true; VM_GEN_DONE = false; VM_GEN_VALUE = val;
                            }
                            if depth == 0 { reg_set(frame_ptr, 0, val); VM_FUEL = fuel; iso.last_status = isolate.STATUS_OK; return isolate.STATUS_OK }
                        }
                    }
                }
            } else {
                if VM_CURRENT_GEN < 0 { raise_error_cstr(iso, 1, "yield outside generator"); }
                else {
                    let gp = iso.gen_base + VM_CURRENT_GEN * isolate.GEN_STRIDE;
                    isolate.wr64(gp + GEN_PC, pc);
                    isolate.wr64(gp + GEN_DST, dst);
                    isolate.wr64(gp + GEN_ENV, cur_env);
                    isolate.wr64(gp + GEN_ENV_DEPTH, env_depth);
                    isolate.wr64(gp + GEN_THIS, cur_this);
                    isolate.wr64(gp + GEN_CLOSURE, cur_clo);
                    isolate.wr64(gp + GEN_ARGC, cur_argc);
                    isolate.wr64(gp + GEN_STATE, 1);
                    isolate.wr64(gp + GEN_FLAGS, 0);
                    isolate.wr64(gp + GEN_SUSP_PC, cur_pc);
                    isolate.wr64(gp + GEN_VALUE, val);
                    for i in 0..64 { isolate.wr64(gp + GEN_REGS + i * 8, reg_get(frame_ptr, i)); }
                    VM_GEN_STOPPED = true; VM_GEN_DONE = false; VM_GEN_VALUE = val;
                    if depth == 0 { reg_set(frame_ptr, 0, val); VM_FUEL = fuel; iso.last_status = isolate.STATUS_OK; return isolate.STATUS_OK }
                }
            }
        } else if op == compiler.OP_FIN_RET {
            let rv = reg_get(frame_ptr, a);
            if VM_CURRENT_GEN >= 0 {
                let hi = find_return_handler(iso, cur_pc, cur_clo);
                if hi >= 0 {
                    let e = iso.ex_base + hi * isolate.EX_STRIDE;
                    let target = isolate.rd64(e + 32);
                    while env_depth > target && cur_env != 0 {
                        cur_env = isolate.env_parent(iso, cur_env);
                        env_depth--;
                    }
                    reg_set(frame_ptr, isolate.rd64(e + 48), rv);
                    pc = isolate.rd64(e + 56);
                } else {
                    let gp = iso.gen_base + VM_CURRENT_GEN * isolate.GEN_STRIDE;
                    isolate.retain_val(iso, rv);
                    isolate.wr64(gp + GEN_STATE, 3);
                    isolate.wr64(gp + GEN_VALUE, rv);
                    VM_GEN_STOPPED = true;
                    VM_GEN_DONE = true;
                    VM_GEN_VALUE = rv;
                    reg_set(frame_ptr, 0, rv);
                    VM_FUEL = fuel;
                    iso.last_status = isolate.STATUS_OK;
                    return isolate.STATUS_OK
                }
            } else {
                raise_error_cstr(iso, 1, "invalid return completion");
            }
        } else if op == compiler.OP_THROW || op == compiler.OP_THROW_REG {
            iso.pending_exc = reg_get(frame_ptr, a);
            iso.has_exc = true;
        } else if op == compiler.OP_LOAD_EXC {
            reg_set(frame_ptr, dst, iso.pending_exc);
            iso.pending_exc = value.js_undef();
        } else if op == compiler.OP_CLEAR_EXC {
            iso.pending_exc = value.js_undef();
        } else if op == compiler.OP_THROW_ERR {
            let mv = a == 0 ? value.js_undef() : reg_get(frame_ptr, a);
            raise_error_value(iso, imm, mv);
        } else if op == compiler.OP_TRY_ENTER || op == compiler.OP_TRY_EXIT {
            // Static exception table entries are emitted by the compiler.
        } else if op == compiler.OP_SUPER_CALL {
            let parent = 0;
            if cur_clo != 0 { parent = isolate.closure_parent(iso, cur_clo); }
            if parent == 0 {
                raise_error_cstr(iso, 4, "super constructor is not defined");
            } else if !value.js_is_handle(parent, value.TAG_CLOSURE) || !isolate.closure_alive(iso, parent) {
                raise_error_cstr(iso, 1, "super constructor is not a function");
            } else if depth + 1 >= iso.max_depth {
                iso.last_status = isolate.STATUS_STACK_OVERFLOW; record_loc(iso, cur_pc); return isolate.STATUS_STACK_OVERFLOW
            } else {
                fuel--;
                if fuel <= 0 {
                    iso.last_status = isolate.STATUS_TIMEOUT; record_loc(iso, cur_pc); return isolate.STATUS_TIMEOUT
                }
                let sargs = 0;
                let sargc = b;
                let spread_call = imm == 1 || b == 255;
                if spread_call {
                    sargs = reg_get(frame_ptr, a);
                    sargc = value.js_is_handle(sargs, value.TAG_ARR) ? isolate.arr_len(iso, sargs) : 0;
                }
                let pflags = isolate.closure_flags(iso, parent);
                if (pflags & isolate.CLO_FLAG_NATIVE) != 0 {
                    let pargs = alloc_call_args(iso, frame_ptr, a, sargc);
                    if spread_call { pargs = isolate.alloc_arr(iso, sargc < 8 ? 8 : sargc);
                        for i in 0..sargc { let _ = isolate.arr_push(iso, pargs, isolate.arr_get(iso, sargs, i)); }
                    }
                    let parent_id = isolate.closure_fn_id(iso, parent);
                    if parent_id == native_ids.N_CTOR_PROMISE {
                        let ex = isolate.arr_len(iso, pargs) > 0 ? isolate.arr_get(iso, pargs, 0) : value.js_undef();
                        let proto = isolate.intr_get(iso, isolate.INTR_PROM_PROTO);
                        if cur_clo != 0 {
                            let pk = isolate.intern_atom_str(iso, "prototype");
                            let pv = vm_get_prop(iso, cur_clo, pk, depth);
                            if iso.has_exc {
                                let exc = vm_take_exc(iso);
                                raise_error_obj(iso, exc);
                            } else if value.js_is_handle(pv, value.TAG_OBJ) {
                                proto = pv;
                            }
                        }
                        if !iso.has_exc {
                            let pp = vm_promise_construct_exec(iso, ex, depth, proto);
                            if !iso.has_exc && pp != 0 {
                                if depth > 0 {
                                    let cmeta = iso.frame_base + (depth - 1) * isolate.FRAME_META_STRIDE;
                                    isolate.wr64(cmeta + 72, pp);
                                } else {
                                    VM_SUPER_PROMISE_OBJ = pp;
                                }
                                cur_this = pp;
                                reg_set(frame_ptr, dst, pp);
                            }
                        }
                        let _ = isolate.release_arr(iso, pargs);
                    } else {
                        VM_FUEL = fuel;
                        let pres = call_native_value(iso, parent_id, parent, cur_this, pargs, false);
                        fuel = VM_FUEL;
                        let _ = isolate.release_arr(iso, pargs);
                        if !iso.has_exc { reg_set(frame_ptr, dst, pres); }
                    }
                } else {
                    let pf = isolate.closure_fields(iso, parent);
                    if pf != 0 {
                        let fa = isolate.alloc_arr(iso, 8);
                        VM_FUEL = fuel;
                        let _fi = invoke_closure(iso, pf, cur_this, fa, depth);
                        fuel = VM_FUEL;
                        let _ = isolate.release_arr(iso, fa);
                        if iso.has_exc { }
                    }
                    let pfn = isolate.closure_fn_id(iso, parent);
                    let penv = isolate.closure_env(iso, parent);
                    let ppc = isolate.rd64(iso.fn_base + pfn * isolate.FN_STRIDE + 0);
                    let meta = iso.frame_base + depth * isolate.FRAME_META_STRIDE;
                    isolate.wr64(meta + 0, pc);
                    isolate.wr64(meta + 8, dst);
                    isolate.wr64(meta + 16, pfn);
                    isolate.wr64(meta + 24, cur_env);
                    isolate.wr64(meta + 32, cur_pc);
                    isolate.wr64(meta + 40, cur_argc);
                    isolate.wr64(meta + 48, cur_this);
                    isolate.wr64(meta + 56, cur_clo);
                    isolate.wr64(meta + 64, env_depth);
                    isolate.wr64(meta + 72, 0);
                    let nf = frame_ptr + isolate.FRAME_STRIDE;
                    for i in 0..isolate.FRAME_REGS { reg_set(nf, i, value.js_undef()); }
                    if spread_call {
                        for i in 0..sargc { reg_set(nf, 1 + i, isolate.arr_get(iso, sargs, i)); }
                    } else {
                        for i in 0..sargc { reg_set(nf, 1 + i, reg_get(frame_ptr, a + i)); }
                    }
                    depth++;
                    frame_ptr = nf;
                    cur_env = penv;
                    cur_argc = sargc;
                    cur_clo = parent;
                    env_depth = 0;
                    pc = ppc;
                }
            }
        } else if op == compiler.OP_SET_FIELDS {
            let ctor_h = reg_get(frame_ptr, dst);
            let init_h = reg_get(frame_ptr, a);
            isolate.closure_set_fields(iso, ctor_h, init_h);
        } else if op == compiler.OP_SET_HOME {
            let clo = reg_get(frame_ptr, a);
            let home = reg_get(frame_ptr, b);
            isolate.closure_set_home(iso, clo, home);
        } else if op == compiler.OP_SUPER_GET {
            let home = isolate.closure_home(iso, cur_clo);
            let proto = get_super_base(iso, home);
            iso.last_status = isolate.STATUS_OK;
            let v = vm_get_super(iso, proto, imm, cur_this, depth);
            if iso.last_status != isolate.STATUS_OK { iso.last_status = isolate.STATUS_OK; if !iso.has_exc { raise_error_cstr(iso, 1, "Cannot read super property"); } }
            else if !iso.has_exc { reg_set(frame_ptr, dst, v); }
        } else if op == compiler.OP_SUPER_GET_DYN {
            let keyv = reg_get(frame_ptr, b);
            let key = vm_key_value(iso, keyv, depth);
            if iso.has_exc { /* unwind */ }
            let home = isolate.closure_home(iso, cur_clo);
            let proto = get_super_base(iso, home);
            iso.last_status = isolate.STATUS_OK;
            let v = vm_get_super(iso, proto, key, cur_this, depth);
            if iso.last_status != isolate.STATUS_OK { iso.last_status = isolate.STATUS_OK; if !iso.has_exc { raise_error_cstr(iso, 1, "Cannot read super property"); } }
            else if !iso.has_exc { reg_set(frame_ptr, dst, v); }
        } else if op == compiler.OP_SUPER_SET {
            let recv = cur_this;
            let home = isolate.closure_home(iso, cur_clo);
            let proto = get_super_base(iso, home);
            let key = imm;
            if b != 0 { key = vm_key_value(iso, reg_get(frame_ptr, b), depth); }
            let val = reg_get(frame_ptr, a);
            iso.last_status = isolate.STATUS_OK;
            let setter = (value.js_is_handle(proto, value.TAG_OBJ)) ? isolate.obj_find_setter(iso, proto, key) : 0;
            if setter != 0 {
                let sa = isolate.alloc_arr(iso, 4);
                let _ = isolate.arr_push(iso, sa, val);
                let _ = invoke_closure(iso, setter, recv, sa, depth);
                let _ = isolate.release_arr(iso, sa);
            } else if value.js_is_handle(recv, value.TAG_OBJ) {
                let _ = set_prop_value(iso, recv, key, val);
            } else if value.js_is_handle(recv, value.TAG_CLOSURE) {
                let sh = isolate.closure_obj(iso, recv);
                if sh != 0 { let _ = isolate.obj_set_prop(iso, sh, key, val); }
            }
        } else if op == compiler.OP_DEFINE_DATA || op == compiler.OP_CLONE_OBJ {
            // OP_CLONE_OBJ mirrors DEFINE_DATA only when used as a marker; ignored.
        } else if op == compiler.OP_DEBUGGER {
            if iso.debug_hook != 0 && value.js_is_handle(iso.debug_hook, value.TAG_CLOSURE) && isolate.closure_alive(iso, iso.debug_hook) {
                let line = (cur_pc < iso.bc_len) ? isolate.rd64(iso.srcmap_base + cur_pc * 8) : 0;
                let ln = (line >> 32) & 0xffffffff;
                let cl = line & 0xffffffff;
                let ha = alloc_cb_args3(iso, value.js_from_int(cur_pc), value.js_from_int(ln), value.js_from_int(cl));
                VM_FUEL = fuel;
                let _hr = invoke_closure(iso, iso.debug_hook, value.js_undef(), ha, depth);
                fuel = VM_FUEL;
                let _ = isolate.release_arr(iso, ha);
            } else {
                iso.last_status = isolate.STATUS_DEBUGGER;
                record_loc(iso, cur_pc);
                return isolate.STATUS_DEBUGGER
            }
        } else if op == compiler.OP_CALL || op == compiler.OP_CALL_THIS || op == compiler.OP_CONSTRUCT
            || op == compiler.OP_CALL_SPREAD || op == compiler.OP_CALL_SPREAD_THIS || op == compiler.OP_CONSTRUCT_SPREAD {
            let callee_reg = a;
            let callee = reg_get(frame_ptr, callee_reg);
            let is_construct = op == compiler.OP_CONSTRUCT || op == compiler.OP_CONSTRUCT_SPREAD;
            let is_spread = op == compiler.OP_CALL_SPREAD || op == compiler.OP_CALL_SPREAD_THIS || op == compiler.OP_CONSTRUCT_SPREAD;
            let argc = 0;
            let arg_base = 0;
            let this_val = cur_this;
            let spread_reg = -1;
            if op == compiler.OP_CALL {
                argc = b; arg_base = imm;
                this_val = value.js_undef();
            } else if op == compiler.OP_CALL_THIS {
                argc = b; arg_base = (imm >> 8) & 255;
                this_val = reg_get(frame_ptr, imm & 255);
            } else if op == compiler.OP_CONSTRUCT {
                argc = b; arg_base = imm;
            } else if op == compiler.OP_CALL_SPREAD {
                spread_reg = b;
            } else if op == compiler.OP_CONSTRUCT_SPREAD {
                spread_reg = b;
            } else {
                spread_reg = b;
                this_val = reg_get(frame_ptr, imm & 255);
            }
            if value.js_is_handle(callee, value.TAG_OBJ) && isolate.obj_class(iso, callee) == isolate.CLS_PROXY {
                let pargs = is_spread ? reg_get(frame_ptr, spread_reg) : alloc_call_args(iso, frame_ptr, arg_base, argc);
                if !value.js_is_handle(pargs, value.TAG_ARR) {
                    iso.last_status = isolate.STATUS_OOM; record_loc(iso, cur_pc); return isolate.STATUS_OOM
                }
                let pres = vm_proxy_call(iso, callee, this_val, pargs, is_construct, depth);
                if !is_spread { let _ = isolate.release_arr(iso, pargs); }
                if !iso.has_exc { reg_set(frame_ptr, dst, pres); }
            } else if !value.js_is_handle(callee, value.TAG_CLOSURE) || !isolate.closure_alive(iso, callee) {
                raise_error_cstr(iso, 1, "value is not a function");
            } else {
                let fn_id = isolate.closure_fn_id(iso, callee);
                let callee_env = isolate.closure_env(iso, callee);
                let cflags = isolate.closure_flags(iso, callee);
                if is_construct && (cflags & isolate.CLO_FLAG_CONSTRUCT) == 0 {
                    raise_error_cstr(iso, 1, "Value is not a constructor");
                    unwind_pc = cur_pc;
                    continue;
                }
                let call_args = 0;
                if is_spread {
                    call_args = reg_get(frame_ptr, spread_reg);
                    if !value.js_is_handle(call_args, value.TAG_ARR) {
                        iso.last_status = isolate.STATUS_OOM; record_loc(iso, cur_pc); return isolate.STATUS_OOM
                    }
                    argc = isolate.arr_len(iso, call_args);
                }
                if fn_id == isolate.FN_PROM_RESOLVE || fn_id == isolate.FN_PROM_REJECT {
                    let arg0 = argc > 0 ? (is_spread ? isolate.arr_get(iso, call_args, 0) : reg_get(frame_ptr, arg_base)) : value.js_undef();
                    let rp = vm_resolver_take(iso, callee, depth);
                    if rp != 0 {
                        if fn_id == isolate.FN_PROM_RESOLVE { vm_resolve_promise(iso, rp, arg0, depth); }
                        else { let _ = isolate.promise_settle(iso, rp, isolate.PROM_REJECTED, arg0); }
                    }
                    reg_set(frame_ptr, dst, value.js_undef());
                } else if (cflags & isolate.CLO_FLAG_NATIVE) != 0 {
                    let args_arr = is_spread ? call_args : alloc_call_args(iso, frame_ptr, arg_base, argc);
                    if args_arr == 0 {
                        iso.last_status = isolate.STATUS_OOM; record_loc(iso, cur_pc); return isolate.STATUS_OOM
                    }
                    if is_construct && fn_id == native_ids.N_CTOR_PROMISE {
                        // Promise constructor: create the promise and synchronously run the executor,
                        // catching executor exceptions as promise rejections.
                        let p = isolate.alloc_prom(iso, isolate.PROM_PENDING, 0);
                        let ex = isolate.arr_len(iso, args_arr) > 0 ? isolate.arr_get(iso, args_arr, 0) : value.js_undef();
                        if p == 0 || !value.js_is_handle(ex, value.TAG_CLOSURE) || !isolate.closure_alive(iso, ex) {
                            raise_error_cstr(iso, 1, "Promise resolver is not a function");
                        } else if depth + 1 >= iso.max_depth {
                            iso.last_status = isolate.STATUS_STACK_OVERFLOW; record_loc(iso, cur_pc); return isolate.STATUS_STACK_OVERFLOW
                        } else {
                            reg_set(frame_ptr, dst, p);
                            let rbox = vm_resolver_make_box(iso, p);
                            isolate.prom_set_ctor_box(iso, p, rbox);
                            let res_c = isolate.alloc_closure_flags(iso, isolate.FN_PROM_RESOLVE, rbox, isolate.CLO_FLAG_NATIVE);
                            let rej_c = isolate.alloc_closure_flags(iso, isolate.FN_PROM_REJECT, rbox, isolate.CLO_FLAG_NATIVE);
                            let _ = builtins.init_resolver_closure(iso, res_c, false);
                            let _ = builtins.init_resolver_closure(iso, rej_c, true);
                            if (isolate.closure_flags(iso, ex) & isolate.CLO_FLAG_NATIVE) != 0 {
                                let ea = isolate.alloc_arr(iso, 4);
                                if ea != 0 {
                                    let _ = isolate.arr_push(iso, ea, res_c);
                                    let _ = isolate.arr_push(iso, ea, rej_c);
                                    let _ = invoke_closure(iso, ex, value.js_undef(), ea, depth);
                                    let _ = isolate.release_arr(iso, ea);
                                }
                                if iso.has_exc {
                                    let exc = vm_take_exc(iso);
                                    let _ = isolate.promise_settle(iso, p, isolate.PROM_REJECTED, exc);
                                }
                            } else {
                                let ex_fn = isolate.closure_fn_id(iso, ex);
                                let ex_env = isolate.closure_env(iso, ex);
                                let ex_pc = isolate.rd64(iso.fn_base + ex_fn * isolate.FN_STRIDE + 0);
                                let meta = iso.frame_base + depth * isolate.FRAME_META_STRIDE;
                                isolate.wr64(meta + 0, pc);
                                isolate.wr64(meta + 8, dst);
                                isolate.wr64(meta + 16, ex_fn);
                                isolate.wr64(meta + 24, cur_env);
                                isolate.wr64(meta + 32, cur_pc);
                                isolate.wr64(meta + 40, cur_argc);
                                isolate.wr64(meta + 48, cur_this);
                                isolate.wr64(meta + 56, cur_clo);
                                isolate.wr64(meta + 64, env_depth);
                                isolate.wr64(meta + 72, p);
                                let nf = frame_ptr + isolate.FRAME_STRIDE;
                                for i in 0..isolate.FRAME_REGS { reg_set(nf, i, value.js_undef()); }
                                reg_set(nf, 1, res_c);
                                reg_set(nf, 2, rej_c);
                                depth++;
                                frame_ptr = nf;
                                cur_env = ex_env;
                                let ex_this = value.js_undef();
                                if (isolate.closure_flags(iso, ex) & isolate.CLO_FLAG_STRICT) == 0 {
                                    let g = isolate.intr_get(iso, isolate.INTR_GLOBAL);
                                    if g != 0 { ex_this = g; }
                                }
                                cur_this = ex_this;
                                cur_clo = ex;
                                cur_argc = 2;
                                env_depth = 0;
                                pc = ex_pc;
                            }
                        }
                    } else {
                        iso.last_status = isolate.STATUS_OK;
                        VM_FUEL = fuel;
                        let handled = vm_special_native(iso, fn_id, callee, this_val, args_arr, depth, is_construct);
                        let res = handled ? VM_SPECIAL_RESULT : call_native_value(iso, fn_id, callee, this_val, args_arr, is_construct);
                        fuel = VM_FUEL;
                        if !is_spread { let _ = isolate.release_arr(iso, args_arr); }
                        if !iso.has_exc { reg_set(frame_ptr, dst, res); }
                    }
                } else if (cflags & isolate.CLO_FLAG_GENERATOR) != 0 {
                    let gidx = isolate.alloc_gen_frame(iso);
                    if gidx < 0 { iso.last_status = isolate.STATUS_OOM; record_loc(iso, cur_pc); return isolate.STATUS_OOM }
                    let gp = iso.gen_base + gidx * isolate.GEN_STRIDE;
                    let gpc = isolate.rd64(iso.fn_base + fn_id * isolate.FN_STRIDE + 0);
                    isolate.wr64(gp + 16, fn_id);
                    isolate.wr64(gp + GEN_CLOSURE, callee);
                    isolate.wr64(gp + GEN_ENV, callee_env);
                    isolate.wr64(gp + GEN_PC, gpc);
                    isolate.wr64(gp + GEN_DST, 0);
                    isolate.wr64(gp + GEN_THIS, this_val);
                    isolate.wr64(gp + GEN_ARGC, argc);
                    isolate.wr64(gp + GEN_STATE, 0);
                    isolate.wr64(gp + GEN_VALUE, value.js_undef());
                    isolate.wr64(gp + GEN_ENV_DEPTH, 0);
                    isolate.wr64(gp + 96, 0);
                    isolate.wr64(gp + 104, 0);
                    for i in 0..isolate.FRAME_REGS { isolate.wr64(gp + GEN_REGS + i * 8, value.js_undef()); }
                    if is_spread {
                        for i in 0..argc { isolate.wr64(gp + GEN_REGS + (1 + i) * 8, isolate.arr_get(iso, call_args, i)); }
                    } else {
                        for i in 0..argc { isolate.wr64(gp + GEN_REGS + (1 + i) * 8, reg_get(frame_ptr, arg_base + i)); }
                    }
                    VM_FUEL = fuel;
                    let pro_ok = vm_generator_prologue(iso, gidx, depth);
                    fuel = VM_FUEL;
                    if !pro_ok {
                        isolate.free_gen_frame(iso, gidx);
                        if !iso.has_exc {
                            iso.last_status = isolate.STATUS_ERR;
                            record_loc(iso, cur_pc);
                            return isolate.STATUS_ERR
                        }
                    } else {
                        let gobj = isolate.alloc_obj_proto(iso, isolate.intr_get(iso, isolate.INTR_GEN_PROTO), isolate.CLS_GENERATOR);
                        if gobj == 0 { iso.last_status = isolate.STATUS_OOM; record_loc(iso, cur_pc); return isolate.STATUS_OOM }
                        isolate.obj_meta_set(iso, gobj, 24, value.js_int(gidx));
                        if (cflags & isolate.CLO_FLAG_ASYNC) != 0 {
                            let _ = isolate.obj_set_prop_attrs(iso, gobj, isolate.intern_atom_str(iso, "__async_gen"), value.js_bool(true), 5, 0, 0);
                        }
                        reg_set(frame_ptr, dst, gobj);
                    }
                } else {
                    // Regular function/arrow/async function call.
                    if depth + 1 >= iso.max_depth {
                        iso.last_status = isolate.STATUS_STACK_OVERFLOW;
                        record_loc(iso, cur_pc);
                        return isolate.STATUS_STACK_OVERFLOW
                    }
                    fuel--;
                    if fuel <= 0 {
                        iso.last_status = isolate.STATUS_TIMEOUT;
                        record_loc(iso, cur_pc);
                        return isolate.STATUS_TIMEOUT
                    }
                    let construct_obj = 0;
                    let fields_failed = false;
                    if is_construct {
                        let proto_key = isolate.intern_atom_str(iso, "prototype");
                        let pv = isolate.obj_get_prop(iso, callee, proto_key);
                        let proto = value.js_is_handle(pv, value.TAG_OBJ) ? pv : isolate.intr_get(iso, isolate.INTR_OBJ_PROTO);
                        construct_obj = isolate.alloc_obj_proto(iso, proto, isolate.CLS_ORDINARY);
                        if construct_obj == 0 {
                            iso.last_status = isolate.STATUS_OOM; record_loc(iso, cur_pc); return isolate.STATUS_OOM
                        }
                        this_val = construct_obj;
                        let fields_init = isolate.closure_fields(iso, callee);
                        if fields_init != 0 {
                            let fa = isolate.alloc_arr(iso, 8);
                            VM_FUEL = fuel;
                            let _fi = invoke_closure(iso, fields_init, construct_obj, fa, depth);
                            fuel = VM_FUEL;
                            let _ = isolate.release_arr(iso, fa);
                            if iso.has_exc { fields_failed = true; }
                        }
                    }
                    if !fields_failed {
                    if (cflags & isolate.CLO_FLAG_ARROW) != 0 {
                        this_val = isolate.closure_get_arrow_this(iso, callee);
                    } else if (cflags & isolate.CLO_FLAG_STRICT) == 0 {
                        if value.js_is_null(this_val) || value.js_is_undef(this_val) {
                            let g = isolate.intr_get(iso, isolate.INTR_GLOBAL);
                            if g != 0 { this_val = g; }
                        } else if vm_is_primitive_val(this_val) {
                            this_val = vm_box_primitive(iso, this_val);
                        }
                    }
                    let fn_p = iso.fn_base + fn_id * isolate.FN_STRIDE;
                    let callee_pc = isolate.rd64(fn_p + 0);
                    let meta = iso.frame_base + depth * isolate.FRAME_META_STRIDE;
                    isolate.wr64(meta + 0, pc);
                    isolate.wr64(meta + 8, dst);
                    isolate.wr64(meta + 16, fn_id);
                    isolate.wr64(meta + 24, cur_env);
                    isolate.wr64(meta + 32, cur_pc);
                    isolate.wr64(meta + 40, cur_argc);
                    isolate.wr64(meta + 48, cur_this);
                    isolate.wr64(meta + 56, cur_clo);
                    isolate.wr64(meta + 64, env_depth);
                    isolate.wr64(meta + 72, construct_obj);

                    let next_frame = frame_ptr + isolate.FRAME_STRIDE;
                    for i in 0..isolate.FRAME_REGS { reg_set(next_frame, i, value.js_undef()); }
                    if is_spread {
                        for i in 0..argc { reg_set(next_frame, 1 + i, isolate.arr_get(iso, call_args, i)); }
                    } else {
                        for i in 0..argc { reg_set(next_frame, 1 + i, reg_get(frame_ptr, arg_base + i)); }
                    }
                    depth++;
                    frame_ptr = next_frame;
                    cur_env = callee_env;
                    cur_this = this_val;
                    cur_clo = callee;
                    cur_argc = argc;
                    env_depth = 0;
                    pc = callee_pc;
                    }
                }
            }
        } else {
            iso.last_status = isolate.STATUS_ERR;
            record_loc(iso, cur_pc);
            return isolate.STATUS_ERR
        }
        if iso.has_exc { unwind_pc = cur_pc; }
    }

    iso.last_status = isolate.STATUS_ERR;
    isolate.STATUS_ERR
}

def drain_microtasks(iso: isolate.Isolate) noalloc -> long {
    while iso.micro_count > 0 {
        VM_FUEL--;
        if VM_FUEL <= 0 {
            iso.last_status = isolate.STATUS_TIMEOUT;
            return isolate.STATUS_TIMEOUT
        }
        let mp = iso.micro_base + iso.micro_head * isolate.MICRO_STRIDE;
        let kind = isolate.rd64(mp + 0);
        let st   = isolate.rd64(mp + 8);
        let val  = isolate.rd64(mp + 16);
        let ridx = isolate.rd64(mp + 24);
        iso.micro_head = (iso.micro_head + 1) & (isolate.MICRO_CAP - 1);
        iso.micro_count--;

        let rp = iso.react_base + ridx * isolate.REACT_STRIDE;
        let target = isolate.rd64(rp + 16);
        let on_ful = isolate.rd64(rp + 24);
        let on_rej = isolate.rd64(rp + 32);
        isolate.free_react(iso, ridx);

        if kind == isolate.REACT_FORWARD {
            let _ = isolate.promise_settle(iso, target, st, val);
            isolate.release_val(iso, val);
        } else if kind == isolate.REACT_THEN {
            let cb = st == isolate.PROM_FULFILLED ? on_ful : on_rej;
            if !value.js_is_handle(cb, value.TAG_CLOSURE) || !isolate.closure_alive(iso, cb) {
                if st == isolate.PROM_FULFILLED { vm_resolve_promise(iso, target, val, -1); }
                else { let _ = isolate.promise_settle(iso, target, isolate.PROM_REJECTED, val); }
                isolate.release_val(iso, val);
            } else {
                let fn_id = isolate.closure_fn_id(iso, cb);
                if fn_id == isolate.FN_PROM_RESOLVE || fn_id == isolate.FN_PROM_REJECT {
                    let rp = vm_resolver_take(iso, cb, -1);
                    if rp != 0 {
                        if fn_id == isolate.FN_PROM_RESOLVE { vm_resolve_promise(iso, rp, val, -1); }
                        else { let _ = isolate.promise_settle(iso, rp, isolate.PROM_REJECTED, val); }
                    }
                    vm_resolve_promise(iso, target, value.js_undef(), -1);
                    isolate.release_val(iso, val);
                } else {
                    let cbargs = isolate.alloc_arr(iso, 4);
                    let _ = isolate.arr_push(iso, cbargs, val);
                    let prev_this = VM_ENTRY_THIS;
                    let prev_clo = VM_ENTRY_CLO;
                    let prev_argc = VM_ENTRY_ARGC;
                    VM_ENTRY_THIS = value.js_undef();
                    VM_ENTRY_CLO = cb;
                    VM_ENTRY_ARGC = 1;
                    let cb_res = invoke_closure(iso, cb, value.js_undef(), cbargs, -1);
                    VM_ENTRY_THIS = prev_this;
                    VM_ENTRY_CLO = prev_clo;
                    VM_ENTRY_ARGC = prev_argc;
                    let _ = isolate.release_arr(iso, cbargs);
                    if iso.has_exc {
                        let exc = iso.pending_exc;
                        iso.has_exc = false;
                        iso.pending_exc = value.js_undef();
                        iso.last_status = isolate.STATUS_OK;
                        let _ = isolate.promise_settle(iso, target, isolate.PROM_REJECTED, exc);
                    } else {
                        vm_resolve_promise(iso, target, cb_res, -1);
                    }
                    isolate.release_val(iso, val);
                }
            }
        } else if kind == isolate.REACT_ASYNC_RESUME {
            let af_idx = target;
            let resume_dst = on_ful;
            let resume_pc = on_rej;
            let ap = iso.async_base + af_idx * isolate.ASYNC_STRIDE;
            let rprom = isolate.rd64(ap + 8);
            let saved_env = isolate.rd64(ap + 16);
            let saved_this = isolate.rd64(ap + 576);
            let saved_clo = isolate.rd64(ap + 584);
            let saved_argc = isolate.rd64(ap + 592);
            let saved_depth = isolate.rd64(ap + 600);
            for i in 0..isolate.FRAME_REGS {
                isolate.wr64(iso.reg_base + i * 8, isolate.rd64(ap + 64 + i * 8));
            }
            if st == isolate.PROM_REJECTED {
                iso.pending_exc = val;
                iso.has_exc = true;
                reg_set(iso.reg_base, resume_dst, value.js_undef());
            } else {
                reg_set(iso.reg_base, resume_dst, val);
            }
            isolate.free_async_frame(iso, af_idx);
            let prev_this = VM_ENTRY_THIS;
            let prev_clo = VM_ENTRY_CLO;
            let prev_argc = VM_ENTRY_ARGC;
            let prev_end = VM_ENTRY_ENV_DEPTH;
            VM_ENTRY_THIS = saved_this;
            VM_ENTRY_CLO = saved_clo;
            VM_ENTRY_ARGC = saved_argc;
            VM_ENTRY_ENV_DEPTH = saved_depth;
            let r_st = run_from(iso, resume_pc, saved_env);
            VM_ENTRY_THIS = prev_this;
            VM_ENTRY_CLO = prev_clo;
            VM_ENTRY_ARGC = prev_argc;
            VM_ENTRY_ENV_DEPTH = prev_end;
            isolate.release_val(iso, val);
            if r_st != isolate.STATUS_OK {
                if iso.has_exc {
                    let exc = iso.pending_exc;
                    iso.has_exc = false;
                    iso.pending_exc = value.js_undef();
                    iso.last_status = isolate.STATUS_OK;
                    let _ = isolate.promise_settle(iso, rprom, isolate.PROM_REJECTED, exc);
                } else { return r_st }
            } else if iso.has_exc {
                let exc = iso.pending_exc;
                iso.has_exc = false;
                iso.pending_exc = value.js_undef();
                let _ = isolate.promise_settle(iso, rprom, isolate.PROM_REJECTED, exc);
            }
        }
    }
    iso.last_status = isolate.STATUS_OK;
    isolate.STATUS_OK
}

def run(iso: isolate.Isolate) noalloc -> long {
    ic_clear();
    vm_roots_reset(iso);
    builtins.init_realm_builtins(iso);
    iso.last_status = isolate.STATUS_OK;
    iso.has_exc = false;
    iso.pending_exc = value.js_undef();
    VM_FUEL = iso.fuel_limit;
    for i in 0..isolate.FRAME_REGS { reg_set(iso.reg_base, i, value.js_undef()); }
    VM_ENTRY_THIS = isolate.intr_get(iso, isolate.INTR_GLOBAL);
    VM_ENTRY_CLO = 0;
    VM_ENTRY_ARGC = 0;
    VM_ENTRY_ENV_DEPTH = 0;
    let st = run_from(iso, 0, 0);
    if st != isolate.STATUS_OK {
        VM_ENTRY_THIS = 0; VM_ENTRY_CLO = 0; VM_ENTRY_ARGC = 0; VM_ENTRY_ENV_DEPTH = 0;
        iso.has_exc = false;
        iso.pending_exc = value.js_undef();
        return st
    }
    let top_res = reg_get(iso.reg_base, 0);
    let dst = drain_microtasks(iso);
    if dst == isolate.STATUS_OK {
        let tloops = 0;
        while tloops < 10000 {
            let tobj = builtins.timer_next(iso);
            if !value.js_is_handle(tobj, value.TAG_OBJ) { break }
            let fn = isolate.obj_get_prop(iso, tobj, isolate.intern_atom_str(iso, "fn"));
            let targs = isolate.obj_get_prop(iso, tobj, isolate.intern_atom_str(iso, "args"));
            if value.js_is_handle(fn, value.TAG_CLOSURE) && isolate.closure_alive(iso, fn) {
                let _ = invoke_closure(iso, fn, value.js_undef(), value.js_is_handle(targs, value.TAG_ARR) ? targs : isolate.alloc_arr(iso, 8), -1);
                if iso.has_exc {
                    iso.has_exc = false;
                    iso.pending_exc = value.js_undef();
                    if iso.last_status != isolate.STATUS_OK && iso.last_status != isolate.STATUS_TIMEOUT { iso.last_status = isolate.STATUS_OK; }
                }
            }
            let md = drain_microtasks(iso);
            if md != isolate.STATUS_OK { dst = md; break }
            tloops++;
        }
    }
    if isolate.intr_get(iso, 126) != 0 {
        isolate.intr_set(iso, 126, 0);
        if value.js_is_handle(top_res, value.TAG_PROMISE) && isolate.prom_alive(iso, top_res) {
            let pst = isolate.prom_state(iso, top_res);
            if pst == isolate.PROM_FULFILLED {
                top_res = isolate.prom_value(iso, top_res);
            } else if pst == isolate.PROM_REJECTED {
                let exc = isolate.prom_value(iso, top_res);
                iso.pending_exc = exc;
                iso.has_exc = true;
                iso.last_status = error_status_from_exc(iso, exc);
                record_loc(iso, iso.last_pc);
                return iso.last_status
            }
        }
    }
    isolate.gc_sweep(iso, top_res);
    // Keep the last two run results rooted so host inspection of previous
    // results remains valid across subsequent runs (slots 124 and 125).
    let prev_res = isolate.intr_get(iso, 125);
    isolate.intr_set(iso, 124, prev_res);
    isolate.intr_set(iso, 125, top_res);
    reg_set(iso.reg_base, 0, top_res);
    VM_ENTRY_THIS = 0; VM_ENTRY_CLO = 0; VM_ENTRY_ARGC = 0;
    dst
}

def run_begin(iso: isolate.Isolate) noalloc -> void {
    ic_clear();
    vm_roots_reset(iso);
    builtins.init_realm_builtins(iso);
    iso.last_status = isolate.STATUS_OK;
    iso.has_exc = false;
    iso.pending_exc = value.js_undef();
    VM_FUEL = iso.fuel_limit;
    for i in 0..isolate.FRAME_REGS { reg_set(iso.reg_base, i, value.js_undef()); }
    VM_ENTRY_THIS = isolate.intr_get(iso, isolate.INTR_GLOBAL);
    VM_ENTRY_CLO = 0;
    VM_ENTRY_ARGC = 0;
    VM_ENTRY_ENV_DEPTH = 0;
    VM_PAUSE_PC = -1;
    VM_PAUSE_SKIP = 0;
    VM_PAUSED_ENV = 0;
    VM_PAUSED_ENV_DEPTH = 0;
    VM_KEEP_START_ENV = false;
}

def run_until(iso: isolate.Isolate, stop_pc: long, skip: long) noalloc -> long {
    VM_PAUSE_PC = stop_pc;
    VM_PAUSE_SKIP = skip;
    VM_KEEP_START_ENV = false;
    let st = run_from(iso, 0, 0);
    VM_PAUSE_PC = -1;
    st
}

def run_resume(iso: isolate.Isolate, pc: long, env: long) noalloc -> long {
    let saved_depth = VM_ENTRY_ENV_DEPTH;
    VM_ENTRY_ENV_DEPTH = VM_PAUSED_ENV_DEPTH;
    VM_KEEP_START_ENV = true;
    let st = run_from(iso, pc, env);
    VM_KEEP_START_ENV = false;
    VM_ENTRY_ENV_DEPTH = saved_depth;
    st
}

def run_resume_multi(iso: isolate.Isolate, pc: long, start_depth: long, env: long,
                     clo: long, argc: long, edepth: long, this_val: long) noalloc -> long {
    let saved_depth = VM_ENTRY_DEPTH;
    let saved_edepth = VM_ENTRY_ENV_DEPTH;
    let saved_clo = VM_ENTRY_CLO;
    let saved_argc = VM_ENTRY_ARGC;
    let saved_this = VM_ENTRY_THIS;
    VM_ENTRY_DEPTH = start_depth;
    VM_ENTRY_ENV_DEPTH = edepth;
    VM_ENTRY_CLO = clo;
    VM_ENTRY_ARGC = argc;
    VM_ENTRY_THIS = this_val;
    VM_KEEP_START_ENV = true;
    let st = run_from(iso, pc, env);
    VM_KEEP_START_ENV = false;
    VM_ENTRY_DEPTH = saved_depth;
    VM_ENTRY_ENV_DEPTH = saved_edepth;
    VM_ENTRY_CLO = saved_clo;
    VM_ENTRY_ARGC = saved_argc;
    VM_ENTRY_THIS = saved_this;
    st
}

def run_abort(iso: isolate.Isolate) noalloc -> void {
    VM_ENTRY_THIS = 0; VM_ENTRY_CLO = 0; VM_ENTRY_ARGC = 0; VM_ENTRY_ENV_DEPTH = 0;
    VM_KEEP_START_ENV = false;
    iso.has_exc = false;
    iso.pending_exc = value.js_undef();
}

def run_get_fuel() noalloc -> long { VM_FUEL }
def run_set_fuel(v: long) noalloc -> void { VM_FUEL = v; }
def run_paused_env() noalloc -> long { VM_PAUSED_ENV }
def run_paused_env_depth() noalloc -> long { VM_PAUSED_ENV_DEPTH }
def jit_ic_shape_addr() noalloc -> long { ptr_addr(&IC_SHAPE[0]) }
def jit_ic_slot_addr() noalloc -> long { ptr_addr(&IC_SLOT[0]) }

def run_finish(iso: isolate.Isolate) noalloc -> long {
    let top_res = reg_get(iso.reg_base, 0);
    let dst = drain_microtasks(iso);
    if dst == isolate.STATUS_OK {
        let tloops = 0;
        while tloops < 10000 {
            let tobj = builtins.timer_next(iso);
            if !value.js_is_handle(tobj, value.TAG_OBJ) { break }
            let fn = isolate.obj_get_prop(iso, tobj, isolate.intern_atom_str(iso, "fn"));
            let targs = isolate.obj_get_prop(iso, tobj, isolate.intern_atom_str(iso, "args"));
            if value.js_is_handle(fn, value.TAG_CLOSURE) && isolate.closure_alive(iso, fn) {
                let _ = invoke_closure(iso, fn, value.js_undef(), value.js_is_handle(targs, value.TAG_ARR) ? targs : isolate.alloc_arr(iso, 8), -1);
                if iso.has_exc {
                    iso.has_exc = false;
                    iso.pending_exc = value.js_undef();
                    if iso.last_status != isolate.STATUS_OK && iso.last_status != isolate.STATUS_TIMEOUT { iso.last_status = isolate.STATUS_OK; }
                }
            }
            let md = drain_microtasks(iso);
            if md != isolate.STATUS_OK { dst = md; break }
            tloops++;
        }
    }
    if isolate.intr_get(iso, 126) != 0 {
        isolate.intr_set(iso, 126, 0);
        if value.js_is_handle(top_res, value.TAG_PROMISE) && isolate.prom_alive(iso, top_res) {
            let pst = isolate.prom_state(iso, top_res);
            if pst == isolate.PROM_FULFILLED {
                top_res = isolate.prom_value(iso, top_res);
            } else if pst == isolate.PROM_REJECTED {
                let exc = isolate.prom_value(iso, top_res);
                iso.pending_exc = exc;
                iso.has_exc = true;
                iso.last_status = error_status_from_exc(iso, exc);
                record_loc(iso, iso.last_pc);
                return iso.last_status
            }
        }
    }
    isolate.gc_sweep(iso, top_res);
    let prev_res = isolate.intr_get(iso, 125);
    isolate.intr_set(iso, 124, prev_res);
    isolate.intr_set(iso, 125, top_res);
    reg_set(iso.reg_base, 0, top_res);
    VM_ENTRY_THIS = 0; VM_ENTRY_CLO = 0; VM_ENTRY_ARGC = 0;
    dst
}
