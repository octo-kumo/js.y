// src/value.y — NaN-boxed 64-bit JSValue with IEEE-754 doubles, tagged integers,
// booleans, null/undefined, symbols, BigInt, slab handles and JS coercions.
//
// Representation:
//   * Any value whose top 16 bits are a quiet-NaN tag range carries a tag.
//   * Non-negative integer values up to MAX_SAFE_INT are kept as raw longs
//     (the fast path inherited from the Phase 1 engine).
//   * All other numeric values are raw IEEE-754 binary64 bit patterns.
//   * Canonical JS NaN uses TAG_NAN so it never aliases a tag.
//   * Slab handles pack (gen:u8 << 24) | (idx:u24) in the low 32 bits.

import std.math as math;

export {
    QNAN_BASE, TAG_MASK, PAYLOAD32, MAX_SAFE_INT, INT32_MIN, INT32_MAX,
    TAG_ENV, TAG_INT, TAG_BOOL, TAG_NULL, TAG_UNDEF, TAG_OBJ, TAG_HOST, TAG_CLOSURE,
    TAG_STR, TAG_ARR, TAG_PROMISE, TAG_SYMBOL, TAG_BIGINT, TAG_TYPED_ARR,
    TAG_TDZ, TAG_NAN,
    js_int, js_is_int, js_as_int, js_from_int, js_number, js_is_number, js_is_double,
    js_is_raw_int, js_is_tagged, js_to_f64, js_nan, js_is_nan, js_inf, js_is_inf,
    js_neg_zero, js_is_neg_zero,
    js_bool, js_is_bool, js_as_bool,
    js_null, js_is_null,
    js_undef, js_is_undef,
    js_tdz, js_is_tdz,
    js_handle, js_is_handle, js_handle_idx, js_handle_gen,
    js_symbol, js_is_symbol, js_symbol_idx, js_symbol_gen,
    js_bigint, js_is_bigint, js_bigint_idx, js_bigint_gen,
    js_typed, js_is_typed, js_typed_idx, js_typed_gen,
    js_is_truthy, js_primitive_truthy,
    js_to_int32, js_to_uint32, js_double_bits
};

const QNAN_BASE   = 0x7ff8000000000000;
const TAG_MASK    = 0xffff000000000000;
const PAYLOAD32   = 0x00000000ffffffff;
const MAX_SAFE_INT = 9007199254740991;
const INT32_MIN   = -2147483648;
const INT32_MAX   = 2147483647;

const TAG_ENV     = 0x7ff8000000000000;
const TAG_INT     = 0x7ff9000000000000;
const TAG_BOOL    = 0x7ffa000000000000;
const TAG_NULL    = 0x7ffb000000000000;
const TAG_UNDEF   = 0x7ffc000000000000;
const TAG_OBJ     = 0x7ffd000000000000;
const TAG_HOST    = 0x7ffe000000000000;
const TAG_CLOSURE = 0x7fff000000000000;
const TAG_STR     = -2251799813685248; // 0xfff8000000000000
const TAG_ARR     = -1970324836974592; // 0xfff9000000000000
const TAG_PROMISE = -1688849860263936; // 0xfffa000000000000
const TAG_SYMBOL  = -1407374883553280; // 0xfffb000000000000
const TAG_BIGINT  = -1125899906842624; // 0xfffc000000000000
const TAG_TYPED_ARR = -844424930131968; // 0xfffd000000000000
const TAG_TDZ     = -562949953421312;  // 0xfffe000000000000
const TAG_NAN     = -281474976710656;  // 0xffff000000000000

def js_int(v: long) noalloc -> long { TAG_INT | (v & PAYLOAD32) }
def js_is_int(v: long) noalloc -> bool {
    if (v & TAG_MASK) == TAG_INT { return true }
    v >= 0 && v <= MAX_SAFE_INT
}
def js_as_int(v: long) noalloc -> long {
    if (v & TAG_MASK) == TAG_INT {
        let x = v & PAYLOAD32;
        return (x & 0x80000000) != 0 ? (x | -4294967296) : x
    }
    v
}

def js_is_tagged(v: long) noalloc -> bool {
    let t = (v >> 48) & 0xffff;
    (t >= 0x7ff8 && t <= 0x7fff) || t >= 0xfff8
}

def js_is_raw_int(v: long) noalloc -> bool {
    v >= 0 && v <= MAX_SAFE_INT
}

def js_number(f: float) noalloc -> long {
    if math.is_nan(f) { return TAG_NAN }
    if !math.is_finite(f) { return math.fbits(f) }
    // +0 canonicalises to raw integer 0; -0 keeps its sign bit.
    if f == 0.0 {
        let b = math.fbits(f);
        return (b < 0) ? b : 0
    }
    if f > 0.0 && f <= 9007199254740991.0 && math.floor(f) == f {
        return f as long
    }
    if f >= -2147483648.0 && f <= 2147483647.0 && math.floor(f) == f {
        return js_int(f as long)
    }
    math.fbits(f)
}

def js_from_int(n: long) noalloc -> long {
    if n >= 0 && n <= MAX_SAFE_INT { return n }
    if n >= INT32_MIN && n <= INT32_MAX { return js_int(n) }
    js_number(n as float)
}

def js_double_bits(f: float) noalloc -> long { math.fbits(f) }

def js_is_number(v: long) noalloc -> bool {
    if js_is_tagged(v) {
        return (v & TAG_MASK) == TAG_INT || v == TAG_NAN
    }
    // Raw values are either raw safe integers or raw binary64 bits.
    return true
}

def js_is_double(v: long) noalloc -> bool {
    if v == TAG_NAN { return true }
    if js_is_tagged(v) { return false }
    return !(v >= 0 && v <= MAX_SAFE_INT)
}

def js_to_f64(v: long) noalloc -> float {
    if js_is_tagged(v) {
        if v == TAG_NAN { return 0.0 / 0.0 }
        if (v & TAG_MASK) == TAG_INT { return js_as_int(v) as float }
        if v == TAG_NULL { return 0.0 }
        if v == TAG_UNDEF { return 0.0 / 0.0 }
        if (v & TAG_MASK) == TAG_BOOL { return (v & 1) != 0 ? 1.0 : 0.0 }
        return 0.0 / 0.0
    }
    if v >= 0 && v <= MAX_SAFE_INT { return v as float }
    math.bitsf(v)
}

def js_nan() noalloc -> long { TAG_NAN }
def js_is_nan(v: long) noalloc -> bool { v == TAG_NAN || (js_is_double(v) && math.is_nan(math.bitsf(v))) }
def js_inf(neg: bool) noalloc -> long { neg ? math.fbits(0.0 - (1.0 / 0.0)) : math.fbits(1.0 / 0.0) }
def js_is_inf(v: long) noalloc -> bool {
    if js_is_double(v) { return math.is_inf(math.bitsf(v)) }
    false
}
def js_neg_zero() noalloc -> long { math.fbits(-0.0) }
def js_is_neg_zero(v: long) noalloc -> bool {
    js_is_double(v) && (v < 0) && math.bitsf(v) == 0.0
}

def js_bool(b: bool) noalloc -> long { TAG_BOOL | (b ? 1 : 0) }
def js_is_bool(v: long) noalloc -> bool { (v & TAG_MASK) == TAG_BOOL }
def js_as_bool(v: long) noalloc -> bool { (v & 1) != 0 }

def js_null() noalloc -> long { TAG_NULL }
def js_is_null(v: long) noalloc -> bool { v == TAG_NULL }

def js_undef() noalloc -> long { TAG_UNDEF }
def js_is_undef(v: long) noalloc -> bool { v == TAG_UNDEF }

def js_tdz() noalloc -> long { TAG_TDZ }
def js_is_tdz(v: long) noalloc -> bool { v == TAG_TDZ }

// Generational handle packed in low 32 bits: (gen: u8 << 24) | (idx: u24)
def js_handle(tag: long, idx: long, gen: long) noalloc -> long {
    tag | ((gen & 255) << 24) | (idx & 0xffffff)
}
def js_is_handle(v: long, tag: long) noalloc -> bool { (v & TAG_MASK) == tag }
def js_handle_idx(v: long) noalloc -> long { v & 0xffffff }
def js_handle_gen(v: long) noalloc -> long { (v >> 24) & 255 }

def js_symbol(idx: long, gen: long) noalloc -> long { js_handle(TAG_SYMBOL, idx, gen) }
def js_is_symbol(v: long) noalloc -> bool { js_is_handle(v, TAG_SYMBOL) }
def js_symbol_idx(v: long) noalloc -> long { js_handle_idx(v) }
def js_symbol_gen(v: long) noalloc -> long { js_handle_gen(v) }

def js_bigint(idx: long, gen: long) noalloc -> long { js_handle(TAG_BIGINT, idx, gen) }
def js_is_bigint(v: long) noalloc -> bool { js_is_handle(v, TAG_BIGINT) }
def js_bigint_idx(v: long) noalloc -> long { js_handle_idx(v) }
def js_bigint_gen(v: long) noalloc -> long { js_handle_gen(v) }

def js_typed(idx: long, gen: long) noalloc -> long { js_handle(TAG_TYPED_ARR, idx, gen) }
def js_is_typed(v: long) noalloc -> bool { js_is_handle(v, TAG_TYPED_ARR) }
def js_typed_idx(v: long) noalloc -> long { js_handle_idx(v) }
def js_typed_gen(v: long) noalloc -> long { js_handle_gen(v) }

def js_primitive_truthy(v: long) noalloc -> bool {
    if js_is_tagged(v) {
        if v == TAG_NULL || v == TAG_UNDEF || v == TAG_TDZ { return false }
        if (v & TAG_MASK) == TAG_BOOL { return js_as_bool(v) }
        if (v & TAG_MASK) == TAG_INT { return js_as_int(v) != 0 }
        if v == TAG_NAN { return false }
        return true
    }
    if v >= 0 && v <= MAX_SAFE_INT { return v != 0 }
    let f = math.bitsf(v);
    f != 0.0 && !math.is_nan(f)
}

def js_is_truthy(v: long) noalloc -> bool { js_primitive_truthy(v) }

// ECMAScript ToInt32 / ToUint32 on numeric JS values.
def js_to_int32(v: long) noalloc -> long {
    let f = js_to_f64(v);
    if math.is_nan(f) || !math.is_finite(f) { return 0 }
    let n = math.trunc(f) as long;
    n = n & 0xffffffff;
    (n & 0x80000000) != 0 ? (n | -4294967296) : n
}

def js_to_uint32(v: long) noalloc -> long {
    js_to_int32(v) & 0xffffffff
}
