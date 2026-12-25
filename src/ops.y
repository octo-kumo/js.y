// src/ops.y — Zero-allocation ECMAScript value coercions and operators shared by
// the interpreter and builtins. All numeric values follow value.y's NaN-boxing
// (raw safe integers or raw binary64 bits, with TAG_INT for small negatives).

import value;
import bigint;
import isolate;
import std.math as math;

export {
    to_boolean, to_number, to_string, to_primitive, inc, dec, to_int32, to_uint32,
    strict_eq, loose_eq, cmp_lt, cmp_le, cmp_gt, cmp_ge, string_cmp,
    num_add, num_sub, num_mul, num_div, num_mod, num_pow, num_neg,
    bit_and, bit_or, bit_xor, bit_not, bit_shl, bit_shr, bit_ushr,
    type_of, is_callable, is_object_like, op_key, key_to_string_value,
    parse_number_string, format_number_to_slab, format_number_len, parse_decimal_range, format_double,
    num_is_int_like
};

let NBUF: [byte; 160] = [0; 160];
let TBUF: [byte; 32] = [0; 32];
let EBUF: [byte; 16] = [0; 16];
let DBUF: [byte; 24] = [0; 24];
let TPOS = 0;

def nbuf_put(c: long) noalloc -> void {
    if TPOS < 160 { NBUF[TPOS] = c as byte; TPOS++; }
}

def nbuf_put_range(s: str) noalloc -> void {
    for i in 0..len(s) { nbuf_put(s[i] as long); }
}

def ui_digits(v: long) noalloc -> void {
    if v == 0 { nbuf_put(48); return; }
    let start = TPOS;
    let x = v;
    while x > 0 {
        let d = x % 10;
        nbuf_put(48 + d);
        x = x / 10;
    }
    let i = start;
    let j = TPOS - 1;
    while i < j {
        let t = NBUF[i] as long;
        NBUF[i] = NBUF[j];
        NBUF[j] = t as byte;
        i++; j--;
    }
}

def pow10(e: long) noalloc -> float {
    math.pow(10.0, e as float)
}

// Parse an ASCII decimal (without sign) from source range into f64.
def parse_decimal_range(addr: long, n: long, start: long, end: long) noalloc -> float {
    let i = start;
    let mant = 0;
    let digits = 0;
    let frac = 0;
    let exp = 0;
    let exp_neg = false;
    let seen_dot = false;
    let seen_exp = false;
    while i < end {
        let c = isolate.rd8(addr + i);
        if c >= 48 && c <= 57 {
            if seen_exp {
                exp = exp * 10 + (c - 48);
            } else {
                if seen_dot { frac++; }
                if digits == 0 && c == 48 {
                    // leading zero: no significant digit yet
                } else if digits < 18 {
                    mant = mant * 10 + (c - 48);
                    digits++;
                } else {
                    // additional significant digit: adjust scale instead
                    frac--;
                }
            }
            i++;
        } else if c == 46 && !seen_dot && !seen_exp {
            seen_dot = true;
            i++;
        } else if (c == 101 || c == 69) && !seen_exp {
            seen_exp = true;
            i++;
            if i < end {
                if isolate.rd8(addr + i) == 45 { exp_neg = true; i++; }
                else if isolate.rd8(addr + i) == 43 { i++; }
            }
        } else {
            i++;
        }
    }
    if digits == 0 { return 0.0 }
    let scale = (exp_neg ? 0 - exp : exp) - frac;
    let v = mant as float;
    if scale > 0 {
        v = v * pow10(scale);
    } else if scale < 0 {
        v = v / pow10(0 - scale);
    }
    v
}

def format_double(f: float) noalloc -> void {
    TPOS = 0;
    if math.is_nan(f) { nbuf_put_range("NaN"); return; }
    if !math.is_finite(f) {
        if f < 0.0 { nbuf_put(45); }
        nbuf_put_range("Infinity");
        return;
    }
    if f == 0.0 { nbuf_put(48); return; }
    let neg = f < 0.0;
    let absf = neg ? 0.0 - f : f;
    if neg { nbuf_put(45); }
    // Integer-valued values <= 2^53 format exactly via integer digits.
    if absf <= 9007199254740991.0 && math.floor(absf) == absf {
        ui_digits(absf as long);
        return;
    }
    // Find shortest round-tripping significant-digit count.
    let e = math.floor(math.log10(absf)) as long;
    let p = 1;
    let found = false;
    let best_digits = 0;
    let best_p = 0;
    let best_e = e;
    while p <= 17 && !found {
        let scale_exp = e - (p - 1);
        let scaled = absf / pow10(scale_exp);
        let rounded = math.floor(scaled + 0.5) as long;
        let ee = e;
        let plen = p;
        // Rounding may carry into an extra digit.
        let limit = pow10(p) as long;
        if rounded >= limit && p < 17 {
            rounded = rounded / 10;
            ee = e + 1;
        }
        if rounded >= limit { rounded = rounded / 10; ee = e + 1; }
        // Render candidate and test round-trip.
        let sdigits = rounded;
        // render via temp integer to NBUF directly after sign? Build candidate separately.
        let save = TPOS;
        // Scientific candidate is easiest to parse back reliably.
        let tlen = 0;
        let dtmp = sdigits;
        while dtmp > 0 && tlen < 32 {
            TBUF[tlen] = (48 + (dtmp % 10)) as byte;
            dtmp = dtmp / 10;
            tlen++;
        }
        if tlen == 0 { TBUF[0] = 48; tlen = 1; }
        let bt = tlen;
        nbuf_put(TBUF[bt - 1] as long);
        if plen > 1 { nbuf_put(46); }
        let m = 1;
        while m < plen {
            let pos = bt - 1 - m;
            if pos >= 0 { nbuf_put(TBUF[pos] as long); } else { nbuf_put(48); }
            m++;
        }
        let exp10 = ee;
        nbuf_put(101);
        if exp10 < 0 { nbuf_put(45); exp10 = -exp10; } else { nbuf_put(43); }
        let elen = 0;
        if exp10 == 0 { EBUF[0] = 48; elen = 1; }
        else {
            let ex = exp10;
            while ex > 0 { EBUF[elen] = (48 + (ex % 10)) as byte; ex = ex / 10; elen++; }
        }
        let ei = elen - 1;
        while ei >= 0 { nbuf_put(EBUF[ei] as long); ei--; }
        // parse candidate back (without sign; absf positive)
        let parsed = parse_decimal_range(ptr_addr(&NBUF[0]), TPOS, 0, TPOS);
        if parsed == absf || p == 17 {
            best_digits = rounded;
            best_p = plen;
            best_e = ee;
            found = true;
        }
        TPOS = save;
        p++;
    }
    // Re-render shortest representation using best_digits/best_e/best_p.
    let digits_len = count_digits_local(best_digits);
    // Extract digits into a small local array.
    let x = best_digits;
    let k = digits_len - 1;
    while k >= 0 { TBUF[k] = (48 + (x % 10)) as byte; x = x / 10; k--; }
    // If digits_len < best_p, pad trailing zeros (p represents significant digits).
    let p2 = best_p;
    if digits_len > p2 { p2 = digits_len; }
    let ex = best_e;
    if ex >= -6 && ex < 21 {
        if ex >= 0 {
            let int_digits = ex + 1;
            if int_digits >= p2 {
                for j in 0..p2 { nbuf_put(TBUF[j] as long); }
                for j in p2..int_digits { nbuf_put(48); }
            } else {
                for j in 0..int_digits { nbuf_put(TBUF[j] as long); }
                nbuf_put(46);
                for j in int_digits..p2 { nbuf_put(TBUF[j] as long); }
            }
        } else {
            nbuf_put(48);
            nbuf_put(46);
            for j in 0..(-ex - 1) { nbuf_put(48); }
            for j in 0..p2 { nbuf_put(TBUF[j] as long); }
        }
    } else {
        nbuf_put(TBUF[0] as long);
        if p2 > 1 {
            nbuf_put(46);
            for j in 1..p2 { nbuf_put(TBUF[j] as long); }
        }
        nbuf_put(101);
        if ex < 0 { nbuf_put(45); ex = -ex; } else { nbuf_put(43); }
        nbuf_put_int_dec(ex);
    }
}

def count_digits_local(v: long) noalloc -> long {
    if v == 0 { return 1 }
    let n = 0;
    let x = v;
    while x > 0 { n++; x = x / 10; }
    n
}

def nbuf_put_int_dec(v: long) noalloc -> void {
    if v == 0 { nbuf_put(48); return; }
    let n = 0;
    let x = v;
    while x > 0 { DBUF[n] = (48 + (x % 10)) as byte; x = x / 10; n++; }
    let i = n - 1;
    while i >= 0 { nbuf_put(DBUF[i] as long); i--; }
}

def format_number_to_slab(iso: isolate.Isolate, v: long) noalloc -> long {
    if value.js_is_int(v) {
        let n = value.js_as_int(v);
        TPOS = 0;
        if n < 0 { nbuf_put(45); n = 0 - n; }
        ui_digits(n);
        return isolate.alloc_str_raw(iso, ptr_addr(&NBUF[0]), TPOS, false)
    }
    if v == value.TAG_NAN { TPOS = 0; nbuf_put_range("NaN"); return isolate.alloc_str_raw(iso, ptr_addr(&NBUF[0]), TPOS, false) }
    if value.js_is_double(v) {
        let f = math.bitsf(v);
        format_double(f);
        return isolate.alloc_str_raw(iso, ptr_addr(&NBUF[0]), TPOS, false)
    }
    // bool / null / undefined / symbol / bigint fallback
    if value.js_is_bool(v) {
        let s = value.js_as_bool(v) ? "true" : "false";
        return isolate.alloc_str_from_y(iso, s, false)
    }
    if value.js_is_null(v) { return isolate.alloc_str_from_y(iso, "null", false) }
    if value.js_is_undef(v) { return isolate.alloc_str_from_y(iso, "undefined", false) }
    if value.js_is_symbol(v) {
        let desc = isolate.sym_desc(iso, v);
        if desc == 0 { return isolate.alloc_str_from_y(iso, "Symbol()", false) }
        let prefix = isolate.alloc_str_from_y(iso, "Symbol(", false);
        let mid = isolate.str_concat(iso, prefix, desc);
        isolate.release_str(iso, prefix);
        let close = isolate.alloc_str_from_y(iso, ")", false);
        let res = isolate.str_concat(iso, mid, close);
        isolate.release_str(iso, mid);
        isolate.release_str(iso, close);
        return res
    }
    isolate.alloc_str_from_y(iso, "NaN", false)
}

def format_number_len() noalloc -> long { TPOS }

def trim_ws(c: long) noalloc -> bool { c == 32 || c == 9 || c == 10 || c == 13 || c == 11 || c == 12 }

def parse_number_string(iso: isolate.Isolate, sh: long) noalloc -> float {
    if !isolate.str_alive(iso, sh) { return 0.0 / 0.0 }
    let n = isolate.str_byte_len(iso, sh);
    let da = isolate.str_data_addr(iso, sh);
    let s = 0;
    let e = n;
    while s < e && trim_ws(isolate.rd8(da + s)) { s++; }
    while e > s && trim_ws(isolate.rd8(da + e - 1)) { e--; }
    if s == e { return 0.0 }
    let neg = false;
    if isolate.rd8(da + s) == 45 { neg = true; s++; }
    else if isolate.rd8(da + s) == 43 { s++; }
    if s >= e { return 0.0 / 0.0 }
    // Hex / binary / octal
    if s + 1 < e && isolate.rd8(da + s) == 48 {
        let c1 = isolate.rd8(da + s + 1);
        if c1 == 120 || c1 == 88 || c1 == 98 || c1 == 66 || c1 == 111 || c1 == 79 {
            let base = (c1 == 120 || c1 == 88) ? 16 : ((c1 == 98 || c1 == 66) ? 2 : 8);
            let i = s + 2;
            let acc = 0.0;
            let any = false;
            while i < e {
                let c = isolate.rd8(da + i);
                let dv = -1;
                if c >= 48 && c <= 57 { dv = c - 48; }
                else if c >= 65 && c <= 70 { dv = c - 55; }
                else if c >= 97 && c <= 102 { dv = c - 87; }
                if dv < 0 || dv >= base { return 0.0 / 0.0 }
                acc = acc * (base as float) + (dv as float);
                any = true;
                i++;
            }
            if !any { return 0.0 / 0.0 }
            return neg ? 0.0 - acc : acc
        }
    }
    // Infinity
    if e - s == 8 && isolate.rd8(da + s) == 73 {
        let ok = true;
        let infs = "Infinity";
        for i in 0..8 { if isolate.rd8(da + s + i) != (infs[i] as long) { ok = false; break; } }
        if ok { return neg ? 0.0 - (1.0 / 0.0) : (1.0 / 0.0) }
    }
    // Validate decimal syntax strictly.
    let i = s;
    let digits = 0;
    let seen_dot = false;
    let seen_exp = false;
    while i < e {
        let c = isolate.rd8(da + i);
        if c >= 48 && c <= 57 { digits++; i++; }
        else if c == 46 && !seen_dot && !seen_exp { seen_dot = true; i++; }
        else if (c == 101 || c == 69) && !seen_exp && digits > 0 {
            seen_exp = true; i++;
            if i < e && (isolate.rd8(da + i) == 43 || isolate.rd8(da + i) == 45) { i++; }
            let ed = 0;
            while i < e && isolate.rd8(da + i) >= 48 && isolate.rd8(da + i) <= 57 { ed++; i++; }
            if ed == 0 { return 0.0 / 0.0 }
        } else { return 0.0 / 0.0 }
    }
    if digits == 0 { return 0.0 / 0.0 }
    let v = parse_decimal_range(da, n, s, e);
    neg ? 0.0 - v : v
}

def op_raise(iso: isolate.Isolate, kind: long, msg: str) noalloc -> void {
    let e = isolate.alloc_error_cstr(iso, kind, msg);
    iso.pending_exc = e;
    iso.has_exc = true;
}

def inc(iso: isolate.Isolate, a: long) noalloc -> long {
    if value.js_is_bigint(a) {
        let one = bigint.from_long(iso, 1);
        if iso.has_exc { return 0 }
        let r = bigint.add(iso, a, one);
        isolate.release_val(iso, one);
        return r
    }
    return num_add(iso, a, value.js_from_int(1))
}

def dec(iso: isolate.Isolate, a: long) noalloc -> long {
    if value.js_is_bigint(a) {
        let one = bigint.from_long(iso, 1);
        if iso.has_exc { return 0 }
        let r = bigint.sub(iso, a, one);
        isolate.release_val(iso, one);
        return r
    }
    return num_sub(iso, a, value.js_from_int(1))
}

def to_number(iso: isolate.Isolate, v: long) noalloc -> long {
    if value.js_is_int(v) { return v }
    if v == value.TAG_NAN { return v }
    if value.js_is_double(v) { return v }
    if value.js_is_bool(v) { return value.js_number(value.js_as_bool(v) ? 1.0 : 0.0) }
    if value.js_is_null(v) { return 0 }
    if value.js_is_undef(v) { return value.TAG_NAN }
    if value.js_is_handle(v, value.TAG_STR) {
        let f = parse_number_string(iso, v);
        return value.js_number(f)
    }
    if value.js_is_symbol(v) { op_raise(iso, 1, "Cannot convert a Symbol value to a number"); return value.TAG_NAN }
    if value.js_is_bigint(v) { op_raise(iso, 1, "Cannot convert a BigInt value to a number"); return value.TAG_NAN }
    // Objects: VM should call ToPrimitive first. Default hint number -> NaN.
    value.TAG_NAN
}

def to_boolean(iso: isolate.Isolate, v: long) noalloc -> bool {
    if value.js_is_handle(v, value.TAG_STR) {
        return isolate.str_alive(iso, v) && isolate.str_u16_len(iso, v) != 0
    }
    if value.js_is_symbol(v) { return true }
    if value.js_is_bigint(v) { return !bigint.is_zero(iso, v) }
    if value.js_is_handle(v, value.TAG_OBJ) || value.js_is_handle(v, value.TAG_ARR)
        || value.js_is_handle(v, value.TAG_CLOSURE) || value.js_is_handle(v, value.TAG_PROMISE) {
        return true
    }
    value.js_primitive_truthy(v)
}

def to_string(iso: isolate.Isolate, v: long) noalloc -> long {
    if value.js_is_handle(v, value.TAG_STR) {
        if isolate.str_alive(iso, v) { return v }
        return isolate.alloc_str_from_y(iso, "", false)
    }
    if value.js_is_int(v) || value.TAG_NAN == v || value.js_is_double(v) {
        return format_number_to_slab(iso, v)
    }
    if value.js_is_bool(v) {
        return isolate.alloc_str_from_y(iso, value.js_as_bool(v) ? "true" : "false", false)
    }
    if value.js_is_null(v) { return isolate.alloc_str_from_y(iso, "null", false) }
    if value.js_is_undef(v) || value.js_is_tdz(v) { return isolate.alloc_str_from_y(iso, "undefined", false) }
    if value.js_is_symbol(v) {
        op_raise(iso, 1, "Cannot convert a Symbol value to a string");
        return isolate.alloc_str_from_y(iso, "Symbol()", true)
    }
    if value.js_is_bigint(v) { return bigint.to_string(iso, v) }
    if value.js_is_handle(v, value.TAG_ARR) {
        // Array.prototype.toString -> join(",")
        let n = isolate.arr_len(iso, v);
        if n <= 0 { return isolate.alloc_str_from_y(iso, "", false) }
        let acc = isolate.alloc_str_from_y(iso, "", false);
        for i in 0..n {
            if i > 0 {
                let comma = isolate.alloc_str_from_y(iso, ",", false);
                let t = isolate.str_concat(iso, acc, comma);
                isolate.release_str(iso, comma);
                isolate.release_str(iso, acc);
                acc = t;
            }
            let ev = isolate.arr_get(iso, v, i);
            if ev == value.js_undef() || value.js_is_null(ev) { continue; }
            let s = to_string(iso, ev);
            let t2 = isolate.str_concat(iso, acc, s);
            isolate.release_str(iso, acc);
            isolate.release_str(iso, s);
            acc = t2;
        }
        return acc
    }
    isolate.alloc_str_from_y(iso, "[object Object]", false)
}

def to_primitive(iso: isolate.Isolate, v: long, hint: long) noalloc -> long {
    // hint: 0 default, 1 number, 2 string
    if value.js_is_handle(v, value.TAG_ARR) {
        if hint == 1 {
            // valueOf returns the array itself; fall through to toString
        }
        return to_string(iso, v)
    }
    if value.js_is_handle(v, value.TAG_STR) || value.js_is_symbol(v) || value.js_is_bigint(v)
        || value.js_is_int(v) || value.TAG_NAN == v || value.js_is_double(v)
        || value.js_is_bool(v) || value.js_is_null(v) || value.js_is_undef(v) {
        return v
    }
    // Objects/closures: VM handles user valueOf/toString; fallback string.
    to_string(iso, v)
}

def to_int32(iso: isolate.Isolate, v: long) noalloc -> long {
    let n = to_number(iso, v);
    if value.js_is_int(n) { return value.js_as_int(n) & 0xffffffff }
    let f = value.js_to_f64(n);
    if math.is_nan(f) || !math.is_finite(f) { return 0 }
    let l = math.trunc(f) as long;
    l & 0xffffffff
}

def to_uint32(iso: isolate.Isolate, v: long) noalloc -> long {
    to_int32(iso, v) & 0xffffffff
}

def numeric_f64(v: long) noalloc -> float {
    if value.js_is_int(v) { return value.js_as_int(v) as float }
    if v == value.TAG_NAN { return 0.0 / 0.0 }
    if value.js_is_double(v) { return math.bitsf(v) }
    0.0
}

def strict_eq(iso: isolate.Isolate, a: long, b: long) noalloc -> bool {
    if a == b {
        // NaN is a fixed tag and must compare unequal to itself.
        if a == value.TAG_NAN { return false }
        if value.js_is_handle(a, value.TAG_STR) { return isolate.str_eq(iso, a, b) }
        return true
    }
    if value.js_is_handle(a, value.TAG_STR) && value.js_is_handle(b, value.TAG_STR) {
        return isolate.str_eq(iso, a, b)
    }
    let an = value.js_is_number(a);
    let bn = value.js_is_number(b);
    if an && bn {
        let fa = numeric_f64(a);
        let fb = numeric_f64(b);
        if math.is_nan(fa) || math.is_nan(fb) { return false }
        return fa == fb
    }
    if value.js_is_bool(a) && value.js_is_bool(b) { return value.js_as_bool(a) == value.js_as_bool(b) }
    if value.js_is_null(a) || value.js_is_null(b) { return false }
    if value.js_is_undef(a) || value.js_is_undef(b) { return false }
    if value.js_is_symbol(a) && value.js_is_symbol(b) { return a == b }
    if value.js_is_bigint(a) && value.js_is_bigint(b) { return bigint.equals(iso, a, b) }
    false
}

def loose_eq(iso: isolate.Isolate, a: long, b: long) noalloc -> bool {
    if strict_eq(iso, a, b) { return true }
    if (value.js_is_null(a) && value.js_is_undef(b)) || (value.js_is_undef(a) && value.js_is_null(b)) { return true }
    if value.js_is_number(a) && value.js_is_handle(b, value.TAG_STR) {
        let nb = to_number(iso, b);
        return strict_eq(iso, a, nb)
    }
    if value.js_is_handle(a, value.TAG_STR) && value.js_is_number(b) {
        let na = to_number(iso, a);
        return strict_eq(iso, na, b)
    }
    if value.js_is_bool(a) { return loose_eq(iso, to_number(iso, a), b) }
    if value.js_is_bool(b) { return loose_eq(iso, a, to_number(iso, b)) }
    if value.js_is_bigint(a) || value.js_is_bigint(b) {
        if value.js_is_bigint(a) && value.js_is_bigint(b) { return bigint.equals(iso, a, b) }
        if value.js_is_bigint(a) {
            if value.js_is_number(b) { return bigint.eq_f64(iso, a, numeric_f64(b)) }
            if value.js_is_handle(b, value.TAG_STR) {
                let bb = bigint.from_string_loose(iso, b);
                if !bigint.parse_ok() { return false }
                return bigint.equals(iso, a, bb)
            }
        } else {
            if value.js_is_number(a) { return bigint.eq_f64(iso, b, numeric_f64(a)) }
            if value.js_is_handle(a, value.TAG_STR) {
                let aa = bigint.from_string_loose(iso, a);
                if !bigint.parse_ok() { return false }
                return bigint.equals(iso, b, aa)
            }
        }
        return false
    }
    false
}

def num_add(iso: isolate.Isolate, a: long, b: long) noalloc -> long {
    let pa = to_primitive(iso, a, 0);
    let pb = to_primitive(iso, b, 0);
    if value.js_is_handle(pa, value.TAG_STR) || value.js_is_handle(pb, value.TAG_STR) {
        let sa = value.js_is_handle(pa, value.TAG_STR) ? pa : to_string(iso, pa);
        let sb = value.js_is_handle(pb, value.TAG_STR) ? pb : to_string(iso, pb);
        return isolate.str_concat(iso, sa, sb)
    }
    if value.js_is_bigint(pa) || value.js_is_bigint(pb) {
        if value.js_is_bigint(pa) && value.js_is_bigint(pb) { return bigint.add(iso, pa, pb) }
        op_raise(iso, 1, "Cannot mix BigInt and other types, use explicit conversions");
        return value.TAG_NAN
    }
    let fa = numeric_f64(to_number(iso, pa));
    let fb = numeric_f64(to_number(iso, pb));
    value.js_number(fa + fb)
}

def num_sub(iso: isolate.Isolate, a: long, b: long) noalloc -> long {
    let pa = to_primitive(iso, a, 1);
    let pb = to_primitive(iso, b, 1);
    if value.js_is_bigint(pa) || value.js_is_bigint(pb) {
        if value.js_is_bigint(pa) && value.js_is_bigint(pb) { return bigint.sub(iso, pa, pb) }
        op_raise(iso, 1, "Cannot mix BigInt and other types, use explicit conversions");
        return 0
    }
    let fa = numeric_f64(to_number(iso, pa));
    let fb = numeric_f64(to_number(iso, pb));
    value.js_number(fa - fb)
}

def num_mul(iso: isolate.Isolate, a: long, b: long) noalloc -> long {
    let pa = to_primitive(iso, a, 1);
    let pb = to_primitive(iso, b, 1);
    if value.js_is_bigint(pa) || value.js_is_bigint(pb) {
        if value.js_is_bigint(pa) && value.js_is_bigint(pb) { return bigint.mul(iso, pa, pb) }
        op_raise(iso, 1, "Cannot mix BigInt and other types, use explicit conversions");
        return 0
    }
    let fa = numeric_f64(to_number(iso, pa));
    let fb = numeric_f64(to_number(iso, pb));
    value.js_number(fa * fb)
}

def num_div(iso: isolate.Isolate, a: long, b: long) noalloc -> long {
    let pa = to_primitive(iso, a, 1);
    let pb = to_primitive(iso, b, 1);
    if value.js_is_bigint(pa) || value.js_is_bigint(pb) {
        if value.js_is_bigint(pa) && value.js_is_bigint(pb) { return bigint.div(iso, pa, pb) }
        op_raise(iso, 1, "Cannot mix BigInt and other types, use explicit conversions");
        return 0
    }
    let fa = numeric_f64(to_number(iso, pa));
    let fb = numeric_f64(to_number(iso, pb));
    if fb == 0.0 {
        if math.is_nan(fa) || fa == 0.0 { return value.TAG_NAN }
        let sa = (math.fbits(fa) >> 63) & 1;
        let sb = (math.fbits(fb) >> 63) & 1;
        return value.js_inf((sa ^ sb) != 0)
    }
    value.js_number(fa / fb)
}

def num_mod(iso: isolate.Isolate, a: long, b: long) noalloc -> long {
    let pa = to_primitive(iso, a, 1);
    let pb = to_primitive(iso, b, 1);
    if value.js_is_bigint(pa) || value.js_is_bigint(pb) {
        if value.js_is_bigint(pa) && value.js_is_bigint(pb) { return bigint.mod(iso, pa, pb) }
        op_raise(iso, 1, "Cannot mix BigInt and other types, use explicit conversions");
        return 0
    }
    let fa = numeric_f64(to_number(iso, pa));
    let fb = numeric_f64(to_number(iso, pb));
    if fb == 0.0 || math.is_nan(fa) || math.is_nan(fb) || !math.is_finite(fa) { return value.TAG_NAN }
    value.js_number(fa - math.trunc(fa / fb) * fb)
}

def num_pow(iso: isolate.Isolate, a: long, b: long) noalloc -> long {
    let pa = to_primitive(iso, a, 1);
    let pb = to_primitive(iso, b, 1);
    if value.js_is_bigint(pa) || value.js_is_bigint(pb) {
        if value.js_is_bigint(pa) && value.js_is_bigint(pb) { return bigint.pow(iso, pa, pb) }
        op_raise(iso, 1, "Cannot mix BigInt and other types, use explicit conversions");
        return 0
    }
    let fa = numeric_f64(to_number(iso, pa));
    let fb = numeric_f64(to_number(iso, pb));
    value.js_number(math.pow(fa, fb))
}

def num_neg(iso: isolate.Isolate, a: long) noalloc -> long {
    let pa = to_primitive(iso, a, 1);
    if value.js_is_bigint(pa) { return bigint.neg(iso, pa) }
    let f = numeric_f64(to_number(iso, pa));
    if f == 0.0 {
        if value.js_is_neg_zero(pa) { return value.js_from_int(0) }
        return value.js_neg_zero()
    }
    value.js_number(0.0 - f)
}

def bit_and(iso: isolate.Isolate, a: long, b: long) noalloc -> long {
    let pa = to_primitive(iso, a, 1);
    let pb = to_primitive(iso, b, 1);
    if value.js_is_bigint(pa) || value.js_is_bigint(pb) {
        if value.js_is_bigint(pa) && value.js_is_bigint(pb) { return bigint.bit_and(iso, pa, pb) }
        op_raise(iso, 1, "Cannot mix BigInt and other types, use explicit conversions");
        return 0
    }
    let x = to_int32(iso, pa);
    let y = to_int32(iso, pb);
    value.js_int(x & y)
}

def bit_or(iso: isolate.Isolate, a: long, b: long) noalloc -> long {
    let pa = to_primitive(iso, a, 1);
    let pb = to_primitive(iso, b, 1);
    if value.js_is_bigint(pa) || value.js_is_bigint(pb) {
        if value.js_is_bigint(pa) && value.js_is_bigint(pb) { return bigint.bit_or(iso, pa, pb) }
        op_raise(iso, 1, "Cannot mix BigInt and other types, use explicit conversions");
        return 0
    }
    let x = to_int32(iso, pa);
    let y = to_int32(iso, pb);
    value.js_int(x | y)
}

def bit_xor(iso: isolate.Isolate, a: long, b: long) noalloc -> long {
    let pa = to_primitive(iso, a, 1);
    let pb = to_primitive(iso, b, 1);
    if value.js_is_bigint(pa) || value.js_is_bigint(pb) {
        if value.js_is_bigint(pa) && value.js_is_bigint(pb) { return bigint.bit_xor(iso, pa, pb) }
        op_raise(iso, 1, "Cannot mix BigInt and other types, use explicit conversions");
        return 0
    }
    let x = to_int32(iso, pa);
    let y = to_int32(iso, pb);
    value.js_int(x ^ y)
}

def bit_not(iso: isolate.Isolate, a: long) noalloc -> long {
    let pa = to_primitive(iso, a, 1);
    if value.js_is_bigint(pa) { return bigint.bit_not(iso, pa) }
    value.js_int(~to_int32(iso, pa))
}

def bit_shl(iso: isolate.Isolate, a: long, b: long) noalloc -> long {
    let pa = to_primitive(iso, a, 1);
    let pb = to_primitive(iso, b, 1);
    if value.js_is_bigint(pa) || value.js_is_bigint(pb) {
        if value.js_is_bigint(pa) && value.js_is_bigint(pb) { return bigint.shl(iso, pa, pb) }
        op_raise(iso, 1, "Cannot mix BigInt and other types, use explicit conversions");
        return 0
    }
    let x = to_int32(iso, pa);
    let y = to_uint32(iso, pb) & 31;
    let r = (x << y) & 0xffffffff;
    value.js_int((r & 0x80000000) != 0 ? (r | -4294967296) : r)
}

def bit_shr(iso: isolate.Isolate, a: long, b: long) noalloc -> long {
    let pa = to_primitive(iso, a, 1);
    let pb = to_primitive(iso, b, 1);
    if value.js_is_bigint(pa) || value.js_is_bigint(pb) {
        if value.js_is_bigint(pa) && value.js_is_bigint(pb) { return bigint.shr(iso, pa, pb) }
        op_raise(iso, 1, "Cannot mix BigInt and other types, use explicit conversions");
        return 0
    }
    let x = to_int32(iso, pa);
    let y = to_uint32(iso, pb) & 31;
    value.js_int(x >> y)
}

def bit_ushr(iso: isolate.Isolate, a: long, b: long) noalloc -> long {
    let pa = to_primitive(iso, a, 1);
    let pb = to_primitive(iso, b, 1);
    if value.js_is_bigint(pa) || value.js_is_bigint(pb) {
        op_raise(iso, 1, "BigInts have no unsigned right shift, use >> instead");
        return 0
    }
    let x = to_uint32(iso, pa);
    let y = to_uint32(iso, pb) & 31;
    let r = x >> y;
    value.js_from_int(r)
}

def string_cmp(iso: isolate.Isolate, a: long, b: long) noalloc -> long {
    let la = isolate.str_byte_len(iso, a);
    let lb = isolate.str_byte_len(iso, b);
    let da = isolate.str_data_addr(iso, a);
    let db = isolate.str_data_addr(iso, b);
    let n = la < lb ? la : lb;
    for i in 0..n {
        let ca = isolate.rd8(da + i);
        let cb = isolate.rd8(db + i);
        if ca < cb { return -1 }
        if ca > cb { return 1 }
    }
    if la < lb { return -1 }
    if la > lb { return 1 }
    0
}

def cmp_lt(iso: isolate.Isolate, a: long, b: long) noalloc -> bool {
    let pa = to_primitive(iso, a, 1);
    let pb = to_primitive(iso, b, 1);
    if value.js_is_handle(pa, value.TAG_STR) && value.js_is_handle(pb, value.TAG_STR) {
        return string_cmp(iso, pa, pb) < 0
    }
    if value.js_is_bigint(pa) || value.js_is_bigint(pb) {
        if value.js_is_bigint(pa) && value.js_is_bigint(pb) { return bigint.compare(iso, pa, pb) < 0 }
        if value.js_is_bigint(pa) {
            if value.js_is_number(pb) { return bigint.cmp_f64(iso, pa, numeric_f64(pb)) < 0 }
            if value.js_is_handle(pb, value.TAG_STR) {
                let bb = bigint.from_string_loose(iso, pb);
                if !bigint.parse_ok() { return false }
                return bigint.compare(iso, pa, bb) < 0
            }
            return false
        }
        if value.js_is_number(pa) { return bigint.cmp_f64(iso, pb, numeric_f64(pa)) > 0 }
        if value.js_is_handle(pa, value.TAG_STR) {
            let aa = bigint.from_string_loose(iso, pa);
            if !bigint.parse_ok() { return false }
            return bigint.compare(iso, aa, pb) < 0
        }
        return false
    }
    let fa = numeric_f64(to_number(iso, pa));
    let fb = numeric_f64(to_number(iso, pb));
    fa < fb
}

def cmp_le(iso: isolate.Isolate, a: long, b: long) noalloc -> bool {
    let pa = to_primitive(iso, a, 1);
    let pb = to_primitive(iso, b, 1);
    if value.js_is_handle(pa, value.TAG_STR) && value.js_is_handle(pb, value.TAG_STR) {
        return string_cmp(iso, pa, pb) <= 0
    }
    if value.js_is_bigint(pa) || value.js_is_bigint(pb) {
        if value.js_is_bigint(pa) && value.js_is_bigint(pb) { return bigint.compare(iso, pa, pb) <= 0 }
        if value.js_is_bigint(pa) {
            if value.js_is_number(pb) { return bigint.cmp_f64(iso, pa, numeric_f64(pb)) <= 0 }
            if value.js_is_handle(pb, value.TAG_STR) {
                let bb = bigint.from_string_loose(iso, pb);
                if !bigint.parse_ok() { return false }
                return bigint.compare(iso, pa, bb) <= 0
            }
            return false
        }
        if value.js_is_number(pa) { return bigint.cmp_f64(iso, pb, numeric_f64(pa)) >= 0 }
        if value.js_is_handle(pa, value.TAG_STR) {
            let aa = bigint.from_string_loose(iso, pa);
            if !bigint.parse_ok() { return false }
            return bigint.compare(iso, aa, pb) <= 0
        }
        return false
    }
    let fa = numeric_f64(to_number(iso, pa));
    let fb = numeric_f64(to_number(iso, pb));
    fa <= fb
}

def cmp_gt(iso: isolate.Isolate, a: long, b: long) noalloc -> bool { cmp_lt(iso, b, a) }
def cmp_ge(iso: isolate.Isolate, a: long, b: long) noalloc -> bool { cmp_le(iso, b, a) }

def type_of(iso: isolate.Isolate, v: long) noalloc -> long {
    if value.js_is_handle(v, value.TAG_STR) { return isolate.atom_str(iso, isolate.intern_atom_str(iso, "string")) }
    if value.js_is_symbol(v) { return isolate.atom_str(iso, isolate.intern_atom_str(iso, "symbol")) }
    if value.js_is_bigint(v) { return isolate.atom_str(iso, isolate.intern_atom_str(iso, "bigint")) }
    if value.js_is_bool(v) { return isolate.atom_str(iso, isolate.intern_atom_str(iso, "boolean")) }
    if value.js_is_undef(v) || value.js_is_tdz(v) { return isolate.atom_str(iso, isolate.intern_atom_str(iso, "undefined")) }
    if value.js_is_null(v) { return isolate.atom_str(iso, isolate.intern_atom_str(iso, "object")) }
    if value.js_is_handle(v, value.TAG_CLOSURE) { return isolate.atom_str(iso, isolate.intern_atom_str(iso, "function")) }
    if value.js_is_int(v) || v == value.TAG_NAN || value.js_is_double(v) { return isolate.atom_str(iso, isolate.intern_atom_str(iso, "number")) }
    isolate.atom_str(iso, isolate.intern_atom_str(iso, "object"))
}

def is_callable(iso: isolate.Isolate, v: long) noalloc -> bool {
    if value.js_is_handle(v, value.TAG_CLOSURE) { return isolate.closure_alive(iso, v) }
    false
}

def is_object_like(v: long) noalloc -> bool {
    value.js_is_handle(v, value.TAG_OBJ) || value.js_is_handle(v, value.TAG_ARR)
        || value.js_is_handle(v, value.TAG_CLOSURE) || value.js_is_handle(v, value.TAG_PROMISE)
}

def key_to_string_value(iso: isolate.Isolate, key: long) noalloc -> long {
    isolate.key_to_value(iso, key)
}

def op_key(iso: isolate.Isolate, v: long) noalloc -> long {
    if value.js_is_symbol(v) { return v }
    if value.js_is_handle(v, value.TAG_STR) { return isolate.key_from_string_handle(iso, v) }
    if value.js_is_handle(v, value.TAG_OBJ) || value.js_is_handle(v, value.TAG_ARR)
        || value.js_is_handle(v, value.TAG_CLOSURE) {
        let p = to_primitive(iso, v, 2);
        return op_key(iso, p)
    }
    if value.js_is_int(v) || v == value.TAG_NAN || value.js_is_double(v) {
        let sh = format_number_to_slab(iso, v);
        let key = isolate.key_from_string_handle(iso, sh);
        isolate.release_str(iso, sh);
        return key
    }
    let sh = to_string(iso, v);
    let key = isolate.key_from_string_handle(iso, sh);
    isolate.release_str(iso, sh);
    key
}

def num_is_int_like(v: long) noalloc -> bool {
    value.js_is_int(v)
}
