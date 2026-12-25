// src/isolate.y — Zero-alloc mmap slab manager with PROT_NONE guard pages,
// call frame stack, function table, closures, environments,
// Shape/Hidden Classes, RC JS objects, and slab-backed RC strings.

import value;

export {
    PAGE_SIZE, SRC_CAP, TOK_CAP, TOK_STRIDE, BC_CAP,
    MAX_DEPTH, FRAME_REGS, FRAME_STRIDE, REG_BYTES, FRAME_META_STRIDE,
    FN_CAP, FN_STRIDE, CLO_CAP, CLO_STRIDE, ENV_CAP, ENV_STRIDE, ENV_SLOTS,
    SHAPE_CAP, SHAPE_STRIDE, SHAPE_MAX_PROPS, SHAPE_MAX_TRANS,
    OBJ_CAP, OBJ_STRIDE, OBJ_SLOTS,
    STR_CAP, STR_STRIDE, STR_MAX_BYTES, STR_IMMORTAL_RC, STR_DATA_CAP, STR_META_STRIDE,
    OBJ_META_STRIDE, PROP_CAP, PROP_STRIDE, SHAPE_META_STRIDE,
    ARR_CAP, ARR_STRIDE, ELEM_CAP,
    PROM_CAP, PROM_STRIDE, PROM_PENDING, PROM_FULFILLED, PROM_REJECTED,
    REACT_CAP, REACT_STRIDE, REACT_THEN, REACT_ASYNC_RESUME, REACT_FORWARD,
    MICRO_CAP, MICRO_STRIDE,
    ASYNC_CAP, ASYNC_STRIDE, GEN_CAP, GEN_STRIDE, SYM_CAP, SYM_STRIDE,
    EX_CAP, EX_STRIDE, INTR_CAP,
    FN_PROM_RESOLVE, FN_PROM_REJECT,
    ATOM_CAP, ATOM_LENGTH, ATOM_PUSH, ATOM_THEN, ATOM_CATCH, CONST_CAP,
    JIT_CAP,
    CAP_CAP, CAP_STRIDE, CAP_KIND_READ, CAP_KIND_WRITE, CAP_KIND_NET,
    FS_DENIED, FS_BADPATH, FS_TOOBIG, FS_MAX_BYTES,
    STATUS_OK, STATUS_TIMEOUT, STATUS_DIV_ZERO, STATUS_DEBUGGER,
    STATUS_SYNTAX_ERR, STATUS_OOM, STATUS_ERR, STATUS_STACK_OVERFLOW, STATUS_TYPE_ERR,
    STATUS_RANGE_ERR, STATUS_REF_ERR, STATUS_URI_ERR, STATUS_BAILOUT, STATUS_PAUSED,
    CLS_ORDINARY, CLS_ARRAY, CLS_FUNCTION, CLS_PROMISE, CLS_MAP, CLS_SET,
    CLS_REGEXP, CLS_DATE, CLS_ERROR, CLS_TYPED_ARRAY, CLS_PROXY, CLS_ARGUMENTS,
    CLS_GENERATOR, CLS_ARRAYBUFFER, CLS_DATAVIEW, CLS_WEAKMAP, CLS_WEAKSET,
    OBJ_FLAG_DICT, OBJ_FLAG_FROZEN, OBJ_FLAG_SEALED, OBJ_FLAG_NONEXT,
    CLO_FLAG_ARROW, CLO_FLAG_NATIVE, CLO_FLAG_CONSTRUCT, CLO_FLAG_ASYNC, CLO_FLAG_STRICT,
    CLO_FLAG_GENERATOR, CLO_FLAG_METHOD, CLO_FLAG_CLASS_CTOR, CLO_FLAG_BOUND,
    INTR_OBJ_PROTO, INTR_FUN_PROTO, INTR_ARR_PROTO, INTR_STR_PROTO,
    INTR_NUM_PROTO, INTR_BOOL_PROTO, INTR_SYM_PROTO, INTR_PROM_PROTO,
    INTR_ERR_PROTO, INTR_TYPE_ERR_PROTO, INTR_RANGE_ERR_PROTO, INTR_SYNTAX_ERR_PROTO,
    INTR_REF_ERR_PROTO, INTR_EVAL_ERR_PROTO, INTR_URI_ERR_PROTO,
    INTR_MAP_PROTO, INTR_SET_PROTO, INTR_WEAKMAP_PROTO, INTR_WEAKSET_PROTO,
    INTR_REGEXP_PROTO, INTR_DATE_PROTO, INTR_BIGINT_PROTO, INTR_TYPED_PROTO,
    INTR_AB_PROTO, INTR_DATAVIEW_PROTO, INTR_GEN_PROTO, INTR_ITER_PROTO,
    INTR_ASYNC_ITER_PROTO, INTR_ASYNC_FUN_PROTO, INTR_ASYNC_FUN_CTOR,
    INTR_ASYNC_GEN_FUN_PROTO, INTR_ASYNC_GEN_FUN_CTOR, INTR_ASYNC_GEN_PROTO,
    INTR_OBJ_CTOR, INTR_FUN_CTOR, INTR_ARR_CTOR,
    INTR_STR_CTOR, INTR_NUM_CTOR, INTR_BOOL_CTOR, INTR_SYM_CTOR,
    INTR_PROM_CTOR, INTR_ERR_CTOR, INTR_TYPE_ERR_CTOR, INTR_RANGE_ERR_CTOR,
    INTR_SYNTAX_ERR_CTOR, INTR_REF_ERR_CTOR, INTR_MAP_CTOR, INTR_SET_CTOR,
    INTR_REGEXP_CTOR, INTR_DATE_CTOR, INTR_BIGINT_CTOR, INTR_AB_CTOR,
    INTR_GLOBAL, INTR_JSON, INTR_MATH, INTR_CONSOLE, INTR_SYMBOL_ITERATOR,
    INTR_SYMBOL_ASYNC_ITERATOR, INTR_SYMBOL_TO_STRING_TAG, INTR_SYMBOL_HAS_INSTANCE,
    INTR_SYMBOL_TO_PRIMITIVE, INTR_SYMBOL_SPECIES, INTR_SYMBOL_IS_CONCAT_SPREADABLE,
    INTR_SYMBOL_UNSCOPABLES, INTR_SYMBOL_MATCH, INTR_SYMBOL_REPLACE,
    INTR_SYMBOL_SEARCH, INTR_SYMBOL_SPLIT, INTR_SYMBOL_MATCH_ALL,
    Isolate,
    create, destroy, reset_code, load_source_bytes,
    init_realm, intr_get, intr_set,
    rd8, wr8, rd32, wr32, rd64, wr64,
    alloc_obj, retain_obj, release_obj, obj_alive, get_obj_field, set_obj_field,
    obj_shape, obj_get_prop, obj_set_prop, obj_del_prop, obj_has_prop,
    obj_get_own_prop, obj_set_prop_attrs, obj_own_keys,
    obj_proto, obj_set_proto, obj_class, obj_meta_get, obj_meta_set, obj_flags, obj_or_flags,
    obj_get_own_raw, obj_get_own_attrs, obj_get_own_getter, obj_get_own_setter, obj_lookup, obj_internal_get, obj_internal_set, arr_expando, obj_find_accessor, obj_own_all_keys, closure_ensure_own_obj, bigint_view, bigint_alive,
    obj_set_own_raw, obj_set_prop_attrs, obj_set_prop_attrs_force, obj_has_own, obj_has_prop, obj_to_dict,
    obj_find_setter, obj_find_getter, obj_own_keys, obj_own_includable,
    key_from_string_handle, key_to_value, key_eq,
    shape_get_attrs, shape_find_slot, default_proto_for_class, primitive_proto,
    ATTR_WRITABLE, ATTR_ENUMERABLE, ATTR_CONFIGURABLE, ATTR_ACCESSOR, ATTR_DEFAULT,
    alloc_str_raw, alloc_str_from_slice, alloc_str_from_y, alloc_str_from_utf8, retain_str, release_str, str_alive,
    str_len, str_hash, str_eq, str_concat, str_to_y, str_u16_len,
    str_char_code_at, str_slice, str_data_addr, str_byte_len, str_data_ptr,
    alloc_arr, arr_alive, retain_arr, release_arr, arr_len, arr_get, arr_set, arr_push,
    arr_meta_obj, arr_length_writable, arr_set_length_writable, arr_elem_attrs_at, arr_elem_attrs_set,
    arr_set_len_checked, arr_delete_index,
    arguments_map_add, arguments_elem_delete,
    alloc_prom, prom_alive, retain_prom, release_prom, prom_state, prom_value,
    prom_expando, prom_proto, prom_set_proto, prom_set_ctor_box, prom_ctor_box,
    alloc_react, free_react, micro_enqueue, promise_settle, promise_then,
    alloc_async_frame, free_async_frame, promise_await,
    alloc_sym, sym_alive, sym_desc, retain_sym, release_sym,
    alloc_bool, alloc_num, alloc_str_from_utf8, alloc_error,
    intern_atom, intern_atom_str, atom_str, add_const, get_const,
    retain_val, release_val,
    alloc_env, alloc_closure, alloc_closure_flags, env_get, env_set, env_new_scope, env_parent,
    env_alive, retain_env, release_env, closure_alive, retain_closure, release_closure,
    closure_flags, closure_fn_id, closure_env, closure_obj, closure_proto,
    closure_set_flags, closure_set_proto, closure_set_arrow_this, closure_get_arrow_this,
    closure_home, closure_set_home, closure_parent, closure_set_parent, closure_fields, closure_set_fields,
    alloc_gen_frame, free_gen_frame, alloc_arr, debug_set_hook, debug_set_flags, arr_set_len, alloc_str_bytes,
    gc_sweep, gc_sweep_active,
    alloc_error, alloc_error_cstr, add_ex_entry, ex_entry_field, ex_reset, obj_instanceof,
    alloc_obj_class, alloc_obj_proto, alloc_sym, sym_alive, sym_desc, retain_sym, release_sym,
    cap_clear_requests, cap_add_request_arg, fs_read_file_str, fs_write_file_str, fs_exists_loose,
    fs_read_file_raw, fs_write_file_raw, fs_file_addr,
    fs_stat_path, fs_lstat_path, fs_stat_mode_get, fs_stat_size_get, fs_readdir_path, net_allowed,
    tls_ca_clear, tls_ca_set_arg, tls_ca_addr, tls_ca_len
};

const PAGE_SIZE         = 4096;
const SRC_CAP           = 524288;   // 256 KiB guest source buffer
const TOK_CAP           = 65536;    // 32K tokens * 32 B = 1 MiB
const TOK_STRIDE        = 32;
const BC_CAP            = 32768;    // 16K instructions * 8 B (+ srcmap)

const MAX_DEPTH         = 256;      // Hard recursion depth limit
const FRAME_REGS        = 64;       // 64 registers per call frame
const FRAME_STRIDE      = 512;      // 64 * 8 bytes per call frame
const REG_BYTES         = 131072;   // 256 frames * 512 B = 128 KiB
const FRAME_META_STRIDE = 80;       // per frame: ret_pc, ret_dst, fn_id, env, call_pc, argc, clo, this

const FN_CAP            = 8192;     // 1024 functions * 64 B = 64 KiB
const FN_STRIDE         = 64;
const CLO_CAP           = 32768;     // 8192 closures * 64 B = 512 KiB
const CLO_STRIDE        = 80;
const ENV_CAP           = 32768;     // 4096 lexical envs * 288 B = 1.125 MiB
const ENV_STRIDE        = 544;
const ENV_SLOTS         = 64;

// Shape / Hidden Class slab.
// Layout (128 bytes):
//   +0:  n_props (0..8)   +8: parent_shape   +16: last_key   +24: n_trans
//   +32..+63: keys[0..7]  +64..+95: trans_key[0..3]  +96..+127: trans_next[0..3]
// Attribute bits live in shape_meta_slab (16 B per shape): +0 packed attrs, +8 flags.
const SHAPE_CAP         = 8192;
const SHAPE_STRIDE      = 128;
const SHAPE_META_STRIDE = 16;
const SHAPE_MAX_PROPS   = 8;
const SHAPE_MAX_TRANS   = 4;

// RC JS Object slab.  Layout (96 bytes):
//   +0 rc  +8 gen  +16 free|shape_id  +24 flags  +32..+95 inline slots
// Object metadata lives in obj_meta_slab (32 B per object):
//   +0 proto JSValue, +8 class_id, +16 prop_ext_head, +24 internal
const OBJ_CAP           = 65536;
const OBJ_STRIDE        = 96;
const OBJ_META_STRIDE   = 32;
const OBJ_SLOTS         = 8;

// Out-of-line property entries (overflow, accessors, dictionary mode).
// Layout (48 bytes): +0 key, +8 value, +16 getter, +24 setter, +32 attrs, +40 next
const PROP_CAP          = 131072;
const PROP_STRIDE       = 48;

// Slab-backed RC String pool.  Inline <=64B strings keep raw UTF-8 inline:
//   +0 rc  +8 gen  +16 free|byte_len  +24 fnv1a hash  +32..+95 inline bytes
// Strings >64B use str_data_slab; metadata (32 B per string):
//   +0 data_off, +8 u16_len, +16 flags, +24 reserved
const STR_CAP           = 32768;
const STR_STRIDE        = 96;
const STR_MAX_BYTES     = 64;
const STR_IMMORTAL_RC   = 0x40000000;
const STR_DATA_CAP      = 4194304;
const STR_META_STRIDE   = 32;

const ARR_CAP           = 16384;
const ARR_STRIDE        = 48;
const ELEM_CAP          = 1048576;

const ATOM_CAP          = 8192;
const PROM_CAP          = 8192;
const PROM_STRIDE       = 80;
const PROM_PENDING      = 0;
const PROM_FULFILLED    = 1;
const PROM_REJECTED     = 2;

const REACT_CAP         = 16384;
const REACT_STRIDE      = 48;
const REACT_THEN        = 1;
const REACT_ASYNC_RESUME = 2;
const REACT_FORWARD     = 3;

const MICRO_CAP         = 16384;
const MICRO_STRIDE      = 32;

const ASYNC_CAP         = 512;
const ASYNC_STRIDE      = 640;
const GEN_CAP           = 1024;
const GEN_STRIDE        = 640;

const SYM_CAP           = 8192;
const SYM_STRIDE        = 32;

const EX_CAP            = 4096;
const EX_STRIDE         = 64;
const INTR_CAP          = 128;

const LOC_NOT_FOUND = -1000000000;
const FN_PROM_RESOLVE   = 10000;
const FN_PROM_REJECT    = 10001;

const ATOM_LENGTH       = 0;        // Pre-interned key_id 0 = "length"
const ATOM_PUSH         = 1;        // Pre-interned key_id 1 = "push"
const ATOM_THEN         = 2;        // Pre-interned key_id 2 = "then"
const ATOM_CATCH        = 3;        // Pre-interned key_id 3 = "catch"
const CONST_CAP         = 8192;

const JIT_CAP           = 131072;   // 128 KiB W^X code slab

const CAP_CAP           = 32;
const CAP_STRIDE        = 4128;     // kind, fd, len, port, 4096-byte path
const CAP_KIND_READ     = 1;
const CAP_KIND_WRITE    = 2;
const CAP_KIND_NET      = 3;
const CAP_DATA_CAP      = 131072;
const CAP_MAX_PATH      = 4095;
const FS_DENIED         = -1000001;
const FS_BADPATH        = -1000002;
const FS_TOOBIG         = -1000003;
const FS_MAX_BYTES      = 262144;

let CAP_REQ_KIND: [long; 32] = [0; 32];
let CAP_REQ_OFF: [long; 32] = [0; 32];
let CAP_REQ_LEN: [long; 32] = [0; 32];
let CAP_REQ_PORT: [long; 32] = [0; 32];
let CAP_REQ_DATA: [byte; 131072] = [0; 131072];
let CAP_REQ_N = 0;
let CAP_HOW: [long; 3] = [0; 3];

// Status codes
const STATUS_OK             = 0;
const STATUS_TIMEOUT        = 1;
const STATUS_DIV_ZERO       = 2;
const STATUS_DEBUGGER       = 3;
const STATUS_SYNTAX_ERR     = 4;
const STATUS_OOM            = 5;
const STATUS_ERR            = 6;
const STATUS_STACK_OVERFLOW = 7;
const STATUS_TYPE_ERR       = 8;
const STATUS_RANGE_ERR      = 9;
const STATUS_REF_ERR        = 10;
const STATUS_URI_ERR        = 11;
const STATUS_BAILOUT        = 12;
const STATUS_PAUSED         = 13;

// Object class ids
const CLS_ORDINARY      = 0;
const CLS_ARRAY         = 1;
const CLS_FUNCTION      = 2;
const CLS_PROMISE       = 3;
const CLS_MAP           = 4;
const CLS_SET           = 5;
const CLS_REGEXP        = 6;
const CLS_DATE          = 7;
const CLS_ERROR         = 8;
const CLS_TYPED_ARRAY   = 9;
const CLS_PROXY         = 10;
const CLS_ARGUMENTS     = 11;
const CLS_GENERATOR     = 12;
const CLS_ARRAYBUFFER   = 13;
const CLS_DATAVIEW      = 14;
const CLS_WEAKMAP       = 15;
const CLS_WEAKSET       = 16;

const ATTR_WRITABLE     = 1;
const ATTR_ENUMERABLE   = 2;
const ATTR_CONFIGURABLE = 4;
const ATTR_ACCESSOR     = 8;
const ATTR_DEFAULT      = 7;

const OBJ_FLAG_DICT     = 4;
const OBJ_FLAG_FROZEN   = 8;
const OBJ_FLAG_SEALED   = 16;
const OBJ_FLAG_NONEXT   = 32;

// Closure flags
const CLO_FLAG_ARROW     = 1;
const CLO_FLAG_NATIVE    = 2;
const CLO_FLAG_CONSTRUCT = 4;
const CLO_FLAG_ASYNC     = 8;
const CLO_FLAG_GENERATOR = 16;
const CLO_FLAG_STRICT = 256;
const CLO_FLAG_METHOD    = 32;
const CLO_FLAG_CLASS_CTOR = 64;
const CLO_FLAG_BOUND     = 128;

// Intrinsic realm slots
const INTR_OBJ_PROTO          = 0;
const INTR_FUN_PROTO          = 1;
const INTR_ARR_PROTO          = 2;
const INTR_STR_PROTO          = 3;
const INTR_NUM_PROTO          = 4;
const INTR_BOOL_PROTO         = 5;
const INTR_SYM_PROTO          = 6;
const INTR_PROM_PROTO         = 7;
const INTR_ERR_PROTO          = 8;
const INTR_TYPE_ERR_PROTO     = 9;
const INTR_RANGE_ERR_PROTO    = 10;
const INTR_SYNTAX_ERR_PROTO   = 11;
const INTR_REF_ERR_PROTO      = 12;
const INTR_EVAL_ERR_PROTO     = 13;
const INTR_URI_ERR_PROTO      = 14;
const INTR_MAP_PROTO          = 15;
const INTR_SET_PROTO          = 16;
const INTR_WEAKMAP_PROTO      = 17;
const INTR_WEAKSET_PROTO      = 18;
const INTR_REGEXP_PROTO       = 19;
const INTR_DATE_PROTO         = 20;
const INTR_BIGINT_PROTO       = 21;
const INTR_TYPED_PROTO        = 22;
const INTR_AB_PROTO           = 23;
const INTR_DATAVIEW_PROTO     = 24;
const INTR_GEN_PROTO          = 25;
const INTR_ITER_PROTO         = 26;
const INTR_ASYNC_ITER_PROTO   = 27;
const INTR_ASYNC_FUN_PROTO    = 28;
const INTR_ASYNC_FUN_CTOR     = 29;
const INTR_ASYNC_GEN_FUN_PROTO = 30;
const INTR_ASYNC_GEN_FUN_CTOR = 31;
const INTR_ASYNC_GEN_PROTO    = 51;
const INTR_OBJ_CTOR           = 32;
const INTR_FUN_CTOR           = 33;
const INTR_ARR_CTOR           = 34;
const INTR_STR_CTOR           = 35;
const INTR_NUM_CTOR           = 36;
const INTR_BOOL_CTOR          = 37;
const INTR_SYM_CTOR           = 38;
const INTR_PROM_CTOR          = 39;
const INTR_ERR_CTOR           = 40;
const INTR_TYPE_ERR_CTOR      = 41;
const INTR_RANGE_ERR_CTOR     = 42;
const INTR_SYNTAX_ERR_CTOR    = 43;
const INTR_REF_ERR_CTOR       = 44;
const INTR_MAP_CTOR           = 45;
const INTR_SET_CTOR           = 46;
const INTR_REGEXP_CTOR        = 47;
const INTR_DATE_CTOR          = 48;
const INTR_BIGINT_CTOR        = 49;
const INTR_AB_CTOR            = 50;
const INTR_GLOBAL             = 64;
const INTR_JSON               = 65;
const INTR_MATH               = 66;
const INTR_CONSOLE            = 67;
const INTR_SYMBOL_ITERATOR    = 80;
const INTR_SYMBOL_ASYNC_ITERATOR = 81;
const INTR_SYMBOL_TO_STRING_TAG = 82;
const INTR_SYMBOL_HAS_INSTANCE = 83;
const INTR_SYMBOL_TO_PRIMITIVE = 84;
const INTR_SYMBOL_SPECIES    = 85;
const INTR_SYMBOL_IS_CONCAT_SPREADABLE = 86;
const INTR_SYMBOL_UNSCOPABLES = 87;
const INTR_SYMBOL_MATCH      = 88;
const INTR_SYMBOL_REPLACE    = 89;
const INTR_SYMBOL_SEARCH     = 90;
const INTR_SYMBOL_SPLIT      = 91;
const INTR_SYMBOL_MATCH_ALL  = 92;

const PROT_NONE    = 0;
const PROT_RW      = 3;
const PROT_RX      = 5;
const MAP_ANON     = 0x22;
const SYS_MPROTECT = 10;
const SYS_MUNMAP   = 11;

type Isolate = {
    valid: bool,
    src_map: long, src_base: long, src_len: long,
    tok_map: long, tok_base: long, tok_len: long,
    bc_map: long, bc_base: long, srcmap_base: long, bc_len: long,
    reg_map: long, reg_base: long,
    frame_map: long, frame_base: long,
    fn_map: long, fn_base: long, fn_len: long,
    clo_map: long, clo_base: long, clo_free_head: long, clo_live: long,
    env_map: long, env_base: long, env_free_head: long, env_live: long,
    shape_map: long, shape_base: long, shape_len: long,
    obj_map: long, obj_base: long, obj_free_head: long, obj_live: long,
    str_map: long, str_base: long, str_free_head: long, str_live: long,
    arr_map: long, arr_base: long, arr_free_head: long, arr_live: long,
    elem_map: long, elem_base: long, elem_len: long, elem_free_head: long,
    prom_map: long, prom_base: long, prom_free_head: long, prom_live: long,
    react_map: long, react_base: long, react_free_head: long,
    micro_map: long, micro_base: long, micro_head: long, micro_tail: long, micro_count: long,
    async_map: long, async_base: long, async_free_head: long, async_live: long,
    gen_map: long, gen_base: long, gen_free_head: long, gen_live: long,
    meta_map: long, atom_base: long, atom_len: long, const_base: long, const_len: long,
    str_data_map: long, str_data_base: long, str_data_len: long, str_data_free: long,
    str_meta_map: long, str_meta_base: long,
    obj_meta_map: long, obj_meta_base: long,
    prop_map: long, prop_base: long, prop_free_head: long,
    shape_meta_map: long, shape_meta_base: long,
    sym_map: long, sym_base: long, sym_free_head: long, sym_live: long,
    ex_map: long, ex_base: long, ex_len: long,
    intr_map: long, intr_base: long, realm_ready: bool,
    jit_map: long, jit_base: long, jit_len: long, jit_exec: bool, jit_fallback: bool,
    cap_map: long, cap_base: long, cap_len: long,
    jit_native_hits: long, jit_bailouts: long,

    fuel_limit: long,
    max_depth: long,
    last_status: long,
    last_pc: long,
    last_line: long,
    last_col: long,
    pending_exc: long,
    has_exc: bool,
    debug_hook: long,
    debug_flags: long
};

def rd8(addr: long) noalloc -> long { let p: *byte = ptr_from(addr); *p as long }
def wr8(addr: long, v: long) noalloc -> void { let p: *byte = ptr_from(addr); *p = (v & 255) as byte; }
def rd32(addr: long) noalloc -> long { let p: *u32 = ptr_from(addr); *p as long }
def wr32(addr: long, v: long) noalloc -> void { let p: *u32 = ptr_from(addr); *p = (v & 0xffffffff) as u32; }
def rd64(addr: long) noalloc -> long { let p: *long = ptr_from(addr); *p }
def wr64(addr: long, v: long) noalloc -> void { let p: *long = ptr_from(addr); *p = v; }

def map_guarded(usable_bytes: long) noalloc -> long {
    let aligned = (usable_bytes + PAGE_SIZE - 1) & -PAGE_SIZE;
    let total = aligned + PAGE_SIZE * 2;
    let base = os_call("y_os_map", 0, total, PROT_NONE, MAP_ANON, -1, 0);
    if base < 0 && base > -4096 { return 0 }
    if syscall(SYS_MPROTECT, base + PAGE_SIZE, aligned, PROT_RW) != 0 {
        syscall(SYS_MUNMAP, base, total);
        return 0
    }
    base
}

def unmap_guarded(base: long, usable_bytes: long) noalloc -> void {
    if base != 0 {
        let aligned = (usable_bytes + PAGE_SIZE - 1) & -PAGE_SIZE;
        syscall(SYS_MUNMAP, base, aligned + PAGE_SIZE * 2);
    }
}

def init_shapes(shape_base: long) noalloc -> void {
    // Shape 0 = empty object {}
    wr64(shape_base + 0, 0);
    wr64(shape_base + 8, -1);
    wr64(shape_base + 16, -1);
    wr64(shape_base + 24, 0);
    for i in 0..SHAPE_MAX_PROPS { wr32(shape_base + 32 + i * 4, 0); }
    for t in 0..SHAPE_MAX_TRANS {
        wr64(shape_base + 64 + t * 8, -1);
        wr64(shape_base + 96 + t * 8, -1);
    }
}

def init_obj_pool(obj_base: long) noalloc -> void {
    for i in 0..OBJ_CAP {
        let p = obj_base + i * OBJ_STRIDE;
        wr64(p + 0, 0);
        wr64(p + 8, 1);
        wr64(p + 16, i + 1 < OBJ_CAP ? i + 1 : -1);
        wr64(p + 24, 0);
        for s in 0..OBJ_SLOTS { wr64(p + 32 + s * 8, 0); }
    }
}

def init_str_pool(str_base: long) noalloc -> void {
    for i in 0..STR_CAP {
        let p = str_base + i * STR_STRIDE;
        wr64(p + 0, 0);
        wr64(p + 8, 1);
        wr64(p + 16, i + 1 < STR_CAP ? i + 1 : -1);
        wr64(p + 24, 0);
    }
}

def init_arr_pool(arr_base: long) noalloc -> void {
    for i in 0..ARR_CAP {
        let p = arr_base + i * ARR_STRIDE;
        wr64(p + 0, 0);
        wr64(p + 8, 1);
        wr64(p + 16, i + 1 < ARR_CAP ? i + 1 : -1);
        wr64(p + 24, 0);
        wr64(p + 32, 0);
        wr64(p + 40, 0);
    }
}


def init_prom_pool(prom_base: long) noalloc -> void {
    for i in 0..PROM_CAP {
        let p = prom_base + i * PROM_STRIDE;
        wr64(p + 0, 0);
        wr64(p + 8, 1);
        wr64(p + 16, i + 1 < PROM_CAP ? i + 1 : -1);
        wr64(p + 24, 0);
        wr64(p + 32, -1);
        wr64(p + 40, -1);
        wr64(p + 48, 0);
        wr64(p + 56, 0);
        wr64(p + 64, 0);
        wr64(p + 72, 0);
    }
}

def init_react_pool(react_base: long) noalloc -> void {
    for i in 0..REACT_CAP {
        let p = react_base + i * REACT_STRIDE;
        wr64(p + 0, 0);
        wr64(p + 8, i + 1 < REACT_CAP ? i + 1 : -1);
        wr64(p + 16, 0);
        wr64(p + 24, 0);
        wr64(p + 32, 0);
        wr64(p + 40, 0);
    }
}

def init_async_pool(async_base: long) noalloc -> void {
    for i in 0..ASYNC_CAP {
        let p = async_base + i * ASYNC_STRIDE;
        wr64(p + 0, 0);
        wr64(p + 8, i + 1 < ASYNC_CAP ? i + 1 : -1);
        wr64(p + 16, 0);
        wr64(p + 24, 0);
        wr64(p + 32, 0);
        wr64(p + 40, 0);
        wr64(p + 48, 0);
        wr64(p + 56, 0);
    }
}

def init_clo_pool(clo_base: long) noalloc -> void {
    for i in 0..CLO_CAP {
        let p = clo_base + i * CLO_STRIDE;
        wr64(p + 0, 0);
        wr64(p + 8, 1);
        wr64(p + 16, i + 1 < CLO_CAP ? i + 1 : -1);
        wr64(p + 24, 0);
    }
}

def init_env_pool(env_base: long) noalloc -> void {
    for i in 0..ENV_CAP {
        let p = env_base + i * ENV_STRIDE;
        wr64(p + 0, 0);
        wr64(p + 8, 1);
        wr64(p + 16, i + 1 < ENV_CAP ? i + 1 : -1);
        wr64(p + 24, 0);
        for s in 0..ENV_SLOTS { wr64(p + 32 + s * 8, 0); }
    }
}
def init_str_meta_pool(base: long) noalloc -> void {
    for i in 0..STR_CAP {
        let p = base + i * STR_META_STRIDE;
        wr64(p + 0, -1);
        wr64(p + 8, 0);
        wr64(p + 16, 0);
        wr64(p + 24, 0);
    }
}

def init_obj_meta_pool(base: long) noalloc -> void {
    for i in 0..OBJ_CAP {
        let p = base + i * OBJ_META_STRIDE;
        wr64(p + 0, 0);
        wr64(p + 8, 0);
        wr64(p + 16, -1);
        wr64(p + 24, -1);
    }
}

def init_prop_pool(base: long) noalloc -> void {
    for i in 0..PROP_CAP {
        let p = base + i * PROP_STRIDE;
        wr64(p + 0, 0);
        wr64(p + 8, 0);
        wr64(p + 16, 0);
        wr64(p + 24, 0);
        wr64(p + 32, 0);
        wr64(p + 40, i + 1 < PROP_CAP ? i + 1 : -1);
    }
}

def init_shape_meta_pool(base: long) noalloc -> void {
    for i in 0..SHAPE_CAP {
        let p = base + i * SHAPE_META_STRIDE;
        wr64(p + 0, 0);
        wr64(p + 8, 0);
    }
}

def init_sym_pool(base: long) noalloc -> void {
    for i in 0..SYM_CAP {
        let p = base + i * SYM_STRIDE;
        wr64(p + 0, 0);
        wr64(p + 8, 1);
        wr64(p + 16, i + 1 < SYM_CAP ? i + 1 : -1);
        wr64(p + 24, 0);
    }
}

def init_intr_pool(base: long) noalloc -> void {
    for i in 0..INTR_CAP { wr64(base + i * 8, 0); }
}

def init_gen_pool(base: long) noalloc -> void {
    for i in 0..GEN_CAP {
        let p = base + i * GEN_STRIDE;
        for o in 0..80 { wr64(p + o * 8, 0); }
        wr64(p + 8, i + 1 < GEN_CAP ? i + 1 : -1);
    }
}

def alloc_gen_frame(iso: Isolate) noalloc -> long {
    let idx = iso.gen_free_head;
    if idx < 0 { iso.last_status = STATUS_OOM; return -1 }
    let p = iso.gen_base + idx * GEN_STRIDE;
    iso.gen_free_head = rd64(p + 8);
    wr64(p + 0, 1);
    wr64(p + 8, -1);
    for o in 2..80 { wr64(p + o * 8, 0); }
    iso.gen_live++;
    idx
}

def free_gen_frame(iso: Isolate, idx: long) noalloc -> void {
    if idx < 0 || idx >= GEN_CAP { return; }
    let p = iso.gen_base + idx * GEN_STRIDE;
    wr64(p + 0, 0);
    wr64(p + 8, iso.gen_free_head);
    iso.gen_free_head = idx;
    if iso.gen_live > 0 { iso.gen_live--; }
}


// --- Slab-Backed RC Strings (noalloc) ---
// Inline strings (<=64 bytes) keep UTF-8 bytes inline at +32. Longer strings
// allocate a block from str_data_slab. Metadata per string records UTF-16 length.

def fnv1a(addr: long, n: long) noalloc -> long {
    let h = 2166136261;
    for i in 0..n {
        h = ((h ^ rd8(addr + i)) * 16777619) & 0xffffffff;
    }
    h
}

def utf8_u16_len(addr: long, n: long) noalloc -> long {
    let i = 0;
    let count = 0;
    while i < n {
        let b = rd8(addr + i);
        if b < 0x80 {
            count++;
            i++;
        } else if b < 0xe0 {
            count++;
            i += 2;
        } else if b < 0xf0 {
            count++;
            i += 3;
        } else {
            count += 2;
            i += 4;
        }
    }
    count
}

def str_meta_ptr(iso: Isolate, idx: long) noalloc -> long {
    iso.str_meta_base + idx * STR_META_STRIDE
}

def str_data_ptr(iso: Isolate, h: long) noalloc -> long {
    let idx = value.js_handle_idx(h);
    let mp = iso.str_meta_base + idx * STR_META_STRIDE;
    let flags = rd64(mp + 16);
    if (flags & 2) != 0 {
        return iso.str_data_base + rd64(mp + 0)
    }
    iso.str_base + idx * STR_STRIDE + 32
}

def str_data_addr(iso: Isolate, h: long) noalloc -> long {
    if !str_alive(iso, h) { return 0 }
    str_data_ptr(iso, h)
}

def str_byte_len(iso: Isolate, h: long) noalloc -> long {
    if !str_alive(iso, h) { return -1 }
    rd64(iso.str_base + value.js_handle_idx(h) * STR_STRIDE + 16)
}

def str_u16_len(iso: Isolate, h: long) noalloc -> long {
    if !str_alive(iso, h) { return -1 }
    rd64(str_meta_ptr(iso, value.js_handle_idx(h)) + 8)
}

def str_data_alloc(iso: Isolate, need: long) noalloc -> long {
    let aligned = (need + 16 + 7) & -8;
    if aligned < 16 { aligned = 16; }
    // First-fit free list scan (blocks store size at +0, next at +8)
    let prev = -1;
    let cur = iso.str_data_free;
    while cur >= 0 {
        let sz = rd64(iso.str_data_base + cur);
        if sz >= aligned {
            let nxt = rd64(iso.str_data_base + cur + 8);
            if prev < 0 { iso.str_data_free = nxt; }
            else {
                rd64(iso.str_data_base + prev);
                wr64(iso.str_data_base + prev + 8, nxt);
            }
            wr64(iso.str_data_base + cur, aligned);
            return cur + 16
        }
        prev = cur;
        cur = rd64(iso.str_data_base + cur + 8);
    }
    if iso.str_data_len + aligned > STR_DATA_CAP {
        iso.last_status = STATUS_OOM;
        return -1
    }
    let off = iso.str_data_len;
    iso.str_data_len += aligned;
    wr64(iso.str_data_base + off, aligned);
    off + 16
}

def str_data_free_block(iso: Isolate, data_off: long) noalloc -> void {
    if data_off < 16 { return; }
    let block = data_off - 16;
    let sz = rd64(iso.str_data_base + block);
    wr64(iso.str_data_base + block + 8, iso.str_data_free);
    wr64(iso.str_data_base + block, sz);
    iso.str_data_free = block;
}

def alloc_str_bytes(iso: Isolate, src_addr: long, n: long, immortal: bool) noalloc -> long {
    if n < 0 { iso.last_status = STATUS_OOM; return 0 }
    let idx = iso.str_free_head;
    if idx < 0 { iso.last_status = STATUS_OOM; return 0 }
    let p = iso.str_base + idx * STR_STRIDE;
    let mp = str_meta_ptr(iso, idx);
    iso.str_free_head = rd64(p + 16);
    wr64(p + 0, immortal ? STR_IMMORTAL_RC : 1);
    wr64(p + 16, n);
    wr64(mp + 8, utf8_u16_len(src_addr, n));
    let inline = n <= STR_MAX_BYTES;
    let dst_addr = inline ? p + 32 : iso.str_data_base + str_data_alloc(iso, n);
    if !inline && (dst_addr - iso.str_data_base) < 0 {
        // allocation failed; restore free slot
        wr64(p + 0, 0);
        wr64(p + 16, iso.str_free_head);
        iso.str_free_head = idx;
        return 0
    }
    if inline {
        wr64(mp + 0, -1);
        wr64(mp + 16, 1);
    } else {
        wr64(mp + 0, dst_addr - iso.str_data_base);
        wr64(mp + 16, 2);
    }
    wr64(mp + 24, 0);
    for i in 0..n { wr8(dst_addr + i, rd8(src_addr + i)); }
    wr64(p + 24, fnv1a(dst_addr, n));
    let gen = rd64(p + 8);
    iso.str_live++;
    value.js_handle(value.TAG_STR, idx, gen)
}

def alloc_str_raw(iso: Isolate, src_addr: long, n: long, immortal: bool) noalloc -> long {
    alloc_str_bytes(iso, src_addr, n, immortal)
}

def alloc_str_from_slice(iso: Isolate, start: long, n: long, immortal: bool) noalloc -> long {
    alloc_str_bytes(iso, iso.src_base + start, n, immortal)
}

def alloc_str_from_y(iso: Isolate, s: str, immortal: bool) noalloc -> long {
    let n = len(s);
    if n > STR_DATA_CAP { iso.last_status = STATUS_OOM; return 0 }
    let idx = iso.str_free_head;
    if idx < 0 { iso.last_status = STATUS_OOM; return 0 }
    let p = iso.str_base + idx * STR_STRIDE;
    let mp = str_meta_ptr(iso, idx);
    iso.str_free_head = rd64(p + 16);
    wr64(p + 0, immortal ? STR_IMMORTAL_RC : 1);
    wr64(p + 16, n);
    let inline = n <= STR_MAX_BYTES;
    let dst_off = inline ? -1 : str_data_alloc(iso, n);
    if !inline && dst_off < 0 {
        wr64(p + 0, 0);
        wr64(p + 16, iso.str_free_head);
        iso.str_free_head = idx;
        return 0
    }
    let dst_addr = inline ? p + 32 : iso.str_data_base + dst_off;
    wr64(mp + 0, dst_off);
    wr64(mp + 16, inline ? 1 : 2);
    wr64(mp + 24, 0);
    for i in 0..n { wr8(dst_addr + i, s[i] as long); }
    wr64(mp + 8, utf8_u16_len(dst_addr, n));
    wr64(p + 24, fnv1a(dst_addr, n));
    let gen = rd64(p + 8);
    iso.str_live++;
    value.js_handle(value.TAG_STR, idx, gen)
}

def alloc_str_from_utf8(iso: Isolate, addr: long, n: long) noalloc -> long {
    alloc_str_bytes(iso, addr, n, false)
}

def str_alive(iso: Isolate, h: long) noalloc -> bool {
    if !value.js_is_handle(h, value.TAG_STR) { return false }
    let idx = value.js_handle_idx(h);
    let gen = value.js_handle_gen(h);
    if idx < 0 || idx >= STR_CAP { return false }
    let p = iso.str_base + idx * STR_STRIDE;
    rd64(p + 0) > 0 && rd64(p + 8) == gen
}

def str_len(iso: Isolate, h: long) noalloc -> long {
    if !str_alive(iso, h) { return -1 }
    rd64(str_meta_ptr(iso, value.js_handle_idx(h)) + 8)
}

def str_hash(iso: Isolate, h: long) noalloc -> long {
    if !str_alive(iso, h) { return 0 }
    rd64(iso.str_base + value.js_handle_idx(h) * STR_STRIDE + 24)
}

def retain_str(iso: Isolate, h: long) noalloc -> bool {
    if !str_alive(iso, h) { return false }
    let p = iso.str_base + value.js_handle_idx(h) * STR_STRIDE;
    let rc = rd64(p + 0);
    if rc < STR_IMMORTAL_RC { wr64(p + 0, rc + 1); }
    true
}

def release_str(iso: Isolate, h: long) noalloc -> bool {
    if !str_alive(iso, h) { return false }
    let idx = value.js_handle_idx(h);
    let p = iso.str_base + idx * STR_STRIDE;
    let rc = rd64(p + 0);
    if rc >= STR_IMMORTAL_RC { return true }
    rc--;
    wr64(p + 0, rc);
    if rc == 0 {
        let mp = str_meta_ptr(iso, idx);
        if (rd64(mp + 16) & 2) != 0 { str_data_free_block(iso, rd64(mp + 0)); }
        wr64(mp + 0, -1);
        wr64(mp + 8, 0);
        wr64(mp + 16, 0);
        wr64(mp + 24, 0);
        let next_gen = rd64(p + 8) + 1;
        if next_gen > 255 { next_gen = 1; }
        wr64(p + 8, next_gen);
        wr64(p + 16, iso.str_free_head);
        wr64(p + 24, 0);
        iso.str_free_head = idx;
        iso.str_live--;
    }
    true
}

def str_eq(iso: Isolate, a: long, b: long) noalloc -> bool {
    if a == b { return true }
    if !str_alive(iso, a) || !str_alive(iso, b) { return false }
    let pa = iso.str_base + value.js_handle_idx(a) * STR_STRIDE;
    let pb = iso.str_base + value.js_handle_idx(b) * STR_STRIDE;
    let la = rd64(pa + 16);
    if la != rd64(pb + 16) { return false }
    if rd64(pa + 24) != rd64(pb + 24) { return false }
    let da = str_data_ptr(iso, a);
    let db = str_data_ptr(iso, b);
    for i in 0..la {
        if rd8(da + i) != rd8(db + i) { return false }
    }
    true
}

def str_char_code_at(iso: Isolate, h: long, idx: long) noalloc -> long {
    if !str_alive(iso, h) { return -1 }
    let mp = str_meta_ptr(iso, value.js_handle_idx(h));
    let u16 = rd64(mp + 8);
    if idx < 0 || idx >= u16 { return -1 }
    let flags = rd64(mp + 16);
    let da = str_data_ptr(iso, h);
    let nb = rd64(iso.str_base + value.js_handle_idx(h) * STR_STRIDE + 16);
    // ASCII fast path: flags bit 4 set by allocator if all bytes < 0x80.
    if (flags & 4) != 0 { return rd8(da + idx) }
    let i = 0;
    let pos = 0;
    while i < nb {
        let b = rd8(da + i);
        if b < 0x80 {
            if pos == idx { return b }
            pos++; i++;
        } else if b < 0xe0 && i + 1 < nb {
            let cp = ((b & 0x1f) << 6) | (rd8(da + i + 1) & 0x3f);
            if pos == idx { return cp }
            pos++; i += 2;
        } else if b < 0xf0 && i + 2 < nb {
            let cp = ((b & 0x0f) << 12) | ((rd8(da + i + 1) & 0x3f) << 6) | (rd8(da + i + 2) & 0x3f);
            if pos == idx { return cp }
            pos++; i += 3;
        } else if i + 3 < nb {
            let cp = ((b & 0x07) << 18) | ((rd8(da + i + 1) & 0x3f) << 12) | ((rd8(da + i + 2) & 0x3f) << 6) | (rd8(da + i + 3) & 0x3f);
            let cp2 = cp - 0x10000;
            let hi = 0xd800 + (cp2 >> 10);
            let lo = 0xdc00 + (cp2 & 0x3ff);
            if pos == idx { return hi }
            if pos + 1 == idx { return lo }
            pos += 2; i += 4;
        } else { break; }
    }
    return -1
}

def str_concat(iso: Isolate, a: long, b: long) noalloc -> long {
    if !str_alive(iso, a) || !str_alive(iso, b) { return 0 }
    let pa = iso.str_base + value.js_handle_idx(a) * STR_STRIDE;
    let pb = iso.str_base + value.js_handle_idx(b) * STR_STRIDE;
    let la = rd64(pa + 16);
    let lb = rd64(pb + 16);
    let idx = iso.str_free_head;
    if idx < 0 { iso.last_status = STATUS_OOM; return 0 }
    let p = iso.str_base + idx * STR_STRIDE;
    let mp = str_meta_ptr(iso, idx);
    iso.str_free_head = rd64(p + 16);
    let n = la + lb;
    if n > STR_DATA_CAP {
        iso.str_free_head = idx;
        iso.last_status = STATUS_OOM;
        return 0
    }
    wr64(p + 0, 1);
    wr64(p + 16, n);
    let inline = n <= STR_MAX_BYTES;
    let dst_off = inline ? -1 : str_data_alloc(iso, n);
    if !inline && dst_off < 0 {
        wr64(p + 0, 0);
        wr64(p + 16, iso.str_free_head);
        iso.str_free_head = idx;
        return 0
    }
    let da = str_data_ptr(iso, a);
    let db = str_data_ptr(iso, b);
    let dst = inline ? p + 32 : iso.str_data_base + dst_off;
    for i in 0..la { wr8(dst + i, rd8(da + i)); }
    for j in 0..lb { wr8(dst + la + j, rd8(db + j)); }
    wr64(mp + 0, dst_off);
    wr64(mp + 8, rd64(str_meta_ptr(iso, value.js_handle_idx(a)) + 8) + rd64(str_meta_ptr(iso, value.js_handle_idx(b)) + 8));
    wr64(mp + 16, inline ? 1 : 2);
    if inline {
        // recompute ASCII flag / keep simple; charCodeAt decodes anyway
    }
    wr64(mp + 24, 0);
    wr64(p + 24, fnv1a(dst, n));
    let gen = rd64(p + 8);
    iso.str_live++;
    value.js_handle(value.TAG_STR, idx, gen)
}

// Helper for printing / CLI testing (allocates a Y str; call inside region if needed)
def str_to_y(iso: Isolate, h: long) -> str {
    if !str_alive(iso, h) { return "<invalid str>" }
    let p = iso.str_base + value.js_handle_idx(h) * STR_STRIDE;
    let n = rd64(p + 16);
    let da = str_data_ptr(iso, h);
    let bs: [byte] = [];
    for i in 0..n { bs.push(rd8(da + i) as byte); }
    from_bytes(bs)
}

// --- Interned Property Atoms & Constant Pool (noalloc) ---

def intern_atom(iso: Isolate, src_start: long, n: long) noalloc -> long {
    let h = fnv1a(iso.src_base + src_start, n);
    for id in 0..iso.atom_len {
        let sh = rd64(iso.atom_base + id * 8);
        let p = iso.str_base + value.js_handle_idx(sh) * STR_STRIDE;
        if rd64(p + 16) == n && rd64(p + 24) == h {
            let da = str_data_ptr(iso, sh);
            let eq = true;
            for i in 0..n {
                if rd8(da + i) != rd8(iso.src_base + src_start + i) { eq = false; break; }
            }
            if eq { return id }
        }
    }
    if iso.atom_len >= ATOM_CAP { iso.last_status = STATUS_OOM; return -1 }
    let sh = alloc_str_from_slice(iso, src_start, n, true);
    if sh == 0 { return -1 }
    let id = iso.atom_len;
    wr64(iso.atom_base + id * 8, sh);
    iso.atom_len++;
    id
}

def intern_atom_str(iso: Isolate, s: str) noalloc -> long {
    let n = len(s);
    for id in 0..iso.atom_len {
        let sh = rd64(iso.atom_base + id * 8);
        let p = iso.str_base + value.js_handle_idx(sh) * STR_STRIDE;
        if rd64(p + 16) == n {
            let da = str_data_ptr(iso, sh);
            let eq = true;
            for i in 0..n {
                if rd8(da + i) != (s[i] as long) { eq = false; break; }
            }
            if eq { return id }
        }
    }
    if iso.atom_len >= ATOM_CAP { iso.last_status = STATUS_OOM; return -1 }
    let sh = alloc_str_from_y(iso, s, true);
    if sh == 0 { return -1 }
    let id = iso.atom_len;
    wr64(iso.atom_base + id * 8, sh);
    iso.atom_len++;
    id
}

def atom_str(iso: Isolate, id: long) noalloc -> long {
    if id < 0 || id >= iso.atom_len { return 0 }
    rd64(iso.atom_base + id * 8)
}

def add_const(iso: Isolate, v: long) noalloc -> long {
    if iso.const_len >= CONST_CAP { iso.last_status = STATUS_OOM; return -1 }
    let id = iso.const_len;
    wr64(iso.const_base + id * 8, v);
    iso.const_len++;
    id
}

def get_const(iso: Isolate, id: long) noalloc -> long {
    if id < 0 || id >= iso.const_len { return 0 }
    rd64(iso.const_base + id * 8)
}

// --- Isolate Lifecycle ---

def intr_get(iso: Isolate, slot: long) noalloc -> long {
    if slot < 0 || slot >= INTR_CAP { return 0 }
    rd64(iso.intr_base + slot * 8)
}

def intr_set(iso: Isolate, slot: long, v: long) noalloc -> void {
    if slot < 0 || slot >= INTR_CAP { return; }
    wr64(iso.intr_base + slot * 8, v);
}

def realm_make_proto(iso: Isolate, parent: long, cls: long) noalloc -> long {
    let o = alloc_obj_class(iso, cls);
    if !obj_alive(iso, o) { return 0 }
    let mp = obj_meta_ptr(iso, value.js_handle_idx(o));
    wr64(mp + 0, parent);
    if parent != 0 && parent != value.js_null() { retain_val(iso, parent); }
    o
}

def init_realm(iso: Isolate) noalloc -> void {
    iso.realm_ready = false;
    for i in 0..INTR_CAP { intr_set(iso, i, 0); }
    let oproto = realm_make_proto(iso, value.js_null(), CLS_ORDINARY);
    intr_set(iso, INTR_OBJ_PROTO, oproto);
    let fproto = realm_make_proto(iso, oproto, CLS_FUNCTION);
    intr_set(iso, INTR_FUN_PROTO, fproto);
    intr_set(iso, INTR_ARR_PROTO, realm_make_proto(iso, oproto, CLS_ORDINARY));
    intr_set(iso, INTR_STR_PROTO, realm_make_proto(iso, oproto, CLS_ORDINARY));
    intr_set(iso, INTR_NUM_PROTO, realm_make_proto(iso, oproto, CLS_ORDINARY));
    intr_set(iso, INTR_BOOL_PROTO, realm_make_proto(iso, oproto, CLS_ORDINARY));
    intr_set(iso, INTR_SYM_PROTO, realm_make_proto(iso, oproto, CLS_ORDINARY));
    intr_set(iso, INTR_PROM_PROTO, realm_make_proto(iso, oproto, CLS_ORDINARY));
    let eproto = realm_make_proto(iso, oproto, CLS_ERROR);
    intr_set(iso, INTR_ERR_PROTO, eproto);
    intr_set(iso, INTR_TYPE_ERR_PROTO, realm_make_proto(iso, eproto, CLS_ERROR));
    intr_set(iso, INTR_RANGE_ERR_PROTO, realm_make_proto(iso, eproto, CLS_ERROR));
    intr_set(iso, INTR_SYNTAX_ERR_PROTO, realm_make_proto(iso, eproto, CLS_ERROR));
    intr_set(iso, INTR_REF_ERR_PROTO, realm_make_proto(iso, eproto, CLS_ERROR));
    intr_set(iso, INTR_EVAL_ERR_PROTO, realm_make_proto(iso, eproto, CLS_ERROR));
    intr_set(iso, INTR_URI_ERR_PROTO, realm_make_proto(iso, eproto, CLS_ERROR));
    intr_set(iso, INTR_MAP_PROTO, realm_make_proto(iso, oproto, CLS_ORDINARY));
    intr_set(iso, INTR_SET_PROTO, realm_make_proto(iso, oproto, CLS_ORDINARY));
    intr_set(iso, INTR_WEAKMAP_PROTO, realm_make_proto(iso, oproto, CLS_ORDINARY));
    intr_set(iso, INTR_WEAKSET_PROTO, realm_make_proto(iso, oproto, CLS_ORDINARY));
    intr_set(iso, INTR_REGEXP_PROTO, realm_make_proto(iso, oproto, CLS_ORDINARY));
    intr_set(iso, INTR_DATE_PROTO, realm_make_proto(iso, oproto, CLS_ORDINARY));
    intr_set(iso, INTR_BIGINT_PROTO, realm_make_proto(iso, oproto, CLS_ORDINARY));
    intr_set(iso, INTR_TYPED_PROTO, realm_make_proto(iso, oproto, CLS_ORDINARY));
    intr_set(iso, INTR_AB_PROTO, realm_make_proto(iso, oproto, CLS_ORDINARY));
    intr_set(iso, INTR_DATAVIEW_PROTO, realm_make_proto(iso, oproto, CLS_ORDINARY));
    intr_set(iso, INTR_GEN_PROTO, realm_make_proto(iso, oproto, CLS_ORDINARY));
    intr_set(iso, INTR_ITER_PROTO, realm_make_proto(iso, oproto, CLS_ORDINARY));
    let aip = realm_make_proto(iso, oproto, CLS_ORDINARY);
    intr_set(iso, INTR_ASYNC_ITER_PROTO, aip);
    let fproto_r = intr_get(iso, INTR_FUN_PROTO);
    let afp = realm_make_proto(iso, fproto_r, CLS_ORDINARY);
    intr_set(iso, INTR_ASYNC_FUN_PROTO, afp);
    let afc = realm_make_proto(iso, fproto_r, CLS_ORDINARY);
    intr_set(iso, INTR_ASYNC_FUN_CTOR, afc);
    let agp = realm_make_proto(iso, aip, CLS_ORDINARY);
    intr_set(iso, INTR_ASYNC_GEN_PROTO, agp);
    let agfp = realm_make_proto(iso, fproto_r, CLS_ORDINARY);
    intr_set(iso, INTR_ASYNC_GEN_FUN_PROTO, agfp);
    let agfc = realm_make_proto(iso, fproto_r, CLS_ORDINARY);
    intr_set(iso, INTR_ASYNC_GEN_FUN_CTOR, agfc);
    // Global object and namespaces (methods installed by builtins module).
    intr_set(iso, INTR_GLOBAL, realm_make_proto(iso, oproto, CLS_ORDINARY));
    intr_set(iso, INTR_JSON, realm_make_proto(iso, oproto, CLS_ORDINARY));
    intr_set(iso, INTR_MATH, realm_make_proto(iso, oproto, CLS_ORDINARY));
    intr_set(iso, INTR_CONSOLE, realm_make_proto(iso, oproto, CLS_ORDINARY));
    // Well-known symbols (unrolled to stay noalloc).
    make_wks(iso, INTR_SYMBOL_ITERATOR, "Symbol.iterator");
    make_wks(iso, INTR_SYMBOL_ASYNC_ITERATOR, "Symbol.asyncIterator");
    make_wks(iso, INTR_SYMBOL_TO_STRING_TAG, "Symbol.toStringTag");
    make_wks(iso, INTR_SYMBOL_HAS_INSTANCE, "Symbol.hasInstance");
    make_wks(iso, INTR_SYMBOL_TO_PRIMITIVE, "Symbol.toPrimitive");
    make_wks(iso, INTR_SYMBOL_SPECIES, "Symbol.species");
    make_wks(iso, INTR_SYMBOL_IS_CONCAT_SPREADABLE, "Symbol.isConcatSpreadable");
    make_wks(iso, INTR_SYMBOL_UNSCOPABLES, "Symbol.unscopables");
    make_wks(iso, INTR_SYMBOL_MATCH, "Symbol.match");
    make_wks(iso, INTR_SYMBOL_REPLACE, "Symbol.replace");
    make_wks(iso, INTR_SYMBOL_SEARCH, "Symbol.search");
    make_wks(iso, INTR_SYMBOL_SPLIT, "Symbol.split");
    make_wks(iso, INTR_SYMBOL_MATCH_ALL, "Symbol.matchAll");
    iso.realm_ready = true;
}

def make_wks(iso: Isolate, slot: long, name: str) noalloc -> void {
    let desc = alloc_str_from_y(iso, name, true);
    let sym = alloc_sym(iso, desc);
    if sym != 0 { intr_set(iso, slot, sym); }
}

let FS_HOW: [long; 3] = [0; 3];
let FS_CANON: [byte; 4096] = [0; 4096];
let FS_REL: [byte; 4096] = [0; 4096];
let FS_FILE: [byte; 262144] = [0; 262144];
let FS_DIRBUF: [byte; 4096] = [0; 4096];
let FS_STAT: [long; 18] = [0; 18];
let FS_ROOT_FD = -1;
let FS_REL_LEN = 0;
let FS_STAT_MODE = 0;
let FS_STAT_SIZE = 0;

let TLS_CA_BUF: [byte; 512] = [0; 512];
let TLS_CA_N: long = 0;

def tls_ca_clear() noalloc -> void {
    TLS_CA_N = 0;
    TLS_CA_BUF[0] = 0;
}

def tls_ca_set_arg(s: str, off: long) noalloc -> long {
    let slen = len(s);
    if off < 0 || off >= slen { return -1 }
    let n = slen - off;
    if n < 1 || n >= 511 { return -1 }
    if (s[off] as long) != 47 { return -1 }
    for i in 0..n {
        let c = s[off + i] as long;
        if c == 0 { return -1 }
        TLS_CA_BUF[i] = c as byte;
    }
    TLS_CA_BUF[n] = 0;
    TLS_CA_N = n;
    0
}

def tls_ca_addr() noalloc -> long { ptr_addr(&TLS_CA_BUF[0]) }
def tls_ca_len() noalloc -> long { TLS_CA_N }

def cap_clear_requests() noalloc -> void {
    CAP_REQ_N = 0;
}

def cap_add_request_arg(kind: long, s: str, off: long) noalloc -> long {
    if kind != CAP_KIND_READ && kind != CAP_KIND_WRITE && kind != CAP_KIND_NET { return -1 }
    if CAP_REQ_N >= CAP_CAP { return -1 }
    let slen = len(s);
    if off < 0 || off >= slen { return -1 }
    let rawlen = slen - off;
    let base = CAP_REQ_N * 4096;
    if kind == CAP_KIND_NET {
        if rawlen < 1 || rawlen > 255 { return -1 }
        let colon = -1;
        let i = 0;
        while i < rawlen {
            let c = s[off + i] as long;
            if c == 0 || c <= 32 || c == 47 || c == 64 || c == 91 || c == 93 { return -1 }
            if c == 58 {
                if colon >= 0 { return -1 }
                colon = i;
            }
            i++;
        }
        let hostlen = colon < 0 ? rawlen : colon;
        if hostlen < 1 { return -1 }
        let port = 0;
        if colon >= 0 {
            let pstart = colon + 1;
            if pstart >= rawlen { return -1 }
            if rawlen - pstart == 1 && (s[off + pstart] as long) == 42 {
                port = 0;
            } else {
                let p = 0;
                let j = pstart;
                while j < rawlen {
                    let c = s[off + j] as long;
                    if c < 48 || c > 57 { return -1 }
                    p = p * 10 + (c - 48);
                    j++;
                }
                if p < 1 || p > 65535 { return -1 }
                port = p;
            }
        }
        let k = 0;
        while k < hostlen {
            let c = s[off + k] as long;
            if c >= 65 && c <= 90 { c = c + 32; }
            CAP_REQ_DATA[base + k] = c as byte;
            k++;
        }
        CAP_REQ_DATA[base + hostlen] = 0;
        CAP_REQ_KIND[CAP_REQ_N] = kind;
        CAP_REQ_OFF[CAP_REQ_N] = base;
        CAP_REQ_LEN[CAP_REQ_N] = hostlen;
        CAP_REQ_PORT[CAP_REQ_N] = port;
        CAP_REQ_N++;
        return 0
    }
    if rawlen < 1 || rawlen > CAP_MAX_PATH { return -1 }
    if (s[off] as long) != 47 { return -1 }
    let plen = rawlen;
    while plen > 1 && (s[off + plen - 1] as long) == 47 { plen--; }
    let i = 0;
    while i < plen {
        let c = s[off + i] as long;
        if c == 0 { return -1 }
        CAP_REQ_DATA[base + i] = c as byte;
        i++;
    }
    CAP_REQ_DATA[base + plen] = 0;
    CAP_REQ_KIND[CAP_REQ_N] = kind;
    CAP_REQ_OFF[CAP_REQ_N] = base;
    CAP_REQ_LEN[CAP_REQ_N] = plen;
    CAP_REQ_PORT[CAP_REQ_N] = 0;
    CAP_REQ_N++;
    0
}

def cap_install_pending(iso: Isolate) noalloc -> void {
    let i = 0;
    while i < CAP_REQ_N && iso.cap_len < CAP_CAP {
        let kind = CAP_REQ_KIND[i];
        let len = CAP_REQ_LEN[i];
        let off = CAP_REQ_OFF[i];
        if kind == CAP_KIND_NET && len > 0 {
            let ep = iso.cap_base + iso.cap_len * CAP_STRIDE;
            wr64(ep + 0, kind);
            wr64(ep + 8, -1);
            wr64(ep + 16, len);
            wr64(ep + 24, CAP_REQ_PORT[i]);
            let j = 0;
            while j < len {
                wr8(ep + 32 + j, CAP_REQ_DATA[off + j] as long);
                j++;
            }
            wr8(ep + 32 + len, 0);
            iso.cap_len++;
        }
        if (kind == CAP_KIND_READ || kind == CAP_KIND_WRITE) && len > 0 {
            CAP_HOW[0] = 0x290000; // O_PATH|O_DIRECTORY|O_CLOEXEC
            CAP_HOW[1] = 0;
            CAP_HOW[2] = 0;
            let fd = syscall(437, -100, ptr_addr(&CAP_REQ_DATA[off]), ptr_addr(&CAP_HOW[0]), 24);
            if fd >= 0 {
                let ep = iso.cap_base + iso.cap_len * CAP_STRIDE;
                wr64(ep + 0, kind);
                wr64(ep + 8, fd);
                wr64(ep + 16, len);
                wr64(ep + 24, 0);
                let j = 0;
                while j < len {
                    wr8(ep + 32 + j, CAP_REQ_DATA[off + j] as long);
                    j++;
                }
                wr8(ep + 32 + len, 0);
                iso.cap_len++;
            }
        }
        i++;
    }
    CAP_REQ_N = 0;
}

def net_allowed(iso: Isolate, host_addr: long, host_len: long, port: long) noalloc -> bool {
    let i = 0;
    while i < iso.cap_len {
        let ep = iso.cap_base + i * CAP_STRIDE;
        if rd64(ep) == CAP_KIND_NET {
            let rlen = rd64(ep + 16);
            let rport = rd64(ep + 24);
            if rlen == host_len && (rport == 0 || rport == port) {
                let ok = true;
                let j = 0;
                while j < rlen {
                    let a = rd8(ep + 32 + j);
                    let b = rd8(host_addr + j);
                    if a >= 65 && a <= 90 { a = a + 32; }
                    if b >= 65 && b <= 90 { b = b + 32; }
                    if a != b { ok = false; break }
                    j++;
                }
                if ok { return true }
            }
        }
        i++;
    }
    false
}

def fs_prepare(iso: Isolate, path_h: long, kind: long) noalloc -> long {
    if !value.js_is_handle(path_h, value.TAG_STR) { return FS_BADPATH }
    let len = str_byte_len(iso, path_h);
    if len < 1 || len > CAP_MAX_PATH { return FS_BADPATH }
    let src = str_data_addr(iso, path_h);
    if src == 0 { return FS_BADPATH }
    if rd8(src) != 47 { return FS_BADPATH }
    let out = 0;
    let i = 0;
    while i < len {
        let c = rd8(src + i);
        if c == 0 { return FS_BADPATH }
        if c == 47 {
            if out == 0 || (FS_CANON[out - 1] as long) != 47 {
                FS_CANON[out] = 47 as byte;
                out++;
            }
            i++;
        } else {
            FS_CANON[out] = c as byte;
            out++;
            i++;
        }
    }
    if out > 1 && (FS_CANON[out - 1] as long) == 47 { out--; }
    // Reject any ".." path segment.
    let seg = 0;
    let j = 0;
    while j < out {
        if (FS_CANON[j] as long) == 47 {
            if j - seg == 2 && (FS_CANON[seg] as long) == 46 && (FS_CANON[seg + 1] as long) == 46 {
                return FS_BADPATH
            }
            seg = j + 1;
        }
        j++;
    }
    if out - seg == 2 && (FS_CANON[seg] as long) == 46 && (FS_CANON[seg + 1] as long) == 46 {
        return FS_BADPATH
    }
    let best = -1;
    let best_len = -1;
    let e = 0;
    while e < iso.cap_len {
        let ep = iso.cap_base + e * CAP_STRIDE;
        if rd64(ep) == kind {
            let fd = rd64(ep + 8);
            let rlen = rd64(ep + 16);
            if fd >= 0 && rlen >= 1 && rlen <= out {
                let match = true;
                let k = 0;
                while k < rlen {
                    if rd8(ep + 32 + k) != (FS_CANON[k] as long) { match = false; break }
                    k++;
                }
                if match {
                    let root_slash = rlen == 1 && rd8(ep + 32) == 47;
                    if rlen == out || root_slash || (FS_CANON[rlen] as long) == 47 {
                        if rlen > best_len { best = e; best_len = rlen }
                    }
                }
            }
        }
        e++;
    }
    if best < 0 { return FS_DENIED }
    let ep = iso.cap_base + best * CAP_STRIDE;
    let rlen = rd64(ep + 16);
    let rel_start = rlen;
    if rlen == 1 && rd8(ep + 32) == 47 {
        rel_start = out > 1 ? 1 : 1;
    } else if rel_start < out && (FS_CANON[rel_start] as long) == 47 {
        rel_start++;
    }
    let rel_len = out - rel_start;
    if rel_len < 0 { rel_len = 0; }
    let k = 0;
    while k < rel_len {
        FS_REL[k] = FS_CANON[rel_start + k];
        k++;
    }
    FS_REL[rel_len] = 0;
    FS_REL_LEN = rel_len;
    FS_ROOT_FD = rd64(ep + 8);
    0
}

def fs_open_kind(iso: Isolate, path_h: long, kind: long, flags: long, mode: long) noalloc -> long {
    let r = fs_prepare(iso, path_h, kind);
    if r < 0 { return r }
    if FS_REL_LEN == 0 {
        FS_REL[0] = 46; // "."
        FS_REL[1] = 0;
    }
    FS_HOW[0] = flags;
    FS_HOW[1] = mode;
    FS_HOW[2] = 10; // RESOLVE_BENEATH | RESOLVE_NO_MAGICLINKS
    syscall(437, FS_ROOT_FD, ptr_addr(&FS_REL[0]), ptr_addr(&FS_HOW[0]), 24)
}

def fs_file_addr() noalloc -> long { ptr_addr(&FS_FILE[0]) }

def fs_read_file_raw(iso: Isolate, path_h: long) noalloc -> long {
    let fd = fs_open_kind(iso, path_h, CAP_KIND_READ, 0x80000, 0);
    if fd < 0 { return fd }
    let base = ptr_addr(&FS_FILE[0]);
    let total = 0;
    let err = 0;
    while total < FS_MAX_BYTES {
        let n = syscall(0, fd, base + total, FS_MAX_BYTES - total);
        if n == -4 { continue; }
        if n < 0 { err = n; break; }
        if n == 0 { break; }
        total += n;
    }
    if err == 0 && total == FS_MAX_BYTES {
        let extra = syscall(0, fd, base, 1);
        if extra > 0 { err = FS_TOOBIG; }
    }
    let _ = syscall(3, fd);
    if err < 0 { return err }
    total
}

def fs_read_file_str(iso: Isolate, path_h: long) noalloc -> long {
    let total = fs_read_file_raw(iso, path_h);
    if total < 0 { return total }
    let h = alloc_str_bytes(iso, ptr_addr(&FS_FILE[0]), total, false);
    if h == 0 { return -12 }
    h
}

def fs_write_file_raw(iso: Isolate, path_h: long, addr: long, len: long) noalloc -> long {
    if len < 0 { return FS_BADPATH }
    let fd = fs_open_kind(iso, path_h, CAP_KIND_WRITE, 0x80241, 420);
    if fd < 0 { return fd }
    let off = 0;
    let err = 0;
    while off < len {
        let n = syscall(1, fd, addr + off, len - off);
        if n == -4 { continue; }
        if n < 0 { err = n; break; }
        if n == 0 { err = -28; break; }
        off += n;
    }
    let _ = syscall(3, fd);
    if err < 0 { return err }
    0
}

def fs_write_file_str(iso: Isolate, path_h: long, data_h: long) noalloc -> long {
    if !value.js_is_handle(data_h, value.TAG_STR) { return FS_BADPATH }
    let dlen = str_byte_len(iso, data_h);
    if dlen < 0 { return FS_BADPATH }
    fs_write_file_raw(iso, path_h, str_data_addr(iso, data_h), dlen)
}

def fs_exists_loose(iso: Isolate, path_h: long) noalloc -> long {
    if !value.js_is_handle(path_h, value.TAG_STR) { return 0 }
    let fd = fs_open_kind(iso, path_h, CAP_KIND_READ, 0x280000, 0);
    if fd >= 0 {
        let _ = syscall(3, fd);
        return 1
    }
    0
}

def fs_stat_path(iso: Isolate, path_h: long) noalloc -> long {
    let fd = fs_open_kind(iso, path_h, CAP_KIND_READ, 0x280000, 0);
    if fd < 0 { return fd }
    let st = syscall(5, fd, ptr_addr(&FS_STAT[0]));
    let _ = syscall(3, fd);
    if st < 0 { return st }
    FS_STAT_MODE = rd64(ptr_addr(&FS_STAT[0]) + 24) & 0xffffffff;
    FS_STAT_SIZE = rd64(ptr_addr(&FS_STAT[0]) + 48);
    0
}

def fs_lstat_path(iso: Isolate, path_h: long) noalloc -> long {
    let fd = fs_open_kind(iso, path_h, CAP_KIND_READ, 0x2a0000, 0);
    if fd < 0 { return fd }
    let st = syscall(5, fd, ptr_addr(&FS_STAT[0]));
    let _ = syscall(3, fd);
    if st < 0 { return st }
    FS_STAT_MODE = rd64(ptr_addr(&FS_STAT[0]) + 24) & 0xffffffff;
    FS_STAT_SIZE = rd64(ptr_addr(&FS_STAT[0]) + 48);
    0
}

def fs_stat_mode_get() noalloc -> long { FS_STAT_MODE }
def fs_stat_size_get() noalloc -> long { FS_STAT_SIZE }

def fs_readdir_path(iso: Isolate, path_h: long) noalloc -> long {
    let fd = fs_open_kind(iso, path_h, CAP_KIND_READ, 0x90000, 0);
    if fd < 0 { return fd }
    let arr = alloc_arr(iso, 8);
    if arr == 0 {
        let _ = syscall(3, fd);
        return -12
    }
    let first = 1;
    let err = 0;
    let done = false;
    while !done && err == 0 {
        let k = os_call("y_os_list", fd, ptr_addr(&FS_DIRBUF[0]), 4088, first);
        first = 0;
        if k < 0 { err = k; }
        else if k == 0 { done = true; }
        else {
            let off = 0;
            while off < k && err == 0 {
                let end = off;
                while end < k && (FS_DIRBUF[end] as long) != 0 { end++; }
                if end > off {
                    let sh = alloc_str_bytes(iso, ptr_addr(&FS_DIRBUF[off]), end - off, false);
                    if sh == 0 { err = -12; }
                    else {
                        if arr_push(iso, arr, sh) < 0 { err = -12; }
                        let _ = release_str(iso, sh);
                    }
                }
                off = end + 1;
            }
        }
    }
    let _ = syscall(3, fd);
    if err < 0 {
        let _ = release_arr(iso, arr);
        return err
    }
    arr
}

def empty_iso(fuel_limit: long) -> Isolate {
    {
        valid: false,
        src_map: 0, src_base: 0, src_len: 0,
        tok_map: 0, tok_base: 0, tok_len: 0,
        bc_map: 0, bc_base: 0, srcmap_base: 0, bc_len: 0,
        reg_map: 0, reg_base: 0,
        frame_map: 0, frame_base: 0,
        fn_map: 0, fn_base: 0, fn_len: 0,
        clo_map: 0, clo_base: 0, clo_free_head: -1, clo_live: 0,
        env_map: 0, env_base: 0, env_free_head: -1, env_live: 0,
        shape_map: 0, shape_base: 0, shape_len: 0,
        obj_map: 0, obj_base: 0, obj_free_head: -1, obj_live: 0,
        str_map: 0, str_base: 0, str_free_head: -1, str_live: 0,
        arr_map: 0, arr_base: 0, arr_free_head: -1, arr_live: 0,
        elem_map: 0, elem_base: 0, elem_len: 0, elem_free_head: -1,
        prom_map: 0, prom_base: 0, prom_free_head: -1, prom_live: 0,
        react_map: 0, react_base: 0, react_free_head: -1,
        micro_map: 0, micro_base: 0, micro_head: 0, micro_tail: 0, micro_count: 0,
        async_map: 0, async_base: 0, async_free_head: -1, async_live: 0,
        gen_map: 0, gen_base: 0, gen_free_head: -1, gen_live: 0,
        meta_map: 0, atom_base: 0, atom_len: 0, const_base: 0, const_len: 0,
        str_data_map: 0, str_data_base: 0, str_data_len: 0, str_data_free: -1,
        str_meta_map: 0, str_meta_base: 0,
        obj_meta_map: 0, obj_meta_base: 0,
        prop_map: 0, prop_base: 0, prop_free_head: -1,
        shape_meta_map: 0, shape_meta_base: 0,
        sym_map: 0, sym_base: 0, sym_free_head: -1, sym_live: 0,
        ex_map: 0, ex_base: 0, ex_len: 0,
        intr_map: 0, intr_base: 0, realm_ready: false,
        jit_map: 0, jit_base: 0, jit_len: 0, jit_exec: false, jit_fallback: true,
        jit_native_hits: 0, jit_bailouts: 0,
        cap_map: 0, cap_base: 0, cap_len: 0,
        fuel_limit: fuel_limit, max_depth: MAX_DEPTH,
        last_status: STATUS_OOM, last_pc: 0, last_line: 0, last_col: 0,
        pending_exc: 0, has_exc: false, debug_hook: 0, debug_flags: 0
    }
}

def create(fuel_limit: long) -> Isolate {
    let src_map   = map_guarded(SRC_CAP);
    let tok_map   = map_guarded(TOK_CAP * TOK_STRIDE);
    let bc_map    = map_guarded(BC_CAP * 16);
    let reg_map   = map_guarded(REG_BYTES);
    let frame_map = map_guarded(MAX_DEPTH * FRAME_META_STRIDE);
    let fn_map    = map_guarded(FN_CAP * FN_STRIDE);
    let clo_map   = map_guarded(CLO_CAP * CLO_STRIDE);
    let env_map   = map_guarded(ENV_CAP * ENV_STRIDE);
    let shape_map = map_guarded(SHAPE_CAP * SHAPE_STRIDE);
    let obj_map   = map_guarded(OBJ_CAP * OBJ_STRIDE);
    let str_map   = map_guarded(STR_CAP * STR_STRIDE);
    let arr_map   = map_guarded(ARR_CAP * ARR_STRIDE);
    let elem_map  = map_guarded(ELEM_CAP * 8);
    let prom_map  = map_guarded(PROM_CAP * PROM_STRIDE);
    let react_map = map_guarded(REACT_CAP * REACT_STRIDE);
    let micro_map = map_guarded(MICRO_CAP * MICRO_STRIDE);
    let async_map = map_guarded(ASYNC_CAP * ASYNC_STRIDE);
    let gen_map   = map_guarded(GEN_CAP * GEN_STRIDE);
    let meta_map  = map_guarded((ATOM_CAP + CONST_CAP) * 8);
    let str_data_map = map_guarded(STR_DATA_CAP);
    let str_meta_map = map_guarded(STR_CAP * STR_META_STRIDE);
    let obj_meta_map = map_guarded(OBJ_CAP * OBJ_META_STRIDE);
    let prop_map     = map_guarded(PROP_CAP * PROP_STRIDE);
    let shape_meta_map = map_guarded(SHAPE_CAP * SHAPE_META_STRIDE);
    let sym_map      = map_guarded(SYM_CAP * SYM_STRIDE);
    let ex_map       = map_guarded(EX_CAP * EX_STRIDE);
    let intr_map     = map_guarded(INTR_CAP * 8);
    let jit_map      = map_guarded(JIT_CAP);
    let cap_map      = map_guarded(CAP_CAP * CAP_STRIDE);

    let ok = src_map != 0 && tok_map != 0 && bc_map != 0 && reg_map != 0 && frame_map != 0
          && fn_map != 0 && clo_map != 0 && env_map != 0 && shape_map != 0
          && obj_map != 0 && str_map != 0 && arr_map != 0 && elem_map != 0
          && prom_map != 0 && react_map != 0 && micro_map != 0 && async_map != 0
          && gen_map != 0 && meta_map != 0 && str_data_map != 0 && str_meta_map != 0
          && obj_meta_map != 0 && prop_map != 0 && shape_meta_map != 0 && sym_map != 0
          && ex_map != 0 && intr_map != 0 && jit_map != 0 && cap_map != 0;
    if !ok {
        unmap_guarded(src_map, SRC_CAP);
        unmap_guarded(tok_map, TOK_CAP * TOK_STRIDE);
        unmap_guarded(bc_map, BC_CAP * 16);
        unmap_guarded(reg_map, REG_BYTES);
        unmap_guarded(frame_map, MAX_DEPTH * FRAME_META_STRIDE);
        unmap_guarded(fn_map, FN_CAP * FN_STRIDE);
        unmap_guarded(clo_map, CLO_CAP * CLO_STRIDE);
        unmap_guarded(env_map, ENV_CAP * ENV_STRIDE);
        unmap_guarded(shape_map, SHAPE_CAP * SHAPE_STRIDE);
        unmap_guarded(obj_map, OBJ_CAP * OBJ_STRIDE);
        unmap_guarded(str_map, STR_CAP * STR_STRIDE);
        unmap_guarded(arr_map, ARR_CAP * ARR_STRIDE);
        unmap_guarded(elem_map, ELEM_CAP * 8);
        unmap_guarded(prom_map, PROM_CAP * PROM_STRIDE);
        unmap_guarded(react_map, REACT_CAP * REACT_STRIDE);
        unmap_guarded(micro_map, MICRO_CAP * MICRO_STRIDE);
        unmap_guarded(async_map, ASYNC_CAP * ASYNC_STRIDE);
        unmap_guarded(gen_map, GEN_CAP * GEN_STRIDE);
        unmap_guarded(meta_map, (ATOM_CAP + CONST_CAP) * 8);
        unmap_guarded(str_data_map, STR_DATA_CAP);
        unmap_guarded(str_meta_map, STR_CAP * STR_META_STRIDE);
        unmap_guarded(obj_meta_map, OBJ_CAP * OBJ_META_STRIDE);
        unmap_guarded(prop_map, PROP_CAP * PROP_STRIDE);
        unmap_guarded(shape_meta_map, SHAPE_CAP * SHAPE_META_STRIDE);
        unmap_guarded(sym_map, SYM_CAP * SYM_STRIDE);
        unmap_guarded(ex_map, EX_CAP * EX_STRIDE);
        unmap_guarded(intr_map, INTR_CAP * 8);
        unmap_guarded(jit_map, JIT_CAP);
        unmap_guarded(cap_map, CAP_CAP * CAP_STRIDE);
        return empty_iso(fuel_limit)
    }

    init_shapes(shape_map + PAGE_SIZE);
    init_shape_meta_pool(shape_meta_map + PAGE_SIZE);
    init_obj_pool(obj_map + PAGE_SIZE);
    init_obj_meta_pool(obj_meta_map + PAGE_SIZE);
    init_str_pool(str_map + PAGE_SIZE);
    init_str_meta_pool(str_meta_map + PAGE_SIZE);
    init_arr_pool(arr_map + PAGE_SIZE);
    init_prom_pool(prom_map + PAGE_SIZE);
    init_react_pool(react_map + PAGE_SIZE);
    init_async_pool(async_map + PAGE_SIZE);
    init_gen_pool(gen_map + PAGE_SIZE);
    init_clo_pool(clo_map + PAGE_SIZE);
    init_env_pool(env_map + PAGE_SIZE);
    init_prop_pool(prop_map + PAGE_SIZE);
    init_sym_pool(sym_map + PAGE_SIZE);
    init_intr_pool(intr_map + PAGE_SIZE);

    let iso: Isolate = {
        valid: true,
        src_map: src_map, src_base: src_map + PAGE_SIZE, src_len: 0,
        tok_map: tok_map, tok_base: tok_map + PAGE_SIZE, tok_len: 0,
        bc_map: bc_map, bc_base: bc_map + PAGE_SIZE, srcmap_base: bc_map + PAGE_SIZE + BC_CAP * 8, bc_len: 0,
        reg_map: reg_map, reg_base: reg_map + PAGE_SIZE,
        frame_map: frame_map, frame_base: frame_map + PAGE_SIZE,
        fn_map: fn_map, fn_base: fn_map + PAGE_SIZE, fn_len: 0,
        clo_map: clo_map, clo_base: clo_map + PAGE_SIZE, clo_free_head: 0, clo_live: 0,
        env_map: env_map, env_base: env_map + PAGE_SIZE, env_free_head: 0, env_live: 0,
        shape_map: shape_map, shape_base: shape_map + PAGE_SIZE, shape_len: 1,
        obj_map: obj_map, obj_base: obj_map + PAGE_SIZE, obj_free_head: 0, obj_live: 0,
        str_map: str_map, str_base: str_map + PAGE_SIZE, str_free_head: 0, str_live: 0,
        arr_map: arr_map, arr_base: arr_map + PAGE_SIZE, arr_free_head: 0, arr_live: 0,
        elem_map: elem_map, elem_base: elem_map + PAGE_SIZE, elem_len: 0, elem_free_head: -1,
        prom_map: prom_map, prom_base: prom_map + PAGE_SIZE, prom_free_head: 0, prom_live: 0,
        react_map: react_map, react_base: react_map + PAGE_SIZE, react_free_head: 0,
        micro_map: micro_map, micro_base: micro_map + PAGE_SIZE, micro_head: 0, micro_tail: 0, micro_count: 0,
        async_map: async_map, async_base: async_map + PAGE_SIZE, async_free_head: 0, async_live: 0,
        gen_map: gen_map, gen_base: gen_map + PAGE_SIZE, gen_free_head: 0, gen_live: 0,
        meta_map: meta_map, atom_base: meta_map + PAGE_SIZE, atom_len: 0,
        const_base: meta_map + PAGE_SIZE + ATOM_CAP * 8, const_len: 0,
        str_data_map: str_data_map, str_data_base: str_data_map + PAGE_SIZE, str_data_len: 0, str_data_free: -1,
        str_meta_map: str_meta_map, str_meta_base: str_meta_map + PAGE_SIZE,
        obj_meta_map: obj_meta_map, obj_meta_base: obj_meta_map + PAGE_SIZE,
        prop_map: prop_map, prop_base: prop_map + PAGE_SIZE, prop_free_head: 0,
        shape_meta_map: shape_meta_map, shape_meta_base: shape_meta_map + PAGE_SIZE,
        sym_map: sym_map, sym_base: sym_map + PAGE_SIZE, sym_free_head: 0, sym_live: 0,
        ex_map: ex_map, ex_base: ex_map + PAGE_SIZE, ex_len: 0,
        intr_map: intr_map, intr_base: intr_map + PAGE_SIZE, realm_ready: false,
        jit_map: jit_map, jit_base: jit_map + PAGE_SIZE, jit_len: 0, jit_exec: false, jit_fallback: true,
        jit_native_hits: 0, jit_bailouts: 0,
        cap_map: cap_map, cap_base: cap_map + PAGE_SIZE, cap_len: 0,
        fuel_limit: fuel_limit, max_depth: MAX_DEPTH,
        last_status: STATUS_OK, last_pc: 0, last_line: 0, last_col: 0,
        pending_exc: 0, has_exc: false, debug_hook: 0, debug_flags: 0
    };
    // Pre-intern built-in atoms: 0 = "length", 1 = "push", 2 = "then", 3 = "catch"
    let _ = intern_atom_str(iso, "length");
    let _ = intern_atom_str(iso, "push");
    let _ = intern_atom_str(iso, "then");
    let _ = intern_atom_str(iso, "catch");
    init_realm(iso);
    cap_install_pending(iso);
    iso
}

def destroy(iso: Isolate) noalloc -> void {
    if !iso.valid { return; }
    unmap_guarded(iso.src_map, SRC_CAP);
    unmap_guarded(iso.tok_map, TOK_CAP * TOK_STRIDE);
    unmap_guarded(iso.bc_map, BC_CAP * 16);
    unmap_guarded(iso.reg_map, REG_BYTES);
    unmap_guarded(iso.frame_map, MAX_DEPTH * FRAME_META_STRIDE);
    unmap_guarded(iso.fn_map, FN_CAP * FN_STRIDE);
    unmap_guarded(iso.clo_map, CLO_CAP * CLO_STRIDE);
    unmap_guarded(iso.env_map, ENV_CAP * ENV_STRIDE);
    unmap_guarded(iso.shape_map, SHAPE_CAP * SHAPE_STRIDE);
    unmap_guarded(iso.obj_map, OBJ_CAP * OBJ_STRIDE);
    unmap_guarded(iso.str_map, STR_CAP * STR_STRIDE);
    unmap_guarded(iso.arr_map, ARR_CAP * ARR_STRIDE);
    unmap_guarded(iso.elem_map, ELEM_CAP * 8);
    unmap_guarded(iso.prom_map, PROM_CAP * PROM_STRIDE);
    unmap_guarded(iso.react_map, REACT_CAP * REACT_STRIDE);
    unmap_guarded(iso.micro_map, MICRO_CAP * MICRO_STRIDE);
    unmap_guarded(iso.async_map, ASYNC_CAP * ASYNC_STRIDE);
    unmap_guarded(iso.gen_map, GEN_CAP * GEN_STRIDE);
    unmap_guarded(iso.meta_map, (ATOM_CAP + CONST_CAP) * 8);
    unmap_guarded(iso.str_data_map, STR_DATA_CAP);
    unmap_guarded(iso.str_meta_map, STR_CAP * STR_META_STRIDE);
    unmap_guarded(iso.obj_meta_map, OBJ_CAP * OBJ_META_STRIDE);
    unmap_guarded(iso.prop_map, PROP_CAP * PROP_STRIDE);
    unmap_guarded(iso.shape_meta_map, SHAPE_CAP * SHAPE_META_STRIDE);
    unmap_guarded(iso.sym_map, SYM_CAP * SYM_STRIDE);
    unmap_guarded(iso.ex_map, EX_CAP * EX_STRIDE);
    unmap_guarded(iso.intr_map, INTR_CAP * 8);
    unmap_guarded(iso.jit_map, JIT_CAP);
    for i in 0..iso.cap_len {
        let fd = rd64(iso.cap_base + i * CAP_STRIDE + 8);
        if fd >= 0 { let _ = syscall(3, fd); }
    }
    unmap_guarded(iso.cap_map, CAP_CAP * CAP_STRIDE);
    iso.valid = false;
    iso.obj_live = 0; iso.arr_live = 0; iso.str_live = 0; iso.clo_live = 0;
    iso.env_live = 0; iso.prom_live = 0; iso.async_live = 0; iso.gen_live = 0;
    iso.sym_live = 0; iso.fn_len = 0; iso.bc_len = 0; iso.tok_len = 0; iso.src_len = 0;
}

def reset_code(iso: Isolate) noalloc -> void {
    iso.src_len = 0;
    iso.tok_len = 0;
    iso.bc_len = 0;
    iso.fn_len = 0;
    iso.jit_len = 0;
    if iso.jit_exec {
        syscall(SYS_MPROTECT, iso.jit_base, JIT_CAP, PROT_RW);
        iso.jit_exec = false;
    }
    iso.jit_fallback = true;
    init_clo_pool(iso.clo_base);
    iso.clo_free_head = 0; iso.clo_live = 0;
    init_env_pool(iso.env_base);
    iso.env_free_head = 0; iso.env_live = 0;
    init_shapes(iso.shape_base);
    init_shape_meta_pool(iso.shape_meta_base);
    iso.shape_len = 1;
    init_obj_pool(iso.obj_base);
    init_obj_meta_pool(iso.obj_meta_base);
    iso.obj_free_head = 0; iso.obj_live = 0;
    init_str_pool(iso.str_base);
    init_str_meta_pool(iso.str_meta_base);
    iso.str_free_head = 0; iso.str_live = 0;
    iso.str_data_len = 0; iso.str_data_free = -1;
    init_arr_pool(iso.arr_base);
    iso.arr_free_head = 0; iso.arr_live = 0;
    iso.elem_len = 0;
    iso.elem_free_head = -1;
    init_prom_pool(iso.prom_base);
    iso.prom_free_head = 0; iso.prom_live = 0;
    init_react_pool(iso.react_base);
    iso.react_free_head = 0;
    iso.micro_head = 0; iso.micro_tail = 0; iso.micro_count = 0;
    init_async_pool(iso.async_base);
    iso.async_free_head = 0; iso.async_live = 0;
    init_gen_pool(iso.gen_base);
    iso.gen_free_head = 0; iso.gen_live = 0;
    init_prop_pool(iso.prop_base);
    iso.prop_free_head = 0;
    init_sym_pool(iso.sym_base);
    iso.sym_free_head = 0; iso.sym_live = 0;
    iso.ex_len = 0;
    init_intr_pool(iso.intr_base);
    iso.atom_len = 0;
    iso.const_len = 0;
    let _ = intern_atom_str(iso, "length");
    let _ = intern_atom_str(iso, "push");
    let _ = intern_atom_str(iso, "then");
    let _ = intern_atom_str(iso, "catch");
    iso.realm_ready = false;
    init_realm(iso);
    iso.last_status = STATUS_OK;
    iso.last_pc = 0; iso.last_line = 0; iso.last_col = 0;
    iso.pending_exc = 0; iso.has_exc = false;
    iso.debug_flags = 0;
}

def load_source_bytes(iso: Isolate, src: str) noalloc -> bool {
    let n = len(src);
    if n >= SRC_CAP { iso.last_status = STATUS_OOM; return false }
    for i in 0..n { wr8(iso.src_base + i, src[i] as long); }
    wr8(iso.src_base + n, 0);
    iso.src_len = n;
    true
}

// --- Closure & Lexical Environment Pools ---

def env_alive(iso: Isolate, env_h: long) noalloc -> bool {
    if !value.js_is_handle(env_h, value.TAG_ENV) { return false }
    let idx = value.js_handle_idx(env_h);
    let gen = value.js_handle_gen(env_h);
    if idx < 0 || idx >= ENV_CAP { return false }
    let p = iso.env_base + idx * ENV_STRIDE;
    rd64(p + 0) > 0 && rd64(p + 8) == gen
}

def retain_env(iso: Isolate, env_h: long) noalloc -> bool {
    if !env_alive(iso, env_h) { return false }
    let p = iso.env_base + value.js_handle_idx(env_h) * ENV_STRIDE;
    wr64(p + 0, rd64(p + 0) + 1);
    true
}

def release_env(iso: Isolate, env_h: long) noalloc -> bool {
    if !env_alive(iso, env_h) { return false }
    let idx = value.js_handle_idx(env_h);
    let p = iso.env_base + idx * ENV_STRIDE;
    let rc = rd64(p + 0) - 1;
    wr64(p + 0, rc);
    if rc == 0 {
        for s in 0..ENV_SLOTS {
            let v = rd64(p + 32 + s * 8);
            wr64(p + 32 + s * 8, 0);
            if v != 0 { release_val(iso, v); }
        }
        let parent = rd64(p + 24);
        wr64(p + 24, 0);
        if parent != 0 { let _ = release_env(iso, parent); }
        let next_gen = rd64(p + 8) + 1;
        if next_gen > 255 { next_gen = 1; }
        wr64(p + 8, next_gen);
        wr64(p + 16, iso.env_free_head);
        iso.env_free_head = idx;
        iso.env_live--;
    }
    true
}

def alloc_env(iso: Isolate, parent_env: long) noalloc -> long {
    let idx = iso.env_free_head;
    if idx < 0 { iso.last_status = STATUS_OOM; return 0 }
    let p = iso.env_base + idx * ENV_STRIDE;
    iso.env_free_head = rd64(p + 16);
    wr64(p + 0, 1);
    wr64(p + 16, -1);
    wr64(p + 24, parent_env);
    if parent_env != 0 { let _ = retain_env(iso, parent_env); }
    for s in 0..ENV_SLOTS { wr64(p + 32 + s * 8, value.js_undef()); }
    let gen = rd64(p + 8);
    iso.env_live++;
    value.js_handle(value.TAG_ENV, idx, gen)
}

def env_new_scope(iso: Isolate, parent_env: long) noalloc -> long {
    alloc_env(iso, parent_env)
}

def env_parent(iso: Isolate, env_h: long) noalloc -> long {
    if !env_alive(iso, env_h) { return 0 }
    rd64(iso.env_base + value.js_handle_idx(env_h) * ENV_STRIDE + 24)
}

def env_walk(iso: Isolate, env_h: long, hops: long) noalloc -> long {
    let cur = env_h;
    let h = hops;
    while h > 0 && cur != 0 {
        if !env_alive(iso, cur) { return 0 }
        cur = rd64(iso.env_base + value.js_handle_idx(cur) * ENV_STRIDE + 24);
        h--;
    }
    cur
}

def env_get(iso: Isolate, env_h: long, hops: long, slot: long) noalloc -> long {
    let target = env_walk(iso, env_h, hops);
    if target == 0 || slot < 0 || slot >= ENV_SLOTS { return value.js_undef() }
    rd64(iso.env_base + value.js_handle_idx(target) * ENV_STRIDE + 32 + slot * 8)
}

def env_set(iso: Isolate, env_h: long, hops: long, slot: long, v: long) noalloc -> void {
    let target = env_walk(iso, env_h, hops);
    if target == 0 || slot < 0 || slot >= ENV_SLOTS { return; }
    let p = iso.env_base + value.js_handle_idx(target) * ENV_STRIDE + 32 + slot * 8;
    let old = rd64(p);
    retain_val(iso, v);
    wr64(p, v);
    if old != 0 { release_val(iso, old); }
}

def closure_alive(iso: Isolate, h: long) noalloc -> bool {
    if !value.js_is_handle(h, value.TAG_CLOSURE) { return false }
    let idx = value.js_handle_idx(h);
    let gen = value.js_handle_gen(h);
    if idx < 0 || idx >= CLO_CAP { return false }
    let p = iso.clo_base + idx * CLO_STRIDE;
    rd64(p + 0) > 0 && rd64(p + 8) == gen
}

def closure_flags(iso: Isolate, h: long) noalloc -> long {
    if !closure_alive(iso, h) { return 0 }
    rd64(iso.clo_base + value.js_handle_idx(h) * CLO_STRIDE + 40)
}

def closure_fn_id(iso: Isolate, h: long) noalloc -> long {
    if !closure_alive(iso, h) { return 0 }
    rd64(iso.clo_base + value.js_handle_idx(h) * CLO_STRIDE + 16)
}

def closure_env(iso: Isolate, h: long) noalloc -> long {
    if !closure_alive(iso, h) { return 0 }
    rd64(iso.clo_base + value.js_handle_idx(h) * CLO_STRIDE + 24)
}

def closure_obj(iso: Isolate, h: long) noalloc -> long {
    if !closure_alive(iso, h) { return 0 }
    rd64(iso.clo_base + value.js_handle_idx(h) * CLO_STRIDE + 32)
}

def closure_set_flags(iso: Isolate, h: long, f: long) noalloc -> void {
    if !closure_alive(iso, h) { return; }
    wr64(iso.clo_base + value.js_handle_idx(h) * CLO_STRIDE + 40, f);
}

def closure_set_arrow_this(iso: Isolate, h: long, v: long) noalloc -> void {
    if !closure_alive(iso, h) { return; }
    let p = iso.clo_base + value.js_handle_idx(h) * CLO_STRIDE + 48;
    let old = rd64(p);
    retain_val(iso, v);
    wr64(p, v);
    if old != 0 { release_val(iso, old); }
}

def closure_get_arrow_this(iso: Isolate, h: long) noalloc -> long {
    if !closure_alive(iso, h) { return value.js_undef() }
    rd64(iso.clo_base + value.js_handle_idx(h) * CLO_STRIDE + 48)
}

def closure_proto(iso: Isolate, h: long) noalloc -> long {
    if !closure_alive(iso, h) { return 0 }
    let p = iso.clo_base + value.js_handle_idx(h) * CLO_STRIDE;
    let sh = rd64(p + 32);
    if sh == 0 || !obj_alive(iso, sh) { return 0 }
    let key = intern_atom_str(iso, "prototype");
    if key < 0 { return 0 }
    let v = obj_get_own_raw(iso, sh, key);
    if v == LOC_NOT_FOUND { return 0 }
    if value.js_is_handle(v, value.TAG_OBJ) { return v }
    return 0
}

def closure_set_proto(iso: Isolate, h: long, proto_val: long) noalloc -> bool {
    if !closure_alive(iso, h) { return false }
    let p = iso.clo_base + value.js_handle_idx(h) * CLO_STRIDE;
    let sh = rd64(p + 32);
    if sh == 0 {
        sh = alloc_obj_class(iso, CLS_FUNCTION);
        if !obj_alive(iso, sh) { return false }
        let fp = intr_get(iso, INTR_FUN_PROTO);
        if fp != 0 {
            wr64(obj_meta_ptr(iso, value.js_handle_idx(sh)) + 0, fp);
            retain_val(iso, fp);
        }
        wr64(p + 32, sh);
    }
    let key = intern_atom_str(iso, "prototype");
    if key < 0 { return false }
    obj_set_own_raw(iso, sh, key, proto_val, 0, 0, 0)
}

def closure_home(iso: Isolate, h: long) noalloc -> long {
    if !closure_alive(iso, h) { return value.js_undef() }
    rd64(iso.clo_base + value.js_handle_idx(h) * CLO_STRIDE + 56)
}

def closure_set_home(iso: Isolate, h: long, v: long) noalloc -> void {
    if !closure_alive(iso, h) { return; }
    let p = iso.clo_base + value.js_handle_idx(h) * CLO_STRIDE + 56;
    let old = rd64(p);
    retain_val(iso, v);
    wr64(p, v);
    if old != 0 { release_val(iso, old); }
}

def closure_parent(iso: Isolate, h: long) noalloc -> long {
    if !closure_alive(iso, h) { return 0 }
    rd64(iso.clo_base + value.js_handle_idx(h) * CLO_STRIDE + 64)
}

def closure_set_parent(iso: Isolate, h: long, parent: long) noalloc -> void {
    if !closure_alive(iso, h) { return; }
    let p = iso.clo_base + value.js_handle_idx(h) * CLO_STRIDE + 64;
    let old = rd64(p);
    retain_val(iso, parent);
    wr64(p, parent);
    if old != 0 { release_val(iso, old); }
}

def closure_ensure_own_obj(iso: Isolate, h: long) noalloc -> long {
    if !closure_alive(iso, h) { return 0 }
    let p = iso.clo_base + value.js_handle_idx(h) * CLO_STRIDE;
    let sh = rd64(p + 32);
    if sh != 0 && obj_alive(iso, sh) { return sh }
    sh = alloc_obj_class(iso, CLS_FUNCTION);
    if !obj_alive(iso, sh) { return 0 }
    let fp = intr_get(iso, INTR_FUN_PROTO);
    if fp != 0 {
        wr64(obj_meta_ptr(iso, value.js_handle_idx(sh)) + 0, fp);
        retain_val(iso, fp);
    }
    wr64(p + 32, sh);
    sh
}

def closure_fields(iso: Isolate, h: long) noalloc -> long {
    if !closure_alive(iso, h) { return 0 }
    rd64(iso.clo_base + value.js_handle_idx(h) * CLO_STRIDE + 72)
}

def closure_set_fields(iso: Isolate, h: long, v: long) noalloc -> void {
    if !closure_alive(iso, h) { return; }
    let p = iso.clo_base + value.js_handle_idx(h) * CLO_STRIDE + 72;
    let old = rd64(p);
    retain_val(iso, v);
    wr64(p, v);
    if old != 0 { release_val(iso, old); }
}

def alloc_closure_flags(iso: Isolate, fn_id: long, env_handle: long, flags: long) noalloc -> long {
    let idx = iso.clo_free_head;
    if idx < 0 { iso.last_status = STATUS_OOM; return 0 }
    let p = iso.clo_base + idx * CLO_STRIDE;
    iso.clo_free_head = rd64(p + 16);
    wr64(p + 0, 1);
    wr64(p + 16, fn_id);
    wr64(p + 24, env_handle);
    wr64(p + 32, 0);
    wr64(p + 40, flags);
    wr64(p + 48, value.js_undef());
    wr64(p + 56, 0);
    wr64(p + 64, 0);
    wr64(p + 72, 0);
    if env_handle != 0 { let _ = retain_env(iso, env_handle); }
    let gen = rd64(p + 8);
    iso.clo_live++;
    let h = value.js_handle(value.TAG_CLOSURE, idx, gen);
    let constructible = (flags & (CLO_FLAG_ARROW | CLO_FLAG_GENERATOR | CLO_FLAG_ASYNC)) == 0
        && (flags & CLO_FLAG_CONSTRUCT) != 0;
    if (flags & CLO_FLAG_NATIVE) == 0 {
        let sh = alloc_obj_class(iso, CLS_FUNCTION);
        if obj_alive(iso, sh) {
            let fp = intr_get(iso, INTR_FUN_PROTO);
            if fp != 0 {
                wr64(obj_meta_ptr(iso, value.js_handle_idx(sh)) + 0, fp);
                retain_val(iso, fp);
            }
            wr64(p + 32, sh);
            if constructible {
                let pr = alloc_obj_class(iso, CLS_ORDINARY);
                if obj_alive(iso, pr) {
                    obj_set_own_raw(iso, sh, intern_atom_str(iso, "prototype"), pr, 1, 0, 0);
                    obj_set_own_raw(iso, pr, intern_atom_str(iso, "constructor"), h, 5, 0, 0);
                    let _ = release_obj(iso, pr);
                }
            }
            // Function name and length properties from descriptor metadata.
            let fname = 0;
            let flen = 0;
            if fn_id >= 0 && fn_id < iso.fn_len {
                let fnp = iso.fn_base + fn_id * FN_STRIDE;
                let ns = rd64(fnp + 40);
                let nl = rd64(fnp + 48);
                flen = rd64(fnp + 56);
                if ns >= 0 && nl > 0 && ns + nl <= SRC_CAP {
                    fname = alloc_str_bytes(iso, iso.src_base + ns, nl, false);
                }
            }
            if fname == 0 { fname = alloc_str_from_y(iso, "", false); }
            if fname != 0 {
                let _ = obj_set_own_raw(iso, sh, intern_atom_str(iso, "name"), fname, 4, 0, 0);
                let _ = release_str(iso, fname);
            }
            let _ = obj_set_own_raw(iso, sh, intern_atom_str(iso, "length"), value.js_from_int(flen), 4, 0, 0);
        }
    } else if constructible {
        let sh = alloc_obj_class(iso, CLS_FUNCTION);
        if obj_alive(iso, sh) {
            let fp = intr_get(iso, INTR_FUN_PROTO);
            if fp != 0 {
                wr64(obj_meta_ptr(iso, value.js_handle_idx(sh)) + 0, fp);
                retain_val(iso, fp);
            }
            wr64(p + 32, sh);
        }
    }
    h
}

def alloc_closure(iso: Isolate, fn_id: long, env_handle: long) noalloc -> long {
    alloc_closure_flags(iso, fn_id, env_handle, CLO_FLAG_CONSTRUCT)
}

def retain_closure(iso: Isolate, h: long) noalloc -> bool {
    if !closure_alive(iso, h) { return false }
    let p = iso.clo_base + value.js_handle_idx(h) * CLO_STRIDE;
    wr64(p + 0, rd64(p + 0) + 1);
    true
}

def release_closure(iso: Isolate, h: long) noalloc -> bool {
    if !closure_alive(iso, h) { return false }
    let idx = value.js_handle_idx(h);
    let p = iso.clo_base + idx * CLO_STRIDE;
    let rc = rd64(p + 0) - 1;
    wr64(p + 0, rc);
    if rc == 0 {
        let env = rd64(p + 24);
        let sh = rd64(p + 32);
        let th = rd64(p + 48);
        let home = rd64(p + 56);
        let parent = rd64(p + 64);
        let fields = rd64(p + 72);
        wr64(p + 24, 0); wr64(p + 32, 0); wr64(p + 48, 0); wr64(p + 56, 0); wr64(p + 64, 0); wr64(p + 72, 0);
        if env != 0 { let _ = release_env(iso, env); }
        if sh != 0 { release_obj(iso, sh); }
        if th != 0 { release_val(iso, th); }
        if home != 0 { release_val(iso, home); }
        if parent != 0 { release_val(iso, parent); }
        if fields != 0 { release_val(iso, fields); }
        let next_gen = rd64(p + 8) + 1;
        if next_gen > 255 { next_gen = 1; }
        wr64(p + 8, next_gen);
        wr64(p + 16, iso.clo_free_head);
        wr64(p + 40, 0);
        iso.clo_free_head = idx;
        iso.clo_live--;
    }
    true
}

// --- Shape / Hidden Classes, Prototypes, Descriptors & RC Objects ---


def obj_meta_ptr(iso: Isolate, idx: long) noalloc -> long {
    iso.obj_meta_base + idx * OBJ_META_STRIDE
}

def shape_meta_ptr(iso: Isolate, sid: long) noalloc -> long {
    iso.shape_meta_base + sid * SHAPE_META_STRIDE
}

def obj_flags(iso: Isolate, h: long) noalloc -> long {
    if !obj_alive(iso, h) { return 0 }
    rd64(iso.obj_base + value.js_handle_idx(h) * OBJ_STRIDE + 24)
}

def obj_or_flags(iso: Isolate, h: long, f: long) noalloc -> void {
    if !obj_alive(iso, h) { return; }
    let p = iso.obj_base + value.js_handle_idx(h) * OBJ_STRIDE + 24;
    wr64(p, rd64(p) | f);
}

def obj_class(iso: Isolate, h: long) noalloc -> long {
    if !obj_alive(iso, h) { return -1 }
    rd64(obj_meta_ptr(iso, value.js_handle_idx(h)) + 8)
}

def obj_meta_get(iso: Isolate, h: long, off: long) noalloc -> long {
    if !obj_alive(iso, h) { return 0 }
    rd64(obj_meta_ptr(iso, value.js_handle_idx(h)) + off)
}

def obj_internal_get(iso: Isolate, h: long) noalloc -> long {
    if !obj_alive(iso, h) { return -1 }
    rd64(obj_meta_ptr(iso, value.js_handle_idx(h)) + 24)
}

def obj_internal_set(iso: Isolate, h: long, v: long) noalloc -> void {
    if !obj_alive(iso, h) { return; }
    let p = obj_meta_ptr(iso, value.js_handle_idx(h)) + 24;
    let old = rd64(p);
    if old != -1 { release_val(iso, old); }
    retain_val(iso, v);
    wr64(p, v);
}

def obj_meta_set(iso: Isolate, h: long, off: long, v: long) noalloc -> void {
    if !obj_alive(iso, h) { return; }
    wr64(obj_meta_ptr(iso, value.js_handle_idx(h)) + off, v);
}

def default_proto_for_class(iso: Isolate, cls: long) noalloc -> long {
    if !iso.realm_ready { return 0 }
    if cls == CLS_FUNCTION { return intr_get(iso, INTR_FUN_PROTO) }
    if cls == CLS_PROMISE { return intr_get(iso, INTR_PROM_PROTO) }
    if cls == CLS_ERROR { return intr_get(iso, INTR_ERR_PROTO) }
    if cls == CLS_MAP { return intr_get(iso, INTR_MAP_PROTO) }
    if cls == CLS_SET { return intr_get(iso, INTR_SET_PROTO) }
    if cls == CLS_REGEXP { return intr_get(iso, INTR_REGEXP_PROTO) }
    if cls == CLS_DATE { return intr_get(iso, INTR_DATE_PROTO) }
    if cls == CLS_ARRAYBUFFER { return intr_get(iso, INTR_AB_PROTO) }
    if cls == CLS_DATAVIEW { return intr_get(iso, INTR_DATAVIEW_PROTO) }
    if cls == CLS_TYPED_ARRAY { return intr_get(iso, INTR_TYPED_PROTO) }
    if cls == CLS_GENERATOR { return intr_get(iso, INTR_GEN_PROTO) }
    intr_get(iso, INTR_OBJ_PROTO)
}

def obj_proto(iso: Isolate, h: long) noalloc -> long {
    if !obj_alive(iso, h) { return value.js_null() }
    let mp = obj_meta_ptr(iso, value.js_handle_idx(h));
    let p = rd64(mp + 0);
    if p != 0 { return p }
    default_proto_for_class(iso, rd64(mp + 8))
}

def obj_set_proto(iso: Isolate, h: long, proto: long) noalloc -> bool {
    if !obj_alive(iso, h) { return false }
    let mp = obj_meta_ptr(iso, value.js_handle_idx(h));
    let old = rd64(mp + 0);
    if old == 0 {
        // was using the implicit default; materialise it so RC is balanced
        old = default_proto_for_class(iso, rd64(mp + 8));
        if old != 0 { retain_val(iso, old); }
    }
    retain_val(iso, proto);
    wr64(mp + 0, proto);
    if old != 0 { release_val(iso, old); }
    true
}

def shape_get_attrs(iso: Isolate, sid: long, slot: long) noalloc -> long {
    if sid < 0 || sid >= iso.shape_len || slot < 0 || slot >= SHAPE_MAX_PROPS { return 0 }
    let packed = rd64(shape_meta_ptr(iso, sid) + 0);
    (packed >> (slot * 4)) & 0xf
}

def obj_find_inline(iso: Isolate, h: long, key: long) noalloc -> long {
    if key < 0 || !obj_alive(iso, h) { return -1 }
    let sid = rd64(iso.obj_base + value.js_handle_idx(h) * OBJ_STRIDE + 16);
    shape_find_slot(iso, sid, key)
}

def prop_alloc(iso: Isolate) noalloc -> long {
    let idx = iso.prop_free_head;
    if idx < 0 { iso.last_status = STATUS_OOM; return -1 }
    let pp = iso.prop_base + idx * PROP_STRIDE;
    iso.prop_free_head = rd64(pp + 40);
    wr64(pp + 0, 0);
    wr64(pp + 8, value.js_undef());
    wr64(pp + 16, 0);
    wr64(pp + 24, 0);
    wr64(pp + 32, 7);
    wr64(pp + 40, -1);
    idx
}

def prop_free(iso: Isolate, idx: long) noalloc -> void {
    if idx < 0 || idx >= PROP_CAP { return; }
    let pp = iso.prop_base + idx * PROP_STRIDE;
    wr64(pp + 0, 0);
    wr64(pp + 8, 0);
    wr64(pp + 16, 0);
    wr64(pp + 24, 0);
    wr64(pp + 32, 0);
    wr64(pp + 40, iso.prop_free_head);
    iso.prop_free_head = idx;
}

def prop_head(iso: Isolate, h: long) noalloc -> long {
    if !obj_alive(iso, h) { return -1 }
    rd64(obj_meta_ptr(iso, value.js_handle_idx(h)) + 16)
}

def prop_set_head(iso: Isolate, h: long, head: long) noalloc -> void {
    if !obj_alive(iso, h) { return; }
    wr64(obj_meta_ptr(iso, value.js_handle_idx(h)) + 16, head);
}

def key_eq(iso: Isolate, a: long, b: long) noalloc -> bool {
    if a == b { return true }
    if a >= 0 && b >= 0 { return false }
    if a >= 0 {
        if value.js_is_symbol(b) { return false }
        if !value.js_is_handle(b, value.TAG_STR) { return false }
        return str_eq(iso, atom_str(iso, a), b)
    }
    if b >= 0 {
        if value.js_is_symbol(a) { return false }
        if !value.js_is_handle(a, value.TAG_STR) { return false }
        return str_eq(iso, a, atom_str(iso, b))
    }
    if value.js_is_symbol(a) || value.js_is_symbol(b) { return false }
    str_eq(iso, a, b)
}

def key_from_string_handle(iso: Isolate, sh: long) noalloc -> long {
    for id in 0..iso.atom_len {
        if str_eq(iso, atom_str(iso, id), sh) { return id }
    }
    if iso.atom_len < ATOM_CAP {
        // Atom table owns its string copy.
        let id = iso.atom_len;
        let ah = alloc_str_raw(iso, str_data_addr(iso, sh), str_byte_len(iso, sh), true);
        if ah != 0 {
            wr64(iso.atom_base + id * 8, ah);
            iso.atom_len++;
            return id
        }
    }
    sh
}

def key_to_value(iso: Isolate, key: long) noalloc -> long {
    if key >= 0 { return atom_str(iso, key) }
    key
}

def obj_find_ext(iso: Isolate, h: long, key: long) noalloc -> long {
    let pp = prop_head(iso, h);
    while pp >= 0 {
        let p = iso.prop_base + pp * PROP_STRIDE;
        if key_eq(iso, rd64(p + 0), key) { return pp }
        pp = rd64(p + 40);
    }
    return -1
}

def obj_lookup(iso: Isolate, h: long, key: long) noalloc -> long {
    let p = iso.obj_base + value.js_handle_idx(h) * OBJ_STRIDE;
    let flags = rd64(p + 24);
    if (flags & OBJ_FLAG_DICT) == 0 {
        let slot = obj_find_inline(iso, h, key);
        if slot >= 0 { return slot }
    }
    let pi = obj_find_ext(iso, h, key);
    if pi >= 0 { return -pi - 2 }
    LOC_NOT_FOUND
}

def obj_lookup_slot_attrs(iso: Isolate, h: long, loc: long) noalloc -> long {
    if loc >= 0 {
        let sid = rd64(iso.obj_base + value.js_handle_idx(h) * OBJ_STRIDE + 16);
        return shape_get_attrs(iso, sid, loc)
    }
    if loc == LOC_NOT_FOUND || loc == -1 { return -1 }
    let pp = iso.prop_base + (-loc - 2) * PROP_STRIDE;
    rd64(pp + 32)
}

def prop_append(iso: Isolate, h: long, key: long, val: long, attrs: long, getter: long, setter: long) noalloc -> long {
    let idx = prop_alloc(iso);
    if idx < 0 { return -1 }
    let pp = iso.prop_base + idx * PROP_STRIDE;
    wr64(pp + 0, key);
    wr64(pp + 8, val);
    wr64(pp + 16, getter);
    wr64(pp + 24, setter);
    wr64(pp + 32, attrs);
    wr64(pp + 40, -1);
    let head = prop_head(iso, h);
    if head < 0 {
        prop_set_head(iso, h, idx);
    } else {
        let cur = head;
        while rd64(iso.prop_base + cur * PROP_STRIDE + 40) >= 0 {
            cur = rd64(iso.prop_base + cur * PROP_STRIDE + 40);
        }
        wr64(iso.prop_base + cur * PROP_STRIDE + 40, idx);
    }
    idx
}

def obj_to_dict(iso: Isolate, h: long) noalloc -> bool {
    if !obj_alive(iso, h) { return false }
    let p = iso.obj_base + value.js_handle_idx(h) * OBJ_STRIDE;
    let flags = rd64(p + 24);
    if (flags & OBJ_FLAG_DICT) != 0 { return true }
    let mp = obj_meta_ptr(iso, value.js_handle_idx(h));
    let old_ext = rd64(mp + 16);
    wr64(mp + 16, -1);
    let sid = rd64(p + 16);
    let np = rd64(iso.shape_base + sid * SHAPE_STRIDE + 0);
    for s in 0..np {
        let key = rd32(iso.shape_base + sid * SHAPE_STRIDE + 32 + s * 4);
        let val = rd64(p + 32 + s * 8);
        wr64(p + 32 + s * 8, 0);
        let attrs = shape_get_attrs(iso, sid, s);
        if attrs == 0 { attrs = 7; }
        if prop_append(iso, h, key, val, attrs, 0, 0) < 0 { return false }
    }
    wr64(p + 16, 0);
    wr64(p + 24, flags | OBJ_FLAG_DICT);
    // Re-link the former ext list after the inline props.
    let cur = old_ext;
    while cur >= 0 {
        let pp = iso.prop_base + cur * PROP_STRIDE;
        let nxt = rd64(pp + 40);
        wr64(pp + 40, -1);
        let tail = prop_head(iso, h);
        if tail < 0 { prop_set_head(iso, h, cur); }
        else {
            while rd64(iso.prop_base + tail * PROP_STRIDE + 40) >= 0 {
                tail = rd64(iso.prop_base + tail * PROP_STRIDE + 40);
            }
            wr64(iso.prop_base + tail * PROP_STRIDE + 40, cur);
        }
        cur = nxt;
    }
    true
}

def alloc_obj_class(iso: Isolate, cls: long) noalloc -> long {
    let idx = iso.obj_free_head;
    if idx < 0 { iso.last_status = STATUS_OOM; return value.js_undef() }
    let p = iso.obj_base + idx * OBJ_STRIDE;
    iso.obj_free_head = rd64(p + 16);
    wr64(p + 0, 1);
    wr64(p + 16, 0); // Shape 0
    wr64(p + 24, 0);
    for s in 0..OBJ_SLOTS { wr64(p + 32 + s * 8, 0); }
    let mp = obj_meta_ptr(iso, idx);
    wr64(mp + 0, 0);
    wr64(mp + 8, cls);
    wr64(mp + 16, -1);
    wr64(mp + 24, -1);
    let gen = rd64(p + 8);
    iso.obj_live++;
    value.js_handle(value.TAG_OBJ, idx, gen)
}

def alloc_obj(iso: Isolate) noalloc -> long {
    alloc_obj_class(iso, CLS_ORDINARY)
}

def alloc_obj_proto(iso: Isolate, proto: long, cls: long) noalloc -> long {
    let h = alloc_obj_class(iso, cls);
    if value.js_is_handle(h, value.TAG_OBJ) {
        wr64(obj_meta_ptr(iso, value.js_handle_idx(h)) + 0, proto);
        // proto is an owned reference for explicit prototypes
        if proto != 0 && proto != value.js_null() { retain_val(iso, proto); }
    }
    h
}

def obj_alive(iso: Isolate, h: long) noalloc -> bool {
    if !value.js_is_handle(h, value.TAG_OBJ) { return false }
    let idx = value.js_handle_idx(h);
    let gen = value.js_handle_gen(h);
    if idx < 0 || idx >= OBJ_CAP { return false }
    let p = iso.obj_base + idx * OBJ_STRIDE;
    rd64(p + 0) > 0 && rd64(p + 8) == gen
}

def obj_shape(iso: Isolate, h: long) noalloc -> long {
    if !obj_alive(iso, h) { return -1 }
    rd64(iso.obj_base + value.js_handle_idx(h) * OBJ_STRIDE + 16)
}

def alloc_sym(iso: Isolate, desc: long) noalloc -> long {
    let idx = iso.sym_free_head;
    if idx < 0 { iso.last_status = STATUS_OOM; return 0 }
    let p = iso.sym_base + idx * SYM_STRIDE;
    iso.sym_free_head = rd64(p + 16);
    wr64(p + 0, 1);
    wr64(p + 16, 0);
    wr64(p + 24, desc);
    if desc != 0 { retain_val(iso, desc); }
    let gen = rd64(p + 8);
    iso.sym_live++;
    value.js_symbol(idx, gen)
}

def sym_alive(iso: Isolate, h: long) noalloc -> bool {
    if !value.js_is_symbol(h) { return false }
    let idx = value.js_symbol_idx(h);
    if idx < 0 || idx >= SYM_CAP { return false }
    let p = iso.sym_base + idx * SYM_STRIDE;
    rd64(p + 0) > 0 && rd64(p + 8) == value.js_symbol_gen(h)
}

def sym_desc(iso: Isolate, h: long) noalloc -> long {
    if !sym_alive(iso, h) { return 0 }
    rd64(iso.sym_base + value.js_symbol_idx(h) * SYM_STRIDE + 24)
}

def retain_sym(iso: Isolate, h: long) noalloc -> bool {
    if !sym_alive(iso, h) { return false }
    let p = iso.sym_base + value.js_symbol_idx(h) * SYM_STRIDE;
    wr64(p + 0, rd64(p + 0) + 1);
    true
}

def release_sym(iso: Isolate, h: long) noalloc -> bool {
    if !sym_alive(iso, h) { return false }
    let idx = value.js_symbol_idx(h);
    let p = iso.sym_base + idx * SYM_STRIDE;
    let rc = rd64(p + 0) - 1;
    wr64(p + 0, rc);
    if rc == 0 {
        let desc = rd64(p + 24);
        wr64(p + 24, 0);
        if desc != 0 { release_val(iso, desc); }
        let next_gen = rd64(p + 8) + 1;
        if next_gen > 255 { next_gen = 1; }
        wr64(p + 8, next_gen);
        wr64(p + 16, iso.sym_free_head);
        iso.sym_free_head = idx;
        iso.sym_live--;
    }
    true
}

def retain_val(iso: Isolate, v: long) noalloc -> void {
    if value.js_is_handle(v, value.TAG_OBJ) { let _ = retain_obj(iso, v); }
    else if value.js_is_handle(v, value.TAG_STR) { let _ = retain_str(iso, v); }
    else if value.js_is_handle(v, value.TAG_ARR) { let _ = retain_arr(iso, v); }
    else if value.js_is_handle(v, value.TAG_PROMISE) { let _ = retain_prom(iso, v); }
    else if value.js_is_symbol(v) { let _ = retain_sym(iso, v); }
    else if value.js_is_bigint(v) { let _ = bigint_retain(iso, v); }
    else if value.js_is_handle(v, value.TAG_CLOSURE) { let _ = retain_closure(iso, v); }
    else if value.js_is_handle(v, value.TAG_ENV) { let _ = retain_env(iso, v); }
}

def release_val(iso: Isolate, v: long) noalloc -> void {
    if value.js_is_handle(v, value.TAG_OBJ) { let _ = release_obj(iso, v); }
    else if value.js_is_handle(v, value.TAG_STR) { let _ = release_str(iso, v); }
    else if value.js_is_handle(v, value.TAG_ARR) { let _ = release_arr(iso, v); }
    else if value.js_is_handle(v, value.TAG_PROMISE) { let _ = release_prom(iso, v); }
    else if value.js_is_symbol(v) { let _ = release_sym(iso, v); }
    else if value.js_is_bigint(v) { let _ = bigint_release(iso, v); }
    else if value.js_is_handle(v, value.TAG_CLOSURE) { let _ = release_closure(iso, v); }
    else if value.js_is_handle(v, value.TAG_ENV) { let _ = release_env(iso, v); }
}

def retain_obj(iso: Isolate, h: long) noalloc -> bool {
    if !obj_alive(iso, h) { return false }
    let p = iso.obj_base + value.js_handle_idx(h) * OBJ_STRIDE;
    wr64(p + 0, rd64(p + 0) + 1);
    true
}

def release_obj(iso: Isolate, h: long) noalloc -> bool {
    if !obj_alive(iso, h) { return false }
    let idx = value.js_handle_idx(h);
    let p = iso.obj_base + idx * OBJ_STRIDE;
    let rc = rd64(p + 0) - 1;
    wr64(p + 0, rc);
    if rc == 0 {
        let sid = rd64(p + 16);
        let np = rd64(iso.shape_base + sid * SHAPE_STRIDE + 0);
        for s in 0..np {
            let fv = rd64(p + 32 + s * 8);
            wr64(p + 32 + s * 8, 0);
            if fv != 0 { release_val(iso, fv); }
        }
        for s in 0..OBJ_SLOTS { wr64(p + 32 + s * 8, 0); }
        let mp = obj_meta_ptr(iso, idx);
        let pp = rd64(mp + 16);
        while pp >= 0 {
            let pptr = iso.prop_base + pp * PROP_STRIDE;
            let nxt = rd64(pptr + 40);
            let val = rd64(pptr + 8);
            let get = rd64(pptr + 16);
            let set = rd64(pptr + 24);
            if val != 0 { release_val(iso, val); }
            if get != 0 { release_val(iso, get); }
            if set != 0 { release_val(iso, set); }
            prop_free(iso, pp);
            pp = nxt;
        }
        let proto = rd64(mp + 0);
        if proto != 0 { release_val(iso, proto); }
        let internal = rd64(mp + 24);
        wr64(mp + 0, 0);
        wr64(mp + 8, 0);
        wr64(mp + 16, -1);
        wr64(mp + 24, -1);
        if internal != -1 { release_val(iso, internal); }
        let next_gen = rd64(p + 8) + 1;
        if next_gen > 255 { next_gen = 1; }
        wr64(p + 8, next_gen);
        wr64(p + 16, iso.obj_free_head);
        wr64(p + 24, 0);
        iso.obj_free_head = idx;
        iso.obj_live--;
    }
    true
}

def get_obj_field(iso: Isolate, h: long, slot: long) noalloc -> long {
    if slot < 0 || slot >= OBJ_SLOTS || !obj_alive(iso, h) { return value.js_undef() }
    rd64(iso.obj_base + value.js_handle_idx(h) * OBJ_STRIDE + 32 + slot * 8)
}

def set_obj_field(iso: Isolate, h: long, slot: long, v: long) noalloc -> bool {
    if slot < 0 || slot >= OBJ_SLOTS || !obj_alive(iso, h) { return false }
    let p = iso.obj_base + value.js_handle_idx(h) * OBJ_STRIDE;
    let old = rd64(p + 32 + slot * 8);
    retain_val(iso, v);
    wr64(p + 32 + slot * 8, v);
    if old != 0 { release_val(iso, old); }
    true
}

def shape_find_slot(iso: Isolate, sid: long, key_id: long) noalloc -> long {
    let sp = iso.shape_base + sid * SHAPE_STRIDE;
    let np = rd64(sp + 0);
    for i in 0..np {
        if rd32(sp + 32 + i * 4) == key_id { return i }
    }
    return -1;
}

def shape_transition(iso: Isolate, sid: long, key_id: long) noalloc -> long {
    let sp = iso.shape_base + sid * SHAPE_STRIDE;
    let nt = rd64(sp + 24);
    for t in 0..nt {
        if rd64(sp + 64 + t * 8) == key_id {
            return rd64(sp + 96 + t * 8)
        }
    }
    let np = rd64(sp + 0);
    if np >= SHAPE_MAX_PROPS || iso.shape_len >= SHAPE_CAP {
        return -1
    }
    let new_sid = iso.shape_len;
    iso.shape_len++;
    let np_ptr = iso.shape_base + new_sid * SHAPE_STRIDE;
    wr64(np_ptr + 0, np + 1);
    wr64(np_ptr + 8, sid);
    wr64(np_ptr + 16, key_id);
    wr64(np_ptr + 24, 0);
    for i in 0..np { wr32(np_ptr + 32 + i * 4, rd32(sp + 32 + i * 4)); }
    wr32(np_ptr + 32 + np * 4, key_id);
    for t in 0..SHAPE_MAX_TRANS {
        wr64(np_ptr + 64 + t * 8, -1);
        wr64(np_ptr + 96 + t * 8, -1);
    }
    // Inherit attrs and give the new slot the default data attributes (7).
    let old_attrs = rd64(shape_meta_ptr(iso, sid) + 0);
    wr64(shape_meta_ptr(iso, new_sid) + 0, old_attrs | (7 << (np * 4)));
    wr64(shape_meta_ptr(iso, new_sid) + 8, 0);
    if nt < SHAPE_MAX_TRANS {
        wr64(sp + 64 + nt * 8, key_id);
        wr64(sp + 96 + nt * 8, new_sid);
        wr64(sp + 24, nt + 1);
    }
    new_sid
}

def obj_get_own_raw(iso: Isolate, h: long, key: long) noalloc -> long {
    let loc = obj_lookup(iso, h, key);
    if loc == LOC_NOT_FOUND { return LOC_NOT_FOUND }
    if loc >= 0 {
        return rd64(iso.obj_base + value.js_handle_idx(h) * OBJ_STRIDE + 32 + loc * 8)
    }
    let pp = iso.prop_base + (-loc - 2) * PROP_STRIDE;
    rd64(pp + 8)
}

def obj_get_own_attrs(iso: Isolate, h: long, key: long) noalloc -> long {
    let loc = obj_lookup(iso, h, key);
    if loc == LOC_NOT_FOUND { return -1 }
    if loc >= 0 {
        let sid = rd64(iso.obj_base + value.js_handle_idx(h) * OBJ_STRIDE + 16);
        let a = shape_get_attrs(iso, sid, loc);
        return a == 0 ? 7 : a
    }
    rd64(iso.prop_base + (-loc - 2) * PROP_STRIDE + 32)
}

def obj_get_own_getter(iso: Isolate, h: long, key: long) noalloc -> long {
    let loc = obj_lookup(iso, h, key);
    if loc >= 0 || loc == LOC_NOT_FOUND { return 0 }
    rd64(iso.prop_base + (-loc - 2) * PROP_STRIDE + 16)
}

def obj_get_own_setter(iso: Isolate, h: long, key: long) noalloc -> long {
    let loc = obj_lookup(iso, h, key);
    if loc >= 0 || loc == LOC_NOT_FOUND { return 0 }
    rd64(iso.prop_base + (-loc - 2) * PROP_STRIDE + 24)
}

def obj_find_accessor(iso: Isolate, h: long, key: long) noalloc -> bool {
    if !obj_alive(iso, h) { return false }
    let cur = h;
    let depth = 0;
    while obj_alive(iso, cur) && depth < 256 {
        let loc = obj_lookup(iso, cur, key);
        if loc != LOC_NOT_FOUND {
            return (obj_lookup_slot_attrs(iso, cur, loc) & 8) != 0
        }
        let nxt = obj_proto(iso, cur);
        if !obj_alive(iso, nxt) { break }
        cur = nxt;
        depth++;
    }
    false
}

def obj_has_own(iso: Isolate, h: long, key: long) noalloc -> bool {
    if !obj_alive(iso, h) { return false }
    obj_lookup(iso, h, key) != LOC_NOT_FOUND
}

def obj_has_prop(iso: Isolate, h: long, key: long) noalloc -> bool {
    if !obj_alive(iso, h) { return false }
    let cur = h;
    let depth = 0;
    while obj_alive(iso, cur) && depth < 256 {
        if obj_lookup(iso, cur, key) != LOC_NOT_FOUND { return true }
        let p = obj_proto(iso, cur);
        if !obj_alive(iso, p) { break }
        cur = p;
        depth++;
    }
    false
}

def primitive_proto(iso: Isolate, v: long) noalloc -> long {
    if !iso.realm_ready { return 0 }
    if value.js_is_handle(v, value.TAG_STR) { return intr_get(iso, INTR_STR_PROTO) }
    if value.js_is_handle(v, value.TAG_ARR) { return intr_get(iso, INTR_ARR_PROTO) }
    if value.js_is_handle(v, value.TAG_PROMISE) { return intr_get(iso, INTR_PROM_PROTO) }
    if value.js_is_handle(v, value.TAG_CLOSURE) { return intr_get(iso, INTR_FUN_PROTO) }
    if value.js_is_symbol(v) { return intr_get(iso, INTR_SYM_PROTO) }
    if value.js_is_bool(v) { return intr_get(iso, INTR_BOOL_PROTO) }
    if value.js_is_int(v) || value.js_is_double(v) || v == value.TAG_NAN { return intr_get(iso, INTR_NUM_PROTO) }
    if value.js_is_bigint(v) { return intr_get(iso, INTR_BIGINT_PROTO) }
    0
}

// Look up an own property on a closure's shadow object.
def closure_own_obj(iso: Isolate, h: long) noalloc -> long {
    let idx = value.js_handle_idx(h);
    if idx < 0 || idx >= CLO_CAP { return 0 }
    let p = iso.clo_base + idx * CLO_STRIDE;
    if rd64(p + 0) == 0 || rd64(p + 8) != value.js_handle_gen(h) { return 0 }
    rd64(p + 32)
}

def obj_get_prop(iso: Isolate, recv: long, key_id: long) noalloc -> long {
    if value.js_is_handle(recv, value.TAG_STR) {
        if key_id == ATOM_LENGTH { return value.js_from_int(str_len(iso, recv)) }
        if iso.realm_ready {
            let sp = intr_get(iso, INTR_STR_PROTO);
            if sp != 0 { return obj_get_prop(iso, sp, key_id) }
        }
        return value.js_undef()
    }
    if value.js_is_handle(recv, value.TAG_ARR) {
        if !arr_alive(iso, recv) { iso.last_status = STATUS_TYPE_ERR; return 0 }
        if key_id == ATOM_LENGTH { return value.js_from_int(arr_len(iso, recv)) }
        let exp = arr_expando(iso, recv, false);
        if exp != 0 && obj_has_own(iso, exp, key_id) { return obj_get_prop(iso, exp, key_id) }
        let p = intr_get(iso, INTR_ARR_PROTO);
        if p != 0 { return obj_get_prop(iso, p, key_id) }
        return value.js_undef()
    }
    if value.js_is_handle(recv, value.TAG_CLOSURE) {
        let sh = closure_own_obj(iso, recv);
        if sh != 0 {
            let loc = obj_lookup(iso, sh, key_id);
            if loc != LOC_NOT_FOUND { return obj_get_own_raw(iso, sh, key_id) }
            return obj_get_prop(iso, sh, key_id)
        }
        let p = intr_get(iso, INTR_FUN_PROTO);
        if p != 0 { return obj_get_prop(iso, p, key_id) }
        return value.js_undef()
    }
    if value.js_is_handle(recv, value.TAG_PROMISE) {
        if !prom_alive(iso, recv) { iso.last_status = STATUS_TYPE_ERR; return 0 }
        let exp = prom_expando(iso, recv, false);
        if exp != 0 {
            let attrs = obj_get_own_attrs(iso, exp, key_id);
            if attrs >= 0 {
                if (attrs & 8) != 0 { return value.js_undef() }
                return obj_get_own_raw(iso, exp, key_id)
            }
        }
        let pp = prom_proto(iso, recv);
        if pp != 0 { return obj_get_prop(iso, pp, key_id) }
        return value.js_undef()
    }
    if value.js_is_null(recv) || value.js_is_undef(recv) {
        iso.last_status = STATUS_TYPE_ERR;
        return 0
    }
    if !obj_alive(iso, recv) {
        let pp = primitive_proto(iso, recv);
        if pp != 0 { return obj_get_prop(iso, pp, key_id) }
        iso.last_status = STATUS_TYPE_ERR;
        return 0
    }
    let cur = recv;
    let depth = 0;
    while obj_alive(iso, cur) && depth < 256 {
        let val = obj_get_own_raw(iso, cur, key_id);
        if val != LOC_NOT_FOUND {
            let attrs = obj_get_own_attrs(iso, cur, key_id);
            if (attrs & 8) != 0 { return value.js_undef() }
            return val
        }
        let proto = obj_proto(iso, cur);
        if !obj_alive(iso, proto) { break }
        cur = proto;
        depth++;
    }
    value.js_undef()
}

def obj_find_getter(iso: Isolate, recv: long, key_id: long) noalloc -> long {
    let cur = recv;
    let depth = 0;
    while obj_alive(iso, cur) && depth < 256 {
        let loc = obj_lookup(iso, cur, key_id);
        if loc != LOC_NOT_FOUND {
            let attrs = obj_get_own_attrs(iso, cur, key_id);
            if (attrs & 8) != 0 { return obj_get_own_getter(iso, cur, key_id) }
            return 0
        }
        let proto = obj_proto(iso, cur);
        if !obj_alive(iso, proto) { break }
        cur = proto;
        depth++;
    }
    0
}

// Find setter inherited through prototype chain (returns 0 if none)
def obj_find_setter(iso: Isolate, recv: long, key_id: long) noalloc -> long {
    let cur = recv;
    let depth = 0;
    while obj_alive(iso, cur) && depth < 256 {
        let loc = obj_lookup(iso, cur, key_id);
        if loc != LOC_NOT_FOUND {
            let attrs = obj_get_own_attrs(iso, cur, key_id);
            if (attrs & 8) != 0 { return obj_get_own_setter(iso, cur, key_id) }
            return 0
        }
        let proto = obj_proto(iso, cur);
        if !obj_alive(iso, proto) { break }
        cur = proto;
        depth++;
    }
    0
}

def obj_set_own_raw(iso: Isolate, h: long, key: long, val: long, attrs: long, getter: long, setter: long) noalloc -> bool {
    if !obj_alive(iso, h) { iso.last_status = STATUS_TYPE_ERR; return false }
    let p = iso.obj_base + value.js_handle_idx(h) * OBJ_STRIDE;
    let flags = rd64(p + 24);
    if (flags & OBJ_FLAG_FROZEN) != 0 {
        let existing = obj_lookup(iso, h, key);
        if existing != LOC_NOT_FOUND && (obj_get_own_attrs(iso, h, key) & 1) == 0 { return true }
        return false
    }
    let loc = obj_lookup(iso, h, key);
    if loc != LOC_NOT_FOUND {
        if (obj_get_own_attrs(iso, h, key) & 1) == 0 { return false }
        if loc >= 0 {
            // Inline data property: overwrite in place.
            let pv = rd64(p + 32 + loc * 8);
            wr64(p + 32 + loc * 8, 0);
            if pv != 0 { release_val(iso, pv); }
            retain_val(iso, val);
            wr64(p + 32 + loc * 8, val);
            return true
        }
        let pp = iso.prop_base + (-loc - 2) * PROP_STRIDE;
        let old = rd64(pp + 8);
        wr64(pp + 8, 0);
        if old != 0 { release_val(iso, old); }
        retain_val(iso, val);
        wr64(pp + 8, val);
        return true
    }
    // New property
    if (flags & OBJ_FLAG_SEALED) != 0 { return false }
    if (flags & OBJ_FLAG_NONEXT) != 0 { return false }
    let is_default = attrs == 7 && getter == 0 && setter == 0;
    if (flags & OBJ_FLAG_DICT) == 0 {
        let sid = rd64(p + 16);
        let np = rd64(iso.shape_base + sid * SHAPE_STRIDE + 0);
        if is_default && key >= 0 && np < SHAPE_MAX_PROPS && iso.shape_len < SHAPE_CAP {
            let new_sid = shape_transition(iso, sid, key);
            if new_sid >= 0 {
                retain_val(iso, val);
                wr64(p + 16, new_sid);
                wr64(p + 32 + np * 8, val);
                return true
            }
        }
    }
    // Fall back to dictionary/ext storage.
    if !obj_to_dict(iso, h) { return false }
    retain_val(iso, val);
    if getter != 0 { retain_val(iso, getter); }
    if setter != 0 { retain_val(iso, setter); }
    let idx = prop_append(iso, h, key, val, attrs, getter, setter);
    if idx < 0 {
        release_val(iso, val);
        if getter != 0 { release_val(iso, getter); }
        if setter != 0 { release_val(iso, setter); }
        return false
    }
    true
}

def obj_set_prop(iso: Isolate, recv: long, key_id: long, val: long) noalloc -> bool {
    if !obj_alive(iso, recv) {
        iso.last_status = STATUS_TYPE_ERR;
        return false
    }
    obj_set_own_raw(iso, recv, key_id, val, 7, 0, 0)
}

def obj_set_prop_attrs(iso: Isolate, recv: long, key: long, val: long, attrs: long, getter: long, setter: long) noalloc -> bool {
    if !obj_alive(iso, recv) { iso.last_status = STATUS_TYPE_ERR; return false }
    // Convert to dictionary for any explicit attribute definition.
    if !obj_to_dict(iso, recv) { return false }
    let loc = obj_lookup(iso, recv, key);
    if loc != LOC_NOT_FOUND {
        if (obj_get_own_attrs(iso, recv, key) & 4) == 0 { return false }
        let pp = iso.prop_base + (-loc - 2) * PROP_STRIDE;
        let ov = rd64(pp + 8);
        let og = rd64(pp + 16);
        let os = rd64(pp + 24);
        wr64(pp + 8, 0); wr64(pp + 16, 0); wr64(pp + 24, 0);
        if ov != 0 { release_val(iso, ov); }
        if og != 0 { release_val(iso, og); }
        if os != 0 { release_val(iso, os); }
        let use_val = (attrs & 8) == 0 ? val : value.js_undef();
        retain_val(iso, use_val);
        if getter != 0 { retain_val(iso, getter); }
        if setter != 0 { retain_val(iso, setter); }
        wr64(pp + 8, use_val);
        wr64(pp + 16, getter);
        wr64(pp + 24, setter);
        wr64(pp + 32, attrs);
        return true
    }
    let use_val = (attrs & 8) == 0 ? val : value.js_undef();
    retain_val(iso, use_val);
    if getter != 0 { retain_val(iso, getter); }
    if setter != 0 { retain_val(iso, setter); }
    let idx = prop_append(iso, recv, key, use_val, attrs, getter, setter);
    if idx < 0 {
        release_val(iso, use_val);
        if getter != 0 { release_val(iso, getter); }
        if setter != 0 { release_val(iso, setter); }
        return false
    }
    true
}

def obj_set_prop_attrs_force(iso: Isolate, recv: long, key: long, val: long, attrs: long, getter: long, setter: long) noalloc -> bool {
    if !obj_alive(iso, recv) { return false }
    if !obj_to_dict(iso, recv) { return false }
    let loc = obj_lookup(iso, recv, key);
    if loc != LOC_NOT_FOUND {
        let pp = iso.prop_base + (-loc - 2) * PROP_STRIDE;
        let ov = rd64(pp + 8);
        let og = rd64(pp + 16);
        let os = rd64(pp + 24);
        wr64(pp + 8, 0); wr64(pp + 16, 0); wr64(pp + 24, 0);
        if ov != 0 { release_val(iso, ov); }
        if og != 0 { release_val(iso, og); }
        if os != 0 { release_val(iso, os); }
        let use_val = (attrs & 8) == 0 ? val : value.js_undef();
        retain_val(iso, use_val);
        if getter != 0 { retain_val(iso, getter); }
        if setter != 0 { retain_val(iso, setter); }
        wr64(pp + 8, use_val);
        wr64(pp + 16, getter);
        wr64(pp + 24, setter);
        wr64(pp + 32, attrs);
        return true
    }
    let use_val = (attrs & 8) == 0 ? val : value.js_undef();
    retain_val(iso, use_val);
    if getter != 0 { retain_val(iso, getter); }
    if setter != 0 { retain_val(iso, setter); }
    let idx = prop_append(iso, recv, key, use_val, attrs, getter, setter);
    if idx < 0 {
        release_val(iso, use_val);
        if getter != 0 { release_val(iso, getter); }
        if setter != 0 { release_val(iso, setter); }
        return false
    }
    true
}

def obj_del_prop(iso: Isolate, recv: long, key: long) noalloc -> long {
    // returns 1 deleted, 0 not deletable, -1 not found, -2 error
    if !obj_alive(iso, recv) { return -2 }
    let loc = obj_lookup(iso, recv, key);
    if loc == LOC_NOT_FOUND { return -1 }
    let attrs = obj_get_own_attrs(iso, recv, key);
    if (attrs & 4) == 0 { return 0 }
    if loc >= 0 {
        if !obj_to_dict(iso, recv) { return -2 }
        loc = obj_lookup(iso, recv, key);
        if loc == LOC_NOT_FOUND { return -1 }
    }
    let target = -loc - 2;
    let head = prop_head(iso, recv);
    let prev = -1;
    let cur = head;
    while cur >= 0 {
        let pp = iso.prop_base + cur * PROP_STRIDE;
        if cur == target {
            let nxt = rd64(pp + 40);
            if prev < 0 { prop_set_head(iso, recv, nxt); }
            else { wr64(iso.prop_base + prev * PROP_STRIDE + 40, nxt); }
            let val = rd64(pp + 8);
            let get = rd64(pp + 16);
            let set = rd64(pp + 24);
            if val != 0 { release_val(iso, val); }
            if get != 0 { release_val(iso, get); }
            if set != 0 { release_val(iso, set); }
            prop_free(iso, cur);
            return 1
        }
        prev = cur;
        cur = rd64(pp + 40);
    }
    return -1
}

// Own keys as a freshly allocated JS array (strings and symbols).
def obj_own_keys(iso: Isolate, recv: long) noalloc -> long {
    let arr = alloc_arr(iso, 8);
    if arr == 0 { return 0 }
    if !obj_alive(iso, recv) { return arr }
    let p = iso.obj_base + value.js_handle_idx(recv) * OBJ_STRIDE;
    let flags = rd64(p + 24);
    if (flags & OBJ_FLAG_DICT) == 0 {
        let sid = rd64(p + 16);
        let np = rd64(iso.shape_base + sid * SHAPE_STRIDE + 0);
        for s in 0..np {
            let key = rd32(iso.shape_base + sid * SHAPE_STRIDE + 32 + s * 4);
            if (obj_own_includable(iso, recv, key)) {
                let _ = arr_push(iso, arr, key_to_value(iso, key));
            }
        }
    }
    let pp = prop_head(iso, recv);
    while pp >= 0 {
        let pptr = iso.prop_base + pp * PROP_STRIDE;
        let key = rd64(pptr + 0);
        if (obj_own_includable(iso, recv, key)) {
            let _ = arr_push(iso, arr, key_to_value(iso, key));
        }
        pp = rd64(pptr + 40);
    }
    arr
}

def obj_own_all_keys(iso: Isolate, recv: long) noalloc -> long {
    let arr = alloc_arr(iso, 8);
    if arr == 0 { return 0 }
    if !obj_alive(iso, recv) { return arr }
    let p = iso.obj_base + value.js_handle_idx(recv) * OBJ_STRIDE;
    let flags = rd64(p + 24);
    if (flags & OBJ_FLAG_DICT) == 0 {
        let sid = rd64(p + 16);
        let np = rd64(iso.shape_base + sid * SHAPE_STRIDE + 0);
        for s in 0..np {
            let key = rd32(iso.shape_base + sid * SHAPE_STRIDE + 32 + s * 4);
            let _ = arr_push(iso, arr, key_to_value(iso, key));
        }
    }
    let pp = prop_head(iso, recv);
    while pp >= 0 {
        let pptr = iso.prop_base + pp * PROP_STRIDE;
        let key = rd64(pptr + 0);
        let _ = arr_push(iso, arr, key_to_value(iso, key));
        pp = rd64(pptr + 40);
    }
    arr
}

def obj_own_includable(iso: Isolate, recv: long, key: long) noalloc -> bool {
    let attrs = obj_get_own_attrs(iso, recv, key);
    attrs >= 0 && (attrs & 2) != 0
}

// --- Slab-Backed RC Arrays (noalloc) ---

def elem_alloc(iso: Isolate, cap: long) noalloc -> long {
    let prev = -1;
    let cur = iso.elem_free_head;
    while cur >= 0 {
        let sz = rd64(iso.elem_base + (cur + 1) * 8);
        let nxt = rd64(iso.elem_base + cur * 8);
        if sz >= cap {
            if prev < 0 { iso.elem_free_head = nxt; }
            else { wr64(iso.elem_base + prev * 8, nxt); }
            return cur
        }
        prev = cur;
        cur = nxt;
    }
    if iso.elem_len + cap > ELEM_CAP {
        iso.last_status = STATUS_OOM;
        return -1
    }
    let off = iso.elem_len;
    iso.elem_len += cap;
    off
}

def elem_free(iso: Isolate, off: long, cap: long) noalloc -> void {
    if off < 0 || off + cap > ELEM_CAP { return; }
    wr64(iso.elem_base + off * 8, iso.elem_free_head);
    wr64(iso.elem_base + (off + 1) * 8, cap);
    iso.elem_free_head = off;
}

def alloc_arr(iso: Isolate, init_cap: long) noalloc -> long {
    let cap = init_cap < 8 ? 8 : init_cap;
    let idx = iso.arr_free_head;
    if idx < 0 {
        iso.last_status = STATUS_OOM;
        return 0
    }
    let eoff = elem_alloc(iso, cap);
    if eoff < 0 { return 0 }
    let p = iso.arr_base + idx * ARR_STRIDE;
    iso.arr_free_head = rd64(p + 16);
    for i in 0..cap { wr64(iso.elem_base + (eoff + i) * 8, value.js_undef()); }
    wr64(p + 0, 1);
    wr64(p + 16, 0);
    wr64(p + 24, cap);
    wr64(p + 32, eoff);
    wr64(p + 40, 0);
    let gen = rd64(p + 8);
    iso.arr_live++;
    value.js_handle(value.TAG_ARR, idx, gen)
}

def arr_alive(iso: Isolate, h: long) noalloc -> bool {
    if !value.js_is_handle(h, value.TAG_ARR) { return false }
    let idx = value.js_handle_idx(h);
    let gen = value.js_handle_gen(h);
    if idx < 0 || idx >= ARR_CAP { return false }
    let p = iso.arr_base + idx * ARR_STRIDE;
    rd64(p + 0) > 0 && rd64(p + 8) == gen
}

def arr_len(iso: Isolate, h: long) noalloc -> long {
    if !arr_alive(iso, h) { return -1 }
    rd64(iso.arr_base + value.js_handle_idx(h) * ARR_STRIDE + 16)
}

def arr_set_len(iso: Isolate, h: long, new_len: long) noalloc -> bool {
    if !arr_alive(iso, h) || new_len < 0 { return false }
    let p = iso.arr_base + value.js_handle_idx(h) * ARR_STRIDE;
    let n = rd64(p + 16);
    let meta = arguments_meta(iso, h);
    let cap = rd64(p + 24);
    if new_len > cap {
        if !arr_grow(iso, p, new_len) { return false }
    }
    let eoff = rd64(p + 32);
    if new_len < n {
        for i in new_len..n {
            let old = rd64(iso.elem_base + (eoff + i) * 8);
            wr64(iso.elem_base + (eoff + i) * 8, value.js_undef());
            if old != 0 { release_val(iso, old); }
        }
    } else if new_len > n {
        for i in n..new_len { wr64(iso.elem_base + (eoff + i) * 8, value.js_undef()); }
    }
    wr64(p + 16, new_len);
    if meta != 0 && new_len < n {
        for i in new_len..n {
            if i + 1 < arr_len(iso, meta) {
                let _ = arr_set_raw(iso, meta, i + 1, value.js_from_int(0));
            }
        }
    }
    true
}

def bigint_view(h: long) noalloc -> long {
    value.js_handle(value.TAG_STR, value.js_handle_idx(h), value.js_handle_gen(h))
}

def bigint_alive(iso: Isolate, h: long) noalloc -> bool {
    if !value.js_is_bigint(h) { return false }
    let idx = value.js_handle_idx(h);
    let gen = value.js_handle_gen(h);
    if idx < 0 || idx >= STR_CAP { return false }
    let p = iso.str_base + idx * STR_STRIDE;
    rd64(p + 0) > 0 && rd64(p + 8) == gen
}

def bigint_retain(iso: Isolate, h: long) noalloc -> bool {
    if !bigint_alive(iso, h) { return false }
    retain_str(iso, bigint_view(h))
}

def bigint_release(iso: Isolate, h: long) noalloc -> bool {
    if !bigint_alive(iso, h) { return false }
    release_str(iso, bigint_view(h))
}

def retain_arr(iso: Isolate, h: long) noalloc -> bool {
    if !arr_alive(iso, h) { return false }
    let p = iso.arr_base + value.js_handle_idx(h) * ARR_STRIDE;
    wr64(p + 0, rd64(p + 0) + 1);
    true
}

def arr_expando(iso: Isolate, h: long, create: bool) noalloc -> long {
    if !arr_alive(iso, h) { return 0 }
    let p = iso.arr_base + value.js_handle_idx(h) * ARR_STRIDE;
    let e = rd64(p + 40);
    if e != 0 { return e }
    if !create { return 0 }
    e = alloc_obj_proto(iso, intr_get(iso, INTR_OBJ_PROTO), CLS_ORDINARY);
    if e == 0 { return 0 }
    wr64(p + 40, e);
    e
}

def arr_meta_obj(iso: Isolate, ar: long, create: bool) noalloc -> long {
    if !arr_alive(iso, ar) { return 0 }
    let exp = arr_expando(iso, ar, create);
    if exp == 0 { return 0 }
    let mk = intern_atom_str(iso, "__arr_meta");
    let m = obj_get_prop(iso, exp, mk);
    if value.js_is_handle(m, value.TAG_OBJ) && obj_alive(iso, m) { return m }
    if !create { return 0 }
    m = alloc_obj(iso);
    if m == 0 { return 0 }
    if !obj_set_prop_attrs(iso, exp, mk, m, 0, 0, 0) {
        let _ = release_obj(iso, m);
        return 0
    }
    m
}

def arr_length_writable(iso: Isolate, ar: long) noalloc -> bool {
    let m = arr_meta_obj(iso, ar, false);
    if m == 0 { return true }
    let v = obj_get_prop(iso, m, intern_atom_str(iso, "lw"));
    if value.js_is_bool(v) { return value.js_as_bool(v) }
    true
}

def arr_set_length_writable(iso: Isolate, ar: long, w: bool) noalloc -> void {
    let m = arr_meta_obj(iso, ar, true);
    if m == 0 { return }
    let _ = obj_set_prop(iso, m, intern_atom_str(iso, "lw"), value.js_bool(w));
}

def arr_elem_attrs_at(iso: Isolate, ar: long, idx: long) noalloc -> long {
    let m = arr_meta_obj(iso, ar, false);
    if m == 0 { return ATTR_DEFAULT }
    let ea = obj_get_prop(iso, m, intern_atom_str(iso, "ea"));
    if !value.js_is_handle(ea, value.TAG_ARR) { return ATTR_DEFAULT }
    let n = arr_len(iso, ea);
    let i = 0;
    while i + 1 < n {
        let kv = arr_get(iso, ea, i);
        if value.js_is_int(kv) && value.js_as_int(kv) == idx {
            let av = arr_get(iso, ea, i + 1);
            if value.js_is_int(av) { return value.js_as_int(av) }
            return ATTR_DEFAULT
        }
        i += 2;
    }
    ATTR_DEFAULT
}

def arr_elem_attrs_set(iso: Isolate, ar: long, idx: long, attrs: long) noalloc -> void {
    let m = arr_meta_obj(iso, ar, true);
    if m == 0 { return }
    let ekey = intern_atom_str(iso, "ea");
    let ea = obj_get_prop(iso, m, ekey);
    if !value.js_is_handle(ea, value.TAG_ARR) {
        ea = alloc_arr(iso, 8);
        if ea == 0 { return }
        let _ = obj_set_prop(iso, m, ekey, ea);
        let _ = release_arr(iso, ea);
    }
    let n = arr_len(iso, ea);
    let i = 0;
    while i + 1 < n {
        let kv = arr_get(iso, ea, i);
        if value.js_is_int(kv) && value.js_as_int(kv) == idx {
            let _ = arr_set(iso, ea, i + 1, value.js_int(attrs));
            return
        }
        i += 2;
    }
    let _ = arr_push(iso, ea, value.js_int(idx));
    let _ = arr_push(iso, ea, value.js_int(attrs));
}

def arr_set_len_checked(iso: Isolate, h: long, new_len: long) noalloc -> bool {
    if !arr_alive(iso, h) || new_len < 0 { return false }
    let n = arr_len(iso, h);
    if new_len == n { return true }
    if !arr_length_writable(iso, h) { return false }
    let target = new_len;
    let blocked = false;
    if new_len < n {
        let i = n - 1;
        while i >= new_len {
            if (arr_elem_attrs_at(iso, h, i) & ATTR_CONFIGURABLE) == 0 {
                target = i + 1;
                blocked = true;
                break
            }
            i--;
        }
    }
    let ok = arr_set_len(iso, h, target);
    if blocked { return false }
    ok
}

def arr_delete_index(iso: Isolate, h: long, idx: long) noalloc -> bool {
    if !arr_alive(iso, h) || idx < 0 { return true }
    if idx >= arr_len(iso, h) { return true }
    if (arr_elem_attrs_at(iso, h, idx) & ATTR_CONFIGURABLE) == 0 { return false }
    arr_elem_attrs_set(iso, h, idx, ATTR_DEFAULT);
    let _ = arguments_elem_delete(iso, h, idx);
    true
}

def release_arr(iso: Isolate, h: long) noalloc -> bool {
    if !arr_alive(iso, h) { return false }
    let idx = value.js_handle_idx(h);
    let p = iso.arr_base + idx * ARR_STRIDE;
    let rc = rd64(p + 0) - 1;
    wr64(p + 0, rc);
    if rc == 0 {
        let n = rd64(p + 16);
        let eoff = rd64(p + 32);
        let cap = rd64(p + 24);
        let exp = rd64(p + 40);
        wr64(p + 40, 0);
        if exp != 0 { release_val(iso, exp); }
        for i in 0..n {
            let ev = rd64(iso.elem_base + (eoff + i) * 8);
            wr64(iso.elem_base + (eoff + i) * 8, value.js_undef());
            if ev != 0 { release_val(iso, ev); }
        }
        if cap > 0 { elem_free(iso, eoff, cap); }
        let next_gen = rd64(p + 8) + 1;
        if next_gen > 255 { next_gen = 1; }
        wr64(p + 8, next_gen);
        wr64(p + 16, iso.arr_free_head);
        wr64(p + 24, 0);
        wr64(p + 32, 0);
        wr64(p + 40, 0);
        iso.arr_free_head = idx;
        iso.arr_live--;
    }
    true
}

def arr_grow(iso: Isolate, p: long, min_cap: long) noalloc -> bool {
    let old_len = rd64(p + 16);
    let old_cap = rd64(p + 24);
    let old_off = rd64(p + 32);
    let new_cap = old_cap < 8 ? 8 : old_cap * 2;
    while new_cap < min_cap { new_cap = new_cap * 2; }
    let new_off = elem_alloc(iso, new_cap);
    if new_off < 0 { return false }
    for i in 0..old_len {
        wr64(iso.elem_base + (new_off + i) * 8, rd64(iso.elem_base + (old_off + i) * 8));
    }
    for i in old_len..new_cap {
        wr64(iso.elem_base + (new_off + i) * 8, value.js_undef());
    }
    if old_cap > 0 { elem_free(iso, old_off, old_cap); }
    wr64(p + 24, new_cap);
    wr64(p + 32, new_off);
    true
}

def arr_get_raw(iso: Isolate, recv: long, idx: long) noalloc -> long {
    if !arr_alive(iso, recv) {
        iso.last_status = STATUS_TYPE_ERR;
        return 0
    }
    let p = iso.arr_base + value.js_handle_idx(recv) * ARR_STRIDE;
    let n = rd64(p + 16);
    if idx < 0 || idx >= n { return value.js_undef() }
    let eoff = rd64(p + 32);
    rd64(iso.elem_base + (eoff + idx) * 8)
}

def arguments_meta(iso: Isolate, ar: long) noalloc -> long {
    if !arr_alive(iso, ar) { return 0 }
    let p = iso.arr_base + value.js_handle_idx(ar) * ARR_STRIDE;
    let exp = rd64(p + 40);
    if exp == 0 || !value.js_is_handle(exp, value.TAG_OBJ) { return 0 }
    let meta = obj_internal_get(iso, exp);
    if !value.js_is_handle(meta, value.TAG_ARR) { return 0 }
    if !arr_alive(iso, meta) || arr_len(iso, meta) < 1 { return 0 }
    meta
}

def arguments_meta_state(iso: Isolate, meta: long, idx: long) noalloc -> long {
    if meta == 0 || idx < 0 { return 0 }
    if idx + 1 >= arr_len(iso, meta) { return 0 }
    let v = arr_get_raw(iso, meta, idx + 1);
    if value.js_is_int(v) {
        let s = value.js_as_int(v);
        if s > 0 { return s }
    }
    0
}

def arr_get(iso: Isolate, recv: long, idx: long) noalloc -> long {
    if !arr_alive(iso, recv) {
        iso.last_status = STATUS_TYPE_ERR;
        return 0
    }
    let p = iso.arr_base + value.js_handle_idx(recv) * ARR_STRIDE;
    let n = rd64(p + 16);
    if idx < 0 || idx >= n { return value.js_undef() }
    let meta = arguments_meta(iso, recv);
    if meta != 0 {
        let state = arguments_meta_state(iso, meta, idx);
        if state > 0 {
            let env = arr_get_raw(iso, meta, 0);
            if value.js_is_handle(env, value.TAG_ENV) && env_alive(iso, env) {
                return env_get(iso, env, 0, state - 1)
            }
        }
    }
    let eoff = rd64(p + 32);
    rd64(iso.elem_base + (eoff + idx) * 8)
}

def arr_set_raw(iso: Isolate, recv: long, idx: long, val: long) noalloc -> bool {
    if !arr_alive(iso, recv) {
        iso.last_status = STATUS_TYPE_ERR;
        return false
    }
    if idx < 0 { return true }
    let p = iso.arr_base + value.js_handle_idx(recv) * ARR_STRIDE;
    let n = rd64(p + 16);
    let cap = rd64(p + 24);
    if idx >= cap {
        if !arr_grow(iso, p, idx + 1) { return false }
    }
    let eoff = rd64(p + 32);
    if idx >= n {
        for i in n..idx { wr64(iso.elem_base + (eoff + i) * 8, value.js_undef()); }
        wr64(p + 16, idx + 1);
        retain_val(iso, val);
        wr64(iso.elem_base + (eoff + idx) * 8, val);
        return true
    }
    let old = rd64(iso.elem_base + (eoff + idx) * 8);
    retain_val(iso, val);
    wr64(iso.elem_base + (eoff + idx) * 8, val);
    if old != 0 { release_val(iso, old); }
    true
}

def arr_set(iso: Isolate, recv: long, idx: long, val: long) noalloc -> bool {
    if !arr_alive(iso, recv) {
        iso.last_status = STATUS_TYPE_ERR;
        return false
    }
    if idx < 0 { return true }
    if arr_meta_obj(iso, recv, false) != 0 {
        if idx >= arr_len(iso, recv) && !arr_length_writable(iso, recv) { return false }
        let attrs = arr_elem_attrs_at(iso, recv, idx);
        if (attrs & ATTR_WRITABLE) == 0 || (attrs & ATTR_ACCESSOR) != 0 { return false }
    }
    let meta = arguments_meta(iso, recv);
    let state = meta != 0 ? arguments_meta_state(iso, meta, idx) : 0;
    let ok = arr_set_raw(iso, recv, idx, val);
    if ok && state > 0 {
        let env = arr_get_raw(iso, meta, 0);
        if value.js_is_handle(env, value.TAG_ENV) && env_alive(iso, env) {
            env_set(iso, env, 0, state - 1, val);
        }
    }
    ok
}

def arguments_map_add(iso: Isolate, ar: long, env: long, index: long, slot: long, argc: long) noalloc -> bool {
    if index < 0 || index >= argc || slot < 0 || slot >= ENV_SLOTS { return true }
    if !arr_alive(iso, ar) || !value.js_is_handle(env, value.TAG_ENV) || !env_alive(iso, env) { return true }
    let meta = arguments_meta(iso, ar);
    if meta == 0 {
        let exp = arr_expando(iso, ar, true);
        if exp == 0 { return false }
        meta = alloc_arr(iso, 8);
        if meta == 0 { return false }
        if arr_push(iso, meta, env) < 0 {
            let _ = release_arr(iso, meta);
            return false
        }
        obj_internal_set(iso, exp, meta);
        let _ = release_arr(iso, meta);
    }
    let need = index + 2;
    while arr_len(iso, meta) < need {
        if arr_push(iso, meta, value.js_from_int(0)) < 0 { return false }
    }
    arr_set_raw(iso, meta, index + 1, value.js_from_int(slot + 1))
}

def arguments_elem_delete(iso: Isolate, ar: long, idx: long) noalloc -> bool {
    if !arr_alive(iso, ar) { return true }
    let meta = arguments_meta(iso, ar);
    if meta != 0 && idx >= 0 {
        let state = arguments_meta_state(iso, meta, idx);
        if state > 0 {
            let _ = arr_set_raw(iso, meta, idx + 1, value.js_from_int(0));
            return arr_set_raw(iso, ar, idx, value.js_undef())
        }
    }
    arr_set_raw(iso, ar, idx, value.js_undef())
}

def arr_push(iso: Isolate, recv: long, val: long) noalloc -> long {
    if !arr_alive(iso, recv) {
        iso.last_status = STATUS_TYPE_ERR;
        return -1
    }
    let p = iso.arr_base + value.js_handle_idx(recv) * ARR_STRIDE;
    let n = rd64(p + 16);
    if arr_meta_obj(iso, recv, false) != 0 {
        if !arr_length_writable(iso, recv) { return -1 }
        let attrs = arr_elem_attrs_at(iso, recv, n);
        if (attrs & ATTR_WRITABLE) == 0 || (attrs & ATTR_ACCESSOR) != 0 { return -1 }
    }
    let cap = rd64(p + 24);
    if n >= cap {
        if !arr_grow(iso, p, n + 1) { return -1 }
    }
    let eoff = rd64(p + 32);
    retain_val(iso, val);
    wr64(iso.elem_base + (eoff + n) * 8, val);
    wr64(p + 16, n + 1);
    n + 1
}

// --- Error Objects and Exception Table (noalloc) ---

def error_proto_slot(kind: long) noalloc -> long {
    if kind == 1 { return INTR_TYPE_ERR_PROTO }
    if kind == 2 { return INTR_RANGE_ERR_PROTO }
    if kind == 3 { return INTR_SYNTAX_ERR_PROTO }
    if kind == 4 { return INTR_REF_ERR_PROTO }
    if kind == 5 { return INTR_EVAL_ERR_PROTO }
    if kind == 6 { return INTR_URI_ERR_PROTO }
    INTR_ERR_PROTO
}

def error_name_text(kind: long) noalloc -> str {
    if kind == 1 { return "TypeError" }
    if kind == 2 { return "RangeError" }
    if kind == 3 { return "SyntaxError" }
    if kind == 4 { return "ReferenceError" }
    if kind == 5 { return "EvalError" }
    if kind == 6 { return "URIError" }
    "Error"
}

def alloc_error(iso: Isolate, kind: long, msg_h: long) noalloc -> long {
    let proto = intr_get(iso, error_proto_slot(kind));
    let obj = alloc_obj_proto(iso, proto, CLS_ERROR);
    if !obj_alive(iso, obj) { return 0 }
    let key_msg = intern_atom_str(iso, "message");
    if msg_h != 0 { let _ = obj_set_prop_attrs(iso, obj, key_msg, msg_h, 5, 0, 0); }
    else {
        let empty = alloc_str_from_y(iso, "", false);
        let _ = obj_set_prop_attrs(iso, obj, key_msg, empty, 5, 0, 0);
        release_str(iso, empty);
    }
    // Make the error use dictionary mode so message is own even if non-default attrs.
    let kname = "Error";
    if kind == 1 { kname = "TypeError"; }
    else if kind == 2 { kname = "RangeError"; }
    else if kind == 3 { kname = "SyntaxError"; }
    else if kind == 4 { kname = "ReferenceError"; }
    else if kind == 5 { kname = "EvalError"; }
    else if kind == 6 { kname = "URIError"; }
    let sn = alloc_str_from_y(iso, kname, false);
    let colon = alloc_str_from_y(iso, ": ", false);
    let nl = alloc_str_from_y(iso, "\n    at <anonymous>", false);
    let msg_s = msg_h != 0 ? msg_h : alloc_str_from_y(iso, "", false);
    let p1 = str_concat(iso, sn, colon);
    let p2 = str_concat(iso, p1, msg_s);
    let stack = str_concat(iso, p2, nl);
    release_str(iso, p1); release_str(iso, p2); release_str(iso, sn); release_str(iso, colon); release_str(iso, nl);
    if msg_h == 0 { release_str(iso, msg_s); }
    if stack != 0 {
        let _ = obj_set_prop_attrs(iso, obj, intern_atom_str(iso, "stack"), stack, 0, 0, 0);
        release_str(iso, stack);
    }
    obj
}

def alloc_error_cstr(iso: Isolate, kind: long, msg: str) noalloc -> long {
    let sh = alloc_str_from_y(iso, msg, false);
    let e = alloc_error(iso, kind, sh);
    if sh != 0 { release_str(iso, sh); }
    e
}

// Exception table entry layout (64 bytes):
//   +0 try_start, +8 try_end, +16 catch_pc (-1 none), +24 finally_pc (-1 none),
//   +32 env_depth, +40 flags, +48 reserved_reg, +56 reserved
def add_ex_entry(iso: Isolate, try_start: long, try_end: long, catch_pc: long, finally_pc: long, env_depth: long, flags: long, reserved_reg: long) noalloc -> long {
    if iso.ex_len >= EX_CAP {
        iso.last_status = STATUS_OOM;
        return -1
    }
    let e = iso.ex_base + iso.ex_len * EX_STRIDE;
    wr64(e + 0, try_start);
    wr64(e + 8, try_end);
    wr64(e + 16, catch_pc);
    wr64(e + 24, finally_pc);
    wr64(e + 32, env_depth);
    wr64(e + 40, flags);
    wr64(e + 48, reserved_reg);
    wr64(e + 56, -1);
    let idx = iso.ex_len;
    iso.ex_len++;
    idx
}

def ex_entry_field(iso: Isolate, idx: long, off: long) noalloc -> long {
    if idx < 0 || idx >= iso.ex_len { return -1 }
    rd64(iso.ex_base + idx * EX_STRIDE + off)
}

def ex_reset(iso: Isolate) noalloc -> void { iso.ex_len = 0; }

def obj_instanceof(iso: Isolate, val: long, ctor: long) noalloc -> bool {
    if !is_callable_value(iso, ctor) { return false }
    let proto_key = intern_atom_str(iso, "prototype");
    let target = obj_get_prop(iso, ctor, proto_key);
    if !value.js_is_handle(target, value.TAG_OBJ) { return false }
    let cur = 0;
    if value.js_is_handle(val, value.TAG_OBJ) { cur = obj_proto(iso, val); }
    else if value.js_is_handle(val, value.TAG_ARR) { cur = intr_get(iso, INTR_ARR_PROTO); }
    else if value.js_is_handle(val, value.TAG_CLOSURE) { cur = intr_get(iso, INTR_FUN_PROTO); }
    else if value.js_is_handle(val, value.TAG_PROMISE) { cur = prom_proto(iso, val); }
    else if value.js_is_handle(val, value.TAG_STR) { cur = intr_get(iso, INTR_STR_PROTO); }
    else if value.js_is_int(val) || value.js_is_double(val) || val == value.TAG_NAN { cur = intr_get(iso, INTR_NUM_PROTO) }
    else if value.js_is_bool(val) { cur = intr_get(iso, INTR_BOOL_PROTO) }
    else if value.js_is_symbol(val) { cur = intr_get(iso, INTR_SYM_PROTO) }
    else { return false }
    let depth = 0;
    while obj_alive(iso, cur) && depth < 256 {
        if cur == target { return true }
        cur = obj_proto(iso, cur);
        depth++;
    }
    false
}

def is_callable_value(iso: Isolate, v: long) noalloc -> bool {
    if value.js_is_handle(v, value.TAG_CLOSURE) { return closure_alive(iso, v) }
    false
}

// --- Slab-Backed RC Promises, Reactions, Microtask Queue & AsyncFrames (noalloc) ---

def alloc_prom(iso: Isolate, state: long, val: long) noalloc -> long {
    let idx = iso.prom_free_head;
    if idx < 0 {
        iso.last_status = STATUS_OOM;
        return 0
    }
    let p = iso.prom_base + idx * PROM_STRIDE;
    iso.prom_free_head = rd64(p + 16);
    wr64(p + 0, 1);
    wr64(p + 16, state);
    if state != PROM_PENDING { retain_val(iso, val); }
    wr64(p + 24, state != PROM_PENDING ? val : 0);
    wr64(p + 32, -1);
    wr64(p + 40, -1);
    wr64(p + 48, 0);
    wr64(p + 56, 0);
    wr64(p + 64, 0);
    wr64(p + 72, 0);
    let gen = rd64(p + 8);
    iso.prom_live++;
    value.js_handle(value.TAG_PROMISE, idx, gen)
}

def prom_alive(iso: Isolate, h: long) noalloc -> bool {
    if !value.js_is_handle(h, value.TAG_PROMISE) { return false }
    let idx = value.js_handle_idx(h);
    let gen = value.js_handle_gen(h);
    if idx < 0 || idx >= PROM_CAP { return false }
    let p = iso.prom_base + idx * PROM_STRIDE;
    rd64(p + 0) > 0 && rd64(p + 8) == gen
}

def prom_state(iso: Isolate, h: long) noalloc -> long {
    if !prom_alive(iso, h) { return -1 }
    rd64(iso.prom_base + value.js_handle_idx(h) * PROM_STRIDE + 16)
}

def prom_value(iso: Isolate, h: long) noalloc -> long {
    if !prom_alive(iso, h) { return 0 }
    rd64(iso.prom_base + value.js_handle_idx(h) * PROM_STRIDE + 24)
}

def prom_set_ctor_box(iso: Isolate, h: long, box: long) noalloc -> void {
    if !prom_alive(iso, h) { return }
    wr64(iso.prom_base + value.js_handle_idx(h) * PROM_STRIDE + 48, box);
}

def prom_ctor_box(iso: Isolate, h: long) noalloc -> long {
    if !prom_alive(iso, h) { return 0 }
    rd64(iso.prom_base + value.js_handle_idx(h) * PROM_STRIDE + 48)
}

def prom_expando(iso: Isolate, h: long, create: bool) noalloc -> long {
    if !prom_alive(iso, h) { return 0 }
    let p = iso.prom_base + value.js_handle_idx(h) * PROM_STRIDE;
    let e = rd64(p + 64);
    if e != 0 { return e }
    if !create { return 0 }
    e = alloc_obj_proto(iso, intr_get(iso, INTR_OBJ_PROTO), CLS_ORDINARY);
    if e == 0 { return 0 }
    wr64(p + 64, e);
    e
}

def prom_proto(iso: Isolate, h: long) noalloc -> long {
    if !prom_alive(iso, h) { return intr_get(iso, INTR_PROM_PROTO) }
    let p = iso.prom_base + value.js_handle_idx(h) * PROM_STRIDE;
    let pt = rd64(p + 72);
    if pt != 0 { return pt }
    intr_get(iso, INTR_PROM_PROTO)
}

def prom_set_proto(iso: Isolate, h: long, proto: long) noalloc -> bool {
    if !prom_alive(iso, h) { return false }
    let p = iso.prom_base + value.js_handle_idx(h) * PROM_STRIDE;
    let old = rd64(p + 72);
    if old == 0 {
        old = intr_get(iso, INTR_PROM_PROTO);
        if old != 0 { retain_val(iso, old); }
    }
    retain_val(iso, proto);
    wr64(p + 72, proto);
    if old != 0 { release_val(iso, old); }
    true
}

def retain_prom(iso: Isolate, h: long) noalloc -> bool {
    if !prom_alive(iso, h) { return false }
    let p = iso.prom_base + value.js_handle_idx(h) * PROM_STRIDE;
    wr64(p + 0, rd64(p + 0) + 1);
    true
}

def free_react(iso: Isolate, ridx: long) noalloc -> void {
    if ridx < 0 || ridx >= REACT_CAP { return; }
    let rp = iso.react_base + ridx * REACT_STRIDE;
    wr64(rp + 0, 0);
    wr64(rp + 8, iso.react_free_head);
    wr64(rp + 16, 0);
    wr64(rp + 24, 0);
    wr64(rp + 32, 0);
    iso.react_free_head = ridx;
}

def release_prom(iso: Isolate, h: long) noalloc -> bool {
    if !prom_alive(iso, h) { return false }
    let idx = value.js_handle_idx(h);
    let p = iso.prom_base + idx * PROM_STRIDE;
    let rc = rd64(p + 0) - 1;
    wr64(p + 0, rc);
    if rc == 0 {
        let st = rd64(p + 16);
        let pv = rd64(p + 24);
        wr64(p + 24, 0);
        if st != PROM_PENDING { release_val(iso, pv); }
        let r = rd64(p + 32);
        while r >= 0 {
            let nxt = rd64(iso.react_base + r * REACT_STRIDE + 8);
            free_react(iso, r);
            r = nxt;
        }
        let next_gen = rd64(p + 8) + 1;
        if next_gen > 255 { next_gen = 1; }
        wr64(p + 8, next_gen);
        wr64(p + 16, iso.prom_free_head);
        wr64(p + 32, -1);
        wr64(p + 40, -1);
        iso.prom_free_head = idx;
        iso.prom_live--;
    }
    true
}

def alloc_react(iso: Isolate, kind: long, target_prom: long, on_ful: long, on_rej: long) noalloc -> long {
    let idx = iso.react_free_head;
    if idx < 0 {
        iso.last_status = STATUS_OOM;
        return -1
    }
    let rp = iso.react_base + idx * REACT_STRIDE;
    iso.react_free_head = rd64(rp + 8);
    wr64(rp + 0, kind);
    wr64(rp + 8, -1);
    wr64(rp + 16, target_prom);
    wr64(rp + 24, on_ful);
    wr64(rp + 32, on_rej);
    wr64(rp + 40, 0);
    idx
}

def micro_enqueue(iso: Isolate, kind: long, state: long, val: long, react_idx: long) noalloc -> bool {
    if iso.micro_count >= MICRO_CAP {
        iso.last_status = STATUS_OOM;
        return false
    }
    let mp = iso.micro_base + iso.micro_tail * MICRO_STRIDE;
    wr64(mp + 0, kind);
    wr64(mp + 8, state);
    retain_val(iso, val);
    wr64(mp + 16, val);
    wr64(mp + 24, react_idx);
    iso.micro_tail = (iso.micro_tail + 1) & (MICRO_CAP - 1);
    iso.micro_count++;
    true
}

def prom_attach_react(iso: Isolate, prom_h: long, ridx: long) noalloc -> bool {
    if !prom_alive(iso, prom_h) {
        iso.last_status = STATUS_TYPE_ERR;
        return false
    }
    let p = iso.prom_base + value.js_handle_idx(prom_h) * PROM_STRIDE;
    let st = rd64(p + 16);
    let kind = rd64(iso.react_base + ridx * REACT_STRIDE + 0);
    if st != PROM_PENDING {
        return micro_enqueue(iso, kind, st, rd64(p + 24), ridx)
    }
    let tail = rd64(p + 40);
    if tail < 0 {
        wr64(p + 32, ridx);
        wr64(p + 40, ridx);
    } else {
        wr64(iso.react_base + tail * REACT_STRIDE + 8, ridx);
        wr64(p + 40, ridx);
    }
    true
}

def promise_settle(iso: Isolate, prom_h: long, state: long, val: long) noalloc -> bool {
    if !prom_alive(iso, prom_h) { return true }
    let p = iso.prom_base + value.js_handle_idx(prom_h) * PROM_STRIDE;
    if rd64(p + 16) != PROM_PENDING { return true } // idempotent per Promises/A+

    // Promise assimilation: resolving with another Promise adopts its state/value
    if state == PROM_FULFILLED && value.js_is_handle(val, value.TAG_PROMISE) {
        if val == prom_h {
            // Self-resolution -> reject with TypeError code
            state = PROM_REJECTED;
            val = STATUS_TYPE_ERR;
        } else {
            let fwd = alloc_react(iso, REACT_FORWARD, prom_h, 0, 0);
            if fwd < 0 { return false }
            return prom_attach_react(iso, val, fwd)
        }
    }

    wr64(p + 16, state);
    retain_val(iso, val);
    wr64(p + 24, val);

    let r = rd64(p + 32);
    wr64(p + 32, -1);
    wr64(p + 40, -1);
    while r >= 0 {
        let rp = iso.react_base + r * REACT_STRIDE;
        let nxt = rd64(rp + 8);
        wr64(rp + 8, -1);
        let kind = rd64(rp + 0);
        if !micro_enqueue(iso, kind, state, val, r) { return false }
        r = nxt;
    }
    true
}

def promise_then(iso: Isolate, prom_h: long, on_ful: long, on_rej: long) noalloc -> long {
    if !prom_alive(iso, prom_h) {
        iso.last_status = STATUS_TYPE_ERR;
        return 0
    }
    let next_p = alloc_prom(iso, PROM_PENDING, 0);
    if next_p == 0 { return 0 }
    let ridx = alloc_react(iso, REACT_THEN, next_p, on_ful, on_rej);
    if ridx < 0 { return 0 }
    if !prom_attach_react(iso, prom_h, ridx) { return 0 }
    next_p
}

def alloc_async_frame(iso: Isolate, result_prom: long, cur_env: long, resume_pc: long, resume_dst: long, frame_ptr: long) noalloc -> long {
    let idx = iso.async_free_head;
    if idx < 0 {
        iso.last_status = STATUS_OOM;
        return -1
    }
    let ap = iso.async_base + idx * ASYNC_STRIDE;
    iso.async_free_head = rd64(ap + 8);
    wr64(ap + 0, 1);
    wr64(ap + 8, result_prom);
    wr64(ap + 16, cur_env);
    wr64(ap + 24, 0);
    wr64(ap + 32, resume_pc);
    wr64(ap + 40, resume_dst);
    wr64(ap + 48, 0);
    wr64(ap + 56, 0);
    for i in 0..FRAME_REGS {
        wr64(ap + 64 + i * 8, rd64(frame_ptr + i * 8));
    }
    iso.async_live++;
    idx
}

def free_async_frame(iso: Isolate, idx: long) noalloc -> void {
    if idx < 0 || idx >= ASYNC_CAP { return; }
    let ap = iso.async_base + idx * ASYNC_STRIDE;
    wr64(ap + 0, 0);
    wr64(ap + 8, iso.async_free_head);
    iso.async_free_head = idx;
    iso.async_live--;
}

def promise_await(iso: Isolate, awaited_val: long, result_prom: long, cur_env: long, resume_pc: long, resume_dst: long, frame_ptr: long, this_val: long, clo: long, argc: long, env_depth: long) noalloc -> bool {
    let p_h = awaited_val;
    if !prom_alive(iso, p_h) {
        p_h = alloc_prom(iso, PROM_FULFILLED, awaited_val);
        if p_h == 0 { return false }
    }
    let af_idx = alloc_async_frame(iso, result_prom, cur_env, resume_pc, resume_dst, frame_ptr);
    if af_idx < 0 { return false }
    let ap = iso.async_base + af_idx * ASYNC_STRIDE;
    wr64(ap + 576, this_val);
    wr64(ap + 584, clo);
    wr64(ap + 592, argc);
    wr64(ap + 600, env_depth);
    let ridx = alloc_react(iso, REACT_ASYNC_RESUME, af_idx, resume_dst, resume_pc);
    if ridx < 0 {
        free_async_frame(iso, af_idx);
        return false
    }
    prom_attach_react(iso, p_h, ridx)
}

// --- Deterministic slab cycle reclamation (mark/sweep over guest slabs) ---
// Bounded work per invocation; never touches host heap. Objects are marked via
// the high bit of their reference count so live slabs stay generational.

const GC_MARK = 0x80000000;
let GC_STACK: [long; 131072] = [0; 131072];
let GC_SP = 0;
let GC_OVERFLOW = false;

def gc_push(v: long) noalloc -> void {
    if GC_SP >= 131072 { GC_OVERFLOW = true; return; }
    GC_STACK[GC_SP] = v;
    GC_SP++;
}

def gc_enqueue(iso: Isolate, h: long) noalloc -> void {
    if value.js_is_handle(h, value.TAG_OBJ) {
        let idx = value.js_handle_idx(h);
        if idx < 0 || idx >= OBJ_CAP { return; }
        let p = iso.obj_base + idx * OBJ_STRIDE;
        let rc = rd64(p + 0);
        if rc <= 0 || rd64(p + 8) != value.js_handle_gen(h) { return; }
        if (rc & GC_MARK) != 0 { return; }
        wr64(p + 0, rc | GC_MARK);
        gc_push(h);
    } else if value.js_is_handle(h, value.TAG_ARR) {
        let idx = value.js_handle_idx(h);
        if idx < 0 || idx >= ARR_CAP { return; }
        let p = iso.arr_base + idx * ARR_STRIDE;
        let rc = rd64(p + 0);
        if rc <= 0 || rd64(p + 8) != value.js_handle_gen(h) { return; }
        if (rc & GC_MARK) != 0 { return; }
        wr64(p + 0, rc | GC_MARK);
        gc_push(h);
    } else if value.js_is_handle(h, value.TAG_CLOSURE) {
        let idx = value.js_handle_idx(h);
        if idx < 0 || idx >= CLO_CAP { return; }
        let p = iso.clo_base + idx * CLO_STRIDE;
        let rc = rd64(p + 0);
        if rc <= 0 || rd64(p + 8) != value.js_handle_gen(h) { return; }
        if (rc & GC_MARK) != 0 { return; }
        wr64(p + 0, rc | GC_MARK);
        gc_push(h);
    } else if value.js_is_handle(h, value.TAG_ENV) {
        let idx = value.js_handle_idx(h);
        if idx < 0 || idx >= ENV_CAP { return; }
        let p = iso.env_base + idx * ENV_STRIDE;
        let rc = rd64(p + 0);
        if rc <= 0 || rd64(p + 8) != value.js_handle_gen(h) { return; }
        if (rc & GC_MARK) != 0 { return; }
        wr64(p + 0, rc | GC_MARK);
        gc_push(h);
    } else if value.js_is_handle(h, value.TAG_PROMISE) {
        let idx = value.js_handle_idx(h);
        if idx < 0 || idx >= PROM_CAP { return; }
        let p = iso.prom_base + idx * PROM_STRIDE;
        let rc = rd64(p + 0);
        if rc <= 0 || rd64(p + 8) != value.js_handle_gen(h) { return; }
        if (rc & GC_MARK) != 0 { return; }
        wr64(p + 0, rc | GC_MARK);
        gc_push(h);
    } else if value.js_is_handle(h, value.TAG_STR) || value.js_is_bigint(h) {
        let idx = value.js_handle_idx(h);
        if idx < 0 || idx >= STR_CAP { return; }
        let p = iso.str_base + idx * STR_STRIDE;
        let rc = rd64(p + 0);
        if rc <= 0 || rd64(p + 8) != value.js_handle_gen(h) { return; }
        if (rc & GC_MARK) != 0 { return; }
        wr64(p + 0, rc | GC_MARK);
        // strings/bigints are leaves
    } else if value.js_is_symbol(h) {
        let idx = value.js_symbol_idx(h);
        if idx < 0 || idx >= SYM_CAP { return; }
        let p = iso.sym_base + idx * SYM_STRIDE;
        let rc = rd64(p + 0);
        if rc <= 0 || rd64(p + 8) != value.js_symbol_gen(h) { return; }
        if (rc & GC_MARK) != 0 { return; }
        wr64(p + 0, rc | GC_MARK);
        gc_push(h);
    }
}

def gc_drain(iso: Isolate) noalloc -> void {
    while GC_SP > 0 && !GC_OVERFLOW {
        GC_SP--;
        let h = GC_STACK[GC_SP];
        if value.js_is_handle(h, value.TAG_OBJ) {
            let idx = value.js_handle_idx(h);
            let p = iso.obj_base + idx * OBJ_STRIDE;
            let mp = obj_meta_ptr(iso, idx);
            gc_enqueue(iso, rd64(mp + 0));
            let internal = rd64(mp + 24);
            if internal != -1 { gc_enqueue(iso, internal); }
            let sid = rd64(p + 16);
            let np = rd64(iso.shape_base + sid * SHAPE_STRIDE + 0);
            for sl in 0..np { gc_enqueue(iso, rd64(p + 32 + sl * 8)); }
            let pp = rd64(mp + 16);
            while pp >= 0 {
                let pptr = iso.prop_base + pp * PROP_STRIDE;
                gc_enqueue(iso, rd64(pptr + 0));
                gc_enqueue(iso, rd64(pptr + 8));
                gc_enqueue(iso, rd64(pptr + 16));
                gc_enqueue(iso, rd64(pptr + 24));
                pp = rd64(pptr + 40);
            }
        } else if value.js_is_handle(h, value.TAG_ARR) {
            let idx = value.js_handle_idx(h);
            let p = iso.arr_base + idx * ARR_STRIDE;
            let n = rd64(p + 16);
            let off = rd64(p + 32);
            for i in 0..n { gc_enqueue(iso, rd64(iso.elem_base + (off + i) * 8)); }
            gc_enqueue(iso, rd64(p + 40));
        } else if value.js_is_handle(h, value.TAG_CLOSURE) {
            let idx = value.js_handle_idx(h);
            let p = iso.clo_base + idx * CLO_STRIDE;
            gc_enqueue(iso, rd64(p + 24));
            gc_enqueue(iso, rd64(p + 32));
            gc_enqueue(iso, rd64(p + 48));
            gc_enqueue(iso, rd64(p + 56));
            gc_enqueue(iso, rd64(p + 64));
            gc_enqueue(iso, rd64(p + 72));
        } else if value.js_is_handle(h, value.TAG_ENV) {
            let idx = value.js_handle_idx(h);
            let p = iso.env_base + idx * ENV_STRIDE;
            gc_enqueue(iso, rd64(p + 24));
            for sl in 0..ENV_SLOTS { gc_enqueue(iso, rd64(p + 32 + sl * 8)); }
        } else if value.js_is_handle(h, value.TAG_PROMISE) {
            let idx = value.js_handle_idx(h);
            let p = iso.prom_base + idx * PROM_STRIDE;
            if rd64(p + 16) != PROM_PENDING { gc_enqueue(iso, rd64(p + 24)); }
            gc_enqueue(iso, rd64(p + 48));
            gc_enqueue(iso, rd64(p + 64));
            gc_enqueue(iso, rd64(p + 72));
            let r = rd64(p + 32);
            while r >= 0 {
                let rp = iso.react_base + r * REACT_STRIDE;
                let kind = rd64(rp + 0);
                if kind == REACT_THEN || kind == REACT_FORWARD {
                    gc_enqueue(iso, rd64(rp + 16));
                    gc_enqueue(iso, rd64(rp + 24));
                    gc_enqueue(iso, rd64(rp + 32));
                }
                r = rd64(rp + 8);
            }
        } else if value.js_is_symbol(h) {
            let idx = value.js_symbol_idx(h);
            gc_enqueue(iso, rd64(iso.sym_base + idx * SYM_STRIDE + 24));
        }
    }
}

def gc_clear_marks(iso: Isolate) noalloc -> void {
    for i in 0..OBJ_CAP { let p = iso.obj_base + i * OBJ_STRIDE; let rc = rd64(p + 0); if rc != 0 && (rc & GC_MARK) != 0 { wr64(p + 0, rc & 0x7fffffff); } }
    for i in 0..ARR_CAP { let p = iso.arr_base + i * ARR_STRIDE; let rc = rd64(p + 0); if rc != 0 && (rc & GC_MARK) != 0 { wr64(p + 0, rc & 0x7fffffff); } }
    for i in 0..CLO_CAP { let p = iso.clo_base + i * CLO_STRIDE; let rc = rd64(p + 0); if rc != 0 && (rc & GC_MARK) != 0 { wr64(p + 0, rc & 0x7fffffff); } }
    for i in 0..ENV_CAP { let p = iso.env_base + i * ENV_STRIDE; let rc = rd64(p + 0); if rc != 0 && (rc & GC_MARK) != 0 { wr64(p + 0, rc & 0x7fffffff); } }
    for i in 0..PROM_CAP { let p = iso.prom_base + i * PROM_STRIDE; let rc = rd64(p + 0); if rc != 0 && (rc & GC_MARK) != 0 { wr64(p + 0, rc & 0x7fffffff); } }
    for i in 0..SYM_CAP { let p = iso.sym_base + i * SYM_STRIDE; let rc = rd64(p + 0); if rc != 0 && (rc & GC_MARK) != 0 { wr64(p + 0, rc & 0x7fffffff); } }
    for i in 0..STR_CAP { let p = iso.str_base + i * STR_STRIDE; let rc = rd64(p + 0); if rc != 0 && (rc & GC_MARK) != 0 { wr64(p + 0, rc & 0x7fffffff); } }
}

def gc_sweep_aux(iso: Isolate, async_base_roots: bool) noalloc -> void {
    // Objects
    for i in 0..OBJ_CAP {
        let p = iso.obj_base + i * OBJ_STRIDE;
        let rc = rd64(p + 0);
        if rc == 0 { continue; }
        if (rc & GC_MARK) != 0 { wr64(p + 0, rc & 0x7fffffff); continue; }
        let mp = obj_meta_ptr(iso, i);
        let pp = rd64(mp + 16);
        while pp >= 0 {
            let nxt = rd64(iso.prop_base + pp * PROP_STRIDE + 40);
            prop_free(iso, pp);
            pp = nxt;
        }
        let sid = rd64(p + 16);
        let np = rd64(iso.shape_base + sid * SHAPE_STRIDE + 0);
        for sl in 0..np { wr64(p + 32 + sl * 8, 0); }
        wr64(p + 0, 0);
        wr64(p + 16, iso.obj_free_head);
        wr64(p + 24, 0);
        wr64(mp + 0, 0); wr64(mp + 8, 0); wr64(mp + 16, -1); wr64(mp + 24, -1);
        let ng = rd64(p + 8) + 1; if ng > 255 { ng = 1; }
        wr64(p + 8, ng);
        iso.obj_free_head = i;
        iso.obj_live--;
    }
    // Arrays
    for i in 0..ARR_CAP {
        let p = iso.arr_base + i * ARR_STRIDE;
        let rc = rd64(p + 0);
        if rc == 0 { continue; }
        if (rc & GC_MARK) != 0 { wr64(p + 0, rc & 0x7fffffff); continue; }
        let cap = rd64(p + 24);
        let off = rd64(p + 32);
        if cap > 0 { elem_free(iso, off, cap); }
        wr64(p + 0, 0);
        wr64(p + 16, iso.arr_free_head);
        wr64(p + 24, 0); wr64(p + 32, 0); wr64(p + 40, 0);
        let ng = rd64(p + 8) + 1; if ng > 255 { ng = 1; }
        wr64(p + 8, ng);
        iso.arr_free_head = i;
        iso.arr_live--;
    }
    // Strings
    for i in 0..STR_CAP {
        let p = iso.str_base + i * STR_STRIDE;
        let rc = rd64(p + 0);
        if rc == 0 { continue; }
        if (rc & GC_MARK) != 0 { wr64(p + 0, rc & 0x7fffffff); continue; }
        if rc >= STR_IMMORTAL_RC { continue; }
        let mp = str_meta_ptr(iso, i);
        let flags = rd64(mp + 16);
        if (flags & 2) != 0 { str_data_free_block(iso, rd64(mp + 0)); }
        wr64(mp + 0, -1); wr64(mp + 8, 0); wr64(mp + 16, 0); wr64(mp + 24, 0);
        wr64(p + 0, 0);
        wr64(p + 16, iso.str_free_head);
        let ng = rd64(p + 8) + 1; if ng > 255 { ng = 1; }
        wr64(p + 8, ng);
        iso.str_free_head = i;
        iso.str_live--;
    }
    // Closures
    for i in 0..CLO_CAP {
        let p = iso.clo_base + i * CLO_STRIDE;
        let rc = rd64(p + 0);
        if rc == 0 { continue; }
        if (rc & GC_MARK) != 0 { wr64(p + 0, rc & 0x7fffffff); continue; }
        wr64(p + 0, 0);
        wr64(p + 24, 0); wr64(p + 32, 0); wr64(p + 48, 0); wr64(p + 56, 0); wr64(p + 64, 0); wr64(p + 72, 0);
        wr64(p + 40, 0);
        wr64(p + 16, iso.clo_free_head);
        let ng = rd64(p + 8) + 1; if ng > 255 { ng = 1; }
        wr64(p + 8, ng);
        iso.clo_free_head = i;
        iso.clo_live--;
    }
    // Environments
    for i in 0..ENV_CAP {
        let p = iso.env_base + i * ENV_STRIDE;
        let rc = rd64(p + 0);
        if rc == 0 { continue; }
        if (rc & GC_MARK) != 0 { wr64(p + 0, rc & 0x7fffffff); continue; }
        wr64(p + 0, 0);
        wr64(p + 24, 0);
        for sl in 0..ENV_SLOTS { wr64(p + 32 + sl * 8, 0); }
        wr64(p + 16, iso.env_free_head);
        let ng = rd64(p + 8) + 1; if ng > 255 { ng = 1; }
        wr64(p + 8, ng);
        iso.env_free_head = i;
        iso.env_live--;
    }
    // Promises
    for i in 0..PROM_CAP {
        let p = iso.prom_base + i * PROM_STRIDE;
        let rc = rd64(p + 0);
        if rc == 0 { continue; }
        if (rc & GC_MARK) != 0 { wr64(p + 0, rc & 0x7fffffff); continue; }
        let r = rd64(p + 32);
        while r >= 0 {
            let nxt = rd64(iso.react_base + r * REACT_STRIDE + 8);
            free_react(iso, r);
            r = nxt;
        }
        wr64(p + 0, 0); wr64(p + 24, 0); wr64(p + 32, -1); wr64(p + 40, -1);
        wr64(p + 48, 0);
        wr64(p + 64, 0); wr64(p + 72, 0);
        wr64(p + 16, iso.prom_free_head);
        let ng = rd64(p + 8) + 1; if ng > 255 { ng = 1; }
        wr64(p + 8, ng);
        iso.prom_free_head = i;
        iso.prom_live--;
    }
    // Symbols
    for i in 0..SYM_CAP {
        let p = iso.sym_base + i * SYM_STRIDE;
        let rc = rd64(p + 0);
        if rc == 0 { continue; }
        if (rc & GC_MARK) != 0 { wr64(p + 0, rc & 0x7fffffff); continue; }
        wr64(p + 0, 0); wr64(p + 24, 0);
        wr64(p + 16, iso.sym_free_head);
        let ng = rd64(p + 8) + 1; if ng > 255 { ng = 1; }
        wr64(p + 8, ng);
        iso.sym_free_head = i;
        iso.sym_live--;
    }
}

def gc_mark_common_roots(iso: Isolate) noalloc -> void {
    GC_SP = 0; GC_OVERFLOW = false;
    for i in 0..INTR_CAP { gc_enqueue(iso, rd64(iso.intr_base + i * 8)); }
    for i in 0..iso.const_len { gc_enqueue(iso, rd64(iso.const_base + i * 8)); }
    if iso.has_exc { gc_enqueue(iso, iso.pending_exc); }
    // microtask queue roots
    let mcount = iso.micro_count;
    let mi = iso.micro_head;
    for k in 0..mcount {
        let mp = iso.micro_base + mi * MICRO_STRIDE;
        gc_enqueue(iso, rd64(mp + 16));
        let ridx = rd64(mp + 24);
        if ridx >= 0 && ridx < REACT_CAP {
            let rp = iso.react_base + ridx * REACT_STRIDE;
            gc_enqueue(iso, rd64(rp + 16));
            gc_enqueue(iso, rd64(rp + 24));
            gc_enqueue(iso, rd64(rp + 32));
        }
        mi = (mi + 1) & (MICRO_CAP - 1);
    }
    // Async frames are conservatively rooted (their values must stay live while suspended).
    for i in 0..ASYNC_CAP {
        let p = iso.async_base + i * ASYNC_STRIDE;
        if rd64(p + 0) == 0 { continue; }
        gc_enqueue(iso, rd64(p + 8));
        gc_enqueue(iso, rd64(p + 16));
        gc_enqueue(iso, rd64(p + 576));
        gc_enqueue(iso, rd64(p + 584));
        for r in 0..FRAME_REGS { gc_enqueue(iso, rd64(p + 64 + r * 8)); }
    }
    // Generator frames are conservatively rooted as well.
    for i in 0..GEN_CAP {
        let p = iso.gen_base + i * GEN_STRIDE;
        if rd64(p + 0) == 0 { continue; }
        gc_enqueue(iso, rd64(p + 24));
        gc_enqueue(iso, rd64(p + 32));
        gc_enqueue(iso, rd64(p + 56));
        gc_enqueue(iso, rd64(p + 80));
        gc_enqueue(iso, rd64(p + 96));
        for r in 0..FRAME_REGS { gc_enqueue(iso, rd64(p + 128 + r * 8)); }
    }
}

def gc_finish(iso: Isolate) noalloc -> void {
    gc_drain(iso);
    if GC_OVERFLOW { gc_clear_marks(iso); return; }
    gc_sweep_aux(iso, true);
}

def gc_sweep(iso: Isolate, keep: long) noalloc -> void {
    gc_mark_common_roots(iso);
    gc_enqueue(iso, keep);
    gc_finish(iso);
}

def gc_sweep_active(iso: Isolate, depth: long, frame_ptr: long, cur_env: long, cur_this: long, cur_clo: long) noalloc -> void {
    gc_mark_common_roots(iso);
    let maxd = depth;
    if maxd < 0 { maxd = 0; }
    if maxd >= MAX_DEPTH { maxd = MAX_DEPTH - 1; }
    for d in 0..(maxd + 1) {
        let base = iso.reg_base + d * FRAME_STRIDE;
        for r in 0..FRAME_REGS { gc_enqueue(iso, rd64(base + r * 8)); }
    }
    for d in 0..maxd {
        let meta = iso.frame_base + d * FRAME_META_STRIDE;
        gc_enqueue(iso, rd64(meta + 24));
        gc_enqueue(iso, rd64(meta + 48));
        gc_enqueue(iso, rd64(meta + 56));
        gc_enqueue(iso, rd64(meta + 72));
    }
    gc_enqueue(iso, cur_env);
    gc_enqueue(iso, cur_this);
    gc_enqueue(iso, cur_clo);
    gc_finish(iso);
}

def debug_set_hook(iso: Isolate, h: long) noalloc -> void {
    if iso.debug_hook != 0 && iso.debug_hook != h { release_val(iso, iso.debug_hook); }
    if h != 0 { retain_val(iso, h); }
    iso.debug_hook = h;
}

def debug_set_flags(iso: Isolate, f: long) noalloc -> void {
    iso.debug_flags = f;
}
