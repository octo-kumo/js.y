// src/builtins.y — Built-in realm initialization and zero-allocation standard
// library implementations (pure methods; callback-driving methods live in vm.y).

import value;
import isolate;
import ops;
import native_ids;
import std.math as math;
import bigint;

export {
    init_realm_builtins, call_native, construct_native, init_flag_slot,
    keys_array, own_keys_all, own_keys_sorted_order, get_own_descriptor, copy_props_to,
    json_stringify_value, json_parse_string, array_join_default,
    str_slice_u16, str_index_to_string, write_value_console, arg_at,
    make_bound_native_placeholder, promise_resolve_native, console_write, make_iter_object, def_method_symbol,
    ta_read_index, ta_write_index, ta_meta, ab_bytes,
    TA_INT8, TA_UINT8, TA_UINT8C, TA_INT16, TA_UINT16, TA_INT32, TA_UINT32, TA_FLOAT32, TA_FLOAT64,
    typed_snapshot_array, typed_from_values,
    regexp_class_check, regexp_new, regexp_exec_impl, regexp_find_matches, regexp_replace_build,
    regexp_expand_replacement, regexp_global_flag, timer_next, timer_add, timer_clear_id, json_stringify_full,
    usp_pairs_for_each, abort_signal_new, aggregate_error_create, box_primitive_obj, native_fn_meta_get, init_resolver_closure, init_capability_executor, define_data_prop_desc, map_new, map_set_entry, map_get_entry, map_has_entry, map_entries_of, map_find_entry, svz, headers_sorted_pairs
};

const INIT_FLAG_SLOT = 127;
const TA_INT8 = 0;
const TA_UINT8 = 1;
const TA_UINT8C = 2;
const TA_INT16 = 3;
const TA_UINT16 = 4;
const TA_INT32 = 5;
const TA_UINT32 = 6;
const TA_FLOAT32 = 7;
const TA_FLOAT64 = 8;

// Regex program instruction opcodes.
const RX_CHAR = 1;
const RX_ANY = 2;
const RX_CLASS = 3;
const RX_SPLIT = 4;
const RX_JMP = 5;
const RX_SAVE = 6;
const RX_MATCH = 7;
const RX_BOL = 8;
const RX_EOL = 9;
const RX_WB = 10;
const RX_LOOK_START = 11;
const RX_LOOK_END = 12;
const RX_LOOKB_START = 14;
const RX_LOOKB_END = 15;
const RX_BACKREF = 13;
// flag bits
const RXF_D = 1;
const RXF_G = 2;
const RXF_I = 4;
const RXF_M = 8;
const RXF_S = 16;
const RXF_Y = 128;

let SBUF: [byte; 4096] = [0; 4096];
let SBUF_LEN = 0;
let B64BUF: [byte; 4096] = [0; 4096];
let B64_TAIL_BYTES = 0;
let OUTBUF: [byte; 4096] = [0; 4096];
let NBUF: [byte; 128] = [0; 128];
let FBUF: [byte; 128] = [0; 128];
let RNG_STATE: long = 88172645463325252;
let JSON_DEPTH = 0;
let TF8_REPL: [byte; 3] = [239 as byte, 191 as byte, 189 as byte];
let HF_HOST: [byte; 256] = [0; 256];
let HF_IP: [byte; 4] = [0; 4];
let HF_PATH: [byte; 1024] = [0; 1024];
let HF_REQ: [byte; 131072] = [0; 131072];
let HF_EXTRA: [byte; 8192] = [0; 8192];
let HF_BODY: [byte; 65536] = [0; 65536];
let HF_METHOD: [byte; 16] = [0; 16];
let HF_METHOD_LEN = 0;
let HF_EXTRA_LEN = 0;
let HF_REQBODY_LEN = 0;
let HF_HAS_BODY = false;
let HF_HAS_CT = false;
let HF_SKIP_ENTITY = false;
let HF_TMP: [byte; 8] = [0; 8];
let HF_RBUF: [byte; 131072] = [0; 131072];
let FSBIN: [byte; 262144] = [0; 262144];
let HF_SA: [byte; 16] = [0; 16];
let HF_TV: [long; 2] = [0; 2];
let HF_HLOW: [byte; 256] = [0; 256];
let HF_HOST_LEN = 0;
let HF_PORT = 80;
let HF_PATH_LEN = 0;
let HF_REQ_LEN = 0;
let HF_TOTAL = 0;
let HF_STATUS = 0;
let HF_REASON_START = 0;
let HF_REASON_LEN = 0;
let HF_HDRS_START = 0;
let HF_HDRS_END = 0;
let HF_BODY_START = 0;
let HF_BODY_LEN = 0;
let HF_CONTENT_LEN = -1;
let HF_CHUNKED = false;
let HF_IS_HTTPS = false;
let HF_HAS_AE = false;
let HF_CONTENT_ENC: long = 0;
let HF_USE_INFLATE = false;
let HF_INFLATE_BUF: [byte; 262144] = [0; 262144];
let HF_INFLATE_LEN: long = 0;
let HF_DNS_BUF: [byte; 8192] = [0; 8192];
let HF_DNS_PKT: [byte; 512] = [0; 512];
let HF_DNS_IPSTR: [byte; 32] = [0; 32];
let HF_DNS_SA: [byte; 16] = [0; 16];
let HF_DNS_NS: [byte; 4] = [0; 4];
let HF_HOSTS_PATH: [byte; 16] = [47,101,116,99,47,104,111,115,116,115,0,0,0,0,0,0];
let HF_RESOLV_PATH: [byte; 20] = [47,101,116,99,47,114,101,115,111,108,118,46,99,111,110,102,0,0,0,0];
let HF_DEVNULL_PATH: [byte; 12] = [47,100,101,118,47,110,117,108,108,0,0,0];
let HF_TLS_BIN: [byte; 20] = [47,117,115,114,47,98,105,110,47,111,112,101,110,115,115,108,0,0,0,0];
let HF_TLS_A1: [byte; 12] = [115,95,99,108,105,101,110,116,0,0,0,0];
let HF_TLS_A2: [byte; 8] = [45,113,117,105,101,116,0,0];
let HF_TLS_A3: [byte; 12] = [45,105,103,110,95,101,111,102,0,0,0,0];
let HF_TLS_A4: [byte; 24] = [45,118,101,114,105,102,121,95,114,101,116,117,114,110,95,101,114,114,111,114,0,0,0,0];
let HF_TLS_A5: [byte; 16] = [45,115,101,114,118,101,114,110,97,109,101,0,0,0,0,0];
let HF_TLS_A6: [byte; 12] = [45,99,111,110,110,101,99,116,0,0,0,0];
let HF_TLS_A7: [byte; 12] = [45,67,65,102,105,108,101,0,0,0,0,0];
let HF_TLS_SNI: [byte; 260] = [0; 260];
let HF_TLS_CONN: [byte; 32] = [0; 32];
let HF_TLS_ARGV: [long; 16] = [0; 16];
let HF_TLS_ENVP: [long; 2] = [0; 2];
let HF_TLS_PIN: [byte; 8] = [0; 8];
let HF_TLS_POUT: [byte; 8] = [0; 8];
let HF_TLS_WSTAT: [byte; 8] = [0; 8];
let INF_CL_ORDER: [long; 19] = [16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15];
let INF_LEN_BASE: [long; 29] = [3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,67,83,99,115,131,163,195,227,258];
let INF_LEN_EXTRA: [long; 29] = [0,0,0,0,0,0,0,0,1,1,1,1,2,2,2,2,3,3,3,3,4,4,4,4,5,5,5,5,0];
let INF_DIST_BASE: [long; 30] = [1,2,3,4,5,7,9,13,17,25,33,49,65,97,129,193,257,385,513,769,1025,1537,2049,3073,4097,6145,8193,12289,16385,24577];
let INF_DIST_EXTRA: [long; 30] = [0,0,0,0,1,1,2,2,3,3,4,4,5,5,6,6,7,7,8,8,9,9,10,10,11,11,12,12,13,13];
let INF_LENS: [long; 320] = [0; 320];
let INF_LIT_CNT: [long; 16] = [0; 16];
let INF_LIT_SYM: [long; 288] = [0; 288];
let INF_DIST_CNT: [long; 16] = [0; 16];
let INF_DIST_SYM: [long; 32] = [0; 32];
let INF_CL_CNT: [long; 16] = [0; 16];
let INF_CL_SYM: [long; 20] = [0; 20];
let INF_OFF: [long; 16] = [0; 16];
let INF_BITBUF: long = 0;
let INF_BITCNT: long = 0;
let INF_POS: long = 0;
let INF_SRC: long = 0;
let INF_SRCLEN: long = 0;
let HF_HVALBUF: [byte; 8192] = [0; 8192];

def init_flag_slot() noalloc -> long { INIT_FLAG_SLOT }

def arg_at(iso: isolate.Isolate, args: long, i: long) noalloc -> long {
    if args == 0 || !value.js_is_handle(args, value.TAG_ARR) { return value.js_undef() }
    if i < 0 || i >= isolate.arr_len(iso, args) { return value.js_undef() }
    isolate.arr_get(iso, args, i)
}

def raise_builtin(iso: isolate.Isolate, kind: long, msg: str) noalloc -> void {
    let e = isolate.alloc_error_cstr(iso, kind, msg);
    iso.pending_exc = e;
    iso.has_exc = true;
}

def fs_error_kind(code: long) -> long {
    if code == isolate.FS_DENIED || code == isolate.FS_BADPATH { return 1 }
    if code == isolate.FS_TOOBIG { return 2 }
    0
}

def fs_error_msg(code: long) -> str {
    if code == isolate.FS_DENIED { return "fs capability denied" }
    if code == isolate.FS_BADPATH { return "invalid path" }
    if code == isolate.FS_TOOBIG { return "file too large" }
    "fs operation failed"
}

def fs_raise_err(iso: isolate.Isolate, code: long) noalloc -> void {
    raise_builtin(iso, fs_error_kind(code), fs_error_msg(code));
}

def fs_reject_err(iso: isolate.Isolate, code: long) noalloc -> long {
    let p = isolate.alloc_prom(iso, isolate.PROM_PENDING, 0);
    if p == 0 { return value.js_undef() }
    let e = isolate.alloc_error_cstr(iso, fs_error_kind(code), fs_error_msg(code));
    if e != 0 {
        let _ = isolate.promise_settle(iso, p, isolate.PROM_REJECTED, e);
        isolate.release_val(iso, e);
    } else {
        let _ = isolate.promise_settle(iso, p, isolate.PROM_REJECTED, value.js_undef());
    }
    p
}

def fs_take_reject_exc(iso: isolate.Isolate) noalloc -> long {
    let ex = iso.pending_exc;
    iso.has_exc = false;
    iso.pending_exc = value.js_undef();
    let p = isolate.alloc_prom(iso, isolate.PROM_PENDING, 0);
    if p == 0 { return value.js_undef() }
    let _ = isolate.promise_settle(iso, p, isolate.PROM_REJECTED, ex);
    isolate.release_val(iso, ex);
    p
}

def fs_reject_exc(iso: isolate.Isolate, kind: long, msg: str) noalloc -> long {
    raise_builtin(iso, kind, msg);
    fs_take_reject_exc(iso)
}

def fs_read_mode(iso: isolate.Isolate, opt: long) -> long {
    if value.js_is_undef(opt) { return 0 }
    if value.js_is_null(opt) { return 1 }
    if value.js_is_handle(opt, value.TAG_STR) {
        if isolate.str_eq(iso, opt, sval(iso, "utf8")) || isolate.str_eq(iso, opt, sval(iso, "utf-8")) { return 0 }
        raise_builtin(iso, 1, "Unsupported encoding");
        return -1
    }
    if value.js_is_handle(opt, value.TAG_OBJ) {
        let asv = isolate.obj_get_prop(iso, opt, isolate.intern_atom_str(iso, "as"));
        if value.js_is_handle(asv, value.TAG_STR) {
            if isolate.str_eq(iso, asv, sval(iso, "arraybuffer")) { return 2 }
            raise_builtin(iso, 1, "Unsupported read option");
            return -1
        }
        let enc = isolate.obj_get_prop(iso, opt, isolate.intern_atom_str(iso, "encoding"));
        if value.js_is_null(enc) { return 1 }
        if value.js_is_undef(enc) { return 0 }
        if value.js_is_handle(enc, value.TAG_STR) {
            if isolate.str_eq(iso, enc, sval(iso, "utf8")) || isolate.str_eq(iso, enc, sval(iso, "utf-8")) { return 0 }
            raise_builtin(iso, 1, "Unsupported encoding");
            return -1
        }
        raise_builtin(iso, 1, "Invalid encoding");
        return -1
    }
    raise_builtin(iso, 1, "Invalid options");
    return -1
}

def fs_read_impl(iso: isolate.Isolate, args: long, is_async: bool) noalloc -> long {
    let path = arg_at(iso, args, 0);
    if !value.js_is_handle(path, value.TAG_STR) {
        if !is_async { raise_builtin(iso, 1, "path must be a string"); return 0 }
        return fs_reject_err(iso, isolate.FS_BADPATH)
    }
    let mode = fs_read_mode(iso, arg_at(iso, args, 1));
    if iso.has_exc {
        if !is_async { return 0 }
        return fs_take_reject_exc(iso)
    }
    if mode == 0 {
        let h = isolate.fs_read_file_str(iso, path);
        if value.js_is_handle(h, value.TAG_STR) {
            if !is_async { return h }
            let p = isolate.alloc_prom(iso, isolate.PROM_PENDING, 0);
            if p == 0 { isolate.release_val(iso, h); return value.js_undef() }
            let _ = isolate.promise_settle(iso, p, isolate.PROM_FULFILLED, h);
            isolate.release_val(iso, h);
            return p
        }
        if !is_async { fs_raise_err(iso, h); return 0 }
        return fs_reject_err(iso, h)
    }
    let total = isolate.fs_read_file_raw(iso, path);
    if total < 0 {
        if !is_async { fs_raise_err(iso, total); return 0 }
        return fs_reject_err(iso, total)
    }
    let buf = ab_new(iso, total);
    if buf == 0 {
        if !is_async { raise_builtin(iso, 2, "Unable to allocate buffer"); return 0 }
        return fs_reject_exc(iso, 2, "Unable to allocate buffer")
    }
    let bytes = ab_bytes(iso, buf);
    let src = isolate.fs_file_addr();
    for i in 0..total {
        let _ = isolate.arr_set(iso, bytes, i, value.js_from_int(isolate.rd8(src + i)))
    }
    let out = buf;
    if mode == 1 {
        out = typed_new_view(iso, buf, 0, total, TA_UINT8);
        let _ = isolate.release_obj(iso, buf);
        if out == 0 {
            if !is_async { raise_builtin(iso, 2, "Unable to allocate buffer"); return 0 }
            return fs_reject_exc(iso, 2, "Unable to allocate buffer")
        }
    }
    if !is_async { return out }
    let p = isolate.alloc_prom(iso, isolate.PROM_PENDING, 0);
    if p == 0 { isolate.release_val(iso, out); return value.js_undef() }
    let _ = isolate.promise_settle(iso, p, isolate.PROM_FULFILLED, out);
    isolate.release_val(iso, out);
    p
}

def fs_write_impl(iso: isolate.Isolate, args: long, is_async: bool) noalloc -> long {
    let path = arg_at(iso, args, 0);
    let data = arg_at(iso, args, 1);
    if !value.js_is_handle(path, value.TAG_STR) {
        if !is_async { raise_builtin(iso, 1, "path must be a string"); return 0 }
        return fs_reject_err(iso, isolate.FS_BADPATH)
    }
    let r = 0;
    let ok_type = true;
    if value.js_is_handle(data, value.TAG_STR) {
        r = isolate.fs_write_file_str(iso, path, data);
    } else if value.js_is_handle(data, value.TAG_OBJ) && isolate.obj_class(iso, data) == isolate.CLS_TYPED_ARRAY {
        let meta = ta_meta(iso, data);
        if meta == 0 || value.js_as_int(isolate.arr_get(iso, meta, 3)) != TA_UINT8 {
            ok_type = false;
        } else {
            let bytes = ab_bytes(iso, isolate.arr_get(iso, meta, 0));
            let off = value.js_as_int(isolate.arr_get(iso, meta, 1));
            let blen = value.js_as_int(isolate.arr_get(iso, meta, 2));
            if bytes == 0 || off < 0 || blen < 0 || off + blen > isolate.arr_len(iso, bytes) {
                ok_type = false;
            } else if blen > isolate.FS_MAX_BYTES {
                r = isolate.FS_TOOBIG;
            } else {
                for i in 0..blen {
                    FSBIN[i] = (value.js_as_int(isolate.arr_get(iso, bytes, off + i)) & 255) as byte;
                }
                r = isolate.fs_write_file_raw(iso, path, ptr_addr(&FSBIN[0]), blen);
            }
        }
    } else if value.js_is_handle(data, value.TAG_OBJ) && isolate.obj_class(iso, data) == isolate.CLS_ARRAYBUFFER {
        let bytes = ab_bytes(iso, data);
        let blen = bytes != 0 ? isolate.arr_len(iso, bytes) : -1;
        if bytes == 0 || blen < 0 {
            ok_type = false;
        } else if blen > isolate.FS_MAX_BYTES {
            r = isolate.FS_TOOBIG;
        } else {
            for i in 0..blen {
                FSBIN[i] = (value.js_as_int(isolate.arr_get(iso, bytes, i)) & 255) as byte;
            }
            r = isolate.fs_write_file_raw(iso, path, ptr_addr(&FSBIN[0]), blen);
        }
    } else {
        ok_type = false;
    }
    if !ok_type {
        if !is_async { raise_builtin(iso, 1, "data must be a string, Uint8Array or ArrayBuffer"); return 0 }
        return fs_reject_exc(iso, 1, "data must be a string, Uint8Array or ArrayBuffer")
    }
    if r >= 0 {
        if !is_async { return value.js_undef() }
        let p = isolate.alloc_prom(iso, isolate.PROM_PENDING, 0);
        if p == 0 { return value.js_undef() }
        let _ = isolate.promise_settle(iso, p, isolate.PROM_FULFILLED, value.js_undef());
        return p
    }
    if !is_async { fs_raise_err(iso, r); return 0 }
    fs_reject_err(iso, r)
}

def fs_exists_impl(iso: isolate.Isolate, args: long) noalloc -> long {
    let path = arg_at(iso, args, 0);
    if !value.js_is_handle(path, value.TAG_STR) {
        raise_builtin(iso, 1, "path must be a string");
        return value.js_undef()
    }
    value.js_bool(isolate.fs_exists_loose(iso, path) > 0)
}

def fs_make_stat(iso: isolate.Isolate, mode: long, size: long) noalloc -> long {
    let o = isolate.alloc_obj(iso);
    if o == 0 { return 0 }
    let _ = isolate.obj_set_prop(iso, o, isolate.intern_atom_str(iso, "size"), value.js_from_int(size));
    let _ = isolate.obj_set_prop(iso, o, isolate.intern_atom_str(iso, "mode"), value.js_from_int(mode));
    let c1 = native_closure(iso, native_ids.N_FS_STAT_IS_FILE, 0);
    if c1 != 0 {
        let _ = isolate.obj_set_prop_attrs(iso, o, isolate.intern_atom_str(iso, "isFile"), c1, 5, 0, 0);
        let _ = isolate.release_closure(iso, c1);
    }
    let c2 = native_closure(iso, native_ids.N_FS_STAT_IS_DIR, 0);
    if c2 != 0 {
        let _ = isolate.obj_set_prop_attrs(iso, o, isolate.intern_atom_str(iso, "isDirectory"), c2, 5, 0, 0);
        let _ = isolate.release_closure(iso, c2);
    }
    let c3 = native_closure(iso, native_ids.N_FS_STAT_IS_LINK, 0);
    if c3 != 0 {
        let _ = isolate.obj_set_prop_attrs(iso, o, isolate.intern_atom_str(iso, "isSymbolicLink"), c3, 5, 0, 0);
        let _ = isolate.release_closure(iso, c3);
    }
    o
}

def fs_stat_impl(iso: isolate.Isolate, args: long, is_async: bool) noalloc -> long {
    let path = arg_at(iso, args, 0);
    if !value.js_is_handle(path, value.TAG_STR) {
        if !is_async { raise_builtin(iso, 1, "path must be a string"); return 0 }
        return fs_reject_err(iso, isolate.FS_BADPATH)
    }
    let r = isolate.fs_stat_path(iso, path);
    if r < 0 {
        if !is_async { fs_raise_err(iso, r); return 0 }
        return fs_reject_err(iso, r)
    }
    let o = fs_make_stat(iso, isolate.fs_stat_mode_get(), isolate.fs_stat_size_get());
    if o == 0 {
        if !is_async { raise_builtin(iso, 0, "fs operation failed"); return 0 }
        return fs_reject_err(iso, -12)
    }
    if !is_async { return o }
    let p = isolate.alloc_prom(iso, isolate.PROM_PENDING, 0);
    if p == 0 { isolate.release_val(iso, o); return value.js_undef() }
    let _ = isolate.promise_settle(iso, p, isolate.PROM_FULFILLED, o);
    isolate.release_val(iso, o);
    p
}

def fs_lstat_impl(iso: isolate.Isolate, args: long, is_async: bool) noalloc -> long {
    let path = arg_at(iso, args, 0);
    if !value.js_is_handle(path, value.TAG_STR) {
        if !is_async { raise_builtin(iso, 1, "path must be a string"); return 0 }
        return fs_reject_err(iso, isolate.FS_BADPATH)
    }
    let r = isolate.fs_lstat_path(iso, path);
    if r < 0 {
        if !is_async { fs_raise_err(iso, r); return 0 }
        return fs_reject_err(iso, r)
    }
    let o = fs_make_stat(iso, isolate.fs_stat_mode_get(), isolate.fs_stat_size_get());
    if o == 0 {
        if !is_async { raise_builtin(iso, 0, "fs operation failed"); return 0 }
        return fs_reject_err(iso, -12)
    }
    if !is_async { return o }
    let p = isolate.alloc_prom(iso, isolate.PROM_PENDING, 0);
    if p == 0 { isolate.release_val(iso, o); return value.js_undef() }
    let _ = isolate.promise_settle(iso, p, isolate.PROM_FULFILLED, o);
    isolate.release_val(iso, o);
    p
}

def fs_readdir_impl(iso: isolate.Isolate, args: long, is_async: bool) noalloc -> long {
    let path = arg_at(iso, args, 0);
    if !value.js_is_handle(path, value.TAG_STR) {
        if !is_async { raise_builtin(iso, 1, "path must be a string"); return 0 }
        return fs_reject_err(iso, isolate.FS_BADPATH)
    }
    let arr = isolate.fs_readdir_path(iso, path);
    if value.js_is_handle(arr, value.TAG_ARR) {
        if !is_async { return arr }
        let p = isolate.alloc_prom(iso, isolate.PROM_PENDING, 0);
        if p == 0 { isolate.release_val(iso, arr); return value.js_undef() }
        let _ = isolate.promise_settle(iso, p, isolate.PROM_FULFILLED, arr);
        isolate.release_val(iso, arr);
        return p
    }
    if !is_async { fs_raise_err(iso, arr); return 0 }
    fs_reject_err(iso, arr)
}

def hf_lower(c: long) -> long {
    if c >= 65 && c <= 90 { return c + 32 }
    c
}

def hf_put_byte(c: long) noalloc -> void {
    if HF_REQ_LEN < 131071 {
        HF_REQ[HF_REQ_LEN] = c as byte;
        HF_REQ_LEN++;
    }
}

def hf_put_str(s: str) noalloc -> void {
    for i in 0..len(s) { hf_put_byte(s[i] as long); }
}

def hf_put_uint(v: long) noalloc -> void {
    let x = v;
    let n = 0;
    while x > 0 && n < 8 {
        HF_TMP[n] = (48 + x % 10) as byte;
        x = x / 10;
        n++;
    }
    let i = n;
    while i > 0 {
        i--;
        hf_put_byte(HF_TMP[i] as long);
    }
}

def hf_ci_eq(addr: long, n: long, s: str) -> bool {
    if n != len(s) { return false }
    let i = 0;
    while i < n {
        if hf_lower(isolate.rd8(addr + i)) != (s[i] as long) { return false }
        i++;
    }
    true
}

def hf_contains_ci(addr: long, n: long, word: str) -> bool {
    let wn = len(word);
    if wn < 1 || n < wn { return false }
    let i = 0;
    while i + wn <= n {
        let ok = true;
        let j = 0;
        while j < wn {
            if hf_lower(isolate.rd8(addr + i + j)) != (word[j] as long) { ok = false; break }
            j++;
        }
        if ok { return true }
        i++;
    }
    false
}

// --- Pure noalloc RFC 1951/1952 DEFLATE / gzip / zlib decompressor ---
def inf_read_bits(n: long) noalloc -> long {
    if n == 0 { return 0 }
    while INF_BITCNT < n {
        if INF_POS >= INF_SRCLEN { return -1 }
        let b = isolate.rd8(INF_SRC + INF_POS) as long;
        INF_POS++;
        INF_BITBUF = INF_BITBUF | (b << INF_BITCNT);
        INF_BITCNT += 8;
    }
    let v = INF_BITBUF & ((1 << n) - 1);
    INF_BITBUF = INF_BITBUF >> n;
    INF_BITCNT -= n;
    v
}

def inf_build_tree(lens_off: long, num_syms: long, which: long) noalloc -> long {
    for i in 0..16 {
        if which == 0 { INF_LIT_CNT[i] = 0; }
        else if which == 1 { INF_DIST_CNT[i] = 0; }
        else { INF_CL_CNT[i] = 0; }
    }
    for i in 0..num_syms {
        let l = INF_LENS[lens_off + i];
        if l < 0 || l > 15 { return -1 }
        if l > 0 {
            if which == 0 { INF_LIT_CNT[l]++; }
            else if which == 1 { INF_DIST_CNT[l]++; }
            else { INF_CL_CNT[l]++; }
        }
    }
    let left = 1;
    for l in 1..16 {
        left = left << 1;
        let c = which == 0 ? INF_LIT_CNT[l] : (which == 1 ? INF_DIST_CNT[l] : INF_CL_CNT[l]);
        left -= c;
        if left < 0 { return -1 }
    }
    INF_OFF[1] = 0;
    for l in 1..15 {
        let c = which == 0 ? INF_LIT_CNT[l] : (which == 1 ? INF_DIST_CNT[l] : INF_CL_CNT[l]);
        INF_OFF[l + 1] = INF_OFF[l] + c;
    }
    for i in 0..num_syms {
        let l = INF_LENS[lens_off + i];
        if l != 0 {
            let idx = INF_OFF[l];
            INF_OFF[l] = idx + 1;
            if which == 0 { INF_LIT_SYM[idx] = i; }
            else if which == 1 { INF_DIST_SYM[idx] = i; }
            else { INF_CL_SYM[idx] = i; }
        }
    }
    0
}

def inf_decode_sym(which: long) noalloc -> long {
    let code = 0;
    let first = 0;
    let index = 0;
    for l in 1..16 {
        let b = inf_read_bits(1);
        if b < 0 { return -1 }
        code = code | b;
        let count = which == 0 ? INF_LIT_CNT[l] : (which == 1 ? INF_DIST_CNT[l] : INF_CL_CNT[l]);
        if code - count < first {
            let idx = index + (code - first);
            return which == 0 ? INF_LIT_SYM[idx] : (which == 1 ? INF_DIST_SYM[idx] : INF_CL_SYM[idx])
        }
        index += count;
        first += count;
        first = first << 1;
        code = code << 1;
    }
    return -1
}

def hf_inflate_raw(src_addr: long, src_len: long, dst_cap: long) noalloc -> long {
    INF_SRC = src_addr;
    INF_SRCLEN = src_len;
    INF_POS = 0;
    INF_BITBUF = 0;
    INF_BITCNT = 0;
    let out = 0;
    let bfinal = 0;
    while bfinal == 0 {
        bfinal = inf_read_bits(1);
        let btype = inf_read_bits(2);
        if bfinal < 0 || btype < 0 || btype == 3 { return -3 }
        if btype == 0 {
            INF_BITBUF = 0;
            INF_BITCNT = 0;
            if INF_POS + 4 > INF_SRCLEN { return -3 }
            let lo = isolate.rd8(INF_SRC + INF_POS) as long;
            let hi = isolate.rd8(INF_SRC + INF_POS + 1) as long;
            let nlo = isolate.rd8(INF_SRC + INF_POS + 2) as long;
            let nhi = isolate.rd8(INF_SRC + INF_POS + 3) as long;
            INF_POS += 4;
            let blen = lo | (hi << 8);
            let nlen = nlo | (nhi << 8);
            if ((blen ^ nlen) & 65535) != 65535 { return -3 }
            if INF_POS + blen > INF_SRCLEN || out + blen > dst_cap { return -3 }
            for k in 0..blen {
                HF_INFLATE_BUF[out + k] = isolate.rd8(INF_SRC + INF_POS + k) as byte;
            }
            out += blen;
            INF_POS += blen;
        } else {
            if btype == 1 {
                for i in 0..144 { INF_LENS[i] = 8; }
                for i in 144..256 { INF_LENS[i] = 9; }
                for i in 256..280 { INF_LENS[i] = 7; }
                for i in 280..288 { INF_LENS[i] = 8; }
                if inf_build_tree(0, 288, 0) < 0 { return -3 }
                for i in 0..32 { INF_LENS[i] = 5; }
                if inf_build_tree(0, 32, 1) < 0 { return -3 }
            } else {
                let hlit = inf_read_bits(5);
                let hdist = inf_read_bits(5);
                let hclen = inf_read_bits(4);
                if hlit < 0 || hdist < 0 || hclen < 0 { return -3 }
                let nlit = hlit + 257;
                let ndist = hdist + 1;
                let ncl = hclen + 4;
                if nlit > 286 || ndist > 30 { return -3 }
                for i in 0..19 { INF_LENS[i] = 0; }
                for i in 0..ncl {
                    let v = inf_read_bits(3);
                    if v < 0 { return -3 }
                    INF_LENS[INF_CL_ORDER[i]] = v;
                }
                if inf_build_tree(0, 19, 2) < 0 { return -3 }
                let total_codes = nlit + ndist;
                let idx = 0;
                while idx < total_codes {
                    let sym = inf_decode_sym(2);
                    if sym < 0 { return -3 }
                    if sym < 16 {
                        INF_LENS[idx] = sym;
                        idx++;
                    } else if sym == 16 {
                        if idx == 0 { return -3 }
                        let rep = inf_read_bits(2);
                        if rep < 0 { return -3 }
                        rep += 3;
                        let prev = INF_LENS[idx - 1];
                        if idx + rep > total_codes { return -3 }
                        for r in 0..rep { INF_LENS[idx + r] = prev; }
                        idx += rep;
                    } else if sym == 17 {
                        let rep = inf_read_bits(3);
                        if rep < 0 { return -3 }
                        rep += 3;
                        if idx + rep > total_codes { return -3 }
                        for r in 0..rep { INF_LENS[idx + r] = 0; }
                        idx += rep;
                    } else if sym == 18 {
                        let rep = inf_read_bits(7);
                        if rep < 0 { return -3 }
                        rep += 11;
                        if idx + rep > total_codes { return -3 }
                        for r in 0..rep { INF_LENS[idx + r] = 0; }
                        idx += rep;
                    } else { return -3 }
                }
                if inf_build_tree(0, nlit, 0) < 0 { return -3 }
                if inf_build_tree(nlit, ndist, 1) < 0 { return -3 }
            }
            while true {
                let sym = inf_decode_sym(0);
                if sym < 0 { return -3 }
                if sym < 256 {
                    if out >= dst_cap { return -3 }
                    HF_INFLATE_BUF[out] = sym as byte;
                    out++;
                } else if sym == 256 {
                    break
                } else {
                    let li = sym - 257;
                    if li < 0 || li >= 29 { return -3 }
                    let ex = INF_LEN_EXTRA[li];
                    let eb = inf_read_bits(ex);
                    if eb < 0 { return -3 }
                    let mlen = INF_LEN_BASE[li] + eb;
                    let dsym = inf_decode_sym(1);
                    if dsym < 0 || dsym >= 30 { return -3 }
                    let dex = INF_DIST_EXTRA[dsym];
                    let deb = inf_read_bits(dex);
                    if deb < 0 { return -3 }
                    let dist = INF_DIST_BASE[dsym] + deb;
                    if dist > out || out + mlen > dst_cap { return -3 }
                    for k in 0..mlen {
                        HF_INFLATE_BUF[out] = HF_INFLATE_BUF[out - dist];
                        out++;
                    }
                }
            }
        }
    }
    out
}

def hf_crc32_inflate(n: long) noalloc -> long {
    let crc: long = 4294967295;
    for i in 0..n {
        crc = crc ^ (HF_INFLATE_BUF[i] as long);
        for _b in 0..8 {
            if (crc & 1) != 0 { crc = (crc >> 1) ^ 3988292384; }
            else { crc = crc >> 1; }
        }
    }
    crc ^ 4294967295
}

def hf_gunzip(src_addr: long, src_len: long, dst_cap: long) noalloc -> long {
    if src_len < 18 { return -3 }
    if isolate.rd8(src_addr) != 31 || isolate.rd8(src_addr + 1) != 139 || isolate.rd8(src_addr + 2) != 8 { return -3 }
    let flg = isolate.rd8(src_addr + 3) as long;
    let p = 10;
    if (flg & 4) != 0 {
        if p + 2 > src_len { return -3 }
        let xlen = (isolate.rd8(src_addr + p) as long) | ((isolate.rd8(src_addr + p + 1) as long) << 8);
        p += 2 + xlen;
    }
    if (flg & 8) != 0 {
        while p < src_len && isolate.rd8(src_addr + p) != 0 { p++; }
        p++;
    }
    if (flg & 16) != 0 {
        while p < src_len && isolate.rd8(src_addr + p) != 0 { p++; }
        p++;
    }
    if (flg & 2) != 0 { p += 2; }
    if p + 8 > src_len { return -3 }
    let n = hf_inflate_raw(src_addr + p, src_len - p - 8, dst_cap);
    if n < 0 { return -3 }
    let t = src_addr + src_len - 8;
    let want_crc = (isolate.rd8(t) as long)
        | ((isolate.rd8(t + 1) as long) << 8)
        | ((isolate.rd8(t + 2) as long) << 16)
        | ((isolate.rd8(t + 3) as long) << 24);
    let want_sz = (isolate.rd8(t + 4) as long)
        | ((isolate.rd8(t + 5) as long) << 8)
        | ((isolate.rd8(t + 6) as long) << 16)
        | ((isolate.rd8(t + 7) as long) << 24);
    if hf_crc32_inflate(n) != want_crc || (n & 4294967295) != want_sz { return -3 }
    n
}

def hf_inflate_deflate(src_addr: long, src_len: long, dst_cap: long) noalloc -> long {
    if src_len >= 6 {
        let cmf = isolate.rd8(src_addr) as long;
        let flg = isolate.rd8(src_addr + 1) as long;
        if (cmf & 15) == 8 && (((cmf << 8) + flg) % 31) == 0 {
            let off = (flg & 32) != 0 ? 6 : 2;
            if off + 4 <= src_len {
                let n = hf_inflate_raw(src_addr + off, src_len - off - 4, dst_cap);
                if n >= 0 { return n }
            }
        }
    }
    hf_inflate_raw(src_addr, src_len, dst_cap)
}

// --- Pure noalloc DNS (/etc/hosts + UDP RFC 1035) & SSRF guard ---
def hf_is_private_ip(a: long, b: long, c: long, d: long) noalloc -> bool {
    let _ = c + d;
    if a == 127 || a == 10 || a == 0 { return true }
    if a == 172 && b >= 16 && b <= 31 { return true }
    if a == 192 && b == 168 { return true }
    if a == 169 && b == 254 { return true }
    false
}

def hf_parse_ipv4_slice(addr: long, slen: long, out_off: long) noalloc -> bool {
    let pos = 0;
    let part = 0;
    while part < 4 {
        let val = 0;
        let digits = 0;
        while pos < slen {
            let c = isolate.rd8(addr + pos) as long;
            if c >= 48 && c <= 57 {
                if digits >= 3 { return false }
                val = val * 10 + (c - 48);
                digits++;
                pos++;
            } else { break }
        }
        if digits < 1 || val > 255 { return false }
        if out_off == 0 { HF_IP[part] = val as byte; }
        else { HF_DNS_NS[part] = val as byte; }
        part++;
        if part < 4 {
            if pos >= slen || isolate.rd8(addr + pos) != 46 { return false }
            pos++;
        } else if pos != slen { return false }
    }
    true
}

def hf_format_ip_str() noalloc -> long {
    let p = 0;
    for part in 0..4 {
        let v = HF_IP[part] as long;
        if v >= 100 { HF_DNS_IPSTR[p] = (48 + v / 100) as byte; p++; }
        if v >= 10 { HF_DNS_IPSTR[p] = (48 + (v / 10) % 10) as byte; p++; }
        HF_DNS_IPSTR[p] = (48 + v % 10) as byte; p++;
        if part < 3 { HF_DNS_IPSTR[p] = 46; p++; }
    }
    HF_DNS_IPSTR[p] = 0;
    p
}

def hf_resolve_hosts() noalloc -> bool {
    let fd = syscall(257, -100, ptr_addr(&HF_HOSTS_PATH[0]), 0, 0);
    if fd < 0 { return false }
    let base = ptr_addr(&HF_DNS_BUF[0]);
    let n = syscall(0, fd, base, 8191);
    let _ = syscall(3, fd);
    if n <= 0 { return false }
    let p = 0;
    while p < n {
        let le = p;
        while le < n && isolate.rd8(base + le) != 10 { le++; }
        let ce = le;
        let k = p;
        while k < le {
            if isolate.rd8(base + k) == 35 { ce = k; break }
            k++;
        }
        let x = p;
        while x < ce && (isolate.rd8(base + x) == 32 || isolate.rd8(base + x) == 9 || isolate.rd8(base + x) == 13) { x++; }
        let ip_s = x;
        while x < ce && isolate.rd8(base + x) > 32 { x++; }
        let ip_e = x;
        if ip_e > ip_s && hf_parse_ipv4_slice(base + ip_s, ip_e - ip_s, 0) {
            while x < ce {
                while x < ce && (isolate.rd8(base + x) == 32 || isolate.rd8(base + x) == 9 || isolate.rd8(base + x) == 13) { x++; }
                let hs = x;
                while x < ce && isolate.rd8(base + x) > 32 { x++; }
                let hlen = x - hs;
                if hlen == HF_HOST_LEN {
                    let eq = true;
                    for j in 0..hlen {
                        if hf_lower(isolate.rd8(base + hs + j) as long) != (HF_HOST[j] as long) { eq = false; break }
                    }
                    if eq { return true }
                }
            }
        }
        p = le + 1;
    }
    false
}

def hf_load_nameserver() noalloc -> bool {
    HF_DNS_NS[0] = 127; HF_DNS_NS[1] = 0; HF_DNS_NS[2] = 0; HF_DNS_NS[3] = 53;
    let fd = syscall(257, -100, ptr_addr(&HF_RESOLV_PATH[0]), 0, 0);
    if fd < 0 { return true }
    let base = ptr_addr(&HF_DNS_BUF[0]);
    let n = syscall(0, fd, base, 8191);
    let _ = syscall(3, fd);
    if n <= 0 { return true }
    let p = 0;
    while p < n {
        let le = p;
        while le < n && isolate.rd8(base + le) != 10 { le++; }
        let x = p;
        while x < le && (isolate.rd8(base + x) == 32 || isolate.rd8(base + x) == 9) { x++; }
        if x + 10 < le && hf_ci_eq(base + x, 10, "nameserver") && (isolate.rd8(base + x + 10) == 32 || isolate.rd8(base + x + 10) == 9) {
            x += 10;
            while x < le && (isolate.rd8(base + x) == 32 || isolate.rd8(base + x) == 9) { x++; }
            let s = x;
            while x < le && isolate.rd8(base + x) > 32 && isolate.rd8(base + x) != 35 { x++; }
            if hf_parse_ipv4_slice(base + s, x - s, 1) { return true }
        }
        p = le + 1;
    }
    true
}

def hf_resolve_dns() noalloc -> bool {
    let _ = hf_load_nameserver();
    for i in 0..512 { HF_DNS_PKT[i] = 0; }
    HF_DNS_PKT[0] = 0x12 as byte; HF_DNS_PKT[1] = 0x34 as byte;
    HF_DNS_PKT[2] = 1; HF_DNS_PKT[5] = 1;
    let q = 12;
    let i = 0;
    while i < HF_HOST_LEN {
        let ls = i;
        while i < HF_HOST_LEN && (HF_HOST[i] as long) != 46 { i++; }
        let llen = i - ls;
        if llen < 1 || llen > 63 || q + 1 + llen + 6 >= 512 { return false }
        HF_DNS_PKT[q] = llen as byte;
        q++;
        for k in 0..llen { HF_DNS_PKT[q + k] = HF_HOST[ls + k]; }
        q += llen;
        if i < HF_HOST_LEN && (HF_HOST[i] as long) == 46 { i++; }
    }
    HF_DNS_PKT[q] = 0; q++;
    HF_DNS_PKT[q] = 0; HF_DNS_PKT[q + 1] = 1; // QTYPE A
    HF_DNS_PKT[q + 2] = 0; HF_DNS_PKT[q + 3] = 1; // QCLASS IN
    q += 4;
    let fd = syscall(41, 2, 2, 0); // AF_INET, SOCK_DGRAM
    if fd < 0 { return false }
    HF_TV[0] = 2; HF_TV[1] = 0;
    let _ = syscall(54, fd, 1, 20, ptr_addr(&HF_TV[0]), 16);
    for k in 0..16 { HF_DNS_SA[k] = 0; }
    HF_DNS_SA[0] = 2;
    HF_DNS_SA[2] = 0; HF_DNS_SA[3] = 53;
    HF_DNS_SA[4] = HF_DNS_NS[0]; HF_DNS_SA[5] = HF_DNS_NS[1];
    HF_DNS_SA[6] = HF_DNS_NS[2]; HF_DNS_SA[7] = HF_DNS_NS[3];
    let sr = syscall(44, fd, ptr_addr(&HF_DNS_PKT[0]), q, 0, ptr_addr(&HF_DNS_SA[0]), 16);
    if sr < 0 { let _ = syscall(3, fd); return false }
    let rlen = syscall(45, fd, ptr_addr(&HF_DNS_PKT[0]), 512, 0, 0, 0);
    let _ = syscall(3, fd);
    if rlen < 12 { return false }
    if (HF_DNS_PKT[0] as long) != 0x12 || (HF_DNS_PKT[1] as long) != 0x34 { return false }
    let ancount = ((HF_DNS_PKT[6] as long) << 8) | (HF_DNS_PKT[7] as long);
    if ancount < 1 { return false }
    let p = q;
    let ans = 0;
    while ans < ancount && p < rlen {
        while p < rlen {
            let lb = HF_DNS_PKT[p] as long;
            if lb == 0 { p++; break }
            if (lb & 192) == 192 { p += 2; break }
            p += 1 + lb;
        }
        if p + 10 > rlen { return false }
        let rtype = ((HF_DNS_PKT[p] as long) << 8) | (HF_DNS_PKT[p + 1] as long);
        let rclass = ((HF_DNS_PKT[p + 2] as long) << 8) | (HF_DNS_PKT[p + 3] as long);
        let rdlen = ((HF_DNS_PKT[p + 8] as long) << 8) | (HF_DNS_PKT[p + 9] as long);
        p += 10;
        if p + rdlen > rlen { return false }
        if rtype == 1 && rclass == 1 && rdlen == 4 {
            HF_IP[0] = HF_DNS_PKT[p]; HF_IP[1] = HF_DNS_PKT[p + 1];
            HF_IP[2] = HF_DNS_PKT[p + 2]; HF_IP[3] = HF_DNS_PKT[p + 3];
            return true
        }
        p += rdlen;
        ans++;
    }
    false
}

def hf_parse_url(iso: isolate.Isolate, url_h: long) noalloc -> long {
    if !value.js_is_handle(url_h, value.TAG_STR) { return -2 }
    let len = isolate.str_byte_len(iso, url_h);
    if len < 8 || len > 2048 { return -2 }
    let src = isolate.str_data_addr(iso, url_h);
    if src == 0 { return -2 }
    HF_IS_HTTPS = false;
    let i = 0;
    if len >= 8 && hf_ci_eq(src, 8, "https://") {
        HF_IS_HTTPS = true;
        i = 8;
    } else if len >= 7 && hf_ci_eq(src, 7, "http://") {
        HF_IS_HTTPS = false;
        i = 7;
    } else {
        return -2
    }
    let auth_start = i;
    while i < len {
        let c = isolate.rd8(src + i);
        if c == 47 || c == 63 || c == 35 || c <= 32 { break }
        i++;
    }
    let auth_end = i;
    if auth_end <= auth_start { return -2 }
    let colon = -1;
    let j = auth_start;
    while j < auth_end {
        let c = isolate.rd8(src + j);
        if c == 0 || c == 64 || c == 91 || c == 93 || c <= 32 { return -2 }
        if c == 58 {
            if colon >= 0 { return -2 }
            colon = j;
        }
        j++;
    }
    let host_end = colon >= 0 ? colon : auth_end;
    let host_len = host_end - auth_start;
    if host_len < 1 || host_len > 255 { return -2 }
    let port = HF_IS_HTTPS ? 443 : 80;
    if colon >= 0 {
        let k = colon + 1;
        if k >= auth_end { return -2 }
        let p = 0;
        while k < auth_end {
            let c = isolate.rd8(src + k);
            if c < 48 || c > 57 { return -2 }
            p = p * 10 + (c - 48);
            if p > 65535 { return -2 }
            k++;
        }
        if p < 1 { return -2 }
        port = p;
    }
    let k = 0;
    while k < host_len {
        HF_HOST[k] = hf_lower(isolate.rd8(src + auth_start + k)) as byte;
        k++;
    }
    HF_HOST_LEN = host_len;
    HF_PORT = port;
    // Check network capability BEFORE any DNS query!
    if !isolate.net_allowed(iso, ptr_addr(&HF_HOST[0]), HF_HOST_LEN, HF_PORT) { return -1 }
    let is_localhost = host_len == 9 && hf_ci_eq(ptr_addr(&HF_HOST[0]), 9, "localhost");
    if is_localhost {
        HF_IP[0] = 127; HF_IP[1] = 0; HF_IP[2] = 0; HF_IP[3] = 1;
    } else if hf_parse_ipv4_slice(src + auth_start, host_len, 0) {
        // Direct IPv4 literal
    } else {
        // Validate hostname characters before DNS/hosts lookup
        for hi in 0..host_len {
            let hc = HF_HOST[hi] as long;
            let okc = (hc >= 48 && hc <= 57) || (hc >= 97 && hc <= 122) || hc == 45 || hc == 46;
            if !okc { return -2 }
        }
        if hf_resolve_hosts() {
            // Matched /etc/hosts
        } else if hf_resolve_dns() {
            // SSRF / DNS-rebinding guard: block DNS responses resolving to private/loopback IPs unless explicitly allowed
            if hf_is_private_ip(HF_IP[0] as long, HF_IP[1] as long, HF_IP[2] as long, HF_IP[3] as long) {
                let ipn = hf_format_ip_str();
                if !isolate.net_allowed(iso, ptr_addr(&HF_DNS_IPSTR[0]), ipn, HF_PORT) { return -1 }
            }
        } else {
            return -4
        }
    }
    i = auth_end;
    let path_len = 0;
    if i >= len || isolate.rd8(src + i) == 35 {
        HF_PATH[0] = 47;
        path_len = 1;
    } else if isolate.rd8(src + i) == 63 {
        HF_PATH[0] = 47;
        path_len = 1;
        while i < len && isolate.rd8(src + i) != 35 {
            let c = isolate.rd8(src + i);
            if c <= 32 || c == 127 || path_len >= 1023 { return -2 }
            HF_PATH[path_len] = c as byte;
            path_len++;
            i++;
        }
    } else if isolate.rd8(src + i) == 47 {
        while i < len && isolate.rd8(src + i) != 35 {
            let c = isolate.rd8(src + i);
            if c <= 32 || c == 127 || path_len >= 1023 { return -2 }
            HF_PATH[path_len] = c as byte;
            path_len++;
            i++;
        }
    } else {
        return -2
    }
    HF_PATH_LEN = path_len;
    0
}

def hf_token_char(c: long) -> bool {
    if (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) { return true }
    c == 33 || c == 35 || c == 36 || c == 37 || c == 38 || c == 39 || c == 42 || c == 43
        || c == 45 || c == 46 || c == 94 || c == 95 || c == 96 || c == 124 || c == 126
}

// --- Standalone Headers class (Fetch spec) ---
def headers_is_instance(iso: isolate.Isolate, v: long) noalloc -> bool {
    if !value.js_is_handle(v, value.TAG_OBJ) { return false }
    let hp = isolate.intr_get(iso, 117);
    if hp == 0 { return false }
    let cur = isolate.obj_proto(iso, v);
    let lim = 0;
    while value.js_is_handle(cur, value.TAG_OBJ) && lim < 16 {
        if cur == hp { return true }
        cur = isolate.obj_proto(iso, cur);
        lim++;
    }
    false
}

def headers_pairs(iso: isolate.Isolate, hobj: long) noalloc -> long {
    if !headers_is_instance(iso, hobj) { return 0 }
    let p = isolate.obj_internal_get(iso, hobj);
    if value.js_is_handle(p, value.TAG_ARR) { return p }
    0
}

def headers_norm_name(iso: isolate.Isolate, nv: long) noalloc -> long {
    let ns = to_str_val(iso, nv);
    if iso.has_exc || !value.js_is_handle(ns, value.TAG_STR) { return 0 }
    let nl = isolate.str_byte_len(iso, ns);
    if nl < 1 || nl > 255 {
        raise_builtin(iso, 1, "Headers: invalid header name");
        return 0
    }
    let na = isolate.str_data_addr(iso, ns);
    for i in 0..nl {
        let c = isolate.rd8(na + i) as long;
        if !hf_token_char(c) {
            raise_builtin(iso, 1, "Headers: invalid header name");
            return 0
        }
        HF_HLOW[i] = hf_lower(c) as byte;
    }
    isolate.alloc_str_bytes(iso, ptr_addr(&HF_HLOW[0]), nl, false)
}

def headers_norm_val(iso: isolate.Isolate, vv: long) noalloc -> long {
    let vs = to_str_val(iso, vv);
    if iso.has_exc || !value.js_is_handle(vs, value.TAG_STR) { return 0 }
    let vl = isolate.str_byte_len(iso, vs);
    let va = isolate.str_data_addr(iso, vs);
    let s = 0;
    while s < vl {
        let c = isolate.rd8(va + s) as long;
        if c == 9 || c == 10 || c == 13 || c == 32 { s++; } else { break }
    }
    let e = vl;
    while e > s {
        let c = isolate.rd8(va + e - 1) as long;
        if c == 9 || c == 10 || c == 13 || c == 32 { e--; } else { break }
    }
    for i in s..e {
        let c = isolate.rd8(va + i) as long;
        if c == 0 || c == 10 || c == 13 {
            raise_builtin(iso, 1, "Headers: invalid header value");
            return 0
        }
    }
    if e <= s { return isolate.alloc_str_from_y(iso, "", false) }
    isolate.alloc_str_bytes(iso, va + s, e - s, false)
}

def headers_new(iso: isolate.Isolate) noalloc -> long {
    let hp = isolate.intr_get(iso, 117);
    let o = isolate.alloc_obj_proto(iso, hp, isolate.CLS_ORDINARY);
    if o == 0 { return 0 }
    let pairs = isolate.alloc_arr(iso, 8);
    if pairs == 0 { isolate.release_obj(iso, o); return 0 }
    isolate.obj_internal_set(iso, o, pairs);
    let _ = isolate.release_arr(iso, pairs);
    o
}

def headers_append_raw(iso: isolate.Isolate, hobj: long, k_h: long, v_h: long) noalloc -> void {
    let pairs = headers_pairs(iso, hobj);
    if pairs == 0 { return }
    let pair = isolate.alloc_arr(iso, 2);
    if pair == 0 { return }
    let _ = isolate.arr_push(iso, pair, k_h);
    let _ = isolate.arr_push(iso, pair, v_h);
    let _ = isolate.arr_push(iso, pairs, pair);
    let _ = isolate.release_arr(iso, pair);
}

def headers_append_impl(iso: isolate.Isolate, hobj: long, nv: long, vv: long) noalloc -> long {
    if headers_pairs(iso, hobj) == 0 { raise_builtin(iso, 1, "Illegal invocation"); return value.js_undef() }
    let kh = headers_norm_name(iso, nv);
    if kh == 0 { return value.js_undef() }
    let vh = headers_norm_val(iso, vv);
    if vh == 0 { let _ = isolate.release_str(iso, kh); return value.js_undef() }
    headers_append_raw(iso, hobj, kh, vh);
    let _ = isolate.release_str(iso, kh);
    let _ = isolate.release_str(iso, vh);
    value.js_undef()
}

def headers_set_impl(iso: isolate.Isolate, hobj: long, nv: long, vv: long) noalloc -> long {
    let pairs = headers_pairs(iso, hobj);
    if pairs == 0 { raise_builtin(iso, 1, "Illegal invocation"); return value.js_undef() }
    let kh = headers_norm_name(iso, nv);
    if kh == 0 { return value.js_undef() }
    let vh = headers_norm_val(iso, vv);
    if vh == 0 { let _ = isolate.release_str(iso, kh); return value.js_undef() }
    let out = isolate.alloc_arr(iso, 8);
    let placed = false;
    let n = isolate.arr_len(iso, pairs);
    for i in 0..n {
        let pair = isolate.arr_get(iso, pairs, i);
        if ops.strict_eq(iso, isolate.arr_get(iso, pair, 0), kh) {
            if !placed {
                let np = isolate.alloc_arr(iso, 2);
                let _ = isolate.arr_push(iso, np, kh);
                let _ = isolate.arr_push(iso, np, vh);
                let _ = isolate.arr_push(iso, out, np);
                let _ = isolate.release_arr(iso, np);
                placed = true;
            }
        } else {
            let _ = isolate.arr_push(iso, out, pair);
        }
    }
    if !placed {
        let np = isolate.alloc_arr(iso, 2);
        let _ = isolate.arr_push(iso, np, kh);
        let _ = isolate.arr_push(iso, np, vh);
        let _ = isolate.arr_push(iso, out, np);
        let _ = isolate.release_arr(iso, np);
    }
    isolate.obj_internal_set(iso, hobj, out);
    let _ = isolate.release_arr(iso, out);
    let _ = isolate.release_str(iso, kh);
    let _ = isolate.release_str(iso, vh);
    value.js_undef()
}

def headers_delete_impl(iso: isolate.Isolate, hobj: long, nv: long) noalloc -> long {
    let pairs = headers_pairs(iso, hobj);
    if pairs == 0 { raise_builtin(iso, 1, "Illegal invocation"); return value.js_undef() }
    let kh = headers_norm_name(iso, nv);
    if kh == 0 { return value.js_undef() }
    let out = isolate.alloc_arr(iso, 8);
    let n = isolate.arr_len(iso, pairs);
    for i in 0..n {
        let pair = isolate.arr_get(iso, pairs, i);
        if !ops.strict_eq(iso, isolate.arr_get(iso, pair, 0), kh) {
            let _ = isolate.arr_push(iso, out, pair);
        }
    }
    isolate.obj_internal_set(iso, hobj, out);
    let _ = isolate.release_arr(iso, out);
    let _ = isolate.release_str(iso, kh);
    value.js_undef()
}

def headers_get_impl(iso: isolate.Isolate, hobj: long, nv: long) noalloc -> long {
    let pairs = headers_pairs(iso, hobj);
    if pairs == 0 { raise_builtin(iso, 1, "Illegal invocation"); return value.js_null() }
    let kh = headers_norm_name(iso, nv);
    if kh == 0 { return value.js_null() }
    let n = isolate.arr_len(iso, pairs);
    let pos = 0;
    let found = 0;
    for i in 0..n {
        let pair = isolate.arr_get(iso, pairs, i);
        if ops.strict_eq(iso, isolate.arr_get(iso, pair, 0), kh) {
            let vh = isolate.arr_get(iso, pair, 1);
            let vl = isolate.str_byte_len(iso, vh);
            let va = isolate.str_data_addr(iso, vh);
            if found > 0 && pos + 2 < 8192 {
                HF_HVALBUF[pos] = 44; HF_HVALBUF[pos + 1] = 32; pos += 2;
            }
            for j in 0..vl {
                if pos < 8191 { HF_HVALBUF[pos] = isolate.rd8(va + j) as byte; pos++; }
            }
            found++;
        }
    }
    let _ = isolate.release_str(iso, kh);
    if found == 0 { return value.js_null() }
    isolate.alloc_str_bytes(iso, ptr_addr(&HF_HVALBUF[0]), pos, false)
}

def headers_has_impl(iso: isolate.Isolate, hobj: long, nv: long) noalloc -> long {
    let pairs = headers_pairs(iso, hobj);
    if pairs == 0 { raise_builtin(iso, 1, "Illegal invocation"); return value.js_bool(false) }
    let kh = headers_norm_name(iso, nv);
    if kh == 0 { return value.js_bool(false) }
    let n = isolate.arr_len(iso, pairs);
    let ok = false;
    for i in 0..n {
        let pair = isolate.arr_get(iso, pairs, i);
        if ops.strict_eq(iso, isolate.arr_get(iso, pair, 0), kh) { ok = true; break }
    }
    let _ = isolate.release_str(iso, kh);
    value.js_bool(ok)
}

def headers_get_set_cookie_impl(iso: isolate.Isolate, hobj: long) noalloc -> long {
    let pairs = headers_pairs(iso, hobj);
    if pairs == 0 { raise_builtin(iso, 1, "Illegal invocation"); return value.js_undef() }
    let out = isolate.alloc_arr(iso, 4);
    let sc = isolate.alloc_str_from_y(iso, "set-cookie", false);
    let n = isolate.arr_len(iso, pairs);
    for i in 0..n {
        let pair = isolate.arr_get(iso, pairs, i);
        if ops.strict_eq(iso, isolate.arr_get(iso, pair, 0), sc) {
            let _ = isolate.arr_push(iso, out, isolate.arr_get(iso, pair, 1));
        }
    }
    let _ = isolate.release_str(iso, sc);
    out
}

def headers_str_cmp(iso: isolate.Isolate, a: long, b: long) noalloc -> long {
    let al = isolate.str_byte_len(iso, a);
    let bl = isolate.str_byte_len(iso, b);
    let aa = isolate.str_data_addr(iso, a);
    let ba = isolate.str_data_addr(iso, b);
    let m = al < bl ? al : bl;
    for i in 0..m {
        let ca = isolate.rd8(aa + i) as long;
        let cb = isolate.rd8(ba + i) as long;
        if ca < cb { return -1 }
        if ca > cb { return 1 }
    }
    if al < bl { return -1 }
    if al > bl { return 1 }
    0
}

def headers_sorted_pairs(iso: isolate.Isolate, hobj: long) noalloc -> long {
    let pairs = headers_pairs(iso, hobj);
    if pairs == 0 { return 0 }
    let sc = isolate.alloc_str_from_y(iso, "set-cookie", false);
    let combined = isolate.alloc_arr(iso, 8);
    let n = isolate.arr_len(iso, pairs);
    for i in 0..n {
        let pair = isolate.arr_get(iso, pairs, i);
        let k = isolate.arr_get(iso, pair, 0);
        let v = isolate.arr_get(iso, pair, 1);
        if ops.strict_eq(iso, k, sc) {
            let np = isolate.alloc_arr(iso, 2);
            let _ = isolate.arr_push(iso, np, k);
            let _ = isolate.arr_push(iso, np, v);
            let _ = isolate.arr_push(iso, combined, np);
            let _ = isolate.release_arr(iso, np);
        } else {
            let cn = isolate.arr_len(iso, combined);
            let found = -1;
            for j in 0..cn {
                let cp = isolate.arr_get(iso, combined, j);
                if ops.strict_eq(iso, isolate.arr_get(iso, cp, 0), k) { found = j; break }
            }
            if found < 0 {
                let np = isolate.alloc_arr(iso, 2);
                let _ = isolate.arr_push(iso, np, k);
                let _ = isolate.arr_push(iso, np, v);
                let _ = isolate.arr_push(iso, combined, np);
                let _ = isolate.release_arr(iso, np);
            } else {
                let cp = isolate.arr_get(iso, combined, found);
                let oldv = isolate.arr_get(iso, cp, 1);
                let ol = isolate.str_byte_len(iso, oldv);
                let oa = isolate.str_data_addr(iso, oldv);
                let vl = isolate.str_byte_len(iso, v);
                let va = isolate.str_data_addr(iso, v);
                let pos = 0;
                for x in 0..ol { if pos < 8191 { HF_HVALBUF[pos] = isolate.rd8(oa + x) as byte; pos++; } }
                if pos + 2 < 8192 { HF_HVALBUF[pos] = 44; HF_HVALBUF[pos + 1] = 32; pos += 2; }
                for x in 0..vl { if pos < 8191 { HF_HVALBUF[pos] = isolate.rd8(va + x) as byte; pos++; } }
                let nv = isolate.alloc_str_bytes(iso, ptr_addr(&HF_HVALBUF[0]), pos, false);
                let _ = isolate.arr_set(iso, cp, 1, nv);
                let _ = isolate.release_str(iso, nv);
            }
        }
    }
    let _ = isolate.release_str(iso, sc);
    // Insertion sort by header name
    let cn = isolate.arr_len(iso, combined);
    let i = 1;
    while i < cn {
        let cur = isolate.arr_get(iso, combined, i);
        isolate.retain_val(iso, cur);
        let ck = isolate.arr_get(iso, cur, 0);
        let j = i - 1;
        while j >= 0 {
            let prev = isolate.arr_get(iso, combined, j);
            if headers_str_cmp(iso, isolate.arr_get(iso, prev, 0), ck) > 0 {
                let _ = isolate.arr_set(iso, combined, j + 1, prev);
                j--;
            } else { break }
        }
        let _ = isolate.arr_set(iso, combined, j + 1, cur);
        isolate.release_val(iso, cur);
        i++;
    }
    combined
}

def headers_construct(iso: isolate.Isolate, args: long) noalloc -> long {
    let o = headers_new(iso);
    if o == 0 { return value.js_undef() }
    let init = arg_at(iso, args, 0);
    if value.js_is_undef(init) || value.js_is_null(init) { return o }
    if headers_is_instance(iso, init) {
        let src = headers_pairs(iso, init);
        let n = isolate.arr_len(iso, src);
        for i in 0..n {
            let pair = isolate.arr_get(iso, src, i);
            headers_append_raw(iso, o, isolate.arr_get(iso, pair, 0), isolate.arr_get(iso, pair, 1));
        }
        return o
    }
    if value.js_is_handle(init, value.TAG_ARR) {
        let n = isolate.arr_len(iso, init);
        for i in 0..n {
            let entry = isolate.arr_get(iso, init, i);
            if !value.js_is_handle(entry, value.TAG_ARR) || isolate.arr_len(iso, entry) != 2 {
                raise_builtin(iso, 1, "Headers: sequence entry must be a 2-element pair");
                return o
            }
            let _ = headers_append_impl(iso, o, isolate.arr_get(iso, entry, 0), isolate.arr_get(iso, entry, 1));
            if iso.has_exc { return o }
        }
        return o
    }
    if value.js_is_handle(init, value.TAG_OBJ) {
        let keys = isolate.obj_own_keys(iso, init);
        if keys != 0 {
            let kn = isolate.arr_len(iso, keys);
            for i in 0..kn {
                let kv = isolate.arr_get(iso, keys, i);
                if !value.js_is_handle(kv, value.TAG_STR) { continue }
                let key = ops.op_key(iso, kv);
                let vv = isolate.obj_get_prop(iso, init, key);
                let _ = headers_append_impl(iso, o, kv, vv);
                if iso.has_exc { break }
            }
            let _ = isolate.release_arr(iso, keys);
        }
        return o
    }
    raise_builtin(iso, 1, "Headers: invalid init argument");
    o
}

def hf_method_is(lit: str) -> bool {
    if HF_METHOD_LEN != len(lit) { return false }
    for i in 0..HF_METHOD_LEN {
        if hf_lower(HF_METHOD[i] as long) != (lit[i] as long) { return false }
    }
    true
}

def hf_extra_byte(c: long) noalloc -> void {
    if HF_EXTRA_LEN < 8191 {
        HF_EXTRA[HF_EXTRA_LEN] = c as byte;
        HF_EXTRA_LEN++;
    }
}

def hf_extra_append_ctype(ct: str) noalloc -> void {
    hf_extra_append_lit("Content-Type: ");
    for i in 0..len(ct) { hf_extra_byte(ct[i] as long); }
    hf_extra_append_lit("\r\n");
}

def hf_extra_append_lit(s: str) noalloc -> void {
    for i in 0..len(s) { hf_extra_byte(s[i] as long); }
}

def hf_append_header(iso: isolate.Isolate, name_h: long, val_h: long) -> long {
    let nl = isolate.str_byte_len(iso, name_h);
    let vl = isolate.str_byte_len(iso, val_h);
    if nl <= 0 || nl > 256 || vl < 0 || vl > 4096 { return -2 }
    let na = isolate.str_data_addr(iso, name_h);
    let va = isolate.str_data_addr(iso, val_h);
    for i in 0..nl {
        let c = isolate.rd8(na + i) as long;
        if c <= 32 || c == 58 || c >= 127 { return -2 }
    }
    for i in 0..vl {
        let c = isolate.rd8(va + i) as long;
        if c == 0 || c == 10 || c == 13 { return -2 }
    }
    let forbidden = false;
    if hf_ci_eq(na, nl, "host") || hf_ci_eq(na, nl, "connection") || hf_ci_eq(na, nl, "content-length") {
        forbidden = true;
    }
    if hf_ci_eq(na, nl, "content-type") { HF_HAS_CT = true; }
    if hf_ci_eq(na, nl, "accept-encoding") { HF_HAS_AE = true; }
    if forbidden { return 0 }
    if HF_EXTRA_LEN + nl + vl + 4 > 8192 { return -2 }
    for i in 0..nl { hf_extra_byte(isolate.rd8(na + i) as long); }
    hf_extra_byte(58);
    hf_extra_byte(32);
    for i in 0..vl { hf_extra_byte(isolate.rd8(va + i) as long); }
    hf_extra_byte(13);
    hf_extra_byte(10);
    0
}

def hf_parse_init(iso: isolate.Isolate, init: long) -> long {
    HF_METHOD_LEN = 0;
    HF_EXTRA_LEN = 0;
    HF_REQBODY_LEN = 0;
    HF_HAS_BODY = false;
    HF_HAS_CT = false;
    HF_HAS_AE = false;
    HF_SKIP_ENTITY = false;
    if !value.js_is_handle(init, value.TAG_OBJ) { return 0 }
    let mv = isolate.obj_get_prop(iso, init, isolate.intern_atom_str(iso, "method"));
    if !value.js_is_undef(mv) && !value.js_is_null(mv) {
        if !value.js_is_handle(mv, value.TAG_STR) { return -1 }
        let mn = isolate.str_byte_len(iso, mv);
        if mn > 0 {
            if mn > 15 { return -1 }
            let ma = isolate.str_data_addr(iso, mv);
            for i in 0..mn {
                let c = isolate.rd8(ma + i) as long;
                if c >= 97 && c <= 122 { c = c - 32; }
                if !hf_token_char(c) { return -1 }
                HF_METHOD[i] = c as byte;
            }
            HF_METHOD_LEN = mn;
        }
    }
    let hv = isolate.obj_get_prop(iso, init, isolate.intern_atom_str(iso, "headers"));
    if !value.js_is_undef(hv) && !value.js_is_null(hv) {
        if headers_is_instance(iso, hv) {
            let hp = headers_pairs(iso, hv);
            let hn = isolate.arr_len(iso, hp);
            for i in 0..hn {
                let pair = isolate.arr_get(iso, hp, i);
                let r = hf_append_header(iso, isolate.arr_get(iso, pair, 0), isolate.arr_get(iso, pair, 1));
                if r < 0 { return r }
            }
        } else if value.js_is_handle(hv, value.TAG_ARR) {
            let hn = isolate.arr_len(iso, hv);
            for i in 0..hn {
                let pair = isolate.arr_get(iso, hv, i);
                if !value.js_is_handle(pair, value.TAG_ARR) || isolate.arr_len(iso, pair) != 2 { return -2 }
                let ks = to_str_val(iso, isolate.arr_get(iso, pair, 0));
                let vs = to_str_val(iso, isolate.arr_get(iso, pair, 1));
                if iso.has_exc { iso.has_exc = false; iso.pending_exc = value.js_undef(); return -2 }
                let r = hf_append_header(iso, ks, vs);
                if r < 0 { return r }
            }
        } else if value.js_is_handle(hv, value.TAG_OBJ) {
            let keys = isolate.obj_own_keys(iso, hv);
            if keys == 0 { return -2 }
            let kn = isolate.arr_len(iso, keys);
            let hres = 0;
            for i in 0..kn {
                let kv = isolate.arr_get(iso, keys, i);
                if !value.js_is_handle(kv, value.TAG_STR) { continue }
                let key = ops.op_key(iso, kv);
                let vv = isolate.obj_get_prop(iso, hv, key);
                if value.js_is_undef(vv) || value.js_is_handle(vv, value.TAG_CLOSURE) { continue }
                let vs = to_str_val(iso, vv);
                if iso.has_exc {
                    iso.has_exc = false;
                    iso.pending_exc = value.js_undef();
                    hres = -2;
                    break
                }
                if !value.js_is_handle(vs, value.TAG_STR) { hres = -2; break }
                let r = hf_append_header(iso, kv, vs);
                if r < 0 { hres = r; break }
            }
            let _ = isolate.release_arr(iso, keys);
            if hres < 0 { return hres }
        } else {
            return -2
        }
    }
    let bv = isolate.obj_get_prop(iso, init, isolate.intern_atom_str(iso, "body"));
    if !value.js_is_undef(bv) && !value.js_is_null(bv) {
        if HF_METHOD_LEN == 0 || hf_method_is("get") || hf_method_is("head") { return -3 }
        let default_ct = "";
        if value.js_is_handle(bv, value.TAG_STR) {
            let bn = isolate.str_byte_len(iso, bv);
            if bn > 65536 { return -5 }
            let ba = isolate.str_data_addr(iso, bv);
            for i in 0..bn { HF_BODY[i] = isolate.rd8(ba + i) as byte; }
            HF_REQBODY_LEN = bn;
            default_ct = "text/plain;charset=UTF-8";
        } else if usp_pairs(iso, bv) != 0 {
            let s = usp_to_string_impl(iso, bv);
            if s == 0 { return -4 }
            let bn = isolate.str_byte_len(iso, s);
            if bn > 65536 { let _ = isolate.release_str(iso, s); return -5 }
            let ba = isolate.str_data_addr(iso, s);
            for i in 0..bn { HF_BODY[i] = isolate.rd8(ba + i) as byte; }
            HF_REQBODY_LEN = bn;
            let _ = isolate.release_str(iso, s);
            default_ct = "application/x-www-form-urlencoded;charset=UTF-8";
        } else if value.js_is_handle(bv, value.TAG_OBJ) && isolate.obj_class(iso, bv) == isolate.CLS_TYPED_ARRAY {
            let meta = ta_meta(iso, bv);
            if meta == 0 || value.js_as_int(isolate.arr_get(iso, meta, 3)) != TA_UINT8 { return -4 }
            let bytes = ab_bytes(iso, isolate.arr_get(iso, meta, 0));
            let off = value.js_as_int(isolate.arr_get(iso, meta, 1));
            let blen = value.js_as_int(isolate.arr_get(iso, meta, 2));
            if bytes == 0 || off < 0 || blen < 0 || off + blen > isolate.arr_len(iso, bytes) { return -4 }
            if blen > 65536 { return -5 }
            for i in 0..blen {
                HF_BODY[i] = (value.js_as_int(isolate.arr_get(iso, bytes, off + i)) & 255) as byte;
            }
            HF_REQBODY_LEN = blen;
        } else if value.js_is_handle(bv, value.TAG_OBJ) && isolate.obj_class(iso, bv) == isolate.CLS_ARRAYBUFFER {
            let bytes = ab_bytes(iso, bv);
            if bytes == 0 { return -4 }
            let blen = isolate.arr_len(iso, bytes);
            if blen > 65536 { return -5 }
            for i in 0..blen {
                HF_BODY[i] = (value.js_as_int(isolate.arr_get(iso, bytes, i)) & 255) as byte;
            }
            HF_REQBODY_LEN = blen;
        } else {
            return -4
        }
        HF_HAS_BODY = true;
        if !HF_HAS_CT && len(default_ct) > 0 { hf_extra_append_ctype(default_ct); }
    }
    0
}

def hf_build_request() noalloc -> void {
    HF_REQ_LEN = 0;
    if HF_METHOD_LEN == 0 {
        hf_put_str("GET ");
    } else {
        for i in 0..HF_METHOD_LEN { hf_put_byte(HF_METHOD[i] as long); }
        hf_put_byte(32);
    }
    let i = 0;
    while i < HF_PATH_LEN {
        hf_put_byte(HF_PATH[i] as long);
        i++;
    }
    hf_put_str(" HTTP/1.1\r\nHost: ");
    i = 0;
    while i < HF_HOST_LEN {
        hf_put_byte(HF_HOST[i] as long);
        i++;
    }
    let def_port = HF_IS_HTTPS ? 443 : 80;
    if HF_PORT != def_port {
        hf_put_byte(58);
        hf_put_uint(HF_PORT);
    }
    hf_put_str("\r\nAccept: */*\r\n");
    if !HF_HAS_AE {
        hf_put_str("Accept-Encoding: gzip, deflate\r\n");
    }
    hf_put_str("Connection: close\r\n");
    let x = 0;
    let eb = ptr_addr(&HF_EXTRA[0]);
    while x < HF_EXTRA_LEN {
        let le = x;
        while le + 1 < HF_EXTRA_LEN && !(isolate.rd8(eb + le) == 13 && isolate.rd8(eb + le + 1) == 10) { le++; }
        if le + 1 >= HF_EXTRA_LEN { le = HF_EXTRA_LEN; }
        let skip = false;
        if HF_SKIP_ENTITY {
            let col = -1;
            let jj = x;
            while jj < le {
                if col < 0 && isolate.rd8(eb + jj) == 58 { col = jj; }
                jj++;
            }
            if col > x {
                let nl = col - x;
                if hf_ci_eq(eb + x, nl, "content-type") || hf_ci_eq(eb + x, nl, "content-length")
                    || hf_ci_eq(eb + x, nl, "content-encoding") || hf_ci_eq(eb + x, nl, "content-language")
                    || hf_ci_eq(eb + x, nl, "content-location") {
                    skip = true;
                }
            }
        }
        if !skip {
            let k = x;
            while k < le + 2 && k < HF_EXTRA_LEN {
                hf_put_byte(isolate.rd8(eb + k) as long);
                k++;
            }
        }
        x = le + 2;
    }
    if HF_HAS_BODY {
        hf_put_str("Content-Length: ");
        hf_put_uint(HF_REQBODY_LEN);
        hf_put_str("\r\n");
    }
    hf_put_str("\r\n");
    if HF_HAS_BODY {
        for j in 0..HF_REQBODY_LEN { hf_put_byte(HF_BODY[j] as long); }
    }
}

def hf_connect() noalloc -> long {
    let fd = syscall(41, 2, 1, 0);
    if fd < 0 { return -1 }
    HF_TV[0] = 2; HF_TV[1] = 0;
    let _ = syscall(54, fd, 1, 20, ptr_addr(&HF_TV[0]), 16);
    let _ = syscall(54, fd, 1, 21, ptr_addr(&HF_TV[0]), 16);
    let i = 0;
    while i < 16 { HF_SA[i] = 0; i++; }
    HF_SA[0] = 2;
    HF_SA[2] = (HF_PORT >> 8) as byte;
    HF_SA[3] = (HF_PORT & 255) as byte;
    HF_SA[4] = HF_IP[0];
    HF_SA[5] = HF_IP[1];
    HF_SA[6] = HF_IP[2];
    HF_SA[7] = HF_IP[3];
    let rc = syscall(42, fd, ptr_addr(&HF_SA[0]), 16);
    if rc < 0 {
        let _ = syscall(3, fd);
        return -1
    }
    fd
}

def hf_send_all(fd: long, n: long) noalloc -> long {
    let addr = ptr_addr(&HF_REQ[0]);
    let off = 0;
    while off < n {
        let r = syscall(44, fd, addr + off, n - off, 0x4000, 0, 0);
        if r == -4 { continue; }
        if r <= 0 { return -1 }
        off += r;
    }
    0
}

def hf_parse_response_buf(total: long) noalloc -> long {
    HF_USE_INFLATE = false;
    HF_INFLATE_LEN = 0;
    HF_CONTENT_ENC = 0;
    if total < 12 { return -2 }
    let base = ptr_addr(&HF_RBUF[0]);
    HF_TOTAL = total;
    let line_end = -1;
    let i = 0;
    while i + 1 < total {
        if isolate.rd8(base + i) == 13 && isolate.rd8(base + i + 1) == 10 {
            line_end = i;
            break
        }
        i++;
    }
    if line_end < 0 { return -2 }
    let sp = -1;
    i = 0;
    while i < line_end {
        if isolate.rd8(base + i) == 32 { sp = i; break }
        i++;
    }
    if sp < 0 || sp + 3 >= line_end { return -2 }
    let c0 = isolate.rd8(base + sp + 1);
    let c1 = isolate.rd8(base + sp + 2);
    let c2 = isolate.rd8(base + sp + 3);
    if c0 < 48 || c0 > 57 || c1 < 48 || c1 > 57 || c2 < 48 || c2 > 57 { return -2 }
    HF_STATUS = (c0 - 48) * 100 + (c1 - 48) * 10 + (c2 - 48);
    let rs = sp + 4;
    while rs < line_end && isolate.rd8(base + rs) == 32 { rs++; }
    HF_REASON_START = rs;
    HF_REASON_LEN = line_end - rs;
    let hdr_end = -1;
    i = line_end;
    while i + 3 < total {
        if isolate.rd8(base + i) == 13 && isolate.rd8(base + i + 1) == 10
            && isolate.rd8(base + i + 2) == 13 && isolate.rd8(base + i + 3) == 10 {
            hdr_end = i;
            break
        }
        i++;
    }
    if hdr_end < 0 { return -2 }
    HF_HDRS_START = line_end + 2;
    HF_HDRS_END = hdr_end;
    HF_BODY_START = hdr_end + 4;
    HF_CONTENT_LEN = -1;
    HF_CHUNKED = false;
    let p = HF_HDRS_START;
    while p < HF_HDRS_END {
        let le = p;
        while le + 1 < HF_HDRS_END {
            if isolate.rd8(base + le) == 13 && isolate.rd8(base + le + 1) == 10 { break }
            le++;
        }
        if le + 1 >= HF_HDRS_END { le = HF_HDRS_END; }
        let col = -1;
        let x = p;
        while x < le {
            if col < 0 && isolate.rd8(base + x) == 58 { col = x; }
            x++;
        }
        if col > p {
            let nlen = col - p;
            let vstart = col + 1;
            while vstart < le && (isolate.rd8(base + vstart) == 32 || isolate.rd8(base + vstart) == 9) { vstart++; }
            let vend = le;
            while vend > vstart && (isolate.rd8(base + vend - 1) == 32 || isolate.rd8(base + vend - 1) == 9) { vend--; }
            if hf_ci_eq(base + p, nlen, "content-length") {
                let cv = 0;
                let ok = true;
                let y = vstart;
                while y < vend {
                    let c = isolate.rd8(base + y);
                    if c < 48 || c > 57 { ok = false; break }
                    cv = cv * 10 + (c - 48);
                    y++;
                }
                if ok { HF_CONTENT_LEN = cv; }
            } else if hf_ci_eq(base + p, nlen, "transfer-encoding") {
                if hf_contains_ci(base + vstart, vend - vstart, "chunked") { HF_CHUNKED = true; }
            } else if hf_ci_eq(base + p, nlen, "content-encoding") {
                let elen = vend - vstart;
                if hf_ci_eq(base + vstart, elen, "gzip") || hf_ci_eq(base + vstart, elen, "x-gzip") {
                    HF_CONTENT_ENC = 1;
                } else if hf_ci_eq(base + vstart, elen, "deflate") {
                    HF_CONTENT_ENC = 2;
                } else if hf_ci_eq(base + vstart, elen, "identity") || elen == 0 {
                    HF_CONTENT_ENC = 0;
                } else {
                    HF_CONTENT_ENC = 3;
                }
            }
        }
        p = le + 2;
    }
    if HF_CHUNKED {
        let src = HF_BODY_START;
        let dst = HF_BODY_START;
        let okc = true;
        let donec = false;
        while !donec && okc {
            if src + 2 > total { okc = false; break }
            let sz = 0;
            let digits = 0;
            while src < total && isolate.rd8(base + src) != 13 {
                let c = isolate.rd8(base + src);
                let d = -1;
                if c >= 48 && c <= 57 { d = c - 48; }
                else if c >= 97 && c <= 102 { d = c - 87; }
                else if c >= 65 && c <= 70 { d = c - 55; }
                if d < 0 { okc = false; break }
                sz = sz * 16 + d;
                if sz > 131072 { okc = false; break }
                digits++;
                src++;
            }
            if !okc || digits < 1 || src + 1 >= total || isolate.rd8(base + src) != 13 || isolate.rd8(base + src + 1) != 10 {
                okc = false;
                break
            }
            src += 2;
            if sz == 0 { donec = true; break }
            if src + sz > total { okc = false; break }
            let k = 0;
            while k < sz {
                HF_RBUF[dst + k] = HF_RBUF[src + k];
                k++;
            }
            dst += sz;
            src += sz;
            if src + 1 < total && isolate.rd8(base + src) == 13 && isolate.rd8(base + src + 1) == 10 {
                src += 2;
            } else {
                okc = false;
                break
            }
        }
        if !okc { return -3 }
        HF_BODY_LEN = dst - HF_BODY_START;
    } else {
        let avail = total - HF_BODY_START;
        if avail < 0 { avail = 0; }
        if HF_CONTENT_LEN >= 0 && HF_CONTENT_LEN < avail {
            HF_BODY_LEN = HF_CONTENT_LEN;
        } else {
            HF_BODY_LEN = avail;
        }
    }
    if HF_CONTENT_ENC == 3 { return -3 }
    if HF_CONTENT_ENC == 1 && HF_BODY_LEN > 0 {
        let n = hf_gunzip(base + HF_BODY_START, HF_BODY_LEN, 262144);
        if n < 0 { return -3 }
        HF_USE_INFLATE = true;
        HF_INFLATE_LEN = n;
        HF_BODY_LEN = n;
    } else if HF_CONTENT_ENC == 2 && HF_BODY_LEN > 0 {
        let n = hf_inflate_deflate(base + HF_BODY_START, HF_BODY_LEN, 262144);
        if n < 0 { return -3 }
        HF_USE_INFLATE = true;
        HF_INFLATE_LEN = n;
        HF_BODY_LEN = n;
    }
    0
}

def hf_read_response(fd: long) noalloc -> long {
    let base = ptr_addr(&HF_RBUF[0]);
    let total = 0;
    let err = 0;
    while total < 131072 {
        let n = syscall(0, fd, base + total, 131072 - total);
        if n == -4 { continue; }
        if n < 0 { err = -1; break; }
        if n == 0 { break; }
        total += n;
    }
    let _ = syscall(3, fd);
    if err < 0 { return -1 }
    hf_parse_response_buf(total)
}

def hf_rd_fd(buf_addr: long, idx: long) noalloc -> long {
    let o = idx * 4;
    let b0 = isolate.rd8(buf_addr + o) as long;
    let b1 = isolate.rd8(buf_addr + o + 1) as long;
    let b2 = isolate.rd8(buf_addr + o + 2) as long;
    let b3 = isolate.rd8(buf_addr + o + 3) as long;
    b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
}

def hf_tls_exchange() noalloc -> long {
    // Prepare SNI = HF_HOST, connect = resolved_ip:port
    for i in 0..HF_HOST_LEN { HF_TLS_SNI[i] = HF_HOST[i]; }
    HF_TLS_SNI[HF_HOST_LEN] = 0;
    let ipn = hf_format_ip_str();
    let cp = 0;
    for i in 0..ipn { HF_TLS_CONN[cp] = HF_DNS_IPSTR[i]; cp++; }
    HF_TLS_CONN[cp] = 58; cp++;
    let pt = HF_PORT;
    let pn = 0;
    while pt > 0 && pn < 6 { HF_TMP[pn] = (48 + pt % 10) as byte; pt = pt / 10; pn++; }
    while pn > 0 { pn--; HF_TLS_CONN[cp] = HF_TMP[pn]; cp++; }
    HF_TLS_CONN[cp] = 0;

    let pin_a = ptr_addr(&HF_TLS_PIN[0]);
    let pout_a = ptr_addr(&HF_TLS_POUT[0]);
    if syscall(22, pin_a) < 0 { return -1 }
    if syscall(22, pout_a) < 0 {
        let _ = syscall(3, hf_rd_fd(pin_a, 0));
        let _ = syscall(3, hf_rd_fd(pin_a, 1));
        return -1
    }
    let in_r = hf_rd_fd(pin_a, 0);
    let in_w = hf_rd_fd(pin_a, 1);
    let out_r = hf_rd_fd(pout_a, 0);
    let out_w = hf_rd_fd(pout_a, 1);
    let devnull = syscall(257, -100, ptr_addr(&HF_DEVNULL_PATH[0]), 2, 0);

    HF_TLS_ARGV[0] = ptr_addr(&HF_TLS_BIN[0]);
    HF_TLS_ARGV[1] = ptr_addr(&HF_TLS_A1[0]);
    HF_TLS_ARGV[2] = ptr_addr(&HF_TLS_A2[0]);
    HF_TLS_ARGV[3] = ptr_addr(&HF_TLS_A3[0]);
    HF_TLS_ARGV[4] = ptr_addr(&HF_TLS_A4[0]);
    HF_TLS_ARGV[5] = ptr_addr(&HF_TLS_A5[0]);
    HF_TLS_ARGV[6] = ptr_addr(&HF_TLS_SNI[0]);
    HF_TLS_ARGV[7] = ptr_addr(&HF_TLS_A6[0]);
    HF_TLS_ARGV[8] = ptr_addr(&HF_TLS_CONN[0]);
    if isolate.tls_ca_len() > 0 {
        HF_TLS_ARGV[9] = ptr_addr(&HF_TLS_A7[0]);
        HF_TLS_ARGV[10] = isolate.tls_ca_addr();
        HF_TLS_ARGV[11] = 0;
    } else {
        HF_TLS_ARGV[9] = 0;
    }
    HF_TLS_ENVP[0] = 0;

    let pid = syscall(57);
    if pid < 0 {
        let _ = syscall(3, in_r); let _ = syscall(3, in_w);
        let _ = syscall(3, out_r); let _ = syscall(3, out_w);
        if devnull >= 0 { let _ = syscall(3, devnull); }
        return -1
    }
    if pid == 0 {
        let _ = syscall(33, in_r, 0);
        let _ = syscall(33, out_w, 1);
        if devnull >= 0 { let _ = syscall(33, devnull, 2); }
        let _ = syscall(3, in_r); let _ = syscall(3, in_w);
        let _ = syscall(3, out_r); let _ = syscall(3, out_w);
        if devnull >= 0 { let _ = syscall(3, devnull); }
        let _ = syscall(59, ptr_addr(&HF_TLS_BIN[0]), ptr_addr(&HF_TLS_ARGV[0]), ptr_addr(&HF_TLS_ENVP[0]));
        let _ = syscall(60, 127);
        return -1
    }
    let _ = syscall(3, in_r);
    let _ = syscall(3, out_w);
    if devnull >= 0 { let _ = syscall(3, devnull); }
    let raddr = ptr_addr(&HF_REQ[0]);
    let off = 0;
    let werr = false;
    while off < HF_REQ_LEN {
        let r = syscall(1, in_w, raddr + off, HF_REQ_LEN - off);
        if r == -4 { continue; }
        if r <= 0 { werr = true; break; }
        off += r;
    }
    let _ = syscall(3, in_w);
    let base = ptr_addr(&HF_RBUF[0]);
    let total = 0;
    let rerr = false;
    while total < 131072 {
        let n = syscall(0, out_r, base + total, 131072 - total);
        if n == -4 { continue; }
        if n < 0 { rerr = true; break; }
        if n == 0 { break; }
        total += n;
    }
    let _ = syscall(3, out_r);
    let _ = syscall(61, pid, ptr_addr(&HF_TLS_WSTAT[0]), 0, 0);
    let wstatus = hf_rd_fd(ptr_addr(&HF_TLS_WSTAT[0]), 0);
    if werr || rerr || total < 12 || (wstatus & 65535) != 0 { return -1 }
    hf_parse_response_buf(total)
}

def fetch_reject_msg(iso: isolate.Isolate, msg: str, kind: long) noalloc -> long {
    let p = isolate.alloc_prom(iso, isolate.PROM_PENDING, 0);
    if p == 0 { return value.js_undef() }
    let e = isolate.alloc_error_cstr(iso, kind, msg);
    if e != 0 {
        let _ = isolate.promise_settle(iso, p, isolate.PROM_REJECTED, e);
        isolate.release_val(iso, e);
    } else {
        let _ = isolate.promise_settle(iso, p, isolate.PROM_REJECTED, value.js_undef());
    }
    p
}

// --- Streaming Response.body (ReadableStream-compatible) ---
def hf_stream_get_reader(iso: isolate.Isolate, this_val: long) noalloc -> long {
    if !value.js_is_handle(this_val, value.TAG_OBJ) {
        raise_builtin(iso, 1, "Illegal invocation");
        return value.js_undef()
    }
    let locked = isolate.obj_get_prop(iso, this_val, isolate.intern_atom_str(iso, "locked"));
    if ops.to_boolean(iso, locked) {
        raise_builtin(iso, 1, "ReadableStream is locked");
        return value.js_undef()
    }
    let _ = isolate.obj_set_prop(iso, this_val, isolate.intern_atom_str(iso, "locked"), value.js_bool(true));
    let reader = isolate.alloc_obj_proto(iso, isolate.intr_get(iso, 119), isolate.CLS_ORDINARY);
    if reader == 0 { return value.js_undef() }
    isolate.obj_internal_set(iso, reader, this_val);
    reader
}

def hf_reader_read(iso: isolate.Isolate, this_val: long) noalloc -> long {
    let p = isolate.alloc_prom(iso, isolate.PROM_PENDING, 0);
    if p == 0 { return value.js_undef() }
    let st = value.js_is_handle(this_val, value.TAG_OBJ) ? isolate.obj_internal_get(iso, this_val) : 0;
    let meta = value.js_is_handle(st, value.TAG_OBJ) ? isolate.obj_internal_get(iso, st) : 0;
    if !value.js_is_handle(meta, value.TAG_ARR) || isolate.arr_len(iso, meta) < 3 {
        let res = isolate.alloc_obj(iso);
        let _ = isolate.obj_set_prop(iso, res, isolate.intern_atom_str(iso, "value"), value.js_undef());
        let _ = isolate.obj_set_prop(iso, res, isolate.intern_atom_str(iso, "done"), value.js_bool(true));
        let _ = isolate.promise_settle(iso, p, isolate.PROM_FULFILLED, res);
        isolate.release_val(iso, res);
        return p
    }
    let resp = isolate.arr_get(iso, meta, 0);
    let body_h = isolate.arr_get(iso, meta, 1);
    let off = value.js_as_int(isolate.arr_get(iso, meta, 2));
    let blen = value.js_is_handle(body_h, value.TAG_STR) ? isolate.str_byte_len(iso, body_h) : 0;
    let res = isolate.alloc_obj(iso);
    if off >= blen {
        let _ = isolate.obj_set_prop(iso, res, isolate.intern_atom_str(iso, "value"), value.js_undef());
        let _ = isolate.obj_set_prop(iso, res, isolate.intern_atom_str(iso, "done"), value.js_bool(true));
        hf_mark_used(iso, resp);
    } else {
        let take = blen - off;
        if take > 16384 { take = 16384; }
        let ab = ab_new(iso, take);
        let u8 = 0;
        if ab != 0 {
            let bytes = ab_bytes(iso, ab);
            let addr = isolate.str_data_addr(iso, body_h);
            for i in 0..take {
                let _ = isolate.arr_set(iso, bytes, i, value.js_from_int(isolate.rd8(addr + off + i) as long));
            }
            u8 = typed_new_view(iso, ab, 0, take, TA_UINT8);
            isolate.release_val(iso, ab);
        }
        let _ = isolate.arr_set(iso, meta, 2, value.js_from_int(off + take));
        hf_mark_used(iso, resp);
        let _ = isolate.obj_set_prop(iso, res, isolate.intern_atom_str(iso, "value"), u8 != 0 ? u8 : value.js_undef());
        let _ = isolate.obj_set_prop(iso, res, isolate.intern_atom_str(iso, "done"), value.js_bool(false));
        if u8 != 0 { isolate.release_val(iso, u8); }
    }
    let _ = isolate.promise_settle(iso, p, isolate.PROM_FULFILLED, res);
    isolate.release_val(iso, res);
    p
}

def hf_reader_release_lock(iso: isolate.Isolate, this_val: long) noalloc -> long {
    if value.js_is_handle(this_val, value.TAG_OBJ) {
        let st = isolate.obj_internal_get(iso, this_val);
        if value.js_is_handle(st, value.TAG_OBJ) {
            let _ = isolate.obj_set_prop(iso, st, isolate.intern_atom_str(iso, "locked"), value.js_bool(false));
        }
        isolate.obj_internal_set(iso, this_val, value.js_undef());
    }
    value.js_undef()
}

def hf_make_response(iso: isolate.Isolate, url_h: long) noalloc -> long {
    let base = ptr_addr(&HF_RBUF[0]);
    let body_h = 0;
    if HF_BODY_LEN > 0 {
        if HF_USE_INFLATE {
            body_h = isolate.alloc_str_bytes(iso, ptr_addr(&HF_INFLATE_BUF[0]), HF_INFLATE_LEN, false);
        } else {
            body_h = isolate.alloc_str_bytes(iso, base + HF_BODY_START, HF_BODY_LEN, false);
        }
    } else {
        body_h = isolate.alloc_str_from_y(iso, "", true);
    }
    if body_h == 0 { return 0 }
    let reason_h = 0;
    if HF_REASON_LEN > 0 {
        reason_h = isolate.alloc_str_bytes(iso, base + HF_REASON_START, HF_REASON_LEN, false);
    } else {
        reason_h = isolate.alloc_str_from_y(iso, "", true);
    }
    if reason_h == 0 {
        isolate.release_val(iso, body_h);
        return 0
    }
    let headers = headers_new(iso);
    if headers == 0 {
        isolate.release_val(iso, body_h);
        isolate.release_val(iso, reason_h);
        return 0
    }
    let p = HF_HDRS_START;
    while p < HF_HDRS_END {
        let le = p;
        while le + 1 < HF_HDRS_END {
            if isolate.rd8(base + le) == 13 && isolate.rd8(base + le + 1) == 10 { break }
            le++;
        }
        if le + 1 >= HF_HDRS_END { le = HF_HDRS_END; }
        let col = -1;
        let x = p;
        while x < le {
            if col < 0 && isolate.rd8(base + x) == 58 { col = x; }
            x++;
        }
        if col > p {
            let nlen = col - p;
            let vstart = col + 1;
            while vstart < le && (isolate.rd8(base + vstart) == 32 || isolate.rd8(base + vstart) == 9) { vstart++; }
            let vend = le;
            while vend > vstart && (isolate.rd8(base + vend - 1) == 32 || isolate.rd8(base + vend - 1) == 9) { vend--; }
            if nlen > 0 && nlen <= 255 {
                let k = 0;
                while k < nlen {
                    HF_HLOW[k] = hf_lower(isolate.rd8(base + p + k)) as byte;
                    k++;
                }
                let nh = isolate.alloc_str_bytes(iso, ptr_addr(&HF_HLOW[0]), nlen, false);
                let vh = isolate.alloc_str_bytes(iso, base + vstart, vend - vstart, false);
                if nh != 0 && vh != 0 {
                    headers_append_raw(iso, headers, nh, vh);
                }
                if nh != 0 { let _ = isolate.release_str(iso, nh); }
                if vh != 0 { let _ = isolate.release_str(iso, vh); }
            }
        }
        p = le + 2;
    }
    let resp = isolate.alloc_obj(iso);
    if resp == 0 {
        isolate.release_obj(iso, headers);
        isolate.release_val(iso, body_h);
        isolate.release_val(iso, reason_h);
        return 0
    }
    let _ = isolate.obj_set_prop(iso, resp, isolate.intern_atom_str(iso, "status"), value.js_from_int(HF_STATUS));
    let _ = isolate.obj_set_prop(iso, resp, isolate.intern_atom_str(iso, "statusText"), reason_h);
    let _ = isolate.obj_set_prop(iso, resp, isolate.intern_atom_str(iso, "ok"), value.js_bool(HF_STATUS >= 200 && HF_STATUS < 300));
    let _ = isolate.obj_set_prop(iso, resp, isolate.intern_atom_str(iso, "url"), url_h);
    let _ = isolate.obj_set_prop(iso, resp, isolate.intern_atom_str(iso, "headers"), headers);
    let _ = isolate.obj_set_prop(iso, resp, isolate.intern_atom_str(iso, "bodyUsed"), value.js_bool(false));
    let stream = isolate.alloc_obj_proto(iso, isolate.intr_get(iso, 118), isolate.CLS_ORDINARY);
    if stream != 0 {
        let smeta = isolate.alloc_arr(iso, 3);
        if smeta != 0 {
            let _ = isolate.arr_push(iso, smeta, resp);
            let _ = isolate.arr_push(iso, smeta, body_h);
            let _ = isolate.arr_push(iso, smeta, value.js_from_int(0));
            isolate.obj_internal_set(iso, stream, smeta);
            let _ = isolate.release_arr(iso, smeta);
        }
        let _ = isolate.obj_set_prop(iso, stream, isolate.intern_atom_str(iso, "locked"), value.js_bool(false));
        let _ = isolate.obj_set_prop(iso, resp, isolate.intern_atom_str(iso, "body"), stream);
        isolate.release_obj(iso, stream);
    }
    let c1 = native_closure(iso, native_ids.N_RESPONSE_TEXT, 0);
    if c1 != 0 {
        let _ = isolate.obj_set_prop_attrs(iso, resp, isolate.intern_atom_str(iso, "text"), c1, 5, 0, 0);
        let _ = isolate.release_closure(iso, c1);
    }
    let c2 = native_closure(iso, native_ids.N_RESPONSE_JSON, 0);
    if c2 != 0 {
        let _ = isolate.obj_set_prop_attrs(iso, resp, isolate.intern_atom_str(iso, "json"), c2, 5, 0, 0);
        let _ = isolate.release_closure(iso, c2);
    }
    let c3 = native_closure(iso, native_ids.N_RESPONSE_ARRAYBUFFER, 0);
    if c3 != 0 {
        let _ = isolate.obj_set_prop_attrs(iso, resp, isolate.intern_atom_str(iso, "arrayBuffer"), c3, 5, 0, 0);
        let _ = isolate.release_closure(iso, c3);
    }
    isolate.obj_internal_set(iso, resp, body_h);
    let _ = isolate.release_str(iso, body_h);
    let _ = isolate.release_str(iso, reason_h);
    let _ = isolate.release_obj(iso, headers);
    resp
}

def hf_header_value(iso: isolate.Isolate, name_lower: str) noalloc -> long {
    let base = ptr_addr(&HF_RBUF[0]);
    let p = HF_HDRS_START;
    while p < HF_HDRS_END {
        let le = p;
        while le + 1 < HF_HDRS_END {
            if isolate.rd8(base + le) == 13 && isolate.rd8(base + le + 1) == 10 { break }
            le++;
        }
        if le + 1 >= HF_HDRS_END { le = HF_HDRS_END; }
        let col = -1;
        let x = p;
        while x < le {
            if col < 0 && isolate.rd8(base + x) == 58 { col = x; }
            x++;
        }
        if col > p && hf_ci_eq(base + p, col - p, name_lower) {
            let vs = col + 1;
            while vs < le && (isolate.rd8(base + vs) == 32 || isolate.rd8(base + vs) == 9) { vs++; }
            let ve = le;
            while ve > vs && (isolate.rd8(base + ve - 1) == 32 || isolate.rd8(base + ve - 1) == 9) { ve--; }
            return isolate.alloc_str_bytes(iso, base + vs, ve - vs, false)
        }
        p = le + 2;
    }
    0
}

def hf_resolve_redirect(iso: isolate.Isolate, current_h: long, location_h: long) noalloc -> long {
    let na = isolate.alloc_arr(iso, 4);
    if na == 0 { return 0 }
    let _ = isolate.arr_push(iso, na, location_h);
    let _ = isolate.arr_push(iso, na, current_h);
    let u = url_construct(iso, na);
    let _ = isolate.release_arr(iso, na);
    if iso.has_exc {
        let e = iso.pending_exc;
        iso.has_exc = false;
        iso.pending_exc = value.js_undef();
        if value.js_is_handle(e, value.TAG_OBJ) { isolate.release_val(iso, e); }
        if u != 0 { isolate.release_val(iso, u); }
        return 0
    }
    let out = 0;
    let st = url_state_of(iso, u);
    if st != 0 {
        let h = url_sget(iso, st, "href");
        if value.js_is_handle(h, value.TAG_STR) {
            isolate.retain_val(iso, h);
            out = h;
        }
    }
    if u != 0 { isolate.release_val(iso, u); }
    out
}

def fetch_impl(iso: isolate.Isolate, args: long) noalloc -> long {
    let init = arg_at(iso, args, 1);
    if value.js_is_handle(init, value.TAG_OBJ) {
        let sig = isolate.obj_get_prop(iso, init, isolate.intern_atom_str(iso, "signal"));
        if value.js_is_handle(sig, value.TAG_OBJ) {
            let ab = isolate.obj_get_prop(iso, sig, isolate.intern_atom_str(iso, "aborted"));
            if ops.to_boolean(iso, ab) {
                return fetch_reject_msg(iso, "This operation was aborted", 0)
            }
        }
    }
    let ir = hf_parse_init(iso, init);
    if ir < 0 {
        let em = "fetch: invalid request options";
        if ir == -1 { em = "fetch: invalid method"; }
        else if ir == -2 { em = "fetch: invalid header"; }
        else if ir == -3 { em = "fetch: GET or HEAD cannot have a body"; }
        else if ir == -4 { em = "fetch: unsupported body"; }
        else if ir == -5 { em = "fetch: request body too large"; }
        return fetch_reject_msg(iso, em, 1)
    }
    let url = arg_at(iso, args, 0);
    if !value.js_is_handle(url, value.TAG_STR) {
        return fetch_reject_msg(iso, "fetch: invalid URL", 1)
    }
    let p = isolate.alloc_prom(iso, isolate.PROM_PENDING, 0);
    if p == 0 { return value.js_undef() }
    let cur_url = url;
    let cur_owned = 0;
    let redirects = 0;
    while true {
        let r = hf_parse_url(iso, cur_url);
        if r < 0 {
            if cur_owned != 0 { isolate.release_val(iso, cur_owned); }
            if r == -1 { fetch_reject_into(iso, p, "fetch is disabled: no network capability granted", 1); }
            else if r == -4 { fetch_reject_into(iso, p, "fetch: DNS resolution failed", 0); }
            else { fetch_reject_into(iso, p, "fetch: invalid or unsupported URL", 1); }
            return p
        }
        hf_build_request();
        let rr = 0;
        if HF_IS_HTTPS {
            rr = hf_tls_exchange();
        } else {
            let fd = hf_connect();
            if fd < 0 {
                if cur_owned != 0 { isolate.release_val(iso, cur_owned); }
                fetch_reject_into(iso, p, "fetch: network error", 0);
                return p
            }
            if hf_send_all(fd, HF_REQ_LEN) < 0 {
                let _ = syscall(3, fd);
                if cur_owned != 0 { isolate.release_val(iso, cur_owned); }
                fetch_reject_into(iso, p, "fetch: network error", 0);
                return p
            }
            rr = hf_read_response(fd);
        }
        if rr < 0 {
            if cur_owned != 0 { isolate.release_val(iso, cur_owned); }
            let msg = rr == -3 ? "fetch: unsupported response encoding" : "fetch: network error";
            fetch_reject_into(iso, p, msg, 0);
            return p
        }
        let is_redirect = HF_STATUS == 301 || HF_STATUS == 302 || HF_STATUS == 303 || HF_STATUS == 307 || HF_STATUS == 308;
        if is_redirect {
            let loc = hf_header_value(iso, "location");
            if loc != 0 {
                let next_url = hf_resolve_redirect(iso, cur_url, loc);
                let _ = isolate.release_str(iso, loc);
                if next_url == 0 {
                    if cur_owned != 0 { isolate.release_val(iso, cur_owned); }
                    fetch_reject_into(iso, p, "fetch: invalid redirect", 0);
                    return p
                }
                if redirects >= 5 {
                    isolate.release_val(iso, next_url);
                    if cur_owned != 0 { isolate.release_val(iso, cur_owned); }
                    fetch_reject_into(iso, p, "fetch: too many redirects", 0);
                    return p
                }
                let drop_body = false;
                if HF_STATUS == 303 && !hf_method_is("get") && !hf_method_is("head") {
                    drop_body = true;
                } else if (HF_STATUS == 301 || HF_STATUS == 302) && hf_method_is("post") {
                    drop_body = true;
                }
                if drop_body {
                    HF_METHOD[0] = 71; HF_METHOD[1] = 69; HF_METHOD[2] = 84;
                    HF_METHOD_LEN = 3;
                    HF_HAS_BODY = false;
                    HF_REQBODY_LEN = 0;
                    HF_SKIP_ENTITY = true;
                }
                if cur_owned != 0 { isolate.release_val(iso, cur_owned); }
                cur_url = next_url;
                cur_owned = next_url;
                redirects++;
                continue
            }
        }
        let resp = hf_make_response(iso, cur_url);
        if resp == 0 {
            if cur_owned != 0 { isolate.release_val(iso, cur_owned); }
            fetch_reject_into(iso, p, "fetch: response allocation failed", 0);
            return p
        }
        let _ = isolate.promise_settle(iso, p, isolate.PROM_FULFILLED, resp);
        isolate.release_val(iso, resp);
        if cur_owned != 0 { isolate.release_val(iso, cur_owned); }
        return p
    }
    p
}

def fetch_error_obj(iso: isolate.Isolate, msg: str, kind: long) noalloc -> long {
    let e = isolate.alloc_error_cstr(iso, kind, msg);
    if e == 0 { return value.js_undef() }
    e
}

def fetch_reject_into(iso: isolate.Isolate, p: long, msg: str, kind: long) noalloc -> void {
    let e = fetch_error_obj(iso, msg, kind);
    if e != 0 {
        let _ = isolate.promise_settle(iso, p, isolate.PROM_REJECTED, e);
        isolate.release_val(iso, e);
    } else {
        let _ = isolate.promise_settle(iso, p, isolate.PROM_REJECTED, value.js_undef());
    }
}

def hf_body_of(iso: isolate.Isolate, obj: long) noalloc -> long {
    if !value.js_is_handle(obj, value.TAG_OBJ) { return 0 }
    let b = isolate.obj_internal_get(iso, obj);
    if value.js_is_handle(b, value.TAG_STR) { return b }
    0
}

def hf_mark_used(iso: isolate.Isolate, obj: long) noalloc -> void {
    if value.js_is_handle(obj, value.TAG_OBJ) {
        let _ = isolate.obj_set_prop(iso, obj, isolate.intern_atom_str(iso, "bodyUsed"), value.js_bool(true));
    }
}

def hf_headers_get(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    headers_get_impl(iso, this_val, arg_at(iso, args, 0))
}

def hf_response_text(iso: isolate.Isolate, this_val: long) noalloc -> long {
    let p = isolate.alloc_prom(iso, isolate.PROM_PENDING, 0);
    if p == 0 { return value.js_undef() }
    let b = hf_body_of(iso, this_val);
    if b != 0 {
        let _ = isolate.promise_settle(iso, p, isolate.PROM_FULFILLED, b);
    } else {
        let empty = isolate.alloc_str_from_y(iso, "", false);
        if empty != 0 {
            let _ = isolate.promise_settle(iso, p, isolate.PROM_FULFILLED, empty);
            let _ = isolate.release_str(iso, empty);
        }
    }
    hf_mark_used(iso, this_val);
    p
}

def hf_response_json(iso: isolate.Isolate, this_val: long) noalloc -> long {
    let p = isolate.alloc_prom(iso, isolate.PROM_PENDING, 0);
    if p == 0 { return value.js_undef() }
    let b = hf_body_of(iso, this_val);
    if b == 0 {
        let e = isolate.alloc_error_cstr(iso, 3, "Unexpected token in JSON");
        if e != 0 {
            let _ = isolate.promise_settle(iso, p, isolate.PROM_REJECTED, e);
            isolate.release_val(iso, e);
        }
        hf_mark_used(iso, this_val);
        return p
    }
    let parsed = json_parse_string(iso, b);
    if iso.has_exc {
        let e = iso.pending_exc;
        iso.has_exc = false;
        iso.pending_exc = value.js_undef();
        let _ = isolate.promise_settle(iso, p, isolate.PROM_REJECTED, e);
        isolate.release_val(iso, e);
    } else {
        let _ = isolate.promise_settle(iso, p, isolate.PROM_FULFILLED, parsed);
    }
    hf_mark_used(iso, this_val);
    p
}

def hf_response_arraybuffer(iso: isolate.Isolate, this_val: long) noalloc -> long {
    let p = isolate.alloc_prom(iso, isolate.PROM_PENDING, 0);
    if p == 0 { return value.js_undef() }
    let b = hf_body_of(iso, this_val);
    let len = 0;
    let addr = 0;
    if b != 0 {
        len = isolate.str_byte_len(iso, b);
        addr = isolate.str_data_addr(iso, b);
    }
    let ab = ab_new(iso, len);
    if ab == 0 {
        let e = isolate.alloc_error_cstr(iso, 2, "Invalid ArrayBuffer length");
        if e != 0 {
            let _ = isolate.promise_settle(iso, p, isolate.PROM_REJECTED, e);
            isolate.release_val(iso, e);
        }
        hf_mark_used(iso, this_val);
        return p
    }
    let bytes = ab_bytes(iso, ab);
    if bytes != 0 && addr != 0 {
        let i = 0;
        while i < len {
            let _ = isolate.arr_set(iso, bytes, i, value.js_int(isolate.rd8(addr + i)));
            i++;
        }
    }
    let _ = isolate.promise_settle(iso, p, isolate.PROM_FULFILLED, ab);
    isolate.release_val(iso, ab);
    hf_mark_used(iso, this_val);
    p
}

def to_str_val(iso: isolate.Isolate, v: long) noalloc -> long {
    ops.to_string(iso, v)
}

def to_num_val(iso: isolate.Isolate, v: long) noalloc -> long {
    ops.to_number(iso, v)
}

def to_f64_arg(iso: isolate.Isolate, args: long, i: long, defv: float) noalloc -> float {
    let v = arg_at(iso, args, i);
    if value.js_is_undef(v) { return defv }
    value.js_to_f64(to_num_val(iso, v))
}

def to_int_arg(iso: isolate.Isolate, args: long, i: long, defv: long) noalloc -> long {
    let v = arg_at(iso, args, i);
    if value.js_is_undef(v) { return defv }
    let f = value.js_to_f64(to_num_val(iso, v));
    if math.is_nan(f) || !math.is_finite(f) { return 0 }
    f as long
}

def clamp_int(v: long, lo: long, hi: long) noalloc -> long {
    if v < lo { return lo }
    if v > hi { return hi }
    v
}

def sval(iso: isolate.Isolate, s: str) noalloc -> long {
    isolate.alloc_str_from_y(iso, s, false)
}

def sval_immortal(iso: isolate.Isolate, s: str) noalloc -> long {
    isolate.alloc_str_from_y(iso, s, true)
}

def def_method_symbol(iso: isolate.Isolate, obj: long, sym: long, id: long) noalloc -> void {
    let to = target_obj(iso, obj);
    if !value.js_is_handle(to, value.TAG_OBJ) { return; }
    let c = native_closure(iso, id, 0);
    if c == 0 { return; }
    let _ = isolate.obj_set_prop_attrs(iso, to, sym, c, 5, 0, 0);
    let _ = isolate.release_closure(iso, c);
}

def make_iter_object(iso: isolate.Isolate, source: long, kind: long) noalloc -> long {
    let env = isolate.alloc_env(iso, 0);
    if env == 0 { return 0; }
    isolate.env_set(iso, env, 0, 0, source);
    isolate.env_set(iso, env, 0, 1, value.js_from_int(0));
    isolate.env_set(iso, env, 0, 2, value.js_from_int(kind));
    let clo = isolate.alloc_closure_flags(iso, 9000, env, isolate.CLO_FLAG_NATIVE);
    if clo == 0 { return 0; }
    let it = isolate.alloc_obj_proto(iso, isolate.intr_get(iso, isolate.INTR_ITER_PROTO), isolate.CLS_ORDINARY);
    if it == 0 { return 0; }
    let _ = isolate.obj_set_prop(iso, it, isolate.intern_atom_str(iso, "next"), clo);
    it
}

def native_closure(iso: isolate.Isolate, id: long, flags: long) noalloc -> long {
    isolate.alloc_closure_flags(iso, id, 0, isolate.CLO_FLAG_NATIVE | flags)
}

def target_obj(iso: isolate.Isolate, obj: long) noalloc -> long {
    if value.js_is_handle(obj, value.TAG_CLOSURE) {
        return isolate.closure_obj(iso, obj)
    }
    obj
}

def fn_meta_slot(iso: isolate.Isolate, create: bool) noalloc -> long {
    let a = isolate.intr_get(iso, 124);
    if value.js_is_handle(a, value.TAG_ARR) { return a }
    if !create { return 0 }
    a = isolate.alloc_arr(iso, 2048);
    if a == 0 { return 0 }
    let _ = isolate.arr_set_len(iso, a, 2048);
    isolate.intr_set(iso, 124, a);
    a
}
def native_fn_meta_get(iso: isolate.Isolate, fn_id: long, is_len: bool, clo: long) noalloc -> long {
    let ma = fn_meta_slot(iso, false);
    if ma == 0 || fn_id < 0 || fn_id * 2 + 1 >= 2048 { return value.js_undef() }
    let v = isolate.arr_get(iso, ma, fn_id * 2 + (is_len ? 1 : 0));
    if value.js_is_undef(v) { return value.js_undef() }
    let sh = isolate.closure_obj(iso, clo);
    let had_shadow = value.js_is_handle(sh, value.TAG_OBJ);
    if !had_shadow { sh = isolate.closure_ensure_own_obj(iso, clo); }
    if !had_shadow && value.js_is_handle(sh, value.TAG_OBJ) {
        let nv = isolate.arr_get(iso, ma, fn_id * 2);
        if !value.js_is_undef(nv) {
            let _ = isolate.obj_set_prop_attrs(iso, sh, isolate.intern_atom_str(iso, "name"), nv, 4, 0, 0);
        }
        let lv = isolate.arr_get(iso, ma, fn_id * 2 + 1);
        if !value.js_is_undef(lv) {
            let _ = isolate.obj_set_prop_attrs(iso, sh, isolate.intern_atom_str(iso, "length"), lv, 4, 0, 0);
        }
    }
    v
}
def closure_has_own_key(iso: isolate.Isolate, obj: long, key: long) noalloc -> bool {
    if !value.js_is_handle(obj, value.TAG_CLOSURE) { return false }
    let sh0 = isolate.closure_obj(iso, obj);
    if !value.js_is_handle(sh0, value.TAG_OBJ)
        && (isolate.closure_flags(iso, obj) & isolate.CLO_FLAG_NATIVE) != 0 && key >= 0 {
        let nk = isolate.intern_atom_str(iso, "name");
        let lk = isolate.intern_atom_str(iso, "length");
        if key == nk || key == lk {
            let mv = native_fn_meta_get(iso, isolate.closure_fn_id(iso, obj), key == lk, obj);
            if !value.js_is_undef(mv) { return true }
        }
    }
    let sh = isolate.closure_obj(iso, obj);
    if value.js_is_handle(sh, value.TAG_OBJ) { return isolate.obj_has_own(iso, sh, key) }
    false
}
def native_name_str(iso: isolate.Isolate, prefix: str, name: str) noalloc -> long {
    let p = isolate.alloc_str_from_y(iso, prefix, false);
    let n = isolate.alloc_str_from_y(iso, name, false);
    let r = isolate.str_concat(iso, p, n);
    let _ = isolate.release_str(iso, p);
    let _ = isolate.release_str(iso, n);
    r
}
def init_resolver_closure(iso: isolate.Isolate, c: long, is_reject: bool) noalloc -> long {
    if c == 0 { return c }
    let sh = isolate.closure_ensure_own_obj(iso, c);
    if value.js_is_handle(sh, value.TAG_OBJ) {
        let _ = isolate.obj_set_prop_attrs(iso, sh, isolate.intern_atom_str(iso, "length"), value.js_from_int(1), 4, 0, 0);
        let _ = isolate.obj_set_prop_attrs(iso, sh, isolate.intern_atom_str(iso, "name"), sval(iso, ""), 4, 0, 0);
    }
    let _ = is_reject;
    c
}
def init_capability_executor(iso: isolate.Isolate, c: long) noalloc -> long {
    if c == 0 { return c }
    let sh = isolate.closure_ensure_own_obj(iso, c);
    if value.js_is_handle(sh, value.TAG_OBJ) {
        let _ = isolate.obj_set_prop_attrs(iso, sh, isolate.intern_atom_str(iso, "length"), value.js_from_int(2), 4, 0, 0);
        let _ = isolate.obj_set_prop_attrs(iso, sh, isolate.intern_atom_str(iso, "name"), sval(iso, ""), 4, 0, 0);
    }
    c
}
def def_getter_symbol(iso: isolate.Isolate, obj: long, sym: long, getter_id: long, label: str) noalloc -> void {
    let to = target_obj(iso, obj);
    if !value.js_is_handle(to, value.TAG_OBJ) || sym == 0 { return }
    let key = ops.op_key(iso, sym);
    let c = native_closure(iso, getter_id, 0);
    if c == 0 { return }
    set_native_fn_meta(iso, c, getter_id, label, 0, "get ");
    let _ = isolate.obj_set_prop_attrs(iso, to, key, value.js_undef(), 12, c, 0);
    let _ = isolate.release_closure(iso, c);
}
def set_native_fn_meta(iso: isolate.Isolate, c: long, id: long, name: str, length: long, prefix: str) noalloc -> void {
    let ns = native_name_str(iso, prefix, name);
    let sh = isolate.closure_obj(iso, c);
    if !value.js_is_handle(sh, value.TAG_OBJ) && id >= 0 && id * 2 + 1 < 2048 {
        let ma0 = fn_meta_slot(iso, false);
        if ma0 != 0 && !value.js_is_undef(isolate.arr_get(iso, ma0, id * 2)) {
            sh = isolate.closure_ensure_own_obj(iso, c);
        }
    }
    if value.js_is_handle(sh, value.TAG_OBJ) {
        let nkey = isolate.intern_atom_str(iso, "name");
        let _ = isolate.obj_set_prop_attrs(iso, sh, nkey, ns, 4, 0, 0);
        if length >= 0 {
            let lkey = isolate.intern_atom_str(iso, "length");
            let _ = isolate.obj_set_prop_attrs(iso, sh, lkey, value.js_from_int(length), 4, 0, 0);
        }
        let _ = isolate.release_str(iso, ns);
        return
    }
    let ma = fn_meta_slot(iso, true);
    if ma != 0 && id >= 0 && id * 2 + 1 < 2048 {
        let _ = isolate.arr_set(iso, ma, id * 2, ns);
        let _ = isolate.arr_set(iso, ma, id * 2 + 1, value.js_from_int(length >= 0 ? length : 0));
    }
    let _ = isolate.release_str(iso, ns);
}
def method_name_length(id: long, name: str) -> long {
    if id == native_ids.N_OBJ_KEYS || id == native_ids.N_OBJ_VALUES || id == native_ids.N_OBJ_ENTRIES { return 1 }
    if id == native_ids.N_ARR_KEYS || id == native_ids.N_ARR_VALUES || id == native_ids.N_ARR_ENTRIES { return 0 }
    if name == "defineProperty" { return 3 }
    if name == "slice" || name == "splice" || name == "copyWithin" || name == "substring" || name == "substr"
        || name == "replace" || name == "replaceAll" || name == "split" || name == "setPrototypeOf" || name == "create"
        || name == "assign" || name == "hasOwn" || name == "with" || name == "toSpliced" || name == "defineProperties"
        || name == "getOwnPropertyDescriptor" || name == "set" || name == "apply" || name == "then" { return 2 }
    if name == "toString" || name == "valueOf" || name == "pop" || name == "shift" || name == "reverse"
        || name == "toReversed" || name == "flat" || name == "keys" || name == "values" || name == "entries"
        || name == "toBase64" || name == "toHex"
        || name == "clear" || name == "getTime" || name == "getFullYear" || name == "getMonth" || name == "getDate"
        || name == "getDay" || name == "getHours" || name == "getMinutes" || name == "getSeconds"
        || name == "getMilliseconds" || name == "getUTCFullYear" || name == "getUTCMonth" || name == "getUTCDate"
        || name == "getUTCDay" || name == "getUTCHours" || name == "getUTCMinutes" || name == "getUTCSeconds"
        || name == "getUTCMilliseconds" || name == "getTimezoneOffset" || name == "toISOString" || name == "toUTCString"
        || name == "toDateString" || name == "toTimeString" || name == "toLocaleString" || name == "toLocaleDateString"
        || name == "toLocaleTimeString" || name == "toUpperCase" || name == "toLowerCase" || name == "trim"
        || name == "trimStart" || name == "trimEnd" || name == "normalize" || name == "isFrozen" || name == "isSealed"
        || name == "preventExtensions" || name == "isExtensible" || name == "withResolvers" || name == "of"
        || name == "random" || name == "now" || name == "parse" || name == "canParse" || name == "length" { return 0 }
    if name == "parseInt" || name == "parseFloat" || name == "isNaN" || name == "isFinite" || name == "bind"
        || name == "call" || name == "catch" || name == "finally" || name == "resolve" || name == "reject" || name == "all" || name == "race"
        || name == "allSettled" || name == "any" || name == "try" || name == "test" || name == "exec" || name == "match"
        || name == "search" || name == "matchAll" || name == "padStart" || name == "padEnd" || name == "repeat"
        || name == "charAt" || name == "charCodeAt" || name == "codePointAt" || name == "startsWith" || name == "endsWith"
        || name == "localeCompare" || name == "setTime" || name == "setFullYear" || name == "setMonth"
        || name == "setDate" || name == "setHours" || name == "setMinutes" || name == "setSeconds"
        || name == "setMilliseconds" || name == "setUTCFullYear" || name == "setUTCMonth" || name == "setUTCDate"
        || name == "setUTCHours" || name == "setUTCMinutes" || name == "setUTCSeconds" || name == "setUTCMilliseconds"
        || name == "getPrototypeOf" || name == "freeze" || name == "seal" || name == "getOwnPropertyNames"
        || name == "getOwnPropertyDescriptors" || name == "getOwnPropertySymbols" || name == "fromEntries"
        || name == "forEach" || name == "map" || name == "filter" || name == "find" || name == "findLast"
        || name == "findIndex" || name == "findLastIndex" || name == "some" || name == "every" || name == "flatMap"
        || name == "push" || name == "unshift" || name == "includes" || name == "indexOf" || name == "lastIndexOf"
        || name == "join" || name == "concat" || name == "fill" || name == "at" || name == "reduce" || name == "reduceRight"
        || name == "sort" || name == "toSorted" || name == "toJSON" || name == "add" || name == "has" || name == "delete"
        || name == "from" || name == "isArray" || name == "raw" || name == "groupBy" { return 1 }
    if name == "fromBase64" || name == "fromHex" || name == "setFromBase64" || name == "setFromHex"
        || name == "fromAsync" { return 1 }
    if name == "append" { return 2 }
    0
}
def default_ctor_length(name: str) -> long {
    if name == "Object" || name == "Function" || name == "Array" || name == "Number" || name == "String"
        || name == "Boolean" || name == "BigInt" || name == "Error" || name == "TypeError" || name == "RangeError"
        || name == "SyntaxError" || name == "ReferenceError" || name == "EvalError" || name == "URIError"
        || name == "Promise" || name == "ArrayBuffer" || name == "DataView" || name == "URL" { return 1 }
    if name == "AggregateError" || name == "Proxy" || name == "RegExp" { return 2 }
    if name == "Date" { return 7 }
    if name == "Symbol" || name == "Map" || name == "Set" || name == "WeakMap" || name == "WeakSet"
        || name == "URLSearchParams" || name == "TextEncoder" || name == "TextDecoder" || name == "AbortController"
        || name == "AbortSignal" { return 0 }
    if name == "Uint8Array" || name == "Int8Array" || name == "Uint8ClampedArray" || name == "Int16Array"
        || name == "Uint16Array" || name == "Int32Array" || name == "Uint32Array" || name == "Float32Array"
        || name == "Float64Array" { return 3 }
    0
}
def def_method(iso: isolate.Isolate, obj: long, name: str, id: long) noalloc -> void {
    let to = target_obj(iso, obj);
    if !value.js_is_handle(to, value.TAG_OBJ) { return }
    let key = isolate.intern_atom_str(iso, name);
    let c = native_closure(iso, id, 0);
    if c == 0 { return; }
    set_native_fn_meta(iso, c, id, name, method_name_length(id, name), "");
    let _ = isolate.obj_set_prop_attrs(iso, to, key, c, 5, 0, 0);
    let _ = isolate.release_closure(iso, c);
}

def def_getter(iso: isolate.Isolate, obj: long, name: str, getter_id: long) noalloc -> void {
    let to = target_obj(iso, obj);
    if !value.js_is_handle(to, value.TAG_OBJ) { return }
    let key = isolate.intern_atom_str(iso, name);
    let c = native_closure(iso, getter_id, 0);
    if c == 0 { return; }
    set_native_fn_meta(iso, c, getter_id, name, 0, "get ");
    let old_s = isolate.obj_get_own_setter(iso, to, key);
    let _ = isolate.obj_set_prop_attrs(iso, to, key, value.js_undef(), 14, c, old_s);
    let _ = isolate.release_closure(iso, c);
}

def def_setter(iso: isolate.Isolate, obj: long, name: str, setter_id: long) noalloc -> void {
    let to = target_obj(iso, obj);
    if !value.js_is_handle(to, value.TAG_OBJ) { return }
    let key = isolate.intern_atom_str(iso, name);
    let c = native_closure(iso, setter_id, 0);
    if c == 0 { return; }
    set_native_fn_meta(iso, c, setter_id, name, 1, "set ");
    let old_g = isolate.obj_get_own_getter(iso, to, key);
    if old_g != 0 { isolate.retain_val(iso, old_g); }
    let _ = isolate.obj_set_prop_attrs(iso, to, key, value.js_undef(), 14, old_g, c);
    let _ = isolate.release_closure(iso, c);
}
def def_value(iso: isolate.Isolate, obj: long, name: str, v: long) noalloc -> void {
    let to = target_obj(iso, obj);
    if !value.js_is_handle(to, value.TAG_OBJ) { return }
    let key = isolate.intern_atom_str(iso, name);
    let _ = isolate.obj_set_prop_attrs(iso, to, key, v, 7, 0, 0);
}

def def_global(iso: isolate.Isolate, g: long, name: str, v: long) noalloc -> void {
    let key = isolate.intern_atom_str(iso, name);
    let _ = isolate.obj_set_prop_attrs(iso, g, key, v, 5, 0, 0);
}

def def_ctor(iso: isolate.Isolate, g: long, name: str, id: long, proto: long) noalloc -> long {
    let c = native_closure(iso, id, isolate.CLO_FLAG_CONSTRUCT);
    if c == 0 { return 0 }
    let sh = isolate.closure_ensure_own_obj(iso, c);
    if value.js_is_handle(sh, value.TAG_OBJ) {
        let _ = isolate.obj_set_prop_attrs(iso, sh, isolate.intern_atom_str(iso, "length"), value.js_from_int(default_ctor_length(name)), 4, 0, 0);
        let _ = isolate.obj_set_prop_attrs(iso, sh, isolate.intern_atom_str(iso, "name"), sval(iso, name), 4, 0, 0);
    }
    if proto != 0 {
        let _ = isolate.closure_set_proto(iso, c, proto);
        let ck = isolate.intern_atom_str(iso, "constructor");
        let _ = isolate.obj_set_prop_attrs(iso, proto, ck, c, 5, 0, 0);
    }
    set_native_fn_meta(iso, c, id, name, default_ctor_length(name), "");
    let key = isolate.intern_atom_str(iso, name);
    let _ = isolate.obj_set_prop_attrs(iso, g, key, c, 5, 0, 0);
    let _ = isolate.release_closure(iso, c);
    c
}

// --- Own keys helpers ---
def own_keys_all(iso: isolate.Isolate, obj: long) noalloc -> long {
    // All own string keys, including non-enumerable, as a slab array of key strings.
    if value.js_is_handle(obj, value.TAG_CLOSURE) {
        let sh = isolate.closure_obj(iso, obj);
        if value.js_is_handle(sh, value.TAG_OBJ) { return own_keys_all(iso, sh) }
        return isolate.alloc_arr(iso, 8)
    }
    if value.js_is_handle(obj, value.TAG_PROMISE) {
        let exp = isolate.prom_expando(iso, obj, false);
        if exp != 0 { return own_keys_all(iso, exp) }
        return isolate.alloc_arr(iso, 8)
    }
    let out = isolate.alloc_arr(iso, 8);
    if out == 0 { return 0 }
    if !value.js_is_handle(obj, value.TAG_OBJ) {
        if value.js_is_handle(obj, value.TAG_ARR) {
            let n = isolate.arr_len(iso, obj);
            for i in 0..n {
                let s = ops.format_number_to_slab(iso, value.js_from_int(i));
                let _ = isolate.arr_push(iso, out, s);
                let _ = isolate.release_str(iso, s);
            }
        } else if value.js_is_handle(obj, value.TAG_STR) {
            let n = isolate.str_u16_len(iso, obj);
            for i in 0..n {
                let s = ops.format_number_to_slab(iso, value.js_from_int(i));
                let _ = isolate.arr_push(iso, out, s);
                let _ = isolate.release_str(iso, s);
            }
        }
        return out
    }
    let p = iso.obj_base + value.js_handle_idx(obj) * isolate.OBJ_STRIDE;
    let flags = isolate.rd64(p + 24);
    if (flags & isolate.OBJ_FLAG_DICT) == 0 {
        let sid = isolate.rd64(p + 16);
        let np = isolate.rd64(iso.shape_base + sid * isolate.SHAPE_STRIDE + 0);
        for s in 0..np {
            let key = isolate.rd32(iso.shape_base + sid * isolate.SHAPE_STRIDE + 32 + s * 4) & 0xffffffff;
            let kv = isolate.atom_str(iso, key);
            let _ = isolate.arr_push(iso, out, kv);
        }
    }
    let pp = isolate.obj_meta_get(iso, obj, 16);
    while pp >= 0 {
        let key = isolate.rd64(iso.prop_base + pp * isolate.PROP_STRIDE + 0);
        let kv = isolate.key_to_value(iso, key);
        let _ = isolate.arr_push(iso, out, kv);
        pp = isolate.rd64(iso.prop_base + pp * isolate.PROP_STRIDE + 40);
    }
    let sorted = sort_own_all_numeric(iso, out);
    let _ = isolate.release_arr(iso, out);
    sorted
}

// Enumerable own keys (string keys only) as slab array.
def keys_array(iso: isolate.Isolate, obj: long) noalloc -> long {
    if value.js_is_handle(obj, value.TAG_CLOSURE) {
        let sh = isolate.closure_obj(iso, obj);
        if value.js_is_handle(sh, value.TAG_OBJ) { return keys_array(iso, sh) }
        return isolate.alloc_arr(iso, 8)
    }
    if value.js_is_handle(obj, value.TAG_PROMISE) {
        let exp = isolate.prom_expando(iso, obj, false);
        if exp != 0 { return keys_array(iso, exp) }
        return isolate.alloc_arr(iso, 8)
    }
    let out = isolate.alloc_arr(iso, 8);
    if out == 0 { return 0 }
    if value.js_is_handle(obj, value.TAG_ARR) {
        let n = isolate.arr_len(iso, obj);
        for i in 0..n {
            if (isolate.arr_elem_attrs_at(iso, obj, i) & 2) != 0 {
                let s = ops.format_number_to_slab(iso, value.js_from_int(i));
                let _ = isolate.arr_push(iso, out, s);
                let _ = isolate.release_str(iso, s);
            }
        }
        let exp = isolate.arr_expando(iso, obj, false);
        if exp != 0 {
            let raw = isolate.obj_own_keys(iso, exp);
            if raw != 0 {
                let rn = isolate.arr_len(iso, raw);
                for i in 0..rn {
                    let kv = isolate.arr_get(iso, raw, i);
                    if value.js_is_handle(kv, value.TAG_STR) {
                        let kw = ops.op_key(iso, kv);
                        let attrs = isolate.obj_get_own_attrs(iso, exp, kw);
                        if attrs >= 0 && (attrs & 2) != 0 { let _ = isolate.arr_push(iso, out, kv); }
                    }
                }
                let _ = isolate.release_arr(iso, raw);
            }
        }
        return out
    }
    if value.js_is_handle(obj, value.TAG_STR) {
        let n = isolate.str_u16_len(iso, obj);
        for i in 0..n {
            let s = ops.format_number_to_slab(iso, value.js_from_int(i));
            let _ = isolate.arr_push(iso, out, s);
            let _ = isolate.release_str(iso, s);
        }
        return out
    }
    if !value.js_is_handle(obj, value.TAG_OBJ) { return out }
    let raw = isolate.obj_own_keys(iso, obj);
    if raw == 0 { return out }
    let n = isolate.arr_len(iso, raw);
    for i in 0..n {
        let kv = isolate.arr_get(iso, raw, i);
        if value.js_is_handle(kv, value.TAG_STR) {
            let _ = isolate.arr_push(iso, out, kv);
        }
    }
    let _ = isolate.release_arr(iso, raw);
    out
}

def own_keys_sorted_order(iso: isolate.Isolate, obj: long) noalloc -> long {
    // Array indices first in ascending order, then strings in insertion order.
    let all = isolate.obj_own_keys(iso, obj);
    if all == 0 { return 0 }
    let n = isolate.arr_len(iso, all);
    let out = isolate.alloc_arr(iso, 8);
    if out == 0 { return all }
    // Pull out canonical numeric indices.
    for i in 0..n {
        let kv = isolate.arr_get(iso, all, i);
        if !value.js_is_handle(kv, value.TAG_STR) { continue; }
        let f = ops.parse_number_string(iso, kv);
        let is_idx = false;
        let ui = 0;
        if math.is_finite(f) && f >= 0.0 && f < 4294967295.0 {
            ui = f as long;
            is_idx = (ui as float) == f;
        }
        if is_idx {
            // find insertion point sorted by numeric index
            let j = 0;
            while j < isolate.arr_len(iso, out) {
                let ev = isolate.arr_get(iso, out, j);
                let ef = ops.parse_number_string(iso, ev);
                if ef > f { break; }
                j++;
            }
            let cur_len = isolate.arr_len(iso, out);
            let _ = isolate.arr_set(iso, out, cur_len, value.js_undef());
            let k = cur_len;
            while k > j { let _ = isolate.arr_set(iso, out, k, isolate.arr_get(iso, out, k - 1)); k--; }
            let _ = isolate.arr_set(iso, out, j, kv);
        }
    }
    for i in 0..n {
        let kv = isolate.arr_get(iso, all, i);
        if !value.js_is_handle(kv, value.TAG_STR) { continue; }
        let f = ops.parse_number_string(iso, kv);
        let is_idx = false;
        if math.is_finite(f) && f >= 0.0 && f < 4294967295.0 {
            let ui = f as long;
            is_idx = (ui as float) == f;
        }
        if !is_idx { let _ = isolate.arr_push(iso, out, kv); }
    }
    let _ = isolate.release_arr(iso, all);
    out
}

def sort_own_all_numeric(iso: isolate.Isolate, all: long) noalloc -> long {
    let out = isolate.alloc_arr(iso, 8);
    if out == 0 || all == 0 { return out }
    let n = isolate.arr_len(iso, all);
    for i in 0..n {
        let kv = isolate.arr_get(iso, all, i);
        if !value.js_is_handle(kv, value.TAG_STR) { continue }
        let f = ops.parse_number_string(iso, kv);
        let is_idx = false;
        if math.is_finite(f) && f >= 0.0 && f < 4294967295.0 { is_idx = ((f as long) as float) == f; }
        if is_idx {
            let j = 0;
            while j < isolate.arr_len(iso, out) {
                let ev = isolate.arr_get(iso, out, j);
                let ef = ops.parse_number_string(iso, ev);
                if ef > f { break }
                j++;
            }
            let cur_len = isolate.arr_len(iso, out);
            let _ = isolate.arr_set(iso, out, cur_len, value.js_undef());
            let k = cur_len;
            while k > j { let _ = isolate.arr_set(iso, out, k, isolate.arr_get(iso, out, k - 1)); k--; }
            let _ = isolate.arr_set(iso, out, j, kv);
        }
    }
    for i in 0..n {
        let kv = isolate.arr_get(iso, all, i);
        let is_idx = false;
        if value.js_is_handle(kv, value.TAG_STR) {
            let f = ops.parse_number_string(iso, kv);
            if math.is_finite(f) && f >= 0.0 && f < 4294967295.0 { is_idx = ((f as long) as float) == f; }
        }
        if !is_idx { let _ = isolate.arr_push(iso, out, kv); }
    }
    out
}

def elem_index_value(iso: isolate.Isolate, keyv: long) noalloc -> long {
    if value.js_is_int(keyv) { return value.js_as_int(keyv) }
    if value.js_is_double(keyv) {
        let f = value.js_to_f64(keyv);
        if f >= 0.0 && f <= 4294967294.0 && (f as long as float) == f { return f as long }
        return -1
    }
    if value.js_is_handle(keyv, value.TAG_STR) {
        let f = ops.parse_number_string(iso, keyv);
        if f >= 0.0 && f <= 4294967294.0 && (f as long as float) == f { return f as long }
    }
    return -1
}

def get_prop_key_value(iso: isolate.Isolate, obj: long, kv: long) noalloc -> long {
    if value.js_is_handle(obj, value.TAG_ARR) {
        let idx = elem_index_value(iso, kv);
        if idx >= 0 { return isolate.arr_get(iso, obj, idx) }
        let key = ops.op_key(iso, kv);
        if key >= 0 && key == isolate.ATOM_LENGTH { return value.js_from_int(isolate.arr_len(iso, obj)) }
        let ap = isolate.intr_get(iso, isolate.INTR_ARR_PROTO);
        if ap != 0 { return isolate.obj_get_prop(iso, ap, key) }
        return value.js_undef()
    }
    if value.js_is_handle(obj, value.TAG_STR) {
        let idx = elem_index_value(iso, kv);
        if idx >= 0 {
            let cu = isolate.str_char_code_at(iso, obj, idx);
            if cu < 0 { return value.js_undef() }
            return scalar_char_string(iso, cu)
        }
        let key = ops.op_key(iso, kv);
        return isolate.obj_get_prop(iso, obj, key)
    }
    let key = ops.op_key(iso, kv);
    isolate.obj_get_prop(iso, obj, key)
}

def scalar_char_string(iso: isolate.Isolate, cu: long) noalloc -> long {
    if cu < 0 { return value.js_undef() }
    let n = 0;
    if cu < 0x80 { OUTBUF[0] = cu as byte; n = 1; }
    else if cu < 0x800 {
        OUTBUF[0] = (0xc0 | (cu >> 6)) as byte;
        OUTBUF[1] = (0x80 | (cu & 0x3f)) as byte;
        n = 2;
    } else {
        OUTBUF[0] = (0xe0 | (cu >> 12)) as byte;
        OUTBUF[1] = (0x80 | ((cu >> 6) & 0x3f)) as byte;
        OUTBUF[2] = (0x80 | (cu & 0x3f)) as byte;
        n = 3;
    }
    isolate.alloc_str_bytes(iso, ptr_addr(&OUTBUF[0]), n, false)
}

// --- Global functions ---
def global_parse_int(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let sv = to_str_val(iso, arg_at(iso, args, 0));
    let rad = to_int_arg(iso, args, 1, 0);
    let n = isolate.str_byte_len(iso, sv);
    let da = isolate.str_data_addr(iso, sv);
    let i = 0;
    while i < n && (isolate.rd8(da + i) == 32 || isolate.rd8(da + i) == 9 || isolate.rd8(da + i) == 10 || isolate.rd8(da + i) == 13) { i++; }
    let neg = false;
    if i < n && (isolate.rd8(da + i) == 45 || isolate.rd8(da + i) == 43) {
        neg = isolate.rd8(da + i) == 45; i++;
    }
    let base = rad;
    if base == 0 {
        base = 10;
        if i + 1 < n && isolate.rd8(da + i) == 48 {
            let c1 = isolate.rd8(da + i + 1);
            if c1 == 120 || c1 == 88 { base = 16; i += 2; }
            else if c1 == 98 || c1 == 66 { base = 2; i += 2; }
            else if c1 == 111 || c1 == 79 { base = 8; i += 2; }
        }
    } else if base == 16 && i + 1 < n && isolate.rd8(da + i) == 48 && (isolate.rd8(da + i + 1) == 120 || isolate.rd8(da + i + 1) == 88) {
        i += 2;
    }
    if base < 2 || base > 36 { return value.TAG_NAN }
    let any = false;
    let acc = 0.0;
    while i < n {
        let c = isolate.rd8(da + i);
        let d = -1;
        if c >= 48 && c <= 57 { d = c - 48; }
        else if c >= 65 && c <= 90 { d = c - 55; }
        else if c >= 97 && c <= 122 { d = c - 87; }
        if d < 0 || d >= base { break; }
        acc = acc * (base as float) + (d as float);
        any = true;
        i++;
    }
    if !any { return value.TAG_NAN }
    let v = value.js_number(neg ? 0.0 - acc : acc);
    v
}

def global_parse_float(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let sv = to_str_val(iso, arg_at(iso, args, 0));
    let n = isolate.str_byte_len(iso, sv);
    let da = isolate.str_data_addr(iso, sv);
    let i = 0;
    while i < n && (isolate.rd8(da + i) == 32 || isolate.rd8(da + i) == 9 || isolate.rd8(da + i) == 10 || isolate.rd8(da + i) == 13) { i++; }
    let start = i;
    if i < n && (isolate.rd8(da + i) == 45 || isolate.rd8(da + i) == 43) { i++; }
    // Infinity
    if i + 8 <= n && isolate.rd8(da + i) == 73 {
        let infs = "Infinity";
        let ok = true;
        for k in 0..8 { if isolate.rd8(da + i + k) != (infs[k] as long) { ok = false; break; } }
        if ok {
            let neg = isolate.rd8(da + start) == 45;
            return value.js_number(neg ? 0.0 - (1.0 / 0.0) : (1.0 / 0.0))
        }
    }
    let digits = 0;
    while i < n && isolate.rd8(da + i) >= 48 && isolate.rd8(da + i) <= 57 { i++; digits++; }
    if i < n && isolate.rd8(da + i) == 46 {
        i++;
        while i < n && isolate.rd8(da + i) >= 48 && isolate.rd8(da + i) <= 57 { i++; digits++; }
    }
    if digits == 0 { return value.TAG_NAN }
    if i < n && (isolate.rd8(da + i) == 101 || isolate.rd8(da + i) == 69) {
        let epos = i;
        let j = i + 1;
        if j < n && (isolate.rd8(da + j) == 43 || isolate.rd8(da + j) == 45) { j++; }
        let ed = 0;
        while j < n && isolate.rd8(da + j) >= 48 && isolate.rd8(da + j) <= 57 { j++; ed++; }
        if ed > 0 { i = j; } else { i = epos; }
    }
    // Copy parsed span into SBUF and use ops parser.
    SBUF_LEN = 0;
    for k in start..i {
        if SBUF_LEN < 4096 { SBUF[SBUF_LEN] = isolate.rd8(da + k) as byte; SBUF_LEN++; }
    }
    let neg = false;
    let p = 0;
    if SBUF_LEN > 0 && (SBUF[0] == 45 as byte || SBUF[0] == 43 as byte) { neg = SBUF[0] == 45 as byte; p = 1; }
    let f = ops.parse_decimal_range(ptr_addr(&SBUF[0]), SBUF_LEN, p, SBUF_LEN);
    value.js_number(neg ? 0.0 - f : f)
}

def global_is_nan(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let n = to_num_val(iso, arg_at(iso, args, 0));
    value.js_bool(value.js_is_nan(n))
}

def global_is_finite(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let n = to_num_val(iso, arg_at(iso, args, 0));
    if value.js_is_nan(n) { return value.js_bool(false) }
    let f = value.js_to_f64(n);
    value.js_bool(math.is_finite(f))
}

// --- Object statics ---
def obj_keys_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let o = arg_at(iso, args, 0);
    if value.js_is_null(o) || value.js_is_undef(o) { raise_builtin(iso, 1, "Cannot convert undefined or null to object"); return 0 }
    if value.js_is_handle(o, value.TAG_STR) || value.js_is_handle(o, value.TAG_ARR) { return keys_array(iso, o) }
    own_keys_sorted_order(iso, o)
}

def obj_values_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let o = arg_at(iso, args, 0);
    let keys = obj_keys_impl(iso, this_val, args);
    if keys == 0 || iso.has_exc { return 0 }
    let out = isolate.alloc_arr(iso, 8);
    let n = isolate.arr_len(iso, keys);
    for i in 0..n {
        let kv = isolate.arr_get(iso, keys, i);
        let _ = isolate.arr_push(iso, out, get_prop_key_value(iso, o, kv));
    }
    let _ = isolate.release_arr(iso, keys);
    out
}

def obj_entries_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let o = arg_at(iso, args, 0);
    let keys = obj_keys_impl(iso, this_val, args);
    if keys == 0 || iso.has_exc { return 0 }
    let out = isolate.alloc_arr(iso, 8);
    let n = isolate.arr_len(iso, keys);
    for i in 0..n {
        let kv = isolate.arr_get(iso, keys, i);
        let pair = isolate.alloc_arr(iso, 2);
        let _ = isolate.arr_push(iso, pair, kv);
        let _ = isolate.arr_push(iso, pair, get_prop_key_value(iso, o, kv));
        let _ = isolate.arr_push(iso, out, pair);
    }
    let _ = isolate.release_arr(iso, keys);
    out
}

def obj_from_entries(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let entries = arg_at(iso, args, 0);
    let out = isolate.alloc_obj(iso);
    if out == 0 { return 0 }
    let n = isolate.arr_len(iso, entries);
    for i in 0..n {
        let pair = isolate.arr_get(iso, entries, i);
        let k = isolate.arr_get(iso, pair, 0);
        let v = isolate.arr_get(iso, pair, 1);
        let key = ops.op_key(iso, k);
        let _ = isolate.obj_set_prop(iso, out, key, v);
    }
    out
}

def obj_assign_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let target = arg_at(iso, args, 0);
    if value.js_is_null(target) || value.js_is_undef(target) { raise_builtin(iso, 1, "Cannot convert undefined or null to object"); return 0 }
    let argc = isolate.arr_len(iso, args);
    for ai in 1..argc {
        let src = isolate.arr_get(iso, args, ai);
        if value.js_is_null(src) || value.js_is_undef(src) { continue; }
        copy_props_to(iso, target, src);
    }
    target
}

def copy_props_to(iso: isolate.Isolate, target: long, src: long) noalloc -> void {
    let keys = keys_array(iso, src);
    if keys == 0 { return; }
    let n = isolate.arr_len(iso, keys);
    for i in 0..n {
        let kv = isolate.arr_get(iso, keys, i);
        let val = get_prop_key_value(iso, src, kv);
        let key = ops.op_key(iso, kv);
        if value.js_is_handle(target, value.TAG_OBJ) {
            let _ = isolate.obj_set_prop(iso, target, key, val);
        } else if value.js_is_handle(target, value.TAG_ARR) {
            let idx = elem_index_value(iso, kv);
            if idx >= 0 { let _ = isolate.arr_set(iso, target, idx, val); }
        }
    }
    let _ = isolate.release_arr(iso, keys);
}

def obj_create_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let proto = arg_at(iso, args, 0);
    if !value.js_is_null(proto) && !value.js_is_handle(proto, value.TAG_OBJ) && !value.js_is_handle(proto, value.TAG_CLOSURE) {
        raise_builtin(iso, 1, "Object prototype may only be an Object or null");
        return 0
    }
    let _ = proto;
    let obj = isolate.alloc_obj(iso);
    if obj == 0 { return 0 }
    let _ = isolate.obj_set_proto(iso, obj, proto);
    let props = arg_at(iso, args, 1);
    if !value.js_is_undef(props) { define_properties_obj(iso, obj, props); }
    obj
}

def define_properties_obj(iso: isolate.Isolate, obj: long, props: long) noalloc -> void {
    let keys = keys_array(iso, props);
    if keys == 0 { return; }
    let n = isolate.arr_len(iso, keys);
    for i in 0..n {
        let kv = isolate.arr_get(iso, keys, i);
        let desc = get_prop_key_value(iso, props, kv);
        let key = ops.op_key(iso, kv);
        let _ = define_property_impl(iso, obj, key, desc);
    }
    let _ = isolate.release_arr(iso, keys);
}

def has_attr(iso: isolate.Isolate, desc: long, name: str) noalloc -> bool {
    let k = isolate.intern_atom_str(iso, name);
    if value.js_is_handle(desc, value.TAG_OBJ) { return isolate.obj_has_prop(iso, desc, k) }
    false
}

def attr_bool(iso: isolate.Isolate, desc: long, name: str, defv: bool) noalloc -> bool {
    let k = isolate.intern_atom_str(iso, name);
    let v = isolate.obj_get_prop(iso, desc, k);
    if value.js_is_undef(v) { return defv }
    ops.to_boolean(iso, v)
}

def build_desc_object_from(iso: isolate.Isolate, holder: long, key: long) noalloc -> long {
    let attrs = isolate.obj_get_own_attrs(iso, holder, key);
    let out = isolate.alloc_obj(iso);
    if attrs < 0 { return value.js_undef() }
    if (attrs & isolate.ATTR_ACCESSOR) != 0 {
        let g = isolate.obj_get_own_getter(iso, holder, key);
        let s = isolate.obj_get_own_setter(iso, holder, key);
        let _ = isolate.obj_set_prop(iso, out, isolate.intern_atom_str(iso, "get"), g != 0 ? g : value.js_undef());
        let _ = isolate.obj_set_prop(iso, out, isolate.intern_atom_str(iso, "set"), s != 0 ? s : value.js_undef());
        let _ = isolate.obj_set_prop(iso, out, isolate.intern_atom_str(iso, "enumerable"), value.js_bool((attrs & 2) != 0));
        let _ = isolate.obj_set_prop(iso, out, isolate.intern_atom_str(iso, "configurable"), value.js_bool((attrs & 4) != 0));
    } else {
        let v = isolate.obj_get_own_raw(iso, holder, key);
        let _ = isolate.obj_set_prop(iso, out, isolate.intern_atom_str(iso, "value"), v);
        let _ = isolate.obj_set_prop(iso, out, isolate.intern_atom_str(iso, "writable"), value.js_bool((attrs & 1) != 0));
        let _ = isolate.obj_set_prop(iso, out, isolate.intern_atom_str(iso, "enumerable"), value.js_bool((attrs & 2) != 0));
        let _ = isolate.obj_set_prop(iso, out, isolate.intern_atom_str(iso, "configurable"), value.js_bool((attrs & 4) != 0));
    }
    out
}
def define_property_impl_legacy(iso: isolate.Isolate, obj: long, key: long, desc: long) noalloc -> long {
    if value.js_is_handle(obj, value.TAG_ARR) {
        if !value.js_is_handle(desc, value.TAG_OBJ) { raise_builtin(iso, 1, "Property description must be an object"); return 0 }
        let exp = isolate.arr_expando(iso, obj, true);
        if exp != 0 {
            let wr = attr_bool(iso, desc, "writable", false);
            let en = attr_bool(iso, desc, "enumerable", false);
            let cf = attr_bool(iso, desc, "configurable", false);
            let hg = has_attr(iso, desc, "get");
            let hs = has_attr(iso, desc, "set");
            let hv = has_attr(iso, desc, "value");
            if (hg || hs) && hv { raise_builtin(iso, 1, "Invalid property descriptor. Cannot both specify accessors and a value or writable attribute"); return 0 }
            if hg || hs {
                let g = isolate.obj_get_prop(iso, desc, isolate.intern_atom_str(iso, "get"));
                let st = isolate.obj_get_prop(iso, desc, isolate.intern_atom_str(iso, "set"));
                if value.js_is_undef(g) { g = 0; }
                if value.js_is_undef(st) { st = 0; }
                let attrs = isolate.ATTR_ACCESSOR | (en ? 2 : 0) | (cf ? 4 : 0);
                if !isolate.obj_set_prop_attrs(iso, exp, key, value.js_undef(), attrs, g, st) {
                    raise_builtin(iso, 1, "Cannot define property"); return 0
                }
                return obj
            }
            let val = hv ? isolate.obj_get_prop(iso, desc, isolate.intern_atom_str(iso, "value")) : value.js_undef();
            let attrs = (wr ? 1 : 0) | (en ? 2 : 0) | (cf ? 4 : 0);
            if key >= 0 && key == isolate.ATOM_LENGTH {
                if hv && value.js_is_number(val) { let _ = isolate.arr_set_len(iso, obj, math.trunc(value.js_to_f64(val)) as long); }
                return obj
            }
            let idx = elem_index_value(iso, isolate.key_to_value(iso, key));
            if idx >= 0 && idx < isolate.arr_len(iso, obj) {
                if hv { let _ = isolate.arr_set(iso, obj, idx, val); }
                return obj
            }
            if !isolate.obj_set_prop_attrs(iso, exp, key, val, attrs, 0, 0) {
                raise_builtin(iso, 1, "Cannot define property"); return 0
            }
            return obj
        }
        return obj
    }
    if !value.js_is_handle(obj, value.TAG_OBJ) {
        raise_builtin(iso, 1, "Object.defineProperty called on non-object");
        return 0
    }
    if !value.js_is_handle(desc, value.TAG_OBJ) { raise_builtin(iso, 1, "Property description must be an object"); return 0 }
    let writable = attr_bool(iso, desc, "writable", false);
    let enumerable = attr_bool(iso, desc, "enumerable", false);
    let configurable = attr_bool(iso, desc, "configurable", false);
    let has_get = has_attr(iso, desc, "get");
    let has_set = has_attr(iso, desc, "set");
    let has_value = has_attr(iso, desc, "value");
    if (has_get || has_set) && has_value {
        raise_builtin(iso, 1, "Invalid property descriptor. Cannot both specify accessors and a value or writable attribute");
        return 0
    }
    if has_get || has_set {
        let g = isolate.obj_get_prop(iso, desc, isolate.intern_atom_str(iso, "get"));
        let s = isolate.obj_get_prop(iso, desc, isolate.intern_atom_str(iso, "set"));
        if value.js_is_undef(g) { g = 0; }
        if value.js_is_undef(s) { s = 0; }
        let attrs = isolate.ATTR_ACCESSOR | (enumerable ? 2 : 0) | (configurable ? 4 : 0);
        if !isolate.obj_set_prop_attrs(iso, obj, key, value.js_undef(), attrs, g, s) {
            raise_builtin(iso, 1, "Cannot define property");
        }
        return obj
    }
    let val = has_value ? isolate.obj_get_prop(iso, desc, isolate.intern_atom_str(iso, "value")) : value.js_undef();
    let attrs = (writable ? 1 : 0) | (enumerable ? 2 : 0) | (configurable ? 4 : 0);
    // If the property already exists, preserve unspecified attributes.
    if isolate.obj_has_own(iso, obj, key) {
        let old_attrs = isolate.obj_get_own_attrs(iso, obj, key);
        if old_attrs >= 0 {
            if (old_attrs & 4) == 0 {
                if has_value && !attr_bool(iso, desc, "writable", false) && (old_attrs & 1) != 0 { raise_builtin(iso, 1, "Cannot redefine property"); return 0 }
            }
        }
    }
    if !isolate.obj_set_prop_attrs(iso, obj, key, val, attrs, 0, 0) {
        raise_builtin(iso, 1, "Cannot define property");
    }
    obj
}

def desc_is_callable(iso: isolate.Isolate, v: long) -> bool {
    if value.js_is_undef(v) { return true }
    value.js_is_handle(v, value.TAG_CLOSURE) && isolate.closure_alive(iso, v)
}

def desc_values_same(iso: isolate.Isolate, a: long, b: long) -> bool {
    if value.js_is_number(a) && value.js_is_number(b) {
        if value.js_is_nan(a) && value.js_is_nan(b) { return true }
        let fa = value.js_to_f64(a);
        let fb = value.js_to_f64(b);
        if fa == 0.0 && fb == 0.0 { return value.js_is_neg_zero(a) == value.js_is_neg_zero(b) }
        return fa == fb
    }
    ops.strict_eq(iso, a, b)
}

def define_own_generic(iso: isolate.Isolate, obj: long, key: long, desc: long) -> bool {
    let has_value = has_attr(iso, desc, "value");
    let has_writable = has_attr(iso, desc, "writable");
    let has_enumerable = has_attr(iso, desc, "enumerable");
    let has_configurable = has_attr(iso, desc, "configurable");
    let has_get = has_attr(iso, desc, "get");
    let has_set = has_attr(iso, desc, "set");
    if (has_get || has_set) && (has_value || has_writable) {
        raise_builtin(iso, 1, "Invalid property descriptor. Cannot both specify accessors and a value or writable attribute");
        return false
    }
    let getv = value.js_undef();
    let setv = value.js_undef();
    if has_get {
        getv = isolate.obj_get_prop(iso, desc, isolate.intern_atom_str(iso, "get"));
        if !value.js_is_undef(getv) && !desc_is_callable(iso, getv) { raise_builtin(iso, 1, "Getter must be a function"); return false }
    }
    if has_set {
        setv = isolate.obj_get_prop(iso, desc, isolate.intern_atom_str(iso, "set"));
        if !value.js_is_undef(setv) && !desc_is_callable(iso, setv) { raise_builtin(iso, 1, "Setter must be a function"); return false }
    }
    let valv = value.js_undef();
    if has_value { valv = isolate.obj_get_prop(iso, desc, isolate.intern_atom_str(iso, "value")); }
    let exists = isolate.obj_has_own(iso, obj, key);
    let old_attrs = exists ? isolate.obj_get_own_attrs(iso, obj, key) : 0;
    let old_acc = exists && (old_attrs & isolate.ATTR_ACCESSOR) != 0;
    let old_w = exists && (old_attrs & isolate.ATTR_WRITABLE) != 0;
    let old_en = exists && (old_attrs & isolate.ATTR_ENUMERABLE) != 0;
    let old_cf = exists && (old_attrs & isolate.ATTR_CONFIGURABLE) != 0;
    let old_val = value.js_undef();
    let old_g = 0;
    let old_s = 0;
    if exists {
        if old_acc {
            old_g = isolate.obj_get_own_getter(iso, obj, key);
            old_s = isolate.obj_get_own_setter(iso, obj, key);
        } else {
            old_val = isolate.obj_get_own_raw(iso, obj, key);
        }
    }
    let final_acc = old_acc;
    if has_get || has_set { final_acc = true; }
    if has_value || has_writable { final_acc = false; }
    if exists && !old_cf {
        if has_configurable && attr_bool(iso, desc, "configurable", false) {
            raise_builtin(iso, 1, "Cannot redefine property");
            return false
        }
        if has_enumerable && (attr_bool(iso, desc, "enumerable", false) != old_en) {
            raise_builtin(iso, 1, "Cannot redefine property");
            return false
        }
        if final_acc != old_acc {
            raise_builtin(iso, 1, "Cannot redefine property");
            return false
        }
        if old_acc {
            if has_get {
                let ng = value.js_is_undef(getv) ? 0 : getv;
                if ng != old_g { raise_builtin(iso, 1, "Cannot redefine property"); return false }
            }
            if has_set {
                let ns = value.js_is_undef(setv) ? 0 : setv;
                if ns != old_s { raise_builtin(iso, 1, "Cannot redefine property"); return false }
            }
        } else {
            if has_writable && attr_bool(iso, desc, "writable", false) && !old_w {
                raise_builtin(iso, 1, "Cannot redefine property");
                return false
            }
            if !old_w && has_value && !desc_values_same(iso, old_val, valv) {
                raise_builtin(iso, 1, "Cannot redefine property");
                return false
            }
        }
    }
    if final_acc {
        let gg = has_get ? (value.js_is_undef(getv) ? 0 : getv) : old_g;
        let ss = has_set ? (value.js_is_undef(setv) ? 0 : setv) : old_s;
        let nen = has_enumerable ? attr_bool(iso, desc, "enumerable", false) : old_en;
        let ncf = has_configurable ? attr_bool(iso, desc, "configurable", false) : old_cf;
        let attrs = isolate.ATTR_ACCESSOR | (nen ? 2 : 0) | (ncf ? 4 : 0);
        if !isolate.obj_set_prop_attrs_force(iso, obj, key, value.js_undef(), attrs, gg, ss) {
            raise_builtin(iso, 1, "Cannot define property");
            return false
        }
        return true
    }
    let nv = has_value ? valv : (old_acc ? value.js_undef() : old_val);
    let nw = has_writable ? attr_bool(iso, desc, "writable", false) : (old_acc ? false : old_w);
    let nen = has_enumerable ? attr_bool(iso, desc, "enumerable", false) : old_en;
    let ncf = has_configurable ? attr_bool(iso, desc, "configurable", false) : old_cf;
    let attrs = (nw ? 1 : 0) | (nen ? 2 : 0) | (ncf ? 4 : 0);
    if !isolate.obj_set_prop_attrs_force(iso, obj, key, nv, attrs, 0, 0) {
        raise_builtin(iso, 1, "Cannot define property");
        return false
    }
    true
}

def define_array_prop(iso: isolate.Isolate, arr: long, key: long, desc: long) -> bool {
    let has_value = has_attr(iso, desc, "value");
    let has_writable = has_attr(iso, desc, "writable");
    let has_enumerable = has_attr(iso, desc, "enumerable");
    let has_configurable = has_attr(iso, desc, "configurable");
    let has_get = has_attr(iso, desc, "get");
    let has_set = has_attr(iso, desc, "set");
    if (has_get || has_set) && (has_value || has_writable) {
        raise_builtin(iso, 1, "Invalid property descriptor. Cannot both specify accessors and a value or writable attribute");
        return false
    }
    if key >= 0 && key == isolate.ATOM_LENGTH {
        if has_get || has_set {
            raise_builtin(iso, 1, "Cannot redefine property");
            return false
        }
        if has_configurable && attr_bool(iso, desc, "configurable", false) {
            raise_builtin(iso, 1, "Cannot redefine property");
            return false
        }
        if has_enumerable && attr_bool(iso, desc, "enumerable", false) {
            raise_builtin(iso, 1, "Cannot redefine property");
            return false
        }
        let old_len = isolate.arr_len(iso, arr);
        if has_value {
            let v = isolate.obj_get_prop(iso, desc, isolate.intern_atom_str(iso, "value"));
            let n = ops.to_number(iso, v);
            if iso.has_exc { return false }
            if !value.js_is_number(n) { raise_builtin(iso, 1, "Invalid array length"); return false }
            let f = value.js_to_f64(n);
            if !math.is_finite(f) || f < 0.0 || f > 4294967295.0 || math.trunc(f) != f {
                raise_builtin(iso, 2, "Invalid array length");
                return false
            }
            let nl = f as long;
            if nl != old_len {
                if !isolate.arr_length_writable(iso, arr) {
                    raise_builtin(iso, 1, "Cannot redefine property");
                    return false
                }
                if !isolate.arr_set_len_checked(iso, arr, nl) {
                    raise_builtin(iso, 1, "Cannot delete property");
                    return false
                }
            }
        }
        if has_writable {
            let nw = attr_bool(iso, desc, "writable", false);
            if nw && !isolate.arr_length_writable(iso, arr) {
                raise_builtin(iso, 1, "Cannot redefine property");
                return false
            }
            if !nw { isolate.arr_set_length_writable(iso, arr, false); }
        }
        return true
    }
    let idx = elem_index_value(iso, isolate.key_to_value(iso, key));
    if idx < 0 {
        let exp = isolate.arr_expando(iso, arr, true);
        if exp == 0 { raise_builtin(iso, 1, "Cannot define property"); return false }
        return define_own_generic(iso, exp, key, desc)
    }
    if has_get || has_set {
        raise_builtin(iso, 1, "Accessor array index descriptors not supported");
        return false
    }
    let old_len = isolate.arr_len(iso, arr);
    let exists = idx < old_len;
    let old_attrs = exists ? isolate.arr_elem_attrs_at(iso, arr, idx) : isolate.ATTR_DEFAULT;
    let old_w = exists && (old_attrs & 1) != 0;
    let old_en = exists && (old_attrs & 2) != 0;
    let old_cf = exists && (old_attrs & 4) != 0;
    let valv = has_value ? isolate.obj_get_prop(iso, desc, isolate.intern_atom_str(iso, "value")) : value.js_undef();
    if exists && !old_cf {
        if has_configurable && attr_bool(iso, desc, "configurable", false) {
            raise_builtin(iso, 1, "Cannot redefine property");
            return false
        }
        if has_enumerable && (attr_bool(iso, desc, "enumerable", false) != old_en) {
            raise_builtin(iso, 1, "Cannot redefine property");
            return false
        }
        if has_writable && attr_bool(iso, desc, "writable", false) && !old_w {
            raise_builtin(iso, 1, "Cannot redefine property");
            return false
        }
        if !old_w && has_value && !desc_values_same(iso, isolate.arr_get(iso, arr, idx), valv) {
            raise_builtin(iso, 1, "Cannot redefine property");
            return false
        }
    }
    let nw = has_writable ? attr_bool(iso, desc, "writable", false) : (exists ? old_w : false);
    let nen = has_enumerable ? attr_bool(iso, desc, "enumerable", false) : (exists ? old_en : false);
    let ncf = has_configurable ? attr_bool(iso, desc, "configurable", false) : (exists ? old_cf : false);
    if !exists {
        if !isolate.arr_length_writable(iso, arr) {
            raise_builtin(iso, 1, "Cannot extend array");
            return false
        }
        if !isolate.arr_set_len_checked(iso, arr, idx + 1) {
            raise_builtin(iso, 1, "Cannot extend array");
            return false
        }
    }
    if has_value {
        if !exists || old_w {
            if !isolate.arr_set(iso, arr, idx, valv) {
                raise_builtin(iso, 1, "Cannot define property");
                return false
            }
        }
    }
    let attrs = (nw ? 1 : 0) | (nen ? 2 : 0) | (ncf ? 4 : 0);
    isolate.arr_elem_attrs_set(iso, arr, idx, attrs);
    true
}

def define_property_impl(iso: isolate.Isolate, obj: long, key: long, desc: long) noalloc -> long {
    if !value.js_is_handle(desc, value.TAG_OBJ) {
        raise_builtin(iso, 1, "Property description must be an object");
        return 0
    }
    if value.js_is_handle(obj, value.TAG_ARR) {
        if define_array_prop(iso, obj, key, desc) { return obj }
        return 0
    }
    if value.js_is_handle(obj, value.TAG_CLOSURE) {
        let sh = isolate.closure_obj(iso, obj);
        if !value.js_is_handle(sh, value.TAG_OBJ) && (isolate.closure_flags(iso, obj) & isolate.CLO_FLAG_NATIVE) != 0 {
            let is_len = key >= 0 && key == isolate.intern_atom_str(iso, "length");
            let is_name = key >= 0 && key == isolate.intern_atom_str(iso, "name");
            if is_len || is_name {
                let mv = native_fn_meta_get(iso, isolate.closure_fn_id(iso, obj), is_len, obj);
                if !value.js_is_undef(mv) { sh = isolate.closure_obj(iso, obj); }
            }
        }
        if !value.js_is_handle(sh, value.TAG_OBJ) { sh = isolate.closure_ensure_own_obj(iso, obj); }
        if !value.js_is_handle(sh, value.TAG_OBJ) {
            raise_builtin(iso, 1, "Cannot define property");
            return 0
        }
        if define_own_generic(iso, sh, key, desc) { return obj }
        return 0
    }
    if value.js_is_handle(obj, value.TAG_PROMISE) {
        let exp = isolate.prom_expando(iso, obj, true);
        if exp == 0 {
            raise_builtin(iso, 1, "Cannot define property");
            return 0
        }
        if define_own_generic(iso, exp, key, desc) { return obj }
        return 0
    }
    if !value.js_is_handle(obj, value.TAG_OBJ) {
        raise_builtin(iso, 1, "Object.defineProperty called on non-object");
        return 0
    }
    if define_own_generic(iso, obj, key, desc) { return obj }
    0
}

def define_data_prop_desc(iso: isolate.Isolate, obj: long, key: long, desc: long) noalloc -> bool {
    if value.js_is_handle(obj, value.TAG_OBJ) {
        return define_own_generic(iso, obj, key, desc)
    }
    if value.js_is_handle(obj, value.TAG_ARR) {
        return define_array_prop(iso, obj, key, desc)
    }
    if value.js_is_handle(obj, value.TAG_CLOSURE) {
        let sh = isolate.closure_ensure_own_obj(iso, obj);
        if value.js_is_handle(sh, value.TAG_OBJ) { return define_own_generic(iso, sh, key, desc) }
    }
    raise_builtin(iso, 1, "Cannot define property");
    false
}

def obj_define_prop(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let obj = arg_at(iso, args, 0);
    let key = ops.op_key(iso, arg_at(iso, args, 1));
    let desc = arg_at(iso, args, 2);
    define_property_impl(iso, obj, key, desc)
}

def obj_define_props(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let obj = arg_at(iso, args, 0);
    define_properties_obj(iso, obj, arg_at(iso, args, 1));
    obj
}

def get_own_descriptor(iso: isolate.Isolate, obj: long, key: long) noalloc -> long {
    if value.js_is_handle(obj, value.TAG_CLOSURE) {
        let sh = isolate.closure_obj(iso, obj);
        if !value.js_is_handle(sh, value.TAG_OBJ) && (isolate.closure_flags(iso, obj) & isolate.CLO_FLAG_NATIVE) != 0 {
            let is_len = key >= 0 && key == isolate.intern_atom_str(iso, "length");
            let is_name = key >= 0 && key == isolate.intern_atom_str(iso, "name");
            if is_len || is_name {
                let mv = native_fn_meta_get(iso, isolate.closure_fn_id(iso, obj), is_len, obj);
                if !value.js_is_undef(mv) { sh = isolate.closure_obj(iso, obj); }
            }
        }
        if !value.js_is_handle(sh, value.TAG_OBJ) || !isolate.obj_has_own(iso, sh, key) { return value.js_undef() }
        return get_own_descriptor(iso, sh, key)
    }
    if value.js_is_handle(obj, value.TAG_OBJ) {
        if !isolate.obj_has_own(iso, obj, key) { return value.js_undef() }
        let attrs = isolate.obj_get_own_attrs(iso, obj, key);
        let out = isolate.alloc_obj(iso);
        if (attrs & isolate.ATTR_ACCESSOR) != 0 {
            let g = isolate.obj_get_own_getter(iso, obj, key);
            let s = isolate.obj_get_own_setter(iso, obj, key);
            let _ = isolate.obj_set_prop(iso, out, isolate.intern_atom_str(iso, "get"), g != 0 ? g : value.js_undef());
            let _ = isolate.obj_set_prop(iso, out, isolate.intern_atom_str(iso, "set"), s != 0 ? s : value.js_undef());
            let _ = isolate.obj_set_prop(iso, out, isolate.intern_atom_str(iso, "enumerable"), value.js_bool((attrs & 2) != 0));
            let _ = isolate.obj_set_prop(iso, out, isolate.intern_atom_str(iso, "configurable"), value.js_bool((attrs & 4) != 0));
        } else {
            let v = isolate.obj_get_own_raw(iso, obj, key);
            let _ = isolate.obj_set_prop(iso, out, isolate.intern_atom_str(iso, "value"), v);
            let _ = isolate.obj_set_prop(iso, out, isolate.intern_atom_str(iso, "writable"), value.js_bool((attrs & 1) != 0));
            let _ = isolate.obj_set_prop(iso, out, isolate.intern_atom_str(iso, "enumerable"), value.js_bool((attrs & 2) != 0));
            let _ = isolate.obj_set_prop(iso, out, isolate.intern_atom_str(iso, "configurable"), value.js_bool((attrs & 4) != 0));
        }
        return out
    }
    if value.js_is_handle(obj, value.TAG_PROMISE) {
        let expd = isolate.prom_expando(iso, obj, false);
        if expd != 0 && isolate.obj_has_own(iso, expd, key) {
            return build_desc_object_from(iso, expd, key)
        }
        return value.js_undef()
    }
    if value.js_is_handle(obj, value.TAG_ARR) {
        let idx = elem_index_value(iso, isolate.key_to_value(iso, key));
        if idx >= 0 && idx < isolate.arr_len(iso, obj) {
            let out = isolate.alloc_obj(iso);
            let attrs = isolate.arr_elem_attrs_at(iso, obj, idx);
            let _ = isolate.obj_set_prop(iso, out, isolate.intern_atom_str(iso, "value"), isolate.arr_get(iso, obj, idx));
            let _ = isolate.obj_set_prop(iso, out, isolate.intern_atom_str(iso, "writable"), value.js_bool((attrs & 1) != 0));
            let _ = isolate.obj_set_prop(iso, out, isolate.intern_atom_str(iso, "enumerable"), value.js_bool((attrs & 2) != 0));
            let _ = isolate.obj_set_prop(iso, out, isolate.intern_atom_str(iso, "configurable"), value.js_bool((attrs & 4) != 0));
            return out
        }
        let expd = isolate.arr_expando(iso, obj, false);
        if expd != 0 && isolate.obj_has_own(iso, expd, key) {
            return build_desc_object_from(iso, expd, key)
        }
        if key >= 0 && key == isolate.ATOM_LENGTH {
            let out = isolate.alloc_obj(iso);
            let _ = isolate.obj_set_prop(iso, out, isolate.intern_atom_str(iso, "value"), value.js_from_int(isolate.arr_len(iso, obj)));
            let _ = isolate.obj_set_prop(iso, out, isolate.intern_atom_str(iso, "writable"), value.js_bool(isolate.arr_length_writable(iso, obj)));
            let _ = isolate.obj_set_prop(iso, out, isolate.intern_atom_str(iso, "enumerable"), value.js_bool(false));
            let _ = isolate.obj_set_prop(iso, out, isolate.intern_atom_str(iso, "configurable"), value.js_bool(false));
            return out
        }
    }
    if value.js_is_handle(obj, value.TAG_STR) {
        let idx = elem_index_value(iso, isolate.key_to_value(iso, key));
        if idx >= 0 && idx < isolate.str_u16_len(iso, obj) {
            let out = isolate.alloc_obj(iso);
            let cu = isolate.str_char_code_at(iso, obj, idx);
            let _ = isolate.obj_set_prop(iso, out, isolate.intern_atom_str(iso, "value"), scalar_char_string(iso, cu));
            let _ = isolate.obj_set_prop(iso, out, isolate.intern_atom_str(iso, "writable"), value.js_bool(false));
            let _ = isolate.obj_set_prop(iso, out, isolate.intern_atom_str(iso, "enumerable"), value.js_bool(true));
            let _ = isolate.obj_set_prop(iso, out, isolate.intern_atom_str(iso, "configurable"), value.js_bool(false));
            return out
        }
        if key >= 0 && key == isolate.ATOM_LENGTH {
            let out = isolate.alloc_obj(iso);
            let _ = isolate.obj_set_prop(iso, out, isolate.intern_atom_str(iso, "value"), value.js_from_int(isolate.str_u16_len(iso, obj)));
            let _ = isolate.obj_set_prop(iso, out, isolate.intern_atom_str(iso, "writable"), value.js_bool(false));
            let _ = isolate.obj_set_prop(iso, out, isolate.intern_atom_str(iso, "enumerable"), value.js_bool(false));
            let _ = isolate.obj_set_prop(iso, out, isolate.intern_atom_str(iso, "configurable"), value.js_bool(false));
            return out
        }
    }
    value.js_undef()
}

def obj_get_own_desc(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    get_own_descriptor(iso, arg_at(iso, args, 0), ops.op_key(iso, arg_at(iso, args, 1)))
}

def obj_get_proto_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let o = arg_at(iso, args, 0);
    if value.js_is_null(o) || value.js_is_undef(o) { raise_builtin(iso, 1, "Cannot convert undefined or null to object"); return 0 }
    if value.js_is_handle(o, value.TAG_OBJ) { return isolate.obj_proto(iso, o) }
    if value.js_is_handle(o, value.TAG_ARR) { return isolate.intr_get(iso, isolate.INTR_ARR_PROTO) }
    if value.js_is_handle(o, value.TAG_CLOSURE) {
        let par = isolate.closure_parent(iso, o);
        if par != 0 { return par }
        return isolate.intr_get(iso, isolate.INTR_FUN_PROTO)
    }
    if value.js_is_handle(o, value.TAG_STR) { return isolate.intr_get(iso, isolate.INTR_STR_PROTO) }
    if value.js_is_handle(o, value.TAG_PROMISE) { return isolate.prom_proto(iso, o) }
    if value.js_is_int(o) || value.js_is_double(o) || o == value.TAG_NAN { return isolate.intr_get(iso, isolate.INTR_NUM_PROTO) }
    if value.js_is_bool(o) { return isolate.intr_get(iso, isolate.INTR_BOOL_PROTO) }
    if value.js_is_symbol(o) { return isolate.intr_get(iso, isolate.INTR_SYM_PROTO) }
    if value.js_is_bigint(o) { return isolate.intr_get(iso, isolate.INTR_BIGINT_PROTO) }
    value.js_null()
}

def obj_set_proto_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let o = arg_at(iso, args, 0);
    let p = arg_at(iso, args, 1);
    if value.js_is_handle(o, value.TAG_OBJ) {
        let _ = isolate.obj_set_proto(iso, o, p);
    } else if value.js_is_handle(o, value.TAG_CLOSURE) {
        if value.js_is_null(p) { isolate.closure_set_parent(iso, o, 0); }
        else if value.js_is_handle(p, value.TAG_CLOSURE) || value.js_is_handle(p, value.TAG_OBJ) { isolate.closure_set_parent(iso, o, p); }
    } else if value.js_is_handle(o, value.TAG_PROMISE) {
        if value.js_is_null(p) || value.js_is_handle(p, value.TAG_OBJ) { let _ = isolate.prom_set_proto(iso, o, p); }
    }
    o
}

def obj_lock_props(iso: isolate.Isolate, o: long, also_frozen: bool) noalloc -> void {
    if !value.js_is_handle(o, value.TAG_OBJ) { return }
    let keys = own_keys_all(iso, o);
    let n = isolate.arr_len(iso, keys);
    for i in 0..n {
        let kv = isolate.arr_get(iso, keys, i);
        let key = ops.op_key(iso, kv);
        let attrs = isolate.obj_get_own_attrs(iso, o, key);
        if attrs < 0 { continue }
        if (attrs & 2) == 0 || (attrs & 4) == 0 { continue } // only configurable props need tightening
        let new_attrs = attrs & ~4;
        let val = value.js_undef(); let getr = 0; let setr = 0;
        if (attrs & 8) != 0 {
            getr = isolate.obj_get_own_getter(iso, o, key);
            setr = isolate.obj_get_own_setter(iso, o, key);
        } else {
            val = isolate.obj_get_own_raw(iso, o, key);
            if also_frozen { new_attrs = new_attrs & ~1; }
        }
        let _ = isolate.obj_set_prop_attrs(iso, o, key, val, new_attrs, getr, setr);
    }
    let _ = isolate.release_arr(iso, keys);
}
def obj_is_sealed_check(iso: isolate.Isolate, o: long) noalloc -> bool {
    if !value.js_is_handle(o, value.TAG_OBJ) { return true }
    let fl = isolate.obj_flags(iso, o);
    if (fl & isolate.OBJ_FLAG_SEALED) != 0 { return true }
    if (fl & isolate.OBJ_FLAG_NONEXT) == 0 { return false }
    let keys = own_keys_all(iso, o);
    let n = isolate.arr_len(iso, keys);
    let ok = true;
    for i in 0..n {
        let key = ops.op_key(iso, isolate.arr_get(iso, keys, i));
        let attrs = isolate.obj_get_own_attrs(iso, o, key);
        if attrs >= 0 && (attrs & 4) != 0 { ok = false; break }
    }
    let _ = isolate.release_arr(iso, keys);
    ok
}
def obj_is_frozen_check(iso: isolate.Isolate, o: long) noalloc -> bool {
    if !value.js_is_handle(o, value.TAG_OBJ) { return true }
    let fl = isolate.obj_flags(iso, o);
    if (fl & isolate.OBJ_FLAG_FROZEN) != 0 { return true }
    if (fl & isolate.OBJ_FLAG_NONEXT) == 0 { return false }
    let keys = own_keys_all(iso, o);
    let n = isolate.arr_len(iso, keys);
    let ok = true;
    for i in 0..n {
        let key = ops.op_key(iso, isolate.arr_get(iso, keys, i));
        let attrs = isolate.obj_get_own_attrs(iso, o, key);
        if attrs >= 0 {
            if (attrs & 4) != 0 { ok = false; break }
            if (attrs & 8) == 0 && (attrs & 1) != 0 { ok = false; break }
        }
    }
    let _ = isolate.release_arr(iso, keys);
    ok
}
def obj_freeze_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let o = arg_at(iso, args, 0);
    if value.js_is_handle(o, value.TAG_OBJ) {
        obj_lock_props(iso, o, true);
        isolate.obj_or_flags(iso, o, isolate.OBJ_FLAG_FROZEN | isolate.OBJ_FLAG_SEALED | isolate.OBJ_FLAG_NONEXT);
    }
    o
}

def obj_seal_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let o = arg_at(iso, args, 0);
    if value.js_is_handle(o, value.TAG_OBJ) {
        obj_lock_props(iso, o, false);
        isolate.obj_or_flags(iso, o, isolate.OBJ_FLAG_SEALED | isolate.OBJ_FLAG_NONEXT);
    }
    o
}

def obj_is_frozen_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let o = arg_at(iso, args, 0);
    if !value.js_is_handle(o, value.TAG_OBJ) {
        if value.js_is_handle(o, value.TAG_ARR) || value.js_is_handle(o, value.TAG_CLOSURE)
            || value.js_is_handle(o, value.TAG_PROMISE) { return value.js_bool(false) }
        return value.js_bool(true)
    }
    value.js_bool(obj_is_frozen_check(iso, o))
}

def obj_is_sealed_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let o = arg_at(iso, args, 0);
    if !value.js_is_handle(o, value.TAG_OBJ) {
        if value.js_is_handle(o, value.TAG_ARR) || value.js_is_handle(o, value.TAG_CLOSURE)
            || value.js_is_handle(o, value.TAG_PROMISE) { return value.js_bool(false) }
        return value.js_bool(true)
    }
    value.js_bool(obj_is_sealed_check(iso, o))
}

def obj_has_own_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let o = arg_at(iso, args, 0);
    let key = ops.op_key(iso, arg_at(iso, args, 1));
    let k = key;
    if value.js_is_handle(o, value.TAG_CLOSURE) { return value.js_bool(closure_has_own_key(iso, o, k)) }
    if value.js_is_handle(o, value.TAG_OBJ) { return value.js_bool(isolate.obj_has_own(iso, o, k)) }
    if value.js_is_handle(o, value.TAG_PROMISE) {
        let exp = isolate.prom_expando(iso, o, false);
        if exp != 0 { return value.js_bool(isolate.obj_has_own(iso, exp, k)) }
        return value.js_bool(false)
    }
    if value.js_is_handle(o, value.TAG_ARR) {
        let idx = elem_index_value(iso, isolate.key_to_value(iso, k));
        if idx >= 0 { return value.js_bool(idx < isolate.arr_len(iso, o)) }
        if k >= 0 && k == isolate.ATOM_LENGTH { return value.js_bool(true) }
    }
    if value.js_is_handle(o, value.TAG_STR) {
        let idx = elem_index_value(iso, isolate.key_to_value(iso, k));
        if idx >= 0 { return value.js_bool(idx < isolate.str_u16_len(iso, o)) }
        if k >= 0 && k == isolate.ATOM_LENGTH { return value.js_bool(true) }
    }
    value.js_bool(false)
}

def obj_is_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let a = arg_at(iso, args, 0);
    let b = arg_at(iso, args, 1);
    if value.js_is_number(a) && value.js_is_number(b) {
        if value.js_is_nan(a) && value.js_is_nan(b) { return value.js_bool(true) }
        let fa = value.js_to_f64(a);
        let fb = value.js_to_f64(b);
        if fa == 0.0 && fb == 0.0 {
            let sa = value.js_is_neg_zero(a);
            let sb = value.js_is_neg_zero(b);
            return value.js_bool(sa == sb)
        }
    }
    value.js_bool(ops.strict_eq(iso, a, b))
}

def obj_get_own_names_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let o = arg_at(iso, args, 0);
    if value.js_is_handle(o, value.TAG_STR) {
        let keys = keys_array(iso, o);
        let lk = isolate.alloc_str_from_y(iso, "length", true);
        let _ = isolate.arr_push(iso, keys, lk);
        return keys
    }
    if value.js_is_handle(o, value.TAG_ARR) {
        let out = isolate.alloc_arr(iso, 8);
        let n = isolate.arr_len(iso, o);
        for i in 0..n {
            let s = ops.format_number_to_slab(iso, value.js_from_int(i));
            let _ = isolate.arr_push(iso, out, s);
            let _ = isolate.release_str(iso, s);
        }
        let lk = isolate.alloc_str_from_y(iso, "length", true);
        let _ = isolate.arr_push(iso, out, lk);
        let exp = isolate.arr_expando(iso, o, false);
        if exp != 0 {
            let all = isolate.obj_own_all_keys(iso, exp);
            let an = isolate.arr_len(iso, all);
            for i in 0..an {
                let kv = isolate.arr_get(iso, all, i);
                if !value.js_is_handle(kv, value.TAG_STR) { continue }
                let slen = isolate.str_byte_len(iso, kv);
                if slen == 14 {
                    let da = isolate.str_data_addr(iso, kv);
                    let hidden = "__is_arguments";
                    let eq = true;
                    for hi in 0..14 { if isolate.rd8(da + hi) != (hidden[hi] as long) { eq = false; break } }
                    if eq { continue }
                }
                if slen == 10 {
                    let da = isolate.str_data_addr(iso, kv);
                    let hidden = "__arr_meta";
                    let eq = true;
                    for hi in 0..10 { if isolate.rd8(da + hi) != (hidden[hi] as long) { eq = false; break } }
                    if eq { continue }
                }
                let _ = isolate.arr_push(iso, out, kv);
            }
            let _ = isolate.release_arr(iso, all);
        }
        return out
    }
    let all = own_keys_all(iso, o);
    let out = isolate.alloc_arr(iso, 8);
    let n = isolate.arr_len(iso, all);
    for i in 0..n {
        let kv = isolate.arr_get(iso, all, i);
        if value.js_is_handle(kv, value.TAG_STR) { let _ = isolate.arr_push(iso, out, kv); }
    }
    let _ = isolate.release_arr(iso, all);
    out
}

def obj_get_own_symbols_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let o = arg_at(iso, args, 0);
    let out = isolate.alloc_arr(iso, 8);
    if out == 0 { return 0 }
    if value.js_is_handle(o, value.TAG_OBJ) {
        let all = isolate.obj_own_all_keys(iso, o);
        if all != 0 {
            let n = isolate.arr_len(iso, all);
            for i in 0..n {
                let kv = isolate.arr_get(iso, all, i);
                if value.js_is_symbol(kv) { let _ = isolate.arr_push(iso, out, kv); }
            }
            let _ = isolate.release_arr(iso, all);
        }
    } else if value.js_is_handle(o, value.TAG_ARR) {
        let exp = isolate.arr_expando(iso, o, false);
        if exp != 0 {
            let all = isolate.obj_own_all_keys(iso, exp);
            if all != 0 {
                let n = isolate.arr_len(iso, all);
                for i in 0..n {
                    let kv = isolate.arr_get(iso, all, i);
                    if value.js_is_symbol(kv) { let _ = isolate.arr_push(iso, out, kv); }
                }
                let _ = isolate.release_arr(iso, all);
            }
        }
    }
    out
}

def obj_prevent_ext_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let o = arg_at(iso, args, 0);
    if value.js_is_handle(o, value.TAG_OBJ) { isolate.obj_or_flags(iso, o, isolate.OBJ_FLAG_NONEXT); }
    o
}
def obj_is_ext_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let o = arg_at(iso, args, 0);
    if value.js_is_handle(o, value.TAG_ARR) || value.js_is_handle(o, value.TAG_CLOSURE)
        || value.js_is_handle(o, value.TAG_PROMISE) {
        return value.js_bool(true)
    }
    if !value.js_is_handle(o, value.TAG_OBJ) { return value.js_bool(false) }
    value.js_bool((isolate.obj_flags(iso, o) & isolate.OBJ_FLAG_NONEXT) == 0)
}

// Object.prototype
def is_arguments_array(iso: isolate.Isolate, v: long) noalloc -> bool {
    if !value.js_is_handle(v, value.TAG_ARR) { return false }
    let exp = isolate.arr_expando(iso, v, false);
    if exp == 0 { return false }
    let mk = isolate.obj_get_prop(iso, exp, isolate.intern_atom_str(iso, "__is_arguments"));
    ops.to_boolean(iso, mk)
}
def unbox_obj_prim(iso: isolate.Isolate, v: long) noalloc -> long {
    if !value.js_is_handle(v, value.TAG_OBJ) { return v }
    let p = isolate.obj_internal_get(iso, v);
    if p != -1 && (value.js_is_number(p) || value.js_is_bool(p) || value.js_is_handle(p, value.TAG_STR)
        || value.js_is_symbol(p) || value.js_is_bigint(p)) { return p }
    v
}
def box_primitive_obj(iso: isolate.Isolate, v: long) noalloc -> long {
    let proto = 0;
    if value.js_is_int(v) || v == value.TAG_NAN || value.js_is_double(v) { proto = isolate.intr_get(iso, isolate.INTR_NUM_PROTO); }
    else if value.js_is_bool(v) { proto = isolate.intr_get(iso, isolate.INTR_BOOL_PROTO); }
    else if value.js_is_handle(v, value.TAG_STR) { proto = isolate.intr_get(iso, isolate.INTR_STR_PROTO); }
    else if value.js_is_symbol(v) { proto = isolate.intr_get(iso, isolate.INTR_SYM_PROTO); }
    else if value.js_is_bigint(v) { proto = isolate.intr_get(iso, isolate.INTR_BIGINT_PROTO); }
    if proto == 0 { return isolate.alloc_obj(iso) }
    let o = isolate.alloc_obj_proto(iso, proto, isolate.CLS_ORDINARY);
    if o != 0 {
        isolate.obj_internal_set(iso, o, v);
        if value.js_is_handle(v, value.TAG_STR) {
            let ln = isolate.str_u16_len(iso, v);
            let _ = isolate.obj_set_prop_attrs(iso, o, isolate.intern_atom_str(iso, "length"), value.js_from_int(ln), 0, 0, 0);
            for i in 0..ln {
                let ch = str_slice_u16(iso, v, i, i + 1);
                let k = ops.format_number_to_slab(iso, value.js_from_int(i));
                let key = isolate.key_from_string_handle(iso, k);
                let _ = isolate.release_str(iso, k);
                let _ = isolate.obj_set_prop_attrs(iso, o, key, ch, 2, 0, 0);
                let _ = isolate.release_str(iso, ch);
            }
        }
    }
    o
}
def is_array_or_proxy_array(iso: isolate.Isolate, v: long) noalloc -> bool {
    let cur = v;
    for d in 0..16 {
        if is_arguments_array(iso, cur) { return false }
        if value.js_is_handle(cur, value.TAG_ARR) { return true }
        if value.js_is_handle(cur, value.TAG_OBJ) && isolate.obj_class(iso, cur) == isolate.CLS_PROXY {
            let meta = isolate.obj_internal_get(iso, cur);
            if value.js_is_handle(meta, value.TAG_ARR) && isolate.arr_len(iso, meta) > 0 { cur = isolate.arr_get(iso, meta, 0); }
            else { return false }
        } else { return false }
    }
    false
}
def objp_to_string(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    if value.js_is_undef(this_val) { return sval(iso, "[object Undefined]") }
    if value.js_is_null(this_val) { return sval(iso, "[object Null]") }
    if is_arguments_array(iso, this_val) { return sval(iso, "[object Arguments]") }
    if value.js_is_handle(this_val, value.TAG_ARR) { return sval(iso, "[object Array]") }
    if value.js_is_handle(this_val, value.TAG_CLOSURE) { return sval(iso, "[object Function]") }
    if value.js_is_handle(this_val, value.TAG_STR) { return sval(iso, "[object String]") }
    if value.js_is_int(this_val) || value.js_is_double(this_val) || this_val == value.TAG_NAN { return sval(iso, "[object Number]") }
    if value.js_is_bool(this_val) { return sval(iso, "[object Boolean]") }
    if value.js_is_symbol(this_val) { return sval(iso, "[object Symbol]") }
    if value.js_is_handle(this_val, value.TAG_PROMISE) { return sval(iso, "[object Promise]") }
    if value.js_is_bigint(this_val) { return sval(iso, "[object BigInt]") }
    if value.js_is_handle(this_val, value.TAG_OBJ) || value.js_is_handle(this_val, value.TAG_ARR) || value.js_is_handle(this_val, value.TAG_CLOSURE) {
        let tag_sym = isolate.intr_get(iso, isolate.INTR_SYMBOL_TO_STRING_TAG);
        if tag_sym != 0 {
            let tkey = ops.op_key(iso, tag_sym);
            let tv = isolate.obj_get_prop(iso, this_val, tkey);
            if value.js_is_handle(tv, value.TAG_STR) {
                let a = isolate.alloc_str_from_y(iso, "[object ", false);
                let b = isolate.str_concat(iso, a, tv);
                let _ = isolate.release_str(iso, a);
                let c = isolate.str_concat(iso, b, sval(iso, "]"));
                let _ = isolate.release_str(iso, b);
                return c
            }
        }
    }
    if value.js_is_handle(this_val, value.TAG_OBJ) {
        let up = unbox_obj_prim(iso, this_val);
        if up != this_val {
            if value.js_is_number(up) { return sval(iso, "[object Number]") }
            if value.js_is_bool(up) { return sval(iso, "[object Boolean]") }
            if value.js_is_handle(up, value.TAG_STR) { return sval(iso, "[object String]") }
            if value.js_is_symbol(up) { return sval(iso, "[object Symbol]") }
            if value.js_is_bigint(up) { return sval(iso, "[object BigInt]") }
        }
        let cls = isolate.obj_class(iso, this_val);
        if cls == isolate.CLS_MAP { return sval(iso, "[object Map]") }
        if cls == isolate.CLS_SET { return sval(iso, "[object Set]") }
        if cls == isolate.CLS_WEAKMAP { return sval(iso, "[object WeakMap]") }
        if cls == isolate.CLS_WEAKSET { return sval(iso, "[object WeakSet]") }
        if cls == isolate.CLS_REGEXP { return sval(iso, "[object RegExp]") }
        if cls == isolate.CLS_DATE { return sval(iso, "[object Date]") }
        if cls == isolate.CLS_ERROR { return sval(iso, "[object Error]") }
        if cls == isolate.CLS_ARRAYBUFFER { return sval(iso, "[object ArrayBuffer]") }
        if cls == isolate.CLS_DATAVIEW { return sval(iso, "[object DataView]") }
        if cls == isolate.CLS_TYPED_ARRAY {
            let meta = isolate.obj_internal_get(iso, this_val);
            if value.js_is_handle(meta, value.TAG_ARR) && isolate.arr_len(iso, meta) >= 4 {
                let kind = value.js_as_int(isolate.arr_get(iso, meta, 3));
                if kind == TA_INT8 { return sval(iso, "[object Int8Array]") }
                if kind == TA_UINT8 { return sval(iso, "[object Uint8Array]") }
                if kind == TA_UINT8C { return sval(iso, "[object Uint8ClampedArray]") }
                if kind == TA_INT16 { return sval(iso, "[object Int16Array]") }
                if kind == TA_UINT16 { return sval(iso, "[object Uint16Array]") }
                if kind == TA_INT32 { return sval(iso, "[object Int32Array]") }
                if kind == TA_UINT32 { return sval(iso, "[object Uint32Array]") }
                if kind == TA_FLOAT32 { return sval(iso, "[object Float32Array]") }
                if kind == TA_FLOAT64 { return sval(iso, "[object Float64Array]") }
            }
            return sval(iso, "[object TypedArray]")
        }
        if cls == isolate.CLS_GENERATOR { return sval(iso, "[object Generator]") }
        if cls == isolate.CLS_PROXY { if is_array_or_proxy_array(iso, this_val) { return sval(iso, "[object Array]") } return sval(iso, "[object Object]") }
    }
    sval(iso, "[object Object]")
}

def objp_value_of(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    if value.js_is_null(this_val) || value.js_is_undef(this_val) { raise_builtin(iso, 1, "Cannot convert undefined or null to object"); return 0 }
    this_val
}

def objp_has_own(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let keyv = arg_at(iso, args, 0);
    let key = ops.op_key(iso, keyv);
    if value.js_is_handle(this_val, value.TAG_CLOSURE) { return value.js_bool(closure_has_own_key(iso, this_val, key)) }
    if value.js_is_handle(this_val, value.TAG_OBJ) { return value.js_bool(isolate.obj_has_own(iso, this_val, key)) }
    if value.js_is_handle(this_val, value.TAG_PROMISE) {
        let exp = isolate.prom_expando(iso, this_val, false);
        if exp != 0 { return value.js_bool(isolate.obj_has_own(iso, exp, key)) }
        return value.js_bool(false)
    }
    if value.js_is_handle(this_val, value.TAG_ARR) {
        let idx = elem_index_value(iso, keyv);
        if idx >= 0 { return value.js_bool(idx < isolate.arr_len(iso, this_val)) }
        if key >= 0 && key == isolate.ATOM_LENGTH { return value.js_bool(true) }
        let exp = isolate.arr_expando(iso, this_val, false);
        if exp != 0 { return value.js_bool(isolate.obj_has_own(iso, exp, key)) }
    }
    if value.js_is_handle(this_val, value.TAG_STR) {
        let idx = elem_index_value(iso, keyv);
        if idx >= 0 { return value.js_bool(idx < isolate.str_u16_len(iso, this_val)) }
        if key >= 0 && key == isolate.ATOM_LENGTH { return value.js_bool(true) }
    }
    value.js_bool(false)
}

def objp_is_proto_of(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let v = arg_at(iso, args, 0);
    if !value.js_is_handle(v, value.TAG_OBJ) || !value.js_is_handle(this_val, value.TAG_OBJ) { return value.js_bool(false) }
    let cur = isolate.obj_proto(iso, v);
    let d = 0;
    while value.js_is_handle(cur, value.TAG_OBJ) && d < 256 {
        if cur == this_val { return value.js_bool(true) }
        cur = isolate.obj_proto(iso, cur);
        d++;
    }
    value.js_bool(false)
}

def objp_prop_is_enum(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let key = ops.op_key(iso, arg_at(iso, args, 0));
    if value.js_is_handle(this_val, value.TAG_PROMISE) {
        let exp = isolate.prom_expando(iso, this_val, false);
        if exp == 0 { return value.js_bool(false) }
        let a = isolate.obj_get_own_attrs(iso, exp, key);
        return value.js_bool(a >= 0 && (a & 2) != 0)
    }
    if !value.js_is_handle(this_val, value.TAG_OBJ) { return value.js_bool(false) }
    let a = isolate.obj_get_own_attrs(iso, this_val, key);
    value.js_bool(a >= 0 && (a & 2) != 0)
}

def objp_to_locale(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    objp_to_string(iso, this_val, args)
}

// --- Array methods (pure; callback methods are dispatched in vm.y) ---
def require_array(iso: isolate.Isolate, v: long) noalloc -> long {
    if value.js_is_handle(v, value.TAG_ARR) { return v }
    raise_builtin(iso, 1, "Array method called on non-array");
    0
}

def array_join_impl(iso: isolate.Isolate, arr: long, sep: long) noalloc -> long {
    let n = isolate.arr_len(iso, arr);
    let out = sval(iso, "");
    for i in 0..n {
        if i > 0 {
            let t = isolate.str_concat(iso, out, sep);
            let _ = isolate.release_str(iso, out);
            out = t;
        }
        let v = isolate.arr_get(iso, arr, i);
        if value.js_is_undef(v) || value.js_is_null(v) { continue; }
        let s = ops.to_string(iso, v);
        let t2 = isolate.str_concat(iso, out, s);
        let _ = isolate.release_str(iso, out);
        let _ = isolate.release_str(iso, s);
        out = t2;
    }
    out
}

def array_join_default(iso: isolate.Isolate, arr: long) noalloc -> long {
    array_join_impl(iso, arr, sval(iso, ","))
}

def arr_push_impl(iso: isolate.Isolate, arr: long, args: long) noalloc -> long {
    let n = isolate.arr_len(iso, args);
    for i in 0..n {
        if isolate.arr_push(iso, arr, isolate.arr_get(iso, args, i)) < 0 { raise_builtin(iso, 1, "Invalid array length"); return 0 }
    }
    value.js_from_int(isolate.arr_len(iso, arr))
}

def arr_pop_impl(iso: isolate.Isolate, arr: long) noalloc -> long {
    let n = isolate.arr_len(iso, arr);
    if n <= 0 { return value.js_undef() }
    let v = isolate.arr_get(iso, arr, n - 1);
    let _ = isolate.arr_set_len(iso, arr, n - 1);
    v
}

def arr_shift_impl(iso: isolate.Isolate, arr: long) noalloc -> long {
    let n = isolate.arr_len(iso, arr);
    if n <= 0 { return value.js_undef() }
    let v = isolate.arr_get(iso, arr, 0);
    for i in 1..n { let _ = isolate.arr_set(iso, arr, i - 1, isolate.arr_get(iso, arr, i)); }
    let _ = isolate.arr_set_len(iso, arr, n - 1);
    v
}

def arr_unshift_impl(iso: isolate.Isolate, arr: long, args: long) noalloc -> long {
    let ac = isolate.arr_len(iso, args);
    let n = isolate.arr_len(iso, arr);
    if ac > 0 {
        let _ = isolate.arr_set_len(iso, arr, n + ac);
        let i = n - 1;
        while i >= 0 {
            let _ = isolate.arr_set(iso, arr, i + ac, isolate.arr_get(iso, arr, i));
            i--;
        }
        for j in 0..ac { let _ = isolate.arr_set(iso, arr, j, isolate.arr_get(iso, args, j)); }
    }
    value.js_from_int(isolate.arr_len(iso, arr))
}

def norm_start_len(n: long, start: long, endv: long) noalloc -> long {
    // returns normalized start in low 32 bits, end in high 32 bits (non-negative)
    let s = start;
    if s < 0 { s = n + s; if s < 0 { s = 0; } }
    if s > n { s = n; }
    let e = endv;
    if e < 0 { e = n + e; if e < 0 { e = 0; } }
    if e > n { e = n; }
    return (s & 0xffffffff) | ((e & 0xffffffff) << 32)
}

def arr_slice_impl(iso: isolate.Isolate, arr: long, start: long, endv: long) noalloc -> long {
    let n = isolate.arr_len(iso, arr);
    let se = norm_start_len(n, start, endv);
    let s = se & 0xffffffff;
    let e = (se >> 32) & 0xffffffff;
    let out = isolate.alloc_arr(iso, 8);
    for i in s..e { let _ = isolate.arr_push(iso, out, isolate.arr_get(iso, arr, i)); }
    out
}

def arr_splice_impl(iso: isolate.Isolate, arr: long, args: long) noalloc -> long {
    let n = isolate.arr_len(iso, arr);
    let sc = isolate.arr_len(iso, args);
    let start = to_int_arg(iso, args, 0, 0);
    if start < 0 { start = n + start; if start < 0 { start = 0; } }
    if start > n { start = n; }
    let del = 0;
    if sc == 1 { del = n - start; }
    if sc >= 2 { del = to_int_arg(iso, args, 1, 0); }
    if del < 0 { del = 0; }
    if del > n - start { del = n - start; }
    let ins = sc > 2 ? sc - 2 : 0;
    let snap = isolate.alloc_arr(iso, n);
    for i in 0..n { let _ = isolate.arr_push(iso, snap, isolate.arr_get(iso, arr, i)); }
    let removed = isolate.alloc_arr(iso, 8);
    for i in start..(start + del) { let _ = isolate.arr_push(iso, removed, isolate.arr_get(iso, snap, i)); }
    let out_len = n - del + ins;
    let tmp = isolate.alloc_arr(iso, out_len < 8 ? 8 : out_len);
    for i in 0..start { let _ = isolate.arr_push(iso, tmp, isolate.arr_get(iso, snap, i)); }
    for j in 0..ins { let _ = isolate.arr_push(iso, tmp, isolate.arr_get(iso, args, 2 + j)); }
    let tail = start + del;
    while tail < n { let _ = isolate.arr_push(iso, tmp, isolate.arr_get(iso, snap, tail)); tail++; }
    let _ = isolate.arr_set_len(iso, arr, out_len);
    for i in 0..out_len { let _ = isolate.arr_set(iso, arr, i, isolate.arr_get(iso, tmp, i)); }
    let _ = isolate.release_arr(iso, snap);
    let _ = isolate.release_arr(iso, tmp);
    removed
}

def arr_concat_is_spreadable(iso: isolate.Isolate, v: long) noalloc -> bool {
    let skey = ops.op_key(iso, isolate.intr_get(iso, isolate.INTR_SYMBOL_IS_CONCAT_SPREADABLE));
    if value.js_is_handle(v, value.TAG_ARR) {
        let opt = isolate.obj_get_prop(iso, v, skey);
        if !value.js_is_undef(opt) { return ops.to_boolean(iso, opt) }
        if is_arguments_array(iso, v) { return false }
        return true
    }
    if value.js_is_handle(v, value.TAG_OBJ) {
        let opt = isolate.obj_get_prop(iso, v, skey);
        if !value.js_is_undef(opt) { return ops.to_boolean(iso, opt) }
    }
    false
}
def arr_concat_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let out = isolate.alloc_arr(iso, 8);
    let all = isolate.alloc_arr(iso, 8);
    let _ = isolate.arr_push(iso, all, this_val);
    let ac = isolate.arr_len(iso, args);
    for i in 0..ac { let _ = isolate.arr_push(iso, all, isolate.arr_get(iso, args, i)); }
    let an = isolate.arr_len(iso, all);
    for i in 0..an {
        let v = isolate.arr_get(iso, all, i);
        if arr_concat_is_spreadable(iso, v) {
            if value.js_is_handle(v, value.TAG_ARR) {
                let n = isolate.arr_len(iso, v);
                for j in 0..n { let _ = isolate.arr_push(iso, out, isolate.arr_get(iso, v, j)); }
            } else {
                let lv = isolate.obj_get_prop(iso, v, isolate.intern_atom_str(iso, "length"));
                let n = 0;
                if value.js_is_number(lv) { let f = value.js_to_f64(lv); if math.is_finite(f) && f > 0.0 { n = math.trunc(f) as long; } }
                for j in 0..n {
                    let k = ops.format_number_to_slab(iso, value.js_from_int(j));
                    let key = isolate.key_from_string_handle(iso, k);
                    let _ = isolate.release_str(iso, k);
                    let _ = isolate.arr_push(iso, out, isolate.obj_get_prop(iso, v, key));
                }
            }
        } else { let _ = isolate.arr_push(iso, out, v); }
    }
    let _ = isolate.release_arr(iso, all);
    out
}

def arr_index_of_impl(iso: isolate.Isolate, arr: long, args: long, backward: bool, same_zero: bool) noalloc -> long {
    let n = isolate.arr_len(iso, arr);
    let needle = arg_at(iso, args, 0);
    if backward {
        let from = n - 1;
        let fv = arg_at(iso, args, 1);
        if !value.js_is_undef(fv) { from = to_int_arg(iso, args, 1, n - 1); if from < 0 { from = n + from; } }
        if from > n - 1 { from = n - 1; }
        let i = from;
        while i >= 0 {
            let v = isolate.arr_get(iso, arr, i);
            let eq = ops.strict_eq(iso, v, needle);
            if same_zero && !eq && value.js_is_nan(v) && value.js_is_nan(needle) { eq = true; }
            if eq { return value.js_from_int(i) }
            i--;
        }
    } else {
        let from = 0;
        let fv = arg_at(iso, args, 1);
        if !value.js_is_undef(fv) { from = to_int_arg(iso, args, 1, 0); if from < 0 { from = n + from; if from < 0 { from = 0; } } }
        let i = from;
        while i < n {
            let v = isolate.arr_get(iso, arr, i);
            let eq = ops.strict_eq(iso, v, needle);
            if same_zero && !eq && value.js_is_nan(v) && value.js_is_nan(needle) { eq = true; }
            if eq { return value.js_from_int(i) }
            i++;
        }
    }
    value.js_bool(backward ? true : false) // unreachable placeholder; caller uses return kind
}

def arr_index_of_pos(iso: isolate.Isolate, arr: long, args: long, backward: bool) noalloc -> long {
    let n = isolate.arr_len(iso, arr);
    let needle = arg_at(iso, args, 0);
    if backward {
        let from = n - 1;
        let fv = arg_at(iso, args, 1);
        if !value.js_is_undef(fv) { from = to_int_arg(iso, args, 1, n - 1); if from < 0 { from = n + from; } }
        if from > n - 1 { from = n - 1; }
        let i = from;
        while i >= 0 {
            if ops.strict_eq(iso, isolate.arr_get(iso, arr, i), needle) { return value.js_from_int(i) }
            i--;
        }
        return value.js_from_int(-1)
    }
    let from = 0;
    let fv = arg_at(iso, args, 1);
    if !value.js_is_undef(fv) { from = to_int_arg(iso, args, 1, 0); if from < 0 { from = n + from; if from < 0 { from = 0; } } }
    let i = from;
    while i < n {
        if ops.strict_eq(iso, isolate.arr_get(iso, arr, i), needle) { return value.js_from_int(i) }
        i++;
    }
    value.js_int(-1)
}

def arr_includes_impl(iso: isolate.Isolate, arr: long, args: long) noalloc -> long {
    let n = isolate.arr_len(iso, arr);
    let needle = arg_at(iso, args, 0);
    let from = 0;
    let fv = arg_at(iso, args, 1);
    if !value.js_is_undef(fv) { from = to_int_arg(iso, args, 1, 0); if from < 0 { from = n + from; if from < 0 { from = 0; } } }
    let i = from;
    while i < n {
        let v = isolate.arr_get(iso, arr, i);
        if ops.strict_eq(iso, v, needle) { return value.js_bool(true) }
        if value.js_is_nan(v) && value.js_is_nan(needle) { return value.js_bool(true) }
        i++;
    }
    value.js_bool(false)
}

def arr_at_impl(iso: isolate.Isolate, arr: long, args: long) noalloc -> long {
    let n = isolate.arr_len(iso, arr);
    let i = to_int_arg(iso, args, 0, 0);
    if i < 0 { i = n + i; }
    if i < 0 || i >= n { return value.js_undef() }
    isolate.arr_get(iso, arr, i)
}

def arr_reverse_impl(iso: isolate.Isolate, arr: long) noalloc -> long {
    let n = isolate.arr_len(iso, arr);
    let i = 0;
    let j = n - 1;
    while i < j {
        let a = isolate.arr_get(iso, arr, i);
        let b = isolate.arr_get(iso, arr, j);
        let _ = isolate.arr_set(iso, arr, i, b);
        let _ = isolate.arr_set(iso, arr, j, a);
        i++; j--;
    }
    arr
}

def arr_fill_impl(iso: isolate.Isolate, arr: long, args: long) noalloc -> long {
    let n = isolate.arr_len(iso, arr);
    let val = arg_at(iso, args, 0);
    let start = to_int_arg(iso, args, 1, 0);
    let end = n;
    let ev = arg_at(iso, args, 2);
    if !value.js_is_undef(ev) { end = to_int_arg(iso, args, 2, n); }
    if start < 0 { start = n + start; if start < 0 { start = 0; } }
    if end < 0 { end = n + end; if end < 0 { end = 0; } }
    if start > n { start = n; }
    if end > n { end = n; }
    for i in start..end { let _ = isolate.arr_set(iso, arr, i, val); }
    arr
}

def arr_copy_within_impl(iso: isolate.Isolate, arr: long, args: long) noalloc -> long {
    let n = isolate.arr_len(iso, arr);
    let target = to_int_arg(iso, args, 0, 0);
    let start = to_int_arg(iso, args, 1, 0);
    let end = n;
    let ev = arg_at(iso, args, 2);
    if !value.js_is_undef(ev) { end = to_int_arg(iso, args, 2, n); }
    if target < 0 { target = n + target; if target < 0 { target = 0; } }
    if start < 0 { start = n + start; if start < 0 { start = 0; } }
    if end < 0 { end = n + end; if end < 0 { end = 0; } }
    if start > n { start = n; }
    if end > n { end = n; }
    if target > n { target = n; }
    let count = end - start;
    if target + count > n { count = n - target; }
    if count <= 0 { return arr }
    let tmp = isolate.alloc_arr(iso, count);
    for i in 0..count { let _ = isolate.arr_push(iso, tmp, isolate.arr_get(iso, arr, start + i)); }
    for i in 0..count { let _ = isolate.arr_set(iso, arr, target + i, isolate.arr_get(iso, tmp, i)); }
    let _ = isolate.release_arr(iso, tmp);
    arr
}

def arr_flat_impl(iso: isolate.Isolate, arr: long, depth: long, out: long) noalloc -> void {
    let n = isolate.arr_len(iso, arr);
    for i in 0..n {
        let v = isolate.arr_get(iso, arr, i);
        if depth > 0 && value.js_is_handle(v, value.TAG_ARR) {
            arr_flat_impl(iso, v, depth - 1, out);
        } else if !value.js_is_undef(v) {
            let _ = isolate.arr_push(iso, out, v);
        }
    }
}

def arr_flat_top(iso: isolate.Isolate, arr: long, args: long) noalloc -> long {
    let depth = 1;
    let dv = arg_at(iso, args, 0);
    if !value.js_is_undef(dv) {
        if value.js_is_inf(dv) { depth = 100; }
        else { depth = to_int_arg(iso, args, 0, 0); }
    }
    let out = isolate.alloc_arr(iso, 8);
    arr_flat_impl(iso, arr, depth, out);
    out
}

let SORT_TMP: [long; 1024] = [0; 1024];

def default_cmp(iso: isolate.Isolate, a: long, b: long) noalloc -> long {
    let au = value.js_is_undef(a);
    let bu = value.js_is_undef(b);
    if au && bu { return 0 }
    if au { return 1 }
    if bu { return -1 }
    let astr = value.js_is_handle(a, value.TAG_STR);
    let bstr = value.js_is_handle(b, value.TAG_STR);
    let sa = astr ? a : ops.to_string(iso, a);
    let sb = bstr ? b : ops.to_string(iso, b);
    let r = ops.string_cmp(iso, sa, sb);
    if !astr && sa != 0 { let _ = isolate.release_str(iso, sa); }
    if !bstr && sb != 0 { let _ = isolate.release_str(iso, sb); }
    r
}

def arr_sort_default(iso: isolate.Isolate, arr: long) noalloc -> long {
    let n = isolate.arr_len(iso, arr);
    if n <= 1 { return arr }
    let vals = isolate.alloc_arr(iso, n);
    let tmp = isolate.alloc_arr(iso, n);
    for i in 0..n {
        let _ = isolate.arr_push(iso, vals, isolate.arr_get(iso, arr, i));
        let _ = isolate.arr_push(iso, tmp, value.js_undef());
    }
    let width = 1;
    while width < n {
        let l = 0;
        while l < n {
            let mid = l + width; if mid > n { mid = n; }
            let right = l + width * 2; if right > n { right = n; }
            let i = l; let j = mid; let k = l;
            while k < right {
                let take_left = false;
                if i < mid && j < right {
                    if default_cmp(iso, isolate.arr_get(iso, vals, i), isolate.arr_get(iso, vals, j)) <= 0 { take_left = true; }
                } else if i < mid { take_left = true; }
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
            while c < right { let _ = isolate.arr_set(iso, vals, c, isolate.arr_get(iso, tmp, c)); c++; }
            l = right;
        }
        width = width * 2;
    }
    for i in 0..n { let _ = isolate.arr_set(iso, arr, i, isolate.arr_get(iso, vals, i)); }
    let _ = isolate.release_arr(iso, vals);
    let _ = isolate.release_arr(iso, tmp);
    arr
}

def arr_to_string_impl(iso: isolate.Isolate, arr: long) noalloc -> long {
    array_join_default(iso, arr)
}

def arr_with_impl(iso: isolate.Isolate, arr: long, args: long) noalloc -> long {
    let n = isolate.arr_len(iso, arr);
    let out = isolate.alloc_arr(iso, 8);
    let idx = to_int_arg(iso, args, 0, 0);
    if idx < 0 { idx = n + idx; }
    if idx < 0 || idx >= n { raise_builtin(iso, 2, "Invalid index"); return 0 }
    for i in 0..n {
        if i == idx { let _ = isolate.arr_push(iso, out, value.js_undef()); }
        else { let _ = isolate.arr_push(iso, out, isolate.arr_get(iso, arr, i)); }
    }
    let _ = isolate.arr_set(iso, out, idx, arg_at(iso, args, 1));
    out
}

def arr_static_from(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let src = arg_at(iso, args, 0);
    let out = isolate.alloc_arr(iso, 8);
    if value.js_is_handle(src, value.TAG_ARR) {
        let n = isolate.arr_len(iso, src);
        for i in 0..n { let _ = isolate.arr_push(iso, out, isolate.arr_get(iso, src, i)); }
        return out
    }
    if value.js_is_handle(src, value.TAG_STR) {
        let n = isolate.str_u16_len(iso, src);
        for i in 0..n {
            let cu = isolate.str_char_code_at(iso, src, i);
            let ch = scalar_char_string(iso, cu);
            let _ = isolate.arr_push(iso, out, ch);
        }
        return out
    }
    // array-like
    let len_key = isolate.intern_atom_str(iso, "length");
    let lv = value.js_is_handle(src, value.TAG_OBJ) ? isolate.obj_get_prop(iso, src, len_key) : value.js_undef();
    if value.js_is_number(lv) {
        let n = value.js_as_int(value.js_from_int((value.js_to_f64(lv)) as long));
        for i in 0..n {
            let k = ops.format_number_to_slab(iso, value.js_from_int(i));
            let key = isolate.key_from_string_handle(iso, k);
            let _ = isolate.release_str(iso, k);
            let _ = isolate.arr_push(iso, out, get_prop_key_value(iso, src, isolate.key_to_value(iso, key)));
        }
    }
    out
}

// --- String methods ---
def require_string(iso: isolate.Isolate, v: long) noalloc -> long {
    let u = unbox_obj_prim(iso, v);
    if value.js_is_handle(u, value.TAG_STR) { return u }
    if value.js_is_null(v) || value.js_is_undef(v) { raise_builtin(iso, 1, "String.prototype method called on null or undefined"); return 0 }
    ops.to_string(iso, u)
}

def u16_to_byte_off(iso: isolate.Isolate, sh: long, u16_idx: long) noalloc -> long {
    let n = isolate.str_byte_len(iso, sh);
    if u16_idx <= 0 { return 0 }
    let da = isolate.str_data_addr(iso, sh);
    let i = 0;
    let units = 0;
    while i < n && units < u16_idx {
        let b = isolate.rd8(da + i);
        if b < 0x80 { i++; units++; }
        else if b < 0xe0 { i += 2; units++; }
        else if b < 0xf0 { i += 3; units++; }
        else { i += 4; units += 2; }
    }
    if i > n { n } else { i }
}

def byte_to_u16(iso: isolate.Isolate, sh: long, byte_off: long) noalloc -> long {
    let n = isolate.str_byte_len(iso, sh);
    if byte_off <= 0 { return 0 }
    if byte_off > n { byte_off = n; }
    let da = isolate.str_data_addr(iso, sh);
    let i = 0;
    let units = 0;
    while i < byte_off {
        let b = isolate.rd8(da + i);
        if b < 0x80 { i++; units++; }
        else if b < 0xe0 { i += 2; units++; }
        else if b < 0xf0 { i += 3; units++; }
        else { i += 4; units += 2; }
    }
    units
}

def str_slice_u16(iso: isolate.Isolate, sh: long, start: long, endv: long) noalloc -> long {
    let len = isolate.str_u16_len(iso, sh);
    let s = start;
    if s < 0 { s = len + s; if s < 0 { s = 0; } }
    if s > len { s = len; }
    let e = endv;
    if e < 0 { e = len + e; if e < 0 { e = 0; } }
    if e > len { e = len; }
    if e < s { e = s; }
    let bo = u16_to_byte_off(iso, sh, s);
    let be = u16_to_byte_off(iso, sh, e);
    let da = isolate.str_data_addr(iso, sh);
    let n = be - bo;
    if n <= 0 { return sval(iso, "") }
    isolate.alloc_str_raw(iso, da + bo, n, false)
}

def str_find_byte(iso: isolate.Isolate, hay: long, needle: long, from_byte: long) noalloc -> long {
    let hn = isolate.str_byte_len(iso, hay);
    let nn = isolate.str_byte_len(iso, needle);
    if nn == 0 { return from_byte <= hn ? from_byte : hn }
    if nn > hn { return -1 }
    let ha = isolate.str_data_addr(iso, hay);
    let na = isolate.str_data_addr(iso, needle);
    let i = from_byte;
    if i < 0 { i = 0; }
    while i + nn <= hn {
        let ok = true;
        for j in 0..nn { if isolate.rd8(ha + i + j) != isolate.rd8(na + j) { ok = false; break; } }
        if ok { return i }
        i++;
    }
    return -1
}

def str_find_u16(iso: isolate.Isolate, hay: long, needle: long, from_u16: long) noalloc -> long {
    let hn = isolate.str_u16_len(iso, hay);
    if from_u16 < 0 { from_u16 = 0; }
    if from_u16 > hn { from_u16 = hn; }
    let fb = u16_to_byte_off(iso, hay, from_u16);
    let b = str_find_byte(iso, hay, needle, fb);
    if b < 0 { return -1 }
    byte_to_u16(iso, hay, b)
}

def str_index_of_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let sh = require_string(iso, this_val);
    let needle = ops.to_string(iso, arg_at(iso, args, 0));
    let from = to_int_arg(iso, args, 1, 0);
    let r = str_find_u16(iso, sh, needle, from);
    value.js_from_int(r)
}

def str_last_index_of_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let sh = require_string(iso, this_val);
    let needle = ops.to_string(iso, arg_at(iso, args, 0));
    let len = isolate.str_u16_len(iso, sh);
    let from = len - isolate.str_u16_len(iso, needle);
    let fv = arg_at(iso, args, 1);
    if !value.js_is_undef(fv) { from = to_int_arg(iso, args, 1, len); if from < 0 { from = 0; } if from > len - isolate.str_u16_len(iso, needle) { from = len - isolate.str_u16_len(iso, needle); } }
    let i = from;
    while i >= 0 {
        let p = str_find_u16(iso, sh, needle, i);
        if p == i { return value.js_from_int(i) }
        i--;
    }
    value.js_int(-1)
}

def str_slice_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let sh = require_string(iso, this_val);
    let len = isolate.str_u16_len(iso, sh);
    let s = to_int_arg(iso, args, 0, 0);
    let e = to_int_arg(iso, args, 1, len);
    str_slice_u16(iso, sh, s, e)
}

def char_at_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let sh = require_string(iso, this_val);
    let len = isolate.str_u16_len(iso, sh);
    let i = to_int_arg(iso, args, 0, 0);
    if i < 0 || i >= len { return sval(iso, "") }
    let cu = isolate.str_char_code_at(iso, sh, i);
    scalar_char_string(iso, cu)
}

def char_code_at_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let sh = require_string(iso, this_val);
    let i = to_int_arg(iso, args, 0, 0);
    let cu = isolate.str_char_code_at(iso, sh, i);
    if cu < 0 { return value.TAG_NAN }
    value.js_from_int(cu)
}

def str_at_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let sh = require_string(iso, this_val);
    let len = isolate.str_u16_len(iso, sh);
    let i = to_int_arg(iso, args, 0, 0);
    if i < 0 { i = len + i; }
    if i < 0 || i >= len { return value.js_undef() }
    scalar_char_string(iso, isolate.str_char_code_at(iso, sh, i))
}

def code_point_at_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let sh = require_string(iso, this_val);
    let len = isolate.str_u16_len(iso, sh);
    let i = to_int_arg(iso, args, 0, 0);
    if i < 0 || i >= len { return value.js_undef() }
    let cu = isolate.str_char_code_at(iso, sh, i);
    if cu >= 0xd800 && cu <= 0xdbff && i + 1 < len {
        let lo = isolate.str_char_code_at(iso, sh, i + 1);
        if lo >= 0xdc00 && lo <= 0xdfff {
            return value.js_from_int(0x10000 + ((cu - 0xd800) << 10) + (lo - 0xdc00))
        }
    }
    value.js_from_int(cu)
}

def str_includes_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let sh = require_string(iso, this_val);
    let needle = ops.to_string(iso, arg_at(iso, args, 0));
    let from = to_int_arg(iso, args, 1, 0);
    value.js_bool(str_find_u16(iso, sh, needle, from) >= 0)
}

def str_starts_with_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let sh = require_string(iso, this_val);
    let needle = ops.to_string(iso, arg_at(iso, args, 0));
    let pos = to_int_arg(iso, args, 1, 0);
    if pos < 0 { pos = 0; }
    value.js_bool(str_find_u16(iso, sh, needle, pos) == pos)
}

def str_ends_with_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let sh = require_string(iso, this_val);
    let needle = ops.to_string(iso, arg_at(iso, args, 0));
    let len = isolate.str_u16_len(iso, sh);
    let endp = len;
    let ev = arg_at(iso, args, 1);
    if !value.js_is_undef(ev) { endp = to_int_arg(iso, args, 1, len); if endp < 0 { endp = 0; } if endp > len { endp = len; } }
    let nl = isolate.str_u16_len(iso, needle);
    if nl > endp { return value.js_bool(false) }
    value.js_bool(str_find_u16(iso, sh, needle, endp - nl) == endp - nl)
}

def str_raw_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let tmpl = arg_at(iso, args, 0);
    let rawv = value.js_undef();
    if value.js_is_handle(tmpl, value.TAG_ARR) {
        let exp = isolate.arr_expando(iso, tmpl, false);
        if exp != 0 { rawv = isolate.obj_get_prop(iso, exp, isolate.intern_atom_str(iso, "raw")); }
    } else if value.js_is_handle(tmpl, value.TAG_OBJ) {
        rawv = isolate.obj_get_prop(iso, tmpl, isolate.intern_atom_str(iso, "raw"));
    }
    if value.js_is_undef(rawv) || value.js_is_null(rawv) { raise_builtin(iso, 1, "Cannot convert undefined or null to object"); return 0 }
    let len = 0;
    if value.js_is_handle(rawv, value.TAG_ARR) {
        len = isolate.arr_len(iso, rawv);
    } else if value.js_is_handle(rawv, value.TAG_OBJ) {
        let lv = isolate.obj_get_prop(iso, rawv, isolate.intern_atom_str(iso, "length"));
        len = value.js_as_int(ops.to_number(iso, lv));
    }
    if len < 0 { len = 0; }
    let nsub = isolate.arr_len(iso, args) - 1;
    let out = isolate.alloc_str_from_y(iso, "", false);
    for i in 0..len {
        let item = value.js_undef();
        if value.js_is_handle(rawv, value.TAG_ARR) {
            item = isolate.arr_get(iso, rawv, i);
        } else {
            let ks = ops.format_number_to_slab(iso, value.js_from_int(i));
            let key = isolate.key_from_string_handle(iso, ks);
            let _ = isolate.release_str(iso, ks);
            item = isolate.obj_get_prop(iso, rawv, key);
        }
        let seg = ops.to_string(iso, item);
        let t = isolate.str_concat(iso, out, seg);
        let _ = isolate.release_str(iso, out); let _ = isolate.release_str(iso, seg);
        out = t;
        if i + 1 < len && i < nsub {
            let sv = ops.to_string(iso, arg_at(iso, args, i + 1));
            let t2 = isolate.str_concat(iso, out, sv);
            let _ = isolate.release_str(iso, out); let _ = isolate.release_str(iso, sv);
            out = t2;
        }
    }
    out
}

def str_split_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let sh = require_string(iso, this_val);
    let sepv = arg_at(iso, args, 0);
    let limit_v = arg_at(iso, args, 1);
    let limit = 4294967295;
    if !value.js_is_undef(limit_v) { limit = to_int_arg(iso, args, 1, limit); }
    if regexp_class_check(iso, sepv) { return regexp_str_split(iso, sh, sepv, limit) }
    let out = isolate.alloc_arr(iso, 8);
    let len = isolate.str_u16_len(iso, sh);
    if limit == 0 { return out }
    if value.js_is_undef(sepv) {
        let _ = isolate.arr_push(iso, out, sh);
        return out
    }
    let sep = ops.to_string(iso, sepv);
    let slen = isolate.str_u16_len(iso, sep);
    if slen == 0 {
        for i in 0..len {
            if isolate.arr_len(iso, out) >= limit { break; }
            let _ = isolate.arr_push(iso, out, scalar_char_string(iso, isolate.str_char_code_at(iso, sh, i)));
        }
        return out
    }
    let pos = 0;
    while pos <= len {
        if isolate.arr_len(iso, out) >= limit { break; }
        let found = str_find_u16(iso, sh, sep, pos);
        if found < 0 {
            let rest = str_slice_u16(iso, sh, pos, len);
            let _ = isolate.arr_push(iso, out, rest);
            break
        }
        let piece = str_slice_u16(iso, sh, pos, found);
        let _ = isolate.arr_push(iso, out, piece);
        pos = found + slen;
    }
    out
}

def ascii_trim(iso: isolate.Isolate, sh: long, mode: long, to_upper: bool) noalloc -> long {
    let n = isolate.str_byte_len(iso, sh);
    let da = isolate.str_data_addr(iso, sh);
    let s = 0; let e = n;
    if mode == 0 || mode == 1 {
        while s < e && (isolate.rd8(da + s) == 32 || isolate.rd8(da + s) == 9 || isolate.rd8(da + s) == 10 || isolate.rd8(da + s) == 13 || isolate.rd8(da + s) == 11 || isolate.rd8(da + s) == 12) { s++; }
    }
    if mode == 0 || mode == 2 {
        while e > s && (isolate.rd8(da + e - 1) == 32 || isolate.rd8(da + e - 1) == 9 || isolate.rd8(da + e - 1) == 10 || isolate.rd8(da + e - 1) == 13 || isolate.rd8(da + e - 1) == 11 || isolate.rd8(da + e - 1) == 12) { e--; }
    }
    SBUF_LEN = 0;
    for i in s..e {
        let c = isolate.rd8(da + i);
        if to_upper && c >= 97 && c <= 122 { c = c - 32; }
        if SBUF_LEN < 4096 { SBUF[SBUF_LEN] = c as byte; SBUF_LEN++; }
    }
    isolate.alloc_str_raw(iso, ptr_addr(&SBUF[0]), SBUF_LEN, false)
}

def str_case_impl(iso: isolate.Isolate, this_val: long, upper: bool) noalloc -> long {
    let sh = require_string(iso, this_val);
    let n = isolate.str_byte_len(iso, sh);
    let da = isolate.str_data_addr(iso, sh);
    SBUF_LEN = 0;
    for i in 0..n {
        let c = isolate.rd8(da + i);
        if upper && c >= 97 && c <= 122 { c = c - 32; }
        else if !upper && c >= 65 && c <= 90 { c = c + 32; }
        if SBUF_LEN < 4096 { SBUF[SBUF_LEN] = c as byte; SBUF_LEN++; }
    }
    isolate.alloc_str_raw(iso, ptr_addr(&SBUF[0]), SBUF_LEN, false)
}

def str_repeat_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let sh = require_string(iso, this_val);
    let cnt = to_int_arg(iso, args, 0, 0);
    if cnt < 0 { raise_builtin(iso, 2, "Invalid count value"); return 0 }
    let out = sval(iso, "");
    for i in 0..cnt {
        let t = isolate.str_concat(iso, out, sh);
        let _ = isolate.release_str(iso, out);
        out = t;
    }
    out
}

def str_pad_impl(iso: isolate.Isolate, this_val: long, args: long, start_pad: bool) noalloc -> long {
    let sh = require_string(iso, this_val);
    let target = to_int_arg(iso, args, 0, 0);
    let len = isolate.str_u16_len(iso, sh);
    if target <= len { return sh }
    let fill = sval(iso, " ");
    let fv = arg_at(iso, args, 1);
    if !value.js_is_undef(fv) { fill = ops.to_string(iso, fv); }
    let flen = isolate.str_u16_len(iso, fill);
    if flen <= 0 { return sh }
    let need = target - len;
    let pad = sval(iso, "");
    while isolate.str_u16_len(iso, pad) < need {
        let space = need - isolate.str_u16_len(iso, pad);
        if flen <= space {
            let t = isolate.str_concat(iso, pad, fill);
            let _ = isolate.release_str(iso, pad);
            pad = t;
        } else {
            let part = str_slice_u16(iso, fill, 0, space);
            let t = isolate.str_concat(iso, pad, part);
            let _ = isolate.release_str(iso, pad);
            let _ = isolate.release_str(iso, part);
            pad = t;
            break
        }
    }
    let res = start_pad ? isolate.str_concat(iso, pad, sh) : isolate.str_concat(iso, sh, pad);
    let _ = isolate.release_str(iso, pad);
    res
}

def string_replace_expand(iso: isolate.Isolate, repl: long, sh: long, mpos: long, mlen: long, total: long) noalloc -> long {
    let rl = isolate.str_u16_len(iso, repl);
    let out = isolate.alloc_str_from_y(iso, "", false);
    let i = 0;
    while i < rl {
        let c = isolate.str_char_code_at(iso, repl, i);
        if c == 36 && i + 1 < rl {
            let n = isolate.str_char_code_at(iso, repl, i + 1);
            let handled = true;
            let piece = 0;
            if n == 36 { piece = sval(iso, "$"); }
            else if n == 38 { piece = str_slice_u16(iso, sh, mpos, mpos + mlen); }
            else if n == 96 { piece = str_slice_u16(iso, sh, 0, mpos); }
            else if n == 39 { piece = str_slice_u16(iso, sh, mpos + mlen, total); }
            else { handled = false; }
            if handled {
                let t = isolate.str_concat(iso, out, piece);
                let _ = isolate.release_str(iso, out);
                if piece != 0 && piece != sh { let _ = isolate.release_str(iso, piece); }
                out = t;
                i += 2;
                continue
            }
        }
        let ch = str_slice_u16(iso, repl, i, i + 1);
        let t = isolate.str_concat(iso, out, ch);
        let _ = isolate.release_str(iso, out);
        let _ = isolate.release_str(iso, ch);
        out = t;
        i++;
    }
    out
}

def str_replace_impl(iso: isolate.Isolate, this_val: long, args: long, replace_all: bool) noalloc -> long {
    let sh = require_string(iso, this_val);
    if regexp_class_check(iso, arg_at(iso, args, 0)) { return regexp_replace_impl(iso, this_val, args, replace_all) }
    let search = ops.to_string(iso, arg_at(iso, args, 0));
    let repl_v = arg_at(iso, args, 1);
    let repl = ops.to_string(iso, repl_v);
    let slen = isolate.str_u16_len(iso, search);
    let out = sval(iso, "");
    let pos = 0;
    let len = isolate.str_u16_len(iso, sh);
    if slen == 0 {
        let exp = string_replace_expand(iso, repl, sh, 0, 0, len);
        let tail = str_slice_u16(iso, sh, 0, len);
        let t = isolate.str_concat(iso, exp, tail);
        let _ = isolate.release_str(iso, exp);
        let _ = isolate.release_str(iso, tail);
        return t
    }
    let done = false;
    while !done {
        let found = str_find_u16(iso, sh, search, pos);
        if found < 0 { break; }
        let before = str_slice_u16(iso, sh, pos, found);
        let t = isolate.str_concat(iso, out, before);
        let _ = isolate.release_str(iso, out); let _ = isolate.release_str(iso, before);
        let exp = string_replace_expand(iso, repl, sh, found, slen, len);
        let t2 = isolate.str_concat(iso, t, exp);
        let _ = isolate.release_str(iso, t);
        let _ = isolate.release_str(iso, exp);
        out = t2;
        pos = found + slen;
        if !replace_all { done = true; }
    }
    if pos <= len {
        let tail = str_slice_u16(iso, sh, pos, len);
        let t = isolate.str_concat(iso, out, tail);
        let _ = isolate.release_str(iso, out);
        let _ = isolate.release_str(iso, tail);
        out = t;
    }
    out
}

def str_concat_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let sh = require_string(iso, this_val);
    let out = sh;
    let ac = isolate.arr_len(iso, args);
    for i in 0..ac {
        let s = ops.to_string(iso, isolate.arr_get(iso, args, i));
        let t = isolate.str_concat(iso, out, s);
        if out != sh { let _ = isolate.release_str(iso, out); }
        out = t;
    }
    out
}

def str_from_char_code_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    SBUF_LEN = 0;
    let ac = isolate.arr_len(iso, args);
    // accumulate UTF-16 code units into SBUF as UTF-8; surrogate pairs combined.
    let i = 0;
    while i < ac {
        let cu = to_int_arg(iso, args, i, 0) & 0xffff;
        if cu >= 0xd800 && cu <= 0xdbff && i + 1 < ac {
            let lo = to_int_arg(iso, args, i + 1, 0) & 0xffff;
            if lo >= 0xdc00 && lo <= 0xdfff {
                let cp = 0x10000 + ((cu - 0xd800) << 10) + (lo - 0xdc00);
                sbuf_put_utf8_pub(cp);
                i += 2;
                continue
            }
        }
        sbuf_put_utf8_pub(cu);
        i++;
    }
    isolate.alloc_str_raw(iso, ptr_addr(&SBUF[0]), SBUF_LEN, false)
}

def sbuf_put_utf8_pub(cp: long) noalloc -> void {
    if SBUF_LEN + 4 > 4096 { return; }
    if cp < 0x80 { SBUF[SBUF_LEN] = cp as byte; SBUF_LEN++; }
    else if cp < 0x800 {
        SBUF[SBUF_LEN] = (0xc0 | (cp >> 6)) as byte;
        SBUF[SBUF_LEN + 1] = (0x80 | (cp & 0x3f)) as byte;
        SBUF_LEN += 2;
    } else if cp < 0x10000 {
        SBUF[SBUF_LEN] = (0xe0 | (cp >> 12)) as byte;
        SBUF[SBUF_LEN + 1] = (0x80 | ((cp >> 6) & 0x3f)) as byte;
        SBUF[SBUF_LEN + 2] = (0x80 | (cp & 0x3f)) as byte;
        SBUF_LEN += 3;
    } else {
        SBUF[SBUF_LEN] = (0xf0 | (cp >> 18)) as byte;
        SBUF[SBUF_LEN + 1] = (0x80 | ((cp >> 12) & 0x3f)) as byte;
        SBUF[SBUF_LEN + 2] = (0x80 | ((cp >> 6) & 0x3f)) as byte;
        SBUF[SBUF_LEN + 3] = (0x80 | (cp & 0x3f)) as byte;
        SBUF_LEN += 4;
    }
}

def str_from_code_point_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    SBUF_LEN = 0;
    let ac = isolate.arr_len(iso, args);
    for i in 0..ac {
        let cp = to_int_arg(iso, args, i, 0);
        if cp < 0 || cp > 0x10ffff { raise_builtin(iso, 2, "Invalid code point"); return 0 }
        sbuf_put_utf8_pub(cp);
    }
    isolate.alloc_str_raw(iso, ptr_addr(&SBUF[0]), SBUF_LEN, false)
}

// --- Number / Boolean ---
def this_number(iso: isolate.Isolate, v: long) noalloc -> long {
    let u = unbox_obj_prim(iso, v);
    if value.js_is_number(u) { return u }
    raise_builtin(iso, 1, "Number.prototype method called on non-number");
    0
}

def number_to_string_radix(iso: isolate.Isolate, n: long, radix: long) noalloc -> long {
    if radix == 10 { return ops.format_number_to_slab(iso, n) }
    if radix < 2 || radix > 36 { raise_builtin(iso, 2, "toString() radix argument must be between 2 and 36"); return 0 }
    let f = value.js_to_f64(n);
    if value.js_is_nan(n) { return sval(iso, "NaN") }
    if !math.is_finite(f) { return sval(iso, f < 0.0 ? "-Infinity" : "Infinity") }
    let neg = f < 0.0;
    if neg { f = 0.0 - f; }
    let ip = math.floor(f);
    let base = radix;
    let digits = "0123456789abcdefghijklmnopqrstuvwxyz";
    SBUF_LEN = 0;
    if neg && SBUF_LEN < 4096 { SBUF[SBUF_LEN] = 45 as byte; SBUF_LEN++; }
    if ip == 0.0 {
        if SBUF_LEN < 4096 { SBUF[SBUF_LEN] = 48 as byte; SBUF_LEN++; }
    } else {
        let dc = 0;
        let x = ip as long;
        while x > 0 && dc < 64 {
            let d = x % base;
            NBUF[dc] = digits[d] as byte;
            dc++;
            x = x / base;
        }
        let i = dc - 1;
        while i >= 0 && SBUF_LEN < 4096 {
            SBUF[SBUF_LEN] = NBUF[i];
            SBUF_LEN++;
            i--;
        }
    }
    let frac = f - ip;
    if frac > 0.0 && SBUF_LEN < 4090 {
        SBUF[SBUF_LEN] = 46 as byte; SBUF_LEN++;
        let k = 0;
        while k < 20 && frac > 0.0 {
            frac = frac * (base as float);
            let d = math.floor(frac) as long;
            if d < 0 { d = 0; }
            if d >= base { d = base - 1; }
            SBUF[SBUF_LEN] = digits[d] as byte; SBUF_LEN++;
            frac = frac - (d as float);
            k++;
        }
    }
    isolate.alloc_str_raw(iso, ptr_addr(&SBUF[0]), SBUF_LEN, false)
}

def num_proto_to_string(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let n = this_number(iso, this_val);
    let rad = 10;
    let rv = arg_at(iso, args, 0);
    if !value.js_is_undef(rv) { rad = to_int_arg(iso, args, 0, 10); }
    number_to_string_radix(iso, n, rad)
}

def num_proto_to_fixed(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let n = this_number(iso, this_val);
    let f = value.js_to_f64(n);
    let digits = to_int_arg(iso, args, 0, 0);
    if digits < 0 || digits > 100 { raise_builtin(iso, 2, "toFixed() digits argument must be between 0 and 100"); return 0 }
    if math.is_nan(f) || !math.is_finite(f) || math.abs(f) >= 1e21 { return ops.format_number_to_slab(iso, n) }
    let neg = f < 0.0 || value.js_is_neg_zero(n);
    if neg { f = 0.0 - f; }
    let scale = math.pow(10.0, digits as float);
    let scaled = math.floor(f * scale + 0.5);
    let intpart = math.floor(scaled / scale) as long;
    let frac = (scaled - (intpart as float) * scale) as long;
    SBUF_LEN = 0;
    if neg { SBUF[SBUF_LEN] = 45 as byte; SBUF_LEN++; }
    // append intpart decimal
    if intpart == 0 { SBUF[SBUF_LEN] = 48 as byte; SBUF_LEN++; }
    else {
        let nlen = 0;
        let x = intpart;
        while x > 0 && nlen < 128 { NBUF[nlen] = (48 + (x % 10)) as byte; x = x / 10; nlen++; }
        let i = nlen - 1;
        while i >= 0 { SBUF[SBUF_LEN] = NBUF[i]; SBUF_LEN++; i--; }
    }
    if digits > 0 {
        SBUF[SBUF_LEN] = 46 as byte; SBUF_LEN++;
        for i in 0..digits { FBUF[i] = 48 as byte; }
        let fx = frac;
        let i = digits - 1;
        while i >= 0 { FBUF[i] = (48 + (fx % 10)) as byte; fx = fx / 10; i--; }
        for i in 0..digits { SBUF[SBUF_LEN] = FBUF[i]; SBUF_LEN++; }
    }
    isolate.alloc_str_raw(iso, ptr_addr(&SBUF[0]), SBUF_LEN, false)
}

def num_proto_to_precision(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let n = this_number(iso, this_val);
    let pv = arg_at(iso, args, 0);
    if value.js_is_undef(pv) { return ops.format_number_to_slab(iso, n) }
    let p = to_int_arg(iso, args, 0, 1);
    if p < 1 || p > 100 { raise_builtin(iso, 2, "toPrecision() argument must be between 1 and 100"); return 0 }
    let f = value.js_to_f64(n);
    if math.is_nan(f) || !math.is_finite(f) || f == 0.0 { return ops.format_number_to_slab(iso, n) }
    let neg = f < 0.0;
    if neg { f = 0.0 - f; }
    let e = math.floor(math.log10(f)) as long;
    let scale = math.pow(10.0, (p - 1 - e) as float);
    let rounded = math.floor(f * scale + 0.5);
    // This produces the significant digits without the decimal scaling; scale back.
    let scaled = value.js_to_f64(value.js_number(rounded));
    let val = scaled / scale;
    if neg { val = 0.0 - val; }
    ops.format_number_to_slab(iso, value.js_number(val))
}

def num_proto_to_exponential(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let n = this_number(iso, this_val);
    let f = value.js_to_f64(n);
    if math.is_nan(f) || !math.is_finite(f) { return ops.format_number_to_slab(iso, n) }
    let digits = to_int_arg(iso, args, 0, -1);
    if digits < 0 {
        // shortest scientific
        // naive: use format string if exponent already; fallback
        let e = f == 0.0 ? 0 : math.floor(math.log10(math.abs(f))) as long;
        let mant = f / math.pow(10.0, e as float);
        let ms = ops.format_number_to_slab(iso, value.js_number(mant));
        let pre = sval(iso, "e");
        let ex = ops.format_number_to_slab(iso, value.js_from_int(e));
        let plus = e >= 0 ? sval(iso, "+") : sval(iso, "");
        let t = isolate.str_concat(iso, ms, pre);
        let t2 = isolate.str_concat(iso, t, plus);
        let t3 = isolate.str_concat(iso, t2, ex);
        return t3
    }
    let e = f == 0.0 ? 0 : math.floor(math.log10(math.abs(f))) as long;
    let mant = f / math.pow(10.0, e as float);
    let dargs = isolate.alloc_arr(iso, 2);
    let _ = isolate.arr_push(iso, dargs, value.js_from_int(digits));
    let m = num_proto_to_fixed(iso, value.js_number(mant), dargs);
    let _ = isolate.release_arr(iso, dargs);
    let pre = sval(iso, "e");
    let ex = ops.format_number_to_slab(iso, value.js_from_int(e));
    let plus = e >= 0 ? sval(iso, "+") : sval(iso, "");
    let t = isolate.str_concat(iso, m, pre);
    let t2 = isolate.str_concat(iso, t, plus);
    isolate.str_concat(iso, t2, ex)
}

def num_proto_value_of(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    this_number(iso, this_val)
}

def bool_proto_to_string(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let u = unbox_obj_prim(iso, this_val);
    if !value.js_is_bool(u) { raise_builtin(iso, 1, "Boolean.prototype method called on non-boolean"); return 0 }
    sval(iso, (u & 1) != 0 ? "true" : "false")
}

def bool_proto_value_of(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let u = unbox_obj_prim(iso, this_val);
    if !value.js_is_bool(u) { raise_builtin(iso, 1, "Boolean.prototype method called on non-boolean"); return 0 }
    u
}

def num_static_is_nan(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let v = arg_at(iso, args, 0);
    value.js_bool(value.js_is_number(v) && value.js_is_nan(v))
}
def num_static_is_finite(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let v = arg_at(iso, args, 0);
    value.js_bool(value.js_is_number(v) && !value.js_is_nan(v) && math.is_finite(value.js_to_f64(v)))
}
def num_static_is_integer(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let v = arg_at(iso, args, 0);
    if !value.js_is_number(v) || value.js_is_nan(v) { return value.js_bool(false) }
    let f = value.js_to_f64(v);
    value.js_bool(math.is_finite(f) && math.floor(f) == f)
}
def num_static_is_safe_int(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let v = arg_at(iso, args, 0);
    if !value.js_is_number(v) || value.js_is_nan(v) { return value.js_bool(false) }
    let f = value.js_to_f64(v);
    value.js_bool(math.is_finite(f) && math.floor(f) == f && math.abs(f) <= 9007199254740991.0)
}

// --- Math ---
def math_dispatch(iso: isolate.Isolate, id: long, args: long) noalloc -> long {
    let a0 = value.js_to_f64(to_num_val(iso, arg_at(iso, args, 0)));
    if (id >= native_ids.N_MATH_FROUND && id <= native_ids.N_MATH_ATANH) {
        let mv = value.js_to_f64(to_num_val(iso, arg_at(iso, args, 0)));
        if id == native_ids.N_MATH_FROUND { return value.js_number(math_fround_f(mv)) }
        if id == native_ids.N_MATH_LOG1P { return value.js_number(math_log1p_f(mv)) }
        if id == native_ids.N_MATH_EXPM1 { return value.js_number(math_expm1_f(mv)) }
        if id == native_ids.N_MATH_SINH { return value.js_number(math_sinh_f(mv)) }
        if id == native_ids.N_MATH_COSH { return value.js_number(math_cosh_f(mv)) }
        if id == native_ids.N_MATH_TANH { return value.js_number(math_tanh_f(mv)) }
        if id == native_ids.N_MATH_ASINH { return value.js_number(math_asinh_f(mv)) }
        if id == native_ids.N_MATH_ACOSH { return value.js_number(math_acosh_f(mv)) }
        return value.js_number(math_atanh_f(mv))
    }
    if id == native_ids.N_MATH_ABS { return value.js_number(math.abs(a0)) }
    if id == native_ids.N_MATH_FLOOR { return value.js_number(math.floor(a0)) }
    if id == native_ids.N_MATH_CEIL { return value.js_number(math.ceil(a0)) }
    if id == native_ids.N_MATH_ROUND {
        if math.is_nan(a0) || !math.is_finite(a0) || a0 == 0.0 { return value.js_number(a0) }
        let rr = math.floor(a0 + 0.5);
        if rr == 0.0 && a0 < 0.0 { return value.js_neg_zero() }
        return value.js_number(rr)
    }
    if id == native_ids.N_MATH_TRUNC { return value.js_number(math.trunc(a0)) }
    if id == native_ids.N_MATH_SQRT { return value.js_number(math.sqrt(a0)) }
    if id == native_ids.N_MATH_CBRT { return value.js_number(a0 < 0.0 ? 0.0 - math.pow(0.0 - a0, 1.0 / 3.0) : math.pow(a0, 1.0 / 3.0)) }
    if id == native_ids.N_MATH_SIGN {
        if math.is_nan(a0) { return value.TAG_NAN }
        if a0 > 0.0 { return value.js_number(1.0) }
        if a0 < 0.0 { return value.js_number(-1.0) }
        return value.js_number(a0)
    }
    if id == native_ids.N_MATH_SIN { return value.js_number(math.sin(a0)) }
    if id == native_ids.N_MATH_COS { return value.js_number(math.cos(a0)) }
    if id == native_ids.N_MATH_TAN { return value.js_number(math.sin(a0) / math.cos(a0)) }
    if id == native_ids.N_MATH_ASIN { return value.js_number(math.asin(a0)) }
    if id == native_ids.N_MATH_ACOS { return value.js_number(math.acos(a0)) }
    if id == native_ids.N_MATH_ATAN { return value.js_number(math.atan(a0)) }
    if id == native_ids.N_MATH_ATAN2 {
        let a1 = value.js_to_f64(to_num_val(iso, arg_at(iso, args, 1)));
        return value.js_number(math.atan2(a0, a1))
    }
    if id == native_ids.N_MATH_EXP { return value.js_number(math.exp(a0)) }
    if id == native_ids.N_MATH_LOG { return value.js_number(math.log(a0)) }
    if id == native_ids.N_MATH_LOG2 { return value.js_number(math.log(a0) / math.log(2.0)) }
    if id == native_ids.N_MATH_LOG10 { return value.js_number(math.log10(a0)) }
    if id == native_ids.N_MATH_POW {
        let a1 = value.js_to_f64(to_num_val(iso, arg_at(iso, args, 1)));
        return value.js_number(math.pow(a0, a1))
    }
    if id == native_ids.N_MATH_MAX {
        let n = isolate.arr_len(iso, args);
        if n == 0 { return value.js_number(0.0 - (1.0 / 0.0)) }
        let best = value.js_to_f64(to_num_val(iso, isolate.arr_get(iso, args, 0)));
        if math.is_nan(best) { return value.TAG_NAN }
        for i in 1..n {
            let v = value.js_to_f64(to_num_val(iso, isolate.arr_get(iso, args, i)));
            if math.is_nan(v) { return value.TAG_NAN }
            if v > best || (v == 0.0 && best == 0.0 && !value.js_is_neg_zero(value.js_number(v))) { best = v; }
        }
        return value.js_number(best)
    }
    if id == native_ids.N_MATH_MIN {
        let n = isolate.arr_len(iso, args);
        if n == 0 { return value.js_number(1.0 / 0.0) }
        let best = value.js_to_f64(to_num_val(iso, isolate.arr_get(iso, args, 0)));
        if math.is_nan(best) { return value.TAG_NAN }
        for i in 1..n {
            let v = value.js_to_f64(to_num_val(iso, isolate.arr_get(iso, args, i)));
            if math.is_nan(v) { return value.TAG_NAN }
            if v < best || (v == 0.0 && best == 0.0 && value.js_is_neg_zero(value.js_number(v))) { best = v; }
        }
        return value.js_number(best)
    }
    if id == native_ids.N_MATH_HYPOT {
        let n = isolate.arr_len(iso, args);
        let sum = 0.0;
        for i in 0..n {
            let v = value.js_to_f64(to_num_val(iso, isolate.arr_get(iso, args, i)));
            sum = sum + v * v;
        }
        return value.js_number(math.sqrt(sum))
    }
    if id == native_ids.N_MATH_CLZ32 {
        let u = ops.to_int32(iso, arg_at(iso, args, 0)) & 0xffffffff;
        let c = 0;
        if u == 0 { return value.js_from_int(32) }
        let mask = 0x80000000;
        while (u & mask) == 0 { c++; mask = mask / 2; }
        return value.js_from_int(c)
    }
    if id == native_ids.N_MATH_IMUL {
        let x = ops.to_int32(iso, arg_at(iso, args, 0)) & 0xffffffff;
        let y = ops.to_int32(iso, arg_at(iso, args, 1)) & 0xffffffff;
        let lo = x * y;
        return value.js_int(lo & 0xffffffff)
    }
    if id == native_ids.N_MATH_RANDOM {
        // xorshift64*
        let x = RNG_STATE;
        x = x ^ (x << 13);
        x = x ^ (x >> 7);
        x = x ^ (x << 17);
        RNG_STATE = x;
        let u = x & 0xfffffffffffff; // 52 bits
        return value.js_number((u as float) / 4503599627370496.0)
    }
    value.TAG_NAN
}

// --- Console / raw output ---
def write_raw(fd: long, addr: long, n: long) noalloc -> void {
    let off = 0;
    while off < n {
        let chunk = n - off;
        if chunk > 1024 { chunk = 1024; }
        let _ = syscall(1, fd, addr + off, chunk);
        off += chunk;
    }
}

def write_y_str(fd: long, s: str) noalloc -> void {
    let n = len(s);
    let off = 0;
    while off < n {
        let chunk = n - off;
        if chunk > 4096 { chunk = 4096; }
        for i in 0..chunk { OUTBUF[i] = s[off + i] as byte; }
        let _ = syscall(1, fd, ptr_addr(&OUTBUF[0]), chunk);
        off += chunk;
    }
}

def write_slab_str(fd: long, iso: isolate.Isolate, sh: long) noalloc -> void {
    let n = isolate.str_byte_len(iso, sh);
    if n <= 0 { return; }
    let da = isolate.str_data_addr(iso, sh);
    write_raw(fd, da, n);
}

def write_value_console(iso: isolate.Isolate, fd: long, v: long) noalloc -> void {
    if value.js_is_handle(v, value.TAG_STR) { write_slab_str(fd, iso, v); return; }
    if value.js_is_int(v) || value.js_is_double(v) || v == value.TAG_NAN {
        let s = ops.format_number_to_slab(iso, v);
        write_slab_str(fd, iso, s);
        let _ = isolate.release_str(iso, s);
        return
    }
    if value.js_is_bool(v) { write_y_str(fd, value.js_as_bool(v) ? "true" : "false"); return; }
    if value.js_is_null(v) { write_y_str(fd, "null"); return; }
    if value.js_is_undef(v) { write_y_str(fd, "undefined"); return; }
    if value.js_is_handle(v, value.TAG_ARR) { write_y_str(fd, "[object Array]"); return; }
    if value.js_is_handle(v, value.TAG_CLOSURE) { write_y_str(fd, "[Function]"); return; }
    if value.js_is_bigint(v) {
        let s = bigint.to_string(iso, v);
        write_slab_str(fd, iso, s);
        let _ = isolate.release_str(iso, s);
        write_y_str(fd, "n");
        return
    }
    if value.js_is_symbol(v) { write_y_str(fd, "Symbol()"); return; }
    write_y_str(fd, "[object Object]");
}

def console_write(iso: isolate.Isolate, fd: long, args: long) noalloc -> long {
    let n = isolate.arr_len(iso, args);
    for i in 0..n {
        if i > 0 { write_y_str(fd, " "); }
        let v = isolate.arr_get(iso, args, i);
        write_value_console(iso, fd, v);
    }
    write_y_str(fd, "\n");
    value.js_undef()
}

def console_dispatch(iso: isolate.Isolate, id: long, args: long) noalloc -> long {
    if id == native_ids.N_CONSOLE_LOG || id == native_ids.N_CONSOLE_INFO || id == native_ids.N_CONSOLE_DEBUG {
        return console_write(iso, 1, args)
    }
    if id == native_ids.N_CONSOLE_WARN || id == native_ids.N_CONSOLE_ERROR {
        return console_write(iso, 2, args)
    }
    if id == native_ids.N_CONSOLE_ASSERT {
        let v = arg_at(iso, args, 0);
        if ops.to_boolean(iso, v) { return value.js_undef() }
        write_y_str(2, "Assertion failed");
        let n = isolate.arr_len(iso, args);
        for i in 1..n {
            write_y_str(2, " ");
            write_value_console(iso, 2, isolate.arr_get(iso, args, i));
        }
        write_y_str(2, "\n");
        return value.js_undef()
    }
    value.js_undef()
}

// --- Error prototype ---
def error_proto_to_string(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let name_key = isolate.intern_atom_str(iso, "name");
    let msg_key = isolate.intern_atom_str(iso, "message");
    let name = isolate.obj_get_prop(iso, this_val, name_key);
    if value.js_is_undef(name) { name = sval(iso, "Error"); }
    let msg = isolate.obj_get_prop(iso, this_val, msg_key);
    if value.js_is_undef(msg) { msg = sval(iso, ""); }
    let ns = ops.to_string(iso, name);
    let ms = ops.to_string(iso, msg);
    if isolate.str_u16_len(iso, ms) == 0 { return ns }
    if isolate.str_u16_len(iso, ns) == 0 { return ms }
    let sep = sval(iso, ": ");
    let t = isolate.str_concat(iso, ns, sep);
    isolate.str_concat(iso, t, ms)
}

// --- Promise pure methods ---
def promise_then_native(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    if !value.js_is_handle(this_val, value.TAG_PROMISE) || !isolate.prom_alive(iso, this_val) {
        raise_builtin(iso, 1, "Promise.prototype.then called on non-promise");
        return 0
    }
    let onf = arg_at(iso, args, 0);
    let onr = arg_at(iso, args, 1);
    if !value.js_is_handle(onf, value.TAG_CLOSURE) { onf = value.js_undef(); }
    if !value.js_is_handle(onr, value.TAG_CLOSURE) { onr = value.js_undef(); }
    let np = isolate.promise_then(iso, this_val, onf, onr);
    if np == 0 { raise_builtin(iso, 1, "Promise reaction allocation failed"); }
    np
}

def promise_resolve_native(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let v = arg_at(iso, args, 0);
    if value.js_is_handle(v, value.TAG_PROMISE) && isolate.prom_alive(iso, v) { return v }
    let p = isolate.alloc_prom(iso, isolate.PROM_FULFILLED, v);
    if p == 0 { raise_builtin(iso, 1, "Promise allocation failed"); }
    p
}

def promise_reject_native(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let v = arg_at(iso, args, 0);
    let p = isolate.alloc_prom(iso, isolate.PROM_REJECTED, v);
    if p == 0 { raise_builtin(iso, 1, "Promise allocation failed"); }
    p
}

def promise_with_resolvers(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let p = isolate.alloc_prom(iso, isolate.PROM_PENDING, 0);
    if p == 0 { raise_builtin(iso, 1, "Promise allocation failed"); return 0 }
    let rbox = isolate.alloc_arr(iso, 2);
    let _ = isolate.arr_push(iso, rbox, p);
    let _ = isolate.arr_push(iso, rbox, value.js_bool(false));
    let res = isolate.alloc_closure_flags(iso, isolate.FN_PROM_RESOLVE, rbox, isolate.CLO_FLAG_NATIVE);
    let rej = isolate.alloc_closure_flags(iso, isolate.FN_PROM_REJECT, rbox, isolate.CLO_FLAG_NATIVE);
    let _ = init_resolver_closure(iso, res, false);
    let _ = init_resolver_closure(iso, rej, true);
    let out = isolate.alloc_obj(iso);
    let _ = isolate.obj_set_prop(iso, out, isolate.intern_atom_str(iso, "promise"), p);
    let _ = isolate.obj_set_prop(iso, out, isolate.intern_atom_str(iso, "resolve"), res);
    let _ = isolate.obj_set_prop(iso, out, isolate.intern_atom_str(iso, "reject"), rej);
    out
}

// --- Symbol pure methods ---
def symbol_to_string_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let us = unbox_obj_prim(iso, this_val);
    if !value.js_is_symbol(us) { raise_builtin(iso, 1, "Symbol.prototype method called on non-symbol"); return 0 }
    let desc = isolate.sym_desc(iso, us);
    let prefix = sval(iso, "Symbol(");
    if desc == 0 { return isolate.str_concat(iso, prefix, sval(iso, ")")) }
    let t = isolate.str_concat(iso, prefix, desc);
    isolate.str_concat(iso, t, sval(iso, ")"))
}

def symbol_value_of(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long { unbox_obj_prim(iso, this_val) }

const SYM_REGISTRY_SLOT = 123;

def symbol_for_impl(iso: isolate.Isolate, key: long) noalloc -> long {
    let reg = isolate.intr_get(iso, SYM_REGISTRY_SLOT);
    if !value.js_is_handle(reg, value.TAG_ARR) {
        reg = isolate.alloc_arr(iso, 8);
        if reg == 0 { return 0 }
        isolate.intr_set(iso, SYM_REGISTRY_SLOT, reg);
    }
    let n = isolate.arr_len(iso, reg);
    for i in 0..n {
        let pair = isolate.arr_get(iso, reg, i);
        if value.js_is_handle(pair, value.TAG_ARR) {
            if ops.strict_eq(iso, isolate.arr_get(iso, pair, 0), key) { return isolate.arr_get(iso, pair, 1) }
        }
    }
    let sym = isolate.alloc_sym(iso, key);
    if sym == 0 { return 0 }
    let pair = isolate.alloc_arr(iso, 2);
    let _ = isolate.arr_push(iso, pair, key);
    let _ = isolate.arr_push(iso, pair, sym);
    let _ = isolate.arr_push(iso, reg, pair);
    let _ = isolate.release_arr(iso, pair);
    let _ = isolate.release_sym(iso, sym);
    sym
}

def symbol_key_for_impl(iso: isolate.Isolate, sym: long) noalloc -> long {
    if !value.js_is_symbol(sym) { raise_builtin(iso, 1, "Symbol.keyFor requires a symbol"); return value.js_undef() }
    let reg = isolate.intr_get(iso, SYM_REGISTRY_SLOT);
    if !value.js_is_handle(reg, value.TAG_ARR) { return value.js_undef() }
    let n = isolate.arr_len(iso, reg);
    for i in 0..n {
        let pair = isolate.arr_get(iso, reg, i);
        if value.js_is_handle(pair, value.TAG_ARR) {
            if ops.strict_eq(iso, isolate.arr_get(iso, pair, 1), sym) { return isolate.arr_get(iso, pair, 0) }
        }
    }
    value.js_undef()
}

def symbol_desc_get(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let us = unbox_obj_prim(iso, this_val);
    if !value.js_is_symbol(us) { return value.js_undef() }
    let d = isolate.sym_desc(iso, us);
    if d == 0 { return value.js_undef() }
    d
}

// --- URI encoding/decoding ---
def is_uri_unreserved(c: long) noalloc -> bool {
    (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || (c >= 48 && c <= 57)
        || c == 45 || c == 95 || c == 46 || c == 33 || c == 126 || c == 42 || c == 39 || c == 40 || c == 41
}
def is_uri_keep(c: long) noalloc -> bool {
    if is_uri_unreserved(c) { return true }
    c == 59 || c == 47 || c == 63 || c == 58 || c == 64 || c == 38 || c == 61 || c == 43 || c == 36 || c == 44 || c == 35
}
def hex_upper_digit(v: long) noalloc -> long {
    let d = v & 15;
    d < 10 ? 48 + d : 55 + d
}
def uri_encode_impl(iso: isolate.Isolate, s: long, keep_set: bool) noalloc -> long {
    let n = isolate.str_byte_len(iso, s);
    let da = isolate.str_data_addr(iso, s);
    SBUF_LEN = 0;
    for i in 0..n {
        let c = isolate.rd8(da + i);
        let keep = keep_set ? is_uri_keep(c) : is_uri_unreserved(c);
        if keep {
            if SBUF_LEN + 1 < 4096 { SBUF[SBUF_LEN] = c as byte; SBUF_LEN++; }
        } else {
            if SBUF_LEN + 3 < 4096 {
                SBUF[SBUF_LEN] = 37 as byte; SBUF_LEN++;
                SBUF[SBUF_LEN] = hex_upper_digit(c >> 4) as byte; SBUF_LEN++;
                SBUF[SBUF_LEN] = hex_upper_digit(c) as byte; SBUF_LEN++;
            }
        }
    }
    isolate.alloc_str_raw(iso, ptr_addr(&SBUF[0]), SBUF_LEN, false)
}
def hval(c: long) noalloc -> long {
    if c >= 48 && c <= 57 { return c - 48 }
    if c >= 65 && c <= 70 { return c - 55 }
    if c >= 97 && c <= 102 { return c - 87 }
    return -1
}
def uri_decode_impl(iso: isolate.Isolate, s: long) noalloc -> long {
    let n = isolate.str_byte_len(iso, s);
    let da = isolate.str_data_addr(iso, s);
    SBUF_LEN = 0;
    let i = 0;
    while i < n {
        let c = isolate.rd8(da + i);
        if c == 37 {
            if i + 2 >= n { raise_builtin(iso, 6, "URI malformed"); return 0 }
            let h1 = hval(isolate.rd8(da + i + 1));
            let h2 = hval(isolate.rd8(da + i + 2));
            if h1 < 0 || h2 < 0 { raise_builtin(iso, 6, "URI malformed"); return 0 }
            if SBUF_LEN + 1 < 4096 { SBUF[SBUF_LEN] = (h1 * 16 + h2) as byte; SBUF_LEN++; }
            i += 3;
        } else {
            if SBUF_LEN + 1 < 4096 { SBUF[SBUF_LEN] = c as byte; SBUF_LEN++; }
            i++;
        }
    }
    isolate.alloc_str_raw(iso, ptr_addr(&SBUF[0]), SBUF_LEN, false)
}

def uri_decode_lenient(iso: isolate.Isolate, s: long) noalloc -> long {
    let n = isolate.str_byte_len(iso, s);
    let da = isolate.str_data_addr(iso, s);
    SBUF_LEN = 0;
    let i = 0;
    while i < n {
        let c = isolate.rd8(da + i);
        if c == 43 {
            if SBUF_LEN + 1 < 4096 { SBUF[SBUF_LEN] = 32 as byte; SBUF_LEN++; }
            i++;
        } else if c == 37 && i + 2 < n {
            let h1 = hval(isolate.rd8(da + i + 1));
            let h2 = hval(isolate.rd8(da + i + 2));
            if h1 >= 0 && h2 >= 0 {
                if SBUF_LEN + 1 < 4096 { SBUF[SBUF_LEN] = (h1 * 16 + h2) as byte; SBUF_LEN++; }
                i += 3;
            } else {
                if SBUF_LEN + 1 < 4096 { SBUF[SBUF_LEN] = 37 as byte; SBUF_LEN++; }
                i++;
            }
        } else {
            if SBUF_LEN + 1 < 4096 { SBUF[SBUF_LEN] = c as byte; SBUF_LEN++; }
            i++;
        }
    }
    isolate.alloc_str_raw(iso, ptr_addr(&SBUF[0]), SBUF_LEN, false)
}

// --- JSON ---
let JP_SRC = 0;
let JP_LEN = 0;
let JP_POS = 0;
let JP_BAD = false;
let JOUT: [byte; 65536] = [0; 65536];
let JOUT_LEN = 0;
let JOUT_BAD = false;
let JSON_SPACE: [byte; 10] = [0; 10];
let JSON_SPACE_LEN = 0;
let JSON_ALLOW = 0;
let JSON_ALLOW_N = 0;

def jp_error(iso: isolate.Isolate) noalloc -> void {
    if !JP_BAD {
        JP_BAD = true;
        raise_builtin(iso, 3, "Unexpected token in JSON");
    }
}
def jp_skip(iso: isolate.Isolate) noalloc -> void {
    while JP_POS < JP_LEN {
        let c = isolate.rd8(JP_SRC + JP_POS);
        if c == 32 || c == 9 || c == 10 || c == 13 { JP_POS++; } else { break; }
    }
}
def jp_hex4(iso: isolate.Isolate) noalloc -> long {
    if JP_POS + 4 > JP_LEN { jp_error(iso); return -1 }
    let v = 0;
    for i in 0..4 {
        let h = hval(isolate.rd8(JP_SRC + JP_POS + i));
        if h < 0 { jp_error(iso); return -1 }
        v = v * 16 + h;
    }
    JP_POS += 4;
    v
}
def jp_string(iso: isolate.Isolate) noalloc -> long {
    if JP_POS >= JP_LEN || isolate.rd8(JP_SRC + JP_POS) != 34 { jp_error(iso); return 0 }
    JP_POS++;
    SBUF_LEN = 0;
    while JP_POS < JP_LEN {
        let c = isolate.rd8(JP_SRC + JP_POS);
        if c == 34 { JP_POS++; return isolate.alloc_str_raw(iso, ptr_addr(&SBUF[0]), SBUF_LEN, false) }
        if c == 92 {
            JP_POS++;
            if JP_POS >= JP_LEN { jp_error(iso); return 0 }
            let e = isolate.rd8(JP_SRC + JP_POS);
            JP_POS++;
            if e == 34 { sbuf_put_utf8_pub(34); }
            else if e == 92 { sbuf_put_utf8_pub(92); }
            else if e == 47 { sbuf_put_utf8_pub(47); }
            else if e == 98 { sbuf_put_utf8_pub(8); }
            else if e == 102 { sbuf_put_utf8_pub(12); }
            else if e == 110 { sbuf_put_utf8_pub(10); }
            else if e == 114 { sbuf_put_utf8_pub(13); }
            else if e == 116 { sbuf_put_utf8_pub(9); }
            else if e == 117 {
                let cu = jp_hex4(iso);
                if JP_BAD { return 0 }
                if cu >= 0xd800 && cu <= 0xdbff && JP_POS + 6 <= JP_LEN && isolate.rd8(JP_SRC + JP_POS) == 92 && isolate.rd8(JP_SRC + JP_POS + 1) == 117 {
                    let save = JP_POS;
                    JP_POS += 2;
                    let lo = jp_hex4(iso);
                    if !JP_BAD && lo >= 0xdc00 && lo <= 0xdfff {
                        sbuf_put_utf8_pub(0x10000 + ((cu - 0xd800) << 10) + (lo - 0xdc00));
                    } else {
                        JP_BAD = false;
                        JP_POS = save;
                        sbuf_put_utf8_pub(cu);
                    }
                } else {
                    sbuf_put_utf8_pub(cu);
                }
            } else { jp_error(iso); return 0 }
        } else if c < 0x20 {
            jp_error(iso); return 0
        } else {
            if SBUF_LEN < 4096 { SBUF[SBUF_LEN] = c as byte; SBUF_LEN++; }
            JP_POS++;
        }
    }
    jp_error(iso);
    0
}
def jp_number(iso: isolate.Isolate) noalloc -> long {
    let start = JP_POS;
    if JP_POS < JP_LEN && isolate.rd8(JP_SRC + JP_POS) == 45 { JP_POS++; }
    let digs = 0;
    while JP_POS < JP_LEN && isolate.rd8(JP_SRC + JP_POS) >= 48 && isolate.rd8(JP_SRC + JP_POS) <= 57 { JP_POS++; digs++; }
    if digs == 0 { jp_error(iso); return value.TAG_NAN }
    if JP_POS < JP_LEN && isolate.rd8(JP_SRC + JP_POS) == 46 {
        JP_POS++;
        let fd = 0;
        while JP_POS < JP_LEN && isolate.rd8(JP_SRC + JP_POS) >= 48 && isolate.rd8(JP_SRC + JP_POS) <= 57 { JP_POS++; fd++; }
        if fd == 0 { jp_error(iso); return value.TAG_NAN }
    }
    if JP_POS < JP_LEN && (isolate.rd8(JP_SRC + JP_POS) == 101 || isolate.rd8(JP_SRC + JP_POS) == 69) {
        JP_POS++;
        if JP_POS < JP_LEN && (isolate.rd8(JP_SRC + JP_POS) == 43 || isolate.rd8(JP_SRC + JP_POS) == 45) { JP_POS++; }
        let ed = 0;
        while JP_POS < JP_LEN && isolate.rd8(JP_SRC + JP_POS) >= 48 && isolate.rd8(JP_SRC + JP_POS) <= 57 { JP_POS++; ed++; }
        if ed == 0 { jp_error(iso); return value.TAG_NAN }
    }
    let f = ops.parse_decimal_range(JP_SRC, JP_LEN, start, JP_POS);
    if f == 0.0 && JP_POS > start && isolate.rd8(JP_SRC + start) == 45 {
        return value.js_neg_zero()
    }
    value.js_number(f)
}
def jp_value(iso: isolate.Isolate, depth: long) noalloc -> long {
    if depth > 512 { jp_error(iso); return 0 }
    jp_skip(iso);
    if JP_POS >= JP_LEN { jp_error(iso); return 0 }
    let c = isolate.rd8(JP_SRC + JP_POS);
    if c == 34 { return jp_string(iso) }
    if c == 123 {
        JP_POS++;
        let obj = isolate.alloc_obj(iso);
        if obj == 0 { jp_error(iso); return 0 }
        jp_skip(iso);
        if JP_POS < JP_LEN && isolate.rd8(JP_SRC + JP_POS) == 125 { JP_POS++; return obj }
        while !JP_BAD {
            jp_skip(iso);
            let k = jp_string(iso);
            if JP_BAD { return 0 }
            jp_skip(iso);
            if JP_POS >= JP_LEN || isolate.rd8(JP_SRC + JP_POS) != 58 { jp_error(iso); return 0 }
            JP_POS++;
            let v = jp_value(iso, depth + 1);
            if JP_BAD { return 0 }
            let key = ops.op_key(iso, k);
            let _ = isolate.obj_set_prop(iso, obj, key, v);
            jp_skip(iso);
            if JP_POS >= JP_LEN { jp_error(iso); return 0 }
            let nxt = isolate.rd8(JP_SRC + JP_POS);
            if nxt == 44 { JP_POS++; continue }
            if nxt == 125 { JP_POS++; return obj }
            jp_error(iso); return 0
        }
        return 0
    }
    if c == 91 {
        JP_POS++;
        let arr = isolate.alloc_arr(iso, 8);
        if arr == 0 { jp_error(iso); return 0 }
        jp_skip(iso);
        if JP_POS < JP_LEN && isolate.rd8(JP_SRC + JP_POS) == 93 { JP_POS++; return arr }
        while !JP_BAD {
            let v = jp_value(iso, depth + 1);
            if JP_BAD { return 0 }
            let _ = isolate.arr_push(iso, arr, v);
            jp_skip(iso);
            if JP_POS >= JP_LEN { jp_error(iso); return 0 }
            let nxt = isolate.rd8(JP_SRC + JP_POS);
            if nxt == 44 { JP_POS++; continue }
            if nxt == 93 { JP_POS++; return arr }
            jp_error(iso); return 0
        }
        return 0
    }
    if c == 116 {
        if JP_POS + 4 <= JP_LEN && isolate.rd8(JP_SRC + JP_POS + 1) == 114 && isolate.rd8(JP_SRC + JP_POS + 2) == 117 && isolate.rd8(JP_SRC + JP_POS + 3) == 101 {
            JP_POS += 4; return value.js_bool(true)
        }
        jp_error(iso); return 0
    }
    if c == 102 {
        if JP_POS + 5 <= JP_LEN && isolate.rd8(JP_SRC + JP_POS + 1) == 97 && isolate.rd8(JP_SRC + JP_POS + 2) == 108 && isolate.rd8(JP_SRC + JP_POS + 3) == 115 && isolate.rd8(JP_SRC + JP_POS + 4) == 101 {
            JP_POS += 5; return value.js_bool(false)
        }
        jp_error(iso); return 0
    }
    if c == 110 {
        if JP_POS + 4 <= JP_LEN && isolate.rd8(JP_SRC + JP_POS + 1) == 117 && isolate.rd8(JP_SRC + JP_POS + 2) == 108 && isolate.rd8(JP_SRC + JP_POS + 3) == 108 {
            JP_POS += 4; return value.js_null()
        }
        jp_error(iso); return 0
    }
    if c == 45 || (c >= 48 && c <= 57) { return jp_number(iso) }
    jp_error(iso);
    0
}
def json_parse_string(iso: isolate.Isolate, sh: long) noalloc -> long {
    JP_SRC = isolate.str_data_addr(iso, sh);
    JP_LEN = isolate.str_byte_len(iso, sh);
    JP_POS = 0;
    JP_BAD = false;
    let v = jp_value(iso, 0);
    if !JP_BAD {
        jp_skip(iso);
        if JP_POS != JP_LEN { jp_error(iso); }
    }
    if JP_BAD { return 0 }
    v
}

def jout_byte(b: long) noalloc -> void {
    if JOUT_LEN < 65536 { JOUT[JOUT_LEN] = b as byte; JOUT_LEN++; } else { JOUT_BAD = true; }
}
def jout_bytes(addr: long, n: long) noalloc -> void {
    for i in 0..n { jout_byte(isolate.rd8(addr + i)); }
}
def jout_y_str(s: str) noalloc -> void {
    for i in 0..len(s) { jout_byte(s[i] as long); }
}
def jout_quoted(iso: isolate.Isolate, sh: long) noalloc -> void {
    jout_byte(34);
    let n = isolate.str_byte_len(iso, sh);
    let da = isolate.str_data_addr(iso, sh);
    let i = 0;
    while i < n {
        let b = isolate.rd8(da + i);
        if b == 34 { jout_y_str("\\\""); }
        else if b == 92 { jout_y_str("\\\\"); }
        else if b == 8 { jout_y_str("\\b"); }
        else if b == 12 { jout_y_str("\\f"); }
        else if b == 10 { jout_y_str("\\n"); }
        else if b == 13 { jout_y_str("\\r"); }
        else if b == 9 { jout_y_str("\\t"); }
        else if b < 0x20 {
            let hexd = "0123456789abcdef";
            jout_y_str("\\u00");
            jout_byte(hexd[(b >> 4) & 15] as long);
            jout_byte(hexd[b & 15] as long);
        } else { jout_byte(b); }
        i++;
    }
    jout_byte(34);
}
def json_omit(v: long) noalloc -> bool {
    value.js_is_undef(v) || value.js_is_symbol(v) || value.js_is_handle(v, value.TAG_CLOSURE) || value.js_is_tdz(v)
}
def jout_indent(iso: isolate.Isolate, depth: long) noalloc -> void {
    if JSON_SPACE_LEN == 0 { return }
    jout_byte(10);
    let total = depth * JSON_SPACE_LEN;
    if total > 2048 { total = 2048; }
    if JOUT_LEN + total >= 65536 { JOUT_BAD = true; return }
    for i in 0..total {
        JOUT[JOUT_LEN] = JSON_SPACE[i % JSON_SPACE_LEN];
        JOUT_LEN++;
    }
}

def json_key_allowed(iso: isolate.Isolate, kv: long) noalloc -> bool {
    if JSON_ALLOW == 0 { return true }
    for i in 0..JSON_ALLOW_N {
        let av = isolate.arr_get(iso, JSON_ALLOW, i);
        if value.js_is_handle(av, value.TAG_STR) && isolate.str_eq(iso, av, kv) { return true }
    }
    false
}

def json_ser_value(iso: isolate.Isolate, v: long, depth: long) noalloc -> bool {
    if depth > 256 { JOUT_BAD = true; raise_builtin(iso, 1, "Converting circular structure to JSON"); return false }
    if value.js_is_null(v) { jout_y_str("null"); return true }
    if value.js_is_bool(v) { jout_y_str(value.js_as_bool(v) ? "true" : "false"); return true }
    if value.js_is_int(v) || value.js_is_double(v) || v == value.TAG_NAN {
        if value.js_is_nan(v) || value.js_is_inf(v) { jout_y_str("null"); return true }
        let s = ops.format_number_to_slab(iso, v);
        jout_bytes(isolate.str_data_addr(iso, s), isolate.str_byte_len(iso, s));
        let _ = isolate.release_str(iso, s);
        return true
    }
    if value.js_is_handle(v, value.TAG_STR) { jout_quoted(iso, v); return true }
    if value.js_is_handle(v, value.TAG_ARR) {
        jout_byte(91);
        let n = isolate.arr_len(iso, v);
        for i in 0..n {
            if i > 0 { jout_byte(44); }
            if JSON_SPACE_LEN > 0 { jout_indent(iso, depth + 1); }
            let ev = isolate.arr_get(iso, v, i);
            if json_omit(ev) { jout_y_str("null"); }
            else if !json_ser_value(iso, ev, depth + 1) { return false }
        }
        if n > 0 && JSON_SPACE_LEN > 0 { jout_indent(iso, depth); }
        jout_byte(93);
        return true
    }
    if value.js_is_handle(v, value.TAG_OBJ) {
        jout_byte(123);
        let keys = keys_array(iso, v);
        if keys == 0 { return false }
        let n = isolate.arr_len(iso, keys);
        let count = 0;
        for i in 0..n {
            let kv = isolate.arr_get(iso, keys, i);
            if !value.js_is_handle(kv, value.TAG_STR) { continue; }
            if !json_key_allowed(iso, kv) { continue; }
            let key = ops.op_key(iso, kv);
            let val = isolate.obj_get_prop(iso, v, key);
            if json_omit(val) { continue; }
            if count > 0 { jout_byte(44); }
            if JSON_SPACE_LEN > 0 { jout_indent(iso, depth + 1); }
            jout_quoted(iso, kv);
            jout_byte(58);
            if JSON_SPACE_LEN > 0 { jout_byte(32); }
            if !json_ser_value(iso, val, depth + 1) { return false }
            count++;
        }
        if count > 0 && JSON_SPACE_LEN > 0 { jout_indent(iso, depth); }
        let _ = isolate.release_arr(iso, keys);
        jout_byte(125);
        return true
    }
    if value.js_is_bigint(v) { JOUT_BAD = true; raise_builtin(iso, 1, "Do not know how to serialize a BigInt"); return false }
    if value.js_is_handle(v, value.TAG_PROMISE) || value.js_is_symbol(v) || value.js_is_handle(v, value.TAG_CLOSURE) {
        jout_y_str("null");
        return true
    }
    jout_y_str("null");
    true
}
def json_stringify_value(iso: isolate.Isolate, v: long) noalloc -> long {
    if json_omit(v) { return value.js_undef() }
    JOUT_LEN = 0;
    JOUT_BAD = false;
    if !json_ser_value(iso, v, 0) { return 0 }
    if JOUT_BAD { return 0 }
    isolate.alloc_str_raw(iso, ptr_addr(&JOUT[0]), JOUT_LEN, false)
}
def json_stringify_full(iso: isolate.Isolate, args: long) noalloc -> long {
    let v = arg_at(iso, args, 0);
    if json_omit(v) { return value.js_undef() }
    let repl = arg_at(iso, args, 1);
    let space = arg_at(iso, args, 2);
    JSON_SPACE_LEN = 0;
    JSON_ALLOW = 0;
    JSON_ALLOW_N = 0;
    if value.js_is_handle(space, value.TAG_STR) {
        let n = isolate.str_u16_len(iso, space);
        if n > 10 { n = 10; }
        let da = isolate.str_data_addr(iso, space);
        let bl = isolate.str_byte_len(iso, space);
        for i in 0..n {
            if i < bl { JSON_SPACE[JSON_SPACE_LEN] = isolate.rd8(da + i) as byte; JSON_SPACE_LEN++; }
        }
    } else if value.js_is_number(space) {
        let f = value.js_to_f64(space);
        if math.is_finite(f) && f > 0.0 {
            let n = math.floor(f) as long;
            if n > 10 { n = 10; }
            for i in 0..n { JSON_SPACE[JSON_SPACE_LEN] = 32 as byte; JSON_SPACE_LEN++; }
        }
    }
    let allow_arr = 0;
    if value.js_is_handle(repl, value.TAG_ARR) {
        allow_arr = isolate.alloc_arr(iso, 8);
        let n = isolate.arr_len(iso, repl);
        for i in 0..n {
            let item = isolate.arr_get(iso, repl, i);
            if value.js_is_handle(item, value.TAG_STR) || value.js_is_number(item) {
                let key_s = value.js_is_handle(item, value.TAG_STR) ? item : ops.to_string(iso, item);
                let _ = isolate.arr_push(iso, allow_arr, key_s);
            }
        }
        JSON_ALLOW = allow_arr;
        JSON_ALLOW_N = isolate.arr_len(iso, allow_arr);
    }
    JOUT_LEN = 0;
    JOUT_BAD = false;
    let ok = json_ser_value(iso, v, 0);
    JSON_ALLOW = 0;
    JSON_ALLOW_N = 0;
    JSON_SPACE_LEN = 0;
    if allow_arr != 0 { let _ = isolate.release_arr(iso, allow_arr); }
    if !ok || JOUT_BAD { return 0 }
    isolate.alloc_str_raw(iso, ptr_addr(&JOUT[0]), JOUT_LEN, false)
}

// --- Constructors / conversions ---
def obj_construct_impl(iso: isolate.Isolate, args: long) noalloc -> long {
    let v = arg_at(iso, args, 0);
    if value.js_is_handle(v, value.TAG_OBJ) || value.js_is_handle(v, value.TAG_ARR)
        || value.js_is_handle(v, value.TAG_CLOSURE) || value.js_is_handle(v, value.TAG_PROMISE) {
        return v
    }
    if value.js_is_undef(v) || value.js_is_null(v) { return isolate.alloc_obj(iso) }
    box_primitive_obj(iso, v)
}
def array_construct_impl(iso: isolate.Isolate, args: long) noalloc -> long {
    let n = isolate.arr_len(iso, args);
    if n == 1 && value.js_is_number(arg_at(iso, args, 0)) {
        let lenv = arg_at(iso, args, 0);
        let lf = value.js_to_f64(lenv);
        if lf < 0.0 || lf > 4294967295.0 || (lf as long as float) != lf {
            raise_builtin(iso, 2, "Invalid array length"); return 0
        }
        let len = lf as long;
        let out = isolate.alloc_arr(iso, len < 8 ? 8 : len);
        if out == 0 { return 0 }
        let _ = isolate.arr_set_len(iso, out, len);
        return out
    }
    let out = isolate.alloc_arr(iso, n < 8 ? 8 : n);
    for i in 0..n { let _ = isolate.arr_push(iso, out, isolate.arr_get(iso, args, i)); }
    out
}
def string_construct_impl(iso: isolate.Isolate, args: long) noalloc -> long {
    if isolate.arr_len(iso, args) == 0 { return sval(iso, "") }
    let a0 = arg_at(iso, args, 0);
    if value.js_is_symbol(a0) { return symbol_to_string_impl(iso, a0, args) }
    ops.to_string(iso, a0)
}
def number_construct_impl(iso: isolate.Isolate, args: long) noalloc -> long {
    if isolate.arr_len(iso, args) == 0 { return value.js_from_int(0) }
    let a0 = arg_at(iso, args, 0);
    if value.js_is_bigint(a0) { return value.js_number(bigint.to_f64(iso, a0)) }
    to_num_val(iso, a0)
}
def boolean_construct_impl(iso: isolate.Isolate, args: long) noalloc -> long {
    if isolate.arr_len(iso, args) == 0 { return value.js_bool(false) }
    value.js_bool(ops.to_boolean(iso, arg_at(iso, args, 0)))
}
def symbol_construct_impl(iso: isolate.Isolate, args: long) noalloc -> long {
    let d = arg_at(iso, args, 0);
    let desc = 0;
    if !value.js_is_undef(d) { desc = ops.to_string(iso, d); }
    let s = isolate.alloc_sym(iso, desc);
    if s == 0 { raise_builtin(iso, 1, "Symbol allocation failed"); }
    s
}
def error_construct_impl(iso: isolate.Isolate, kind: long, args: long) noalloc -> long {
    let m = arg_at(iso, args, 0);
    let msg_h = 0;
    if !value.js_is_undef(m) { msg_h = ops.to_string(iso, m); }
    let e = isolate.alloc_error(iso, kind, msg_h);
    if e == 0 { raise_builtin(iso, 1, "Error allocation failed"); }
    let opts = arg_at(iso, args, 1);
    if value.js_is_handle(opts, value.TAG_OBJ) {
        let ck = isolate.intern_atom_str(iso, "cause");
        if isolate.obj_has_prop(iso, opts, ck) {
            let cv = isolate.obj_get_prop(iso, opts, ck);
            let _ = isolate.obj_set_prop_attrs(iso, e, ck, cv, 5, 0, 0);
        }
    }
    e
}

def aggregate_error_create(iso: isolate.Isolate, errors_src: long, msg: str) noalloc -> long {
    let msg_h = isolate.alloc_str_from_y(iso, msg, false);
    let e = isolate.alloc_error(iso, 0, msg_h);
    if e == 0 { return 0 }
    let ap = isolate.intr_get(iso, 116);
    if ap != 0 { let _ = isolate.obj_set_proto(iso, e, ap); }
    let errs = isolate.alloc_arr(iso, 8);
    if value.js_is_handle(errors_src, value.TAG_ARR) {
        let n = isolate.arr_len(iso, errors_src);
        for i in 0..n { let _ = isolate.arr_push(iso, errs, isolate.arr_get(iso, errors_src, i)); }
    }
    let _ = isolate.obj_set_prop(iso, e, isolate.intern_atom_str(iso, "errors"), errs);
    let _ = isolate.release_arr(iso, errs);
    e
}
def aggregate_error_construct_impl(iso: isolate.Isolate, args: long) noalloc -> long {
    let errors_src = arg_at(iso, args, 0);
    let m = arg_at(iso, args, 1);
    let msg_h = 0;
    let msg_y = "";
    if !value.js_is_undef(m) {
        msg_h = ops.to_string(iso, m);
        let e = isolate.alloc_error(iso, 0, msg_h);
        if e == 0 { raise_builtin(iso, 1, "Error allocation failed"); return 0 }
        let ap = isolate.intr_get(iso, 116);
        if ap != 0 { let _ = isolate.obj_set_proto(iso, e, ap); }
        let errs = isolate.alloc_arr(iso, 8);
        if value.js_is_handle(errors_src, value.TAG_ARR) {
            let n = isolate.arr_len(iso, errors_src);
            for i in 0..n { let _ = isolate.arr_push(iso, errs, isolate.arr_get(iso, errors_src, i)); }
        }
        let _ = isolate.obj_set_prop(iso, e, isolate.intern_atom_str(iso, "errors"), errs);
        let _ = isolate.release_arr(iso, errs);
        let opts = arg_at(iso, args, 2);
        if value.js_is_handle(opts, value.TAG_OBJ) {
            let ck = isolate.intern_atom_str(iso, "cause");
            if isolate.obj_has_prop(iso, opts, ck) {
                let cv = isolate.obj_get_prop(iso, opts, ck);
                let _ = isolate.obj_set_prop_attrs(iso, e, ck, cv, 5, 0, 0);
            }
        }
        let _ = msg_y;
        return e
    }
    aggregate_error_create(iso, errors_src, "")
}
def construct_native(iso: isolate.Isolate, fn_id: long, args: long) noalloc -> long {
    if fn_id == native_ids.N_CTOR_OBJECT { return obj_construct_impl(iso, args) }
    if fn_id == native_ids.N_CTOR_ARRAY { return array_construct_impl(iso, args) }
    if fn_id == native_ids.N_CTOR_STRING { let sp = string_construct_impl(iso, args); if iso.has_exc { return value.js_undef() } return box_primitive_obj(iso, sp) }
    if fn_id == native_ids.N_CTOR_NUMBER { let np = number_construct_impl(iso, args); if iso.has_exc { return value.js_undef() } return box_primitive_obj(iso, np) }
    if fn_id == native_ids.N_CTOR_BOOLEAN { return box_primitive_obj(iso, boolean_construct_impl(iso, args)) }
    if fn_id == native_ids.N_CTOR_SYMBOL { raise_builtin(iso, 1, "Symbol is not a constructor"); return value.js_undef() }
    if fn_id == native_ids.N_CTOR_BIGINT { raise_builtin(iso, 1, "BigInt is not a constructor"); return value.js_undef() }
    if fn_id == native_ids.N_CTOR_ERROR { return error_construct_impl(iso, 0, args) }
    if fn_id == native_ids.N_CTOR_TYPE_ERROR { return error_construct_impl(iso, 1, args) }
    if fn_id == native_ids.N_CTOR_RANGE_ERROR { return error_construct_impl(iso, 2, args) }
    if fn_id == native_ids.N_CTOR_SYNTAX_ERROR { return error_construct_impl(iso, 3, args) }
    if fn_id == native_ids.N_CTOR_REFERENCE_ERROR { return error_construct_impl(iso, 4, args) }
    if fn_id == native_ids.N_CTOR_EVAL_ERROR { return error_construct_impl(iso, 5, args) }
    if fn_id == native_ids.N_CTOR_URI_ERROR { return error_construct_impl(iso, 6, args) }
    if fn_id == native_ids.N_CTOR_AGGREGATE_ERROR { return aggregate_error_construct_impl(iso, args) }
    if fn_id == native_ids.N_CTOR_MAP { let m = map_new(iso, isolate.CLS_MAP); if m == 0 { return 0 } return map_ctor_init(iso, m, args, false) }
    if fn_id == native_ids.N_CTOR_SET { let m = map_new(iso, isolate.CLS_SET); if m == 0 { return 0 } return map_ctor_init(iso, m, args, true) }
    if fn_id == native_ids.N_CTOR_WEAK_MAP { let m = map_new(iso, isolate.CLS_WEAKMAP); if m == 0 { return 0 } return map_ctor_init(iso, m, args, false) }
    if fn_id == native_ids.N_CTOR_WEAK_SET { let m = map_new(iso, isolate.CLS_WEAKSET); if m == 0 { return 0 } return map_ctor_init(iso, m, args, true) }
    if fn_id == native_ids.N_CTOR_ARRAY_BUFFER {
        let n = to_int_arg(iso, args, 0, 0);
        if n < 0 { raise_builtin(iso, 2, "Invalid ArrayBuffer length"); return 0 }
        return ab_new(iso, n)
    }
    if fn_id == native_ids.N_CTOR_UINT8_ARRAY { return typed_construct(iso, TA_UINT8, args) }
    if fn_id == native_ids.N_CTOR_INT32_ARRAY { return typed_construct(iso, TA_INT32, args) }
    if fn_id == native_ids.N_CTOR_FLOAT64_ARRAY { return typed_construct(iso, TA_FLOAT64, args) }
    if fn_id == native_ids.N_CTOR_INT8_ARRAY { return typed_construct(iso, TA_INT8, args) }
    if fn_id == native_ids.N_CTOR_UINT8_CLAMPED_ARRAY { return typed_construct(iso, TA_UINT8C, args) }
    if fn_id == native_ids.N_CTOR_INT16_ARRAY { return typed_construct(iso, TA_INT16, args) }
    if fn_id == native_ids.N_CTOR_UINT16_ARRAY { return typed_construct(iso, TA_UINT16, args) }
    if fn_id == native_ids.N_CTOR_UINT32_ARRAY { return typed_construct(iso, TA_UINT32, args) }
    if fn_id == native_ids.N_CTOR_FLOAT32_ARRAY { return typed_construct(iso, TA_FLOAT32, args) }
    if fn_id == native_ids.N_CTOR_DATE { return date_object_new(iso, args) }
    if fn_id == native_ids.N_TEXT_ENCODER_CTOR || fn_id == native_ids.N_TEXT_DECODER_CTOR { return text_encoder_new(iso, fn_id == native_ids.N_TEXT_DECODER_CTOR) }
    if fn_id == native_ids.N_URL_CTOR { return url_construct(iso, args) }
    if fn_id == native_ids.N_URL_SEARCH_PARAMS_CTOR { return usp_construct(iso, args) }
    if fn_id == native_ids.N_HEADERS_CTOR { return headers_construct(iso, args) }
    if fn_id == native_ids.N_ABORT_CONTROLLER_CTOR { return abort_controller_new(iso) }
    if fn_id == native_ids.N_ABORT_SIGNAL_CTOR { return abort_signal_new(iso) }
    if fn_id == native_ids.N_CTOR_PROXY {
        let target = arg_at(iso, args, 0);
        let handler = arg_at(iso, args, 1);
        let tok = value.js_is_handle(target, value.TAG_OBJ) || value.js_is_handle(target, value.TAG_CLOSURE)
            || value.js_is_handle(target, value.TAG_ARR) || value.js_is_handle(target, value.TAG_PROMISE);
        let hok = value.js_is_handle(handler, value.TAG_OBJ) || value.js_is_handle(handler, value.TAG_CLOSURE)
            || value.js_is_handle(handler, value.TAG_ARR);
        if !tok || !hok { raise_builtin(iso, 1, "Cannot create proxy with a non-object as target or handler"); return 0 }
        let meta = isolate.alloc_arr(iso, 2);
        let _ = isolate.arr_push(iso, meta, target);
        let _ = isolate.arr_push(iso, meta, handler);
        let base_proto = isolate.intr_get(iso, isolate.INTR_OBJ_PROTO);
        if value.js_is_handle(target, value.TAG_OBJ) { let tp = isolate.obj_proto(iso, target); if value.js_is_handle(tp, value.TAG_OBJ) { base_proto = tp; } }
        else if value.js_is_handle(target, value.TAG_ARR) { base_proto = isolate.intr_get(iso, isolate.INTR_ARR_PROTO); }
        let pobj = isolate.alloc_obj_proto(iso, base_proto, isolate.CLS_PROXY);
        if pobj != 0 { isolate.obj_internal_set(iso, pobj, meta); }
        let _ = isolate.release_arr(iso, meta);
        return pobj
    }
    if fn_id == native_ids.N_CTOR_REGEXP { return regexp_new(iso, arg_at(iso, args, 0), arg_at(iso, args, 1)) }
    if fn_id == native_ids.N_CTOR_DATA_VIEW {
        let buf = arg_at(iso, args, 0);
        if !value.js_is_handle(buf, value.TAG_OBJ) || isolate.obj_class(iso, buf) != isolate.CLS_ARRAYBUFFER {
            raise_builtin(iso, 1, "First argument to DataView constructor must be an ArrayBuffer");
            return 0
        }
        let bytes = ab_bytes(iso, buf);
        let blen = isolate.arr_len(iso, bytes);
        let off = to_int_arg(iso, args, 1, 0);
        let dvlen = blen - off;
        let a2 = arg_at(iso, args, 2);
        if !value.js_is_undef(a2) { dvlen = to_int_arg(iso, args, 2, 0); }
        if off < 0 || dvlen < 0 || off + dvlen > blen { raise_builtin(iso, 2, "Invalid DataView length"); return 0 }
        let meta = isolate.alloc_arr(iso, 3);
        let _ = isolate.arr_push(iso, meta, buf);
        let _ = isolate.arr_push(iso, meta, value.js_int(off));
        let _ = isolate.arr_push(iso, meta, value.js_int(dvlen));
        let dv = isolate.alloc_obj_proto(iso, isolate.intr_get(iso, isolate.INTR_DATAVIEW_PROTO), isolate.CLS_DATAVIEW);
        isolate.obj_internal_set(iso, dv, meta);
        let _ = isolate.release_arr(iso, meta);
        return dv
    }
    if fn_id == native_ids.N_CTOR_FUNCTION {
        raise_builtin(iso, 1, "Function constructor is disabled in this sandbox");
        return 0
    }
    raise_builtin(iso, 1, "Constructor is not implemented");
    0
}
// --- Map / Set / WeakMap / WeakSet (slab-linked entry arrays) ---
def svz(iso: isolate.Isolate, a: long, b: long) noalloc -> bool {
    if ops.strict_eq(iso, a, b) { return true }
    if value.js_is_nan(a) && value.js_is_nan(b) { return true }
    false
}

def map_new(iso: isolate.Isolate, cls: long) noalloc -> long {
    let entries = isolate.alloc_arr(iso, 8);
    if entries == 0 { return 0 }
    let proto_slot = isolate.INTR_MAP_PROTO;
    if cls == isolate.CLS_SET { proto_slot = isolate.INTR_SET_PROTO; }
    else if cls == isolate.CLS_WEAKMAP { proto_slot = isolate.INTR_WEAKMAP_PROTO; }
    else if cls == isolate.CLS_WEAKSET { proto_slot = isolate.INTR_WEAKSET_PROTO; }
    let obj = isolate.alloc_obj_proto(iso, isolate.intr_get(iso, proto_slot), cls);
    if obj == 0 { let _ = isolate.release_arr(iso, entries); return 0 }
    isolate.obj_internal_set(iso, obj, entries);
    let _ = isolate.release_arr(iso, entries);
    obj
}

def set_entries_of(iso: isolate.Isolate, obj: long) noalloc -> long {
    if !value.js_is_handle(obj, value.TAG_OBJ) || isolate.obj_class(iso, obj) != isolate.CLS_SET { return 0 }
    map_entries_of(iso, obj)
}
def set_has_value(iso: isolate.Isolate, entries: long, val: long) noalloc -> bool {
    let n = isolate.arr_len(iso, entries);
    for i in 0..n {
        if svz(iso, isolate.arr_get(iso, entries, i), val) { return true }
    }
    false
}
def set_add_value(iso: isolate.Isolate, setobj: long, val: long) noalloc -> void {
    let entries = map_entries_of(iso, setobj);
    if !set_has_value(iso, entries, val) {
        let _ = isolate.arr_push(iso, entries, val);
    }
}
def other_entries(iso: isolate.Isolate, arg: long) noalloc -> long {
    if value.js_is_handle(arg, value.TAG_OBJ) {
        let cls = isolate.obj_class(iso, arg);
        if cls == isolate.CLS_SET || cls == isolate.CLS_MAP { return map_entries_of(iso, arg) }
    }
    if value.js_is_handle(arg, value.TAG_ARR) { return arg }
    0
}
def set_method_impl(iso: isolate.Isolate, this_val: long, args: long, which: long) noalloc -> long {
    let a = set_entries_of(iso, this_val);
    if a == 0 { raise_builtin(iso, 1, "Set method called on incompatible receiver"); return 0 }
    let arg = arg_at(iso, args, 0);
    let b = other_entries(iso, arg);
    if b == 0 { raise_builtin(iso, 1, "Set operation argument must be a set-like object"); return 0 }
    if which >= 4 {
        // subset / superset / disjoint: bool
        let na = isolate.arr_len(iso, a);
        let nb = isolate.arr_len(iso, b);
        if which == 4 { // isSubsetOf(other)
            for i in 0..na {
                let va = isolate.arr_get(iso, a, i);
                if !set_has_value(iso, b, va) { return value.js_bool(false) }
            }
            return value.js_bool(true)
        }
        if which == 5 { // isSupersetOf(other)
            for i in 0..nb {
                let vb = isolate.arr_get(iso, b, i);
                if !set_has_value(iso, a, vb) { return value.js_bool(false) }
            }
            return value.js_bool(true)
        }
        for i in 0..na {
            let va = isolate.arr_get(iso, a, i);
            if set_has_value(iso, b, va) { return value.js_bool(false) }
        }
        return value.js_bool(true)
    }
    let out = map_new(iso, isolate.CLS_SET);
    if out == 0 { raise_builtin(iso, 2, "out of memory"); return 0 }
    let na = isolate.arr_len(iso, a);
    let nb = isolate.arr_len(iso, b);
    if which == 0 { // union
        for i in 0..na { set_add_value(iso, out, isolate.arr_get(iso, a, i)); }
        for i in 0..nb { set_add_value(iso, out, isolate.arr_get(iso, b, i)); }
        return out
    }
    if which == 1 { // intersection
        for i in 0..na {
            let va = isolate.arr_get(iso, a, i);
            if set_has_value(iso, b, va) { set_add_value(iso, out, va); }
        }
        return out
    }
    if which == 2 { // difference
        for i in 0..na {
            let va = isolate.arr_get(iso, a, i);
            if !set_has_value(iso, b, va) { set_add_value(iso, out, va); }
        }
        return out
    }
    // symmetricDifference
    for i in 0..na {
        let va = isolate.arr_get(iso, a, i);
        if !set_has_value(iso, b, va) { set_add_value(iso, out, va); }
    }
    for i in 0..nb {
        let vb = isolate.arr_get(iso, b, i);
        if !set_has_value(iso, a, vb) { set_add_value(iso, out, vb); }
    }
    out
}
def map_pair_in_entries(iso: isolate.Isolate, entries: long, k: long, v: long) noalloc -> bool {
    let n = isolate.arr_len(iso, entries);
    for i in 0..n {
        let pair = isolate.arr_get(iso, entries, i);
        if svz(iso, isolate.arr_get(iso, pair, 0), k) && svz(iso, isolate.arr_get(iso, pair, 1), v) { return true }
    }
    false
}
def map_method_impl(iso: isolate.Isolate, this_val: long, args: long, which: long) noalloc -> long {
    if !value.js_is_handle(this_val, value.TAG_OBJ) || isolate.obj_class(iso, this_val) != isolate.CLS_MAP {
        raise_builtin(iso, 1, "Map method called on incompatible receiver"); return 0
    }
    let a = map_entries_of(iso, this_val);
    let arg = arg_at(iso, args, 0);
    let b = 0;
    if value.js_is_handle(arg, value.TAG_OBJ) && isolate.obj_class(iso, arg) == isolate.CLS_MAP { b = map_entries_of(iso, arg); }
    if b == 0 { raise_builtin(iso, 1, "Map operation argument must be a Map"); return 0 }
    let na = isolate.arr_len(iso, a);
    let nb = isolate.arr_len(iso, b);
    if which >= 4 {
        if which == 4 {
            for i in 0..na {
                let p = isolate.arr_get(iso, a, i);
                let k = isolate.arr_get(iso, p, 0); let v = isolate.arr_get(iso, p, 1);
                if !(map_has_entry(iso, arg, k) && svz(iso, map_get_entry(iso, arg, k), v)) { return value.js_bool(false) }
            }
            return value.js_bool(true)
        }
        if which == 5 {
            for i in 0..nb {
                let p = isolate.arr_get(iso, b, i);
                let k = isolate.arr_get(iso, p, 0); let v = isolate.arr_get(iso, p, 1);
                if !(map_has_entry(iso, this_val, k) && svz(iso, map_get_entry(iso, this_val, k), v)) { return value.js_bool(false) }
            }
            return value.js_bool(true)
        }
        for i in 0..na {
            let p = isolate.arr_get(iso, a, i);
            let k = isolate.arr_get(iso, p, 0); let v = isolate.arr_get(iso, p, 1);
            if map_has_entry(iso, arg, k) && svz(iso, map_get_entry(iso, arg, k), v) { return value.js_bool(false) }
        }
        return value.js_bool(true)
    }
    let out = map_new(iso, isolate.CLS_MAP);
    if out == 0 { raise_builtin(iso, 2, "out of memory"); return 0 }
    if which == 0 { // union
        for i in 0..na {
            let p = isolate.arr_get(iso, a, i);
            let _ = map_set_entry(iso, out, isolate.arr_get(iso, p, 0), isolate.arr_get(iso, p, 1));
        }
        for i in 0..nb {
            let p = isolate.arr_get(iso, b, i);
            let _ = map_set_entry(iso, out, isolate.arr_get(iso, p, 0), isolate.arr_get(iso, p, 1));
        }
        return out
    }
    if which == 1 { // intersection
        for i in 0..na {
            let p = isolate.arr_get(iso, a, i);
            let k = isolate.arr_get(iso, p, 0); let v = isolate.arr_get(iso, p, 1);
            if map_has_entry(iso, arg, k) && svz(iso, map_get_entry(iso, arg, k), v) { let _ = map_set_entry(iso, out, k, v); }
        }
        return out
    }
    if which == 2 { // difference
        for i in 0..na {
            let p = isolate.arr_get(iso, a, i);
            let k = isolate.arr_get(iso, p, 0); let v = isolate.arr_get(iso, p, 1);
            if !(map_has_entry(iso, arg, k) && svz(iso, map_get_entry(iso, arg, k), v)) { let _ = map_set_entry(iso, out, k, v); }
        }
        return out
    }
    // symmetricDifference
    for i in 0..na {
        let p = isolate.arr_get(iso, a, i);
        let k = isolate.arr_get(iso, p, 0); let v = isolate.arr_get(iso, p, 1);
        if !(map_has_entry(iso, arg, k) && svz(iso, map_get_entry(iso, arg, k), v)) { let _ = map_set_entry(iso, out, k, v); }
    }
    for i in 0..nb {
        let p = isolate.arr_get(iso, b, i);
        let k = isolate.arr_get(iso, p, 0); let v = isolate.arr_get(iso, p, 1);
        if !(map_has_entry(iso, this_val, k) && svz(iso, map_get_entry(iso, this_val, k), v)) { let _ = map_set_entry(iso, out, k, v); }
    }
    out
}

def map_entries_of(iso: isolate.Isolate, obj: long) noalloc -> long {
    let e = isolate.obj_internal_get(iso, obj);
    if value.js_is_handle(e, value.TAG_ARR) { return e }
    0
}

def map_find_entry(iso: isolate.Isolate, entries: long, key: long) noalloc -> long {
    let n = isolate.arr_len(iso, entries);
    for i in 0..n {
        let pair = isolate.arr_get(iso, entries, i);
        if value.js_is_handle(pair, value.TAG_ARR) {
            if svz(iso, isolate.arr_get(iso, pair, 0), key) { return i }
        }
    }
    return -1
}

def map_set_entry(iso: isolate.Isolate, obj: long, key: long, val: long) noalloc -> long {
    let entries = map_entries_of(iso, obj);
    if entries == 0 { raise_builtin(iso, 1, "Map method called on incompatible receiver"); return 0 }
    let idx = map_find_entry(iso, entries, key);
    if idx >= 0 {
        let pair = isolate.arr_get(iso, entries, idx);
        let _ = isolate.arr_set(iso, pair, 1, val);
    } else {
        let pair = isolate.alloc_arr(iso, 2);
        let _ = isolate.arr_push(iso, pair, key);
        let _ = isolate.arr_push(iso, pair, val);
        let _ = isolate.arr_push(iso, entries, pair);
        let _ = isolate.release_arr(iso, pair);
    }
    obj
}

def map_get_entry(iso: isolate.Isolate, obj: long, key: long) noalloc -> long {
    let entries = map_entries_of(iso, obj);
    if entries == 0 { return value.js_undef() }
    let idx = map_find_entry(iso, entries, key);
    if idx < 0 { return value.js_undef() }
    isolate.arr_get(iso, isolate.arr_get(iso, entries, idx), 1)
}

def map_has_entry(iso: isolate.Isolate, obj: long, key: long) noalloc -> bool {
    let entries = map_entries_of(iso, obj);
    if entries == 0 { return false }
    map_find_entry(iso, entries, key) >= 0
}

def map_delete_entry(iso: isolate.Isolate, obj: long, key: long) noalloc -> bool {
    let entries = map_entries_of(iso, obj);
    if entries == 0 { return false }
    let idx = map_find_entry(iso, entries, key);
    if idx < 0 { return false }
    let n = isolate.arr_len(iso, entries);
    for i in idx..(n - 1) {
        let _ = isolate.arr_set(iso, entries, i, isolate.arr_get(iso, entries, i + 1));
    }
    let _ = isolate.arr_set_len(iso, entries, n - 1);
    true
}

def map_clear(iso: isolate.Isolate, obj: long) noalloc -> long {
    let entries = map_entries_of(iso, obj);
    if entries != 0 { let _ = isolate.arr_set_len(iso, entries, 0); }
    value.js_undef()
}

def map_size_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let entries = map_entries_of(iso, this_val);
    if entries == 0 { return value.js_from_int(0) }
    value.js_from_int(isolate.arr_len(iso, entries))
}

def map_snapshot(iso: isolate.Isolate, obj: long, kind: long) noalloc -> long {
    // kind 0=keys, 1=values, 2=entries pairs
    let entries = map_entries_of(iso, obj);
    let out = isolate.alloc_arr(iso, 8);
    if entries == 0 { return out }
    let n = isolate.arr_len(iso, entries);
    for i in 0..n {
        let pair = isolate.arr_get(iso, entries, i);
        if kind == 0 { let _ = isolate.arr_push(iso, out, isolate.arr_get(iso, pair, 0)); }
        else if kind == 1 { let _ = isolate.arr_push(iso, out, isolate.arr_get(iso, pair, 1)); }
        else { let _ = isolate.arr_push(iso, out, pair); }
    }
    out
}

def set_snapshot(iso: isolate.Isolate, obj: long, kind: long) noalloc -> long {
    // kind 0=values/keys, 2=entries
    let entries = map_entries_of(iso, obj);
    let out = isolate.alloc_arr(iso, 8);
    if entries == 0 { return out }
    let n = isolate.arr_len(iso, entries);
    for i in 0..n {
        let v = isolate.arr_get(iso, entries, i);
        if kind == 0 { let _ = isolate.arr_push(iso, out, v); }
        else {
            let pair = isolate.alloc_arr(iso, 2);
            let _ = isolate.arr_push(iso, pair, v);
            let _ = isolate.arr_push(iso, pair, v);
            let _ = isolate.arr_push(iso, out, pair);
            let _ = isolate.release_arr(iso, pair);
        }
    }
    out
}

def set_add_impl(iso: isolate.Isolate, obj: long, val: long) noalloc -> long {
    let entries = map_entries_of(iso, obj);
    if entries == 0 { raise_builtin(iso, 1, "Set method called on incompatible receiver"); return 0 }
    let n = isolate.arr_len(iso, entries);
    for i in 0..n { if svz(iso, isolate.arr_get(iso, entries, i), val) { return obj } }
    let _ = isolate.arr_push(iso, entries, val);
    obj
}

def set_has_impl(iso: isolate.Isolate, obj: long, val: long) noalloc -> long {
    let entries = map_entries_of(iso, obj);
    if entries == 0 { return value.js_bool(false) }
    let n = isolate.arr_len(iso, entries);
    for i in 0..n { if svz(iso, isolate.arr_get(iso, entries, i), val) { return value.js_bool(true) } }
    value.js_bool(false)
}

def set_delete_impl(iso: isolate.Isolate, obj: long, val: long) noalloc -> long {
    let entries = map_entries_of(iso, obj);
    if entries == 0 { return value.js_bool(false) }
    let n = isolate.arr_len(iso, entries);
    for i in 0..n {
        if svz(iso, isolate.arr_get(iso, entries, i), val) {
            let j = i;
            while j < n - 1 {
                let _ = isolate.arr_set(iso, entries, j, isolate.arr_get(iso, entries, j + 1));
                j++;
            }
            let _ = isolate.arr_set_len(iso, entries, n - 1);
            return value.js_bool(true)
        }
    }
    value.js_bool(false)
}

def weak_key_ok(v: long) noalloc -> bool {
    value.js_is_handle(v, value.TAG_OBJ) || value.js_is_handle(v, value.TAG_CLOSURE) || value.js_is_symbol(v)
}
def map_ctor_init(iso: isolate.Isolate, obj: long, args: long, is_set: bool) noalloc -> long {
    let init = arg_at(iso, args, 0);
    if value.js_is_null(init) || value.js_is_undef(init) { return obj }
    let cls = isolate.obj_class(iso, obj);
    let is_weak = cls == isolate.CLS_WEAKMAP || cls == isolate.CLS_WEAKSET;
    if value.js_is_handle(init, value.TAG_ARR) {
        let n = isolate.arr_len(iso, init);
        for i in 0..n {
            let item = isolate.arr_get(iso, init, i);
            let key = is_set ? item : (value.js_is_handle(item, value.TAG_ARR) ? isolate.arr_get(iso, item, 0) : value.js_undef());
            if is_weak && !weak_key_ok(key) {
                raise_builtin(iso, 1, "Invalid value used as weak collection key");
                return obj
            }
            if is_set { let _ = set_add_impl(iso, obj, item); }
            else if value.js_is_handle(item, value.TAG_ARR) {
                let _ = map_set_entry(iso, obj, key, isolate.arr_get(iso, item, 1));
            }
        }
    }
    obj
}

// --- ArrayBuffer / DataView / TypedArray ---
def ta_elem_size(kind: long) noalloc -> long {
    if kind == TA_INT8 || kind == TA_UINT8 || kind == TA_UINT8C { return 1 }
    if kind == TA_INT16 || kind == TA_UINT16 { return 2 }
    if kind == TA_INT32 || kind == TA_UINT32 || kind == TA_FLOAT32 { return 4 }
    8
}

def f32_bits_from_f64(f: float) noalloc -> long {
    let bits = math.fbits(f);
    let sign = (bits >> 63) & 1;
    let exp = (bits >> 52) & 0x7ff;
    let frac = bits & 0xfffffffffffff;
    if exp == 0x7ff {
        if frac != 0 { return (sign << 31) | 0x7fc00000 }
        return (sign << 31) | 0x7f800000
    }
    if exp == 0 && frac == 0 { return sign << 31 }
    let e = exp - 1023 + 127;
    let sig = (1 << 52) | frac;
    if e >= 255 { return (sign << 31) | 0x7f800000 }
    if e <= 0 {
        let sh = 29 + (1 - e);
        if sh >= 63 { return sign << 31 }
        let q = sig >> sh;
        let rem = sig & ((1 << sh) - 1);
        let half = 1 << (sh - 1);
        if rem > half || (rem == half && (q & 1) != 0) { q++; }
        if q >= (1 << 23) { return (sign << 31) | (1 << 23) | (q & 0x7fffff) }
        return (sign << 31) | q
    }
    let q = sig >> 29;
    let rem = sig & ((1 << 29) - 1);
    let half = 1 << 28;
    if rem > half || (rem == half && (q & 1) != 0) { q++; }
    if q >= (1 << 24) { q = q >> 1; e++; }
    if e >= 255 { return (sign << 31) | 0x7f800000 }
    return (sign << 31) | (e << 23) | (q & 0x7fffff)
}

def f64_from_f32_bits(bits: long) noalloc -> float {
    let sign = (bits >> 31) & 1;
    let exp = (bits >> 23) & 0xff;
    let frac = bits & 0x7fffff;
    if exp == 0xff {
        if frac != 0 { return math.bitsf((sign << 63) | 0x7ff8000000000000) }
        return math.bitsf((sign << 63) | 0x7ff0000000000000)
    }
    if exp == 0 {
        if frac == 0 { return math.bitsf(sign << 63) }
        let e = -126;
        let m = frac;
        while (m & 0x800000) == 0 { m = m << 1; e--; }
        m = m & 0x7fffff;
        let exp64 = e + 1023;
        return math.bitsf((sign << 63) | (exp64 << 52) | (m << 29))
    }
    let exp64 = exp - 127 + 1023;
    math.bitsf((sign << 63) | (exp64 << 52) | (frac << 29))
}

def ab_new(iso: isolate.Isolate, n: long) noalloc -> long {
    if n < 0 || n > 1073741824 { raise_builtin(iso, 2, "Invalid ArrayBuffer length"); return 0 }
    let bytes = isolate.alloc_arr(iso, n < 8 ? 8 : n);
    if bytes == 0 { return 0 }
    let _ = isolate.arr_set_len(iso, bytes, n);
    let obj = isolate.alloc_obj_proto(iso, isolate.intr_get(iso, isolate.INTR_AB_PROTO), isolate.CLS_ARRAYBUFFER);
    if obj == 0 { let _ = isolate.release_arr(iso, bytes); return 0 }
    isolate.obj_internal_set(iso, obj, bytes);
    let _ = isolate.release_arr(iso, bytes);
    obj
}

def ab_bytes(iso: isolate.Isolate, buf: long) noalloc -> long {
    if !value.js_is_handle(buf, value.TAG_OBJ) { return 0 }
    if isolate.obj_class(iso, buf) != isolate.CLS_ARRAYBUFFER { return 0 }
    let b = isolate.obj_internal_get(iso, buf);
    if value.js_is_handle(b, value.TAG_ARR) { return b }
    0
}

def ta_meta(iso: isolate.Isolate, obj: long) noalloc -> long {
    if !value.js_is_handle(obj, value.TAG_OBJ) { return 0 }
    if isolate.obj_class(iso, obj) != isolate.CLS_TYPED_ARRAY { return 0 }
    let m = isolate.obj_internal_get(iso, obj);
    if value.js_is_handle(m, value.TAG_ARR) && isolate.arr_len(iso, m) >= 4 { return m }
    0
}

def bytes_read_u(iso: isolate.Isolate, bytes: long, off: long, n: long) noalloc -> long {
    let u = 0;
    for i in 0..n {
        let b = value.js_as_int(isolate.arr_get(iso, bytes, off + i)) & 0xff;
        u = u | (b << (i * 8));
    }
    u
}

def bytes_write_u(iso: isolate.Isolate, bytes: long, off: long, n: long, v: long) noalloc -> void {
    for i in 0..n {
        let b = (v >> (i * 8)) & 0xff;
        let _ = isolate.arr_set(iso, bytes, off + i, value.js_from_int(b));
    }
}

def ta_read_index(iso: isolate.Isolate, obj: long, idx: long) noalloc -> long {
    let m = ta_meta(iso, obj);
    if m == 0 { return 0 }
    let len = value.js_as_int(isolate.arr_get(iso, m, 2));
    if idx < 0 || idx >= len { return value.js_undef() }
    let buf = isolate.arr_get(iso, m, 0);
    let off = value.js_as_int(isolate.arr_get(iso, m, 1));
    let kind = value.js_as_int(isolate.arr_get(iso, m, 3));
    let es = ta_elem_size(kind);
    let bytes = ab_bytes(iso, buf);
    if bytes == 0 { return value.js_undef() }
    let boff = off + idx * es;
    if kind == TA_INT8 {
        let u = bytes_read_u(iso, bytes, boff, 1) & 0xff;
        return value.js_from_int(u >= 128 ? u - 256 : u)
    }
    if kind == TA_UINT8 || kind == TA_UINT8C { return value.js_from_int(bytes_read_u(iso, bytes, boff, 1) & 0xff) }
    if kind == TA_INT16 {
        let u = bytes_read_u(iso, bytes, boff, 2) & 0xffff;
        return value.js_from_int(u >= 32768 ? u - 65536 : u)
    }
    if kind == TA_UINT16 { return value.js_from_int(bytes_read_u(iso, bytes, boff, 2) & 0xffff) }
    if kind == TA_INT32 {
        let u = bytes_read_u(iso, bytes, boff, 4) & 0xffffffff;
        return value.js_from_int(u >= 2147483648 ? u - 4294967296 : u)
    }
    if kind == TA_UINT32 { return value.js_from_int(bytes_read_u(iso, bytes, boff, 4)) }
    if kind == TA_FLOAT32 {
        let u = bytes_read_u(iso, bytes, boff, 4);
        return value.js_number(f64_from_f32_bits(u))
    }
    if kind == TA_FLOAT64 {
        let u = bytes_read_u(iso, bytes, boff, 8);
        return value.js_number(math.bitsf(u))
    }
    value.js_undef()
}

def ta_write_index(iso: isolate.Isolate, obj: long, idx: long, val: long) noalloc -> bool {
    let m = ta_meta(iso, obj);
    if m == 0 { return false }
    let len = value.js_as_int(isolate.arr_get(iso, m, 2));
    if idx < 0 || idx >= len { return true }
    let buf = isolate.arr_get(iso, m, 0);
    let off = value.js_as_int(isolate.arr_get(iso, m, 1));
    let kind = value.js_as_int(isolate.arr_get(iso, m, 3));
    let es = ta_elem_size(kind);
    let bytes = ab_bytes(iso, buf);
    if bytes == 0 { return false }
    let boff = off + idx * es;
    let f = value.js_to_f64(to_num_val(iso, val));
    if kind == TA_INT8 || kind == TA_UINT8 || kind == TA_UINT8C {
        let iv = 0;
        if kind == TA_UINT8C {
            if math.is_nan(f) || f <= 0.0 { iv = 0; }
            else if f >= 255.0 { iv = 255; }
            else {
                let fl = math.floor(f);
                let diff = f - fl;
                if diff > 0.5 { iv = fl as long + 1; }
                else if diff < 0.5 { iv = fl as long; }
                else { iv = ((fl as long) & 1) == 0 ? fl as long : fl as long + 1; }
            }
        } else {
            if math.is_nan(f) || !math.is_finite(f) { iv = 0; }
            else { iv = (math.trunc(f) as long) & 0xff; }
            if kind == TA_INT8 && iv >= 128 { iv = iv - 256; }
        }
        bytes_write_u(iso, bytes, boff, 1, iv);
    } else if kind == TA_INT16 || kind == TA_UINT16 {
        let iv = math.is_nan(f) || !math.is_finite(f) ? 0 : (math.trunc(f) as long) & 0xffff;
        bytes_write_u(iso, bytes, boff, 2, iv);
    } else if kind == TA_INT32 || kind == TA_UINT32 {
        let iv = math.is_nan(f) || !math.is_finite(f) ? 0 : (math.trunc(f) as long) & 0xffffffff;
        bytes_write_u(iso, bytes, boff, 4, iv);
    } else if kind == TA_FLOAT32 {
        bytes_write_u(iso, bytes, boff, 4, f32_bits_from_f64(f));
    } else if kind == TA_FLOAT64 {
        bytes_write_u(iso, bytes, boff, 8, math.fbits(f));
    }
    true
}

def typed_new_view(iso: isolate.Isolate, buf: long, byte_off: long, length: long, kind: long) noalloc -> long {
    let meta = isolate.alloc_arr(iso, 4);
    if meta == 0 { return 0 }
    let _ = isolate.arr_push(iso, meta, buf);
    let _ = isolate.arr_push(iso, meta, value.js_int(byte_off));
    let _ = isolate.arr_push(iso, meta, value.js_int(length));
    let _ = isolate.arr_push(iso, meta, value.js_int(kind));
    let kind_proto = isolate.intr_get(iso, 106 + kind);
    if kind_proto == 0 { kind_proto = isolate.intr_get(iso, isolate.INTR_TYPED_PROTO); }
    let obj = isolate.alloc_obj_proto(iso, kind_proto, isolate.CLS_TYPED_ARRAY);
    if obj == 0 { let _ = isolate.release_arr(iso, meta); return 0 }
    isolate.obj_internal_set(iso, obj, meta);
    let _ = isolate.release_arr(iso, meta);
    obj
}

def typed_construct(iso: isolate.Isolate, kind: long, args: long) noalloc -> long {
    let es = ta_elem_size(kind);
    let a0 = arg_at(iso, args, 0);
    let a1 = arg_at(iso, args, 1);
    let a2 = arg_at(iso, args, 2);
    if value.js_is_handle(a0, value.TAG_OBJ) && isolate.obj_class(iso, a0) == isolate.CLS_ARRAYBUFFER {
        let bytes = ab_bytes(iso, a0);
        if bytes == 0 { return 0 }
        let blen = isolate.arr_len(iso, bytes);
        let off = value.js_is_undef(a1) ? 0 : to_int_arg(iso, args, 1, 0);
        if off < 0 || off % es != 0 || off > blen { raise_builtin(iso, 2, "Invalid typed array offset"); return 0 }
        let len = value.js_is_undef(a2) ? ((blen - off) / es) : to_int_arg(iso, args, 2, 0);
        if len < 0 || off + len * es > blen { raise_builtin(iso, 2, "Invalid typed array length"); return 0 }
        return typed_new_view(iso, a0, off, len, kind)
    }
    if value.js_is_number(a0) {
        let f = value.js_to_f64(to_num_val(iso, a0));
        if math.is_nan(f) || f < 0.0 { let buf0 = ab_new(iso, 0); return typed_new_view(iso, buf0, 0, 0, kind) }
        let len = math.trunc(f) as long;
        let buf = ab_new(iso, len * es);
        if buf == 0 { return 0 }
        return typed_new_view(iso, buf, 0, len, kind)
    }
    if value.js_is_undef(a0) || value.js_is_null(a0) {
        let buf = ab_new(iso, 0);
        return typed_new_view(iso, buf, 0, 0, kind)
    }
    // Array / array-like / string (iterables of objects are handled through Array.from by callers if needed).
    let src_len = 0;
    if value.js_is_handle(a0, value.TAG_ARR) { src_len = isolate.arr_len(iso, a0); }
    else if value.js_is_handle(a0, value.TAG_STR) { src_len = isolate.str_u16_len(iso, a0); }
    else if value.js_is_handle(a0, value.TAG_OBJ) {
        let lv = vm_prop_borrowed(iso, a0, isolate.intern_atom_str(iso, "length"));
        if value.js_is_number(lv) { src_len = math.trunc(value.js_to_f64(lv)) as long; }
    }
    let buf = ab_new(iso, src_len * es);
    if buf == 0 { return 0 }
    let ta = typed_new_view(iso, buf, 0, src_len, kind);
    if ta == 0 { return 0 }
    for i in 0..src_len {
        let v = value.js_undef();
        if value.js_is_handle(a0, value.TAG_ARR) { v = isolate.arr_get(iso, a0, i); }
        else if value.js_is_handle(a0, value.TAG_STR) { v = value.js_from_int(isolate.str_char_code_at(iso, a0, i)); }
        else {
            let k = ops.format_number_to_slab(iso, value.js_from_int(i));
            let key = isolate.key_from_string_handle(iso, k);
            let _ = isolate.release_str(iso, k);
            v = vm_prop_borrowed(iso, a0, key);
        }
        let _ = ta_write_index(iso, ta, i, v);
    }
    ta
}

def vm_prop_borrowed(iso: isolate.Isolate, obj: long, key: long) noalloc -> long {
    isolate.obj_get_prop(iso, obj, key)
}

def typed_length_get(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    if value.js_is_handle(this_val, value.TAG_OBJ) {
        let cls = isolate.obj_class(iso, this_val);
        if cls == isolate.CLS_ARRAYBUFFER {
            let b = ab_bytes(iso, this_val);
            return value.js_from_int(b != 0 ? isolate.arr_len(iso, b) : 0)
        }
        if cls == isolate.CLS_TYPED_ARRAY {
            let m = ta_meta(iso, this_val);
            return m != 0 ? isolate.arr_get(iso, m, 2) : value.js_from_int(0)
        }
        if cls == isolate.CLS_DATAVIEW {
            let m = isolate.obj_internal_get(iso, this_val);
            if value.js_is_handle(m, value.TAG_ARR) && isolate.arr_len(iso, m) >= 3 { return isolate.arr_get(iso, m, 2) }
        }
    }
    value.js_from_int(0)
}

def typed_bytelength_get(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    if value.js_is_handle(this_val, value.TAG_OBJ) {
        let cls = isolate.obj_class(iso, this_val);
        if cls == isolate.CLS_ARRAYBUFFER { return typed_length_get(iso, this_val, args) }
        if cls == isolate.CLS_TYPED_ARRAY {
            let m = ta_meta(iso, this_val);
            if m == 0 { return value.js_from_int(0) }
            let len = value.js_as_int(isolate.arr_get(iso, m, 2));
            let kind = value.js_as_int(isolate.arr_get(iso, m, 3));
            return value.js_from_int(len * ta_elem_size(kind))
        }
        if cls == isolate.CLS_DATAVIEW {
            let m = isolate.obj_internal_get(iso, this_val);
            if value.js_is_handle(m, value.TAG_ARR) && isolate.arr_len(iso, m) >= 3 { return isolate.arr_get(iso, m, 2) }
        }
    }
    value.js_from_int(0)
}

def typed_byteoffset_get(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    if value.js_is_handle(this_val, value.TAG_OBJ) {
        if isolate.obj_class(iso, this_val) == isolate.CLS_TYPED_ARRAY {
            let m = ta_meta(iso, this_val);
            if m != 0 { return isolate.arr_get(iso, m, 1) }
        }
        if isolate.obj_class(iso, this_val) == isolate.CLS_DATAVIEW {
            let m = isolate.obj_internal_get(iso, this_val);
            if value.js_is_handle(m, value.TAG_ARR) && isolate.arr_len(iso, m) >= 2 { return isolate.arr_get(iso, m, 1) }
        }
    }
    value.js_from_int(0)
}

def typed_buffer_get(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    if value.js_is_handle(this_val, value.TAG_OBJ) {
        if isolate.obj_class(iso, this_val) == isolate.CLS_TYPED_ARRAY {
            let m = ta_meta(iso, this_val);
            if m != 0 { return isolate.arr_get(iso, m, 0) }
        }
        if isolate.obj_class(iso, this_val) == isolate.CLS_DATAVIEW {
            let m = isolate.obj_internal_get(iso, this_val);
            if value.js_is_handle(m, value.TAG_ARR) && isolate.arr_len(iso, m) >= 1 { return isolate.arr_get(iso, m, 0) }
        }
    }
    value.js_undef()
}

def typed_set_method(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let m = ta_meta(iso, this_val);
    if m == 0 { raise_builtin(iso, 1, "Not a TypedArray"); return 0 }
    let src = arg_at(iso, args, 0);
    let off = to_int_arg(iso, args, 1, 0);
    let len = value.js_as_int(isolate.arr_get(iso, m, 2));
    let sn = 0;
    if value.js_is_handle(src, value.TAG_ARR) { sn = isolate.arr_len(iso, src); }
    else if ta_meta(iso, src) != 0 { let sm = ta_meta(iso, src); sn = value.js_as_int(isolate.arr_get(iso, sm, 2)); }
    else if value.js_is_handle(src, value.TAG_OBJ) {
        let lv = vm_prop_borrowed(iso, src, isolate.intern_atom_str(iso, "length"));
        if value.js_is_number(lv) { sn = value.js_to_f64(lv) as long; }
    }
    if off < 0 || off + sn > len { raise_builtin(iso, 2, "offset is out of bounds"); return 0 }
    for i in 0..sn {
        let v = value.js_undef();
        if value.js_is_handle(src, value.TAG_ARR) { v = isolate.arr_get(iso, src, i); }
        else if ta_meta(iso, src) != 0 { v = ta_read_index(iso, src, i); }
        else {
            let k = ops.format_number_to_slab(iso, value.js_from_int(i));
            let key = isolate.key_from_string_handle(iso, k);
            let _ = isolate.release_str(iso, k);
            v = vm_prop_borrowed(iso, src, key);
        }
        let _ = ta_write_index(iso, this_val, off + i, v);
    }
    value.js_undef()
}

def typed_subarray_method(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let m = ta_meta(iso, this_val);
    if m == 0 { raise_builtin(iso, 1, "Not a TypedArray"); return 0 }
    let len = value.js_as_int(isolate.arr_get(iso, m, 2));
    let kind = value.js_as_int(isolate.arr_get(iso, m, 3));
    let es = ta_elem_size(kind);
    let begin = to_int_arg(iso, args, 0, 0);
    if begin < 0 { begin = len + begin; if begin < 0 { begin = 0; } }
    if begin > len { begin = len; }
    let end = len;
    let av = arg_at(iso, args, 1);
    if !value.js_is_undef(av) { end = to_int_arg(iso, args, 1, len); if end < 0 { end = len + end; if end < 0 { end = 0; } } if end > len { end = len; } }
    if end < begin { end = begin; }
    let off = value.js_as_int(isolate.arr_get(iso, m, 1)) + begin * es;
    typed_new_view(iso, isolate.arr_get(iso, m, 0), off, end - begin, kind)
}

def typed_slice_method(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    if value.js_is_handle(this_val, value.TAG_OBJ) && isolate.obj_class(iso, this_val) == isolate.CLS_ARRAYBUFFER {
        let bytes = ab_bytes(iso, this_val);
        let blen = isolate.arr_len(iso, bytes);
        let begin = to_int_arg(iso, args, 0, 0);
        if begin < 0 { begin = blen + begin; if begin < 0 { begin = 0; } }
        if begin > blen { begin = blen; }
        let end = blen;
        let av = arg_at(iso, args, 1);
        if !value.js_is_undef(av) { end = to_int_arg(iso, args, 1, blen); if end < 0 { end = blen + end; if end < 0 { end = 0; } } if end > blen { end = blen; } }
        if end < begin { end = begin; }
        let out = ab_new(iso, end - begin);
        let ob = ab_bytes(iso, out);
        for i in 0..(end - begin) { let _ = isolate.arr_set(iso, ob, i, isolate.arr_get(iso, bytes, begin + i)); }
        return out
    }
    let m = ta_meta(iso, this_val);
    if m == 0 { raise_builtin(iso, 1, "Not a TypedArray"); return 0 }
    let len = value.js_as_int(isolate.arr_get(iso, m, 2));
    let kind = value.js_as_int(isolate.arr_get(iso, m, 3));
    let begin = to_int_arg(iso, args, 0, 0);
    if begin < 0 { begin = len + begin; if begin < 0 { begin = 0; } }
    if begin > len { begin = len; }
    let end = len;
    let av = arg_at(iso, args, 1);
    if !value.js_is_undef(av) { end = to_int_arg(iso, args, 1, len); if end < 0 { end = len + end; if end < 0 { end = 0; } } if end > len { end = len; } }
    if end < begin { end = begin; }
    let es = ta_elem_size(kind);
    let out = typed_new_view(iso, ab_new(iso, (end - begin) * es), 0, end - begin, kind);
    for i in 0..(end - begin) { let _ = ta_write_index(iso, out, i, ta_read_index(iso, this_val, begin + i)); }
    out
}

def typed_fill_method(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let m = ta_meta(iso, this_val);
    if m == 0 { return this_val }
    let len = value.js_as_int(isolate.arr_get(iso, m, 2));
    let val = arg_at(iso, args, 0);
    let start = to_int_arg(iso, args, 1, 0);
    if start < 0 { start = len + start; if start < 0 { start = 0; } }
    if start > len { start = len; }
    let end = len;
    let ev = arg_at(iso, args, 2);
    if !value.js_is_undef(ev) { end = to_int_arg(iso, args, 2, len); if end < 0 { end = len + end; if end < 0 { end = 0; } } if end > len { end = len; } }
    for i in start..end { let _ = ta_write_index(iso, this_val, i, val); }
    this_val
}

def typed_snapshot_array(iso: isolate.Isolate, ta: long) noalloc -> long {
    let m = ta_meta(iso, ta);
    let out = isolate.alloc_arr(iso, 8);
    if m == 0 { return out }
    let len = value.js_as_int(isolate.arr_get(iso, m, 2));
    for i in 0..len { let _ = isolate.arr_push(iso, out, ta_read_index(iso, ta, i)); }
    out
}
def typed_from_values(iso: isolate.Isolate, template: long, vals: long) noalloc -> long {
    let m = ta_meta(iso, template);
    if m == 0 { return 0 }
    let kind = value.js_as_int(isolate.arr_get(iso, m, 3));
    let len = isolate.arr_len(iso, vals);
    let es = ta_elem_size(kind);
    let buf = ab_new(iso, len * es);
    let out = typed_new_view(iso, buf, 0, len, kind);
    for i in 0..len { let _ = ta_write_index(iso, out, i, isolate.arr_get(iso, vals, i)); }
    out
}

def u8_require_meta(iso: isolate.Isolate, v: long) noalloc -> long {
    let m = ta_meta(iso, v);
    if m == 0 || value.js_as_int(isolate.arr_get(iso, m, 3)) != TA_UINT8 {
        raise_builtin(iso, 1, "Not a Uint8Array");
        return 0
    }
    m
}

def u8_is_ws(c: long) noalloc -> bool {
    c == 9 || c == 10 || c == 12 || c == 13 || c == 32
}

def b64_digit_val(c: long, url: bool) noalloc -> long {
    if c >= 65 && c <= 90 { return c - 65 }
    if c >= 97 && c <= 122 { return c - 97 + 26 }
    if c >= 48 && c <= 57 { return c - 48 + 52 }
    if url {
        if c == 45 { return 62 }
        if c == 95 { return 63 }
    } else {
        if c == 43 { return 62 }
        if c == 47 { return 63 }
    }
    return -1
}

def b64_digit_char(v: long, url: bool) noalloc -> long {
    if v < 26 { return 65 + v }
    if v < 52 { return 97 + v - 26 }
    if v < 62 { return 48 + v - 52 }
    if v == 62 { return url ? 45 : 43 }
    return url ? 95 : 47
}

def u8_hex_digit_val(c: long) noalloc -> long {
    if c >= 48 && c <= 57 { return c - 48 }
    if c >= 65 && c <= 70 { return c - 55 }
    if c >= 97 && c <= 102 { return c - 87 }
    return -1
}

def u8_hex_digit_char(v: long) noalloc -> long {
    if v < 10 { return 48 + v }
    87 + v
}

def u8_b64_decode_opts(iso: isolate.Isolate, opt: long) noalloc -> long {
    if value.js_is_undef(opt) { return 0 }
    if !value.js_is_handle(opt, value.TAG_OBJ) {
        raise_builtin(iso, 1, "options must be an object");
        return -1
    }
    let alpha = 0;
    let av = isolate.obj_get_prop(iso, opt, isolate.intern_atom_str(iso, "alphabet"));
    if !value.js_is_undef(av) {
        if !value.js_is_handle(av, value.TAG_STR) { raise_builtin(iso, 1, "Invalid alphabet"); return -1 }
        if isolate.str_eq(iso, av, sval(iso, "base64url")) { alpha = 1; }
        else if isolate.str_eq(iso, av, sval(iso, "base64")) { alpha = 0; }
        else { raise_builtin(iso, 1, "Invalid alphabet"); return -1 }
    }
    let mode = 0;
    let lv = isolate.obj_get_prop(iso, opt, isolate.intern_atom_str(iso, "lastChunkHandling"));
    if !value.js_is_undef(lv) {
        if !value.js_is_handle(lv, value.TAG_STR) { raise_builtin(iso, 1, "Invalid lastChunkHandling"); return -1 }
        if isolate.str_eq(iso, lv, sval(iso, "loose")) { mode = 0; }
        else if isolate.str_eq(iso, lv, sval(iso, "strict")) { mode = 1; }
        else if isolate.str_eq(iso, lv, sval(iso, "stop-before-partial")) { mode = 2; }
        else { raise_builtin(iso, 1, "Invalid lastChunkHandling"); return -1 }
    }
    alpha + mode * 2
}

def u8_b64_encode_opts(iso: isolate.Isolate, opt: long) noalloc -> long {
    if value.js_is_undef(opt) { return 0 }
    if !value.js_is_handle(opt, value.TAG_OBJ) {
        raise_builtin(iso, 1, "options must be an object");
        return -1
    }
    let alpha = 0;
    let av = isolate.obj_get_prop(iso, opt, isolate.intern_atom_str(iso, "alphabet"));
    if !value.js_is_undef(av) {
        if !value.js_is_handle(av, value.TAG_STR) { raise_builtin(iso, 1, "Invalid alphabet"); return -1 }
        if isolate.str_eq(iso, av, sval(iso, "base64url")) { alpha = 1; }
        else if isolate.str_eq(iso, av, sval(iso, "base64")) { alpha = 0; }
        else { raise_builtin(iso, 1, "Invalid alphabet"); return -1 }
    }
    let omit = false;
    let ov = isolate.obj_get_prop(iso, opt, isolate.intern_atom_str(iso, "omitPadding"));
    if !value.js_is_undef(ov) { omit = ops.to_boolean(iso, ov); }
    alpha + (omit ? 2 : 0)
}

def b64_decode_into(iso: isolate.Isolate, s_h: long, url: bool, mode: long, out: long, max_out: long) noalloc -> long {
    B64_TAIL_BYTES = 0;
    let n = isolate.str_u16_len(iso, s_h);
    let i = 0;
    let q0 = 0;
    let q1 = 0;
    let q2 = 0;
    let q3 = 0;
    let cnt = 0;
    let pad = 0;
    let saw_pad = false;
    let finished_pad = false;
    let chunk_start = -1;
    let out_n = 0;
    while i < n {
        let c = isolate.str_char_code_at(iso, s_h, i);
        if u8_is_ws(c) { i++; continue }
        if finished_pad {
            raise_builtin(iso, 3, "Invalid base64 string");
            return -1
        }
        if chunk_start < 0 { chunk_start = i; B64_TAIL_BYTES = 0; }
        if c == 61 {
            if cnt < 2 || pad >= 2 || cnt + pad >= 4 {
                raise_builtin(iso, 3, "Invalid base64 string");
                return -1
            }
            pad++;
            saw_pad = true;
            i++;
            if cnt + pad == 4 {
                if (pad == 2 && cnt != 2) || (pad == 1 && cnt != 3) {
                    raise_builtin(iso, 3, "Invalid base64 string");
                    return -1
                }
                let bytes = pad == 2 ? 1 : 2;
                if out_n + bytes > max_out { return chunk_start }
                let v0 = q0;
                let v1 = q1;
                let _ = isolate.arr_push(iso, out, value.js_from_int((v0 << 2) | (v1 >> 4)));
                if pad == 1 {
                    let v2 = q2;
                    if mode == 1 && (v2 & 3) != 0 {
                        raise_builtin(iso, 3, "Invalid base64 string");
                        return -1
                    }
                    let _ = isolate.arr_push(iso, out, value.js_from_int(((v1 & 15) << 4) | (v2 >> 2)));
                } else if mode == 1 && (v1 & 15) != 0 {
                    raise_builtin(iso, 3, "Invalid base64 string");
                    return -1
                }
                out_n += bytes;
                B64_TAIL_BYTES = bytes;
                if out_n >= max_out { return i }
                cnt = 0;
                pad = 0;
                saw_pad = false;
                chunk_start = -1;
                finished_pad = true;
            }
            continue
        }
        if saw_pad {
            raise_builtin(iso, 3, "Invalid base64 string");
            return -1
        }
        let v = b64_digit_val(c, url);
        if v < 0 {
            raise_builtin(iso, 3, "Invalid base64 string");
            return -1
        }
        if cnt == 0 { q0 = v; }
        else if cnt == 1 { q1 = v; }
        else if cnt == 2 { q2 = v; }
        else { q3 = v; }
        cnt++;
        i++;
        if cnt == 4 {
            if out_n + 3 > max_out { return chunk_start }
            let v0 = q0;
            let v1 = q1;
            let v2 = q2;
            let v3 = q3;
            let _ = isolate.arr_push(iso, out, value.js_from_int((v0 << 2) | (v1 >> 4)));
            let _ = isolate.arr_push(iso, out, value.js_from_int(((v1 & 15) << 4) | (v2 >> 2)));
            let _ = isolate.arr_push(iso, out, value.js_from_int(((v2 & 3) << 6) | v3));
            out_n += 3;
            if out_n >= max_out { return i }
            cnt = 0;
            chunk_start = -1;
        }
    }
    if cnt == 0 && pad == 0 { return n }
    if mode == 2 { return chunk_start >= 0 ? chunk_start : n }
    if saw_pad {
        raise_builtin(iso, 3, "Invalid base64 string");
        return -1
    }
    if mode == 1 {
        raise_builtin(iso, 3, "Invalid base64 string");
        return -1
    }
    if cnt == 1 {
        raise_builtin(iso, 3, "Invalid base64 string");
        return -1
    }
    if cnt == 2 {
        if out_n + 1 > max_out { return chunk_start }
        let v0 = q0;
        let v1 = q1;
        let _ = isolate.arr_push(iso, out, value.js_from_int((v0 << 2) | (v1 >> 4)));
    } else if cnt == 3 {
        if out_n + 2 > max_out { return chunk_start }
        let v0 = q0;
        let v1 = q1;
        let v2 = q2;
        let _ = isolate.arr_push(iso, out, value.js_from_int((v0 << 2) | (v1 >> 4)));
        let _ = isolate.arr_push(iso, out, value.js_from_int(((v1 & 15) << 4) | (v2 >> 2)));
    }
    n
}

def hex_decode_into(iso: isolate.Isolate, s_h: long, out: long, max_out: long, stop_partial: bool) noalloc -> long {
    let n = isolate.str_u16_len(iso, s_h);
    let i = 0;
    let hi = -1;
    let pair_start = -1;
    let out_n = 0;
    while i < n {
        let c = isolate.str_char_code_at(iso, s_h, i);
        let v = u8_hex_digit_val(c);
        if v < 0 {
            raise_builtin(iso, 3, "Invalid hex string");
            return -1
        }
        if hi < 0 {
            hi = v;
            pair_start = i;
            i++;
            continue
        }
        if out_n + 1 > max_out { return pair_start }
        let _ = isolate.arr_push(iso, out, value.js_from_int((hi << 4) | v));
        out_n++;
        hi = -1;
        pair_start = -1;
        i++;
    }
    if hi >= 0 {
        if stop_partial { return pair_start >= 0 ? pair_start : n }
        raise_builtin(iso, 3, "Invalid hex string");
        return -1
    }
    n
}

def u8_from_values(iso: isolate.Isolate, vals: long) noalloc -> long {
    let n = isolate.arr_len(iso, vals);
    let buf = ab_new(iso, n);
    if buf == 0 {
        raise_builtin(iso, 2, "Unable to allocate Uint8Array");
        return 0
    }
    let bytes = ab_bytes(iso, buf);
    for i in 0..n {
        let _ = isolate.arr_set(iso, bytes, i, isolate.arr_get(iso, vals, i));
    }
    let ta = typed_new_view(iso, buf, 0, n, TA_UINT8);
    let _ = isolate.release_obj(iso, buf);
    if ta == 0 { raise_builtin(iso, 2, "Unable to allocate Uint8Array"); }
    ta
}

def u8_from_base64_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let s = arg_at(iso, args, 0);
    if !value.js_is_handle(s, value.TAG_STR) {
        raise_builtin(iso, 1, "Uint8Array.fromBase64 requires a string");
        return 0
    }
    let om = u8_b64_decode_opts(iso, arg_at(iso, args, 1));
    if om < 0 { return 0 }
    let tmp = isolate.alloc_arr(iso, 8);
    if tmp == 0 { return 0 }
    let r = b64_decode_into(iso, s, (om & 1) != 0, (om >> 1) & 3, tmp, 1048576);
    if r < 0 || iso.has_exc {
        let _ = isolate.release_arr(iso, tmp);
        return 0
    }
    let out = u8_from_values(iso, tmp);
    let _ = isolate.release_arr(iso, tmp);
    out
}

def u8_from_hex_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let s = arg_at(iso, args, 0);
    if !value.js_is_handle(s, value.TAG_STR) {
        raise_builtin(iso, 1, "Uint8Array.fromHex requires a string");
        return 0
    }
    if (isolate.str_u16_len(iso, s) % 2) != 0 {
        raise_builtin(iso, 3, "Invalid hex string");
        return 0
    }
    let tmp = isolate.alloc_arr(iso, 8);
    if tmp == 0 { return 0 }
    let r = hex_decode_into(iso, s, tmp, 1048576, false);
    if r < 0 || iso.has_exc {
        let _ = isolate.release_arr(iso, tmp);
        return 0
    }
    let out = u8_from_values(iso, tmp);
    let _ = isolate.release_arr(iso, tmp);
    out
}

def u8_to_base64_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let meta = u8_require_meta(iso, this_val);
    if meta == 0 { return 0 }
    let om = u8_b64_encode_opts(iso, arg_at(iso, args, 0));
    if om < 0 { return 0 }
    let url = (om & 1) != 0;
    let omit = (om & 2) != 0;
    let bytes = ab_bytes(iso, isolate.arr_get(iso, meta, 0));
    let off = value.js_as_int(isolate.arr_get(iso, meta, 1));
    let len = value.js_as_int(isolate.arr_get(iso, meta, 2));
    let out = isolate.alloc_str_from_y(iso, "", false);
    let chunk_n = 0;
    let pos = 0;
    while pos < len {
        if chunk_n + 4 > 4096 {
            let sh = isolate.alloc_str_bytes(iso, ptr_addr(&B64BUF[0]), chunk_n, false);
            let t = isolate.str_concat(iso, out, sh);
            let _ = isolate.release_str(iso, out);
            let _ = isolate.release_str(iso, sh);
            out = t;
            chunk_n = 0;
        }
        let b0 = value.js_as_int(isolate.arr_get(iso, bytes, off + pos)) & 255;
        let rem = len - pos;
        if rem >= 3 {
            let b1 = value.js_as_int(isolate.arr_get(iso, bytes, off + pos + 1)) & 255;
            let b2 = value.js_as_int(isolate.arr_get(iso, bytes, off + pos + 2)) & 255;
            B64BUF[chunk_n] = b64_digit_char(b0 >> 2, url) as byte; chunk_n++;
            B64BUF[chunk_n] = b64_digit_char(((b0 & 3) << 4) | (b1 >> 4), url) as byte; chunk_n++;
            B64BUF[chunk_n] = b64_digit_char(((b1 & 15) << 2) | (b2 >> 6), url) as byte; chunk_n++;
            B64BUF[chunk_n] = b64_digit_char(b2 & 63, url) as byte; chunk_n++;
            pos += 3;
        } else if rem == 2 {
            let b1 = value.js_as_int(isolate.arr_get(iso, bytes, off + pos + 1)) & 255;
            B64BUF[chunk_n] = b64_digit_char(b0 >> 2, url) as byte; chunk_n++;
            B64BUF[chunk_n] = b64_digit_char(((b0 & 3) << 4) | (b1 >> 4), url) as byte; chunk_n++;
            B64BUF[chunk_n] = b64_digit_char((b1 & 15) << 2, url) as byte; chunk_n++;
            if !omit { B64BUF[chunk_n] = 61; chunk_n++; }
            pos += 2;
        } else {
            B64BUF[chunk_n] = b64_digit_char(b0 >> 2, url) as byte; chunk_n++;
            B64BUF[chunk_n] = b64_digit_char((b0 & 3) << 4, url) as byte; chunk_n++;
            if !omit {
                B64BUF[chunk_n] = 61; chunk_n++;
                B64BUF[chunk_n] = 61; chunk_n++;
            }
            pos += 1;
        }
    }
    if chunk_n > 0 {
        let sh = isolate.alloc_str_bytes(iso, ptr_addr(&B64BUF[0]), chunk_n, false);
        let t = isolate.str_concat(iso, out, sh);
        let _ = isolate.release_str(iso, out);
        let _ = isolate.release_str(iso, sh);
        out = t;
    }
    out
}

def u8_to_hex_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let meta = u8_require_meta(iso, this_val);
    if meta == 0 { return 0 }
    let bytes = ab_bytes(iso, isolate.arr_get(iso, meta, 0));
    let off = value.js_as_int(isolate.arr_get(iso, meta, 1));
    let len = value.js_as_int(isolate.arr_get(iso, meta, 2));
    let out = isolate.alloc_str_from_y(iso, "", false);
    let pos = 0;
    while pos < len {
        B64BUF[0] = 0;
        let chunk_n = 0;
        while pos < len && chunk_n + 2 <= 4096 {
            let b = value.js_as_int(isolate.arr_get(iso, bytes, off + pos)) & 255;
            B64BUF[chunk_n] = u8_hex_digit_char(b >> 4) as byte; chunk_n++;
            B64BUF[chunk_n] = u8_hex_digit_char(b & 15) as byte; chunk_n++;
            pos++;
        }
        let sh = isolate.alloc_str_bytes(iso, ptr_addr(&B64BUF[0]), chunk_n, false);
        let t = isolate.str_concat(iso, out, sh);
        let _ = isolate.release_str(iso, out);
        let _ = isolate.release_str(iso, sh);
        out = t;
    }
    out
}

def u8_make_set_result(iso: isolate.Isolate, read: long, written: long) noalloc -> long {
    let out = isolate.alloc_obj(iso);
    if out == 0 { return 0 }
    let _ = isolate.obj_set_prop(iso, out, isolate.intern_atom_str(iso, "read"), value.js_from_int(read));
    let _ = isolate.obj_set_prop(iso, out, isolate.intern_atom_str(iso, "written"), value.js_from_int(written));
    out
}

def u8_set_from_base64_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let meta = u8_require_meta(iso, this_val);
    if meta == 0 { return 0 }
    let s = arg_at(iso, args, 0);
    if !value.js_is_handle(s, value.TAG_STR) {
        raise_builtin(iso, 1, "setFromBase64 requires a string");
        return 0
    }
    let om = u8_b64_decode_opts(iso, arg_at(iso, args, 1));
    if om < 0 { return 0 }
    let limit = value.js_as_int(isolate.arr_get(iso, meta, 2));
    if limit == 0 { return u8_make_set_result(iso, 0, 0) }
    let tmp = isolate.alloc_arr(iso, 8);
    if tmp == 0 { return 0 }
    let read = b64_decode_into(iso, s, (om & 1) != 0, (om >> 1) & 3, tmp, limit);
    let ok_run = !(read < 0 || iso.has_exc);
    let written = isolate.arr_len(iso, tmp);
    if !ok_run && B64_TAIL_BYTES > 0 && written >= B64_TAIL_BYTES { written = written - B64_TAIL_BYTES; }
    let bytes = ab_bytes(iso, isolate.arr_get(iso, meta, 0));
    let off = value.js_as_int(isolate.arr_get(iso, meta, 1));
    for i in 0..written {
        let _ = isolate.arr_set(iso, bytes, off + i, isolate.arr_get(iso, tmp, i));
    }
    let _ = isolate.release_arr(iso, tmp);
    if !ok_run { return 0 }
    u8_make_set_result(iso, read, written)
}

def u8_set_from_hex_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let meta = u8_require_meta(iso, this_val);
    if meta == 0 { return 0 }
    let s = arg_at(iso, args, 0);
    if !value.js_is_handle(s, value.TAG_STR) {
        raise_builtin(iso, 1, "setFromHex requires a string");
        return 0
    }
    if (isolate.str_u16_len(iso, s) % 2) != 0 {
        raise_builtin(iso, 3, "Invalid hex string");
        return 0
    }
    let limit = value.js_as_int(isolate.arr_get(iso, meta, 2));
    let tmp = isolate.alloc_arr(iso, 8);
    if tmp == 0 { return 0 }
    let read = hex_decode_into(iso, s, tmp, limit, false);
    let ok_run = !(read < 0 || iso.has_exc);
    let written = isolate.arr_len(iso, tmp);
    let bytes = ab_bytes(iso, isolate.arr_get(iso, meta, 0));
    let off = value.js_as_int(isolate.arr_get(iso, meta, 1));
    for i in 0..written {
        let _ = isolate.arr_set(iso, bytes, off + i, isolate.arr_get(iso, tmp, i));
    }
    let _ = isolate.release_arr(iso, tmp);
    if !ok_run { return 0 }
    u8_make_set_result(iso, read, written)
}

def ta_svz(iso: isolate.Isolate, a: long, b: long) noalloc -> bool {
    if ops.strict_eq(iso, a, b) { return true }
    if value.js_is_nan(a) && value.js_is_nan(b) { return true }
    false
}
def typed_indexof_impl(iso: isolate.Isolate, ta: long, args: long, backward: bool, include_nan: bool) noalloc -> long {
    let m = ta_meta(iso, ta);
    if m == 0 { raise_builtin(iso, 1, "Not a TypedArray"); return value.js_undef() }
    let len = value.js_as_int(isolate.arr_get(iso, m, 2));
    let target = arg_at(iso, args, 0);
    let start = to_int_arg(iso, args, 1, backward ? len - 1 : 0);
    if backward {
        if start < 0 { start = len + start; }
        if start >= len { start = len - 1; }
        let i = start;
        while i >= 0 {
            let v = ta_read_index(iso, ta, i);
            if include_nan { if ta_svz(iso, v, target) { return value.js_from_int(i) } }
            else if ops.strict_eq(iso, v, target) { return value.js_from_int(i) }
            i--;
        }
        return value.js_from_int(-1)
    }
    if start < 0 { start = len + start; if start < 0 { start = 0; } }
    let i = start;
    while i < len {
        let v = ta_read_index(iso, ta, i);
        if include_nan { if ta_svz(iso, v, target) { return value.js_from_int(i) } }
        else if ops.strict_eq(iso, v, target) { return value.js_from_int(i) }
        i++;
    }
    include_nan ? value.js_bool(false) : value.js_from_int(-1)
}
def typed_join_impl(iso: isolate.Isolate, ta: long, args: long) noalloc -> long {
    let m = ta_meta(iso, ta);
    if m == 0 { raise_builtin(iso, 1, "Not a TypedArray"); return value.js_undef() }
    let len = value.js_as_int(isolate.arr_get(iso, m, 2));
    let sep = sval(iso, ",");
    let sepa = arg_at(iso, args, 0);
    if !value.js_is_undef(sepa) { sep = ops.to_string(iso, sepa); }
    let out = isolate.alloc_str_from_y(iso, "", false);
    for i in 0..len {
        if i > 0 {
            let t = isolate.str_concat(iso, out, sep);
            let _ = isolate.release_str(iso, out);
            out = t;
        }
        let vs = ops.to_string(iso, ta_read_index(iso, ta, i));
        let t2 = isolate.str_concat(iso, out, vs);
        let _ = isolate.release_str(iso, out); let _ = isolate.release_str(iso, vs);
        out = t2;
    }
    out
}
def typed_reverse_impl(iso: isolate.Isolate, ta: long) noalloc -> long {
    let m = ta_meta(iso, ta);
    if m == 0 { return ta }
    let len = value.js_as_int(isolate.arr_get(iso, m, 2));
    let i = 0; let j = len - 1;
    while i < j {
        let a = ta_read_index(iso, ta, i); let b = ta_read_index(iso, ta, j);
        let _ = ta_write_index(iso, ta, i, b); let _ = ta_write_index(iso, ta, j, a);
        i++; j--;
    }
    ta
}
def typed_sort_impl(iso: isolate.Isolate, ta: long, args: long) noalloc -> long {
    let m = ta_meta(iso, ta);
    if m == 0 { return ta }
    let len = value.js_as_int(isolate.arr_get(iso, m, 2));
    let vals = typed_snapshot_array(iso, ta);
    let i = 1;
    while i < len {
        let keyv = isolate.arr_get(iso, vals, i);
        let kf = value.js_to_f64(ops.to_number(iso, keyv));
        let j = i - 1;
        while j >= 0 {
            let pv = isolate.arr_get(iso, vals, j);
            let pf = value.js_to_f64(ops.to_number(iso, pv));
            let greater = false;
            if math.is_nan(pf) && !math.is_nan(kf) { greater = true; }
            else if !math.is_nan(kf) && pf > kf { greater = true; }
            if !greater { break }
            let _ = isolate.arr_set(iso, vals, j + 1, pv);
            j--;
        }
        let _ = isolate.arr_set(iso, vals, j + 1, keyv);
        i++;
    }
    for k in 0..len { let _ = ta_write_index(iso, ta, k, isolate.arr_get(iso, vals, k)); }
    ta
}
def typed_copy_within_impl(iso: isolate.Isolate, ta: long, args: long) noalloc -> long {
    let m = ta_meta(iso, ta);
    if m == 0 { return ta }
    let len = value.js_as_int(isolate.arr_get(iso, m, 2));
    let target = to_int_arg(iso, args, 0, 0);
    if target < 0 { target = len + target; if target < 0 { target = 0; } }
    let start = to_int_arg(iso, args, 1, 0);
    if start < 0 { start = len + start; if start < 0 { start = 0; } }
    let end = len;
    let ev = arg_at(iso, args, 2);
    if !value.js_is_undef(ev) { end = to_int_arg(iso, args, 2, len); if end < 0 { end = len + end; if end < 0 { end = 0; } } }
    if end > len { end = len; }
    if start >= len || target >= len { return ta }
    let count = end - start;
    if target + count > len { count = len - target; }
    if count <= 0 { return ta }
    let snap = isolate.alloc_arr(iso, count < 8 ? 8 : count);
    for i in 0..count { let _ = isolate.arr_push(iso, snap, ta_read_index(iso, ta, start + i)); }
    for i in 0..count { let _ = ta_write_index(iso, ta, target + i, isolate.arr_get(iso, snap, i)); }
    let _ = isolate.release_arr(iso, snap);
    ta
}
def typed_at_impl(iso: isolate.Isolate, ta: long, args: long) noalloc -> long {
    let m = ta_meta(iso, ta);
    if m == 0 { return value.js_undef() }
    let len = value.js_as_int(isolate.arr_get(iso, m, 2));
    let idx = to_int_arg(iso, args, 0, 0);
    if idx < 0 { idx = len + idx; }
    if idx < 0 || idx >= len { return value.js_undef() }
    ta_read_index(iso, ta, idx)
}

def typed_entries_method(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let m = ta_meta(iso, this_val);
    let out = isolate.alloc_arr(iso, 8);
    if m == 0 { return make_iter_object(iso, out, 0) }
    let len = value.js_as_int(isolate.arr_get(iso, m, 2));
    for i in 0..len {
        let pair = isolate.alloc_arr(iso, 2);
        let _ = isolate.arr_push(iso, pair, value.js_from_int(i));
        let _ = isolate.arr_push(iso, pair, ta_read_index(iso, this_val, i));
        let _ = isolate.arr_push(iso, out, pair);
        let _ = isolate.release_arr(iso, pair);
    }
    make_iter_object(iso, out, 0)
}
def typed_values_method(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let m = ta_meta(iso, this_val);
    let out = isolate.alloc_arr(iso, 8);
    if m == 0 { return make_iter_object(iso, out, 0) }
    let len = value.js_as_int(isolate.arr_get(iso, m, 2));
    for i in 0..len { let _ = isolate.arr_push(iso, out, ta_read_index(iso, this_val, i)); }
    make_iter_object(iso, out, 0)
}

// --- Web/host APIs: TextEncoder/Decoder, URL, URLSearchParams, AbortController, crypto ---
let ENC_BUF: [byte; 65536] = [0; 65536];
let ENC_LEN = 0;
const INTR_CRYPTO_STATE = 122;

def enc_put(b: long) noalloc -> void {
    if ENC_LEN < 65536 { ENC_BUF[ENC_LEN] = b as byte; ENC_LEN++; }
}

def utf8_encode_string(iso: isolate.Isolate, sh: long) noalloc -> void {
    ENC_LEN = 0;
    let n = isolate.str_u16_len(iso, sh);
    let i = 0;
    while i < n {
        let c = isolate.str_char_code_at(iso, sh, i);
        i++;
        let cp = c;
        if c >= 0xD800 && c <= 0xDBFF && i < n {
            let c2 = isolate.str_char_code_at(iso, sh, i);
            if c2 >= 0xDC00 && c2 <= 0xDFFF { cp = 0x10000 + ((c - 0xD800) << 10) + (c2 - 0xDC00); i++; }
        }
        if cp >= 0xD800 && cp <= 0xDFFF { cp = 0xFFFD; }
        if cp < 0x80 { enc_put(cp); }
        else if cp < 0x800 { enc_put(0xC0 | (cp >> 6)); enc_put(0x80 | (cp & 0x3F)); }
        else if cp < 0x10000 { enc_put(0xE0 | (cp >> 12)); enc_put(0x80 | ((cp >> 6) & 0x3F)); enc_put(0x80 | (cp & 0x3F)); }
        else { enc_put(0xF0 | (cp >> 18)); enc_put(0x80 | ((cp >> 12) & 0x3F)); enc_put(0x80 | ((cp >> 6) & 0x3F)); enc_put(0x80 | (cp & 0x3F)); }
    }
}

def text_encoder_new(iso: isolate.Isolate, is_dec: bool) noalloc -> long {
    let obj = isolate.alloc_obj_proto(iso, isolate.intr_get(iso, is_dec ? 101 : 100), isolate.CLS_ORDINARY);
    if obj == 0 { return 0 }
    isolate.obj_internal_set(iso, obj, value.js_int(is_dec ? 2 : 1));
    let _ = isolate.obj_set_prop(iso, obj, isolate.intern_atom_str(iso, "encoding"), sval(iso, "utf-8"));
    obj
}

def enc_make_u8(iso: isolate.Isolate, bytes: long, n: long) noalloc -> long {
    // bytes may be ENC_BUF (n length) or an isolate array handle; copy through ENC_BUF if array? Caller fills ENC_BUF.
    let buf = ab_new(iso, n);
    if buf == 0 { return 0 }
    let barr = ab_bytes(iso, buf);
    for i in 0..n { let _ = isolate.arr_set(iso, barr, i, value.js_from_int(ENC_BUF[i] as long)); }
    typed_new_view(iso, buf, 0, n, TA_UINT8)
}

def text_encode_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let sh = to_str_val(iso, arg_at(iso, args, 0));
    utf8_encode_string(iso, sh);
    enc_make_u8(iso, 0, ENC_LEN)
}

def text_encode_into_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let sh = to_str_val(iso, arg_at(iso, args, 0));
    let dest = arg_at(iso, args, 1);
    utf8_encode_string(iso, sh);
    let meta = ta_meta(iso, dest);
    if meta == 0 || value.js_as_int(isolate.arr_get(iso, meta, 3)) != TA_UINT8 {
        raise_builtin(iso, 1, "destination must be a Uint8Array");
        return value.js_undef()
    }
    let dlen = value.js_as_int(isolate.arr_get(iso, meta, 2));
    let n = ENC_LEN < dlen ? ENC_LEN : dlen;
    for i in 0..n { let _ = ta_write_index(iso, dest, i, value.js_from_int(ENC_BUF[i] as long)); }
    let o = isolate.alloc_obj(iso);
    let _ = isolate.obj_set_prop(iso, o, isolate.intern_atom_str(iso, "read"), value.js_from_int(isolate.str_u16_len(iso, sh)));
    let _ = isolate.obj_set_prop(iso, o, isolate.intern_atom_str(iso, "written"), value.js_from_int(n));
    o
}

def text_decode_impl(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let src = arg_at(iso, args, 0);
    let n = 0;
    if !value.js_is_undef(src) {
        if value.js_is_handle(src, value.TAG_OBJ) {
            let cls = isolate.obj_class(iso, src);
            if cls == isolate.CLS_TYPED_ARRAY {
                let meta = ta_meta(iso, src);
                if meta != 0 {
                    let bytes = ab_bytes(iso, isolate.arr_get(iso, meta, 0));
                    let off = value.js_as_int(isolate.arr_get(iso, meta, 1));
                    let kind = value.js_as_int(isolate.arr_get(iso, meta, 3));
                    let cnt = value.js_as_int(isolate.arr_get(iso, meta, 2)) * ta_elem_size(kind);
                    let es = ta_elem_size(kind);
                    for i in 0..cnt {
                        if n < 65536 {
                            let boff = i / es;
                            let bit = (i % es) * 8;
                            let bv = value.js_as_int(isolate.arr_get(iso, bytes, off + boff));
                            let byte = (bv >> bit) & 0xff;
                            ENC_BUF[n] = byte as byte; n++;
                        }
                    }
                }
            } else if cls == isolate.CLS_ARRAYBUFFER {
                let bytes = ab_bytes(iso, src);
                let cnt = isolate.arr_len(iso, bytes);
                for i in 0..cnt { if n < 65536 { ENC_BUF[n] = (value.js_as_int(isolate.arr_get(iso, bytes, i)) & 0xff) as byte; n++; } }
            }
        }
    }
    isolate.alloc_str_from_utf8(iso, ptr_addr(&ENC_BUF[0]), n)
}

// URL helpers
def str_find_ch(iso: isolate.Isolate, sh: long, ch: long, from: long) noalloc -> long {
    let n = isolate.str_u16_len(iso, sh);
    let i = from;
    while i < n { if isolate.str_char_code_at(iso, sh, i) == ch { return i } i++; }
    return -1
}
def str_find_substr(iso: isolate.Isolate, sh: long, needle: long, from: long) noalloc -> long {
    let n = isolate.str_u16_len(iso, sh);
    let m = isolate.str_u16_len(iso, needle);
    if m == 0 { return from }
    let i = from;
    while i + m <= n {
        let ok = true;
        for k in 0..m { if isolate.str_char_code_at(iso, sh, i + k) != isolate.str_char_code_at(iso, needle, k) { ok = false; break } }
        if ok { return i }
        i++;
    }
    return -1
}

def str_cmp_u16(iso: isolate.Isolate, a: long, b: long) noalloc -> long {
    let na = isolate.str_u16_len(iso, a); let nb = isolate.str_u16_len(iso, b);
    let n = na < nb ? na : nb;
    for i in 0..n {
        let ca = isolate.str_char_code_at(iso, a, i); let cb = isolate.str_char_code_at(iso, b, i);
        if ca < cb { return -1 }
        if ca > cb { return 1 }
    }
    if na < nb { return -1 }
    if na > nb { return 1 }
    0
}

def usp_new(iso: isolate.Isolate) noalloc -> long {
    let pairs = isolate.alloc_arr(iso, 8);
    let obj = isolate.alloc_obj_proto(iso, isolate.intr_get(iso, 103), isolate.CLS_ORDINARY);
    if obj == 0 { let _ = isolate.release_arr(iso, pairs); return 0 }
    isolate.obj_internal_set(iso, obj, pairs);
    let _ = isolate.release_arr(iso, pairs);
    obj
}
def usp_pairs(iso: isolate.Isolate, obj: long) noalloc -> long {
    if !value.js_is_handle(obj, value.TAG_OBJ) || isolate.obj_class(iso, obj) != isolate.CLS_ORDINARY { return 0 }
    let p = isolate.obj_internal_get(iso, obj);
    if value.js_is_handle(p, value.TAG_ARR) {
        // distinguish from ordinary internal slots by checking element shape lazily; accept.
        return p
    }
    0
}
def usp_append_pair(iso: isolate.Isolate, obj: long, k: long, v: long) noalloc -> void {
    let p = usp_pairs(iso, obj);
    if p == 0 { return }
    let pair = isolate.alloc_arr(iso, 2);
    let _ = isolate.arr_push(iso, pair, k);
    let _ = isolate.arr_push(iso, pair, v);
    let _ = isolate.arr_push(iso, p, pair);
    let _ = isolate.release_arr(iso, pair);
}
def usp_parse_into(iso: isolate.Isolate, obj: long, q: long) noalloc -> void {
    let n = isolate.str_u16_len(iso, q);
    let pos = 0;
    while pos <= n {
        let amp = str_find_ch(iso, q, 38, pos); // &
        let end = amp < 0 ? n : amp;
        if end > pos {
            let eq = str_find_ch(iso, q, 61, pos); // =
            let kend = (eq >= 0 && eq < end) ? eq : end;
            let ks = str_slice_u16(iso, q, pos, kend);
            let vs = eq >= 0 && eq < end ? str_slice_u16(iso, q, eq + 1, end) : sval(iso, "");
            let kd = uri_decode_lenient(iso, ks);
            let vd = uri_decode_lenient(iso, vs);
            usp_append_pair(iso, obj, kd, vd);
            let _ = isolate.release_str(iso, ks); let _ = isolate.release_str(iso, vs);
        }
        if amp < 0 { break }
        pos = amp + 1;
    }
}
def usp_from_query(iso: isolate.Isolate, q: long) noalloc -> long {
    let obj = usp_new(iso);
    if obj != 0 { usp_parse_into(iso, obj, q); }
    obj
}
def usp_construct(iso: isolate.Isolate, args: long) noalloc -> long {
    let obj = usp_new(iso);
    if obj == 0 { return 0 }
    let a0 = arg_at(iso, args, 0);
    if value.js_is_undef(a0) || value.js_is_null(a0) { return obj }
    if value.js_is_handle(a0, value.TAG_STR) {
        let sh = a0;
        let n = isolate.str_u16_len(iso, sh);
        let start = 0;
        if n > 0 && isolate.str_char_code_at(iso, sh, 0) == 63 { start = 1; }
        let sub = str_slice_u16(iso, sh, start, n);
        usp_parse_into(iso, obj, sub);
        let _ = isolate.release_str(iso, sub);
        return obj
    }
    if value.js_is_handle(a0, value.TAG_ARR) {
        let n = isolate.arr_len(iso, a0);
        for i in 0..n {
            let item = isolate.arr_get(iso, a0, i);
            if value.js_is_handle(item, value.TAG_ARR) {
                let k = to_str_val(iso, isolate.arr_get(iso, item, 0));
                let v = isolate.arr_len(iso, item) > 1 ? to_str_val(iso, isolate.arr_get(iso, item, 1)) : sval(iso, "");
                usp_append_pair(iso, obj, k, v);
            }
        }
        return obj
    }
    if value.js_is_handle(a0, value.TAG_OBJ) {
        let srcp = usp_pairs(iso, a0);
        if srcp != 0 {
            let n = isolate.arr_len(iso, srcp);
            for i in 0..n {
                let pair = isolate.arr_get(iso, srcp, i);
                usp_append_pair(iso, obj, to_str_val(iso, isolate.arr_get(iso, pair, 0)), to_str_val(iso, isolate.arr_get(iso, pair, 1)));
            }
        }
    }
    obj
}

def usp_to_string_impl(iso: isolate.Isolate, obj: long) noalloc -> long {
    let p = usp_pairs(iso, obj);
    let out = isolate.alloc_str_from_y(iso, "", false);
    let n = p != 0 ? isolate.arr_len(iso, p) : 0;
    for i in 0..n {
        if i > 0 { let t = isolate.str_concat(iso, out, sval(iso, "&")); let _ = isolate.release_str(iso, out); out = t; }
        let pair = isolate.arr_get(iso, p, i);
        let ek = uri_encode_impl(iso, to_str_val(iso, isolate.arr_get(iso, pair, 0)), false);
        let ev = uri_encode_impl(iso, to_str_val(iso, isolate.arr_get(iso, pair, 1)), false);
        let t = isolate.str_concat(iso, out, ek); let _ = isolate.release_str(iso, out); let _ = isolate.release_str(iso, ek); out = t;
        let teq = isolate.str_concat(iso, out, sval(iso, "=")); let _ = isolate.release_str(iso, out); out = teq;
        let tv = isolate.str_concat(iso, out, ev); let _ = isolate.release_str(iso, out); let _ = isolate.release_str(iso, ev); out = tv;
    }
    out
}

def url_attr_name(idx: long) -> str {
    if idx == 0 { return "href" }
    if idx == 1 { return "origin" }
    if idx == 2 { return "protocol" }
    if idx == 3 { return "username" }
    if idx == 4 { return "password" }
    if idx == 5 { return "host" }
    if idx == 6 { return "hostname" }
    if idx == 7 { return "port" }
    if idx == 8 { return "pathname" }
    if idx == 9 { return "search" }
    if idx == 10 { return "hash" }
    "searchParams"
}
def url_state_of(iso: isolate.Isolate, obj: long) noalloc -> long {
    if !value.js_is_handle(obj, value.TAG_OBJ) { return 0 }
    let st = isolate.obj_internal_get(iso, obj);
    if !value.js_is_handle(st, value.TAG_OBJ) { return 0 }
    let marker = isolate.obj_get_prop(iso, st, isolate.intern_atom_str(iso, "__url"));
    if ops.to_boolean(iso, marker) { return st }
    0
}
def url_sget(iso: isolate.Isolate, st: long, name: str) noalloc -> long {
    isolate.obj_get_prop(iso, st, isolate.intern_atom_str(iso, name))
}
def url_sset(iso: isolate.Isolate, st: long, name: str, v: long) noalloc -> void {
    let _ = isolate.obj_set_prop(iso, st, isolate.intern_atom_str(iso, name), v);
}

def url_blob_origin(iso: isolate.Isolate, pathname: long) noalloc -> long {
    if !value.js_is_handle(pathname, value.TAG_STR) { return 0 }
    let n = isolate.str_byte_len(iso, pathname);
    let a = isolate.str_data_addr(iso, pathname);
    if n < 7 { return 0 }
    let plen = 0;
    if n >= 7 && isolate.rd8(a) == 104 && isolate.rd8(a + 1) == 116 && isolate.rd8(a + 2) == 116
        && isolate.rd8(a + 3) == 112 && isolate.rd8(a + 4) == 58 && isolate.rd8(a + 5) == 47
        && isolate.rd8(a + 6) == 47 {
        plen = 5
    } else if n >= 8 && isolate.rd8(a) == 104 && isolate.rd8(a + 1) == 116 && isolate.rd8(a + 2) == 116
        && isolate.rd8(a + 3) == 112 && isolate.rd8(a + 4) == 115 && isolate.rd8(a + 5) == 58
        && isolate.rd8(a + 6) == 47 && isolate.rd8(a + 7) == 47 {
        plen = 6
    }
    if plen == 0 { return 0 }
    let sch = url_slice_b(iso, pathname, 0, plen);
    let start = plen + 2;
    let end = start;
    while end < n {
        let c = isolate.rd8(a + end);
        if c == 47 || c == 63 || c == 35 { break }
        end++;
    }
    let hp = url_slice_b(iso, pathname, start, end);
    let hn = isolate.str_byte_len(iso, hp);
    let ha = isolate.str_data_addr(iso, hp);
    let colon = -1;
    for i in 0..hn {
        if isolate.rd8(ha + i) == 58 { colon = i; }
    }
    let host = hp;
    let host_owned = false;
    let port = 0;
    let port_owned = false;
    if colon >= 0 {
        host = url_slice_b(iso, hp, 0, colon);
        port = url_slice_b(iso, hp, colon + 1, hn);
        host_owned = true;
        port_owned = true;
    }
    let default_p = (plen == 5 && isolate.str_eq(iso, port, sval(iso, "80")))
        || (plen == 6 && isolate.str_eq(iso, port, sval(iso, "443")));
    let o1 = isolate.str_concat(iso, sch, sval(iso, "//"));
    let o2 = isolate.str_concat(iso, o1, host);
    let _ = isolate.release_str(iso, o1);
    if colon >= 0 && !default_p {
        let pc = isolate.str_concat(iso, o2, sval(iso, ":"));
        let o3 = isolate.str_concat(iso, pc, port);
        let _ = isolate.release_str(iso, pc);
        let _ = isolate.release_str(iso, o2);
        o2 = o3;
    }
    let _ = isolate.release_str(iso, sch);
    let _ = isolate.release_str(iso, hp);
    if host_owned { let _ = isolate.release_str(iso, host); }
    if port_owned { let _ = isolate.release_str(iso, port); }
    o2
}

def url_rebuild(iso: isolate.Isolate, st: long) noalloc -> void {
    let protocol = url_sget(iso, st, "protocol");
    let username = url_sget(iso, st, "username");
    let password = url_sget(iso, st, "password");
    let hostname = url_sget(iso, st, "hostname");
    let port = url_sget(iso, st, "port");
    let pathname = url_sget(iso, st, "pathname");
    let search = url_sget(iso, st, "search");
    let hash = url_sget(iso, st, "hash");
    let opaque = url_sget(iso, st, "opaque");
    if ops.to_boolean(iso, opaque) {
        let oh1 = isolate.str_concat(iso, protocol, pathname);
        let oh2 = isolate.str_concat(iso, oh1, search);
        let oh3 = isolate.str_concat(iso, oh2, hash);
        let _ = isolate.release_str(iso, oh1);
        let _ = isolate.release_str(iso, oh2);
        url_sset(iso, st, "host", sval(iso, ""));
        let oo = sval(iso, "null");
        if url_name_eq(iso, protocol, "blob:") {
            let bo = url_blob_origin(iso, pathname);
            if bo != 0 {
                let _ = isolate.release_str(iso, oo);
                oo = bo;
            }
        }
        url_sset(iso, st, "origin", oo);
        let _ = isolate.release_str(iso, oo);
        url_sset(iso, st, "href", oh3);
        let _ = isolate.release_str(iso, oh3);
        return
    }
    let host = hostname;
    let host_owned = false;
    if value.js_is_handle(port, value.TAG_STR) && isolate.str_u16_len(iso, port) > 0 {
        let h = isolate.str_concat(iso, hostname, sval(iso, ":"));
        let h2 = isolate.str_concat(iso, h, port);
        let _ = isolate.release_str(iso, h);
        host = h2;
        host_owned = true;
    }
    let hostpart = host;
    let hostpart_owned = false;
    let uempty = !value.js_is_handle(username, value.TAG_STR) || isolate.str_u16_len(iso, username) == 0;
    let pempty = !value.js_is_handle(password, value.TAG_STR) || isolate.str_u16_len(iso, password) == 0;
    if !uempty || !pempty {
        let ui = username;
        let ui_owned = false;
        if !pempty {
            let c1 = isolate.str_concat(iso, username, sval(iso, ":"));
            let c2 = isolate.str_concat(iso, c1, password);
            let _ = isolate.release_str(iso, c1);
            ui = c2; ui_owned = true;
        }
        let a1 = isolate.str_concat(iso, ui, sval(iso, "@"));
        let a2 = isolate.str_concat(iso, a1, host);
        let _ = isolate.release_str(iso, a1);
        if ui_owned { let _ = isolate.release_str(iso, ui); }
        hostpart = a2;
        hostpart_owned = true;
    }
    let o = sval(iso, "null");
    if url_name_eq(iso, protocol, "blob:") {
        let bo = url_blob_origin(iso, pathname);
        if bo != 0 {
            let _ = isolate.release_str(iso, o);
            o = bo;
        }
    }
    if url_name_eq(iso, protocol, "http:") || url_name_eq(iso, protocol, "https:")
        || url_name_eq(iso, protocol, "ws:") || url_name_eq(iso, protocol, "wss:")
        || url_name_eq(iso, protocol, "ftp:") {
        if value.js_is_handle(host, value.TAG_STR) && isolate.str_byte_len(iso, host) > 0 {
            let sl = isolate.str_concat(iso, protocol, sval(iso, "//"));
            let o2 = isolate.str_concat(iso, sl, host);
            let _ = isolate.release_str(iso, sl);
            let _ = isolate.release_str(iso, o);
            o = o2;
        }
    }
    let use_auth = url_proto_is_special(iso, protocol) || ops.to_boolean(iso, url_sget(iso, st, "auth"));
    let href1 = 0;
    if use_auth {
        let a1 = isolate.str_concat(iso, protocol, sval(iso, "//"));
        let a2 = isolate.str_concat(iso, a1, hostpart);
        href1 = isolate.str_concat(iso, a2, pathname);
        let _ = isolate.release_str(iso, a2);
        let _ = isolate.release_str(iso, a1);
    } else {
        let pa = pathname;
        let pa_owned = false;
        if value.js_is_handle(pa, value.TAG_STR) && isolate.str_byte_len(iso, pa) >= 2 {
            let pda = isolate.str_data_addr(iso, pa);
            if isolate.rd8(pda) == 47 && isolate.rd8(pda + 1) == 47 {
                pa = isolate.str_concat(iso, sval(iso, "/."), pa);
                pa_owned = true;
            }
        }
        href1 = isolate.str_concat(iso, protocol, pa);
        if pa_owned { let _ = isolate.release_str(iso, pa); }
    }
    let href2 = isolate.str_concat(iso, href1, search);
    let _ = isolate.release_str(iso, href1);
    let href5 = isolate.str_concat(iso, href2, hash);
    let _ = isolate.release_str(iso, href2);
    url_sset(iso, st, "host", host);
    url_sset(iso, st, "origin", o);
    url_sset(iso, st, "href", href5);
    if host_owned { let _ = isolate.release_str(iso, host); }
    if hostpart_owned { let _ = isolate.release_str(iso, hostpart); }
    let _ = isolate.release_str(iso, o);
    let _ = isolate.release_str(iso, href5);
}

def url_sync_sp_from_state(iso: isolate.Isolate, st: long) noalloc -> void {
    let sp = url_sget(iso, st, "searchParams");
    if !value.js_is_handle(sp, value.TAG_OBJ) { return }
    let p = usp_pairs(iso, sp);
    if p != 0 { let _ = isolate.arr_set_len(iso, p, 0); }
    let search = url_sget(iso, st, "search");
    let q = search;
    if value.js_is_handle(search, value.TAG_STR) && isolate.str_u16_len(iso, search) > 0 && isolate.str_char_code_at(iso, search, 0) == 63 {
        let sl = isolate.str_u16_len(iso, search);
        q = str_slice_u16(iso, search, 1, sl);
    }
    if value.js_is_handle(q, value.TAG_STR) { usp_parse_into(iso, sp, q); }
    if q != search { let _ = isolate.release_str(iso, q); }
}
def usp_sync_url(iso: isolate.Isolate, sp: long) noalloc -> void {
    if !value.js_is_handle(sp, value.TAG_OBJ) { return }
    let st = isolate.obj_get_prop(iso, sp, isolate.intern_atom_str(iso, "__urlState"));
    if !value.js_is_handle(st, value.TAG_OBJ) { return }
    let q = usp_to_string_impl(iso, sp);
    let search = sval(iso, "");
    if value.js_is_handle(q, value.TAG_STR) && isolate.str_u16_len(iso, q) > 0 {
        let qm = isolate.str_concat(iso, sval(iso, "?"), q);
        search = qm;
    }
    url_sset(iso, st, "search", search);
    let _ = isolate.release_str(iso, q);
    let _ = isolate.release_str(iso, search);
    url_rebuild(iso, st);
}
def url_get_attr(iso: isolate.Isolate, this_val: long, idx: long) noalloc -> long {
    let st = url_state_of(iso, this_val);
    if st == 0 { raise_builtin(iso, 1, "Illegal invocation"); return 0 }
    let name = url_attr_name(idx);
    let v = url_sget(iso, st, name);
    if idx == 9 && value.js_is_handle(v, value.TAG_STR) && isolate.str_u16_len(iso, v) == 1
        && isolate.str_char_code_at(iso, v, 0) == 63 { return sval(iso, "") }
    if idx == 10 && value.js_is_handle(v, value.TAG_STR) && isolate.str_u16_len(iso, v) == 1
        && isolate.str_char_code_at(iso, v, 0) == 35 { return sval(iso, "") }
    if idx == 11 { return v }
    v
}
def url_set_attr(iso: isolate.Isolate, this_val: long, args: long, idx: long) noalloc -> long {
    let st = url_state_of(iso, this_val);
    if st == 0 { raise_builtin(iso, 1, "Illegal invocation"); return value.js_undef() }
    let v = to_str_val(iso, arg_at(iso, args, 0));
    if iso.has_exc { return value.js_undef() }
    if idx == 0 { // href
        let na = isolate.alloc_arr(iso, 4);
        let _ = isolate.arr_push(iso, na, v);
        let nu = url_construct(iso, na);
        let _ = isolate.release_arr(iso, na);
        if iso.has_exc { return value.js_undef() }
        if !value.js_is_handle(nu, value.TAG_OBJ) { return value.js_undef() }
        let nst = url_state_of(iso, nu);
        if nst != 0 {
            url_sset(iso, st, "protocol", url_sget(iso, nst, "protocol"));
            url_sset(iso, st, "username", url_sget(iso, nst, "username"));
            url_sset(iso, st, "password", url_sget(iso, nst, "password"));
            url_sset(iso, st, "hostname", url_sget(iso, nst, "hostname"));
            url_sset(iso, st, "port", url_sget(iso, nst, "port"));
            url_sset(iso, st, "pathname", url_sget(iso, nst, "pathname"));
            url_sset(iso, st, "search", url_sget(iso, nst, "search"));
            url_sset(iso, st, "hash", url_sget(iso, nst, "hash"));
            url_sset(iso, st, "opaque", url_sget(iso, nst, "opaque"));
            url_sset(iso, st, "auth", url_sget(iso, nst, "auth"));
            url_rebuild(iso, st);
            url_sync_sp_from_state(iso, st);
        }
        return value.js_undef()
    }
    let proto = url_sget(iso, st, "protocol");
    let opaque = ops.to_boolean(iso, url_sget(iso, st, "opaque"));
    let host_v = url_sget(iso, st, "hostname");
    let no_host = !value.js_is_handle(host_v, value.TAG_STR) || isolate.str_u16_len(iso, host_v) == 0;
    let is_file_p = url_name_eq(iso, proto, "file:");
    if idx == 1 { // protocol
        let raw = v;
        let owned = false;
        let sl = isolate.str_byte_len(iso, v);
        let va = isolate.str_data_addr(iso, v);
        if sl == 0 || isolate.rd8(va + sl - 1) != 58 {
            raw = isolate.str_concat(iso, v, sval(iso, ":"));
            owned = true;
        }
        let sch = url_scheme_lower(iso, raw);
        if sch != 0 {
            let np = isolate.str_concat(iso, sch, sval(iso, ":"));
            url_sset(iso, st, "protocol", np);
            let _ = isolate.release_str(iso, np);
            let _ = isolate.release_str(iso, sch);
        }
        if owned { let _ = isolate.release_str(iso, raw); }
    } else if idx == 2 {
        if !(opaque || is_file_p || no_host) {
            let u = url_pct(iso, v, 4);
            url_sset(iso, st, "username", u);
            let _ = isolate.release_str(iso, u);
        }
    } else if idx == 3 {
        if !(opaque || is_file_p || no_host) {
            let pw = url_pct(iso, v, 4);
            url_sset(iso, st, "password", pw);
            let _ = isolate.release_str(iso, pw);
        }
    } else if idx == 4 || idx == 5 { // host / hostname
        let tmp = isolate.alloc_obj(iso);
        if tmp != 0 {
            let plen = isolate.str_byte_len(iso, proto);
            let name = sval(iso, "");
            if plen > 1 { name = url_slice_b(iso, proto, 0, plen - 1); }
            if url_parse_authority(iso, v, name, tmp) {
                url_sset(iso, st, "hostname", url_sget(iso, tmp, "hostname"));
                if idx == 4 { url_sset(iso, st, "port", url_sget(iso, tmp, "port")); }
            }
            let _ = isolate.release_str(iso, name);
            let _ = isolate.release_obj(iso, tmp);
        }
    } else if idx == 6 { // port
        if !(opaque || is_file_p || no_host) {
            let pv = sval(iso, "");
            let ok = true;
            let sl = isolate.str_byte_len(iso, v);
            let va = isolate.str_data_addr(iso, v);
            let p = 0;
            for i in 0..sl {
                let c = isolate.rd8(va + i);
                if c < 48 || c > 57 { ok = false; break }
                p = p * 10 + (c - 48);
                if p > 65535 { ok = false; break }
            }
            if ok && sl > 0 {
                let plen = isolate.str_byte_len(iso, proto);
                let name = sval(iso, "");
                if plen > 1 { name = url_slice_b(iso, proto, 0, plen - 1); }
                let dp = url_default_port(iso, name);
                let _ = isolate.release_str(iso, name);
                if dp != p { pv = url_int_str(iso, p); }
            }
            if ok { url_sset(iso, st, "port", pv); }
            let _ = isolate.release_str(iso, pv);
        }
    } else if idx == 7 { // pathname
        if !opaque {
            let sp = url_proto_is_special(iso, proto);
            let pn = url_normalize_path(iso, v, sp, is_file_p);
            url_sset(iso, st, "pathname", pn);
            let _ = isolate.release_str(iso, pn);
        }
    } else if idx == 8 { // search
        let raw = v;
        let owned = false;
        let sl = isolate.str_byte_len(iso, v);
        let va = isolate.str_data_addr(iso, v);
        if sl > 0 && isolate.rd8(va) == 63 {
            raw = url_slice_b(iso, v, 1, sl);
            owned = true;
        }
        let enc = url_pct(iso, raw, url_proto_is_special(iso, proto) ? 2 : 1);
        let sv = sval(iso, "");
        if sl > 0 {
            if isolate.str_byte_len(iso, enc) > 0 { sv = isolate.str_concat(iso, sval(iso, "?"), enc); }
            else { sv = sval(iso, "?"); }
        }
        url_sset(iso, st, "search", sv);
        if owned { let _ = isolate.release_str(iso, raw); }
        let _ = isolate.release_str(iso, enc);
        let _ = isolate.release_str(iso, sv);
        url_rebuild(iso, st);
        url_sync_sp_from_state(iso, st);
        return value.js_undef()
    } else if idx == 9 { // hash
        let raw = v;
        let owned = false;
        let sl = isolate.str_byte_len(iso, v);
        let va = isolate.str_data_addr(iso, v);
        if sl > 0 && isolate.rd8(va) == 35 {
            raw = url_slice_b(iso, v, 1, sl);
            owned = true;
        }
        let enc = url_pct(iso, raw, 0);
        let hv = sval(iso, "");
        if sl > 0 {
            if isolate.str_byte_len(iso, enc) > 0 { hv = isolate.str_concat(iso, sval(iso, "#"), enc); }
            else { hv = sval(iso, "#"); }
        }
        url_sset(iso, st, "hash", hv);
        if owned { let _ = isolate.release_str(iso, raw); }
        let _ = isolate.release_str(iso, enc);
        let _ = isolate.release_str(iso, hv);
    }
    url_rebuild(iso, st);
    value.js_undef()
}

def url_construct_legacy(iso: isolate.Isolate, args: long) noalloc -> long {
    let in_v = arg_at(iso, args, 0);
    let input = to_str_val(iso, in_v);
    let base_v = arg_at(iso, args, 1);
    if !value.js_is_undef(base_v) {
        // Minimal relative resolution against base string/URL.
        let b = sval(iso, "");
        let bst = url_state_of(iso, base_v);
        if bst != 0 { b = url_sget(iso, bst, "href"); }
        else { b = to_str_val(iso, base_v); }
        if isolate.str_u16_len(iso, input) > 0 && isolate.str_char_code_at(iso, input, 0) == 47 {
            // find third slash in base scheme://host
            let p1 = str_find_substr(iso, b, sval(iso, "://"), 0);
            if p1 >= 0 {
                let p2 = str_find_ch(iso, b, 47, p1 + 3);
                if p2 >= 0 {
                    let prefix = str_slice_u16(iso, b, 0, p2);
                    let joined = isolate.str_concat(iso, prefix, input);
                    let _ = isolate.release_str(iso, prefix);
                    input = joined;
                }
            }
        }
    }
    let n = isolate.str_u16_len(iso, input);
    let scheme = sval(iso, ""); let auth = sval(iso, ""); let path = sval(iso, ""); let query = sval(iso, ""); let frag = sval(iso, "");
    let p = str_find_substr(iso, input, sval(iso, "://"), 0);
    let rest = 0;
    if p >= 0 {
        scheme = str_slice_u16(iso, input, 0, p);
        rest = p + 3;
        let ae = n;
        let ee = str_find_ch(iso, input, 47, rest); if ee >= 0 && ee < ae { ae = ee; }
        let qe = str_find_ch(iso, input, 63, rest); if qe >= 0 && qe < ae { ae = qe; }
        let fe = str_find_ch(iso, input, 35, rest); if fe >= 0 && fe < ae { ae = fe; }
        auth = str_slice_u16(iso, input, rest, ae);
        rest = ae;
    }
    let qpos = str_find_ch(iso, input, 63, rest);
    let fpos = str_find_ch(iso, input, 35, rest);
    let pend = n;
    if qpos >= 0 { pend = qpos; }
    if fpos >= 0 && fpos < pend { pend = fpos; }
    path = str_slice_u16(iso, input, rest, pend);
    if qpos >= 0 && (fpos < 0 || qpos < fpos) {
        let qend = fpos > qpos ? fpos : n;
        query = str_slice_u16(iso, input, qpos + 1, qend);
    }
    if fpos >= 0 { frag = str_slice_u16(iso, input, fpos + 1, n); }
    let user = sval(iso, ""); let pass = sval(iso, ""); let host = auth; let hostname = auth; let port = sval(iso, "");
    let at = str_find_ch(iso, auth, 64, 0);
    if at >= 0 {
        let ui = str_slice_u16(iso, auth, 0, at);
        host = str_slice_u16(iso, auth, at + 1, isolate.str_u16_len(iso, auth));
        let colon = str_find_ch(iso, ui, 58, 0);
        if colon >= 0 { user = str_slice_u16(iso, ui, 0, colon); pass = str_slice_u16(iso, ui, colon + 1, isolate.str_u16_len(iso, ui)); }
        else { user = ui; }
    }
    let hc = str_find_ch(iso, host, 58, 0);
    if hc >= 0 { hostname = str_slice_u16(iso, host, 0, hc); port = str_slice_u16(iso, host, hc + 1, isolate.str_u16_len(iso, host)); }
    let proto = isolate.str_concat(iso, scheme, sval(iso, ":"));
    let search = sval(iso, "");
    if isolate.str_u16_len(iso, query) > 0 { search = isolate.str_concat(iso, sval(iso, "?"), query); }
    let hash = sval(iso, "");
    if isolate.str_u16_len(iso, frag) > 0 { hash = isolate.str_concat(iso, sval(iso, "#"), frag); }
    let obj = isolate.alloc_obj_proto(iso, isolate.intr_get(iso, 102), isolate.CLS_ORDINARY);
    let sp = usp_from_query(iso, query);
    let state = isolate.alloc_obj(iso);
    if state != 0 {
        let _ = isolate.obj_set_prop(iso, state, isolate.intern_atom_str(iso, "__url"), value.js_bool(true));
        let _ = isolate.obj_set_prop(iso, state, isolate.intern_atom_str(iso, "protocol"), proto);
        let _ = isolate.obj_set_prop(iso, state, isolate.intern_atom_str(iso, "username"), user);
        let _ = isolate.obj_set_prop(iso, state, isolate.intern_atom_str(iso, "password"), pass);
        let _ = isolate.obj_set_prop(iso, state, isolate.intern_atom_str(iso, "hostname"), hostname);
        let _ = isolate.obj_set_prop(iso, state, isolate.intern_atom_str(iso, "port"), port);
        let _ = isolate.obj_set_prop(iso, state, isolate.intern_atom_str(iso, "pathname"), path);
        let _ = isolate.obj_set_prop(iso, state, isolate.intern_atom_str(iso, "search"), search);
        let _ = isolate.obj_set_prop(iso, state, isolate.intern_atom_str(iso, "hash"), hash);
        let _ = isolate.obj_set_prop(iso, state, isolate.intern_atom_str(iso, "searchParams"), sp);
        url_rebuild(iso, state);
        isolate.obj_internal_set(iso, obj, state);
        if value.js_is_handle(sp, value.TAG_OBJ) {
            let _ = isolate.obj_set_prop_attrs(iso, sp, isolate.intern_atom_str(iso, "__urlState"), state, 0, 0, 0);
        }
        let _ = isolate.release_obj(iso, state);
    }
    obj
}

let URL_ENC: [byte; 8192] = [0; 8192];
let URL_PATHIN: [byte; 8192] = [0; 8192];
let URL_PATHOUT: [byte; 8192] = [0; 8192];
let URL_HOSTB: [byte; 2048] = [0; 2048];
let URL_HOSTRAW: [byte; 2048] = [0; 2048];
let URL_PUNY: [byte; 2048] = [0; 2048];
let URL_CP: [long; 2048] = [0; 2048];
let URL_CP2: [long; 2048] = [0; 2048];
let URL_STACK: [long; 512] = [0; 512];
let URL_ENCLEN = 0;
let URL_UTF8NEXT = 0;

def url_lc(c: long) -> long {
    if c >= 65 && c <= 90 { return c + 32 }
    c
}
def url_is_alpha(c: long) -> bool {
    (c >= 65 && c <= 90) || (c >= 97 && c <= 122)
}
def url_is_scheme_char(c: long) -> bool {
    url_is_alpha(c) || (c >= 48 && c <= 57) || c == 43 || c == 45 || c == 46
}
def url_name_eq(iso: isolate.Isolate, sh: long, lit: str) -> bool {
    let n = isolate.str_byte_len(iso, sh);
    if n < 0 || n != len(lit) { return false }
    let a = isolate.str_data_addr(iso, sh);
    for i in 0..n {
        if isolate.rd8(a + i) != (lit[i] as long) { return false }
    }
    true
}
def url_find_byte_sh(iso: isolate.Isolate, sh: long, ch: long, from: long) -> long {
    let n = isolate.str_byte_len(iso, sh);
    if from < 0 { from = 0; }
    let a = isolate.str_data_addr(iso, sh);
    let i = from;
    while i < n {
        if isolate.rd8(a + i) == ch { return i }
        i++;
    }
    return -1
}
def url_slice_b(iso: isolate.Isolate, sh: long, a: long, b: long) -> long {
    let n = isolate.str_byte_len(iso, sh);
    if a < 0 { a = 0; }
    if b > n { b = n; }
    if b <= a { return sval(iso, "") }
    let addr = isolate.str_data_addr(iso, sh);
    isolate.alloc_str_raw(iso, addr + a, b - a, false)
}
def url_clean(iso: isolate.Isolate, sh: long) -> long {
    let n = isolate.str_byte_len(iso, sh);
    let a = isolate.str_data_addr(iso, sh);
    let s = 0;
    while s < n && isolate.rd8(a + s) <= 32 { s++; }
    let e = n;
    while e > s && isolate.rd8(a + e - 1) <= 32 { e--; }
    URL_ENCLEN = 0;
    let i = s;
    while i < e {
        let c = isolate.rd8(a + i);
        if c != 9 && c != 10 && c != 13 {
            if URL_ENCLEN < 8191 {
                URL_ENC[URL_ENCLEN] = c as byte;
                URL_ENCLEN++;
            }
        }
        i++;
    }
    if URL_ENCLEN == 0 { return sval(iso, "") }
    isolate.alloc_str_raw(iso, ptr_addr(&URL_ENC[0]), URL_ENCLEN, false)
}
def url_enc_byte(c: long, mode: long) -> bool {
    if mode == 5 { return c <= 0x1f || c >= 0x7f }
    if c <= 32 || c >= 127 { return true }
    if mode == 0 {
        return c == 34 || c == 60 || c == 62 || c == 96
    }
    if mode == 1 {
        return c == 34 || c == 35 || c == 60 || c == 62
    }
    if mode == 2 {
        return c == 34 || c == 35 || c == 39 || c == 60 || c == 62
    }
    if mode == 3 {
        return c == 34 || c == 35 || c == 60 || c == 62 || c == 63 || c == 94 || c == 96 || c == 123 || c == 125
    }
    c == 34 || c == 35 || c == 60 || c == 62 || c == 63 || c == 96 || c == 123 || c == 125
        || c == 47 || c == 58 || c == 59 || c == 61 || c == 64
        || c == 91 || c == 92 || c == 93 || c == 94 || c == 124
}
def url_pct(iso: isolate.Isolate, sh: long, mode: long) -> long {
    let n = isolate.str_byte_len(iso, sh);
    if n <= 0 { return sval(iso, "") }
    let a = isolate.str_data_addr(iso, sh);
    URL_ENCLEN = 0;
    for i in 0..n {
        let c = isolate.rd8(a + i);
        if url_enc_byte(c, mode) {
            if URL_ENCLEN + 3 < 8192 {
                URL_ENC[URL_ENCLEN] = 37 as byte;
                URL_ENC[URL_ENCLEN + 1] = hex_upper_digit(c >> 4) as byte;
                URL_ENC[URL_ENCLEN + 2] = hex_upper_digit(c & 15) as byte;
                URL_ENCLEN = URL_ENCLEN + 3;
            }
        } else if URL_ENCLEN < 8192 {
            URL_ENC[URL_ENCLEN] = c as byte;
            URL_ENCLEN++;
        }
    }
    if URL_ENCLEN == 0 { return sval(iso, "") }
    isolate.alloc_str_raw(iso, ptr_addr(&URL_ENC[0]), URL_ENCLEN, false)
}
def url_scheme_lower(iso: isolate.Isolate, sh: long) -> long {
    let n = isolate.str_byte_len(iso, sh);
    if n < 2 { return 0 }
    let a = isolate.str_data_addr(iso, sh);
    if !url_is_alpha(isolate.rd8(a)) { return 0 }
    let i = 1;
    while i < n {
        let c = isolate.rd8(a + i);
        if c == 58 {
            for k in 0..i {
                URL_ENC[k] = url_lc(isolate.rd8(a + k)) as byte;
            }
            return isolate.alloc_str_raw(iso, ptr_addr(&URL_ENC[0]), i, false)
        }
        if !url_is_scheme_char(c) { return 0 }
        i++;
    }
    0
}
def url_is_special_name(iso: isolate.Isolate, sh: long) -> bool {
    url_name_eq(iso, sh, "http") || url_name_eq(iso, sh, "https") || url_name_eq(iso, sh, "ws")
        || url_name_eq(iso, sh, "wss") || url_name_eq(iso, sh, "ftp") || url_name_eq(iso, sh, "file")
}
def url_proto_is_special(iso: isolate.Isolate, proto: long) -> bool {
    url_name_eq(iso, proto, "http:") || url_name_eq(iso, proto, "https:") || url_name_eq(iso, proto, "ws:")
        || url_name_eq(iso, proto, "wss:") || url_name_eq(iso, proto, "ftp:") || url_name_eq(iso, proto, "file:")
}
def url_default_port(iso: isolate.Isolate, name: long) -> long {
    if url_name_eq(iso, name, "http") || url_name_eq(iso, name, "ws") { return 80 }
    if url_name_eq(iso, name, "https") || url_name_eq(iso, name, "wss") { return 443 }
    if url_name_eq(iso, name, "ftp") { return 21 }
    return -1
}
def url_int_str(iso: isolate.Isolate, v: long) -> long {
    if v == 0 { return sval(iso, "0") }
    let n = 0;
    let x = v;
    while x > 0 && n < 16 {
        URL_ENC[n] = (48 + x % 10) as byte;
        x = x / 10;
        n++;
    }
    let outn = 0;
    let i = n;
    while i > 0 {
        i--;
        URL_PATHOUT[outn] = URL_ENC[i];
        outn++;
    }
    isolate.alloc_str_raw(iso, ptr_addr(&URL_PATHOUT[0]), outn, false)
}
def url_normalize_path_legacy(iso: isolate.Isolate, raw_sh: long, special: bool) -> long {
    let n = isolate.str_byte_len(iso, raw_sh);
    let a = isolate.str_data_addr(iso, raw_sh);
    let inlen = 0;
    let first_slash = n > 0 && (isolate.rd8(a) == 47 || (special && isolate.rd8(a) == 92));
    if !first_slash {
        URL_PATHIN[0] = 47;
        inlen = 1;
    }
    for i in 0..n {
        let c = isolate.rd8(a + i);
        if special && c == 92 { c = 47; }
        if inlen < 8191 {
            URL_PATHIN[inlen] = c as byte;
            inlen++;
        }
    }
    if inlen == 0 {
        URL_PATHIN[0] = 47;
        inlen = 1;
    }
    let r = 0;
    let w = 0;
    while r < inlen {
        if r + 2 < inlen && (URL_PATHIN[r] as long) == 47 && (URL_PATHIN[r + 1] as long) == 46 && (URL_PATHIN[r + 2] as long) == 47 {
            r = r + 2;
            continue
        }
        if r + 3 < inlen && (URL_PATHIN[r] as long) == 47 && (URL_PATHIN[r + 1] as long) == 46
            && (URL_PATHIN[r + 2] as long) == 46 && (URL_PATHIN[r + 3] as long) == 47 {
            let k = w;
            while k > 0 {
                k--;
                if (URL_PATHOUT[k] as long) == 47 { w = k; break }
            }
            if k == 0 && w > 0 { w = 0; }
            r = r + 3;
            continue
        }
        if r + 2 == inlen && (URL_PATHIN[r] as long) == 47 && (URL_PATHIN[r + 1] as long) == 46 {
            inlen = r + 1;
            continue
        }
        if r + 3 == inlen && (URL_PATHIN[r] as long) == 47 && (URL_PATHIN[r + 1] as long) == 46 && (URL_PATHIN[r + 2] as long) == 46 {
            let k2 = w;
            while k2 > 0 {
                k2--;
                if (URL_PATHOUT[k2] as long) == 47 { w = k2; break }
            }
            if k2 == 0 && w > 0 { w = 0; }
            inlen = r + 1;
            continue
        }
        let e = r;
        if (URL_PATHIN[e] as long) == 47 { e++; }
        while e < inlen && (URL_PATHIN[e] as long) != 47 { e++; }
        let k3 = r;
        while k3 < e && w < 8192 {
            URL_PATHOUT[w] = URL_PATHIN[k3];
            w++;
            k3++;
        }
        r = e;
    }
    if w == 0 {
        URL_PATHOUT[0] = 47;
        w = 1;
    }
    let norm = isolate.alloc_str_raw(iso, ptr_addr(&URL_PATHOUT[0]), w, false);
    let enc = url_pct(iso, norm, 3);
    let _ = isolate.release_str(iso, norm);
    enc
}
def url_pathin_dot_kind(s: long, e: long) -> long {
    let i = s;
    let dots = 0;
    while i < e {
        let c = URL_PATHIN[i] as long;
        if c == 46 {
            dots++;
            i++;
        } else if c == 37 && i + 2 < e {
            let c1 = URL_PATHIN[i + 1] as long;
            let c2 = URL_PATHIN[i + 2] as long;
            if c1 == 50 && (c2 == 101 || c2 == 69) {
                dots++;
                i += 3;
            } else {
                return 0
            }
        } else {
            return 0
        }
        if dots > 2 { return 0 }
    }
    if dots == 1 || dots == 2 { return dots }
    0
}

def url_normalize_path(iso: isolate.Isolate, raw_sh: long, special: bool, is_file: bool) -> long {
    let n = isolate.str_byte_len(iso, raw_sh);
    let a = isolate.str_data_addr(iso, raw_sh);
    let inlen = 0;
    let first_slash = n > 0 && (isolate.rd8(a) == 47 || (special && isolate.rd8(a) == 92));
    if !first_slash {
        URL_PATHIN[0] = 47;
        inlen = 1;
    }
    for i in 0..n {
        let c = isolate.rd8(a + i);
        if special && c == 92 { c = 47; }
        if inlen < 8191 {
            URL_PATHIN[inlen] = c as byte;
            inlen++;
        }
    }
    if inlen == 0 {
        URL_PATHIN[0] = 47;
        inlen = 1;
    }
    if is_file && inlen >= 3 && (URL_PATHIN[0] as long) == 47
        && url_is_alpha(URL_PATHIN[1] as long)
        && ((URL_PATHIN[2] as long) == 58 || (URL_PATHIN[2] as long) == 124)
        && (inlen == 3 || (URL_PATHIN[3] as long) == 47) {
        if (URL_PATHIN[2] as long) == 124 { URL_PATHIN[2] = 58; }
    }
    let out = 0;
    let sp = 0;
    let i = 1;
    let done = false;
    while !done {
        let seg_start = i;
        while i < inlen && (URL_PATHIN[i] as long) != 47 { i++; }
        let seg_end = i;
        let has_slash = i < inlen;
        let kind = url_pathin_dot_kind(seg_start, seg_end);
        if kind == 1 {
            if !has_slash && out < 8192 {
                URL_PATHOUT[out] = 47;
                out++;
            }
        } else if kind == 2 {
            let preserve_drive = false;
            if is_file && sp == 1 && inlen >= 3 && (URL_PATHIN[0] as long) == 47
                && url_is_alpha(URL_PATHIN[1] as long)
                && ((URL_PATHIN[2] as long) == 58 || (URL_PATHIN[2] as long) == 124)
                && (inlen == 3 || (URL_PATHIN[3] as long) == 47) {
                preserve_drive = true;
            }
            if sp > 0 && !preserve_drive {
                sp--;
                out = URL_STACK[sp];
            }
            if !has_slash && out < 8192 {
                URL_PATHOUT[out] = 47;
                out++;
            }
        } else {
            if sp < 512 {
                URL_STACK[sp] = out;
                sp++;
            }
            if out < 8192 {
                URL_PATHOUT[out] = 47;
                out++;
            }
            let k = seg_start;
            while k < seg_end && out < 8192 {
                URL_PATHOUT[out] = URL_PATHIN[k];
                out++;
                k++;
            }
        }
        if !has_slash { done = true; }
        else { i++; }
    }
    if out == 0 {
        URL_PATHOUT[0] = 47;
        out = 1;
    }
    let norm = isolate.alloc_str_raw(iso, ptr_addr(&URL_PATHOUT[0]), out, false);
    let enc = url_pct(iso, norm, 3);
    let _ = isolate.release_str(iso, norm);
    enc
}

def url_ipv4_norm(hlen: long) -> long {
    if hlen <= 0 { return hlen }
    let orig_len = hlen;
    if (URL_HOSTB[hlen - 1] as long) == 46 {
        if hlen >= 2 && (URL_HOSTB[hlen - 2] as long) == 46 { return orig_len }
        hlen = hlen - 1;
    }
    if hlen <= 0 { return orig_len }
    let last_dot = -1;
    for i in 0..hlen {
        if (URL_HOSTB[i] as long) == 46 { last_dot = i; }
    }
    let ls = last_dot + 1;
    if ls >= hlen { return orig_len }
    let numeric = true;
    if hlen - ls >= 2 && (URL_HOSTB[ls] as long) == 48
        && ((URL_HOSTB[ls + 1] as long) == 120 || (URL_HOSTB[ls + 1] as long) == 88) {
        for i in ls + 2..hlen {
            if hval(URL_HOSTB[i] as long) < 0 { numeric = false; }
        }
    } else {
        for i in ls..hlen {
            let c = URL_HOSTB[i] as long;
            if c < 48 || c > 57 { numeric = false; }
        }
    }
    if !numeric { return orig_len }
    let nparts = 0;
    let i = 0;
    while i < hlen {
        let start = i;
        while i < hlen && (URL_HOSTB[i] as long) != 46 { i++; }
        let end = i;
        if end == start { return -1 }
        let base = 10;
        let j = start;
        if end - start >= 2 && (URL_HOSTB[start] as long) == 48
            && ((URL_HOSTB[start + 1] as long) == 120 || (URL_HOSTB[start + 1] as long) == 88) {
            base = 16;
            j = start + 2;
        } else if end - start >= 2 && (URL_HOSTB[start] as long) == 48 {
            base = 8;
            j = start + 1;
        }
        let allow_empty = base == 16 && j >= end;
        let val = 0;
        let digits = 0;
        while j < end {
            let c = URL_HOSTB[j] as long;
            let d = -1;
            if c >= 48 && c <= 57 { d = c - 48; }
            else if c >= 97 && c <= 102 { d = c - 87; }
            else if c >= 65 && c <= 70 { d = c - 55; }
            if d < 0 || d >= base { return -1 }
            val = val * base + d;
            if val > 4294967295 { return -1 }
            digits++;
            j++;
        }
        if (digits < 1 && !allow_empty) || nparts >= 4 { return -1 }
        URL_STACK[nparts] = val;
        nparts++;
        if i < hlen { i++; }
    }
    if nparts < 1 || nparts > 4 { return -1 }
    for k in 0..(nparts - 1) {
        if URL_STACK[k] > 255 { return -1 }
    }
    let last = URL_STACK[nparts - 1];
    let max_last = 256;
    if nparts == 1 { max_last = 4294967296; }
    else if nparts == 2 { max_last = 16777216; }
    else if nparts == 3 { max_last = 65536; }
    if last >= max_last { return -1 }
    let ipval = last;
    for k in 0..(nparts - 1) {
        ipval = ipval + (URL_STACK[k] << (8 * (3 - k)));
    }
    let out = 0;
    for part in 0..4 {
        let b = (ipval >> (8 * (3 - part))) & 255;
        if b >= 100 {
            URL_ENC[out] = (48 + b / 100) as byte;
            out++;
        }
        if b >= 10 {
            URL_ENC[out] = (48 + (b / 10) % 10) as byte;
            out++;
        }
        URL_ENC[out] = (48 + b % 10) as byte;
        out++;
        if part < 3 {
            URL_ENC[out] = 46;
            out++;
        }
    }
    for k in 0..out { URL_HOSTB[k] = URL_ENC[k]; }
    out
}

def url_ipv4_parse_range(start: long, end: long) -> long {
    if end <= start { return -1 }
    if (URL_HOSTB[start] as long) == 46 || (URL_HOSTB[end - 1] as long) == 46 { return -1 }
    let nparts = 0;
    let acc = 0;
    let i = start;
    while i < end {
        let ps = i;
        while i < end && (URL_HOSTB[i] as long) != 46 { i++; }
        let pe = i;
        if pe == ps || pe - ps > 3 { return -1 }
        if pe - ps > 1 && (URL_HOSTB[ps] as long) == 48 { return -1 }
        let val = 0;
        for j in ps..pe {
            let c = URL_HOSTB[j] as long;
            if c < 48 || c > 57 { return -1 }
            val = val * 10 + (c - 48);
        }
        if val > 255 { return -1 }
        acc = acc * 256 + val;
        nparts++;
        if i < end {
            i++;
            if i >= end { return -1 }
        }
    }
    if nparts != 4 { return -1 }
    acc
}

def url_hex_lower_digit(n: long) -> long {
    if n < 10 { return 48 + n }
    87 + n
}

def url_ipv6_norm(hlen: long) -> long {
    if hlen < 4 || (URL_HOSTB[0] as long) != 91 || (URL_HOSTB[hlen - 1] as long) != 93 { return -1 }
    let start = 1;
    let end = hlen - 1;
    let dbl = -1;
    let i = start;
    while i + 1 < end {
        if (URL_HOSTB[i] as long) == 58 && (URL_HOSTB[i + 1] as long) == 58 {
            if dbl >= 0 { return -1 }
            dbl = i;
            i += 2;
        } else {
            i++;
        }
    }
    let left_end = dbl >= 0 ? dbl : end;
    let right_start = dbl >= 0 ? dbl + 2 : end;
    let L = 0;
    let R = 0;
    i = start;
    if i < left_end {
        while true {
            let ts = i;
            while i < left_end && (URL_HOSTB[i] as long) != 58 { i++; }
            let te = i;
            if te == ts { return -1 }
            let has_dot = false;
            for j in ts..te {
                if (URL_HOSTB[j] as long) == 46 { has_dot = true; }
            }
            let last_in_range = i >= left_end;
            if has_dot {
                if !last_in_range || dbl >= 0 { return -1 }
                let v4 = url_ipv4_parse_range(ts, te);
                if v4 < 0 || L + 2 > 8 { return -1 }
                URL_STACK[L] = (v4 >> 16) & 65535;
                URL_STACK[L + 1] = v4 & 65535;
                L += 2;
            } else {
                if te - ts < 1 || te - ts > 4 { return -1 }
                let val = 0;
                for j in ts..te {
                    let h = hval(URL_HOSTB[j] as long);
                    if h < 0 { return -1 }
                    val = val * 16 + h;
                }
                if L >= 8 { return -1 }
                URL_STACK[L] = val;
                L++;
            }
            if last_in_range { break }
            i++;
            if i >= left_end { return -1 }
        }
    }
    if dbl >= 0 && right_start < end {
        i = right_start;
        while true {
            let ts = i;
            while i < end && (URL_HOSTB[i] as long) != 58 { i++; }
            let te = i;
            if te == ts { return -1 }
            let has_dot = false;
            for j in ts..te {
                if (URL_HOSTB[j] as long) == 46 { has_dot = true; }
            }
            let last_in_range = i >= end;
            if has_dot {
                if !last_in_range || R + 2 > 8 { return -1 }
                let v4 = url_ipv4_parse_range(ts, te);
                if v4 < 0 { return -1 }
                URL_STACK[300 + R] = (v4 >> 16) & 65535;
                URL_STACK[300 + R + 1] = v4 & 65535;
                R += 2;
            } else {
                if te - ts < 1 || te - ts > 4 { return -1 }
                let val = 0;
                for j in ts..te {
                    let h = hval(URL_HOSTB[j] as long);
                    if h < 0 { return -1 }
                    val = val * 16 + h;
                }
                if R >= 8 { return -1 }
                URL_STACK[300 + R] = val;
                R++;
            }
            if last_in_range { break }
            i++;
            if i >= end { return -1 }
        }
    }
    if dbl < 0 {
        if L != 8 || R != 0 { return -1 }
    } else {
        if L + R > 7 { return -1 }
        let zeros = 8 - L - R;
        for k in L..(L + zeros) { URL_STACK[k] = 0; }
        for k in 0..R { URL_STACK[8 - R + k] = URL_STACK[300 + k]; }
    }
    let best_start = -1;
    let best_len = 0;
    i = 0;
    while i < 8 {
        if URL_STACK[i] == 0 {
            let j = i;
            while j < 8 && URL_STACK[j] == 0 { j++; }
            let runlen = j - i;
            if runlen > best_len && runlen >= 2 {
                best_len = runlen;
                best_start = i;
            }
            i = j;
        } else {
            i++;
        }
    }
    let out = 0;
    URL_ENC[out] = 91 as byte;
    out++;
    let first = true;
    i = 0;
    while i < 8 {
        if i == best_start {
            URL_ENC[out] = 58 as byte;
            URL_ENC[out + 1] = 58 as byte;
            out += 2;
            i += best_len;
            first = true;
            continue
        }
        if !first {
            URL_ENC[out] = 58 as byte;
            out++;
        }
        let v = URL_STACK[i] as long;
        if v == 0 {
            URL_ENC[out] = 48 as byte;
            out++;
        } else {
            let sh = 12;
            let started = false;
            while sh >= 0 {
                let nib = (v >> sh) & 15;
                if nib != 0 || started {
                    URL_ENC[out] = url_hex_lower_digit(nib) as byte;
                    out++;
                    started = true;
                }
                sh -= 4;
            }
        }
        first = false;
        i++;
    }
    URL_ENC[out] = 93 as byte;
    out++;
    for k in 0..out { URL_HOSTB[k] = URL_ENC[k]; }
    out
}

def url_puny_digit_val(c: long) -> long {
    if c >= 97 && c <= 122 { return c - 97 }
    if c >= 65 && c <= 90 { return c - 65 }
    if c >= 48 && c <= 57 { return c - 48 + 26 }
    return -1
}
def url_puny_digit_ch(d: long) -> long {
    if d < 26 { return 97 + d }
    48 + (d - 26)
}
def url_puny_adapt(delta0: long, numpoints: long, first: bool) -> long {
    let d = delta0;
    if first { d = d / 700; } else { d = d / 2; }
    d = d + d / numpoints;
    let k = 0;
    while d > 455 {
        d = d / 35;
        k = k + 36;
    }
    k + (36 * d) / (d + 38)
}
def url_puny_encode(start: long, end: long) -> long {
    let out = 0;
    let b = 0;
    let total = end - start;
    for i in start..end {
        if URL_CP[i] < 128 {
            if out >= 2048 { return -1 }
            URL_PUNY[out] = URL_CP[i] as byte;
            out++;
            b++;
        }
    }
    let h = b;
    if b > 0 {
        if out >= 2048 { return -1 }
        URL_PUNY[out] = 45 as byte;
        out++;
    }
    let n = 128;
    let delta = 0;
    let bias = 72;
    while h < total {
        let m = 0x7fffffff;
        for i in start..end {
            let cp = URL_CP[i];
            if cp >= n && cp < m { m = cp; }
        }
        if m == 0x7fffffff { return -1 }
        delta = delta + (m - n) * (h + 1);
        if delta > 0x7fffffff || delta < 0 { return -1 }
        n = m;
        for i in start..end {
            let cp = URL_CP[i];
            if cp < n {
                delta++;
                if delta > 0x7fffffff { return -1 }
            } else if cp == n {
                let q = delta;
                let k = 36;
                while true {
                    let t = 1;
                    if k > bias {
                        if k >= bias + 26 { t = 26; } else { t = k - bias; }
                    }
                    if q < t { break }
                    if out >= 2048 { return -1 }
                    URL_PUNY[out] = url_puny_digit_ch(t + (q - t) % (36 - t)) as byte;
                    out++;
                    q = (q - t) / (36 - t);
                    k = k + 36;
                }
                if out >= 2048 { return -1 }
                URL_PUNY[out] = url_puny_digit_ch(q) as byte;
                out++;
                bias = url_puny_adapt(delta, h + 1, h == b);
                delta = 0;
                h++;
            }
        }
        delta++;
        n++;
    }
    out
}
def url_puny_decode_cps(start: long, end: long) -> long {
    let out = 0;
    let last_hyphen = -1;
    for i in start..end {
        if URL_CP[i] == 45 { last_hyphen = i; }
    }
    let basic_end = start;
    if last_hyphen >= start { basic_end = last_hyphen; }
    for i in start..basic_end {
        if URL_CP[i] >= 128 { return -1 }
        if out >= 2048 { return -1 }
        URL_CP2[out] = URL_CP[i];
        out++;
    }
    let pos = start;
    if last_hyphen >= start { pos = last_hyphen + 1; }
    let n = 128;
    let i_out = 0;
    let bias = 72;
    while pos < end {
        let oldi = i_out;
        let w = 1;
        let k = 36;
        while true {
            if pos >= end { return -1 }
            let d = url_puny_digit_val(URL_CP[pos]);
            pos++;
            if d < 0 { return -1 }
            i_out = i_out + d * w;
            if i_out > 0x7fffffff || i_out < 0 { return -1 }
            let t = 1;
            if k > bias {
                if k >= bias + 26 { t = 26; } else { t = k - bias; }
            }
            if d < t { break }
            w = w * (36 - t);
            if w > 0x7fffffff || w < 0 { return -1 }
            k = k + 36;
        }
        if out == 0 { return -1 }
        bias = url_puny_adapt(i_out - oldi, out + 1, oldi == 0);
        n = n + i_out / (out + 1);
        if n > 0x10ffff { return -1 }
        i_out = i_out % (out + 1);
        if out >= 2048 { return -1 }
        let j = out;
        while j > i_out { URL_CP2[j] = URL_CP2[j - 1]; j--; }
        URL_CP2[i_out] = n;
        out++;
        i_out++;
    }
    out
}
def url_utf8_next(addr: long, pos: long, n: long) -> long {
    let b0 = isolate.rd8(addr + pos) as long;
    if b0 < 128 {
        URL_UTF8NEXT = pos + 1;
        return b0
    }
    let need = 0;
    let cp = 0;
    let minv = 0;
    if b0 >= 0xC2 && b0 <= 0xDF {
        need = 1; cp = b0 & 0x1F; minv = 0x80;
    } else if b0 >= 0xE0 && b0 <= 0xEF {
        need = 2; cp = b0 & 0x0F; minv = 0x800;
    } else if b0 >= 0xF0 && b0 <= 0xF4 {
        need = 3; cp = b0 & 0x07; minv = 0x10000;
    } else {
        return -1
    }
    if pos + need >= n { return -1 }
    for j in 1..need + 1 {
        let b = isolate.rd8(addr + pos + j) as long;
        if (b & 0xC0) != 0x80 { return -1 }
        cp = (cp << 6) | (b & 0x3F);
    }
    if cp < minv || cp > 0x10FFFF || (cp >= 0xD800 && cp <= 0xDFFF) { return -1 }
    URL_UTF8NEXT = pos + need + 1;
    cp
}
def url_idna_map_cp(cp0: long) -> long {
    let cp = cp0;
    if cp >= 0x1D400 && cp <= 0x1D419 { return 97 + (cp - 0x1D400) }
    if cp >= 0x1D41A && cp <= 0x1D433 { return 97 + (cp - 0x1D41A) }
    if cp <= 0x1F || (cp >= 0x7F && cp <= 0x9F) { return -1 }
    if cp == 0x00AD || cp == 0x180E || cp == 0x200B || cp == 0x2060 || cp == 0xFEFF { return -2 }
    if cp == 0x3002 || cp == 0xFF0E || cp == 0xFF61 { return 46 }
    if cp >= 0xFF01 && cp <= 0xFF5E { cp = cp - 0xFEE0; }
    if cp == 0x00A0 || cp == 0x3000 || cp == 0xFFFD { return -1 }
    if (cp >= 0xFDD0 && cp <= 0xFDEF) || (cp & 0xFFFF) == 0xFFFE || (cp & 0xFFFF) == 0xFFFF { return -1 }
    if (cp >= 0xE000 && cp <= 0xF8FF) || (cp >= 0xF0000 && cp <= 0xFFFFD) || (cp >= 0x100000 && cp <= 0x10FFFD) { return -1 }
    if cp >= 65 && cp <= 90 { return cp + 32 }
    if cp >= 0xC0 && cp <= 0xD6 { return cp + 32 }
    if cp >= 0xD8 && cp <= 0xDE { return cp + 32 }
    if cp >= 0x100 && cp <= 0x12F { if (cp & 1) == 0 { return cp + 1 } return cp }
    if cp >= 0x132 && cp <= 0x137 { if (cp & 1) == 0 { return cp + 1 } return cp }
    if cp >= 0x139 && cp <= 0x148 { if (cp & 1) == 1 { return cp + 1 } return cp }
    if cp >= 0x14A && cp <= 0x177 { if (cp & 1) == 0 { return cp + 1 } return cp }
    if cp >= 0x179 && cp <= 0x17E { if (cp & 1) == 1 { return cp + 1 } return cp }
    if cp >= 0x391 && cp <= 0x3A1 { return cp + 32 }
    if cp >= 0x3A3 && cp <= 0x3AB { return cp + 32 }
    if cp >= 0x410 && cp <= 0x42F { return cp + 32 }
    if cp >= 0x400 && cp <= 0x40F { return cp + 80 }
    cp
}
def url_forbidden_domain_cp(c: long) -> bool {
    if c <= 0x20 || c == 0x7F || c == 0x25 { return true }
    c == 0x23 || c == 0x2F || c == 0x3A || c == 0x3C || c == 0x3E || c == 0x3F
        || c == 0x40 || c == 0x5B || c == 0x5C || c == 0x5D || c == 0x5E || c == 0x7C
}
def url_idna_validate_label(start: long, end: long) -> bool {
    let has_rtl = false;
    let has_ltr = false;
    let has_en = false;
    let has_an = false;
    let first_rtl = false;
    let last = -1;
    for i in start..end {
        let cp = URL_CP[i];
        if i > start && (cp == 0x200C || cp == 0x200D) { return false }
        if i == start && cp >= 0x300 && cp <= 0x36F { return false }
        let is_rtl = (cp >= 0x590 && cp <= 0x5FF) || (cp >= 0x600 && cp <= 0x6FF)
            || (cp >= 0x700 && cp <= 0x74F) || (cp >= 0x750 && cp <= 0x77F)
            || (cp >= 0x8A0 && cp <= 0x8FF) || (cp >= 0xFB1D && cp <= 0xFDFF)
            || (cp >= 0xFE70 && cp <= 0xFEFF);
        if is_rtl {
            has_rtl = true;
            if i == start { first_rtl = true; }
        } else {
            let is_ltr = (cp >= 65 && cp <= 90) || (cp >= 97 && cp <= 122)
                || (cp >= 0xC0 && cp <= 0x24F) || (cp >= 0x370 && cp <= 0x3FF)
                || (cp >= 0x400 && cp <= 0x4FF);
            if is_ltr { has_ltr = true; }
        }
        if cp >= 48 && cp <= 57 { has_en = true; }
        if cp >= 0x660 && cp <= 0x669 { has_an = true; }
        last = cp;
    }
    if has_rtl {
        if !first_rtl || has_ltr || (has_en && has_an) { return false }
        let ok_end = (last >= 0x590 && last <= 0x8FF) || (last >= 0xFB1D && last <= 0xFEFF)
            || (last >= 48 && last <= 57) || (last >= 0x660 && last <= 0x669)
            || (last >= 0x300 && last <= 0x36F);
        if !ok_end { return false }
    }
    true
}
def url_domain_to_ascii(raw_addr: long, raw_len: long) -> long {
    if raw_len <= 0 { return 0 }
    let all_ascii = true;
    for i in 0..raw_len {
        if isolate.rd8(raw_addr + i) >= 128 { all_ascii = false; break }
    }
    if all_ascii {
        for i in 0..raw_len {
            let c = isolate.rd8(raw_addr + i) as long;
            if url_forbidden_domain_cp(c) { return -1 }
            if c >= 65 && c <= 90 { c = c + 32; }
            URL_HOSTB[i] = c as byte;
        }
        return raw_len
    }
    let cp_n = 0;
    let pos = 0;
    let host_nonascii = false;
    while pos < raw_len {
        let cp = url_utf8_next(raw_addr, pos, raw_len);
        if cp < 0 { return -1 }
        pos = URL_UTF8NEXT;
        let mapped = url_idna_map_cp(cp);
        if mapped == -1 { return -1 }
        if mapped != -2 {
            if cp_n >= 2048 { return -1 }
            URL_CP[cp_n] = mapped;
            if mapped >= 128 { host_nonascii = true; }
            cp_n++;
        }
    }
    if cp_n == 0 { return -1 }
    let out = 0;
    let lab_start = 0;
    let i = 0;
    while i <= cp_n {
        if i == cp_n || URL_CP[i] == 46 {
            let lab_end = i;
            if lab_end > lab_start {
                let has_nonascii = false;
                for j in lab_start..lab_end {
                    if URL_CP[j] >= 128 { has_nonascii = true; }
                    if url_forbidden_domain_cp(URL_CP[j]) { return -1 }
                }
                if !url_idna_validate_label(lab_start, lab_end) { return -1 }
                if !has_nonascii {
                    // Non-ASCII host containing an ASCII xn-- label: validate punycode.
                    if host_nonascii && lab_end - lab_start >= 4
                        && URL_CP[lab_start] == 120 && URL_CP[lab_start + 1] == 110
                        && URL_CP[lab_start + 2] == 45 && URL_CP[lab_start + 3] == 45 {
                        if lab_start + 4 >= lab_end { return -1 }
                        let dn = url_puny_decode_cps(lab_start + 4, lab_end);
                        if dn <= 0 { return -1 }
                        for j in 0..dn {
                            if url_forbidden_domain_cp(URL_CP2[j]) { return -1 }
                        }
                    }
                    for j in lab_start..lab_end {
                        let c = URL_CP[j];
                        if c >= 128 { return -1 }
                        if c >= 65 && c <= 90 { c = c + 32; }
                        if out >= 2048 { return -1 }
                        URL_HOSTB[out] = c as byte;
                        out++;
                    }
                } else {
                    if out + 4 >= 2048 { return -1 }
                    URL_HOSTB[out] = 120; URL_HOSTB[out + 1] = 110;
                    URL_HOSTB[out + 2] = 45; URL_HOSTB[out + 3] = 45;
                    out = out + 4;
                    let plen = url_puny_encode(lab_start, lab_end);
                    if plen < 0 || out + plen > 2048 { return -1 }
                    for j in 0..plen {
                        URL_HOSTB[out] = URL_PUNY[j];
                        out++;
                    }
                }
            }
            if i < cp_n {
                if out >= 2048 { return -1 }
                URL_HOSTB[out] = 46 as byte;
                out++;
            }
            lab_start = i + 1;
        }
        i++;
    }
    if out == 0 { return -1 }
    out
}

def url_parse_authority(iso: isolate.Isolate, auth_sh: long, name_sh: long, st: long) -> bool {
    let n = isolate.str_byte_len(iso, auth_sh);
    let a = isolate.str_data_addr(iso, auth_sh);
    let at = -1;
    for i in 0..n { if isolate.rd8(a + i) == 64 { at = i; } }
    let hostport = auth_sh;
    let hp_owned = false;
    if at >= 0 {
        let ui = url_slice_b(iso, auth_sh, 0, at);
        hostport = url_slice_b(iso, auth_sh, at + 1, n);
        hp_owned = true;
        let colon = url_find_byte_sh(iso, ui, 58, 0);
        if colon >= 0 {
            let us = url_slice_b(iso, ui, 0, colon);
            let ps = url_slice_b(iso, ui, colon + 1, isolate.str_byte_len(iso, ui));
            let ue = url_pct(iso, us, 4);
            let pe = url_pct(iso, ps, 4);
            url_sset(iso, st, "username", ue);
            url_sset(iso, st, "password", pe);
            let _ = isolate.release_str(iso, us);
            let _ = isolate.release_str(iso, ps);
            let _ = isolate.release_str(iso, ue);
            let _ = isolate.release_str(iso, pe);
        } else {
            let ue = url_pct(iso, ui, 4);
            url_sset(iso, st, "username", ue);
            url_sset(iso, st, "password", sval(iso, ""));
            let _ = isolate.release_str(iso, ue);
        }
        let _ = isolate.release_str(iso, ui);
    } else {
        url_sset(iso, st, "username", sval(iso, ""));
        url_sset(iso, st, "password", sval(iso, ""));
    }
    let hn = isolate.str_byte_len(iso, hostport);
    let ha = isolate.str_data_addr(iso, hostport);
    let ipv6 = hn > 0 && isolate.rd8(ha) == 91;
    let special = url_is_special_name(iso, name_sh);
    let is_file = url_name_eq(iso, name_sh, "file");
    let host_end = hn;
    let port_start = hn;
    let had_port_colon = false;
    if ipv6 {
        let close = -1;
        let i = 1;
        while i < hn {
            if isolate.rd8(ha + i) == 93 { close = i; break }
            i++;
        }
        if close < 0 {
            if hp_owned { let _ = isolate.release_str(iso, hostport); }
            return false
        }
        host_end = close + 1;
        if host_end < hn {
            if isolate.rd8(ha + host_end) != 58 {
                if hp_owned { let _ = isolate.release_str(iso, hostport); }
                return false
            }
            port_start = host_end + 1;
            had_port_colon = true;
        }
    } else {
        let colon = -1;
        let i = 0;
        while i < hn {
            if isolate.rd8(ha + i) == 58 {
                if colon >= 0 { colon = i; }
                else { colon = i; }
            }
            i++;
        }
        if colon >= 0 {
            // reject a second colon in the port substring later via digit check
            host_end = colon;
            port_start = colon + 1;
            had_port_colon = true;
        }
    }
    let hlen = 0;
    let i = 0;
    if ipv6 {
        while i < host_end {
            let c = url_lc(isolate.rd8(ha + i));
            if !(c == 91 || c == 93 || c == 58 || c == 46 || (c >= 48 && c <= 57) || (c >= 97 && c <= 102)) {
                if hp_owned { let _ = isolate.release_str(iso, hostport); }
                return false
            }
            if hlen < 2047 {
                URL_HOSTB[hlen] = c as byte;
                hlen++;
            }
            i++;
        }
    } else if !special {
        while i < host_end {
            let c = isolate.rd8(ha + i);
            if c == 0 || c == 9 || c == 10 || c == 13 || c == 32 || c == 35 || c == 47 || c == 58
                || c == 60 || c == 62 || c == 63 || c == 64 || c == 91 || c == 92 || c == 93
                || c == 94 || c == 124 {
                if hp_owned { let _ = isolate.release_str(iso, hostport); }
                return false
            }
            if c <= 0x1F || c == 0x7F || c >= 0x80 {
                if hlen + 3 > 2048 {
                    if hp_owned { let _ = isolate.release_str(iso, hostport); }
                    return false
                }
                URL_HOSTB[hlen] = 37 as byte;
                URL_HOSTB[hlen + 1] = hex_upper_digit(c >> 4) as byte;
                URL_HOSTB[hlen + 2] = hex_upper_digit(c & 15) as byte;
                hlen = hlen + 3;
            } else {
                if hlen >= 2047 {
                    if hp_owned { let _ = isolate.release_str(iso, hostport); }
                    return false
                }
                URL_HOSTB[hlen] = c as byte;
                hlen++;
            }
            i++;
        }
    } else {
        let rlen = 0;
        while i < host_end {
            let c = isolate.rd8(ha + i);
            if c == 37 && i + 2 < host_end {
                let h1 = hval(isolate.rd8(ha + i + 1));
                let h2 = hval(isolate.rd8(ha + i + 2));
                if h1 >= 0 && h2 >= 0 {
                    c = (h1 << 4) | h2;
                    i = i + 2;
                }
            }
            if rlen >= 2048 {
                if hp_owned { let _ = isolate.release_str(iso, hostport); }
                return false
            }
            URL_HOSTRAW[rlen] = c as byte;
            rlen++;
            i++;
        }
        if rlen > 0 {
            let dlen = url_domain_to_ascii(ptr_addr(&URL_HOSTRAW[0]), rlen);
            if dlen < 0 {
                if hp_owned { let _ = isolate.release_str(iso, hostport); }
                return false
            }
            hlen = dlen;
        }
    }
    if ipv6 {
        let nlen = url_ipv6_norm(hlen);
        if nlen < 0 {
            if hp_owned { let _ = isolate.release_str(iso, hostport); }
            return false
        }
        hlen = nlen;
    }
    if special && !is_file && hlen == 0 {
        if hp_owned { let _ = isolate.release_str(iso, hostport); }
        return false
    }
    if !special && hlen == 0 && (at >= 0 || had_port_colon) {
        if hp_owned { let _ = isolate.release_str(iso, hostport); }
        return false
    }
    if special && !ipv6 && hlen > 0 {
        let nlen = url_ipv4_norm(hlen);
        if nlen < 0 {
            if hp_owned { let _ = isolate.release_str(iso, hostport); }
            return false
        }
        hlen = nlen;
    }
    if is_file && hlen == 9 {
        let is_local = (URL_HOSTB[0] as long) == 108 && (URL_HOSTB[1] as long) == 111
            && (URL_HOSTB[2] as long) == 99 && (URL_HOSTB[3] as long) == 97
            && (URL_HOSTB[4] as long) == 108 && (URL_HOSTB[5] as long) == 104
            && (URL_HOSTB[6] as long) == 111 && (URL_HOSTB[7] as long) == 115
            && (URL_HOSTB[8] as long) == 116;
        if is_local { hlen = 0; }
    }
    let host_sh = sval(iso, "");
    if hlen > 0 { host_sh = isolate.alloc_str_raw(iso, ptr_addr(&URL_HOSTB[0]), hlen, false); }
    url_sset(iso, st, "hostname", host_sh);
    if hlen > 0 { let _ = isolate.release_str(iso, host_sh); }
    let port_sh = sval(iso, "");
    if port_start < hn {
        if is_file {
            if hp_owned { let _ = isolate.release_str(iso, hostport); }
            return false
        }
        let p = 0;
        let digits = 0;
        let j = port_start;
        while j < hn {
            let c = isolate.rd8(ha + j);
            if c < 48 || c > 57 {
                if hp_owned { let _ = isolate.release_str(iso, hostport); }
                return false
            }
            p = p * 10 + (c - 48);
            if p > 65535 {
                if hp_owned { let _ = isolate.release_str(iso, hostport); }
                return false
            }
            digits++;
            j++;
        }
        if digits > 0 {
            let dp = url_default_port(iso, name_sh);
            if dp != p { port_sh = url_int_str(iso, p); }
        }
    }
    url_sset(iso, st, "port", port_sh);
    let _ = isolate.release_str(iso, port_sh);
    if hp_owned { let _ = isolate.release_str(iso, hostport); }
    true
}
def url_parse_pq(iso: isolate.Isolate, st: long, rest_sh: long, special: bool, ensure_slash: bool) -> bool {
    let n = isolate.str_byte_len(iso, rest_sh);
    let qpos = url_find_byte_sh(iso, rest_sh, 63, 0);
    let fpos = url_find_byte_sh(iso, rest_sh, 35, 0);
    let pend = n;
    if qpos >= 0 && qpos < pend { pend = qpos; }
    if fpos >= 0 && fpos < pend { pend = fpos; }
    let rawp = url_slice_b(iso, rest_sh, 0, pend);
    let is_file = url_name_eq(iso, url_sget(iso, st, "protocol"), "file:");
    let rawpn = isolate.str_byte_len(iso, rawp);
    let pn = 0;
    if rawpn == 0 && !special {
        pn = sval(iso, "")
    } else {
        let drive_prefix = 0;
        if is_file {
            let oldp = url_sget(iso, st, "pathname");
            if value.js_is_handle(oldp, value.TAG_STR) && isolate.str_byte_len(iso, oldp) >= 3 {
                let oa = isolate.str_data_addr(iso, oldp);
                if isolate.rd8(oa) == 47 && url_is_alpha(isolate.rd8(oa + 1)) && isolate.rd8(oa + 2) == 58 {
                    let rpa = isolate.str_data_addr(iso, rawp);
                    let first_slashish = rawpn > 0 && (isolate.rd8(rpa) == 47 || isolate.rd8(rpa) == 92);
                    let double_lead = rawpn > 1 && (isolate.rd8(rpa + 1) == 47 || isolate.rd8(rpa + 1) == 92);
                    let raw_drive = rawpn >= 3 && first_slashish && url_is_alpha(isolate.rd8(rpa + 1))
                        && (isolate.rd8(rpa + 2) == 58 || isolate.rd8(rpa + 2) == 124);
                    if first_slashish && !double_lead && !raw_drive {
                        drive_prefix = url_slice_b(iso, oldp, 0, 3);
                    }
                }
            }
        }
        let norm = url_normalize_path(iso, rawp, special, is_file);
        if drive_prefix != 0 {
            pn = isolate.str_concat(iso, drive_prefix, norm);
            let _ = isolate.release_str(iso, drive_prefix);
            let _ = isolate.release_str(iso, norm);
        } else {
            pn = norm;
        }
    }
    let _ = isolate.release_str(iso, rawp);
    url_sset(iso, st, "pathname", pn);
    let _ = isolate.release_str(iso, pn);
    if qpos >= 0 && (fpos < 0 || qpos < fpos) {
        let qend = fpos > qpos ? fpos : n;
        let rawq = url_slice_b(iso, rest_sh, qpos + 1, qend);
        let eq = url_pct(iso, rawq, special ? 2 : 1);
        let sq = isolate.str_concat(iso, sval(iso, "?"), eq);
        url_sset(iso, st, "search", sq);
        let _ = isolate.release_str(iso, rawq);
        let _ = isolate.release_str(iso, eq);
        let _ = isolate.release_str(iso, sq);
    } else {
        url_sset(iso, st, "search", sval(iso, ""));
    }
    if fpos >= 0 {
        let rawf = url_slice_b(iso, rest_sh, fpos + 1, n);
        let ef = url_pct(iso, rawf, 0);
        let hh = isolate.str_concat(iso, sval(iso, "#"), ef);
        url_sset(iso, st, "hash", hh);
        let _ = isolate.release_str(iso, rawf);
        let _ = isolate.release_str(iso, ef);
        let _ = isolate.release_str(iso, hh);
    } else {
        url_sset(iso, st, "hash", sval(iso, ""));
    }
    true
}

def url_resolve_relative(iso: isolate.Isolate, st: long, bst: long, rel: long, base_special: bool) -> bool {
    let n = isolate.str_byte_len(iso, rel);
    let qpos = url_find_byte_sh(iso, rel, 63, 0);
    let fpos = url_find_byte_sh(iso, rel, 35, 0);
    let pend = n;
    if qpos >= 0 && qpos < pend { pend = qpos; }
    if fpos >= 0 && fpos < pend { pend = fpos; }
    let pathpart = url_slice_b(iso, rel, 0, pend);
    let is_file = url_name_eq(iso, url_sget(iso, st, "protocol"), "file:");
    let pn0 = isolate.str_byte_len(iso, pathpart);
    let pa0 = isolate.str_data_addr(iso, pathpart);
    let drive_rel = is_file && pn0 >= 2 && url_is_alpha(isolate.rd8(pa0))
        && (isolate.rd8(pa0 + 1) == 58 || isolate.rd8(pa0 + 1) == 124)
        && (pn0 == 2 || isolate.rd8(pa0 + 2) == 47 || isolate.rd8(pa0 + 2) == 92);
    let bpath = url_sget(iso, bst, "pathname");
    let blen = isolate.str_byte_len(iso, bpath);
    let baddr = isolate.str_data_addr(iso, bpath);
    let slash = -1;
    let bi = 0;
    while bi < blen {
        if isolate.rd8(baddr + bi) == 47 { slash = bi; }
        bi++;
    }
    let norm = 0;
    if drive_rel {
        norm = url_normalize_path(iso, pathpart, base_special, true);
        let _ = isolate.release_str(iso, pathpart);
    } else {
        let prefix = sval(iso, "/");
        if slash >= 0 { prefix = url_slice_b(iso, bpath, 0, slash + 1); }
        let merged = isolate.str_concat(iso, prefix, pathpart);
        if slash >= 0 { let _ = isolate.release_str(iso, prefix); }
        let _ = isolate.release_str(iso, pathpart);
        norm = url_normalize_path(iso, merged, base_special, is_file);
        let _ = isolate.release_str(iso, merged);
    }
    url_sset(iso, st, "pathname", norm);
    let _ = isolate.release_str(iso, norm);
    if qpos >= 0 && (fpos < 0 || qpos < fpos) {
        let qend = fpos > qpos ? fpos : n;
        let rawq = url_slice_b(iso, rel, qpos + 1, qend);
        let eq = url_pct(iso, rawq, base_special ? 2 : 1);
        let sq = isolate.str_concat(iso, sval(iso, "?"), eq);
        url_sset(iso, st, "search", sq);
        let _ = isolate.release_str(iso, rawq);
        let _ = isolate.release_str(iso, eq);
        let _ = isolate.release_str(iso, sq);
    } else {
        url_sset(iso, st, "search", sval(iso, ""));
    }
    if fpos >= 0 {
        let rawf = url_slice_b(iso, rel, fpos + 1, n);
        let ef = url_pct(iso, rawf, 0);
        let hh = isolate.str_concat(iso, sval(iso, "#"), ef);
        url_sset(iso, st, "hash", hh);
        let _ = isolate.release_str(iso, rawf);
        let _ = isolate.release_str(iso, ef);
        let _ = isolate.release_str(iso, hh);
    } else {
        url_sset(iso, st, "hash", sval(iso, ""));
    }
    true
}

def url_parse_special_relative(iso: isolate.Isolate, input: long, sch: long, bst: long, st: long) -> bool {
    let slen = isolate.str_byte_len(iso, sch);
    let inlen = isolate.str_byte_len(iso, input);
    if slen + 1 > inlen { return false }
    let rest = url_slice_b(iso, input, slen + 1, inlen);
    let rn = isolate.str_byte_len(iso, rest);
    let ra = isolate.str_data_addr(iso, rest);
    let ok = false;
    if rn == 0 {
        url_copy_base(iso, st, bst);
        url_sset(iso, st, "hash", sval(iso, ""));
        ok = true;
    } else if isolate.rd8(ra) == 63 {
        url_copy_base(iso, st, bst);
        let fpos = url_find_byte_sh(iso, rest, 35, 0);
        let qend = fpos >= 0 ? fpos : rn;
        let rawq = url_slice_b(iso, rest, 1, qend);
        let eq = url_pct(iso, rawq, 2);
        let sq = isolate.str_concat(iso, sval(iso, "?"), eq);
        url_sset(iso, st, "search", sq);
        let _ = isolate.release_str(iso, rawq);
        let _ = isolate.release_str(iso, eq);
        let _ = isolate.release_str(iso, sq);
        if fpos >= 0 {
            let rawf = url_slice_b(iso, rest, fpos + 1, rn);
            let ef = url_pct(iso, rawf, 0);
            let hh = isolate.str_concat(iso, sval(iso, "#"), ef);
            url_sset(iso, st, "hash", hh);
            let _ = isolate.release_str(iso, rawf);
            let _ = isolate.release_str(iso, ef);
            let _ = isolate.release_str(iso, hh);
        } else {
            url_sset(iso, st, "hash", sval(iso, ""));
        }
        ok = true;
    } else if isolate.rd8(ra) == 35 {
        url_copy_base(iso, st, bst);
        let rawf = url_slice_b(iso, rest, 1, rn);
        let ef = url_pct(iso, rawf, 0);
        let hh = isolate.str_concat(iso, sval(iso, "#"), ef);
        url_sset(iso, st, "hash", hh);
        let _ = isolate.release_str(iso, rawf);
        let _ = isolate.release_str(iso, ef);
        let _ = isolate.release_str(iso, hh);
        ok = true;
    } else if (isolate.rd8(ra) == 47 || isolate.rd8(ra) == 92) {
        if rn > 1 && (isolate.rd8(ra + 1) == 47 || isolate.rd8(ra + 1) == 92) {
            let base_proto = url_sget(iso, bst, "protocol");
            let comb = isolate.str_concat(iso, base_proto, rest);
            ok = url_parse_abs(iso, comb, st);
            let _ = isolate.release_str(iso, comb);
        } else {
            url_copy_base(iso, st, bst);
            ok = url_parse_pq(iso, st, rest, true, true);
        }
    } else {
        url_copy_base(iso, st, bst);
        ok = url_resolve_relative(iso, st, bst, rest, true);
    }
    let _ = isolate.release_str(iso, rest);
    ok
}

def url_set_query_hash(iso: isolate.Isolate, st: long, rest: long, qpos: long, fpos: long, n: long, special: bool) -> void {
    if qpos >= 0 && (fpos < 0 || qpos < fpos) {
        let qend = fpos > qpos ? fpos : n;
        let rawq = url_slice_b(iso, rest, qpos + 1, qend);
        let eq = url_pct(iso, rawq, special ? 2 : 1);
        let sq = isolate.str_concat(iso, sval(iso, "?"), eq);
        url_sset(iso, st, "search", sq);
        let _ = isolate.release_str(iso, rawq);
        let _ = isolate.release_str(iso, eq);
        let _ = isolate.release_str(iso, sq);
    } else {
        url_sset(iso, st, "search", sval(iso, ""))
    }
    if fpos >= 0 {
        let rawf = url_slice_b(iso, rest, fpos + 1, n);
        let ef = url_pct(iso, rawf, 0);
        let hh = isolate.str_concat(iso, sval(iso, "#"), ef);
        url_sset(iso, st, "hash", hh);
        let _ = isolate.release_str(iso, rawf);
        let _ = isolate.release_str(iso, ef);
        let _ = isolate.release_str(iso, hh);
    } else {
        url_sset(iso, st, "hash", sval(iso, ""))
    }
}

def url_parse_file_abs(iso: isolate.Isolate, rest_sh: long, st: long) -> bool {
    let n = isolate.str_byte_len(iso, rest_sh);
    let qpos = url_find_byte_sh(iso, rest_sh, 63, 0);
    let fpos = url_find_byte_sh(iso, rest_sh, 35, 0);
    let pend = n;
    if qpos >= 0 && qpos < pend { pend = qpos; }
    if fpos >= 0 && fpos < pend { pend = fpos; }
    let pathraw = url_slice_b(iso, rest_sh, 0, pend);
    let pn = isolate.str_byte_len(iso, pathraw);
    let pa = isolate.str_data_addr(iso, pathraw);
    let path_seg = pathraw;
    let seg_owned = false;
    if pn >= 2 && (isolate.rd8(pa) == 47 || isolate.rd8(pa) == 92)
        && (isolate.rd8(pa + 1) == 47 || isolate.rd8(pa + 1) == 92) {
        let rest2 = url_slice_b(iso, pathraw, 2, pn);
        let rn2 = isolate.str_byte_len(iso, rest2);
        let ra2 = isolate.str_data_addr(iso, rest2);
        let he = 0;
        while he < rn2 && isolate.rd8(ra2 + he) != 47 && isolate.rd8(ra2 + he) != 92 { he++; }
        let hostraw = url_slice_b(iso, rest2, 0, he);
        let pathpart = url_slice_b(iso, rest2, he, rn2);
        let hl = isolate.str_byte_len(iso, hostraw);
        let ha = isolate.str_data_addr(iso, hostraw);
        let is_drive = hl == 2 && url_is_alpha(isolate.rd8(ha))
            && (isolate.rd8(ha + 1) == 58 || isolate.rd8(ha + 1) == 124);
        if is_drive {
            url_sset(iso, st, "hostname", sval(iso, ""));
            url_sset(iso, st, "port", sval(iso, ""));
            let lead = isolate.str_concat(iso, sval(iso, "/"), hostraw);
            path_seg = isolate.str_concat(iso, lead, pathpart);
            let _ = isolate.release_str(iso, lead);
            let _ = isolate.release_str(iso, hostraw);
            let _ = isolate.release_str(iso, pathpart);
            seg_owned = true;
        } else {
            let okh = url_parse_authority(iso, hostraw, sval(iso, "file"), st);
            let _ = isolate.release_str(iso, hostraw);
            if !okh {
                let _ = isolate.release_str(iso, pathpart);
                let _ = isolate.release_str(iso, rest2);
                let _ = isolate.release_str(iso, pathraw);
                return false
            }
            path_seg = pathpart;
            seg_owned = true;
        }
        let _ = isolate.release_str(iso, rest2);
    } else {
        url_sset(iso, st, "hostname", sval(iso, ""));
        url_sset(iso, st, "port", sval(iso, ""));
    }
    let pnorm = url_normalize_path(iso, path_seg, true, true);
    url_sset(iso, st, "pathname", pnorm);
    let _ = isolate.release_str(iso, pnorm);
    if seg_owned { let _ = isolate.release_str(iso, path_seg); }
    let _ = isolate.release_str(iso, pathraw);
    url_set_query_hash(iso, st, rest_sh, qpos, fpos, n, true);
    url_sset(iso, st, "opaque", value.js_bool(false));
    url_sset(iso, st, "auth", value.js_bool(true));
    true
}

def url_copy_base(iso: isolate.Isolate, dst: long, src: long) -> void {
    url_sset(iso, dst, "protocol", url_sget(iso, src, "protocol"));
    url_sset(iso, dst, "username", url_sget(iso, src, "username"));
    url_sset(iso, dst, "password", url_sget(iso, src, "password"));
    url_sset(iso, dst, "hostname", url_sget(iso, src, "hostname"));
    url_sset(iso, dst, "port", url_sget(iso, src, "port"));
    url_sset(iso, dst, "pathname", url_sget(iso, src, "pathname"));
    url_sset(iso, dst, "search", url_sget(iso, src, "search"));
    url_sset(iso, dst, "hash", url_sget(iso, src, "hash"));
    url_sset(iso, dst, "opaque", url_sget(iso, src, "opaque"));
    url_sset(iso, dst, "auth", url_sget(iso, src, "auth"));
}
def url_parse_abs(iso: isolate.Isolate, cleaned: long, st: long) -> bool {
    let sch = url_scheme_lower(iso, cleaned);
    if sch == 0 { return false }
    let slen = isolate.str_byte_len(iso, sch);
    let clen = isolate.str_byte_len(iso, cleaned);
    let rest = url_slice_b(iso, cleaned, slen + 1, clen);
    let proto = isolate.str_concat(iso, sch, sval(iso, ":"));
    url_sset(iso, st, "protocol", proto);
    url_sset(iso, st, "username", sval(iso, ""));
    url_sset(iso, st, "password", sval(iso, ""));
    url_sset(iso, st, "hostname", sval(iso, ""));
    url_sset(iso, st, "port", sval(iso, ""));
    url_sset(iso, st, "search", sval(iso, ""));
    url_sset(iso, st, "hash", sval(iso, ""));
    url_sset(iso, st, "auth", value.js_bool(false));
    let special = url_is_special_name(iso, sch);
    let is_file = url_name_eq(iso, sch, "file");
    if is_file {
        let okf = url_parse_file_abs(iso, rest, st);
        let _ = isolate.release_str(iso, rest);
        let _ = isolate.release_str(iso, sch);
        let _ = isolate.release_str(iso, proto);
        return okf
    }
    let rn = isolate.str_byte_len(iso, rest);
    let ra = isolate.str_data_addr(iso, rest);
    let pos = 0;
    let authority = false;
    if is_file {
        authority = true;
        if rn >= 2 && isolate.rd8(ra) == 47 && isolate.rd8(ra + 1) == 47 { pos = 2; }
        else if rn >= 1 && isolate.rd8(ra) == 47 { pos = 0; }
    } else if special {
        authority = true;
        while pos < rn && (isolate.rd8(ra + pos) == 47 || isolate.rd8(ra + pos) == 92) { pos++; }
    } else if rn >= 2 && isolate.rd8(ra) == 47 && isolate.rd8(ra + 1) == 47 {
        authority = true;
        pos = 2;
    }
    if authority {
        let ae = pos;
        while ae < rn {
            let c = isolate.rd8(ra + ae);
            if c == 47 || c == 63 || c == 35 { break }
            if special && c == 92 { break }
            ae++;
        }
        let auth_sh = url_slice_b(iso, rest, pos, ae);
        let okh = url_parse_authority(iso, auth_sh, sch, st);
        let _ = isolate.release_str(iso, auth_sh);
        if okh {
            if is_file && ae == pos && rn > pos {
                // no host; path follows
            }
            let rem = url_slice_b(iso, rest, ae, rn);
            let okp = url_parse_pq(iso, st, rem, special, true);
            let _ = isolate.release_str(iso, rem);
            if okp {
                url_sset(iso, st, "opaque", value.js_bool(false));
                url_sset(iso, st, "auth", value.js_bool(true));
            } else {
                okh = false;
            }
        }
        if !okh {
            let _ = isolate.release_str(iso, rest);
            let _ = isolate.release_str(iso, sch);
            let _ = isolate.release_str(iso, proto);
            return false
        }
    } else if !special && rn > 0 && isolate.rd8(ra) == 47 {
        let okp2 = url_parse_pq(iso, st, rest, false, true);
        let _ = isolate.release_str(iso, rest);
        let _ = isolate.release_str(iso, sch);
        let _ = isolate.release_str(iso, proto);
        if !okp2 { return false }
        url_sset(iso, st, "opaque", value.js_bool(false));
        return true
    } else {
        let qpos = url_find_byte_sh(iso, rest, 63, 0);
        let fpos = url_find_byte_sh(iso, rest, 35, 0);
        let pend = rn;
        if qpos >= 0 && qpos < pend { pend = qpos; }
        if fpos >= 0 && fpos < pend { pend = fpos; }
        let rawp = url_slice_b(iso, rest, 0, pend);
        let rpn = isolate.str_byte_len(iso, rawp);
        let rpa = isolate.str_data_addr(iso, rawp);
        let ep = 0;
        if rpn > 0 && (qpos >= 0 || fpos >= 0) && isolate.rd8(rpa + rpn - 1) == 32 {
            let pre = url_slice_b(iso, rawp, 0, rpn - 1);
            let pe = url_pct(iso, pre, 5);
            ep = isolate.str_concat(iso, pe, sval(iso, "%20"));
            let _ = isolate.release_str(iso, pre);
            let _ = isolate.release_str(iso, pe);
        } else {
            ep = url_pct(iso, rawp, 5);
        }
        url_sset(iso, st, "pathname", ep);
        let _ = isolate.release_str(iso, rawp);
        let _ = isolate.release_str(iso, ep);
        if qpos >= 0 && (fpos < 0 || qpos < fpos) {
            let qend = fpos > qpos ? fpos : rn;
            let rawq = url_slice_b(iso, rest, qpos + 1, qend);
            let eq = url_pct(iso, rawq, 1);
            let sq = isolate.str_concat(iso, sval(iso, "?"), eq);
            url_sset(iso, st, "search", sq);
            let _ = isolate.release_str(iso, rawq);
            let _ = isolate.release_str(iso, eq);
            let _ = isolate.release_str(iso, sq);
        }
        if fpos >= 0 {
            let rawf = url_slice_b(iso, rest, fpos + 1, rn);
            let ef = url_pct(iso, rawf, 0);
            let hh = isolate.str_concat(iso, sval(iso, "#"), ef);
            url_sset(iso, st, "hash", hh);
            let _ = isolate.release_str(iso, rawf);
            let _ = isolate.release_str(iso, ef);
            let _ = isolate.release_str(iso, hh);
        }
        url_sset(iso, st, "opaque", value.js_bool(true));
    }
    let _ = isolate.release_str(iso, rest);
    let _ = isolate.release_str(iso, sch);
    let _ = isolate.release_str(iso, proto);
    true
}
def url_make_object(iso: isolate.Isolate, st: long) -> long {
    url_sset(iso, st, "__url", value.js_bool(true));
    let search = url_sget(iso, st, "search");
    let q = sval(iso, "");
    if value.js_is_handle(search, value.TAG_STR) && isolate.str_byte_len(iso, search) > 0
        && isolate.rd8(isolate.str_data_addr(iso, search)) == 63 {
        q = url_slice_b(iso, search, 1, isolate.str_byte_len(iso, search));
    }
    let sp = usp_from_query(iso, q);
    if !value.js_is_handle(sp, value.TAG_OBJ) { sp = isolate.alloc_obj(iso); }
    url_sset(iso, st, "searchParams", sp);
    if value.js_is_handle(sp, value.TAG_OBJ) {
        let _ = isolate.obj_set_prop_attrs(iso, sp, isolate.intern_atom_str(iso, "__urlState"), st, 0, 0, 0);
        let _ = isolate.release_obj(iso, sp);
    }
    if value.js_is_handle(q, value.TAG_STR) && q != search { let _ = isolate.release_str(iso, q); }
    url_rebuild(iso, st);
    let obj = isolate.alloc_obj_proto(iso, isolate.intr_get(iso, 102), isolate.CLS_ORDINARY);
    if obj == 0 { return 0 }
    isolate.obj_internal_set(iso, obj, st);
    obj
}
def url_construct(iso: isolate.Isolate, args: long) noalloc -> long {
    let input_raw = to_str_val(iso, arg_at(iso, args, 0));
    if iso.has_exc { return 0 }
    let input = url_clean(iso, input_raw);
    let base_v = arg_at(iso, args, 1);
    let has_base = !value.js_is_undef(base_v) && !value.js_is_null(base_v);
    let bst = 0;
    let bst_owned = 0;
    if has_base {
        bst = url_state_of(iso, base_v);
        if bst == 0 {
            let braw = to_str_val(iso, base_v);
            if iso.has_exc { let _ = isolate.release_str(iso, input); return 0 }
            let bclean = url_clean(iso, braw);
            let tmp = isolate.alloc_obj(iso);
            if tmp == 0 {
                let _ = isolate.release_str(iso, bclean);
                let _ = isolate.release_str(iso, input);
                raise_builtin(iso, 1, "Invalid base URL");
                return 0
            }
            let okb = url_parse_abs(iso, bclean, tmp);
            let _ = isolate.release_str(iso, bclean);
            if !okb {
                let _ = isolate.release_obj(iso, tmp);
                let _ = isolate.release_str(iso, input);
                raise_builtin(iso, 1, "Invalid base URL");
                return 0
            }
            bst = tmp;
            bst_owned = tmp;
        }
    }
    let st = isolate.alloc_obj(iso);
    if st == 0 {
        if bst_owned != 0 { let _ = isolate.release_obj(iso, bst_owned); }
        let _ = isolate.release_str(iso, input);
        raise_builtin(iso, 1, "Invalid URL");
        return 0
    }
    let ok = false;
    let inlen = isolate.str_byte_len(iso, input);
    if !has_base {
        if inlen > 0 { ok = url_parse_abs(iso, input, st); }
    } else {
        let ia = isolate.str_data_addr(iso, input);
        let first = inlen > 0 ? isolate.rd8(ia) : 0;
        let base_proto = url_sget(iso, bst, "protocol");
        let base_special = url_proto_is_special(iso, base_proto);
        let base_opaque = ops.to_boolean(iso, url_sget(iso, bst, "opaque"));
        if inlen == 0 {
            url_copy_base(iso, st, bst);
            url_sset(iso, st, "hash", sval(iso, ""));
            ok = true;
        } else if first == 35 {
            url_copy_base(iso, st, bst);
            let rawf = url_slice_b(iso, input, 1, inlen);
            let ef = url_pct(iso, rawf, 0);
            let hh = isolate.str_concat(iso, sval(iso, "#"), ef);
            url_sset(iso, st, "hash", hh);
            let _ = isolate.release_str(iso, rawf);
            let _ = isolate.release_str(iso, ef);
            let _ = isolate.release_str(iso, hh);
            ok = true;
        } else if first == 63 {
            if base_opaque {
                ok = false
            } else {
                url_copy_base(iso, st, bst);
                let fpos = url_find_byte_sh(iso, input, 35, 0);
                let qend = fpos >= 0 ? fpos : inlen;
                let rawq = url_slice_b(iso, input, 1, qend);
                let eq = url_pct(iso, rawq, base_special ? 2 : 1);
                let sq = isolate.str_concat(iso, sval(iso, "?"), eq);
                url_sset(iso, st, "search", sq);
                let _ = isolate.release_str(iso, rawq);
                let _ = isolate.release_str(iso, eq);
                let _ = isolate.release_str(iso, sq);
                if fpos >= 0 {
                    let rawf = url_slice_b(iso, input, fpos + 1, inlen);
                    let ef = url_pct(iso, rawf, 0);
                    let hh = isolate.str_concat(iso, sval(iso, "#"), ef);
                    url_sset(iso, st, "hash", hh);
                    let _ = isolate.release_str(iso, rawf);
                    let _ = isolate.release_str(iso, ef);
                    let _ = isolate.release_str(iso, hh);
                } else {
                    url_sset(iso, st, "hash", sval(iso, ""));
                }
                ok = true;
            }
        } else if (first == 47 && inlen > 1 && isolate.rd8(ia + 1) == 47)
            || (base_special && (first == 47 || first == 92) && inlen > 1 && (isolate.rd8(ia + 1) == 47 || isolate.rd8(ia + 1) == 92)) {
            if base_opaque || (!(first == 47 && inlen > 1 && isolate.rd8(ia + 1) == 47) && !base_special) {
                ok = false;
            } else {
                let comb = isolate.str_concat(iso, base_proto, input);
                ok = url_parse_abs(iso, comb, st);
                let _ = isolate.release_str(iso, comb);
            }
        } else if first == 47 || (base_special && first == 92) {
            if base_opaque {
                ok = false
            } else {
                url_copy_base(iso, st, bst);
                ok = url_parse_pq(iso, st, input, base_special, true);
            }
        } else {
            let sch = url_scheme_lower(iso, input);
            if sch != 0 {
                let proto_tmp = isolate.str_concat(iso, sch, sval(iso, ":"));
                let same_special = base_special && isolate.str_eq(iso, base_proto, proto_tmp);
                let _ = isolate.release_str(iso, proto_tmp);
                if same_special {
                    ok = url_parse_special_relative(iso, input, sch, bst, st);
                } else {
                    ok = url_parse_abs(iso, input, st);
                }
                let _ = isolate.release_str(iso, sch);
            } else {
                let opaque = ops.to_boolean(iso, url_sget(iso, bst, "opaque"));
                if opaque {
                    ok = false;
                } else {
                    url_copy_base(iso, st, bst);
                    ok = url_resolve_relative(iso, st, bst, input, base_special);
                }
            }
        }
    }
    let _ = isolate.release_str(iso, input);
    if bst_owned != 0 { let _ = isolate.release_obj(iso, bst_owned); }
    if !ok {
        let _ = isolate.release_obj(iso, st);
        raise_builtin(iso, 1, "Invalid URL");
        return 0
    }
    let obj = url_make_object(iso, st);
    let _ = isolate.release_obj(iso, st);
    if obj == 0 {
        raise_builtin(iso, 1, "Invalid URL");
        return 0
    }
    obj
}

let UUID_BYTES: [byte; 16] = [0; 16];
let UUID_OUT: [byte; 36] = [0; 36];
def crypto_random_uuid_impl(iso: isolate.Isolate) noalloc -> long {
    let state = isolate.intr_get(iso, INTR_CRYPTO_STATE);
    let rng = value.js_is_number(state) ? value.js_as_int(state) : (clock_us() as long) ^ 0x2545F4914F6CDD1D;
    for i in 0..16 {
        rng = rng ^ (rng << 13);
        rng = rng ^ (rng >> 7);
        rng = rng ^ (rng << 17);
        let b = rng & 0xff;
        if i == 6 { b = (b & 0x0f) | 0x40; }
        if i == 8 { b = (b & 0x3f) | 0x80; }
        UUID_BYTES[i] = b as byte;
    }
    isolate.intr_set(iso, INTR_CRYPTO_STATE, value.js_int(rng));
    let p = 0;
    for i in 0..16 {
        if i == 4 || i == 6 || i == 8 || i == 10 { UUID_OUT[p] = 45 as byte; p++; }
        let b = UUID_BYTES[i] as long;
        let hi = (b >> 4) & 15;
        let lo = b & 15;
        UUID_OUT[p] = (hi < 10 ? 48 + hi : 87 + hi) as byte; p++;
        UUID_OUT[p] = (lo < 10 ? 48 + lo : 87 + lo) as byte; p++;
    }
    isolate.alloc_str_raw(iso, ptr_addr(&UUID_OUT[0]), 36, false)
}
def url_try_parse_value(iso: isolate.Isolate, args: long) noalloc -> long {
    let obj = url_construct(iso, args);
    if iso.has_exc {
        let e = iso.pending_exc;
        iso.has_exc = false;
        iso.pending_exc = value.js_undef();
        if value.js_is_handle(e, value.TAG_OBJ) { isolate.release_val(iso, e); }
        if obj != 0 { isolate.release_val(iso, obj); }
        return 0
    }
    if obj != 0 && value.js_is_handle(obj, value.TAG_OBJ) { return obj }
    if obj != 0 { isolate.release_val(iso, obj); }
    0
}
def url_basic_valid(iso: isolate.Isolate, args: long) noalloc -> bool {
    let input = to_str_val(iso, arg_at(iso, args, 0));
    let n = isolate.str_u16_len(iso, input);
    if n == 0 { return false }
    let colon = str_find_ch(iso, input, 58, 0);
    if colon > 0 {
        let c0 = isolate.str_char_code_at(iso, input, 0);
        if (c0 >= 65 && c0 <= 90) || (c0 >= 97 && c0 <= 122) { return true }
    }
    let bv = arg_at(iso, args, 1);
    !value.js_is_undef(bv) && !value.js_is_null(bv)
}
def abort_signal_new(iso: isolate.Isolate) noalloc -> long {
    let sig = isolate.alloc_obj_proto(iso, isolate.intr_get(iso, 105), isolate.CLS_ORDINARY);
    let listeners = isolate.alloc_arr(iso, 8);
    isolate.obj_internal_set(iso, sig, listeners);
    let _ = isolate.release_arr(iso, listeners);
    let _ = isolate.obj_set_prop(iso, sig, isolate.intern_atom_str(iso, "aborted"), value.js_bool(false));
    let _ = isolate.obj_set_prop(iso, sig, isolate.intern_atom_str(iso, "reason"), value.js_undef());
    let _ = isolate.obj_set_prop(iso, sig, isolate.intern_atom_str(iso, "onabort"), value.js_null());
    sig
}
def abort_controller_new(iso: isolate.Isolate) noalloc -> long {
    let sig = abort_signal_new(iso);
    let ctl = isolate.alloc_obj_proto(iso, isolate.intr_get(iso, 104), isolate.CLS_ORDINARY);
    let _ = isolate.obj_set_prop(iso, ctl, isolate.intern_atom_str(iso, "signal"), sig);
    ctl
}
def abort_signal_add_impl(iso: isolate.Isolate, sig: long, args: long) noalloc -> long {
    let fn = arg_at(iso, args, 1);
    if value.js_is_handle(fn, value.TAG_CLOSURE) && isolate.closure_alive(iso, fn) {
        let list = isolate.obj_internal_get(iso, sig);
        if value.js_is_handle(list, value.TAG_ARR) { let _ = isolate.arr_push(iso, list, fn); }
    }
    value.js_undef()
}
def abort_signal_remove_impl(iso: isolate.Isolate, sig: long, args: long) noalloc -> long {
    let fn = arg_at(iso, args, 1);
    let list = isolate.obj_internal_get(iso, sig);
    if value.js_is_handle(list, value.TAG_ARR) {
        let n = isolate.arr_len(iso, list);
        let out = isolate.alloc_arr(iso, 8);
        for i in 0..n { let v = isolate.arr_get(iso, list, i); if v != fn { let _ = isolate.arr_push(iso, out, v); } }
        isolate.obj_internal_set(iso, sig, out);
        let _ = isolate.release_arr(iso, out);
    }
    value.js_undef()
}
def usp_pairs_for_each(iso: isolate.Isolate, obj: long, idx: long, fn: long, this_arg: long, depth: long) noalloc -> long {
    // Helper for VM special: returns callback handle/value pair via out global? unused placeholder.
    value.js_undef()
}
def crypto_fill(iso: isolate.Isolate, ta: long) noalloc -> long {
    let meta = ta_meta(iso, ta);
    if meta == 0 { raise_builtin(iso, 1, "crypto.getRandomValues requires an integer TypedArray"); return value.js_undef() }
    let buf = isolate.arr_get(iso, meta, 0);
    let off = value.js_as_int(isolate.arr_get(iso, meta, 1));
    let len = value.js_as_int(isolate.arr_get(iso, meta, 2));
    let kind = value.js_as_int(isolate.arr_get(iso, meta, 3));
    let cnt = len * ta_elem_size(kind);
    let bytes = ab_bytes(iso, buf);
    let state = isolate.intr_get(iso, INTR_CRYPTO_STATE);
    let rng = value.js_is_number(state) ? value.js_as_int(state) : (clock_us() as long) ^ 0x2545F4914F6CDD1D;
    for i in 0..cnt {
        rng = rng ^ (rng << 13);
        rng = rng ^ (rng >> 7);
        rng = rng ^ (rng << 17);
        let _ = isolate.arr_set(iso, bytes, off + i, value.js_from_int(rng & 0xff));
    }
    isolate.intr_set(iso, INTR_CRYPTO_STATE, value.js_int(rng));
    ta
}

// --- DataView methods ---
def dv_meta(iso: isolate.Isolate, obj: long) noalloc -> long {
    if !value.js_is_handle(obj, value.TAG_OBJ) || isolate.obj_class(iso, obj) != isolate.CLS_DATAVIEW { return 0 }
    let m = isolate.obj_internal_get(iso, obj);
    if value.js_is_handle(m, value.TAG_ARR) && isolate.arr_len(iso, m) >= 3 { return m }
    0
}
def dv_get_impl(iso: isolate.Isolate, this_val: long, args: long, kind: long) noalloc -> long {
    let m = dv_meta(iso, this_val);
    if m == 0 { raise_builtin(iso, 1, "DataView method called on incompatible receiver"); return 0 }
    let off = to_int_arg(iso, args, 0, 0);
    let little = value.js_is_undef(arg_at(iso, args, 1)) ? false : ops.to_boolean(iso, arg_at(iso, args, 1));
    let es = 1; if kind == 2 || kind == 3 { es = 2; } else if kind == 4 || kind == 5 || kind == 6 { es = 4; } else if kind == 7 { es = 8; }
    let vlen = value.js_as_int(isolate.arr_get(iso, m, 2));
    if off < 0 || off + es > vlen { raise_builtin(iso, 2, "Offset is outside the bounds of the DataView"); return 0 }
    let buf = isolate.arr_get(iso, m, 0);
    let base_off = value.js_as_int(isolate.arr_get(iso, m, 1)) + off;
    let bytes = ab_bytes(iso, buf);
    let u = 0;
    if little || es == 1 { u = bytes_read_u(iso, bytes, base_off, es); }
    else {
        for i in 0..es {
            let b = value.js_as_int(isolate.arr_get(iso, bytes, base_off + i)) & 0xff;
            u = (u << 8) | b;
        }
    }
    if kind == 0 { let uu = u & 0xff; return value.js_from_int(uu >= 128 ? uu - 256 : uu) }
    if kind == 1 { return value.js_from_int(u & 0xff) }
    if kind == 2 { let uu = u & 0xffff; return value.js_from_int(uu >= 32768 ? uu - 65536 : uu) }
    if kind == 3 { return value.js_from_int(u & 0xffff) }
    if kind == 4 { let uu = u & 0xffffffff; return value.js_from_int(uu >= 2147483648 ? uu - 4294967296 : uu) }
    if kind == 5 { return value.js_from_int(u & 0xffffffff) }
    if kind == 6 { return value.js_number(f64_from_f32_bits(u & 0xffffffff)) }
    if kind == 7 { return value.js_number(math.bitsf(u)) }
    value.js_undef()
}
def dv_set_impl(iso: isolate.Isolate, this_val: long, args: long, kind: long) noalloc -> long {
    let m = dv_meta(iso, this_val);
    if m == 0 { raise_builtin(iso, 1, "DataView method called on incompatible receiver"); return 0 }
    let off = to_int_arg(iso, args, 0, 0);
    let val_v = arg_at(iso, args, 1);
    let little = value.js_is_undef(arg_at(iso, args, 2)) ? false : ops.to_boolean(iso, arg_at(iso, args, 2));
    let es = 1; if kind == 2 || kind == 3 { es = 2; } else if kind == 4 || kind == 5 || kind == 6 { es = 4; } else if kind == 7 { es = 8; }
    let vlen = value.js_as_int(isolate.arr_get(iso, m, 2));
    if off < 0 || off + es > vlen { raise_builtin(iso, 2, "Offset is outside the bounds of the DataView"); return 0 }
    let buf = isolate.arr_get(iso, m, 0);
    let base_off = value.js_as_int(isolate.arr_get(iso, m, 1)) + off;
    let bytes = ab_bytes(iso, buf);
    let f = value.js_to_f64(to_num_val(iso, val_v));
    let u = 0;
    if kind == 6 { u = f32_bits_from_f64(f); }
    else if kind == 7 { u = math.fbits(f); }
    else {
        if math.is_nan(f) || !math.is_finite(f) { u = 0; } else { u = math.trunc(f) as long; }
    }
    if little || es == 1 {
        for i in 0..es { let _ = isolate.arr_set(iso, bytes, base_off + i, value.js_from_int((u >> (i * 8)) & 0xff)); }
    } else {
        for i in 0..es { let _ = isolate.arr_set(iso, bytes, base_off + es - 1 - i, value.js_from_int((u >> (i * 8)) & 0xff)); }
    }
    value.js_undef()
}

// --- Host utilities: timers & structuredClone ---
const INTR_TIMER_SLOT = 121;
let TIMER_NEXT_ID = 1;

def timer_queue(iso: isolate.Isolate) noalloc -> long {
    let q = isolate.intr_get(iso, INTR_TIMER_SLOT);
    if value.js_is_handle(q, value.TAG_ARR) { return q }
    q = isolate.alloc_arr(iso, 8);
    if q == 0 { return 0 }
    isolate.intr_set(iso, INTR_TIMER_SLOT, q);
    q
}

def timer_add(iso: isolate.Isolate, fn: long, extra: long, delay: long, interval: bool) noalloc -> long {
    let q = timer_queue(iso);
    if q == 0 { return value.js_from_int(0) }
    let t = isolate.alloc_obj(iso);
    let id = TIMER_NEXT_ID; TIMER_NEXT_ID++;
    let now = clock_us() / 1000;
    let _ = isolate.obj_set_prop(iso, t, isolate.intern_atom_str(iso, "id"), value.js_from_int(id));
    let _ = isolate.obj_set_prop(iso, t, isolate.intern_atom_str(iso, "due"), value.js_number((now + delay) as float));
    let _ = isolate.obj_set_prop(iso, t, isolate.intern_atom_str(iso, "delay"), value.js_from_int(delay));
    let _ = isolate.obj_set_prop(iso, t, isolate.intern_atom_str(iso, "fn"), fn);
    let _ = isolate.obj_set_prop(iso, t, isolate.intern_atom_str(iso, "args"), extra);
    let _ = isolate.obj_set_prop(iso, t, isolate.intern_atom_str(iso, "interval"), value.js_bool(interval));
    let _ = isolate.obj_set_prop(iso, t, isolate.intern_atom_str(iso, "active"), value.js_bool(true));
    let _ = isolate.arr_push(iso, q, t);
    let _ = isolate.release_obj(iso, t);
    value.js_from_int(id)
}

def timer_clear_id(iso: isolate.Isolate, id: long) noalloc -> long {
    let q = timer_queue(iso);
    let n = isolate.arr_len(iso, q);
    for i in 0..n {
        let t = isolate.arr_get(iso, q, i);
        if value.js_is_handle(t, value.TAG_OBJ) {
            let tid = value.js_as_int(isolate.obj_get_prop(iso, t, isolate.intern_atom_str(iso, "id")));
            if tid == id { let _ = isolate.obj_set_prop(iso, t, isolate.intern_atom_str(iso, "active"), value.js_bool(false)); }
        }
    }
    value.js_undef()
}

def timer_next(iso: isolate.Isolate) noalloc -> long {
    let q = timer_queue(iso);
    let n = isolate.arr_len(iso, q);
    let best = 0;
    let best_due = 9223372036854775807.0;
    let best_id = 0;
    for i in 0..n {
        let t = isolate.arr_get(iso, q, i);
        if !value.js_is_handle(t, value.TAG_OBJ) { continue }
        let act = isolate.obj_get_prop(iso, t, isolate.intern_atom_str(iso, "active"));
        if ops.to_boolean(iso, act) {
            let due = value.js_to_f64(ops.to_number(iso, isolate.obj_get_prop(iso, t, isolate.intern_atom_str(iso, "due"))));
            let id = value.js_as_int(isolate.obj_get_prop(iso, t, isolate.intern_atom_str(iso, "id")));
            if best == 0 || due < best_due || (due == best_due && id < best_id) {
                best = t; best_due = due; best_id = id;
            }
        }
    }
    if best == 0 { return 0 }
    let val = isolate.obj_get_prop(iso, best, isolate.intern_atom_str(iso, "interval"));
    let delay = value.js_as_int(isolate.obj_get_prop(iso, best, isolate.intern_atom_str(iso, "delay")));
    if ops.to_boolean(iso, val) {
        let now = clock_us() / 1000;
        let _ = isolate.obj_set_prop(iso, best, isolate.intern_atom_str(iso, "due"), value.js_number((now + delay) as float));
    } else {
        let _ = isolate.obj_set_prop(iso, best, isolate.intern_atom_str(iso, "active"), value.js_bool(false));
    }
    best
}

def set_timeout_impl(iso: isolate.Isolate, args: long, interval: bool) noalloc -> long {
    let fn = arg_at(iso, args, 0);
    if !value.js_is_handle(fn, value.TAG_CLOSURE) || !isolate.closure_alive(iso, fn) {
        raise_builtin(iso, 1, "callback is not a function");
        return value.js_from_int(0)
    }
    let delay = 0;
    let dv = arg_at(iso, args, 1);
    if !value.js_is_undef(dv) {
        let f = value.js_to_f64(ops.to_number(iso, dv));
        if math.is_nan(f) || f < 0.0 { delay = 0; } else { delay = f as long; }
    }
    let extra = isolate.alloc_arr(iso, 8);
    let n = isolate.arr_len(iso, args);
    for i in 2..n { let _ = isolate.arr_push(iso, extra, isolate.arr_get(iso, args, i)); }
    let id = timer_add(iso, fn, extra, delay, interval);
    let _ = isolate.release_arr(iso, extra);
    id
}

let CLONE_VISITED = 0;
def clone_seen(iso: isolate.Isolate, v: long) noalloc -> long {
    if CLONE_VISITED == 0 { return 0 }
    let n = isolate.arr_len(iso, CLONE_VISITED);
    for i in 0..n {
        let pair = isolate.arr_get(iso, CLONE_VISITED, i);
        if isolate.arr_get(iso, pair, 0) == v { return isolate.arr_get(iso, pair, 1) }
    }
    0
}
def clone_remember(iso: isolate.Isolate, src: long, dst: long) noalloc -> void {
    if CLONE_VISITED == 0 { return }
    let pair = isolate.alloc_arr(iso, 2);
    let _ = isolate.arr_push(iso, pair, src);
    let _ = isolate.arr_push(iso, pair, dst);
    let _ = isolate.arr_push(iso, CLONE_VISITED, pair);
    let _ = isolate.release_arr(iso, pair);
}
def structured_clone_top(iso: isolate.Isolate, v: long) noalloc -> long {
    CLONE_VISITED = isolate.alloc_arr(iso, 8);
    let r = structured_clone_impl(iso, v, 0);
    let _ = isolate.release_arr(iso, CLONE_VISITED);
    CLONE_VISITED = 0;
    r
}
def structured_clone_impl(iso: isolate.Isolate, v: long, depth: long) noalloc -> long {
    if depth > 128 { raise_builtin(iso, 1, "structuredClone: maximum depth exceeded"); return value.js_undef() }
    let seen = clone_seen(iso, v);
    if seen != 0 { return seen }
    if !value.js_is_handle(v, value.TAG_OBJ) && !value.js_is_handle(v, value.TAG_ARR) && !value.js_is_handle(v, value.TAG_STR) && !value.js_is_handle(v, value.TAG_PROMISE) && !value.js_is_handle(v, value.TAG_CLOSURE) {
        return v
    }
    if value.js_is_handle(v, value.TAG_STR) { isolate.retain_val(iso, v); return v }
    if value.js_is_handle(v, value.TAG_ARR) {
        let out = isolate.alloc_arr(iso, 8);
        clone_remember(iso, v, out);
        let n = isolate.arr_len(iso, v);
        for i in 0..n {
            let c = structured_clone_impl(iso, isolate.arr_get(iso, v, i), depth + 1);
            if iso.has_exc { let _ = isolate.release_arr(iso, out); return value.js_undef() }
            let _ = isolate.arr_push(iso, out, c);
        }
        return out
    }
    if value.js_is_handle(v, value.TAG_OBJ) {
        let cls = isolate.obj_class(iso, v);
        if cls == isolate.CLS_DATE {
            let ms = isolate.obj_internal_get(iso, v);
            let d = isolate.alloc_obj_proto(iso, isolate.intr_get(iso, isolate.INTR_DATE_PROTO), isolate.CLS_DATE);
            isolate.obj_internal_set(iso, d, ms);
            return d
        }
        if cls == isolate.CLS_MAP || cls == isolate.CLS_SET {
            let out = isolate.alloc_obj_proto(iso, isolate.obj_proto(iso, v), cls);
            let byteso = isolate.alloc_arr(iso, 8);
            isolate.obj_internal_set(iso, out, byteso);
            let _ = isolate.release_arr(iso, byteso);
            clone_remember(iso, v, out);
            let entries = isolate.obj_internal_get(iso, v);
            let n = isolate.arr_len(iso, entries);
            for i in 0..n {
                let src_e = isolate.arr_get(iso, entries, i);
                if cls == isolate.CLS_MAP {
                    let pair = structured_clone_impl(iso, src_e, depth + 1);
                    let _ = isolate.arr_push(iso, isolate.obj_internal_get(iso, out), pair);
                } else {
                    let c = structured_clone_impl(iso, src_e, depth + 1);
                    let _ = isolate.arr_push(iso, isolate.obj_internal_get(iso, out), c);
                }
            }
            return out
        }
        if cls == isolate.CLS_TYPED_ARRAY {
            let meta = ta_meta(iso, v);
            if meta != 0 {
                let len = value.js_as_int(isolate.arr_get(iso, meta, 2));
                let kind = value.js_as_int(isolate.arr_get(iso, meta, 3));
                let buf = ab_new(iso, len * ta_elem_size(kind));
                let nv = typed_new_view(iso, buf, 0, len, kind);
                for i in 0..len { let _ = ta_write_index(iso, nv, i, ta_read_index(iso, v, i)); }
                return nv
            }
        }
        if cls == isolate.CLS_REGEXP {
            let meta = isolate.obj_internal_get(iso, v);
            return regexp_new(iso, isolate.arr_get(iso, meta, 0), isolate.arr_get(iso, meta, 1))
        }
        if cls == isolate.CLS_PROXY || cls == isolate.CLS_GENERATOR || cls == isolate.CLS_PROMISE {
            raise_builtin(iso, 1, "structuredClone: object is not cloneable");
            return value.js_undef()
        }
        let out = isolate.alloc_obj_proto(iso, isolate.intr_get(iso, isolate.INTR_OBJ_PROTO), isolate.CLS_ORDINARY);
        clone_remember(iso, v, out);
        let keys = keys_array(iso, v);
        let n = isolate.arr_len(iso, keys);
        for i in 0..n {
            let kv = isolate.arr_get(iso, keys, i);
            let key = ops.op_key(iso, kv);
            let raw = isolate.obj_get_prop(iso, v, key);
            let c = structured_clone_impl(iso, raw, depth + 1);
            if iso.has_exc { let _ = isolate.release_arr(iso, keys); return value.js_undef() }
            let _ = isolate.obj_set_prop(iso, out, key, c);
        }
        let _ = isolate.release_arr(iso, keys);
        return out
    }
    raise_builtin(iso, 1, "structuredClone: function is not cloneable");
    value.js_undef()
}

// --- Date (UTC millisecond timestamps, ISO-8601 parsing/formatting) ---
let DBUF: [byte; 64] = [0; 64];
let DT_Y = 1970; let DT_M = 1; let DT_D = 1;

def floor_div(a: long, b: long) noalloc -> long {
    if a >= 0 { return a / b }
    return -((-a + b - 1) / b)
}

def days_from_civil(y: long, m: long, d: long) noalloc -> long {
    if m <= 2 { y = y - 1; }
    let era = floor_div(y, 400);
    let yoe = y - era * 400;
    let mp = m > 2 ? m - 3 : m + 9;
    let doy = (153 * mp + 2) / 5 + d - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    era * 146097 + doe - 719468
}

def civil_from_days(z: long) noalloc -> void {
    let zz = z + 719468;
    let era = floor_div(zz, 146097);
    let doe = zz - era * 146097;
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    let y = yoe + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = mp < 10 ? mp + 3 : mp - 9;
    if m <= 2 { y = y + 1; }
    DT_Y = y; DT_M = m; DT_D = d;
}

def date_now_ms() noalloc -> long {
    clock_us() / 1000
}

def date_parse_iso(iso: isolate.Isolate, sh: long) noalloc -> float {
    let n = isolate.str_u16_len(iso, sh);
    if n < 10 { return 0.0 / 0.0 }
    let y = 0; let mo = 0; let d = 0;
    for i in 0..4 {
        let c = isolate.str_char_code_at(iso, sh, i);
        if c < 48 || c > 57 { return 0.0 / 0.0 }
        y = y * 10 + (c - 48);
    }
    if isolate.str_char_code_at(iso, sh, 4) != 45 { return 0.0 / 0.0 }
    for i in 5..7 {
        let c = isolate.str_char_code_at(iso, sh, i);
        if c < 48 || c > 57 { return 0.0 / 0.0 }
        mo = mo * 10 + (c - 48);
    }
    if isolate.str_char_code_at(iso, sh, 7) != 45 { return 0.0 / 0.0 }
    for i in 8..10 {
        let c = isolate.str_char_code_at(iso, sh, i);
        if c < 48 || c > 57 { return 0.0 / 0.0 }
        d = d * 10 + (c - 48);
    }
    if mo < 1 || mo > 12 || d < 1 || d > 31 { return 0.0 / 0.0 }
    let hh = 0; let mi = 0; let ss = 0; let ms = 0;
    let p = 10;
    if n > 10 && (isolate.str_char_code_at(iso, sh, 10) == 84 || isolate.str_char_code_at(iso, sh, 10) == 32) {
        if n < 19 { return 0.0 / 0.0 }
        let p2 = 11;
        for i in p2..(p2 + 2) {
            let c = isolate.str_char_code_at(iso, sh, i);
            if c < 48 || c > 57 { return 0.0 / 0.0 }
            hh = hh * 10 + (c - 48);
        }
        if isolate.str_char_code_at(iso, sh, p2 + 2) != 58 { return 0.0 / 0.0 }
        for i in (p2 + 3)..(p2 + 5) {
            let c = isolate.str_char_code_at(iso, sh, i);
            if c < 48 || c > 57 { return 0.0 / 0.0 }
            mi = mi * 10 + (c - 48);
        }
        if isolate.str_char_code_at(iso, sh, p2 + 5) != 58 { return 0.0 / 0.0 }
        for i in (p2 + 6)..(p2 + 8) {
            let c = isolate.str_char_code_at(iso, sh, i);
            if c < 48 || c > 57 { return 0.0 / 0.0 }
            ss = ss * 10 + (c - 48);
        }
        p = p2 + 8;
        if p < n && isolate.str_char_code_at(iso, sh, p) == 46 {
            p++;
            let mult = 100;
            while p < n {
                let c = isolate.str_char_code_at(iso, sh, p);
                if c < 48 || c > 57 { break }
                ms = ms + (c - 48) * mult;
                mult = mult / 10;
                if mult == 0 { mult = 1; }
                p++;
            }
        }
    }
    let offset_min = 0;
    if p < n {
        let c = isolate.str_char_code_at(iso, sh, p);
        if c == 90 || c == 122 { offset_min = 0; }
        else if c == 43 || c == 45 {
            if p + 5 >= n { return 0.0 / 0.0 }
            let oh = (isolate.str_char_code_at(iso, sh, p + 1) - 48) * 10 + (isolate.str_char_code_at(iso, sh, p + 2) - 48);
            let om = (isolate.str_char_code_at(iso, sh, p + 4) - 48) * 10 + (isolate.str_char_code_at(iso, sh, p + 5) - 48);
            offset_min = oh * 60 + om;
            if c == 43 { offset_min = -offset_min; }
        } else { return 0.0 / 0.0 }
    }
    let days = days_from_civil(y, mo, d);
    let total = days * 86400000 + hh * 3600000 + mi * 60000 + ss * 1000 + ms + offset_min * 60000;
    total as float
}

def date_object_new(iso: isolate.Isolate, args: long) noalloc -> long {
    let msf = 0.0;
    let n = isolate.arr_len(iso, args);
    if n == 0 { msf = date_now_ms() as float; }
    else {
        let a0 = arg_at(iso, args, 0);
        if n == 1 {
            if value.js_is_handle(a0, value.TAG_OBJ) && isolate.obj_class(iso, a0) == isolate.CLS_DATE {
                return date_object_new_ms(iso, value.js_to_f64(obj_internal_get_num(iso, a0)))
            }
            if value.js_is_handle(a0, value.TAG_STR) { msf = date_parse_iso(iso, a0); }
            else {
                let nv = ops.to_number(iso, a0);
                msf = value.js_to_f64(nv);
            }
        } else {
            let y = value.js_to_f64(ops.to_number(iso, a0));
            let mo = value.js_to_f64(ops.to_number(iso, arg_at(iso, args, 1)));
            let d = n > 2 ? value.js_to_f64(ops.to_number(iso, arg_at(iso, args, 2))) : 1.0;
            let hh = n > 3 ? value.js_to_f64(ops.to_number(iso, arg_at(iso, args, 3))) : 0.0;
            let mi = n > 4 ? value.js_to_f64(ops.to_number(iso, arg_at(iso, args, 4))) : 0.0;
            let ss = n > 5 ? value.js_to_f64(ops.to_number(iso, arg_at(iso, args, 5))) : 0.0;
            let ms = n > 6 ? value.js_to_f64(ops.to_number(iso, arg_at(iso, args, 6))) : 0.0;
            if math.is_nan(y) || math.is_nan(mo) || math.is_nan(d) { return date_object_new_ms(iso, 0.0 / 0.0) }
            let yl = math.trunc(y) as long;
            let ml = math.trunc(mo) as long + 1;
            let yl2 = yl + floor_div(ml - 1, 12);
            let ml2 = (ml - 1) % 12 + 1;
            if ml2 <= 0 { ml2 = ml2 + 12; }
            let days = days_from_civil(yl2, ml2, math.trunc(d) as long);
            msf = (days as float) * 86400000.0 + hh * 3600000.0 + mi * 60000.0 + ss * 1000.0 + ms;
        }
    }
    date_object_new_ms(iso, msf)
}

def obj_internal_get_num(iso: isolate.Isolate, obj: long) noalloc -> long {
    isolate.obj_internal_get(iso, obj)
}

def date_object_new_ms(iso: isolate.Isolate, msf: float) noalloc -> long {
    let obj = isolate.alloc_obj_proto(iso, isolate.intr_get(iso, isolate.INTR_DATE_PROTO), isolate.CLS_DATE);
    if obj == 0 { return 0 }
    isolate.obj_internal_set(iso, obj, value.js_number(msf));
    obj
}

def date_ms(iso: isolate.Isolate, obj: long) noalloc -> float {
    if !value.js_is_handle(obj, value.TAG_OBJ) || isolate.obj_class(iso, obj) != isolate.CLS_DATE { return 0.0 / 0.0 }
    let v = isolate.obj_internal_get(iso, obj);
    value.js_to_f64(v)
}

def date_iso_string(iso: isolate.Isolate, msf: float) noalloc -> long {
    if math.is_nan(msf) || !math.is_finite(msf) { raise_builtin(iso, 2, "Invalid time value"); return 0 }
    let total = math.floor(msf) as long;
    let days = floor_div(total, 86400000);
    let rem = total - days * 86400000;
    civil_from_days(days);
    let hh = rem / 3600000; rem = rem % 3600000;
    let mi = rem / 60000; rem = rem % 60000;
    let ss = rem / 1000; let ms = rem % 1000;
    DBUF[0] = (48 + (DT_Y / 1000) % 10) as byte; DBUF[1] = (48 + (DT_Y / 100) % 10) as byte;
    DBUF[2] = (48 + (DT_Y / 10) % 10) as byte; DBUF[3] = (48 + DT_Y % 10) as byte;
    DBUF[4] = (45) as byte;
    DBUF[5] = (48 + DT_M / 10) as byte; DBUF[6] = (48 + DT_M % 10) as byte;
    DBUF[7] = (45) as byte;
    DBUF[8] = (48 + DT_D / 10) as byte; DBUF[9] = (48 + DT_D % 10) as byte;
    DBUF[10] = (84) as byte;
    DBUF[11] = (48 + hh / 10) as byte; DBUF[12] = (48 + hh % 10) as byte;
    DBUF[13] = (58) as byte;
    DBUF[14] = (48 + mi / 10) as byte; DBUF[15] = (48 + mi % 10) as byte;
    DBUF[16] = (58) as byte;
    DBUF[17] = (48 + ss / 10) as byte; DBUF[18] = (48 + ss % 10) as byte;
    DBUF[19] = (46) as byte;
    DBUF[20] = (48 + (ms / 100) % 10) as byte; DBUF[21] = (48 + (ms / 10) % 10) as byte; DBUF[22] = (48 + ms % 10) as byte;
    DBUF[23] = (90) as byte;
    isolate.alloc_str_bytes(iso, ptr_addr(&DBUF[0]), 24, false)
}

let DF_Y = 1970; let DF_M = 1; let DF_D = 1; let DF_H = 0; let DF_MIN = 0; let DF_SEC = 0; let DF_MS = 0; let DF_DOW = 0;
let D2BUF: [byte; 80] = [0; 80];

def date_load_fields(iso: isolate.Isolate, obj: long) noalloc -> bool {
    let f = date_ms(iso, obj);
    if math.is_nan(f) || !math.is_finite(f) || f > 8.0e18 || f < -8.0e18 { return false }
    let total = math.floor(f) as long;
    let days = floor_div(total, 86400000);
    let rem = total - days * 86400000;
    civil_from_days(days);
    DF_Y = DT_Y; DF_M = DT_M; DF_D = DT_D;
    DF_H = rem / 3600000; rem = rem % 3600000;
    DF_MIN = rem / 60000; rem = rem % 60000;
    DF_SEC = rem / 1000; DF_MS = rem % 1000;
    let dow = (days + 4) % 7; if dow < 0 { dow = dow + 7; }
    DF_DOW = dow;
    true
}
def date_store_fields(iso: isolate.Isolate, obj: long) noalloc -> long {
    let days = days_from_civil(DF_Y, DF_M, DF_D);
    let total = days * 86400000 + DF_H * 3600000 + DF_MIN * 60000 + DF_SEC * 1000 + DF_MS;
    let f = total as float;
    isolate.obj_internal_set(iso, obj, value.js_number(f));
    value.js_number(f)
}
def date_get_field(iso: isolate.Isolate, obj: long, kind: long) noalloc -> long {
    if !date_load_fields(iso, obj) { return value.TAG_NAN }
    if kind == 0 || kind == 1 { return value.js_from_int(DF_Y) }
    if kind == 2 || kind == 3 { return value.js_from_int(DF_M - 1) }
    if kind == 4 || kind == 5 { return value.js_from_int(DF_D) }
    if kind == 6 || kind == 7 { return value.js_from_int(DF_DOW) }
    if kind == 8 || kind == 9 { return value.js_from_int(DF_H) }
    if kind == 10 || kind == 11 { return value.js_from_int(DF_MIN) }
    if kind == 12 || kind == 13 { return value.js_from_int(DF_SEC) }
    if kind == 14 || kind == 15 { return value.js_from_int(DF_MS) }
    if kind == 16 { return value.js_from_int(0) }
    value.TAG_NAN
}
def date_set_time(iso: isolate.Isolate, obj: long, args: long) noalloc -> long {
    let f = value.js_to_f64(ops.to_number(iso, arg_at(iso, args, 0)));
    isolate.obj_internal_set(iso, obj, value.js_number(f));
    value.js_number(f)
}
def date_set_field(iso: isolate.Isolate, obj: long, args: long, which: long) noalloc -> long {
    let valid = date_load_fields(iso, obj);
    if !valid {
        if which == 0 || which == 1 { DF_Y = 1970; DF_M = 1; DF_D = 1; DF_H = 0; DF_MIN = 0; DF_SEC = 0; DF_MS = 0; }
        else { return value.TAG_NAN }
    }
    let n = isolate.arr_len(iso, args);
    let getn = to_f64_arg(iso, args, 0, 0.0 / 0.0);
    if which == 0 || which == 1 { // year
        if n < 1 { return value.TAG_NAN }
        if math.is_nan(getn) || !math.is_finite(getn) { return value.js_number(0.0 / 0.0) }
        DF_Y = getn as long;
        if n > 1 { let mf = to_f64_arg(iso, args, 1, 0.0 / 0.0); if math.is_nan(mf) { return value.TAG_NAN } let mi = mf as long; DF_Y = DF_Y + floor_div(mi, 12); DF_M = (mi % 12) + 1; if DF_M <= 0 { DF_M = DF_M + 12; } }
        if n > 2 { let df = to_f64_arg(iso, args, 2, 0.0 / 0.0); if math.is_nan(df) { return value.TAG_NAN } DF_D = df as long; }
        return date_store_fields(iso, obj)
    }
    if which == 2 || which == 3 { // month
        if n < 1 { return value.TAG_NAN }
        let mf = getn; if math.is_nan(mf) { return value.js_number(0.0 / 0.0) }
        let mi = mf as long; DF_Y = DF_Y + floor_div(mi, 12); DF_M = (mi % 12) + 1; if DF_M <= 0 { DF_M = DF_M + 12; }
        if n > 1 { let df = to_f64_arg(iso, args, 1, 0.0 / 0.0); if math.is_nan(df) { return value.TAG_NAN } DF_D = df as long; }
        return date_store_fields(iso, obj)
    }
    if which == 4 || which == 5 { // date
        if n < 1 { return value.TAG_NAN }
        if math.is_nan(getn) { return value.js_number(0.0 / 0.0) }
        DF_D = getn as long;
        return date_store_fields(iso, obj)
    }
    if which == 6 || which == 7 { // hours
        if n < 1 { return value.TAG_NAN }
        if math.is_nan(getn) { return value.js_number(0.0 / 0.0) }
        DF_H = getn as long;
        if n > 1 { let mi = to_f64_arg(iso, args, 1, 0.0 / 0.0); if math.is_nan(mi) { return value.TAG_NAN } DF_MIN = mi as long; }
        if n > 2 { let si = to_f64_arg(iso, args, 2, 0.0 / 0.0); if math.is_nan(si) { return value.TAG_NAN } DF_SEC = si as long; }
        if n > 3 { let msi = to_f64_arg(iso, args, 3, 0.0 / 0.0); if math.is_nan(msi) { return value.TAG_NAN } DF_MS = msi as long; }
        return date_store_fields(iso, obj)
    }
    if which == 8 || which == 9 {
        if n < 1 { return value.TAG_NAN }
        if math.is_nan(getn) { return value.js_number(0.0 / 0.0) }
        DF_MIN = getn as long;
        if n > 1 { let si = to_f64_arg(iso, args, 1, 0.0 / 0.0); if math.is_nan(si) { return value.TAG_NAN } DF_SEC = si as long; }
        if n > 2 { let msi = to_f64_arg(iso, args, 2, 0.0 / 0.0); if math.is_nan(msi) { return value.TAG_NAN } DF_MS = msi as long; }
        return date_store_fields(iso, obj)
    }
    if which == 10 || which == 11 {
        if n < 1 { return value.TAG_NAN }
        if math.is_nan(getn) { return value.js_number(0.0 / 0.0) }
        DF_SEC = getn as long;
        if n > 1 { let msi = to_f64_arg(iso, args, 1, 0.0 / 0.0); if math.is_nan(msi) { return value.TAG_NAN } DF_MS = msi as long; }
        return date_store_fields(iso, obj)
    }
    if which == 12 || which == 13 {
        if n < 1 { return value.TAG_NAN }
        if math.is_nan(getn) { return value.js_number(0.0 / 0.0) }
        DF_MS = getn as long;
        return date_store_fields(iso, obj)
    }
    value.TAG_NAN
}
let date_len = 0;
def d2_put(c: long) noalloc -> void {
    if date_len < 80 { D2BUF[date_len] = c as byte; date_len++; }
}
def d2_str(t: str) noalloc -> void {
    for i in 0..len(t) { d2_put(t[i] as long); }
}
def d2_num2(v: long) noalloc -> void {
    d2_put(48 + (v / 10) % 10); d2_put(48 + v % 10);
}
def d2_num4(v: long) noalloc -> void {
    d2_put(48 + (v / 1000) % 10); d2_put(48 + (v / 100) % 10); d2_put(48 + (v / 10) % 10); d2_put(48 + v % 10);
}
def date_dow_str(d: long) noalloc -> str {
    if d == 0 { return "Sun" } if d == 1 { return "Mon" } if d == 2 { return "Tue" } if d == 3 { return "Wed" }
    if d == 4 { return "Thu" } if d == 5 { return "Fri" } "Sat"
}
def date_mon_str(m: long) noalloc -> str {
    if m == 1 { return "Jan" } if m == 2 { return "Feb" } if m == 3 { return "Mar" } if m == 4 { return "Apr" }
    if m == 5 { return "May" } if m == 6 { return "Jun" } if m == 7 { return "Jul" } if m == 8 { return "Aug" }
    if m == 9 { return "Sep" } if m == 10 { return "Oct" } if m == 11 { return "Nov" } "Dec"
}
def date_to_utc_string(iso: isolate.Isolate, obj: long) noalloc -> long {
    if !date_load_fields(iso, obj) { return sval(iso, "Invalid Date") }
    date_len = 0;
    d2_str(date_dow_str(DF_DOW)); d2_str(", "); d2_num2(DF_D); d2_str(" "); d2_str(date_mon_str(DF_M)); d2_str(" ");
    d2_num4(DF_Y); d2_str(" "); d2_num2(DF_H); d2_str(":"); d2_num2(DF_MIN); d2_str(":"); d2_num2(DF_SEC); d2_str(" GMT");
    isolate.alloc_str_bytes(iso, ptr_addr(&D2BUF[0]), date_len, false)
}
def date_to_full_string(iso: isolate.Isolate, obj: long) noalloc -> long {
    if !date_load_fields(iso, obj) { return sval(iso, "Invalid Date") }
    date_len = 0;
    d2_str(date_dow_str(DF_DOW)); d2_str(" "); d2_str(date_mon_str(DF_M)); d2_str(" "); d2_num2(DF_D); d2_str(" ");
    d2_num4(DF_Y); d2_str(" "); d2_num2(DF_H); d2_str(":"); d2_num2(DF_MIN); d2_str(":"); d2_num2(DF_SEC); d2_str(" GMT+0000 (Coordinated Universal Time)");
    isolate.alloc_str_bytes(iso, ptr_addr(&D2BUF[0]), date_len, false)
}
def date_to_date_string(iso: isolate.Isolate, obj: long) noalloc -> long {
    if !date_load_fields(iso, obj) { return sval(iso, "Invalid Date") }
    date_len = 0;
    d2_str(date_dow_str(DF_DOW)); d2_str(" "); d2_str(date_mon_str(DF_M)); d2_str(" "); d2_num2(DF_D); d2_str(" "); d2_num4(DF_Y);
    isolate.alloc_str_bytes(iso, ptr_addr(&D2BUF[0]), date_len, false)
}
def date_to_time_string(iso: isolate.Isolate, obj: long) noalloc -> long {
    if !date_load_fields(iso, obj) { return sval(iso, "Invalid Date") }
    date_len = 0;
    d2_num2(DF_H); d2_str(":"); d2_num2(DF_MIN); d2_str(":"); d2_num2(DF_SEC); d2_str(" GMT+0000 (Coordinated Universal Time)");
    isolate.alloc_str_bytes(iso, ptr_addr(&D2BUF[0]), date_len, false)
}

def date_ctor_ms_impl(iso: isolate.Isolate, args: long) noalloc -> float {
    let n = isolate.arr_len(iso, args);
    if n == 0 { return date_now_ms() as float }
    let a0 = arg_at(iso, args, 0);
    if n == 1 {
        if value.js_is_handle(a0, value.TAG_OBJ) && isolate.obj_class(iso, a0) == isolate.CLS_DATE { return date_ms(iso, a0) }
        if value.js_is_handle(a0, value.TAG_STR) { return date_parse_iso(iso, a0) }
        return value.js_to_f64(ops.to_number(iso, a0))
    }
    let y = value.js_to_f64(ops.to_number(iso, a0));
    let mo = value.js_to_f64(ops.to_number(iso, arg_at(iso, args, 1)));
    let d = n > 2 ? value.js_to_f64(ops.to_number(iso, arg_at(iso, args, 2))) : 1.0;
    let hh = n > 3 ? value.js_to_f64(ops.to_number(iso, arg_at(iso, args, 3))) : 0.0;
    let mi = n > 4 ? value.js_to_f64(ops.to_number(iso, arg_at(iso, args, 4))) : 0.0;
    let ss = n > 5 ? value.js_to_f64(ops.to_number(iso, arg_at(iso, args, 5))) : 0.0;
    let ms = n > 6 ? value.js_to_f64(ops.to_number(iso, arg_at(iso, args, 6))) : 0.0;
    if math.is_nan(y) || math.is_nan(mo) || math.is_nan(d) { return 0.0 / 0.0 }
    let yl = math.trunc(y) as long;
    let ml = math.trunc(mo) as long + 1;
    let yl2 = yl + floor_div(ml - 1, 12);
    let ml2 = (ml - 1) % 12 + 1;
    if ml2 <= 0 { ml2 = ml2 + 12; }
    let days = days_from_civil(yl2, ml2, math.trunc(d) as long);
    (days as float) * 86400000.0 + hh * 3600000.0 + mi * 60000.0 + ss * 1000.0 + ms
}

def date_get_time_native(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    value.js_number(date_ms(iso, this_val))
}
def date_to_iso_native(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    date_iso_string(iso, date_ms(iso, this_val))
}
def date_now_native(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    value.js_number(date_now_ms() as float)
}
def date_parse_native(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let v = arg_at(iso, args, 0);
    if !value.js_is_handle(v, value.TAG_STR) { return value.js_number(0.0 / 0.0) }
    value.js_number(date_parse_iso(iso, v))
}
def date_utc_native(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    value.js_number(date_ctor_ms_impl(iso, args))
}

// --- RegExp (bounded backtracking engine over UTF-16 code units) ---
let RX_PAT = 0;
let RX_PLEN = 0;
let RX_POS = 0;
let RX_FLAGS = 0;
let RX_NGROUPS = 0;
let RX_ERR = false;
let RX_PROG = 0;
let RX_CLASSES = 0;
let RX_PROG_CUR = 0;
let RX_CLASSES_CUR = 0;
let RX_IN_CUR = 0;
let RX_INLEN = 0;
let RX_FLAGS_CUR = 0;
let RX_STEPS = 0;
let RX_BEST_END = 0;
let RX_CAPS: [long; 64] = [0; 64];
let RX_CAPS_BACKUP: [long; 64] = [0; 64];
let RX_STOP_PC = -1;
let RX_FORCE_END = -1;
let RX_NAMES = 0;

def rx_i4(iso: isolate.Isolate, p: long, idx: long) noalloc -> long {
    value.js_as_int(isolate.arr_get(iso, p, idx * 4 + 0))
}
def rx_i4a(iso: isolate.Isolate, p: long, idx: long) noalloc -> long {
    value.js_as_int(isolate.arr_get(iso, p, idx * 4 + 1))
}
def rx_i4b(iso: isolate.Isolate, p: long, idx: long) noalloc -> long {
    value.js_as_int(isolate.arr_get(iso, p, idx * 4 + 2))
}
def rx_set_i4(iso: isolate.Isolate, p: long, idx: long, op: long, a: long, b: long, c: long) noalloc -> void {
    let _ = isolate.arr_set(iso, p, idx * 4 + 0, value.js_int(op));
    let _ = isolate.arr_set(iso, p, idx * 4 + 1, value.js_int(a));
    let _ = isolate.arr_set(iso, p, idx * 4 + 2, value.js_int(b));
    let _ = isolate.arr_set(iso, p, idx * 4 + 3, value.js_int(c));
}
def rx_emit(iso: isolate.Isolate, op: long, a: long, b: long, c: long) noalloc -> long {
    let idx = isolate.arr_len(iso, RX_PROG) / 4;
    let _ = isolate.arr_push(iso, RX_PROG, value.js_int(op));
    let _ = isolate.arr_push(iso, RX_PROG, value.js_int(a));
    let _ = isolate.arr_push(iso, RX_PROG, value.js_int(b));
    let _ = isolate.arr_push(iso, RX_PROG, value.js_int(c));
    idx
}
def rx_patch(iso: isolate.Isolate, idx: long, a: long, b: long) noalloc -> void {
    let _ = isolate.arr_set(iso, RX_PROG, idx * 4 + 1, value.js_int(a));
    let _ = isolate.arr_set(iso, RX_PROG, idx * 4 + 2, value.js_int(b));
}

// Insert one empty instruction at instruction index `at`, shifting jump targets.
def rx_insert(iso: isolate.Isolate, at: long) noalloc -> void {
    let p = RX_PROG;
    let n = isolate.arr_len(iso, p) / 4;
    for z in 0..4 { let _ = isolate.arr_push(iso, p, value.js_int(0)); }
    let i = n - 1;
    while i >= at {
        for sl in 0..4 { let _ = isolate.arr_set(iso, p, (i + 1) * 4 + sl, isolate.arr_get(iso, p, i * 4 + sl)); }
        i--;
    }
    for z in 0..4 { let _ = isolate.arr_set(iso, p, at * 4 + z, value.js_int(0)); }
    // Adjust jump targets >= at (except the inserted zero slot).
    for ic in 0..(n + 1) {
        if ic == at { continue; }
        let op = rx_i4(iso, p, ic);
        if op == RX_SPLIT {
            let a = rx_i4a(iso, p, ic); let b = rx_i4b(iso, p, ic);
            if a >= at { a++; } if b >= at { b++; }
            rx_patch(iso, ic, a, b);
        } else if op == RX_JMP {
            let a = rx_i4a(iso, p, ic);
            if a >= at { a++; }
            rx_patch(iso, ic, a, 0);
        }
    }
}

def rx_copy_range(iso: isolate.Isolate, s: long, e: long) noalloc -> long {
    let ns = isolate.arr_len(iso, RX_PROG) / 4;
    let delta = ns - s;
    let ic = s;
    while ic < e {
        let op = rx_i4(iso, RX_PROG, ic);
        let a = rx_i4a(iso, RX_PROG, ic);
        let b = rx_i4b(iso, RX_PROG, ic);
        let c = rx_i4b(iso, RX_PROG, ic + 0) * 0 + rx_i4a(iso, RX_PROG, ic + 0) * 0 + c_at(iso, ic);
        if op == RX_SPLIT {
            if a >= s && a <= e { a += delta; }
            if b >= s && b <= e { b += delta; }
        } else if op == RX_JMP {
            if a >= s && a <= e { a += delta; }
        }
        let _ = rx_emit(iso, op, a, b, c);
        ic++;
    }
    ns
}
def c_at(iso: isolate.Isolate, idx: long) noalloc -> long {
    value.js_as_int(isolate.arr_get(iso, RX_PROG, idx * 4 + 3))
}

def rx_wrap_star(iso: isolate.Isolate, s: long, e: long, lazy: bool) noalloc -> void {
    // atom occupies [s, e); insert split before atom and jmp after atom
    rx_insert(iso, s);
    rx_insert(iso, e + 1);
    let split_i = s;
    let atom_s = s + 1;
    let jmp_i = e + 1;
    let rest = e + 2;
    rx_set_i4(iso, RX_PROG, split_i, RX_SPLIT, lazy ? rest : atom_s, lazy ? atom_s : rest, 0);
    rx_set_i4(iso, RX_PROG, jmp_i, RX_JMP, split_i, 0, 0);
}

def rx_wrap_plus(iso: isolate.Isolate, s: long, e: long, lazy: bool) noalloc -> void {
    rx_insert(iso, e);
    rx_set_i4(iso, RX_PROG, e, RX_SPLIT, lazy ? e + 1 : s, lazy ? s : e + 1, 0);
}

def rx_wrap_opt(iso: isolate.Isolate, s: long, e: long, lazy: bool) noalloc -> void {
    rx_insert(iso, s);
    let split_i = s;
    let atom_s = s + 1;
    let rest = e + 1;
    rx_set_i4(iso, RX_PROG, split_i, RX_SPLIT, lazy ? rest : atom_s, lazy ? atom_s : rest, 0);
}

def rx_hex_val(c: long) noalloc -> long {
    if c >= 48 && c <= 57 { return c - 48 }
    if c >= 97 && c <= 102 { return c - 87 }
    if c >= 65 && c <= 70 { return c - 55 }
    return -1
}

def rx_add_class_range(iso: isolate.Isolate, cls: long, lo: long, hi: long) noalloc -> void {
    let _ = isolate.arr_push(iso, cls, value.js_int(lo));
    let _ = isolate.arr_push(iso, cls, value.js_int(hi));
}

def rx_parse_escape_char(iso: isolate.Isolate) noalloc -> long {
    if RX_POS >= RX_PLEN { RX_ERR = true; return 0 }
    let c = isolate.str_char_code_at(iso, RX_PAT, RX_POS);
    RX_POS++;
    if c == 110 { return 10 } // n
    if c == 114 { return 13 }
    if c == 116 { return 9 }
    if c == 102 { return 12 }
    if c == 118 { return 11 }
    if c == 48 { return 0 }
    if c == 120 { // \xHH
        if RX_POS + 1 < RX_PLEN {
            let h1 = rx_hex_val(isolate.str_char_code_at(iso, RX_PAT, RX_POS));
            let h2 = rx_hex_val(isolate.str_char_code_at(iso, RX_PAT, RX_POS + 1));
            if h1 >= 0 && h2 >= 0 { RX_POS += 2; return h1 * 16 + h2; }
        }
        return 120
    }
    if c == 117 { // \uHHHH
        if RX_POS + 3 < RX_PLEN {
            let v = 0; let ok = true;
            for k in 0..4 {
                let h = rx_hex_val(isolate.str_char_code_at(iso, RX_PAT, RX_POS + k));
                if h < 0 { ok = false; }
                v = v * 16 + h;
            }
            if ok { RX_POS += 4; return v; }
        }
        return 117
    }
    c
}

def rx_emit_escape_class(iso: isolate.Isolate, c: long, negated: bool) noalloc -> void {
    let cls = isolate.alloc_arr(iso, 8);
    let _ = isolate.arr_push(iso, cls, value.js_int(negated ? 1 : 0));
    if c == 100 { rx_add_class_range(iso, cls, 48, 57); } // d
    else if c == 119 { // w
        rx_add_class_range(iso, cls, 48, 57);
        rx_add_class_range(iso, cls, 65, 90);
        rx_add_class_range(iso, cls, 95, 95);
        rx_add_class_range(iso, cls, 97, 122);
    } else if c == 115 { // s
        rx_add_class_range(iso, cls, 9, 13);
        rx_add_class_range(iso, cls, 32, 32);
        rx_add_class_range(iso, cls, 160, 160);
        rx_add_class_range(iso, cls, 0x2028, 0x2029);
        rx_add_class_range(iso, cls, 0xfeff, 0xfeff);
    }
    let cidx = isolate.arr_len(iso, RX_CLASSES);
    let _ = isolate.arr_push(iso, RX_CLASSES, cls);
    let _ = rx_emit(iso, RX_CLASS, cidx, 0, 0);
}

def rx_prop_eq(iso: isolate.Isolate, h: long, s: str) noalloc -> bool {
    let sh = sval(iso, s);
    let ok = isolate.str_eq(iso, h, sh);
    let _ = isolate.release_str(iso, sh);
    ok
}

def rx_parse_atom(iso: isolate.Isolate) noalloc -> void {
    if RX_ERR || RX_POS >= RX_PLEN { return }
    let c = isolate.str_char_code_at(iso, RX_PAT, RX_POS);
    RX_POS++;
    if c == 94 { let _ = rx_emit(iso, RX_BOL, 0, 0, 0); return } // ^
    if c == 36 { let _ = rx_emit(iso, RX_EOL, 0, 0, 0); return } // $
    if c == 46 { let _ = rx_emit(iso, RX_ANY, 0, 0, 0); return } // .
    if c == 40 { // (
        let gid = -1;
        let is_look = false;
        let look_behind = false;
        let look_neg = false;
        let look_idx = -1;
        if RX_POS < RX_PLEN && isolate.str_char_code_at(iso, RX_PAT, RX_POS) == 63 { // ?
            RX_POS++;
            if RX_POS < RX_PLEN {
                let q = isolate.str_char_code_at(iso, RX_PAT, RX_POS);
                if q == 58 { RX_POS++; } // ?:
                else if q == 61 || q == 33 {
                    RX_POS++;
                    is_look = true;
                    look_neg = q == 33;
                    look_idx = rx_emit(iso, RX_LOOK_START, 0, look_neg ? 1 : 0, 0);
                } else if q == 60 { // ?<name> or ?<= / ?<!
                    RX_POS++;
                    let nx = RX_POS < RX_PLEN ? isolate.str_char_code_at(iso, RX_PAT, RX_POS) : 0;
                    if nx == 61 || nx == 33 {
                        RX_POS++;
                        is_look = true;
                        look_behind = true;
                        look_neg = nx == 33;
                        look_idx = rx_emit(iso, RX_LOOKB_START, 0, look_neg ? 1 : 0, 0);
                    } else {
                        let nstart = RX_POS;
                        while RX_POS < RX_PLEN && isolate.str_char_code_at(iso, RX_PAT, RX_POS) != 62 { RX_POS++; }
                        let nend = RX_POS;
                        if RX_POS < RX_PLEN { RX_POS++; }
                        gid = RX_NGROUPS; RX_NGROUPS++;
                        let name_h = str_slice_u16(iso, RX_PAT, nstart, nend);
                        let pair = isolate.alloc_arr(iso, 2);
                        let _ = isolate.arr_push(iso, pair, value.js_int(gid));
                        let _ = isolate.arr_push(iso, pair, name_h);
                        let _ = isolate.release_str(iso, name_h);
                        let _ = isolate.arr_push(iso, RX_NAMES, pair);
                        let _ = isolate.release_arr(iso, pair);
                    }
                } else { RX_ERR = true; return }
            }
        } else { gid = RX_NGROUPS; RX_NGROUPS++; }
        if gid >= 0 { let _ = rx_emit(iso, RX_SAVE, gid * 2, 0, 0); }
        rx_parse_alt(iso);
        if RX_ERR { return }
        if RX_POS >= RX_PLEN || isolate.str_char_code_at(iso, RX_PAT, RX_POS) != 41 { RX_ERR = true; return }
        RX_POS++;
        if is_look {
            if look_behind {
                let end_idx = rx_emit(iso, RX_LOOKB_END, 0, 0, 0);
                rx_set_i4(iso, RX_PROG, look_idx, RX_LOOKB_START, end_idx, look_neg ? 1 : 0, 0);
                return
            }
            let end_idx = rx_emit(iso, RX_LOOK_END, 0, 0, 0);
            rx_set_i4(iso, RX_PROG, look_idx, RX_LOOK_START, end_idx, look_neg ? 1 : 0, 0);
            return
        }
        if gid >= 0 { let _ = rx_emit(iso, RX_SAVE, gid * 2 + 1, 0, 0); }
        return
    }
    if c == 91 { // [
        let neg = 0;
        if RX_POS < RX_PLEN && isolate.str_char_code_at(iso, RX_PAT, RX_POS) == 94 { neg = 1; RX_POS++; }
        let cls = isolate.alloc_arr(iso, 8);
        let _ = isolate.arr_push(iso, cls, value.js_int(neg));
        let closed = false;
        while RX_POS < RX_PLEN {
            let ch = isolate.str_char_code_at(iso, RX_PAT, RX_POS);
            if ch == 93 { RX_POS++; closed = true; break }
            let lo = 0;
            if ch == 92 {
                RX_POS++;
                if RX_POS >= RX_PLEN { RX_ERR = true; return }
                let e = isolate.str_char_code_at(iso, RX_PAT, RX_POS);
                if e == 100 || e == 68 || e == 119 || e == 87 || e == 115 || e == 83 {
                    RX_POS++;
                    let neg2 = e == 68 || e == 87 || e == 83;
                    let tmp = isolate.alloc_arr(iso, 8);
                    let _ = isolate.arr_push(iso, tmp, value.js_int(neg2 ? 1 : 0));
                    if e == 100 || e == 68 { rx_add_class_range(iso, tmp, 48, 57); }
                    else if e == 119 || e == 87 {
                        rx_add_class_range(iso, tmp, 48, 57); rx_add_class_range(iso, tmp, 65, 90);
                        rx_add_class_range(iso, tmp, 95, 95); rx_add_class_range(iso, tmp, 97, 122);
                    } else {
                        rx_add_class_range(iso, tmp, 9, 13); rx_add_class_range(iso, tmp, 32, 32);
                    }
                    // inline predefined ranges (ignoring nested negation for simplicity if positive)
                    let tn = isolate.arr_len(iso, tmp);
                    for ti in 1..tn { let _ = isolate.arr_push(iso, cls, isolate.arr_get(iso, tmp, ti)); }
                    let _ = isolate.release_arr(iso, tmp);
                    if RX_POS < RX_PLEN && isolate.str_char_code_at(iso, RX_PAT, RX_POS) == 45 && RX_POS + 1 < RX_PLEN && isolate.str_char_code_at(iso, RX_PAT, RX_POS + 1) != 93 {
                        RX_POS++;
                        let hi = rx_parse_escape_char(iso);
                        // range from class unsupported; add hi alone
                        rx_add_class_range(iso, cls, hi, hi);
                    }
                    continue
                }
                lo = rx_parse_escape_char(iso);
            } else { RX_POS++; lo = ch; }
            if RX_POS + 1 < RX_PLEN && isolate.str_char_code_at(iso, RX_PAT, RX_POS) == 45 && isolate.str_char_code_at(iso, RX_PAT, RX_POS + 1) != 93 {
                RX_POS++;
                let hi = 0;
                if isolate.str_char_code_at(iso, RX_PAT, RX_POS) == 92 {
                    RX_POS++;
                    hi = rx_parse_escape_char(iso);
                } else { hi = isolate.str_char_code_at(iso, RX_PAT, RX_POS); RX_POS++; }
                if hi < lo { RX_ERR = true; return }
                rx_add_class_range(iso, cls, lo, hi);
            } else { rx_add_class_range(iso, cls, lo, lo); }
        }
        if !closed { RX_ERR = true; return }
        let cidx = isolate.arr_len(iso, RX_CLASSES);
        let _ = isolate.arr_push(iso, RX_CLASSES, cls);
        let _ = rx_emit(iso, RX_CLASS, cidx, 0, 0);
        return
    }
    if c == 92 { // backslash
        if RX_POS >= RX_PLEN { RX_ERR = true; return }
        let e = isolate.str_char_code_at(iso, RX_PAT, RX_POS);
        if e == 100 || e == 68 || e == 119 || e == 87 || e == 115 || e == 83 {
            RX_POS++;
            rx_emit_escape_class(iso, e >= 97 ? e : e + 32, e == 68 || e == 87 || e == 83);
            return
        }
        if e == 98 { RX_POS++; let _ = rx_emit(iso, RX_WB, 0, 0, 0); return }
        if e == 66 { RX_POS++; let _ = rx_emit(iso, RX_WB, 1, 0, 0); return }
        if (e == 112 || e == 80) && RX_POS + 1 < RX_PLEN && isolate.str_char_code_at(iso, RX_PAT, RX_POS + 1) == 123 {
            let neg_p = e == 80;
            RX_POS += 2;
            let pstart = RX_POS;
            while RX_POS < RX_PLEN && isolate.str_char_code_at(iso, RX_PAT, RX_POS) != 125 { RX_POS++; }
            if RX_POS >= RX_PLEN { RX_ERR = true; return }
            let pend = RX_POS;
            RX_POS++;
            let pname = str_slice_u16(iso, RX_PAT, pstart, pend);
            let cls = isolate.alloc_arr(iso, 16);
            let _ = isolate.arr_push(iso, cls, value.js_int(neg_p ? 1 : 0));
            if rx_prop_eq(iso, pname, "Lu") || rx_prop_eq(iso, pname, "Uppercase_Letter") || rx_prop_eq(iso, pname, "Uppercase") {
                rx_add_class_range(iso, cls, 65, 90);
                rx_add_class_range(iso, cls, 0x00c0, 0x00d6);
                rx_add_class_range(iso, cls, 0x00d8, 0x00de);
                rx_add_class_range(iso, cls, 0x0391, 0x03a9);
                rx_add_class_range(iso, cls, 0x0410, 0x042f);
            } else if rx_prop_eq(iso, pname, "Ll") || rx_prop_eq(iso, pname, "Lowercase_Letter") || rx_prop_eq(iso, pname, "Lowercase") {
                rx_add_class_range(iso, cls, 97, 122);
                rx_add_class_range(iso, cls, 0x00df, 0x00f6);
                rx_add_class_range(iso, cls, 0x00f8, 0x00ff);
                rx_add_class_range(iso, cls, 0x03b1, 0x03c9);
                rx_add_class_range(iso, cls, 0x0430, 0x044f);
            } else if rx_prop_eq(iso, pname, "L") || rx_prop_eq(iso, pname, "Letter") || rx_prop_eq(iso, pname, "Alphabetic") {
                rx_add_class_range(iso, cls, 65, 90);
                rx_add_class_range(iso, cls, 97, 122);
                rx_add_class_range(iso, cls, 0x00c0, 0x00d6);
                rx_add_class_range(iso, cls, 0x00d8, 0x00f6);
                rx_add_class_range(iso, cls, 0x00f8, 0x00ff);
                rx_add_class_range(iso, cls, 0x0391, 0x03c9);
                rx_add_class_range(iso, cls, 0x0410, 0x044f);
            } else if rx_prop_eq(iso, pname, "Nd") || rx_prop_eq(iso, pname, "Decimal_Number") || rx_prop_eq(iso, pname, "N") || rx_prop_eq(iso, pname, "Number") {
                rx_add_class_range(iso, cls, 48, 57);
            } else if rx_prop_eq(iso, pname, "ASCII") {
                rx_add_class_range(iso, cls, 0, 127);
            } else if rx_prop_eq(iso, pname, "ASCII_Hex_Digit") || rx_prop_eq(iso, pname, "Hex_Digit") {
                rx_add_class_range(iso, cls, 48, 57);
                rx_add_class_range(iso, cls, 65, 70);
                rx_add_class_range(iso, cls, 97, 102);
            } else if rx_prop_eq(iso, pname, "White_Space") || rx_prop_eq(iso, pname, "space") {
                rx_add_class_range(iso, cls, 9, 13);
                rx_add_class_range(iso, cls, 32, 32);
                rx_add_class_range(iso, cls, 160, 160);
                rx_add_class_range(iso, cls, 0x2028, 0x2029);
                rx_add_class_range(iso, cls, 0xfeff, 0xfeff);
            } else {
                let _ = isolate.release_str(iso, pname);
                let _ = isolate.release_arr(iso, cls);
                RX_ERR = true;
                return
            }
            let _ = isolate.release_str(iso, pname);
            let cidx = isolate.arr_len(iso, RX_CLASSES);
            let _ = isolate.arr_push(iso, RX_CLASSES, cls);
            let _ = rx_emit(iso, RX_CLASS, cidx, 0, 0);
            return
        }
        if e >= 49 && e <= 57 {
            RX_POS++;
            let _ = rx_emit(iso, RX_BACKREF, e - 48, 0, 0);
            return
        }
        let code = rx_parse_escape_char(iso);
        let _ = rx_emit(iso, RX_CHAR, code, 0, 0);
        return
    }
    if c == 41 || c == 124 { RX_ERR = true; return }
    let _ = rx_emit(iso, RX_CHAR, c, 0, 0);
}

def rx_apply_quant(iso: isolate.Isolate, s: long, e: long) noalloc -> void {
    if RX_POS >= RX_PLEN || RX_ERR { return }
    let c = isolate.str_char_code_at(iso, RX_PAT, RX_POS);
    let min = 1; let max = 1; let has = false;
    if c == 42 { min = 0; max = -1; has = true; RX_POS++; }
    else if c == 43 { min = 1; max = -1; has = true; RX_POS++; }
    else if c == 63 { min = 0; max = 1; has = true; RX_POS++; }
    else if c == 123 { // {
        let savep = RX_POS;
        RX_POS++;
        let m = 0; let any = false;
        while RX_POS < RX_PLEN {
            let d = isolate.str_char_code_at(iso, RX_PAT, RX_POS);
            if d >= 48 && d <= 57 { m = m * 10 + (d - 48); RX_POS++; any = true; } else { break }
        }
        if any && RX_POS < RX_PLEN {
            let sep = isolate.str_char_code_at(iso, RX_PAT, RX_POS);
            if sep == 125 { RX_POS++; min = m; max = m; has = true; }
            else if sep == 44 {
                RX_POS++;
                if RX_POS < RX_PLEN && isolate.str_char_code_at(iso, RX_PAT, RX_POS) == 125 {
                    RX_POS++; min = m; max = -1; has = true;
                } else {
                    let nn = 0; let any2 = false;
                    while RX_POS < RX_PLEN {
                        let d2 = isolate.str_char_code_at(iso, RX_PAT, RX_POS);
                        if d2 >= 48 && d2 <= 57 { nn = nn * 10 + (d2 - 48); RX_POS++; any2 = true; } else { break }
                    }
                    if any2 && RX_POS < RX_PLEN && isolate.str_char_code_at(iso, RX_PAT, RX_POS) == 125 { RX_POS++; min = m; max = nn; has = true; }
                    else { RX_POS = savep; }
                }
            } else { RX_POS = savep; }
        } else { RX_POS = savep; }
    }
    if !has { return }
    let lazy = false;
    if RX_POS < RX_PLEN && isolate.str_char_code_at(iso, RX_PAT, RX_POS) == 63 { lazy = true; RX_POS++; }
    if min == 0 && max == -1 { rx_wrap_star(iso, s, e, lazy); return }
    if min == 1 && max == -1 { rx_wrap_plus(iso, s, e, lazy); return }
    if min == 0 && max == 1 { rx_wrap_opt(iso, s, e, lazy); return }
    if min == max {
        for k in 1..min {
            let cs = rx_copy_range(iso, s, e);
            let _ = cs;
        }
        return
    }
    // {min, max}: existing atom is the first mandatory copy.
    for k in 1..min {
        let _ = rx_copy_range(iso, s, e);
    }
    if max < 0 {
        let cs = rx_copy_range(iso, s, e);
        let ce = isolate.arr_len(iso, RX_PROG) / 4;
        rx_wrap_star(iso, cs, ce, lazy);
        return
    }
    let rem = max - min;
    for k in 0..rem {
        let cs = rx_copy_range(iso, s, e);
        let ce = isolate.arr_len(iso, RX_PROG) / 4;
        rx_wrap_opt(iso, cs, ce, lazy);
    }
}

def rx_parse_seq(iso: isolate.Isolate) noalloc -> void {
    while !RX_ERR && RX_POS < RX_PLEN {
        let c = isolate.str_char_code_at(iso, RX_PAT, RX_POS);
        if c == 124 || c == 41 { return }
        let s = isolate.arr_len(iso, RX_PROG) / 4;
        rx_parse_atom(iso);
        if RX_ERR { return }
        let e = isolate.arr_len(iso, RX_PROG) / 4;
        rx_apply_quant(iso, s, e);
    }
}

def rx_parse_alt(iso: isolate.Isolate) noalloc -> void {
    let split_i = rx_emit(iso, RX_SPLIT, 0, 0, 0);
    let left = isolate.arr_len(iso, RX_PROG) / 4;
    rx_parse_seq(iso);
    if RX_ERR { return }
    if RX_POS < RX_PLEN && isolate.str_char_code_at(iso, RX_PAT, RX_POS) == 124 { // |
        RX_POS++;
        let jmp_i = rx_emit(iso, RX_JMP, 0, 0, 0);
        let right = isolate.arr_len(iso, RX_PROG) / 4;
        rx_parse_alt(iso);
        rx_set_i4(iso, RX_PROG, split_i, RX_SPLIT, left, right, 0);
        rx_set_i4(iso, RX_PROG, jmp_i, RX_JMP, isolate.arr_len(iso, RX_PROG) / 4, 0, 0);
    } else {
        rx_set_i4(iso, RX_PROG, split_i, RX_SPLIT, left, left, 0);
    }
}

def rx_parse_flags(flags_h: long, iso: isolate.Isolate) noalloc -> long {
    let f = 0;
    let n = isolate.str_u16_len(iso, flags_h);
    for i in 0..n {
        let c = isolate.str_char_code_at(iso, flags_h, i);
        if c == 100 { f = f | RXF_D; }
        else if c == 103 { f = f | RXF_G; }
        else if c == 105 { f = f | RXF_I; }
        else if c == 109 { f = f | RXF_M; }
        else if c == 115 { f = f | RXF_S; }
        else if c == 117 || c == 118 || c == 121 { if c == 121 { f = f | RXF_Y; } }
    }
    f
}

def rx_compile(iso: isolate.Isolate, pat: long, flags: long) noalloc -> long {
    RX_PAT = pat;
    RX_PLEN = isolate.str_u16_len(iso, pat);
    RX_POS = 0;
    RX_ERR = false;
    RX_NGROUPS = 1;
    RX_FLAGS = rx_parse_flags(flags, iso);
    RX_PROG = isolate.alloc_arr(iso, 32);
    RX_CLASSES = isolate.alloc_arr(iso, 8);
    RX_NAMES = isolate.alloc_arr(iso, 8);
    rx_parse_alt(iso);
    if RX_POS < RX_PLEN { RX_ERR = true; }
    let _ = rx_emit(iso, RX_MATCH, 0, 0, 0);
    if RX_ERR { let _ = isolate.release_arr(iso, RX_PROG); let _ = isolate.release_arr(iso, RX_CLASSES); let _ = isolate.release_arr(iso, RX_NAMES); RX_PROG = 0; RX_CLASSES = 0; RX_NAMES = 0; return 0 }
    let out = isolate.alloc_arr(iso, 6);
    let _ = isolate.arr_push(iso, out, pat);
    let _ = isolate.arr_push(iso, out, flags);
    let _ = isolate.arr_push(iso, out, RX_PROG);
    let _ = isolate.arr_push(iso, out, RX_CLASSES);
    let _ = isolate.arr_push(iso, out, value.js_int(RX_NGROUPS));
    let _ = isolate.arr_push(iso, out, RX_NAMES);
    let _ = isolate.release_arr(iso, RX_PROG);
    let _ = isolate.release_arr(iso, RX_CLASSES);
    let _ = isolate.release_arr(iso, RX_NAMES);
    out
}

def rx_ci(c: long) noalloc -> long {
    if (RX_FLAGS_CUR & RXF_I) != 0 && c >= 65 && c <= 90 { return c + 32 }
    c
}

def rx_class_match(iso: isolate.Isolate, cls: long, ch: long) noalloc -> bool {
    let neg = false;
    let n = isolate.arr_len(iso, cls);
    if n > 0 && value.js_as_int(isolate.arr_get(iso, cls, 0)) != 0 { neg = true; }
    let i = 1;
    let hit = false;
    while i + 1 < n {
        let lo = value.js_as_int(isolate.arr_get(iso, cls, i));
        let hi = value.js_as_int(isolate.arr_get(iso, cls, i + 1));
        if ch >= lo && ch <= hi { hit = true; break }
        i += 2;
    }
    neg ? !hit : hit
}

def rx_run(iso: isolate.Isolate, pc: long, ii: long, depth: long) noalloc -> bool {
    if depth > 1024 { return false }
    let guard = 0;
    while guard < 100000 {
        guard++;
        RX_STEPS++;
        if RX_STEPS > 500000 { return false }
        let op = rx_i4(iso, RX_PROG_CUR, pc);
        if op == RX_MATCH { RX_BEST_END = ii; return true }
        if op == RX_JMP { pc = rx_i4a(iso, RX_PROG_CUR, pc); continue }
        if op == RX_SPLIT {
            let a = rx_i4a(iso, RX_PROG_CUR, pc);
            let b = rx_i4b(iso, RX_PROG_CUR, pc);
            if rx_run(iso, a, ii, depth + 1) { return true }
            return rx_run(iso, b, ii, depth + 1)
        }
        if op == RX_SAVE {
            let slot = rx_i4a(iso, RX_PROG_CUR, pc);
            if slot < 0 || slot >= 64 { return false }
            let old = RX_CAPS[slot];
            RX_CAPS[slot] = ii;
            if rx_run(iso, pc + 1, ii, depth + 1) { return true }
            RX_CAPS[slot] = old;
            return false
        }
        if op == RX_BOL {
            if ii == 0 { pc++; continue }
            if (RX_FLAGS_CUR & RXF_M) != 0 && isolate.str_char_code_at(iso, RX_IN_CUR, ii - 1) == 10 { pc++; continue }
            return false
        }
        if op == RX_EOL {
            let len = RX_INLEN;
            if ii == len { pc++; continue }
            if (RX_FLAGS_CUR & RXF_M) != 0 && isolate.str_char_code_at(iso, RX_IN_CUR, ii) == 10 { pc++; continue }
            return false
        }
        if op == RX_WB {
            let prev_w = false; let next_w = false;
            if ii > 0 {
                let pc0 = isolate.str_char_code_at(iso, RX_IN_CUR, ii - 1);
                prev_w = (pc0 >= 48 && pc0 <= 57) || (pc0 >= 65 && pc0 <= 90) || (pc0 >= 97 && pc0 <= 122) || pc0 == 95;
            }
            if ii < RX_INLEN {
                let nc0 = isolate.str_char_code_at(iso, RX_IN_CUR, ii);
                next_w = (nc0 >= 48 && nc0 <= 57) || (nc0 >= 65 && nc0 <= 90) || (nc0 >= 97 && nc0 <= 122) || nc0 == 95;
            }
            let neg_wb = rx_i4a(iso, RX_PROG_CUR, pc) != 0;
            if (prev_w != next_w) != neg_wb { pc++; continue }
            return false
        }
        if op == RX_LOOK_END {
            if RX_STOP_PC == pc { RX_BEST_END = ii; return true }
            return false
        }
        if op == RX_LOOKB_END {
            if RX_FORCE_END >= 0 { return ii == RX_FORCE_END }
            return false
        }
        if op == RX_LOOKB_START {
            let end_idx = rx_i4a(iso, RX_PROG_CUR, pc);
            let neg = rx_i4b(iso, RX_PROG_CUR, pc) != 0;
            let old_stop = RX_STOP_PC;
            let old_best = RX_BEST_END;
            let old_force = RX_FORCE_END;
            for ci in 0..64 { RX_CAPS_BACKUP[ci] = RX_CAPS[ci]; }
            RX_STOP_PC = end_idx;
            RX_FORCE_END = ii;
            let matched = false;
            let si = 0;
            while si <= ii && !matched {
                for ci in 0..64 { RX_CAPS[ci] = RX_CAPS_BACKUP[ci]; }
                if rx_run(iso, pc + 1, si, depth + 1) { matched = true; }
                si++;
            }
            RX_STOP_PC = old_stop;
            RX_FORCE_END = old_force;
            RX_BEST_END = old_best;
            if matched == neg {
                for ci in 0..64 { RX_CAPS[ci] = RX_CAPS_BACKUP[ci]; }
                return false
            }
            if neg {
                for ci in 0..64 { RX_CAPS[ci] = RX_CAPS_BACKUP[ci]; }
            }
            pc = end_idx + 1;
            continue
        }
        if op == RX_LOOK_START {
            let end_idx = rx_i4a(iso, RX_PROG_CUR, pc);
            let neg = rx_i4b(iso, RX_PROG_CUR, pc) != 0;
            let old_stop = RX_STOP_PC;
            let old_best = RX_BEST_END;
            for ci in 0..64 { RX_CAPS_BACKUP[ci] = RX_CAPS[ci]; }
            RX_STOP_PC = end_idx;
            let ok = rx_run(iso, pc + 1, ii, depth + 1);
            RX_STOP_PC = old_stop;
            if ok == neg {
                for ci in 0..64 { RX_CAPS[ci] = RX_CAPS_BACKUP[ci]; }
                RX_BEST_END = old_best;
                return false
            }
            if neg {
                for ci in 0..64 { RX_CAPS[ci] = RX_CAPS_BACKUP[ci]; }
            }
            RX_BEST_END = old_best;
            pc = end_idx + 1;
            continue
        }
        if op == RX_BACKREF {
            let gid = rx_i4a(iso, RX_PROG_CUR, pc);
            let gs = (gid >= 0 && gid * 2 + 1 < 64) ? RX_CAPS[gid * 2] : -1;
            let ge = (gid >= 0 && gid * 2 + 1 < 64) ? RX_CAPS[gid * 2 + 1] : -1;
            if gs >= 0 && ge >= 0 {
                let glen = ge - gs;
                if ii + glen > RX_INLEN { return false }
                for bi in 0..glen {
                    if isolate.str_char_code_at(iso, RX_IN_CUR, ii + bi) != isolate.str_char_code_at(iso, RX_IN_CUR, gs + bi) { return false }
                }
                ii += glen;
            }
            pc++;
            continue
        }
        if op == RX_CHAR || op == RX_ANY || op == RX_CLASS {
            if ii >= RX_INLEN { return false }
            let ch = isolate.str_char_code_at(iso, RX_IN_CUR, ii);
            if op == RX_ANY {
                if ch == 10 && (RX_FLAGS_CUR & RXF_S) == 0 { return false }
                ii++; pc++; continue
            }
            if op == RX_CHAR {
                let want = rx_i4a(iso, RX_PROG_CUR, pc);
                if rx_ci(ch) != rx_ci(want) { return false }
                ii++; pc++; continue
            }
            let cidx = rx_i4a(iso, RX_PROG_CUR, pc);
            let cls = isolate.arr_get(iso, RX_CLASSES_CUR, cidx);
            if !rx_class_match(iso, cls, rx_ci(ch)) { return false }
            ii++; pc++; continue
        }
        return false
    }
    false
}

def regexp_class_check(iso: isolate.Isolate, v: long) noalloc -> bool {
    value.js_is_handle(v, value.TAG_OBJ) && isolate.obj_class(iso, v) == isolate.CLS_REGEXP
}

def regexp_new(iso: isolate.Isolate, pat_v: long, flags_v: long) noalloc -> long {
    let pat = value.js_undef();
    let flags = value.js_undef();
    if regexp_class_check(iso, pat_v) {
        let internal = isolate.obj_internal_get(iso, pat_v);
        if value.js_is_handle(internal, value.TAG_ARR) && isolate.arr_len(iso, internal) >= 2 {
            pat = isolate.arr_get(iso, internal, 0);
            flags = isolate.arr_get(iso, internal, 1);
        }
    } else if !value.js_is_undef(pat_v) {
        pat = ops.to_string(iso, pat_v);
    }
    if !value.js_is_undef(flags_v) { flags = ops.to_string(iso, flags_v); }
    if value.js_is_undef(pat) { pat = sval(iso, ""); }
    if value.js_is_undef(flags) { flags = sval(iso, ""); }
    let prog_pack = rx_compile(iso, pat, flags);
    if prog_pack == 0 { raise_builtin(iso, 3, "Invalid regular expression"); return 0 }
    let obj = isolate.alloc_obj_proto(iso, isolate.intr_get(iso, isolate.INTR_REGEXP_PROTO), isolate.CLS_REGEXP);
    if obj == 0 { let _ = isolate.release_arr(iso, prog_pack); return 0 }
    isolate.obj_internal_set(iso, obj, prog_pack);
    let _ = isolate.release_arr(iso, prog_pack);
    let _ = isolate.obj_set_prop_attrs(iso, obj, isolate.intern_atom_str(iso, "lastIndex"), value.js_from_int(0), 7, 0, 0);
    obj
}

def regexp_exec_impl(iso: isolate.Isolate, re: long, input: long, update_last: bool, start_override: long) noalloc -> long {
    if !regexp_class_check(iso, re) { raise_builtin(iso, 1, "RegExp method called on incompatible receiver"); return 0 }
    let internal = isolate.obj_internal_get(iso, re);
    let prog = isolate.arr_get(iso, internal, 2);
    let classes = isolate.arr_get(iso, internal, 3);
    let nglob = value.js_as_int(isolate.arr_get(iso, internal, 4));
    let flags = value.js_as_int(isolate.arr_get(iso, internal, 1) == 0 ? 0 : 0);
    let flags_v = isolate.arr_get(iso, internal, 1);
    flags = rx_parse_flags(flags_v, iso);
    let len = isolate.str_u16_len(iso, input);
    let global = (flags & RXF_G) != 0;
    let sticky = (flags & RXF_Y) != 0;
    let start = 0;
    if start_override >= 0 { start = start_override; }
    else if global || sticky {
        let liv = isolate.obj_get_prop(iso, re, isolate.intern_atom_str(iso, "lastIndex"));
        if !value.js_is_undef(liv) && value.js_is_number(liv) { let f = value.js_to_f64(liv); if f > 0.0 && f < 2147483647.0 { start = f as long; } }
    }
    if start < 0 { start = 0; }
    if start > len { if update_last && (global || sticky) { let _ = isolate.obj_set_prop(iso, re, isolate.intern_atom_str(iso, "lastIndex"), value.js_from_int(0)); } return 0 }
    RX_PROG_CUR = prog;
    RX_CLASSES_CUR = classes;
    RX_IN_CUR = input;
    RX_INLEN = len;
    RX_FLAGS_CUR = flags;
    RX_STOP_PC = -1;
    RX_FORCE_END = -1;
    let names = isolate.arr_get(iso, internal, 5);
    let p0 = start;
    RX_STEPS = 0;
    while p0 <= len {
        for i in 0..64 { RX_CAPS[i] = -1; }
        RX_CAPS[0] = p0;
        if rx_run(iso, 0, p0, 0) {
            let end = RX_BEST_END;
            RX_CAPS[1] = end;
            let res = isolate.alloc_arr(iso, 8);
            let full = str_slice_u16(iso, input, p0, end);
            let _ = isolate.arr_push(iso, res, full);
            let _ = isolate.release_str(iso, full);
            for g in 1..nglob {
                let gs = RX_CAPS[g * 2];
                let ge = RX_CAPS[g * 2 + 1];
                if gs < 0 || ge < 0 { let _ = isolate.arr_push(iso, res, value.js_undef()); }
                else { let cap = str_slice_u16(iso, input, gs, ge); let _ = isolate.arr_push(iso, res, cap); let _ = isolate.release_str(iso, cap); }
            }
            let exp = isolate.arr_expando(iso, res, true);
            if exp != 0 {
                let _ = isolate.obj_set_prop(iso, exp, isolate.intern_atom_str(iso, "index"), value.js_from_int(p0));
                let _ = isolate.obj_set_prop(iso, exp, isolate.intern_atom_str(iso, "input"), input);
                if value.js_is_handle(names, value.TAG_ARR) && isolate.arr_len(iso, names) > 0 {
                    let groups = isolate.alloc_obj(iso);
                    let nn = isolate.arr_len(iso, names);
                    for ni in 0..nn {
                        let np = isolate.arr_get(iso, names, ni);
                        let gid = value.js_as_int(isolate.arr_get(iso, np, 0));
                        let gname = isolate.arr_get(iso, np, 1);
                        let gv = gid < nglob ? isolate.arr_get(iso, res, gid) : value.js_undef();
                        let _ = isolate.obj_set_prop(iso, groups, ops.op_key(iso, gname), gv);
                    }
                    let _ = isolate.obj_set_prop(iso, exp, isolate.intern_atom_str(iso, "groups"), groups);
                }
                if (flags & RXF_D) != 0 {
                    let ind = isolate.alloc_arr(iso, nglob);
                    let p0_arr = isolate.alloc_arr(iso, 2);
                    let _ = isolate.arr_push(iso, p0_arr, value.js_from_int(p0));
                    let _ = isolate.arr_push(iso, p0_arr, value.js_from_int(end));
                    let _ = isolate.arr_push(iso, ind, p0_arr);
                    let _ = isolate.release_arr(iso, p0_arr);
                    for g in 1..nglob {
                        let gs = RX_CAPS[g * 2];
                        let ge = RX_CAPS[g * 2 + 1];
                        if gs < 0 || ge < 0 {
                            let _ = isolate.arr_push(iso, ind, value.js_undef());
                        } else {
                            let pair = isolate.alloc_arr(iso, 2);
                            let _ = isolate.arr_push(iso, pair, value.js_from_int(gs));
                            let _ = isolate.arr_push(iso, pair, value.js_from_int(ge));
                            let _ = isolate.arr_push(iso, ind, pair);
                            let _ = isolate.release_arr(iso, pair);
                        }
                    }
                    let iexp = isolate.arr_expando(iso, ind, true);
                    if iexp != 0 {
                        if value.js_is_handle(names, value.TAG_ARR) && isolate.arr_len(iso, names) > 0 {
                            let igroups = isolate.alloc_obj_proto(iso, value.js_null(), isolate.CLS_ORDINARY);
                            let nn = isolate.arr_len(iso, names);
                            for ni in 0..nn {
                                let np = isolate.arr_get(iso, names, ni);
                                let gid = value.js_as_int(isolate.arr_get(iso, np, 0));
                                let gname = isolate.arr_get(iso, np, 1);
                                let gv = gid < nglob ? isolate.arr_get(iso, ind, gid) : value.js_undef();
                                let _ = isolate.obj_set_prop(iso, igroups, ops.op_key(iso, gname), gv);
                            }
                            let _ = isolate.obj_set_prop(iso, iexp, isolate.intern_atom_str(iso, "groups"), igroups);
                            let _ = isolate.release_obj(iso, igroups);
                        } else {
                            let _ = isolate.obj_set_prop(iso, iexp, isolate.intern_atom_str(iso, "groups"), value.js_undef());
                        }
                    }
                    let _ = isolate.obj_set_prop(iso, exp, isolate.intern_atom_str(iso, "indices"), ind);
                    let _ = isolate.release_arr(iso, ind);
                }
            }
            if update_last && (global || sticky) {
                let _ = isolate.obj_set_prop(iso, re, isolate.intern_atom_str(iso, "lastIndex"), value.js_from_int(end));
            }
            return res
        }
        if sticky { break }
        p0++;
    }
    if update_last && (global || sticky) {
        let _ = isolate.obj_set_prop(iso, re, isolate.intern_atom_str(iso, "lastIndex"), value.js_from_int(0));
    }
    0
}

def regexp_exec_native(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let input = ops.to_string(iso, arg_at(iso, args, 0));
    let r = regexp_exec_impl(iso, this_val, input, true, -1);
    r != 0 ? r : value.js_null()
}

def regexp_test_native(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    let input = ops.to_string(iso, arg_at(iso, args, 0));
    let r = regexp_exec_impl(iso, this_val, input, true, -1);
    value.js_bool(r != 0)
}

def regexp_tostring_native(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    if !regexp_class_check(iso, this_val) { raise_builtin(iso, 1, "RegExp method called on incompatible receiver"); return 0 }
    let internal = isolate.obj_internal_get(iso, this_val);
    let pat = isolate.arr_get(iso, internal, 0);
    let flags = isolate.arr_get(iso, internal, 1);
    let p1 = isolate.str_concat(iso, sval(iso, "/"), pat);
    let p2 = isolate.str_concat(iso, p1, sval(iso, "/"));
    let _ = isolate.release_str(iso, p1);
    let out = isolate.str_concat(iso, p2, flags);
    let _ = isolate.release_str(iso, p2);
    out
}

def regexp_source_get(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    if !regexp_class_check(iso, this_val) { return sval(iso, "") }
    let internal = isolate.obj_internal_get(iso, this_val);
    isolate.arr_get(iso, internal, 0)
}
def regexp_flags_get(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long {
    if !regexp_class_check(iso, this_val) { return sval(iso, "") }
    let internal = isolate.obj_internal_get(iso, this_val);
    isolate.arr_get(iso, internal, 1)
}
def regexp_flag_prop_get(iso: isolate.Isolate, this_val: long, args: long, bit: long) noalloc -> long {
    if !regexp_class_check(iso, this_val) { return value.js_bool(false) }
    let internal = isolate.obj_internal_get(iso, this_val);
    let flags = rx_parse_flags(isolate.arr_get(iso, internal, 1), iso);
    value.js_bool((flags & bit) != 0)
}
def regexp_global_flag(iso: isolate.Isolate, re: long) noalloc -> bool {
    if !regexp_class_check(iso, re) { return false }
    let internal = isolate.obj_internal_get(iso, re);
    (rx_parse_flags(isolate.arr_get(iso, internal, 1), iso) & RXF_G) != 0
}
def regexp_global_get(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long { regexp_flag_prop_get(iso, this_val, args, RXF_G) }
def regexp_ignorecase_get(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long { regexp_flag_prop_get(iso, this_val, args, RXF_I) }
def regexp_multiline_get(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long { regexp_flag_prop_get(iso, this_val, args, RXF_M) }
def regexp_dotall_get(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long { regexp_flag_prop_get(iso, this_val, args, RXF_S) }
def regexp_sticky_get(iso: isolate.Isolate, this_val: long, args: long) noalloc -> long { regexp_flag_prop_get(iso, this_val, args, RXF_Y) }

def regexp_find_matches(iso: isolate.Isolate, re: long, input: long, global_all: bool) noalloc -> long {
    // Collect match arrays without relying on user lastIndex mutation: drive exec directly.
    let internal = isolate.obj_internal_get(iso, re);
    let flags = rx_parse_flags(isolate.arr_get(iso, internal, 1), iso);
    let out = isolate.alloc_arr(iso, 8);
    let pos = 0;
    let len = isolate.str_u16_len(iso, input);
    while pos <= len {
        let m = regexp_exec_impl(iso, re, input, false, pos);
        if m == 0 { break }
        let _ = isolate.arr_push(iso, out, m);
        let idx = value.js_as_int(isolate.obj_get_prop(iso, m, isolate.intern_atom_str(iso, "index")));
        let clen = isolate.str_u16_len(iso, isolate.arr_get(iso, m, 0));
        if !global_all { break }
        pos = idx + (clen > 0 ? clen : 1);
        if clen == 0 && idx >= len { break }
    }
    // reset lastIndex when global
    if (flags & RXF_G) != 0 { let _ = isolate.obj_set_prop(iso, re, isolate.intern_atom_str(iso, "lastIndex"), value.js_from_int(0)); }
    out
}

def regexp_replace_build(iso: isolate.Isolate, input: long, matches: long, repl: long, is_func: bool, caps_mode: long) noalloc -> long {
    let out = sval(iso, "");
    let pos = 0;
    let n = isolate.arr_len(iso, matches);
    for mi in 0..n {
        let m = isolate.arr_get(iso, matches, mi);
        let mlen = isolate.str_u16_len(iso, isolate.arr_get(iso, m, 0));
        let idx = value.js_as_int(isolate.obj_get_prop(iso, m, isolate.intern_atom_str(iso, "index")));
        if idx < pos { continue }
        let before = str_slice_u16(iso, input, pos, idx);
        let t = isolate.str_concat(iso, out, before);
        let _ = isolate.release_str(iso, out); let _ = isolate.release_str(iso, before);
        out = t;
        let rep = sval(iso, "");
        if !is_func { rep = regexp_expand_replacement(iso, repl, m); }
        let t2 = isolate.str_concat(iso, out, rep);
        let _ = isolate.release_str(iso, out); let _ = isolate.release_str(iso, rep);
        out = t2;
        pos = idx + mlen;
        if mlen == 0 && pos == idx { pos = idx; }
    }
    if pos <= isolate.str_u16_len(iso, input) {
        let tail = str_slice_u16(iso, input, pos, isolate.str_u16_len(iso, input));
        let t = isolate.str_concat(iso, out, tail);
        let _ = isolate.release_str(iso, out); let _ = isolate.release_str(iso, tail);
        out = t;
    }
    out
}

def regexp_expand_replacement(iso: isolate.Isolate, repl: long, match_arr: long) noalloc -> long {
    let rlen = isolate.str_u16_len(iso, repl);
    let out = sval(iso, "");
    let i = 0;
    while i < rlen {
        let c = isolate.str_char_code_at(iso, repl, i);
        if c == 36 && i + 1 < rlen {
            let d = isolate.str_char_code_at(iso, repl, i + 1);
            if d == 36 { let t = isolate.str_concat(iso, out, sval(iso, "$")); let _ = isolate.release_str(iso, out); out = t; i += 2; continue }
            if d == 38 { let full = isolate.arr_get(iso, match_arr, 0); let t = isolate.str_concat(iso, out, full); let _ = isolate.release_str(iso, out); out = t; i += 2; continue }
            if d == 60 { // $<name>
                let close = -1;
                let j = i + 2;
                while j < rlen {
                    if isolate.str_char_code_at(iso, repl, j) == 62 { close = j; break }
                    j++;
                }
                if close > i + 2 {
                    let exp = isolate.arr_expando(iso, match_arr, false);
                    if exp != 0 {
                        let gv = isolate.obj_get_prop(iso, exp, isolate.intern_atom_str(iso, "groups"));
                        if value.js_is_handle(gv, value.TAG_OBJ) {
                            let name = str_slice_u16(iso, repl, i + 2, close);
                            let key = ops.op_key(iso, name);
                            let val = isolate.obj_get_prop(iso, gv, key);
                            let _ = isolate.release_str(iso, name);
                            if !value.js_is_undef(val) {
                                let vs = ops.to_string(iso, val);
                                let t = isolate.str_concat(iso, out, vs);
                                let _ = isolate.release_str(iso, out); let _ = isolate.release_str(iso, vs); out = t;
                            }
                            i = close + 1; continue
                        }
                    }
                }
            }
            if d >= 48 && d <= 57 {
                let gi = d - 48;
                let m = isolate.arr_len(iso, match_arr);
                if gi < m {
                    let cap = isolate.arr_get(iso, match_arr, gi);
                    if !value.js_is_undef(cap) { let t = isolate.str_concat(iso, out, cap); let _ = isolate.release_str(iso, out); out = t; }
                }
                i += 2; continue
            }
        }
        let chs = str_slice_u16(iso, repl, i, i + 1);
        let t = isolate.str_concat(iso, out, chs);
        let _ = isolate.release_str(iso, out); let _ = isolate.release_str(iso, chs);
        out = t;
        i++;
    }
    out
}

def regexp_str_match(iso: isolate.Isolate, sh: long, re_v: long) noalloc -> long {
    let re = re_v;
    if !regexp_class_check(iso, re) { re = regexp_new(iso, re_v, value.js_undef()); if re == 0 { return 0 } }
    let internal = isolate.obj_internal_get(iso, re);
    let flags = rx_parse_flags(isolate.arr_get(iso, internal, 1), iso);
    if (flags & RXF_G) == 0 { let r = regexp_exec_impl(iso, re, sh, true, -1); return r != 0 ? r : value.js_null() }
    let matches = regexp_find_matches(iso, re, sh, true);
    let n = isolate.arr_len(iso, matches);
    if n == 0 { let _ = isolate.release_arr(iso, matches); return value.js_null() }
    let out = isolate.alloc_arr(iso, 8);
    for i in 0..n {
        let m = isolate.arr_get(iso, matches, i);
        let full = isolate.arr_get(iso, m, 0);
        let _ = isolate.arr_push(iso, out, full);
    }
    let _ = isolate.release_arr(iso, matches);
    out
}

def regexp_str_search(iso: isolate.Isolate, sh: long, re_v: long) noalloc -> long {
    let re = re_v;
    if !regexp_class_check(iso, re) { re = regexp_new(iso, re_v, value.js_undef()); if re == 0 { return 0 } }
    let m = regexp_exec_impl(iso, re, sh, false, -1);
    if m == 0 { return value.js_from_int(-1) }
    let idx = isolate.obj_get_prop(iso, m, isolate.intern_atom_str(iso, "index"));
    let _ = isolate.release_arr(iso, m);
    idx
}

def regexp_str_match_all(iso: isolate.Isolate, sh: long, re_v: long) noalloc -> long {
    let re = re_v;
    if regexp_class_check(iso, re) {
        if !regexp_global_flag(iso, re) { raise_builtin(iso, 1, "String.prototype.matchAll called with a non-global RegExp argument"); return 0 }
    } else { re = regexp_new(iso, re_v, value.js_undef()); if re == 0 { return 0 } }
    let matches = regexp_find_matches(iso, re, sh, true);
    make_iter_object(iso, matches, 0)
}

def regexp_replace_impl(iso: isolate.Isolate, this_val: long, args: long, replace_all: bool) noalloc -> long {
    let sh = require_string(iso, this_val);
    let pat = arg_at(iso, args, 0);
    let repl = ops.to_string(iso, arg_at(iso, args, 1));
    let re = 0;
    let global = replace_all;
    if regexp_class_check(iso, pat) {
        re = pat;
        let internal = isolate.obj_internal_get(iso, re);
        let flags = rx_parse_flags(isolate.arr_get(iso, internal, 1), iso);
        if replace_all && (flags & RXF_G) == 0 { raise_builtin(iso, 1, "String.prototype.replaceAll called with a non-global RegExp argument"); return 0 }
        global = (flags & RXF_G) != 0 ? true : replace_all;
    } else { re = regexp_new(iso, ops.to_string(iso, pat), value.js_undef()); if re == 0 { return 0 } }
    let matches = regexp_find_matches(iso, re, sh, global);
    regexp_replace_build(iso, sh, matches, repl, false, 0)
}

def regexp_str_split(iso: isolate.Isolate, sh: long, se_v: long, limit: long) noalloc -> long {
    let re = se_v;
    if !regexp_class_check(iso, re) { re = regexp_new(iso, se_v, value.js_undef()); if re == 0 { return 0 } }
    let out = isolate.alloc_arr(iso, 8);
    let len = isolate.str_u16_len(iso, sh);
    if limit == 0 { return out }
    let matches = regexp_find_matches(iso, re, sh, true);
    let n = isolate.arr_len(iso, matches);
    let last = 0;
    for i in 0..n {
        if isolate.arr_len(iso, out) >= limit { break }
        let m = isolate.arr_get(iso, matches, i);
        let idx = value.js_as_int(isolate.obj_get_prop(iso, m, isolate.intern_atom_str(iso, "index")));
        let mlen = isolate.str_u16_len(iso, isolate.arr_get(iso, m, 0));
        if idx >= last {
            if idx == last && mlen == 0 && i == 0 { continue }
            let piece = str_slice_u16(iso, sh, last, idx);
            let _ = isolate.arr_push(iso, out, piece);
            let _ = isolate.release_str(iso, piece);
            last = idx + mlen;
        }
    }
    if isolate.arr_len(iso, out) < limit {
        let tail = str_slice_u16(iso, sh, last, len);
        let _ = isolate.arr_push(iso, out, tail);
        let _ = isolate.release_str(iso, tail);
    }
    out
}

// --- Realm initialization ---
def def_prop_attrs(iso: isolate.Isolate, target: long, name: str, v: long, attrs: long) noalloc -> void {
    if value.js_is_handle(target, value.TAG_CLOSURE) {
        let sh = isolate.closure_obj(iso, target);
        if sh == 0 { return; }
        let key = isolate.intern_atom_str(iso, name);
        let _ = isolate.obj_set_prop_attrs(iso, sh, key, v, attrs, 0, 0);
        return
    }
    let key = isolate.intern_atom_str(iso, name);
    let _ = isolate.obj_set_prop_attrs(iso, target, key, v, attrs, 0, 0);
}

def set_error_proto_name(iso: isolate.Isolate, proto: long, name: str) noalloc -> void {
    def_prop_attrs(iso, proto, "name", sval(iso, name), 5);
    def_prop_attrs(iso, proto, "message", sval(iso, ""), 5);
}

def install_error_ctors(iso: isolate.Isolate, g: long) noalloc -> void {
    def_ctor(iso, g, "Error", native_ids.N_CTOR_ERROR, isolate.intr_get(iso, isolate.INTR_ERR_PROTO));
    def_ctor(iso, g, "TypeError", native_ids.N_CTOR_TYPE_ERROR, isolate.intr_get(iso, isolate.INTR_TYPE_ERR_PROTO));
    def_ctor(iso, g, "RangeError", native_ids.N_CTOR_RANGE_ERROR, isolate.intr_get(iso, isolate.INTR_RANGE_ERR_PROTO));
    def_ctor(iso, g, "SyntaxError", native_ids.N_CTOR_SYNTAX_ERROR, isolate.intr_get(iso, isolate.INTR_SYNTAX_ERR_PROTO));
    def_ctor(iso, g, "ReferenceError", native_ids.N_CTOR_REFERENCE_ERROR, isolate.intr_get(iso, isolate.INTR_REF_ERR_PROTO));
    def_ctor(iso, g, "EvalError", native_ids.N_CTOR_EVAL_ERROR, isolate.intr_get(iso, isolate.INTR_EVAL_ERR_PROTO));
    def_ctor(iso, g, "URIError", native_ids.N_CTOR_URI_ERROR, isolate.intr_get(iso, isolate.INTR_URI_ERR_PROTO));
    set_error_proto_name(iso, isolate.intr_get(iso, isolate.INTR_ERR_PROTO), "Error");
    set_error_proto_name(iso, isolate.intr_get(iso, isolate.INTR_TYPE_ERR_PROTO), "TypeError");
    set_error_proto_name(iso, isolate.intr_get(iso, isolate.INTR_RANGE_ERR_PROTO), "RangeError");
    set_error_proto_name(iso, isolate.intr_get(iso, isolate.INTR_SYNTAX_ERR_PROTO), "SyntaxError");
    set_error_proto_name(iso, isolate.intr_get(iso, isolate.INTR_REF_ERR_PROTO), "ReferenceError");
    set_error_proto_name(iso, isolate.intr_get(iso, isolate.INTR_EVAL_ERR_PROTO), "EvalError");
    set_error_proto_name(iso, isolate.intr_get(iso, isolate.INTR_URI_ERR_PROTO), "URIError");
    def_method(iso, isolate.intr_get(iso, isolate.INTR_ERR_PROTO), "toString", native_ids.N_ERR_TO_STRING);
    let aggproto = isolate.alloc_obj_proto(iso, isolate.intr_get(iso, isolate.INTR_ERR_PROTO), isolate.CLS_ORDINARY);
    set_error_proto_name(iso, aggproto, "AggregateError");
    isolate.intr_set(iso, 116, aggproto);
    let _ = def_ctor(iso, isolate.intr_get(iso, isolate.INTR_GLOBAL), "AggregateError", native_ids.N_CTOR_AGGREGATE_ERROR, aggproto);
}

def init_realm_builtins(iso: isolate.Isolate) noalloc -> void {
    if isolate.intr_get(iso, INIT_FLAG_SLOT) != 0 { return; }
    let g = isolate.intr_get(iso, isolate.INTR_GLOBAL);
    let oproto = isolate.intr_get(iso, isolate.INTR_OBJ_PROTO);
    let fproto = isolate.intr_get(iso, isolate.INTR_FUN_PROTO);
    let aproto = isolate.intr_get(iso, isolate.INTR_ARR_PROTO);
    let sproto = isolate.intr_get(iso, isolate.INTR_STR_PROTO);
    let nproto = isolate.intr_get(iso, isolate.INTR_NUM_PROTO);
    let bproto = isolate.intr_get(iso, isolate.INTR_BOOL_PROTO);
    let symproto = isolate.intr_get(iso, isolate.INTR_SYM_PROTO);
    let pproto = isolate.intr_get(iso, isolate.INTR_PROM_PROTO);

    // global constants
    let _ = isolate.obj_set_prop_attrs(iso, g, isolate.intern_atom_str(iso, "globalThis"), g, 5, 0, 0);
    let _ = isolate.obj_set_prop_attrs(iso, g, isolate.intern_atom_str(iso, "undefined"), value.js_undef(), 0, 0, 0);
    let _ = isolate.obj_set_prop_attrs(iso, g, isolate.intern_atom_str(iso, "NaN"), value.TAG_NAN, 0, 0, 0);
    let _ = isolate.obj_set_prop_attrs(iso, g, isolate.intern_atom_str(iso, "Infinity"), value.js_inf(false), 0, 0, 0);

    // global functions
    def_method(iso, g, "parseInt", native_ids.N_PARSE_INT);
    def_method(iso, g, "parseFloat", native_ids.N_PARSE_FLOAT);
    def_method(iso, g, "isNaN", native_ids.N_IS_NAN);
    def_method(iso, g, "isFinite", native_ids.N_IS_FINITE);
    def_method(iso, g, "encodeURI", native_ids.N_ENCODE_URI);
    def_method(iso, g, "decodeURI", native_ids.N_DECODE_URI);
    def_method(iso, g, "encodeURIComponent", native_ids.N_ENCODE_URI_COMPONENT);
    def_method(iso, g, "decodeURIComponent", native_ids.N_DECODE_URI_COMPONENT);
    def_method(iso, g, "queueMicrotask", native_ids.N_QUEUE_MICROTASK);
    def_method(iso, g, "setTimeout", native_ids.N_SET_TIMEOUT);
    def_method(iso, g, "clearTimeout", native_ids.N_CLEAR_TIMEOUT);
    def_method(iso, g, "setInterval", native_ids.N_SET_INTERVAL);
    def_method(iso, g, "clearInterval", native_ids.N_CLEAR_INTERVAL);
    def_method(iso, g, "structuredClone", native_ids.N_STRUCTURED_CLONE);
    def_method(iso, g, "eval", native_ids.N_EVAL);

    // Object.prototype
    def_method(iso, oproto, "toString", native_ids.N_OBJ_TO_STRING);
    def_method(iso, oproto, "toLocaleString", native_ids.N_OBJ_TO_LOCALE_STRING);
    def_method(iso, oproto, "valueOf", native_ids.N_OBJ_VALUE_OF);
    def_method(iso, oproto, "hasOwnProperty", native_ids.N_OBJ_HAS_OWN_P);
    def_method(iso, oproto, "isPrototypeOf", native_ids.N_OBJ_IS_PROTO_OF);
    def_method(iso, oproto, "propertyIsEnumerable", native_ids.N_OBJ_PROP_IS_ENUM);

    // Object constructor and statics
    let octor = def_ctor(iso, g, "Object", native_ids.N_CTOR_OBJECT, oproto);
    def_method(iso, octor, "keys", native_ids.N_OBJ_KEYS);
    def_method(iso, octor, "values", native_ids.N_OBJ_VALUES);
    def_method(iso, octor, "entries", native_ids.N_OBJ_ENTRIES);
    def_method(iso, octor, "fromEntries", native_ids.N_OBJ_FROM_ENTRIES);
    def_method(iso, octor, "assign", native_ids.N_OBJ_ASSIGN);
    def_method(iso, octor, "create", native_ids.N_OBJ_CREATE);
    def_method(iso, octor, "defineProperty", native_ids.N_OBJ_DEFINE_PROP);
    def_method(iso, octor, "defineProperties", native_ids.N_OBJ_DEFINE_PROPS);
    def_method(iso, octor, "getOwnPropertyDescriptor", native_ids.N_OBJ_GET_OWN_DESC);
    def_method(iso, octor, "getOwnPropertyDescriptors", native_ids.N_OBJ_GET_OWN_DESCS);
    def_method(iso, octor, "groupBy", native_ids.N_OBJ_GROUP_BY);
    def_method(iso, octor, "getOwnPropertyNames", native_ids.N_OBJ_GET_OWN_NAMES);
    def_method(iso, octor, "getOwnPropertySymbols", native_ids.N_OBJ_GET_OWN_SYMBOLS);
    def_method(iso, octor, "getPrototypeOf", native_ids.N_OBJ_GET_PROTO);
    def_method(iso, octor, "setPrototypeOf", native_ids.N_OBJ_SET_PROTO);
    def_method(iso, octor, "freeze", native_ids.N_OBJ_FREEZE);
    def_method(iso, octor, "seal", native_ids.N_OBJ_SEAL);
    def_method(iso, octor, "isFrozen", native_ids.N_OBJ_IS_FROZEN);
    def_method(iso, octor, "isSealed", native_ids.N_OBJ_IS_SEALED);
    def_method(iso, octor, "hasOwn", native_ids.N_OBJ_HAS_OWN);
    def_method(iso, octor, "is", native_ids.N_OBJ_IS);
    def_method(iso, octor, "preventExtensions", native_ids.N_OBJ_PREVENT_EXT);
    def_method(iso, octor, "isExtensible", native_ids.N_OBJ_IS_EXT);

    // Array constructor and prototype
    let actor = def_ctor(iso, g, "Array", native_ids.N_CTOR_ARRAY, aproto);
    def_method(iso, actor, "isArray", native_ids.N_ARR_IS_ARRAY);
    def_method(iso, actor, "from", native_ids.N_ARR_FROM);
    def_method(iso, actor, "fromAsync", native_ids.N_ARR_FROM_ASYNC);
    def_method(iso, actor, "of", native_ids.N_ARR_OF);
    def_method(iso, aproto, "push", native_ids.N_ARR_PUSH);
    def_method(iso, aproto, "pop", native_ids.N_ARR_POP);
    def_method(iso, aproto, "shift", native_ids.N_ARR_SHIFT);
    def_method(iso, aproto, "unshift", native_ids.N_ARR_UNSHIFT);
    def_method(iso, aproto, "slice", native_ids.N_ARR_SLICE);
    def_method(iso, aproto, "splice", native_ids.N_ARR_SPLICE);
    def_method(iso, aproto, "concat", native_ids.N_ARR_CONCAT);
    def_method(iso, aproto, "join", native_ids.N_ARR_JOIN);
    def_method(iso, aproto, "indexOf", native_ids.N_ARR_INDEX_OF);
    def_method(iso, aproto, "lastIndexOf", native_ids.N_ARR_LAST_INDEX_OF);
    def_method(iso, aproto, "includes", native_ids.N_ARR_INCLUDES);
    def_method(iso, aproto, "find", native_ids.N_ARR_FIND);
    def_method(iso, aproto, "findIndex", native_ids.N_ARR_FIND_INDEX);
    def_method(iso, aproto, "findLast", native_ids.N_ARR_FIND_LAST);
    def_method(iso, aproto, "findLastIndex", native_ids.N_ARR_FIND_LAST_INDEX);
    def_method(iso, aproto, "map", native_ids.N_ARR_MAP);
    def_method(iso, aproto, "filter", native_ids.N_ARR_FILTER);
    def_method(iso, aproto, "reduce", native_ids.N_ARR_REDUCE);
    def_method(iso, aproto, "reduceRight", native_ids.N_ARR_REDUCE_RIGHT);
    def_method(iso, aproto, "forEach", native_ids.N_ARR_FOR_EACH);
    def_method(iso, aproto, "some", native_ids.N_ARR_SOME);
    def_method(iso, aproto, "every", native_ids.N_ARR_EVERY);
    def_method(iso, aproto, "flat", native_ids.N_ARR_FLAT);
    def_method(iso, aproto, "flatMap", native_ids.N_ARR_FLAT_MAP);
    def_method(iso, aproto, "sort", native_ids.N_ARR_SORT);
    def_method(iso, aproto, "reverse", native_ids.N_ARR_REVERSE);
    def_method(iso, aproto, "at", native_ids.N_ARR_AT);
    def_method(iso, aproto, "fill", native_ids.N_ARR_FILL);
    def_method(iso, aproto, "copyWithin", native_ids.N_ARR_COPY_WITHIN);
    def_method(iso, aproto, "keys", native_ids.N_ARR_KEYS);
    def_method(iso, aproto, "values", native_ids.N_ARR_VALUES);
    def_method(iso, aproto, "entries", native_ids.N_ARR_ENTRIES);
    def_method(iso, aproto, "toString", native_ids.N_ARR_TO_STRING);
    def_method(iso, aproto, "toLocaleString", native_ids.N_ARR_TO_STRING);
    def_method(iso, aproto, "toReversed", native_ids.N_ARR_TO_REVERSED);
    def_method(iso, aproto, "toSorted", native_ids.N_ARR_TO_SORTED);
    def_method(iso, aproto, "toSpliced", native_ids.N_ARR_TO_SPLICED);
    def_method(iso, aproto, "with", native_ids.N_ARR_WITH);

    // String constructor and prototype
    let sctor = def_ctor(iso, g, "String", native_ids.N_CTOR_STRING, sproto);
    def_method(iso, sctor, "fromCharCode", native_ids.N_STR_FROM_CHAR_CODE);
    def_method(iso, sctor, "fromCodePoint", native_ids.N_STR_FROM_CODE_POINT);
    def_method(iso, sctor, "raw", native_ids.N_STR_RAW);
    def_method(iso, sproto, "slice", native_ids.N_STR_SLICE);
    def_method(iso, sproto, "substring", native_ids.N_STR_SUBSTRING);
    def_method(iso, sproto, "substr", native_ids.N_STR_SUBSTR);
    def_method(iso, sproto, "indexOf", native_ids.N_STR_INDEX_OF);
    def_method(iso, sproto, "lastIndexOf", native_ids.N_STR_LAST_INDEX_OF);
    def_method(iso, sproto, "includes", native_ids.N_STR_INCLUDES);
    def_method(iso, sproto, "startsWith", native_ids.N_STR_STARTS_WITH);
    def_method(iso, sproto, "endsWith", native_ids.N_STR_ENDS_WITH);
    def_method(iso, sproto, "split", native_ids.N_STR_SPLIT);
    def_method(iso, sproto, "trim", native_ids.N_STR_TRIM);
    def_method(iso, sproto, "trimStart", native_ids.N_STR_TRIM_START);
    def_method(iso, sproto, "trimEnd", native_ids.N_STR_TRIM_END);
    def_method(iso, sproto, "replace", native_ids.N_STR_REPLACE);
    def_method(iso, sproto, "replaceAll", native_ids.N_STR_REPLACE_ALL);
    def_method(iso, sproto, "toLowerCase", native_ids.N_STR_TO_LOWER);
    def_method(iso, sproto, "toUpperCase", native_ids.N_STR_TO_UPPER);
    def_method(iso, sproto, "toLocaleLowerCase", native_ids.N_STR_TO_LOWER);
    def_method(iso, sproto, "toLocaleUpperCase", native_ids.N_STR_TO_UPPER);
    def_method(iso, sproto, "padStart", native_ids.N_STR_PAD_START);
    def_method(iso, sproto, "padEnd", native_ids.N_STR_PAD_END);
    def_method(iso, sproto, "repeat", native_ids.N_STR_REPEAT);
    def_method(iso, sproto, "charCodeAt", native_ids.N_STR_CHAR_CODE_AT);
    def_method(iso, sproto, "codePointAt", native_ids.N_STR_CODE_POINT_AT);
    def_method(iso, sproto, "at", native_ids.N_STR_AT);
    def_method(iso, sproto, "charAt", native_ids.N_STR_CHAR_AT);
    def_method(iso, sproto, "concat", native_ids.N_STR_CONCAT);
    def_method(iso, sproto, "match", native_ids.N_STR_MATCH);
    def_method(iso, sproto, "search", native_ids.N_STR_SEARCH);
    def_method(iso, sproto, "matchAll", native_ids.N_STR_MATCH_ALL);
    def_method(iso, sproto, "normalize", native_ids.N_STR_NORMALIZE);
    def_method(iso, sproto, "valueOf", native_ids.N_STR_VALUE_OF);
    def_method(iso, sproto, "toString", native_ids.N_STR_TO_STRING);
    def_method(iso, sproto, "localeCompare", native_ids.N_STR_LOCALE_COMPARE);
    def_method(iso, sproto, "isWellFormed", native_ids.N_STR_IS_WELL_FORMED);
    def_method(iso, sproto, "toWellFormed", native_ids.N_STR_TO_WELL_FORMED);

    // Number and Boolean
    let nctor = def_ctor(iso, g, "Number", native_ids.N_CTOR_NUMBER, nproto);
    def_method(iso, nctor, "isNaN", native_ids.N_NUM_IS_NAN);
    def_method(iso, nctor, "isFinite", native_ids.N_NUM_IS_FINITE);
    def_method(iso, nctor, "isInteger", native_ids.N_NUM_IS_INTEGER);
    def_method(iso, nctor, "isSafeInteger", native_ids.N_NUM_IS_SAFE_INT);
    def_method(iso, nctor, "parseInt", native_ids.N_PARSE_INT);
    def_method(iso, nctor, "parseFloat", native_ids.N_PARSE_FLOAT);
    def_prop_attrs(iso, nctor, "MAX_VALUE", value.js_number(1.7976931348623157e308), 0);
    def_prop_attrs(iso, nctor, "MIN_VALUE", value.js_number(5e-324), 0);
    def_prop_attrs(iso, nctor, "MAX_SAFE_INTEGER", value.js_from_int(9007199254740991), 0);
    def_prop_attrs(iso, nctor, "MIN_SAFE_INTEGER", value.js_from_int(-9007199254740991), 0);
    def_prop_attrs(iso, nctor, "EPSILON", value.js_number(2.220446049250313e-16), 0);
    def_prop_attrs(iso, nctor, "POSITIVE_INFINITY", value.js_inf(false), 0);
    def_prop_attrs(iso, nctor, "NEGATIVE_INFINITY", value.js_inf(true), 0);
    def_prop_attrs(iso, nctor, "NaN", value.TAG_NAN, 0);
    def_method(iso, nproto, "toString", native_ids.N_NUM_TO_STRING);
    def_method(iso, nproto, "toLocaleString", native_ids.N_NUM_TO_STRING);
    def_method(iso, nproto, "toFixed", native_ids.N_NUM_TO_FIXED);
    def_method(iso, nproto, "toPrecision", native_ids.N_NUM_TO_PRECISION);
    def_method(iso, nproto, "toExponential", native_ids.N_NUM_TO_EXPONENTIAL);
    def_method(iso, nproto, "valueOf", native_ids.N_NUM_VALUE_OF);
    let _bctor = def_ctor(iso, g, "Boolean", native_ids.N_CTOR_BOOLEAN, bproto);
    def_method(iso, bproto, "toString", native_ids.N_BOOL_TO_STRING);
    def_method(iso, bproto, "valueOf", native_ids.N_BOOL_VALUE_OF);

    // Symbol
    let symctor = def_ctor(iso, g, "Symbol", native_ids.N_CTOR_SYMBOL, symproto);
    def_method(iso, symctor, "for", native_ids.N_SYM_FOR);
    def_method(iso, symctor, "keyFor", native_ids.N_SYM_KEY_FOR);
    def_prop_attrs(iso, symctor, "iterator", isolate.intr_get(iso, isolate.INTR_SYMBOL_ITERATOR), 0);
    def_prop_attrs(iso, symctor, "asyncIterator", isolate.intr_get(iso, isolate.INTR_SYMBOL_ASYNC_ITERATOR), 0);
    def_prop_attrs(iso, symctor, "toStringTag", isolate.intr_get(iso, isolate.INTR_SYMBOL_TO_STRING_TAG), 0);
    def_prop_attrs(iso, symctor, "hasInstance", isolate.intr_get(iso, isolate.INTR_SYMBOL_HAS_INSTANCE), 0);
    def_prop_attrs(iso, symctor, "toPrimitive", isolate.intr_get(iso, isolate.INTR_SYMBOL_TO_PRIMITIVE), 0);
    def_prop_attrs(iso, symctor, "species", isolate.intr_get(iso, isolate.INTR_SYMBOL_SPECIES), 0);
    def_prop_attrs(iso, symctor, "isConcatSpreadable", isolate.intr_get(iso, isolate.INTR_SYMBOL_IS_CONCAT_SPREADABLE), 0);
    def_prop_attrs(iso, symctor, "unscopables", isolate.intr_get(iso, isolate.INTR_SYMBOL_UNSCOPABLES), 0);
    def_prop_attrs(iso, symctor, "match", isolate.intr_get(iso, isolate.INTR_SYMBOL_MATCH), 0);
    def_prop_attrs(iso, symctor, "replace", isolate.intr_get(iso, isolate.INTR_SYMBOL_REPLACE), 0);
    def_prop_attrs(iso, symctor, "search", isolate.intr_get(iso, isolate.INTR_SYMBOL_SEARCH), 0);
    def_prop_attrs(iso, symctor, "split", isolate.intr_get(iso, isolate.INTR_SYMBOL_SPLIT), 0);
    def_prop_attrs(iso, symctor, "matchAll", isolate.intr_get(iso, isolate.INTR_SYMBOL_MATCH_ALL), 0);
    def_method(iso, symproto, "toString", native_ids.N_SYM_TO_STRING);
    def_method(iso, symproto, "valueOf", native_ids.N_SYM_VALUE_OF);
    def_getter(iso, symproto, "description", native_ids.N_SYM_DESC_GET);

    // Function.prototype
    let fproto_name = isolate.alloc_str_from_y(iso, "", true);
    let _ = isolate.obj_set_prop_attrs(iso, fproto, isolate.intern_atom_str(iso, "name"), fproto_name, 4, 0, 0);
    let _ = isolate.obj_set_prop_attrs(iso, fproto, isolate.intern_atom_str(iso, "length"), value.js_from_int(0), 4, 0, 0);
    def_method(iso, fproto, "call", native_ids.N_FUN_CALL);
    def_method(iso, fproto, "apply", native_ids.N_FUN_APPLY);
    def_method(iso, fproto, "bind", native_ids.N_FUN_BIND);
    def_method(iso, fproto, "toString", native_ids.N_FUN_TO_STRING);
    let _fctor = def_ctor(iso, g, "Function", native_ids.N_CTOR_FUNCTION, fproto);

    // Promise
    let pctor = def_ctor(iso, g, "Promise", native_ids.N_CTOR_PROMISE, pproto);
    def_method(iso, pctor, "resolve", native_ids.N_PROM_RESOLVE);
    def_method(iso, pctor, "reject", native_ids.N_PROM_REJECT);
    def_method(iso, pctor, "all", native_ids.N_PROM_ALL);
    def_method(iso, pctor, "race", native_ids.N_PROM_RACE);
    def_method(iso, pctor, "allSettled", native_ids.N_PROM_ALL_SETTLED);
    def_method(iso, pctor, "any", native_ids.N_PROM_ANY);
    def_method(iso, pctor, "withResolvers", native_ids.N_PROM_WITH_RESOLVERS);
    def_method(iso, pctor, "try", native_ids.N_PROM_TRY);
    def_method(iso, pproto, "then", native_ids.N_PROM_THEN);
    def_method(iso, pproto, "catch", native_ids.N_PROM_CATCH);
    def_method(iso, pproto, "finally", native_ids.N_PROM_FINALLY);
    let pspecies = isolate.intr_get(iso, isolate.INTR_SYMBOL_SPECIES);
    if pspecies != 0 { def_getter_symbol(iso, pctor, pspecies, native_ids.N_PROM_SPECIES_GET, "[Symbol.species]"); }
    let ptagsym = isolate.intr_get(iso, isolate.INTR_SYMBOL_TO_STRING_TAG);
    if ptagsym != 0 {
        let tkey = ops.op_key(iso, ptagsym);
        let _ = isolate.obj_set_prop_attrs(iso, pproto, tkey, sval(iso, "Promise"), 4, 0, 0);
    }

    // Errors
    install_error_ctors(iso, g);

    // Math object
    let mobj = isolate.intr_get(iso, isolate.INTR_MATH);
    def_prop_attrs(iso, mobj, "PI", value.js_number(math.pi), 0);
    def_prop_attrs(iso, mobj, "E", value.js_number(2.718281828459045), 0);
    def_prop_attrs(iso, mobj, "LN2", value.js_number(0.6931471805599453), 0);
    def_prop_attrs(iso, mobj, "LN10", value.js_number(2.302585092994046), 0);
    def_prop_attrs(iso, mobj, "LOG2E", value.js_number(1.4426950408889634), 0);
    def_prop_attrs(iso, mobj, "LOG10E", value.js_number(0.4342944819032518), 0);
    def_prop_attrs(iso, mobj, "SQRT2", value.js_number(1.4142135623730951), 0);
    def_prop_attrs(iso, mobj, "SQRT1_2", value.js_number(0.7071067811865476), 0);
    def_method(iso, mobj, "abs", native_ids.N_MATH_ABS);
    def_method(iso, mobj, "floor", native_ids.N_MATH_FLOOR);
    def_method(iso, mobj, "ceil", native_ids.N_MATH_CEIL);
    def_method(iso, mobj, "round", native_ids.N_MATH_ROUND);
    def_method(iso, mobj, "trunc", native_ids.N_MATH_TRUNC);
    def_method(iso, mobj, "max", native_ids.N_MATH_MAX);
    def_method(iso, mobj, "min", native_ids.N_MATH_MIN);
    def_method(iso, mobj, "pow", native_ids.N_MATH_POW);
    def_method(iso, mobj, "sqrt", native_ids.N_MATH_SQRT);
    def_method(iso, mobj, "cbrt", native_ids.N_MATH_CBRT);
    def_method(iso, mobj, "sign", native_ids.N_MATH_SIGN);
    def_method(iso, mobj, "fround", native_ids.N_MATH_FROUND);
    def_method(iso, mobj, "log1p", native_ids.N_MATH_LOG1P);
    def_method(iso, mobj, "expm1", native_ids.N_MATH_EXPM1);
    def_method(iso, mobj, "sinh", native_ids.N_MATH_SINH);
    def_method(iso, mobj, "cosh", native_ids.N_MATH_COSH);
    def_method(iso, mobj, "tanh", native_ids.N_MATH_TANH);
    def_method(iso, mobj, "asinh", native_ids.N_MATH_ASINH);
    def_method(iso, mobj, "acosh", native_ids.N_MATH_ACOSH);
    def_method(iso, mobj, "atanh", native_ids.N_MATH_ATANH);
    def_method(iso, mobj, "sin", native_ids.N_MATH_SIN);
    def_method(iso, mobj, "cos", native_ids.N_MATH_COS);
    def_method(iso, mobj, "tan", native_ids.N_MATH_TAN);
    def_method(iso, mobj, "asin", native_ids.N_MATH_ASIN);
    def_method(iso, mobj, "acos", native_ids.N_MATH_ACOS);
    def_method(iso, mobj, "atan", native_ids.N_MATH_ATAN);
    def_method(iso, mobj, "atan2", native_ids.N_MATH_ATAN2);
    def_method(iso, mobj, "exp", native_ids.N_MATH_EXP);
    def_method(iso, mobj, "log", native_ids.N_MATH_LOG);
    def_method(iso, mobj, "log2", native_ids.N_MATH_LOG2);
    def_method(iso, mobj, "log10", native_ids.N_MATH_LOG10);
    def_method(iso, mobj, "hypot", native_ids.N_MATH_HYPOT);
    def_method(iso, mobj, "clz32", native_ids.N_MATH_CLZ32);
    def_method(iso, mobj, "imul", native_ids.N_MATH_IMUL);
    def_method(iso, mobj, "random", native_ids.N_MATH_RANDOM);
    def_global(iso, g, "Math", mobj);

    // JSON
    let jobj = isolate.intr_get(iso, isolate.INTR_JSON);
    def_method(iso, jobj, "parse", native_ids.N_JSON_PARSE);
    def_method(iso, jobj, "stringify", native_ids.N_JSON_STRINGIFY);
    def_global(iso, g, "JSON", jobj);

    // console
    let cobj = isolate.intr_get(iso, isolate.INTR_CONSOLE);
    def_method(iso, cobj, "log", native_ids.N_CONSOLE_LOG);
    def_method(iso, cobj, "info", native_ids.N_CONSOLE_INFO);
    def_method(iso, cobj, "debug", native_ids.N_CONSOLE_DEBUG);
    def_method(iso, cobj, "warn", native_ids.N_CONSOLE_WARN);
    def_method(iso, cobj, "error", native_ids.N_CONSOLE_ERROR);
    def_method(iso, cobj, "assert", native_ids.N_CONSOLE_ASSERT);
    def_method(iso, cobj, "time", native_ids.N_CONSOLE_TIME);
    def_method(iso, cobj, "timeEnd", native_ids.N_CONSOLE_TIME_END);
    def_global(iso, g, "console", cobj);

    // Date
    let dproto = isolate.intr_get(iso, isolate.INTR_DATE_PROTO);
    let dctor = def_ctor(iso, g, "Date", native_ids.N_CTOR_DATE, dproto);
    def_method(iso, dctor, "now", native_ids.N_DATE_NOW);
    def_method(iso, dctor, "parse", native_ids.N_DATE_PARSE);
    def_method(iso, dctor, "UTC", native_ids.N_DATE_UTC);
    def_method(iso, dproto, "getTime", native_ids.N_DATE_GET_TIME);
    def_method(iso, dproto, "valueOf", native_ids.N_DATE_GET_TIME);
    def_method(iso, dproto, "toISOString", native_ids.N_DATE_TO_ISO);
    def_method(iso, dproto, "toJSON", native_ids.N_DATE_TO_ISO);
    def_method(iso, dproto, "toString", native_ids.N_DATE_TO_STRING);
    def_method(iso, dproto, "valueOf", native_ids.N_DATE_GET_TIME);
    def_method(iso, dproto, "getFullYear", native_ids.N_DATE_GET_FULLYEAR);
    def_method(iso, dproto, "getUTCFullYear", native_ids.N_DATE_GET_UTCFULLYEAR);
    def_method(iso, dproto, "getMonth", native_ids.N_DATE_GET_MONTH);
    def_method(iso, dproto, "getUTCMonth", native_ids.N_DATE_GET_UTCMONTH);
    def_method(iso, dproto, "getDate", native_ids.N_DATE_GET_DATE);
    def_method(iso, dproto, "getUTCDate", native_ids.N_DATE_GET_UTCDATE);
    def_method(iso, dproto, "getDay", native_ids.N_DATE_GET_DAY);
    def_method(iso, dproto, "getUTCDay", native_ids.N_DATE_GET_UTCDAY);
    def_method(iso, dproto, "getHours", native_ids.N_DATE_GET_HOURS);
    def_method(iso, dproto, "getUTCHours", native_ids.N_DATE_GET_UTCHOURS);
    def_method(iso, dproto, "getMinutes", native_ids.N_DATE_GET_MINUTES);
    def_method(iso, dproto, "getUTCMinutes", native_ids.N_DATE_GET_UTCMINUTES);
    def_method(iso, dproto, "getSeconds", native_ids.N_DATE_GET_SECONDS);
    def_method(iso, dproto, "getUTCSeconds", native_ids.N_DATE_GET_UTCSECONDS);
    def_method(iso, dproto, "getMilliseconds", native_ids.N_DATE_GET_MS);
    def_method(iso, dproto, "getUTCMilliseconds", native_ids.N_DATE_GET_UTCMS);
    def_method(iso, dproto, "getTimezoneOffset", native_ids.N_DATE_GET_TZOFFSET);
    def_method(iso, dproto, "setTime", native_ids.N_DATE_SET_TIME);
    def_method(iso, dproto, "setFullYear", native_ids.N_DATE_SET_FULLYEAR);
    def_method(iso, dproto, "setUTCFullYear", native_ids.N_DATE_SET_UTCFULLYEAR);
    def_method(iso, dproto, "setMonth", native_ids.N_DATE_SET_MONTH);
    def_method(iso, dproto, "setUTCMonth", native_ids.N_DATE_SET_UTCMONTH);
    def_method(iso, dproto, "setDate", native_ids.N_DATE_SET_DATE);
    def_method(iso, dproto, "setUTCDate", native_ids.N_DATE_SET_UTCDATE);
    def_method(iso, dproto, "setHours", native_ids.N_DATE_SET_HOURS);
    def_method(iso, dproto, "setUTCHours", native_ids.N_DATE_SET_UTCHOURS);
    def_method(iso, dproto, "setMinutes", native_ids.N_DATE_SET_MINUTES);
    def_method(iso, dproto, "setUTCMinutes", native_ids.N_DATE_SET_UTCMINUTES);
    def_method(iso, dproto, "setSeconds", native_ids.N_DATE_SET_SECONDS);
    def_method(iso, dproto, "setUTCSeconds", native_ids.N_DATE_SET_UTCSECONDS);
    def_method(iso, dproto, "setMilliseconds", native_ids.N_DATE_SET_MS);
    def_method(iso, dproto, "setUTCMilliseconds", native_ids.N_DATE_SET_UTCMS);
    def_method(iso, dproto, "toUTCString", native_ids.N_DATE_TO_UTC_STRING);
    def_method(iso, dproto, "toGMTString", native_ids.N_DATE_TO_UTC_STRING);
    def_method(iso, dproto, "toDateString", native_ids.N_DATE_TO_DATE_STRING);
    def_method(iso, dproto, "toTimeString", native_ids.N_DATE_TO_TIME_STRING);

    // Web/host constructors and namespace objects
    let te_proto = isolate.alloc_obj_proto(iso, oproto, isolate.CLS_ORDINARY);
    let td_proto = isolate.alloc_obj_proto(iso, oproto, isolate.CLS_ORDINARY);
    let url_proto = isolate.alloc_obj_proto(iso, oproto, isolate.CLS_ORDINARY);
    let usp_proto = isolate.alloc_obj_proto(iso, oproto, isolate.CLS_ORDINARY);
    let ac_proto = isolate.alloc_obj_proto(iso, oproto, isolate.CLS_ORDINARY);
    let as_proto = isolate.alloc_obj_proto(iso, oproto, isolate.CLS_ORDINARY);
    isolate.intr_set(iso, 100, te_proto);
    isolate.intr_set(iso, 101, td_proto);
    isolate.intr_set(iso, 102, url_proto);
    isolate.intr_set(iso, 103, usp_proto);
    isolate.intr_set(iso, 104, ac_proto);
    isolate.intr_set(iso, 105, as_proto);
    let _tec = def_ctor(iso, g, "TextEncoder", native_ids.N_TEXT_ENCODER_CTOR, te_proto);
    let _tdc = def_ctor(iso, g, "TextDecoder", native_ids.N_TEXT_DECODER_CTOR, td_proto);
    let _urlc = def_ctor(iso, g, "URL", native_ids.N_URL_CTOR, url_proto);
    def_method(iso, _urlc, "canParse", native_ids.N_URL_CAN_PARSE);
    def_method(iso, _urlc, "parse", native_ids.N_URL_PARSE);
    let _uspc = def_ctor(iso, g, "URLSearchParams", native_ids.N_URL_SEARCH_PARAMS_CTOR, usp_proto);
    let _ac = def_ctor(iso, g, "AbortController", native_ids.N_ABORT_CONTROLLER_CTOR, ac_proto);
    let _as = def_ctor(iso, g, "AbortSignal", native_ids.N_ABORT_SIGNAL_CTOR, as_proto);
    def_method(iso, _as, "abort", native_ids.N_SIGNAL_ABORT_STATIC);
    def_method(iso, _as, "timeout", native_ids.N_SIGNAL_TIMEOUT);
    def_method(iso, _as, "any", native_ids.N_SIGNAL_ANY);
    def_method(iso, te_proto, "encode", native_ids.N_TE_ENCODE);
    def_method(iso, te_proto, "encodeInto", native_ids.N_TE_ENCODE_INTO);
    def_method(iso, td_proto, "decode", native_ids.N_TD_DECODE);
    def_method(iso, url_proto, "toString", native_ids.N_URL_TO_STRING);
    def_method(iso, url_proto, "toJSON", native_ids.N_URL_TO_STRING);
    def_getter(iso, url_proto, "href", native_ids.N_URL_GET_HREF);
    def_setter(iso, url_proto, "href", native_ids.N_URL_SET_HREF);
    def_getter(iso, url_proto, "origin", native_ids.N_URL_GET_ORIGIN);
    def_getter(iso, url_proto, "protocol", native_ids.N_URL_GET_PROTOCOL);
    def_setter(iso, url_proto, "protocol", native_ids.N_URL_SET_PROTOCOL);
    def_getter(iso, url_proto, "username", native_ids.N_URL_GET_USERNAME);
    def_setter(iso, url_proto, "username", native_ids.N_URL_SET_USERNAME);
    def_getter(iso, url_proto, "password", native_ids.N_URL_GET_PASSWORD);
    def_setter(iso, url_proto, "password", native_ids.N_URL_SET_PASSWORD);
    def_getter(iso, url_proto, "host", native_ids.N_URL_GET_HOST);
    def_setter(iso, url_proto, "host", native_ids.N_URL_SET_HOST);
    def_getter(iso, url_proto, "hostname", native_ids.N_URL_GET_HOSTNAME);
    def_setter(iso, url_proto, "hostname", native_ids.N_URL_SET_HOSTNAME);
    def_getter(iso, url_proto, "port", native_ids.N_URL_GET_PORT);
    def_setter(iso, url_proto, "port", native_ids.N_URL_SET_PORT);
    def_getter(iso, url_proto, "pathname", native_ids.N_URL_GET_PATHNAME);
    def_setter(iso, url_proto, "pathname", native_ids.N_URL_SET_PATHNAME);
    def_getter(iso, url_proto, "search", native_ids.N_URL_GET_SEARCH);
    def_setter(iso, url_proto, "search", native_ids.N_URL_SET_SEARCH);
    def_getter(iso, url_proto, "hash", native_ids.N_URL_GET_HASH);
    def_setter(iso, url_proto, "hash", native_ids.N_URL_SET_HASH);
    def_getter(iso, url_proto, "searchParams", native_ids.N_URL_GET_SEARCHPARAMS);
    def_method(iso, usp_proto, "append", native_ids.N_USP_APPEND);
    def_method(iso, usp_proto, "delete", native_ids.N_USP_DELETE);
    def_method(iso, usp_proto, "get", native_ids.N_USP_GET);
    def_method(iso, usp_proto, "getAll", native_ids.N_USP_GET_ALL);
    def_method(iso, usp_proto, "has", native_ids.N_USP_HAS);
    def_method(iso, usp_proto, "set", native_ids.N_USP_SET);
    def_method(iso, usp_proto, "sort", native_ids.N_USP_SORT);
    def_method(iso, usp_proto, "keys", native_ids.N_USP_KEYS);
    def_method(iso, usp_proto, "values", native_ids.N_USP_VALUES);
    def_method(iso, usp_proto, "entries", native_ids.N_USP_ENTRIES);
    def_method(iso, usp_proto, "forEach", native_ids.N_USP_FOR_EACH);
    def_getter(iso, usp_proto, "size", native_ids.N_USP_SIZE_GET);
    def_method_symbol(iso, usp_proto, isolate.intr_get(iso, isolate.INTR_SYMBOL_ITERATOR), native_ids.N_USP_ENTRIES);
    def_method(iso, ac_proto, "abort", native_ids.N_ABORT_ABORT);
    def_method(iso, as_proto, "addEventListener", native_ids.N_ABORT_SIGNAL_ADD);
    def_method(iso, as_proto, "removeEventListener", native_ids.N_ABORT_SIGNAL_REMOVE);
    def_method(iso, as_proto, "throwIfAborted", native_ids.N_SIGNAL_THROW_IF_ABORTED);
    def_method(iso, usp_proto, "toString", native_ids.N_USP_TO_STRING);
    let cryptobj = isolate.alloc_obj(iso);
    if cryptobj != 0 {
        def_method(iso, cryptobj, "getRandomValues", native_ids.N_CRYPTO_RANDOM);
        def_method(iso, cryptobj, "randomUUID", native_ids.N_CRYPTO_RANDOM_UUID);
        let _ = isolate.obj_set_prop(iso, g, isolate.intern_atom_str(iso, "crypto"), cryptobj);
    }
    let headers_proto = isolate.alloc_obj_proto(iso, oproto, isolate.CLS_ORDINARY);
    let stream_proto = isolate.alloc_obj_proto(iso, oproto, isolate.CLS_ORDINARY);
    let reader_proto = isolate.alloc_obj_proto(iso, oproto, isolate.CLS_ORDINARY);
    isolate.intr_set(iso, 117, headers_proto);
    isolate.intr_set(iso, 118, stream_proto);
    isolate.intr_set(iso, 119, reader_proto);
    let _hc = def_ctor(iso, g, "Headers", native_ids.N_HEADERS_CTOR, headers_proto);
    def_method(iso, headers_proto, "append", native_ids.N_HEADERS_APPEND);
    def_method(iso, headers_proto, "delete", native_ids.N_HEADERS_DELETE);
    def_method(iso, headers_proto, "get", native_ids.N_HEADERS_GET);
    def_method(iso, headers_proto, "getSetCookie", native_ids.N_HEADERS_GET_SET_COOKIE);
    def_method(iso, headers_proto, "has", native_ids.N_HEADERS_HAS);
    def_method(iso, headers_proto, "set", native_ids.N_HEADERS_SET);
    def_method(iso, headers_proto, "keys", native_ids.N_HEADERS_KEYS);
    def_method(iso, headers_proto, "values", native_ids.N_HEADERS_VALUES);
    def_method(iso, headers_proto, "entries", native_ids.N_HEADERS_ENTRIES);
    def_method(iso, headers_proto, "forEach", native_ids.N_HEADERS_FOR_EACH);
    def_method_symbol(iso, headers_proto, isolate.intr_get(iso, isolate.INTR_SYMBOL_ITERATOR), native_ids.N_HEADERS_ENTRIES);
    def_method(iso, stream_proto, "getReader", native_ids.N_STREAM_GET_READER);
    def_method(iso, reader_proto, "read", native_ids.N_READER_READ);
    def_method(iso, reader_proto, "releaseLock", native_ids.N_READER_RELEASE_LOCK);
    let iter_h_proto = isolate.alloc_obj_proto(iso, oproto, isolate.CLS_ORDINARY);
    isolate.intr_set(iso, 120, iter_h_proto);
    let iter_ctor = def_ctor(iso, g, "Iterator", native_ids.N_ITER_CTOR, iter_h_proto);
    def_method(iso, iter_ctor, "from", native_ids.N_ITER_FROM);
    def_method(iso, iter_h_proto, "next", native_ids.N_ITER_NEXT_HELPER);
    def_method(iso, iter_h_proto, "map", native_ids.N_ITER_MAP);
    def_method(iso, iter_h_proto, "filter", native_ids.N_ITER_FILTER);
    def_method(iso, iter_h_proto, "take", native_ids.N_ITER_TAKE);
    def_method(iso, iter_h_proto, "drop", native_ids.N_ITER_DROP);
    def_method(iso, iter_h_proto, "toArray", native_ids.N_ITER_TO_ARRAY);
    def_method(iso, iter_h_proto, "forEach", native_ids.N_ITER_FOR_EACH);
    def_method(iso, iter_h_proto, "reduce", native_ids.N_ITER_REDUCE);
    def_method(iso, iter_h_proto, "some", native_ids.N_ITER_SOME);
    def_method(iso, iter_h_proto, "every", native_ids.N_ITER_EVERY);
    def_method(iso, iter_h_proto, "find", native_ids.N_ITER_FIND);
    def_method_symbol(iso, iter_h_proto, isolate.intr_get(iso, isolate.INTR_SYMBOL_ITERATOR), native_ids.N_ITER_SELF);
    let iter_tag = sval(iso, "Iterator");
    let _ = isolate.obj_set_prop_attrs(iso, iter_h_proto, ops.op_key(iso, isolate.intr_get(iso, isolate.INTR_SYMBOL_TO_STRING_TAG)), iter_tag, 4, 0, 0);
    let _ = isolate.release_str(iso, iter_tag);
    def_method(iso, g, "fetch", native_ids.N_FETCH);
    let fsobj = isolate.alloc_obj(iso);
    if fsobj != 0 {
        def_method(iso, fsobj, "readFileSync", native_ids.N_FS_READ_FILE_SYNC);
        def_method(iso, fsobj, "writeFileSync", native_ids.N_FS_WRITE_FILE_SYNC);
        def_method(iso, fsobj, "existsSync", native_ids.N_FS_EXISTS_SYNC);
        def_method(iso, fsobj, "statSync", native_ids.N_FS_STAT_SYNC);
        def_method(iso, fsobj, "lstatSync", native_ids.N_FS_LSTAT_SYNC);
        def_method(iso, fsobj, "readdirSync", native_ids.N_FS_READ_DIR_SYNC);
        def_method(iso, fsobj, "readFile", native_ids.N_FS_READ_FILE);
        def_method(iso, fsobj, "writeFile", native_ids.N_FS_WRITE_FILE);
        def_method(iso, fsobj, "stat", native_ids.N_FS_STAT);
        def_method(iso, fsobj, "lstat", native_ids.N_FS_LSTAT);
        def_method(iso, fsobj, "readdir", native_ids.N_FS_READ_DIR);
        let _ = isolate.obj_set_prop(iso, g, isolate.intern_atom_str(iso, "fs"), fsobj);
    }
    let perfobj = isolate.alloc_obj(iso);
    if perfobj != 0 {
        def_method(iso, perfobj, "now", native_ids.N_DATE_NOW);
        let _ = isolate.obj_set_prop(iso, g, isolate.intern_atom_str(iso, "performance"), perfobj);
    }

    // Reflect
    let reflect = isolate.alloc_obj(iso);
    if reflect != 0 {
        def_value(iso, reflect, "get", native_closure(iso, native_ids.N_REF_GET, 0));
    }
    if reflect != 0 {
        def_method(iso, reflect, "get", native_ids.N_REF_GET);
        def_method(iso, reflect, "set", native_ids.N_REF_SET);
        def_method(iso, reflect, "has", native_ids.N_REF_HAS);
        def_method(iso, reflect, "deleteProperty", native_ids.N_REF_DELETE);
        def_method(iso, reflect, "ownKeys", native_ids.N_REF_OWN_KEYS);
        def_method(iso, reflect, "getPrototypeOf", native_ids.N_REF_GET_PROTO);
        def_method(iso, reflect, "setPrototypeOf", native_ids.N_REF_SET_PROTO);
        def_method(iso, reflect, "defineProperty", native_ids.N_REF_DEFINE_PROP);
        def_method(iso, reflect, "getOwnPropertyDescriptor", native_ids.N_REF_GET_OWN_DESC);
        def_method(iso, reflect, "apply", native_ids.N_REF_APPLY);
        def_method(iso, reflect, "construct", native_ids.N_REF_CONSTRUCT);
        def_method(iso, reflect, "isExtensible", native_ids.N_REF_IS_EXT);
        def_method(iso, reflect, "preventExtensions", native_ids.N_REF_PREVENT_EXT);
        let g2 = isolate.intr_get(iso, isolate.INTR_GLOBAL);
        let _ = isolate.obj_set_prop(iso, g2, isolate.intern_atom_str(iso, "Reflect"), reflect);
    }

    // BigInt
    let biproto = isolate.intr_get(iso, isolate.INTR_BIGINT_PROTO);
    let _bictor = def_ctor(iso, g, "BigInt", native_ids.N_CTOR_BIGINT, biproto);
    def_method(iso, _bictor, "asIntN", native_ids.N_BIGINT_AS_INT_N);
    def_method(iso, _bictor, "asUintN", native_ids.N_BIGINT_AS_UINT_N);
    def_method(iso, biproto, "toString", native_ids.N_BIGINT_TO_STRING);
    def_method(iso, biproto, "valueOf", native_ids.N_BIGINT_VALUE_OF);
    def_method(iso, biproto, "toLocaleString", native_ids.N_BIGINT_TO_LOCALE);

    // RegExp
    let rproto = isolate.intr_get(iso, isolate.INTR_REGEXP_PROTO);
    let _rxctor = def_ctor(iso, g, "RegExp", native_ids.N_CTOR_REGEXP, rproto);
    let _proxyctor = def_ctor(iso, g, "Proxy", native_ids.N_CTOR_PROXY, 0);
    def_method(iso, rproto, "exec", native_ids.N_RE_EXEC);
    def_method(iso, rproto, "test", native_ids.N_RE_TEST);
    def_method(iso, rproto, "toString", native_ids.N_RE_TO_STRING);
    def_getter(iso, rproto, "source", native_ids.N_RE_SOURCE_GET);
    def_getter(iso, rproto, "flags", native_ids.N_RE_FLAGS_GET);
    def_getter(iso, rproto, "global", native_ids.N_RE_GLOBAL_GET);
    def_getter(iso, rproto, "ignoreCase", native_ids.N_RE_IGNORECASE_GET);
    def_getter(iso, rproto, "multiline", native_ids.N_RE_MULTILINE_GET);
    def_getter(iso, rproto, "dotAll", native_ids.N_RE_DOTALL_GET);
    def_getter(iso, rproto, "sticky", native_ids.N_RE_STICKY_GET);
    def_getter(iso, rproto, "unicode", native_ids.N_RE_UNICODE_GET);

    // Typed arrays / ArrayBuffer / DataView
    let abproto = isolate.intr_get(iso, isolate.INTR_AB_PROTO);
    let dvproto = isolate.intr_get(iso, isolate.INTR_DATAVIEW_PROTO);
    let tproto = isolate.intr_get(iso, isolate.INTR_TYPED_PROTO);
    let abctor = def_ctor(iso, g, "ArrayBuffer", native_ids.N_CTOR_ARRAY_BUFFER, abproto);
    let _dvctor = def_ctor(iso, g, "DataView", native_ids.N_CTOR_DATA_VIEW, dvproto);
    for k in 0..9 {
        let pk = isolate.alloc_obj_proto(iso, tproto, isolate.CLS_ORDINARY);
        isolate.intr_set(iso, 106 + k, pk);
    }
    let _i8 = def_ctor(iso, g, "Int8Array", native_ids.N_CTOR_INT8_ARRAY, isolate.intr_get(iso, 106 + TA_INT8));
    let _u8 = def_ctor(iso, g, "Uint8Array", native_ids.N_CTOR_UINT8_ARRAY, isolate.intr_get(iso, 106 + TA_UINT8));
    def_method(iso, _u8, "fromBase64", native_ids.N_U8_FROM_BASE64);
    def_method(iso, _u8, "fromHex", native_ids.N_U8_FROM_HEX);
    let u8proto = isolate.intr_get(iso, 106 + TA_UINT8);
    def_method(iso, u8proto, "toBase64", native_ids.N_U8_TO_BASE64);
    def_method(iso, u8proto, "toHex", native_ids.N_U8_TO_HEX);
    def_method(iso, u8proto, "setFromBase64", native_ids.N_U8_SET_FROM_BASE64);
    def_method(iso, u8proto, "setFromHex", native_ids.N_U8_SET_FROM_HEX);
    let _u8c = def_ctor(iso, g, "Uint8ClampedArray", native_ids.N_CTOR_UINT8_CLAMPED_ARRAY, isolate.intr_get(iso, 106 + TA_UINT8C));
    let _i16 = def_ctor(iso, g, "Int16Array", native_ids.N_CTOR_INT16_ARRAY, isolate.intr_get(iso, 106 + TA_INT16));
    let _u16 = def_ctor(iso, g, "Uint16Array", native_ids.N_CTOR_UINT16_ARRAY, isolate.intr_get(iso, 106 + TA_UINT16));
    let _i32 = def_ctor(iso, g, "Int32Array", native_ids.N_CTOR_INT32_ARRAY, isolate.intr_get(iso, 106 + TA_INT32));
    let _u32 = def_ctor(iso, g, "Uint32Array", native_ids.N_CTOR_UINT32_ARRAY, isolate.intr_get(iso, 106 + TA_UINT32));
    let _f32 = def_ctor(iso, g, "Float32Array", native_ids.N_CTOR_FLOAT32_ARRAY, isolate.intr_get(iso, 106 + TA_FLOAT32));
    let _f64 = def_ctor(iso, g, "Float64Array", native_ids.N_CTOR_FLOAT64_ARRAY, isolate.intr_get(iso, 106 + TA_FLOAT64));
    def_getter(iso, abproto, "byteLength", native_ids.N_TYPED_LENGTH_GET);
    def_method(iso, abproto, "slice", native_ids.N_TYPED_SLICE);
    def_getter(iso, tproto, "length", native_ids.N_TYPED_LENGTH_GET);
    def_getter(iso, tproto, "byteLength", native_ids.N_TYPED_BYTELENGTH_GET);
    def_getter(iso, tproto, "byteOffset", native_ids.N_TYPED_BYTEOFFSET_GET);
    def_getter(iso, tproto, "buffer", native_ids.N_TYPED_BUFFER_GET);
    def_method(iso, tproto, "set", native_ids.N_TYPED_SET);
    def_method(iso, tproto, "subarray", native_ids.N_TYPED_SUBARRAY);
    def_method(iso, tproto, "slice", native_ids.N_TYPED_SLICE);
    def_method(iso, tproto, "fill", native_ids.N_TYPED_FILL);
    def_method(iso, tproto, "values", native_ids.N_TYPED_VALUES);
    def_method(iso, tproto, "keys", native_ids.N_TYPED_VALUES);
    def_method(iso, tproto, "entries", native_ids.N_TYPED_ENTRIES);
    def_method(iso, tproto, "forEach", native_ids.N_TYPED_FOREACH);
    def_method(iso, tproto, "map", native_ids.N_TYPED_MAP);
    def_method(iso, tproto, "filter", native_ids.N_TYPED_FILTER);
    def_method(iso, tproto, "reduce", native_ids.N_TYPED_REDUCE);
    def_method(iso, tproto, "reduceRight", native_ids.N_TYPED_REDUCE_RIGHT);
    def_method(iso, tproto, "some", native_ids.N_TYPED_SOME);
    def_method(iso, tproto, "every", native_ids.N_TYPED_EVERY);
    def_method(iso, tproto, "find", native_ids.N_TYPED_FIND);
    def_method(iso, tproto, "findIndex", native_ids.N_TYPED_FIND_INDEX);
    def_method(iso, tproto, "indexOf", native_ids.N_TYPED_INDEXOF);
    def_method(iso, tproto, "lastIndexOf", native_ids.N_TYPED_LAST_INDEXOF);
    def_method(iso, tproto, "includes", native_ids.N_TYPED_INCLUDES);
    def_method(iso, tproto, "join", native_ids.N_TYPED_JOIN);
    def_method(iso, tproto, "toString", native_ids.N_TYPED_JOIN);
    def_method(iso, tproto, "reverse", native_ids.N_TYPED_REVERSE);
    def_method(iso, tproto, "sort", native_ids.N_TYPED_SORT);
    def_method(iso, tproto, "copyWithin", native_ids.N_TYPED_COPY_WITHIN);
    def_method(iso, tproto, "at", native_ids.N_TYPED_AT);
    def_getter(iso, dvproto, "byteLength", native_ids.N_TYPED_BYTELENGTH_GET);
    def_getter(iso, dvproto, "byteOffset", native_ids.N_TYPED_BYTEOFFSET_GET);
    def_getter(iso, dvproto, "buffer", native_ids.N_TYPED_BUFFER_GET);
    def_method(iso, dvproto, "getInt8", native_ids.N_DV_GET_I8);
    def_method(iso, dvproto, "getUint8", native_ids.N_DV_GET_U8);
    def_method(iso, dvproto, "getInt16", native_ids.N_DV_GET_I16);
    def_method(iso, dvproto, "getUint16", native_ids.N_DV_GET_U16);
    def_method(iso, dvproto, "getInt32", native_ids.N_DV_GET_I32);
    def_method(iso, dvproto, "getUint32", native_ids.N_DV_GET_U32);
    def_method(iso, dvproto, "getFloat32", native_ids.N_DV_GET_F32);
    def_method(iso, dvproto, "getFloat64", native_ids.N_DV_GET_F64);
    def_method(iso, dvproto, "setInt8", native_ids.N_DV_SET_I8);
    def_method(iso, dvproto, "setUint8", native_ids.N_DV_SET_U8);
    def_method(iso, dvproto, "setInt16", native_ids.N_DV_SET_I16);
    def_method(iso, dvproto, "setUint16", native_ids.N_DV_SET_U16);
    def_method(iso, dvproto, "setInt32", native_ids.N_DV_SET_I32);
    def_method(iso, dvproto, "setUint32", native_ids.N_DV_SET_U32);
    def_method(iso, dvproto, "setFloat32", native_ids.N_DV_SET_F32);
    def_method(iso, dvproto, "setFloat64", native_ids.N_DV_SET_F64);

    // Collections: Map, Set, WeakMap, WeakSet
    let mproto = isolate.intr_get(iso, isolate.INTR_MAP_PROTO);
    let setproto = isolate.intr_get(iso, isolate.INTR_SET_PROTO);
    let wmproto = isolate.intr_get(iso, isolate.INTR_WEAKMAP_PROTO);
    let wsproto = isolate.intr_get(iso, isolate.INTR_WEAKSET_PROTO);
    let mctor = def_ctor(iso, g, "Map", native_ids.N_CTOR_MAP, mproto);
    def_method(iso, mctor, "groupBy", native_ids.N_MAP_GROUP_BY);
    def_method(iso, mproto, "union", native_ids.N_MAP_UNION);
    def_method(iso, mproto, "intersection", native_ids.N_MAP_INTERSECTION);
    def_method(iso, mproto, "difference", native_ids.N_MAP_DIFFERENCE);
    def_method(iso, mproto, "symmetricDifference", native_ids.N_MAP_SYMMETRIC_DIFFERENCE);
    def_method(iso, mproto, "isSubsetOf", native_ids.N_MAP_IS_SUBSET_OF);
    def_method(iso, mproto, "isSupersetOf", native_ids.N_MAP_IS_SUPERSET_OF);
    def_method(iso, mproto, "isDisjointFrom", native_ids.N_MAP_IS_DISJOINT_FROM);
    let _ = def_ctor(iso, g, "Set", native_ids.N_CTOR_SET, setproto);
    def_method(iso, setproto, "union", native_ids.N_SET_UNION);
    def_method(iso, setproto, "intersection", native_ids.N_SET_INTERSECTION);
    def_method(iso, setproto, "difference", native_ids.N_SET_DIFFERENCE);
    def_method(iso, setproto, "symmetricDifference", native_ids.N_SET_SYMMETRIC_DIFFERENCE);
    def_method(iso, setproto, "isSubsetOf", native_ids.N_SET_IS_SUBSET_OF);
    def_method(iso, setproto, "isSupersetOf", native_ids.N_SET_IS_SUPERSET_OF);
    def_method(iso, setproto, "isDisjointFrom", native_ids.N_SET_IS_DISJOINT_FROM);
    let _wmctor = def_ctor(iso, g, "WeakMap", native_ids.N_CTOR_WEAK_MAP, wmproto);
    let _wsctor = def_ctor(iso, g, "WeakSet", native_ids.N_CTOR_WEAK_SET, wsproto);
    def_method(iso, mproto, "set", native_ids.N_MAP_SET);
    def_method(iso, mproto, "get", native_ids.N_MAP_GET);
    def_method(iso, mproto, "has", native_ids.N_MAP_HAS);
    def_method(iso, mproto, "delete", native_ids.N_MAP_DELETE);
    def_method(iso, mproto, "clear", native_ids.N_MAP_CLEAR);
    def_method(iso, mproto, "forEach", native_ids.N_MAP_FOR_EACH);
    def_method(iso, mproto, "keys", native_ids.N_MAP_KEYS);
    def_method(iso, mproto, "values", native_ids.N_MAP_VALUES);
    def_method(iso, mproto, "entries", native_ids.N_MAP_ENTRIES);
    def_getter(iso, mproto, "size", native_ids.N_MAP_SIZE_GET);
    def_method(iso, setproto, "add", native_ids.N_SET_ADD);
    def_method(iso, setproto, "has", native_ids.N_SET_HAS);
    def_method(iso, setproto, "delete", native_ids.N_SET_DELETE);
    def_method(iso, setproto, "clear", native_ids.N_SET_CLEAR);
    def_method(iso, setproto, "forEach", native_ids.N_SET_FOR_EACH);
    def_method(iso, setproto, "values", native_ids.N_SET_VALUES);
    def_method(iso, setproto, "keys", native_ids.N_SET_KEYS);
    def_method(iso, setproto, "entries", native_ids.N_SET_ENTRIES);
    def_getter(iso, setproto, "size", native_ids.N_SET_SIZE_GET);
    def_method(iso, wmproto, "set", native_ids.N_MAP_SET);
    def_method(iso, wmproto, "get", native_ids.N_MAP_GET);
    def_method(iso, wmproto, "has", native_ids.N_MAP_HAS);
    def_method(iso, wmproto, "delete", native_ids.N_MAP_DELETE);
    def_method(iso, wsproto, "add", native_ids.N_SET_ADD);
    def_method(iso, wsproto, "has", native_ids.N_SET_HAS);
    def_method(iso, wsproto, "delete", native_ids.N_SET_DELETE);

    // AsyncFunction / AsyncGeneratorFunction / AsyncGeneratorPrototype chains
    let af_proto = isolate.intr_get(iso, isolate.INTR_ASYNC_FUN_PROTO);
    let af_ctor = isolate.intr_get(iso, isolate.INTR_ASYNC_FUN_CTOR);
    def_prop_attrs(iso, af_ctor, "prototype", af_proto, 0);
    def_prop_attrs(iso, af_proto, "constructor", af_ctor, isolate.ATTR_CONFIGURABLE);
    def_prop_attrs(iso, af_proto, "name", sval(iso, "AsyncFunction"), isolate.ATTR_CONFIGURABLE);
    let ag_proto = isolate.intr_get(iso, isolate.INTR_ASYNC_GEN_PROTO);
    let agf_proto = isolate.intr_get(iso, isolate.INTR_ASYNC_GEN_FUN_PROTO);
    let agf_ctor = isolate.intr_get(iso, isolate.INTR_ASYNC_GEN_FUN_CTOR);
    def_prop_attrs(iso, agf_ctor, "prototype", agf_proto, 0);
    def_prop_attrs(iso, agf_proto, "constructor", agf_ctor, isolate.ATTR_CONFIGURABLE);
    def_prop_attrs(iso, agf_proto, "prototype", ag_proto, isolate.ATTR_CONFIGURABLE);
    def_prop_attrs(iso, ag_proto, "constructor", agf_proto, isolate.ATTR_CONFIGURABLE);
    def_method(iso, ag_proto, "next", native_ids.N_GEN_NEXT);
    def_method(iso, ag_proto, "return", native_ids.N_GEN_RETURN);
    def_method(iso, ag_proto, "throw", native_ids.N_GEN_THROW);

    // Iterator / generator prototypes
    let iter_proto = isolate.intr_get(iso, isolate.INTR_ITER_PROTO);
    let gen_proto = isolate.intr_get(iso, isolate.INTR_GEN_PROTO);
    def_method(iso, gen_proto, "next", native_ids.N_GEN_NEXT);
    def_method(iso, gen_proto, "return", native_ids.N_GEN_RETURN);
    def_method(iso, gen_proto, "throw", native_ids.N_GEN_THROW);
    let sym_iter = isolate.intr_get(iso, isolate.INTR_SYMBOL_ITERATOR);
    def_method_symbol(iso, gen_proto, sym_iter, native_ids.N_GEN_ITER_SELF);
    def_method_symbol(iso, iter_proto, sym_iter, native_ids.N_GEN_ITER_SELF);
    def_method_symbol(iso, aproto, sym_iter, native_ids.N_ARR_VALUES);
    def_method_symbol(iso, sproto, sym_iter, native_ids.N_STR_ITERATOR);
    def_method_symbol(iso, mproto, sym_iter, native_ids.N_MAP_ENTRIES);
    def_method_symbol(iso, setproto, sym_iter, native_ids.N_SET_VALUES);
    def_method_symbol(iso, wmproto, sym_iter, native_ids.N_MAP_ENTRIES);
    def_method_symbol(iso, wsproto, sym_iter, native_ids.N_SET_VALUES);
    def_method_symbol(iso, tproto, sym_iter, native_ids.N_TYPED_VALUES);
    let _abctor_obj = isolate.intr_get(iso, isolate.INTR_OBJ_PROTO);
    if _abctor_obj != 0 && abctor != 0 { def_method(iso, abctor, "isView", native_ids.N_AB_ISVIEW); }
    isolate.intr_set(iso, INIT_FLAG_SLOT, value.js_bool(true));
}

// --- Native call dispatch ---
def str_is_well_formed(iso: isolate.Isolate, sh: long) -> bool {
    let n = isolate.str_u16_len(iso, sh);
    let i = 0;
    while i < n {
        let c = isolate.str_char_code_at(iso, sh, i);
        if c >= 0xd800 && c <= 0xdbff {
            if i + 1 >= n { return false }
            let c2 = isolate.str_char_code_at(iso, sh, i + 1);
            if c2 < 0xdc00 || c2 > 0xdfff { return false }
            i += 2;
        } else if c >= 0xdc00 && c <= 0xdfff { return false; }
        else { i++; }
    }
    true
}
def str_to_well_formed(iso: isolate.Isolate, sh: long) -> long {
    if str_is_well_formed(iso, sh) { return sh }
    let n = isolate.str_u16_len(iso, sh);
    let out = isolate.alloc_str_from_y(iso, "", false);
    let rep = isolate.alloc_str_bytes(iso, ptr_addr(&TF8_REPL[0]), 3, true);
    let i = 0;
    while i < n {
        let c = isolate.str_char_code_at(iso, sh, i);
        if c >= 0xd800 && c <= 0xdbff && i + 1 < n && isolate.str_char_code_at(iso, sh, i + 1) >= 0xdc00 && isolate.str_char_code_at(iso, sh, i + 1) <= 0xdfff {
            let seg = str_slice_u16(iso, sh, i, i + 2);
            let t = isolate.str_concat(iso, out, seg);
            let _ = isolate.release_str(iso, out); let _ = isolate.release_str(iso, seg);
            out = t; i += 2;
        } else if (c >= 0xd800 && c <= 0xdbff) || (c >= 0xdc00 && c <= 0xdfff) {
            let t = isolate.str_concat(iso, out, rep);
            let _ = isolate.release_str(iso, out);
            out = t; i++;
        } else {
            let seg = str_slice_u16(iso, sh, i, i + 1);
            let t = isolate.str_concat(iso, out, seg);
            let _ = isolate.release_str(iso, out); let _ = isolate.release_str(iso, seg);
            out = t; i++;
        }
    }
    out
}

def math_fround_f(x: float) -> float {
    if math.is_nan(x) || !math.is_finite(x) || x == 0.0 { return x }
    let sign = x < 0.0 ? -1.0 : 1.0;
    let ax = math.abs(x);
    if ax > 3.4028234663852886e38 { return sign * (1.0 / 0.0) }
    let e = math.floor(math.log(ax) / math.log(2.0)) as long;
    let scale = 0.0;
    if e >= -126 { scale = math.pow(2.0, (23 - e) as float); }
    else { scale = math.pow(2.0, 149.0); }
    let scaled = ax * scale;
    let fl = math.floor(scaled);
    let frac = scaled - fl;
    if frac > 0.5 || (frac == 0.5 && (fl - 2.0 * math.floor(fl / 2.0)) != 0.0) { fl = fl + 1.0; }
    let res = fl / scale;
    if res < 1.401298464324817e-45 { return sign * 0.0; }
    if res > 3.4028234663852886e38 { return sign * (1.0 / 0.0) }
    sign * res
}
def math_log1p_f(x: float) -> float {
    if math.is_nan(x) { return x }
    if x == -1.0 { return 0.0 - (1.0 / 0.0) }
    if x < -1.0 { return 0.0 / 0.0 }
    if math.abs(x) < 1e-4 {
        return x * (1.0 - x * (0.5 - x * (1.0 / 3.0 - x * 0.25)));
    }
    math.log(1.0 + x)
}
def math_expm1_f(x: float) -> float {
    if math.is_nan(x) { return x }
    if math.abs(x) < 1e-5 {
        return x * (1.0 + x * (0.5 + x * (1.0 / 6.0 + x / 24.0)));
    }
    math.exp(x) - 1.0
}
def math_sinh_f(x: float) -> float {
    if math.is_nan(x) || !math.is_finite(x) { return x }
    if x == 0.0 { return x }
    if x < 0.0 { return 0.0 - math_sinh_f(0.0 - x) }
    if x > 710.0 { return 1.0 / 0.0 }
    let e = math.exp(x);
    (e - 1.0 / e) * 0.5
}
def math_cosh_f(x: float) -> float {
    if math.is_nan(x) || !math.is_finite(x) { return x }
    let ax = math.abs(x);
    if ax > 710.0 { return 1.0 / 0.0 }
    let e = math.exp(ax);
    (e + 1.0 / e) * 0.5
}
def math_tanh_f(x: float) -> float {
    if math.is_nan(x) || x == 0.0 { return x }
    if x > 20.0 { return 1.0 }
    if x < -20.0 { return -1.0 }
    let e2 = math.exp(2.0 * x);
    (e2 - 1.0) / (e2 + 1.0)
}
def math_asinh_f(x: float) -> float {
    if math.is_nan(x) || !math.is_finite(x) || x == 0.0 { return x }
    let ax = math.abs(x);
    let r = 0.0;
    if ax > 1e150 { r = math.log(ax) + math.log(2.0); }
    else { r = math.log(ax + math.sqrt(ax * ax + 1.0)); }
    x < 0.0 ? 0.0 - r : r
}
def math_acosh_f(x: float) -> float {
    if math.is_nan(x) { return x }
    if x < 1.0 { return 0.0 / 0.0 }
    if x == 1.0 { return 0.0 }
    if x > 1e150 { return math.log(x) + math.log(2.0) }
    math.log(x + math.sqrt(x * x - 1.0))
}
def math_atanh_f(x: float) -> float {
    if math.is_nan(x) || x == 0.0 { return x }
    let ax = math.abs(x);
    if ax == 1.0 { return x > 0.0 ? 1.0 / 0.0 : 0.0 - (1.0 / 0.0) }
    if ax > 1.0 { return 0.0 / 0.0 }
    0.5 * math.log((1.0 + x) / (1.0 - x))
}

def call_native(iso: isolate.Isolate, id: long, this_val: long, args: long) noalloc -> long {
    if id == native_ids.N_CTOR_DATE {
        let msf = date_ctor_ms_impl(iso, args);
        return date_iso_string(iso, msf)
    }

    // constructors invoked as functions
    if id == native_ids.N_CTOR_OBJECT || id == native_ids.N_CTOR_FUNCTION || id == native_ids.N_CTOR_ARRAY
        || id == native_ids.N_CTOR_ERROR || id == native_ids.N_CTOR_TYPE_ERROR || id == native_ids.N_CTOR_RANGE_ERROR
        || id == native_ids.N_CTOR_SYNTAX_ERROR || id == native_ids.N_CTOR_REFERENCE_ERROR || id == native_ids.N_CTOR_EVAL_ERROR
        || id == native_ids.N_CTOR_URI_ERROR || id == native_ids.N_CTOR_AGGREGATE_ERROR || id == native_ids.N_CTOR_REGEXP {
        return construct_native(iso, id, args)
    }
    if id == native_ids.N_CTOR_STRING { return string_construct_impl(iso, args) }
    if id == native_ids.N_CTOR_NUMBER { return number_construct_impl(iso, args) }
    if id == native_ids.N_CTOR_BOOLEAN { return boolean_construct_impl(iso, args) }
    if id == native_ids.N_CTOR_SYMBOL { return symbol_construct_impl(iso, args) }
    if id == native_ids.N_CTOR_BIGINT { return bigint.from_value(iso, arg_at(iso, args, 0)) }
    if (id >= 500 && id <= 534) || id == native_ids.N_TEXT_ENCODER_CTOR || id == native_ids.N_TEXT_DECODER_CTOR
        || id == native_ids.N_URL_CTOR || id == native_ids.N_URL_SEARCH_PARAMS_CTOR || id == native_ids.N_HEADERS_CTOR || id == native_ids.N_ABORT_CONTROLLER_CTOR || id == native_ids.N_ABORT_SIGNAL_CTOR {
        raise_builtin(iso, 1, "Constructor requires 'new'");
        return value.js_undef()
    }
    // global functions
    if id == native_ids.N_PARSE_INT { return global_parse_int(iso, this_val, args) }
    if id == native_ids.N_PARSE_FLOAT { return global_parse_float(iso, this_val, args) }
    if id == native_ids.N_EVAL { raise_builtin(iso, 1, "eval is not supported"); return value.js_undef() }
    if id == native_ids.N_IS_NAN || id == native_ids.N_GLOBAL_IS_NAN { return global_is_nan(iso, this_val, args) }
    if id == native_ids.N_IS_FINITE || id == native_ids.N_GLOBAL_IS_FINITE { return global_is_finite(iso, this_val, args) }
    if id == native_ids.N_ENCODE_URI_COMPONENT { return uri_encode_impl(iso, to_str_val(iso, arg_at(iso, args, 0)), false) }
    if id == native_ids.N_ENCODE_URI { return uri_encode_impl(iso, to_str_val(iso, arg_at(iso, args, 0)), true) }
    if id == native_ids.N_DECODE_URI_COMPONENT || id == native_ids.N_DECODE_URI { return uri_decode_impl(iso, to_str_val(iso, arg_at(iso, args, 0))) }
    // Object statics
    if id == native_ids.N_OBJ_KEYS { return obj_keys_impl(iso, this_val, args) }
    if id == native_ids.N_OBJ_VALUES { return obj_values_impl(iso, this_val, args) }
    if id == native_ids.N_OBJ_ENTRIES { return obj_entries_impl(iso, this_val, args) }
    if id == native_ids.N_OBJ_FROM_ENTRIES { return obj_from_entries(iso, this_val, args) }
    if id == native_ids.N_OBJ_ASSIGN { return obj_assign_impl(iso, this_val, args) }
    if id == native_ids.N_OBJ_CREATE { return obj_create_impl(iso, this_val, args) }
    if id == native_ids.N_OBJ_DEFINE_PROP { return obj_define_prop(iso, this_val, args) }
    if id == native_ids.N_OBJ_DEFINE_PROPS { return obj_define_props(iso, this_val, args) }
    if id == native_ids.N_OBJ_GET_OWN_DESC { return obj_get_own_desc(iso, this_val, args) }
    if id == native_ids.N_OBJ_GET_OWN_DESCS {
        let obj = arg_at(iso, args, 0);
        let out = isolate.alloc_obj(iso);
        if value.js_is_handle(obj, value.TAG_OBJ) {
            let keys = own_keys_all(iso, obj);
            let n = isolate.arr_len(iso, keys);
            for i in 0..n {
                let kv = isolate.arr_get(iso, keys, i);
                let key = ops.op_key(iso, kv);
                let desc = get_own_descriptor(iso, obj, key);
                if !value.js_is_undef(desc) { let _ = isolate.obj_set_prop(iso, out, key, desc); }
            }
            let _ = isolate.release_arr(iso, keys);
        }
        return out
    }
    if id == native_ids.N_OBJ_GET_OWN_NAMES { return obj_get_own_names_impl(iso, this_val, args) }
    if id == native_ids.N_OBJ_GET_OWN_SYMBOLS { return obj_get_own_symbols_impl(iso, this_val, args) }
    if id == native_ids.N_OBJ_GET_PROTO { return obj_get_proto_impl(iso, this_val, args) }
    if id == native_ids.N_OBJ_SET_PROTO { return obj_set_proto_impl(iso, this_val, args) }
    if id == native_ids.N_OBJ_FREEZE { return obj_freeze_impl(iso, this_val, args) }
    if id == native_ids.N_OBJ_SEAL { return obj_seal_impl(iso, this_val, args) }
    if id == native_ids.N_OBJ_IS_FROZEN { return obj_is_frozen_impl(iso, this_val, args) }
    if id == native_ids.N_OBJ_IS_SEALED { return obj_is_sealed_impl(iso, this_val, args) }
    if id == native_ids.N_OBJ_HAS_OWN { return obj_has_own_impl(iso, this_val, args) }
    if id == native_ids.N_OBJ_IS { return obj_is_impl(iso, this_val, args) }
    if id == native_ids.N_OBJ_PREVENT_EXT { return obj_prevent_ext_impl(iso, this_val, args) }
    if id == native_ids.N_OBJ_IS_EXT { return obj_is_ext_impl(iso, this_val, args) }
    // Object.prototype
    if id == native_ids.N_OBJ_TO_STRING { return objp_to_string(iso, this_val, args) }
    if id == native_ids.N_OBJ_TO_LOCALE_STRING { return objp_to_locale(iso, this_val, args) }
    if id == native_ids.N_OBJ_VALUE_OF { return objp_value_of(iso, this_val, args) }
    if id == native_ids.N_OBJ_HAS_OWN_P { return objp_has_own(iso, this_val, args) }
    if id == native_ids.N_OBJ_IS_PROTO_OF { return objp_is_proto_of(iso, this_val, args) }
    if id == native_ids.N_OBJ_PROP_IS_ENUM { return objp_prop_is_enum(iso, this_val, args) }
    // Array statics
    if id == native_ids.N_ARR_IS_ARRAY {
        let av = arg_at(iso, args, 0);
        return value.js_bool(is_array_or_proxy_array(iso, av))
    }
    if id == native_ids.N_ARR_FROM { return arr_static_from(iso, this_val, args) }
    if id == native_ids.N_ARR_OF {
        let out = isolate.alloc_arr(iso, 8);
        let n = isolate.arr_len(iso, args);
        for i in 0..n { let _ = isolate.arr_push(iso, out, isolate.arr_get(iso, args, i)); }
        return out
    }
    // Array prototype
    if id >= 190 && id <= 226 {
        let arr = require_array(iso, this_val);
        if arr == 0 { return 0 }
        if id == native_ids.N_ARR_PUSH { return arr_push_impl(iso, arr, args) }
        if id == native_ids.N_ARR_POP { return arr_pop_impl(iso, arr) }
        if id == native_ids.N_ARR_SHIFT { return arr_shift_impl(iso, arr) }
        if id == native_ids.N_ARR_UNSHIFT { return arr_unshift_impl(iso, arr, args) }
        if id == native_ids.N_ARR_SLICE {
            let n = isolate.arr_len(iso, arr);
            let s = arg_at(iso, args, 0);
            let e = arg_at(iso, args, 1);
            return arr_slice_impl(iso, arr, value.js_is_undef(s) ? 0 : to_int_arg(iso, args, 0, 0), value.js_is_undef(e) ? n : to_int_arg(iso, args, 1, n))
        }
        if id == native_ids.N_ARR_SPLICE { return arr_splice_impl(iso, arr, args) }
        if id == native_ids.N_ARR_CONCAT { return arr_concat_impl(iso, arr, args) }
        if id == native_ids.N_ARR_JOIN {
            let sep = arg_at(iso, args, 0);
            let ssh = value.js_is_undef(sep) ? sval(iso, ",") : ops.to_string(iso, sep);
            return array_join_impl(iso, arr, ssh)
        }
        if id == native_ids.N_ARR_INDEX_OF { return arr_index_of_pos(iso, arr, args, false) }
        if id == native_ids.N_ARR_LAST_INDEX_OF { return arr_index_of_pos(iso, arr, args, true) }
        if id == native_ids.N_ARR_INCLUDES { return arr_includes_impl(iso, arr, args) }
        if id == native_ids.N_ARR_AT { return arr_at_impl(iso, arr, args) }
        if id == native_ids.N_ARR_REVERSE { return arr_reverse_impl(iso, arr) }
        if id == native_ids.N_ARR_FILL { return arr_fill_impl(iso, arr, args) }
        if id == native_ids.N_ARR_COPY_WITHIN { return arr_copy_within_impl(iso, arr, args) }
        if id == native_ids.N_ARR_FLAT { return arr_flat_top(iso, arr, args) }
        if id == native_ids.N_ARR_SORT { return arr_sort_default(iso, arr) }
        if id == native_ids.N_ARR_TO_STRING { return arr_to_string_impl(iso, arr) }
        if id == native_ids.N_ARR_WITH { return arr_with_impl(iso, arr, args) }
        if id == native_ids.N_ARR_TO_REVERSED {
            let copy = arr_slice_impl(iso, arr, 0, isolate.arr_len(iso, arr));
            return arr_reverse_impl(iso, copy)
        }
        if id == native_ids.N_ARR_TO_SORTED {
            let copy = arr_slice_impl(iso, arr, 0, isolate.arr_len(iso, arr));
            return arr_sort_default(iso, copy)
        }
        if id == native_ids.N_ARR_TO_SPLICED {
            let copy = arr_slice_impl(iso, arr, 0, isolate.arr_len(iso, arr));
            let _ = arr_splice_impl(iso, copy, args);
            return copy
        }
        if id == native_ids.N_ARR_KEYS { return make_iter_object(iso, arr, 1) }
        if id == native_ids.N_ARR_VALUES { return make_iter_object(iso, arr, 0) }
        if id == native_ids.N_ARR_ENTRIES { return make_iter_object(iso, arr, 2) }
        raise_builtin(iso, 1, "Array callback method requires VM dispatch");
        return 0
    }
    // String statics and prototype
    if id == native_ids.N_STR_ITERATOR {
        let sh = require_string(iso, this_val);
        if sh == 0 { return 0 }
        return make_iter_object(iso, sh, 0)
    }
    if id == native_ids.N_STR_IS_WELL_FORMED {
        let wsh = require_string(iso, this_val);
        if wsh == 0 { return 0 }
        return value.js_bool(str_is_well_formed(iso, wsh))
    }
    if id == native_ids.N_STR_TO_WELL_FORMED {
        let wsh = require_string(iso, this_val);
        if wsh == 0 { return 0 }
        return str_to_well_formed(iso, wsh)
    }
    if id == native_ids.N_STR_RAW { return str_raw_impl(iso, this_val, args) }
    if id == native_ids.N_STR_FROM_CHAR_CODE { return str_from_char_code_impl(iso, this_val, args) }
    if id == native_ids.N_STR_FROM_CODE_POINT { return str_from_code_point_impl(iso, this_val, args) }
    if id >= 250 && id <= 280 {
        let sh = require_string(iso, this_val);
        if sh == 0 { return 0 }
        if id == native_ids.N_STR_SLICE { return str_slice_impl(iso, sh, args) }
        if id == native_ids.N_STR_SUBSTRING {
            let len = isolate.str_u16_len(iso, sh);
            let a = clamp_int(to_int_arg(iso, args, 0, 0), 0, len);
            let b = clamp_int(to_int_arg(iso, args, 1, len), 0, len);
            let lo = a < b ? a : b; let hi = a < b ? b : a;
            return str_slice_u16(iso, sh, lo, hi)
        }
        if id == native_ids.N_STR_SUBSTR {
            let len = isolate.str_u16_len(iso, sh);
            let s = to_int_arg(iso, args, 0, 0);
            if s < 0 { s = len + s; if s < 0 { s = 0; } }
            let l = to_int_arg(iso, args, 1, len - s);
            if l < 0 { l = 0; }
            return str_slice_u16(iso, sh, s, s + l)
        }
        if id == native_ids.N_STR_INDEX_OF { return str_index_of_impl(iso, sh, args) }
        if id == native_ids.N_STR_LAST_INDEX_OF { return str_last_index_of_impl(iso, sh, args) }
        if id == native_ids.N_STR_INCLUDES { return str_includes_impl(iso, sh, args) }
        if id == native_ids.N_STR_STARTS_WITH { return str_starts_with_impl(iso, sh, args) }
        if id == native_ids.N_STR_ENDS_WITH { return str_ends_with_impl(iso, sh, args) }
        if id == native_ids.N_STR_SPLIT { return str_split_impl(iso, sh, args) }
        if id == native_ids.N_STR_MATCH { return regexp_str_match(iso, sh, arg_at(iso, args, 0)) }
        if id == native_ids.N_STR_SEARCH { return regexp_str_search(iso, sh, arg_at(iso, args, 0)) }
        if id == native_ids.N_STR_MATCH_ALL { return regexp_str_match_all(iso, sh, arg_at(iso, args, 0)) }
        if id == native_ids.N_STR_TRIM { return ascii_trim(iso, sh, 0, false) }
        if id == native_ids.N_STR_TRIM_START { return ascii_trim(iso, sh, 1, false) }
        if id == native_ids.N_STR_TRIM_END { return ascii_trim(iso, sh, 2, false) }
        if id == native_ids.N_STR_REPLACE { return str_replace_impl(iso, sh, args, false) }
        if id == native_ids.N_STR_REPLACE_ALL { return str_replace_impl(iso, sh, args, true) }
        if id == native_ids.N_STR_TO_LOWER { return str_case_impl(iso, sh, false) }
        if id == native_ids.N_STR_TO_UPPER { return str_case_impl(iso, sh, true) }
        if id == native_ids.N_STR_PAD_START { return str_pad_impl(iso, sh, args, true) }
        if id == native_ids.N_STR_PAD_END { return str_pad_impl(iso, sh, args, false) }
        if id == native_ids.N_STR_REPEAT { return str_repeat_impl(iso, sh, args) }
        if id == native_ids.N_STR_CHAR_CODE_AT { return char_code_at_impl(iso, sh, args) }
        if id == native_ids.N_STR_CODE_POINT_AT { return code_point_at_impl(iso, sh, args) }
        if id == native_ids.N_STR_AT { return str_at_impl(iso, sh, args) }
        if id == native_ids.N_STR_CHAR_AT { return char_at_impl(iso, sh, args) }
        if id == native_ids.N_STR_CONCAT { return str_concat_impl(iso, sh, args) }
        if id == native_ids.N_STR_NORMALIZE { return sh }
        if id == native_ids.N_STR_VALUE_OF || id == native_ids.N_STR_TO_STRING { return sh }
        if id == native_ids.N_STR_LOCALE_COMPARE {
            let other = ops.to_string(iso, arg_at(iso, args, 0));
            return value.js_from_int(ops.string_cmp(iso, sh, other))
        }
        raise_builtin(iso, 1, "String method not implemented");
        return 0
    }
    // Number, Boolean, Symbol, Error, Promise, Math, JSON, console
    if id == native_ids.N_NUM_TO_STRING { return num_proto_to_string(iso, this_val, args) }
    if id == native_ids.N_NUM_VALUE_OF { return num_proto_value_of(iso, this_val, args) }
    if id == native_ids.N_NUM_TO_FIXED { return num_proto_to_fixed(iso, this_val, args) }
    if id == native_ids.N_NUM_TO_PRECISION { return num_proto_to_precision(iso, this_val, args) }
    if id == native_ids.N_NUM_TO_EXPONENTIAL { return num_proto_to_exponential(iso, this_val, args) }
    if id == native_ids.N_NUM_IS_NAN { return num_static_is_nan(iso, this_val, args) }
    if id == native_ids.N_NUM_IS_FINITE { return num_static_is_finite(iso, this_val, args) }
    if id == native_ids.N_NUM_IS_INTEGER { return num_static_is_integer(iso, this_val, args) }
    if id == native_ids.N_NUM_IS_SAFE_INT { return num_static_is_safe_int(iso, this_val, args) }
    if id == native_ids.N_BOOL_TO_STRING { return bool_proto_to_string(iso, this_val, args) }
    if id == native_ids.N_BOOL_VALUE_OF { return bool_proto_value_of(iso, this_val, args) }
    if id == native_ids.N_SYM_FOR { return symbol_for_impl(iso, to_str_val(iso, arg_at(iso, args, 0))) }
    if id == native_ids.N_SYM_KEY_FOR { return symbol_key_for_impl(iso, arg_at(iso, args, 0)) }
    if id == native_ids.N_SYM_TO_STRING { return symbol_to_string_impl(iso, this_val, args) }
    if id == native_ids.N_SYM_VALUE_OF { return symbol_value_of(iso, this_val, args) }
    if id == native_ids.N_SYM_DESC_GET { return symbol_desc_get(iso, this_val, args) }
    if id == native_ids.N_ERR_TO_STRING { return error_proto_to_string(iso, this_val, args) }
    if id == native_ids.N_PROM_THEN { return promise_then_native(iso, this_val, args) }
    if id == native_ids.N_PROM_CATCH {
        let na = isolate.alloc_arr(iso, 2);
        let _ = isolate.arr_push(iso, na, value.js_undef());
        let _ = isolate.arr_push(iso, na, arg_at(iso, args, 0));
        let r = promise_then_native(iso, this_val, na);
        let _ = isolate.release_arr(iso, na);
        return r
    }
    if id == native_ids.N_PROM_FINALLY {
        let na = isolate.alloc_arr(iso, 2);
        let _ = isolate.arr_push(iso, na, arg_at(iso, args, 0));
        let _ = isolate.arr_push(iso, na, arg_at(iso, args, 0));
        let r = promise_then_native(iso, this_val, na);
        let _ = isolate.release_arr(iso, na);
        return r
    }
    if id == native_ids.N_PROM_RESOLVE { return promise_resolve_native(iso, this_val, args) }
    if id == native_ids.N_PROM_REJECT { return promise_reject_native(iso, this_val, args) }
    if id == native_ids.N_PROM_SPECIES_GET { return this_val }
    if id == native_ids.N_PROM_WITH_RESOLVERS { return promise_with_resolvers(iso, this_val, args) }
    if (id >= 420 && id <= 450) || (id >= native_ids.N_MATH_FROUND && id <= native_ids.N_MATH_ATANH) { return math_dispatch(iso, id, args) }
    if id >= 470 && id <= 477 { return console_dispatch(iso, id, args) }
    if id == native_ids.N_JSON_PARSE {
        let sh = ops.to_string(iso, arg_at(iso, args, 0));
        return json_parse_string(iso, sh)
    }
    if id == native_ids.N_JSON_STRINGIFY { return json_stringify_full(iso, args) }
    if id == native_ids.N_ITER_SELF { return this_val }
    if id == native_ids.N_TEXT_ENCODER_CTOR || id == native_ids.N_TEXT_DECODER_CTOR || id == native_ids.N_URL_CTOR || id == native_ids.N_URL_SEARCH_PARAMS_CTOR || id == native_ids.N_HEADERS_CTOR || id == native_ids.N_ABORT_CONTROLLER_CTOR || id == native_ids.N_ABORT_SIGNAL_CTOR {
        raise_builtin(iso, 1, "Constructor requires 'new'");
        return value.js_undef()
    }
    if id >= native_ids.N_DV_GET_I8 && id <= native_ids.N_DV_GET_F64 {
        let kind = id - native_ids.N_DV_GET_I8;
        return dv_get_impl(iso, this_val, args, kind)
    }
    if id >= native_ids.N_DV_SET_I8 && id <= native_ids.N_DV_SET_F64 {
        let kind = id - native_ids.N_DV_SET_I8;
        return dv_set_impl(iso, this_val, args, kind)
    }
    if id == native_ids.N_BIGINT_AS_INT_N || id == native_ids.N_BIGINT_AS_UINT_N {
        let bits_f = value.js_to_f64(ops.to_number(iso, arg_at(iso, args, 0)));
        if math.is_nan(bits_f) || !math.is_finite(bits_f) { raise_builtin(iso, 2, "Invalid bits"); return 0 }
        let bits = math.trunc(bits_f) as long;
        let xv = arg_at(iso, args, 1);
        let xb = bigint.from_value(iso, xv);
        if iso.has_exc { return 0 }
        if bits <= 0 { return bigint.from_long(iso, 0) }
        if !bigint.to_long_ok(iso, xb) { return xb }
        let x = bigint.to_long_val(iso, xb);
        if bits >= 64 { return xb }
        let mask = (1 << bits) - 1;
        if id == native_ids.N_BIGINT_AS_UINT_N {
            return bigint.from_long(iso, x & mask)
        }
        let low = x & mask;
        let signbit = 1 << (bits - 1);
        if (low & signbit) != 0 { return bigint.from_long(iso, low - (1 << bits)) }
        return bigint.from_long(iso, low)
    }
    if id == native_ids.N_BIGINT_TO_STRING {
        let bv = unbox_obj_prim(iso, this_val);
        if !value.js_is_bigint(bv) { raise_builtin(iso, 1, "BigInt.prototype.toString requires a BigInt"); return 0 }
        let radix = 10;
        let rv = arg_at(iso, args, 0);
        if !value.js_is_undef(rv) {
            let f = value.js_to_f64(ops.to_number(iso, rv));
            if math.is_nan(f) || !math.is_finite(f) { radix = 0; } else { radix = f as long; }
        }
        if radix < 2 || radix > 36 { raise_builtin(iso, 2, "toString() radix must be between 2 and 36"); return 0 }
        return bigint.to_string_radix(iso, bv, radix)
    }
    if id == native_ids.N_BIGINT_VALUE_OF {
        let bv = unbox_obj_prim(iso, this_val);
        if !value.js_is_bigint(bv) { raise_builtin(iso, 1, "BigInt.prototype.valueOf requires a BigInt"); return 0 }
        return bv
    }
    if id == native_ids.N_BIGINT_TO_LOCALE {
        let bv = unbox_obj_prim(iso, this_val);
        if !value.js_is_bigint(bv) { raise_builtin(iso, 1, "BigInt.prototype.toLocaleString requires a BigInt"); return 0 }
        return bigint.to_string(iso, bv)
    }
    if id >= native_ids.N_SET_UNION && id <= native_ids.N_SET_IS_DISJOINT_FROM {
        return set_method_impl(iso, this_val, args, id - native_ids.N_SET_UNION)
    }
    if id >= native_ids.N_MAP_UNION && id <= native_ids.N_MAP_IS_DISJOINT_FROM {
        return map_method_impl(iso, this_val, args, id - native_ids.N_MAP_UNION)
    }
    if id == native_ids.N_TYPED_INDEXOF { return typed_indexof_impl(iso, this_val, args, false, false) }
    if id == native_ids.N_TYPED_LAST_INDEXOF { return typed_indexof_impl(iso, this_val, args, true, false) }
    if id == native_ids.N_TYPED_INCLUDES { return typed_indexof_impl(iso, this_val, args, false, true) }
    if id == native_ids.N_TYPED_JOIN { return typed_join_impl(iso, this_val, args) }
    if id == native_ids.N_TYPED_REVERSE { return typed_reverse_impl(iso, this_val) }
    if id == native_ids.N_TYPED_SORT { return typed_sort_impl(iso, this_val, args) }
    if id == native_ids.N_TYPED_COPY_WITHIN { return typed_copy_within_impl(iso, this_val, args) }
    if id == native_ids.N_TYPED_AT { return typed_at_impl(iso, this_val, args) }
    if id == native_ids.N_U8_FROM_BASE64 { return u8_from_base64_impl(iso, this_val, args) }
    if id == native_ids.N_U8_FROM_HEX { return u8_from_hex_impl(iso, this_val, args) }
    if id == native_ids.N_U8_TO_BASE64 { return u8_to_base64_impl(iso, this_val, args) }
    if id == native_ids.N_U8_TO_HEX { return u8_to_hex_impl(iso, this_val, args) }
    if id == native_ids.N_U8_SET_FROM_BASE64 { return u8_set_from_base64_impl(iso, this_val, args) }
    if id == native_ids.N_U8_SET_FROM_HEX { return u8_set_from_hex_impl(iso, this_val, args) }
    if id == native_ids.N_TE_ENCODE { return text_encode_impl(iso, this_val, args) }
    if id == native_ids.N_TE_ENCODE_INTO { return text_encode_into_impl(iso, this_val, args) }
    if id == native_ids.N_TD_DECODE { return text_decode_impl(iso, this_val, args) }
    if id == native_ids.N_THROW_CALLEE_GETTER { raise_builtin(iso, 1, "'callee' is not accessible in strict mode"); return value.js_undef() }
    if id == native_ids.N_URL_TO_STRING { return url_get_attr(iso, this_val, 0) }
    if id >= native_ids.N_URL_GET_HREF && id <= native_ids.N_URL_GET_SEARCHPARAMS {
        return url_get_attr(iso, this_val, id - native_ids.N_URL_GET_HREF)
    }
    if id >= native_ids.N_URL_SET_HREF && id <= native_ids.N_URL_SET_HASH {
        return url_set_attr(iso, this_val, args, id - native_ids.N_URL_SET_HREF)
    }
    if id == native_ids.N_USP_APPEND { usp_append_pair(iso, this_val, to_str_val(iso, arg_at(iso, args, 0)), to_str_val(iso, arg_at(iso, args, 1))); usp_sync_url(iso, this_val); return value.js_undef() }
    if id == native_ids.N_USP_SET {
        let p = usp_pairs(iso, this_val);
        let k = to_str_val(iso, arg_at(iso, args, 0)); let v = to_str_val(iso, arg_at(iso, args, 1));
        if p != 0 {
            let out = isolate.alloc_arr(iso, 8);
            let n = isolate.arr_len(iso, p); let placed = false;
            for i in 0..n {
                let pair = isolate.arr_get(iso, p, i);
                if ops.strict_eq(iso, isolate.arr_get(iso, pair, 0), k) {
                    if !placed {
                        let npair = isolate.alloc_arr(iso, 2);
                        let _ = isolate.arr_push(iso, npair, k);
                        let _ = isolate.arr_push(iso, npair, v);
                        let _ = isolate.arr_push(iso, out, npair);
                        let _ = isolate.release_arr(iso, npair);
                        placed = true;
                    }
                } else { let _ = isolate.arr_push(iso, out, pair); }
            }
            if !placed {
                let npair = isolate.alloc_arr(iso, 2);
                let _ = isolate.arr_push(iso, npair, k);
                let _ = isolate.arr_push(iso, npair, v);
                let _ = isolate.arr_push(iso, out, npair);
                let _ = isolate.release_arr(iso, npair);
            }
            isolate.obj_internal_set(iso, this_val, out);
            let _ = isolate.release_arr(iso, out);
        }
        usp_sync_url(iso, this_val);
        return value.js_undef()
    }
    if id == native_ids.N_USP_DELETE {
        let p = usp_pairs(iso, this_val); let k = to_str_val(iso, arg_at(iso, args, 0));
        if p != 0 {
            let out = isolate.alloc_arr(iso, 8); let n = isolate.arr_len(iso, p);
            for i in 0..n { let pair = isolate.arr_get(iso, p, i); if !ops.strict_eq(iso, isolate.arr_get(iso, pair, 0), k) { let _ = isolate.arr_push(iso, out, pair); } }
            isolate.obj_internal_set(iso, this_val, out); let _ = isolate.release_arr(iso, out);
        }
        usp_sync_url(iso, this_val);
        return value.js_undef()
    }
    if id == native_ids.N_USP_GET || id == native_ids.N_USP_HAS {
        let p = usp_pairs(iso, this_val); let k = to_str_val(iso, arg_at(iso, args, 0));
        if p != 0 { let n = isolate.arr_len(iso, p); for i in 0..n { let pair = isolate.arr_get(iso, p, i); if ops.strict_eq(iso, isolate.arr_get(iso, pair, 0), k) { if id == native_ids.N_USP_HAS { return value.js_bool(true) } return isolate.arr_get(iso, pair, 1); } } }
        if id == native_ids.N_USP_HAS { return value.js_bool(false) }
        return value.js_null()
    }
    if id == native_ids.N_USP_GET_ALL {
        let p = usp_pairs(iso, this_val); let k = to_str_val(iso, arg_at(iso, args, 0));
        let out = isolate.alloc_arr(iso, 8);
        if p != 0 { let n = isolate.arr_len(iso, p); for i in 0..n { let pair = isolate.arr_get(iso, p, i); if ops.strict_eq(iso, isolate.arr_get(iso, pair, 0), k) { let _ = isolate.arr_push(iso, out, isolate.arr_get(iso, pair, 1)); } } }
        return out
    }
    if id == native_ids.N_USP_SORT {
        let p = usp_pairs(iso, this_val);
        if p != 0 {
            let n = isolate.arr_len(iso, p);
            let i = 1;
            while i < n {
                let keyp = isolate.arr_get(iso, p, i);
                isolate.retain_val(iso, keyp);
                let kk = isolate.arr_get(iso, keyp, 0);
                let j = i - 1;
                while j >= 0 {
                    let pj = isolate.arr_get(iso, p, j);
                    if str_cmp_u16(iso, isolate.arr_get(iso, pj, 0), kk) <= 0 { break }
                    let _ = isolate.arr_set(iso, p, j + 1, pj);
                    j--;
                }
                let _ = isolate.arr_set(iso, p, j + 1, keyp);
                isolate.release_val(iso, keyp);
                i++;
            }
        }
        usp_sync_url(iso, this_val);
        return value.js_undef()
    }
    if id == native_ids.N_USP_TO_STRING { return usp_to_string_impl(iso, this_val) }
    if id == native_ids.N_USP_KEYS || id == native_ids.N_USP_VALUES || id == native_ids.N_USP_ENTRIES {
        let p = usp_pairs(iso, this_val); let out = isolate.alloc_arr(iso, 8); let n = p != 0 ? isolate.arr_len(iso, p) : 0;
        for i in 0..n {
            let pair = isolate.arr_get(iso, p, i);
            if id == native_ids.N_USP_KEYS { let _ = isolate.arr_push(iso, out, isolate.arr_get(iso, pair, 0)); }
            else if id == native_ids.N_USP_VALUES { let _ = isolate.arr_push(iso, out, isolate.arr_get(iso, pair, 1)); }
            else { let _ = isolate.arr_push(iso, out, pair); }
        }
        return make_iter_object(iso, out, 0)
    }
    if id == native_ids.N_ABORT_SIGNAL_ADD { return abort_signal_add_impl(iso, this_val, args) }
    if id == native_ids.N_ABORT_SIGNAL_REMOVE { return abort_signal_remove_impl(iso, this_val, args) }
    if id == native_ids.N_CRYPTO_RANDOM { return crypto_fill(iso, arg_at(iso, args, 0)) }
    if id == native_ids.N_CRYPTO_RANDOM_UUID { return crypto_random_uuid_impl(iso) }
    if id == native_ids.N_SIGNAL_ABORT_STATIC {
        let sig = abort_signal_new(iso);
        let reason = arg_at(iso, args, 0);
        if value.js_is_undef(reason) { reason = isolate.alloc_error_cstr(iso, 0, "This operation was aborted"); }
        let _ = isolate.obj_set_prop(iso, sig, isolate.intern_atom_str(iso, "aborted"), value.js_bool(true));
        let _ = isolate.obj_set_prop(iso, sig, isolate.intern_atom_str(iso, "reason"), reason);
        return sig
    }
    if id == native_ids.N_URL_CAN_PARSE {
        let o = url_try_parse_value(iso, args);
        if o != 0 { isolate.release_val(iso, o); return value.js_bool(true) }
        return value.js_bool(false)
    }
    if id == native_ids.N_URL_PARSE {
        let o = url_try_parse_value(iso, args);
        if o != 0 { return o }
        return value.js_null()
    }
    if id == native_ids.N_USP_SIZE_GET {
        let p = usp_pairs(iso, this_val);
        return value.js_from_int(p == 0 ? 0 : isolate.arr_len(iso, p))
    }
    if id == native_ids.N_SIGNAL_THROW_IF_ABORTED {
        let ab = isolate.obj_get_prop(iso, this_val, isolate.intern_atom_str(iso, "aborted"));
        if ops.to_boolean(iso, ab) { let r = isolate.obj_get_prop(iso, this_val, isolate.intern_atom_str(iso, "reason")); iso.pending_exc = r; iso.has_exc = true; }
        return value.js_undef()
    }
    if id == native_ids.N_FETCH {
        return fetch_impl(iso, args)
    }
    if id == native_ids.N_FS_READ_FILE_SYNC { return fs_read_impl(iso, args, false) }
    if id == native_ids.N_FS_WRITE_FILE_SYNC { return fs_write_impl(iso, args, false) }
    if id == native_ids.N_FS_EXISTS_SYNC { return fs_exists_impl(iso, args) }
    if id == native_ids.N_FS_READ_FILE { return fs_read_impl(iso, args, true) }
    if id == native_ids.N_FS_WRITE_FILE { return fs_write_impl(iso, args, true) }
    if id == native_ids.N_FS_STAT_SYNC { return fs_stat_impl(iso, args, false) }
    if id == native_ids.N_FS_LSTAT_SYNC { return fs_lstat_impl(iso, args, false) }
    if id == native_ids.N_FS_READ_DIR_SYNC { return fs_readdir_impl(iso, args, false) }
    if id == native_ids.N_FS_STAT { return fs_stat_impl(iso, args, true) }
    if id == native_ids.N_FS_LSTAT { return fs_lstat_impl(iso, args, true) }
    if id == native_ids.N_FS_READ_DIR { return fs_readdir_impl(iso, args, true) }
    if id == native_ids.N_FS_STAT_IS_FILE || id == native_ids.N_FS_STAT_IS_DIR || id == native_ids.N_FS_STAT_IS_LINK {
        let mv = isolate.obj_get_prop(iso, this_val, isolate.intern_atom_str(iso, "mode"));
        if !value.js_is_int(mv) { return value.js_bool(false) }
        let bits = value.js_as_int(mv) & 61440;
        if id == native_ids.N_FS_STAT_IS_FILE { return value.js_bool(bits == 32768) }
        if id == native_ids.N_FS_STAT_IS_DIR { return value.js_bool(bits == 16384) }
        return value.js_bool(bits == 40960)
    }
    if id == native_ids.N_RESPONSE_TEXT { return hf_response_text(iso, this_val) }
    if id == native_ids.N_RESPONSE_JSON { return hf_response_json(iso, this_val) }
    if id == native_ids.N_RESPONSE_ARRAYBUFFER { return hf_response_arraybuffer(iso, this_val) }
    if id == native_ids.N_HEADERS_GET { return hf_headers_get(iso, this_val, args) }
    if id == native_ids.N_HEADERS_APPEND { return headers_append_impl(iso, this_val, arg_at(iso, args, 0), arg_at(iso, args, 1)) }
    if id == native_ids.N_HEADERS_SET { return headers_set_impl(iso, this_val, arg_at(iso, args, 0), arg_at(iso, args, 1)) }
    if id == native_ids.N_HEADERS_DELETE { return headers_delete_impl(iso, this_val, arg_at(iso, args, 0)) }
    if id == native_ids.N_HEADERS_HAS { return headers_has_impl(iso, this_val, arg_at(iso, args, 0)) }
    if id == native_ids.N_HEADERS_GET_SET_COOKIE { return headers_get_set_cookie_impl(iso, this_val) }
    if id == native_ids.N_HEADERS_KEYS || id == native_ids.N_HEADERS_VALUES || id == native_ids.N_HEADERS_ENTRIES {
        let sp = headers_sorted_pairs(iso, this_val);
        if sp == 0 { raise_builtin(iso, 1, "Illegal invocation"); return value.js_undef() }
        let out = isolate.alloc_arr(iso, 8);
        let n = isolate.arr_len(iso, sp);
        for i in 0..n {
            let pair = isolate.arr_get(iso, sp, i);
            if id == native_ids.N_HEADERS_KEYS { let _ = isolate.arr_push(iso, out, isolate.arr_get(iso, pair, 0)); }
            else if id == native_ids.N_HEADERS_VALUES { let _ = isolate.arr_push(iso, out, isolate.arr_get(iso, pair, 1)); }
            else { let _ = isolate.arr_push(iso, out, pair); }
        }
        let _ = isolate.release_arr(iso, sp);
        return make_iter_object(iso, out, 0)
    }
    if id == native_ids.N_STREAM_GET_READER { return hf_stream_get_reader(iso, this_val) }
    if id == native_ids.N_READER_READ { return hf_reader_read(iso, this_val) }
    if id == native_ids.N_READER_RELEASE_LOCK { return hf_reader_release_lock(iso, this_val) }
    if id == native_ids.N_SET_TIMEOUT { return set_timeout_impl(iso, args, false) }
    if id == native_ids.N_SET_INTERVAL { return set_timeout_impl(iso, args, true) }
    if id == native_ids.N_CLEAR_TIMEOUT || id == native_ids.N_CLEAR_INTERVAL {
        let iv = arg_at(iso, args, 0);
        if !value.js_is_number(iv) { return value.js_undef() }
        return timer_clear_id(iso, value.js_as_int(iv))
    }
    if id == native_ids.N_STRUCTURED_CLONE { return structured_clone_top(iso, arg_at(iso, args, 0)) }
    if id >= native_ids.N_DATE_GET_FULLYEAR && id <= native_ids.N_DATE_GET_TZOFFSET {
        return date_get_field(iso, this_val, id - native_ids.N_DATE_GET_FULLYEAR)
    }
    if id == native_ids.N_DATE_SET_TIME { return date_set_time(iso, this_val, args) }
    if id >= native_ids.N_DATE_SET_FULLYEAR && id <= native_ids.N_DATE_SET_UTCMS {
        let w = id - native_ids.N_DATE_SET_FULLYEAR;
        if w >= 2 { w = w - 2; } else if w == 1 { w = 0; } // UTC fullYear maps to year; other UTC setters pair with local
        if id == native_ids.N_DATE_SET_UTCFULLYEAR { w = 0; }
        else if id == native_ids.N_DATE_SET_MONTH { w = 2; } else if id == native_ids.N_DATE_SET_UTCMONTH { w = 2; }
        else if id == native_ids.N_DATE_SET_DATE { w = 4; } else if id == native_ids.N_DATE_SET_UTCDATE { w = 4; }
        else if id == native_ids.N_DATE_SET_HOURS { w = 6; } else if id == native_ids.N_DATE_SET_UTCHOURS { w = 6; }
        else if id == native_ids.N_DATE_SET_MINUTES { w = 8; } else if id == native_ids.N_DATE_SET_UTCMINUTES { w = 8; }
        else if id == native_ids.N_DATE_SET_SECONDS { w = 10; } else if id == native_ids.N_DATE_SET_UTCSECONDS { w = 10; }
        else if id == native_ids.N_DATE_SET_MS { w = 12; } else if id == native_ids.N_DATE_SET_UTCMS { w = 12; }
        return date_set_field(iso, this_val, args, w)
    }
    if id == native_ids.N_DATE_TO_UTC_STRING { return date_to_utc_string(iso, this_val) }
    if id == native_ids.N_DATE_TO_DATE_STRING { return date_to_date_string(iso, this_val) }
    if id == native_ids.N_DATE_TO_TIME_STRING { return date_to_time_string(iso, this_val) }
    if id == native_ids.N_DATE_NOW { return date_now_native(iso, this_val, args) }
    if id == native_ids.N_DATE_PARSE { return date_parse_native(iso, this_val, args) }
    if id == native_ids.N_DATE_UTC { return date_utc_native(iso, this_val, args) }
    if id == native_ids.N_DATE_GET_TIME { return date_get_time_native(iso, this_val, args) }
    if id == native_ids.N_DATE_TO_STRING { return date_to_full_string(iso, this_val) }
    if id == native_ids.N_DATE_TO_ISO { return date_to_iso_native(iso, this_val, args) }
    if id == native_ids.N_RE_EXEC { return regexp_exec_native(iso, this_val, args) }
    if id == native_ids.N_RE_TEST { return regexp_test_native(iso, this_val, args) }
    if id == native_ids.N_RE_TO_STRING { return regexp_tostring_native(iso, this_val, args) }
    if id == native_ids.N_RE_SOURCE_GET { return regexp_source_get(iso, this_val, args) }
    if id == native_ids.N_RE_FLAGS_GET { return regexp_flags_get(iso, this_val, args) }
    if id == native_ids.N_RE_GLOBAL_GET { return regexp_global_get(iso, this_val, args) }
    if id == native_ids.N_RE_IGNORECASE_GET { return regexp_ignorecase_get(iso, this_val, args) }
    if id == native_ids.N_RE_MULTILINE_GET { return regexp_multiline_get(iso, this_val, args) }
    if id == native_ids.N_RE_DOTALL_GET { return regexp_dotall_get(iso, this_val, args) }
    if id == native_ids.N_RE_STICKY_GET { return regexp_sticky_get(iso, this_val, args) }
    if id == native_ids.N_RE_UNICODE_GET { return value.js_bool(false) }
    if id == native_ids.N_MAP_SET {
        let key = arg_at(iso, args, 0);
        if value.js_is_handle(this_val, value.TAG_OBJ) && isolate.obj_class(iso, this_val) == isolate.CLS_WEAKMAP && !weak_key_ok(key) {
            raise_builtin(iso, 1, "Invalid value used as weak map key"); return 0
        }
        return map_set_entry(iso, this_val, key, arg_at(iso, args, 1))
    }
    if id == native_ids.N_MAP_GET { return map_get_entry(iso, this_val, arg_at(iso, args, 0)) }
    if id == native_ids.N_MAP_HAS { return value.js_bool(map_has_entry(iso, this_val, arg_at(iso, args, 0))) }
    if id == native_ids.N_MAP_DELETE { return value.js_bool(map_delete_entry(iso, this_val, arg_at(iso, args, 0))) }
    if id == native_ids.N_MAP_CLEAR { return map_clear(iso, this_val) }
    if id == native_ids.N_MAP_SIZE_GET { return map_size_impl(iso, this_val, args) }
    if id == native_ids.N_MAP_KEYS { return make_iter_object(iso, map_snapshot(iso, this_val, 0), 0) }
    if id == native_ids.N_MAP_VALUES { return make_iter_object(iso, map_snapshot(iso, this_val, 1), 0) }
    if id == native_ids.N_MAP_ENTRIES { return make_iter_object(iso, map_snapshot(iso, this_val, 2), 0) }
    if id == native_ids.N_SET_ADD {
        let key = arg_at(iso, args, 0);
        if value.js_is_handle(this_val, value.TAG_OBJ) && isolate.obj_class(iso, this_val) == isolate.CLS_WEAKSET && !weak_key_ok(key) {
            raise_builtin(iso, 1, "Invalid value used in weak set"); return 0
        }
        return set_add_impl(iso, this_val, key)
    }
    if id == native_ids.N_SET_HAS { return set_has_impl(iso, this_val, arg_at(iso, args, 0)) }
    if id == native_ids.N_SET_DELETE { return set_delete_impl(iso, this_val, arg_at(iso, args, 0)) }
    if id == native_ids.N_SET_CLEAR { return map_clear(iso, this_val) }
    if id == native_ids.N_SET_SIZE_GET { return map_size_impl(iso, this_val, args) }
    if id == native_ids.N_SET_VALUES || id == native_ids.N_SET_KEYS { return make_iter_object(iso, set_snapshot(iso, this_val, 0), 0) }
    if id == native_ids.N_SET_ENTRIES { return make_iter_object(iso, set_snapshot(iso, this_val, 2), 0) }
    if id == native_ids.N_TYPED_LENGTH_GET { return typed_length_get(iso, this_val, args) }
    if id == native_ids.N_TYPED_BYTELENGTH_GET { return typed_bytelength_get(iso, this_val, args) }
    if id == native_ids.N_TYPED_BYTEOFFSET_GET { return typed_byteoffset_get(iso, this_val, args) }
    if id == native_ids.N_TYPED_BUFFER_GET { return typed_buffer_get(iso, this_val, args) }
    if id == native_ids.N_TYPED_SET { return typed_set_method(iso, this_val, args) }
    if id == native_ids.N_TYPED_SUBARRAY { return typed_subarray_method(iso, this_val, args) }
    if id == native_ids.N_TYPED_SLICE { return typed_slice_method(iso, this_val, args) }
    if id == native_ids.N_TYPED_FILL { return typed_fill_method(iso, this_val, args) }
    if id == native_ids.N_TYPED_VALUES { return typed_values_method(iso, this_val, args) }
    if id == native_ids.N_TYPED_ENTRIES { return typed_entries_method(iso, this_val, args) }
    if id == native_ids.N_AB_ISVIEW { let v = arg_at(iso, args, 0); let ok = false; if value.js_is_handle(v, value.TAG_OBJ) { let cls = isolate.obj_class(iso, v); ok = cls == isolate.CLS_TYPED_ARRAY || cls == isolate.CLS_DATAVIEW; } return value.js_bool(ok) }
    raise_builtin(iso, 1, "Built-in function not implemented");
    value.js_undef()
}
