// src/bigint.y — BigInt values backed by signed decimal strings in str_slab.
// Handles TAG_BIGINT over a string slot; arithmetic operates on decimal digit
// arrays (no host heap, zero allocator calls in hot loops).

import value;
import isolate;
import std.math as math;

export {
    from_string, from_string_loose, from_long, from_f64_exact, from_value,
    to_string, to_string_radix, to_f64, to_long, to_long_ok, to_long_val,
    equals, is_zero, compare, add, sub, mul, div, mod, pow, neg,
    bit_and, bit_or, bit_xor, bit_not, shl, shr, cmp_f64, eq_f64, is_less_f64, parse_ok
};

const BI_MAX = 4096;
let BI_A: [byte; 4096] = [0; 4096];
let BI_B: [byte; 4096] = [0; 4096];
let BI_R: [byte; 4096] = [0; 4096];
let BI_T: [byte; 4096] = [0; 4096];
let BI_Q: [byte; 4096] = [0; 4096];
let BI_ACC: [long; 4096] = [0; 4096];
let BI_RES: [byte; 8192] = [0; 8192];
let BI_AN = 0; let BI_BN = 0; let BI_RN = 0;
let BI_AS = 0; let BI_BS = 0; let BI_RS = 0;
let BI_QLEN = 0; let BI_LONG_OK = false; let BI_LONG_VAL = 0; let BI_PARSE_OK = false;
const BI_NLIMBS = 600;
let BIN_A: [long; 600] = [0; 600];
let BIN_B: [long; 600] = [0; 600];
let BIN_R: [long; 600] = [0; 600];
let BI_WORK: [byte; 4096] = [0; 4096];

def bi_throw(iso: isolate.Isolate, kind: long, msg: str) noalloc -> void {
    let e = isolate.alloc_error_cstr(iso, kind, msg);
    iso.pending_exc = e;
    iso.has_exc = true;
}

def bi_emit_global(iso: isolate.Isolate, n: long) noalloc -> long {
    if iso.has_exc { return 0 }
    let sh = isolate.alloc_str_raw(iso, ptr_addr(&BI_RES[0]), n, false);
    if sh == 0 { bi_throw(iso, 2, "BigInt allocation failed"); return 0 }
    value.js_bigint(value.js_handle_idx(sh), value.js_handle_gen(sh))
}

def from_long(iso: isolate.Isolate, v: long) noalloc -> long {
    let neg = v < 0;
    let mag = neg ? (0 - v) : v;
    let n = 0;
    if mag == 0 {
        BI_RES[0] = 48 as byte;
        return bi_emit_global(iso, 1)
    }
    while mag > 0 {
        BI_T[n] = (48 + (mag % 10)) as byte;
        mag = mag / 10;
        n++;
        if n >= 63 { break }
    }
    let out = 0;
    if neg { BI_RES[out] = 45 as byte; out++; }
    let i = n - 1;
    while i >= 0 {
        BI_RES[out] = BI_T[i];
        out++; i--;
    }
    bi_emit_global(iso, out)
}

def bi_digit_ok(c: long) noalloc -> bool { c >= 48 && c <= 57 }

def bi_norm_global(sign: long, arr: long) noalloc -> void {
    let l = arr;
    while l > 0 && BI_R[l - 1] == 0 { l--; }
    BI_RN = l;
    BI_RS = l == 0 ? 0 : sign;
}

def bi_finish(iso: isolate.Isolate) noalloc -> long {
    if iso.has_exc { return 0 }
    let out = 0;
    if BI_RN == 0 {
        BI_RES[0] = 48 as byte;
        return bi_emit_global(iso, 1)
    }
    if BI_RS < 0 { BI_RES[out] = 45 as byte; out++; }
    let i = BI_RN - 1;
    while i >= 0 {
        BI_RES[out] = (48 + BI_R[i]) as byte;
        out++; i--;
    }
    bi_emit_global(iso, out)
}

// Load normalized magnitude + sign into A (which=0) or B (which=1). Returns digit length or -1 invalid.
def bi_load(iso: isolate.Isolate, h: long, which: long) noalloc -> long {
    let vh = value.js_is_bigint(h) ? isolate.bigint_view(h) : h;
    if !value.js_is_handle(vh, value.TAG_STR) { return -1 }
    let n = isolate.str_byte_len(iso, vh);
    let da = isolate.str_data_addr(iso, vh);
    let pos = 0;
    let neg = false;
    if n > 0 && isolate.rd8(da) == 45 { neg = true; pos = 1; }
    while pos < n && isolate.rd8(da + pos) == 48 { pos++; }
    let len = n - pos;
    if len > BI_MAX { return -1 }
    let i = 0;
    while i < len {
        let c = isolate.rd8(da + n - 1 - i);
        if !bi_digit_ok(c) { return -1 }
        if which == 0 { BI_A[i] = (c - 48) as byte; } else { BI_B[i] = (c - 48) as byte; }
        i++;
    }
    let sg = 0;
    if len > 0 { sg = neg ? -1 : 1; }
    if which == 0 { BI_AN = len; BI_AS = sg; } else { BI_BN = len; BI_BS = sg; }
    len
}

def bi_copy_input(iso: isolate.Isolate, h: long, which: long, sign_out: long) noalloc -> bool {
    let len = bi_load(iso, h, which);
    if len < 0 { return false }
    if which == 0 {
        // ensure zero normalized: if len==0 set AN 0 AS0; else copy
        if BI_AN == 0 { BI_AS = 0; } else if sign_out == 0 { BI_AS = 0; } else { BI_AS = 1; }
    } else {
        if BI_BN == 0 { BI_BS = 0; } else if sign_out == 0 { BI_BS = 0; } else { BI_BS = 1; }
    }
    true
}

// Raw load by explicit sign flag: string may have leading '-'; caller wants absolute value and sign.
def bi_load_abs(iso: isolate.Isolate, h: long, which: long) noalloc -> long {
    let l = bi_load(iso, h, which);
    if l < 0 { return -1 }
    // caller tracks original sign via BI_AS/BI_BS
    l
}

def parse_ok() noalloc -> bool { BI_PARSE_OK }

def parse_string_impl(iso: isolate.Isolate, sh: long, strict: bool) noalloc -> long {
    BI_PARSE_OK = false;
    if value.js_is_bigint(sh) { BI_PARSE_OK = true; return sh }
    if !value.js_is_handle(sh, value.TAG_STR) {
        if strict { bi_throw(iso, 3, "Cannot convert value to a BigInt"); }
        return 0
    }
    let n = isolate.str_byte_len(iso, sh);
    let da = isolate.str_data_addr(iso, sh);
    let start = 0;
    let end = n;
    while start < end && (isolate.rd8(da + start) == 32 || isolate.rd8(da + start) == 9 || isolate.rd8(da + start) == 10 || isolate.rd8(da + start) == 13) { start++; }
    while end > start && (isolate.rd8(da + end - 1) == 32 || isolate.rd8(da + end - 1) == 9 || isolate.rd8(da + end - 1) == 10 || isolate.rd8(da + end - 1) == 13) { end--; }
    if start == end {
        BI_PARSE_OK = true;
        if strict { BI_RES[0] = 48 as byte; return bi_emit_global(iso, 1) }
        return from_long(iso, 0)
    }
    let neg = 0;
    if isolate.rd8(da + start) == 43 || isolate.rd8(da + start) == 45 {
        if isolate.rd8(da + start) == 45 { neg = 1; }
        start++;
    }
    let base = 10;
    if start + 1 < end && isolate.rd8(da + start) == 48 {
        let p = isolate.rd8(da + start + 1);
        if p == 120 || p == 88 { base = 16; start += 2; }
        else if p == 111 || p == 79 { base = 8; start += 2; }
        else if p == 98 || p == 66 { base = 2; start += 2; }
    }
    if start >= end {
        BI_PARSE_OK = false;
        if strict { bi_throw(iso, 3, "Cannot convert value to a BigInt"); return 0 }
        return from_long(iso, 0)
    }
    // Accumulate decimal digits of magnitude into BI_R (little-endian)
    BI_RN = 0;
    while start < end {
        let c = isolate.rd8(da + start);
        let d = -1;
        if c >= 48 && c <= 57 { d = c - 48; }
        else if c >= 97 && c <= 122 { d = c - 87; }
        else if c >= 65 && c <= 90 { d = c - 55; }
        if d < 0 || d >= base {
            if strict { bi_throw(iso, 3, "Cannot convert value to a BigInt"); return 0 }
            return from_long(iso, 0)
        }
        // BI_R = BI_R * base + d
        let carry = d;
        let i = 0;
        while i < BI_RN {
            let v = BI_R[i] * base + carry;
            BI_R[i] = (v % 10) as byte;
            carry = v / 10;
            i++;
        }
        while carry > 0 {
            if BI_RN >= BI_MAX { if strict { bi_throw(iso, 2, "BigInt too large"); } return 0 }
            BI_R[BI_RN] = (carry % 10) as byte;
            carry = carry / 10;
            BI_RN++;
        }
        start++;
    }
    // normalize leading zeros
    while BI_RN > 0 && BI_R[BI_RN - 1] == 0 { BI_RN--; }
    BI_RS = (BI_RN == 0) ? 0 : (neg != 0 ? -1 : 1);
    BI_PARSE_OK = true;
    bi_finish(iso)
}

def from_string(iso: isolate.Isolate, sh: long) noalloc -> long { parse_string_impl(iso, sh, true) }
def from_string_loose(iso: isolate.Isolate, sh: long) noalloc -> long { parse_string_impl(iso, sh, false) }

def from_f64_exact(iso: isolate.Isolate, f: float) noalloc -> long {
    if math.is_nan(f) || !math.is_finite(f) || math.floor(f) != f {
        bi_throw(iso, 2, "The number cannot be converted to a BigInt because it is not an integer");
        return 0
    }
    if f > -9223372036854775808.0 && f < 9223372036854775807.0 {
        return from_long(iso, f as long)
    }
    // Large integer double: extract decimal from fbits/exponent manually via math.log10/scaling
    // Fallback: format in fixed notation using ops would create a dependency; implement via exponent.
    let neg = f < 0.0;
    if neg { f = 0.0 - f; }
    // Build decimal with 400 digits precision from binary exponent
    let bits = math.fbits(f);
    let exp = ((bits >> 52) & 0x7ff) - 1023;
    let mant = (bits & 0xfffffffffffff) | (1 << 52);
    // value = mant * 2^(exp-52); convert using repeated doubling into decimal array
    BI_RN = 0;
    // initialize BI_R with mant decimal
    let tn = 0;
    let m = mant;
    while m > 0 { BI_T[tn] = (m % 10) as byte; tn++; m = m / 10; }
    for i in 0..tn { BI_R[i] = BI_T[i]; }
    BI_RN = tn;
    let e2 = exp - 52;
    if e2 > 0 {
        for k in 0..e2 {
            let carry = 0;
            let i = 0;
            while i < BI_RN {
                let v = BI_R[i] * 2 + carry;
                BI_R[i] = (v % 10) as byte;
                carry = v / 10;
                i++;
            }
            if carry > 0 && BI_RN < BI_MAX { BI_R[BI_RN] = carry as byte; BI_RN++; }
        }
    } else if e2 < 0 {
        // divide by 2^-e2; integer double guaranteed exact, but handle by halving decimal digits
        for k in 0..(0 - e2) {
            let carry = 0;
            let i = BI_RN - 1;
            while i >= 0 {
                let cur = BI_R[i] + carry * 10;
                BI_R[i] = (cur / 2) as byte;
                carry = cur % 2;
                i--;
            }
            while BI_RN > 0 && BI_R[BI_RN - 1] == 0 { BI_RN--; }
        }
    }
    while BI_RN > 0 && BI_R[BI_RN - 1] == 0 { BI_RN--; }
    BI_RS = BI_RN == 0 ? 0 : (neg ? -1 : 1);
    bi_finish(iso)
}

def from_value(iso: isolate.Isolate, v: long) noalloc -> long {
    if value.js_is_bigint(v) {
        if !isolate.bigint_alive(iso, v) { bi_throw(iso, 1, "Invalid BigInt"); return 0 }
        isolate.retain_val(iso, v);
        return v
    }
    if value.js_is_bool(v) { return from_long(iso, value.js_as_bool(v) ? 1 : 0) }
    if value.js_is_int(v) { return from_long(iso, value.js_as_int(v)) }
    if value.js_is_double(v) || v == value.TAG_NAN { return from_f64_exact(iso, value.js_to_f64(v)) }
    if value.js_is_handle(v, value.TAG_STR) { return from_string(iso, v) }
    if value.js_is_null(v) || value.js_is_undef(v) { bi_throw(iso, 1, "Cannot convert undefined or null to BigInt"); return 0 }
    bi_throw(iso, 1, "Cannot convert value to a BigInt");
    0
}

def to_string(iso: isolate.Isolate, h: long) noalloc -> long {
    if !isolate.bigint_alive(iso, h) { bi_throw(iso, 1, "Not a BigInt"); return 0 }
    let vh = isolate.bigint_view(h);
    let n = isolate.str_byte_len(iso, vh);
    let da = isolate.str_data_addr(iso, vh);
    isolate.alloc_str_raw(iso, da, n, false)
}

def to_string_radix(iso: isolate.Isolate, h: long, radix: long) noalloc -> long {
    if radix == 10 { return to_string(iso, h) }
    if radix < 2 || radix > 36 { bi_throw(iso, 2, "toString() radix must be between 2 and 36"); return 0 }
    let vh = isolate.bigint_view(h);
    let n = isolate.str_byte_len(iso, vh);
    let da = isolate.str_data_addr(iso, vh);
    let pos = 0; let neg = false;
    if n > 0 && isolate.rd8(da) == 45 { neg = true; pos = 1; }
    BI_RN = n - pos;
    for i in 0..BI_RN { BI_R[pos + i] = 0; } // clear not needed
    // copy digits little-endian into BI_R
    let i = 0;
    while i < n - pos {
        BI_R[i] = (isolate.rd8(da + n - 1 - i) - 48) as byte;
        i++;
    }
    let out = 0;
    if neg { BI_RES[out] = 45 as byte; out++; }
    let start_out = out;
    while BI_RN > 0 {
        let rem = 0;
        let k = BI_RN - 1;
        while k >= 0 {
            let cur = rem * 10 + BI_R[k];
            BI_R[k] = (cur / radix) as byte;
            rem = cur % radix;
            k--;
        }
        while BI_RN > 0 && BI_R[BI_RN - 1] == 0 { BI_RN--; }
        let ch = rem < 10 ? 48 + rem : 87 + rem;
        if out < 8000 { BI_RES[out] = ch as byte; out++; }
    }
    if out == start_out { BI_RES[out] = 48 as byte; out++; }
    // digits currently LSB-first; reverse magnitude digits in place
    let a = start_out;
    let b = out - 1;
    while a < b {
        let t = BI_RES[a]; BI_RES[a] = BI_RES[b]; BI_RES[b] = t;
        a++; b--;
    }
    isolate.alloc_str_raw(iso, ptr_addr(&BI_RES[0]), out, false)
}

def to_long_impl(iso: isolate.Isolate, h: long) noalloc -> bool {
    BI_LONG_OK = false; BI_LONG_VAL = 0;
    let vh = isolate.bigint_view(h);
    let n = isolate.str_byte_len(iso, vh);
    let da = isolate.str_data_addr(iso, vh);
    let pos = 0; let neg = false;
    if n > 0 && isolate.rd8(da) == 45 { neg = true; pos = 1; }
    let acc = 0;
    let limit = 9223372036854775807;
    while pos < n {
        let c = isolate.rd8(da + pos);
        if !bi_digit_ok(c) { return false }
        let d = c - 48;
        if acc > (limit - d) / 10 { return false }
        acc = acc * 10 + d;
        pos++;
    }
    if neg {
        if acc == 0 { BI_LONG_VAL = 0; BI_LONG_OK = true; return true }
        BI_LONG_VAL = 0 - acc;
        BI_LONG_OK = true;
        return true
    }
    BI_LONG_VAL = acc;
    BI_LONG_OK = true;
    true
}
def to_long(iso: isolate.Isolate, h: long) noalloc -> long {
    let ok = to_long_impl(iso, h);
    ok ? BI_LONG_VAL : 0
}
def to_long_ok(iso: isolate.Isolate, h: long) noalloc -> bool { to_long_impl(iso, h) }
def to_long_val(iso: isolate.Isolate, h: long) noalloc -> long { BI_LONG_VAL }

def to_f64(iso: isolate.Isolate, h: long) noalloc -> float {
    let vh = isolate.bigint_view(h);
    let n = isolate.str_byte_len(iso, vh);
    let da = isolate.str_data_addr(iso, vh);
    let pos = 0; let neg = false;
    if n > 0 && isolate.rd8(da) == 45 { neg = true; pos = 1; }
    let f = 0.0;
    while pos < n {
        let c = isolate.rd8(da + pos);
        if bi_digit_ok(c) { f = f * 10.0 + ((c - 48) as float); }
        pos++;
    }
    neg ? 0.0 - f : f
}

def is_zero(iso: isolate.Isolate, h: long) noalloc -> bool {
    if !isolate.bigint_alive(iso, h) { return false }
    let vh = isolate.bigint_view(h);
    let n = isolate.str_byte_len(iso, vh);
    if n == 1 && isolate.rd8(isolate.str_data_addr(iso, vh)) == 48 { return true }
    false
}

def compare(iso: isolate.Isolate, a: long, b: long) noalloc -> long {
    let la = bi_load(iso, a, 0);
    let lb = bi_load(iso, b, 1);
    if la < 0 || lb < 0 { return 0 }
    if BI_AN == 0 && BI_BN == 0 { return 0 }
    let sa = BI_AN == 0 ? 1 : BI_AS;
    let sb = BI_BN == 0 ? 1 : BI_BS;
    if sa != sb { return sa < sb ? -1 : 1 }
    if sa != 0 && BI_AN == 0 { return -1 }
    if sa != 0 && BI_BN == 0 { return 1 }
    let magcmp = 0;
    if BI_AN != BI_BN { magcmp = BI_AN < BI_BN ? -1 : 1; }
    else {
        let i = BI_AN - 1;
        while i >= 0 {
            if BI_A[i] != BI_B[i] { magcmp = BI_A[i] < BI_B[i] ? -1 : 1; break }
            i--;
        }
    }
    if sa < 0 { magcmp = 0 - magcmp; }
    magcmp
}

def equals(iso: isolate.Isolate, a: long, b: long) noalloc -> bool {
    if a == b { return true }
    compare(iso, a, b) == 0
}

def cmp_f64(iso: isolate.Isolate, h: long, f: float) noalloc -> long {
    if math.is_nan(f) { return 2 }
    let bf = to_f64(iso, h);
    if math.is_inf(bf) && !math.is_inf(f) { return bf > 0.0 ? 1 : -1; }
    if math.is_inf(f) && !math.is_inf(bf) { return f > 0.0 ? -1 : 1; }
    if math.is_nan(bf) { return 0 }
    if bf < f { return -1 }
    if bf > f { return 1 }
    0
}
def eq_f64(iso: isolate.Isolate, h: long, f: float) noalloc -> bool {
    if math.is_nan(f) || !math.is_finite(f) { return false }
    if math.floor(f) != f { return false }
    // exact compare for integers within 2^53 using to_long if fits
    if to_long_impl(iso, h) { return (BI_LONG_VAL as float) == f }
    cmp_f64(iso, h, f) == 0
}

// --- Arithmetic on magnitudes ---
def bi_add_mag(an: long, al: long, bn: long, bl: long) noalloc -> void {
    let n = an > bn ? an : bn;
    let carry = 0;
    let i = 0;
    while i < n {
        let av = i < an ? (BI_A[i] as long) : 0;
        let bv = i < bn ? (BI_B[i] as long) : 0;
        let v = av + bv + carry;
        if v >= 10 { BI_R[i] = (v - 10) as byte; carry = 1; } else { BI_R[i] = v as byte; carry = 0; }
        i++;
    }
    if carry != 0 { BI_R[n] = carry as byte; BI_RN = n + 1; } else { BI_RN = n; }
}
// assume A >= B
def bi_sub_mag(an: long, bn: long) noalloc -> void {
    let borrow = 0;
    let i = 0;
    while i < an {
        let av = (BI_A[i] as long) - borrow;
        let bv = i < bn ? (BI_B[i] as long) : 0;
        if av < bv { av = av + 10 - bv; borrow = 1; } else { av = av - bv; borrow = 0; }
        BI_R[i] = av as byte;
        i++;
    }
    while an > 0 && BI_R[an - 1] == 0 { an--; }
    BI_RN = an;
}

def add(iso: isolate.Isolate, a: long, b: long) noalloc -> long {
    if bi_load(iso, a, 0) < 0 || bi_load(iso, b, 1) < 0 { bi_throw(iso, 1, "Invalid BigInt"); return 0 }
    if BI_AN == 0 { BI_AS = 0; } if BI_BN == 0 { BI_BS = 0; }
    if BI_AS == BI_BS {
        bi_add_mag(BI_AN, BI_AS, BI_BN, BI_BS);
        BI_RS = BI_AS;
    } else {
        // compare magnitudes
        let cmp = 0;
        if BI_AN != BI_BN { cmp = BI_AN < BI_BN ? -1 : 1; }
        else {
            let i = BI_AN - 1;
            while i >= 0 { if BI_A[i] != BI_B[i] { cmp = BI_A[i] < BI_B[i] ? -1 : 1; break } i--; }
        }
        if cmp == 0 { BI_RN = 0; BI_RS = 0; return bi_finish(iso) }
        if cmp > 0 {
            bi_sub_mag(BI_AN, BI_BN);
            BI_RS = BI_AS
        } else {
            // swap A/B into temporary copy: load A to T? do B-A by swapping arrays via copy
            // Move B into BI_A and A into BI_B
            for i in 0..BI_BN { BI_T[i] = BI_A[i]; }
            // Actually need B-A: set A <- B, B <- old A
            // Use BI_RES temporarily? Simpler loop swapping in place up to max
            let i2 = 0;
            while i2 < BI_BN {
                let av = i2 < BI_AN ? (BI_A[i2] as long) : 0;
                let bv = BI_B[i2] as long;
                BI_A[i2] = bv as byte;
                BI_B[i2] = av as byte;
                i2++;
            }
            let newan = BI_BN; let newbn = BI_AN;
            BI_AN = newan; BI_BN = newbn;
            bi_sub_mag(BI_AN, BI_BN);
            BI_RS = BI_BS
        }
    }
    if BI_RN == 0 { BI_RS = 0; }
    bi_finish(iso)
}

def neg(iso: isolate.Isolate, a: long) noalloc -> long {
    let l = bi_load(iso, a, 0);
    if l < 0 { bi_throw(iso, 1, "Invalid BigInt"); return 0 }
    if BI_AN == 0 { BI_RN = 0; BI_RS = 0; return bi_finish(iso) }
    for i in 0..BI_AN { BI_R[i] = BI_A[i]; }
    BI_RN = BI_AN;
    BI_RS = 0 - BI_AS;
    bi_finish(iso)
}

def sub(iso: isolate.Isolate, a: long, b: long) noalloc -> long {
    let l = bi_load(iso, b, 1);
    if l < 0 { bi_throw(iso, 1, "Invalid BigInt"); return 0 }
    // negate B digits sign by flipping BI_BS then add
    BI_BS = 0 - BI_BS;
    let l2 = bi_load(iso, a, 0);
    if l2 < 0 { bi_throw(iso, 1, "Invalid BigInt"); return 0 }
    // Now A loaded after B; fine since global arrays separate. Use add logic inline (avoid reloading B!)
    if BI_AN == 0 { BI_AS = 0; } if BI_BN == 0 { BI_BS = 0; }
    if BI_AS == BI_BS {
        bi_add_mag(BI_AN, BI_AS, BI_BN, BI_BS);
        BI_RS = BI_AS;
    } else {
        let cmp = 0;
        if BI_AN != BI_BN { cmp = BI_AN < BI_BN ? -1 : 1; }
        else {
            let i = BI_AN - 1;
            while i >= 0 { if BI_A[i] != BI_B[i] { cmp = BI_A[i] < BI_B[i] ? -1 : 1; break } i--; }
        }
        if cmp == 0 { BI_RN = 0; BI_RS = 0; return bi_finish(iso) }
        if cmp > 0 { bi_sub_mag(BI_AN, BI_BN); BI_RS = BI_AS; }
        else {
            let i2 = 0;
            while i2 < BI_BN {
                let av = i2 < BI_AN ? (BI_A[i2] as long) : 0;
                let bv = BI_B[i2] as long;
                BI_A[i2] = bv as byte; BI_B[i2] = av as byte;
                i2++;
            }
            let newan = BI_BN; let newbn = BI_AN;
            BI_AN = newan; BI_BN = newbn;
            bi_sub_mag(BI_AN, BI_BN);
            BI_RS = BI_BS;
        }
    }
    if BI_RN == 0 { BI_RS = 0; }
    bi_finish(iso)
}

def mul(iso: isolate.Isolate, a: long, b: long) noalloc -> long {
    if bi_load(iso, a, 0) < 0 || bi_load(iso, b, 1) < 0 { bi_throw(iso, 1, "Invalid BigInt"); return 0 }
    if BI_AN == 0 || BI_BN == 0 { BI_RN = 0; BI_RS = 0; return bi_finish(iso) }
    let total = BI_AN + BI_BN;
    for i in 0..total { BI_ACC[i] = 0; }
    let i = 0;
    while i < BI_AN {
        let ai = BI_A[i];
        if ai != 0 {
            let j = 0;
            while j < BI_BN {
                BI_ACC[i + j] = BI_ACC[i + j] + ai * BI_B[j];
                j++;
            }
        }
        i++;
    }
    let carry = 0;
    i = 0;
    while i < total {
        let v = BI_ACC[i] + carry;
        BI_R[i] = (v % 10) as byte;
        carry = v / 10;
        i++;
    }
    let n = total;
    while n > 0 && BI_R[n - 1] == 0 { n--; }
    BI_RN = n;
    BI_RS = (n == 0) ? 0 : (BI_AS == BI_BS ? 1 : -1);
    bi_finish(iso)
}

def bi_mul_small(iso: isolate.Isolate, divisor_digits: long, d: long) noalloc -> long {
    // B * d into BI_T, returns length; BI_BN digits
    let carry = 0;
    let i = 0;
    let len = 0;
    while i < BI_BN {
        let v = BI_B[i] * d + carry;
        BI_T[i] = (v % 10) as byte;
        carry = v / 10;
        i++;
    }
    len = BI_BN;
    while carry > 0 { BI_T[len] = (carry % 10) as byte; carry = carry / 10; len++; }
    while len > 0 && BI_T[len - 1] == 0 { len--; }
    len
}

def bi_cmp_arr(a: long, b: long) noalloc -> long {
    while a > 0 && b > 0 && a > b && BI_A[a - 1] == 0 { a--; }
    if a != b { return a < b ? -1 : 1 }
    let i = a - 1;
    while i >= 0 {
        if BI_A[i] != BI_R[i] { return BI_A[i] < BI_R[i] ? -1 : 1 }
        i--;
    }
    0
}

def divmod_impl(iso: isolate.Isolate, a: long, b: long, want_rem: bool) noalloc -> long {
    if bi_load(iso, a, 0) < 0 || bi_load(iso, b, 1) < 0 { bi_throw(iso, 1, "Invalid BigInt"); return 0 }
    let signA = BI_AS; let signB = BI_BS;
    if BI_BN == 0 { bi_throw(iso, 2, "Division by zero"); return 0 }
    if BI_AN == 0 {
        BI_RN = 0; BI_RS = 0;
        return bi_finish(iso)
    }
    // remainder in BI_R, length BI_RN (little-endian)
    BI_RN = 0;
    BI_QLEN = 0;
    let p = BI_AN - 1;
    while p >= 0 {
        // rem = rem*10 + A[p]
        let k = BI_RN;
        while k > 0 { BI_R[k] = BI_R[k - 1]; k--; }
        BI_R[0] = BI_A[p];
        if BI_RN == 0 { if BI_A[p] != 0 { BI_RN = 1; } } else { BI_RN++; }
        while BI_RN > 0 && BI_R[BI_RN - 1] == 0 { BI_RN--; }
        // choose qdigit
        let qd = 0;
        // Test B * 1..9
        let maxq = 9;
        while maxq >= 1 {
            let tl = bi_mul_small(iso, BI_BN, maxq);
            // compare BI_T len tl with BI_R len BI_RN -> copy T into? bi_cmp_arr expects BI_A; write compare inline
            let cmp = 0;
            if tl != BI_RN { cmp = tl < BI_RN ? -1 : 1; }
            else {
                let ii = tl - 1;
                while ii >= 0 {
                    if BI_T[ii] != BI_R[ii] { cmp = BI_T[ii] < BI_R[ii] ? -1 : 1; break }
                    ii--;
                }
            }
            if cmp <= 0 { qd = maxq; // subtract BI_T from BI_R
                let borrow = 0;
                let ii = 0;
                while ii < BI_RN {
                    let av = (BI_R[ii] as long) - borrow - (ii < tl ? (BI_T[ii] as long) : 0);
                    if av < 0 { av = av + 10; borrow = 1; } else { borrow = 0; }
                    BI_R[ii] = av as byte;
                    ii++;
                }
                while BI_RN > 0 && BI_R[BI_RN - 1] == 0 { BI_RN--; }
                break
            }
            maxq--;
        }
        if BI_QLEN > 0 || qd != 0 { BI_Q[BI_QLEN] = qd as byte; BI_QLEN++; }
        p--;
    }
    if want_rem {
        if BI_RN == 0 { BI_RS = 0; return bi_finish(iso) }
        BI_RS = signA < 0 ? -1 : 1;
        return bi_finish(iso)
    }
    if BI_QLEN == 0 { BI_RN = 0; BI_RS = 0; return bi_finish(iso) }
    // quotient digits BI_Q are MSB first; write little-endian into BI_T? directly BI_R
    let l = BI_QLEN;
    for i in 0..l { BI_R[i] = BI_Q[l - 1 - i]; }
    BI_RN = l;
    BI_RS = (signA < 0) != (signB < 0) ? -1 : 1;
    bi_finish(iso)
}

def div(iso: isolate.Isolate, a: long, b: long) noalloc -> long { divmod_impl(iso, a, b, false) }
def mod(iso: isolate.Isolate, a: long, b: long) noalloc -> long { divmod_impl(iso, a, b, true) }

def pow(iso: isolate.Isolate, a: long, b: long) noalloc -> long {
    if !to_long_impl(iso, b) || BI_LONG_VAL < 0 {
        bi_throw(iso, 2, "Exponent must be non-negative");
        return 0
    }
    let e = BI_LONG_VAL;
    if e == 0 { return from_long(iso, 1) }
    let result = from_long(iso, 1);
    let base = a;
    isolate.retain_val(iso, base);
    let base_owned = true;
    while e > 0 {
        if (e & 1) != 0 { result = mul(iso, result, base); if iso.has_exc { return 0 } }
        e = e >> 1;
        if e > 0 { base = mul(iso, base, base); if iso.has_exc { return 0 } }
    }
    if base_owned { isolate.release_val(iso, base); }
    result
}

def bi_limb_get(which: long, k: long) noalloc -> long {
    if which == 0 { return BIN_A[k] }
    if which == 1 { return BIN_B[k] }
    BIN_R[k]
}
def bi_limb_set(which: long, k: long, v: long) noalloc -> void {
    if which == 0 { BIN_A[k] = v; }
    else if which == 1 { BIN_B[k] = v; }
    else { BIN_R[k] = v; }
}
def bi_negate_limbs(which: long) noalloc -> void {
    for k in 0..BI_NLIMBS {
        let v = bi_limb_get(which, k);
        bi_limb_set(which, k, (~v) & 0xffffffff)
    }
    let carry = 1;
    let k = 0;
    while carry != 0 && k < BI_NLIMBS {
        let v = bi_limb_get(which, k) + carry;
        bi_limb_set(which, k, v & 0xffffffff);
        carry = v / 4294967296;
        k++;
    }
}
def bi_fill_bin(iso: isolate.Isolate, h: long, which: long) noalloc -> bool {
    let ln = bi_load_abs(iso, h, which);
    if ln < 0 { return false }
    let neg = (which == 0 ? BI_AS : BI_BS) < 0;
    for k in 0..BI_NLIMBS { bi_limb_set(which, k, 0); }
    for i in 0..ln { BI_WORK[i] = (which == 0 ? BI_A[i] : BI_B[i]) as byte; }
    let n = ln;
    let bitpos = 0;
    while n > 0 {
        if bitpos >= BI_NLIMBS * 32 { return false }
        let rem = 0;
        let i = n - 1;
        while i >= 0 {
            let v = (BI_WORK[i] as long) + rem * 10;
            BI_WORK[i] = (v / 2) as byte;
            rem = v % 2;
            i--;
        }
        while n > 0 && BI_WORK[n - 1] == 0 { n--; }
        if rem != 0 {
            let w = bitpos / 32;
            let b = bitpos % 32;
            bi_limb_set(which, w, bi_limb_get(which, w) | ((1 as long) << b));
        }
        bitpos++;
    }
    if neg { bi_negate_limbs(which); }
    true
}
def bitop_impl(iso: isolate.Isolate, a: long, b: long, op: long) noalloc -> long {
    if !bi_fill_bin(iso, a, 0) { bi_throw(iso, 2, "BigInt too large for bitwise op"); return 0 }
    if !bi_fill_bin(iso, b, 1) { bi_throw(iso, 2, "BigInt too large for bitwise op"); return 0 }
    for k in 0..BI_NLIMBS {
        let va = BIN_A[k];
        let vb = BIN_B[k];
        let vr = 0;
        if op == 0 { vr = va & vb; }
        else if op == 1 { vr = va | vb; }
        else { vr = va ^ vb; }
        BIN_R[k] = vr & 0xffffffff;
    }
    let neg = (BIN_R[BI_NLIMBS - 1] & 0x80000000) != 0;
    if neg { bi_negate_limbs(2); }
    let k = BI_NLIMBS - 1;
    while k >= 0 && BIN_R[k] == 0 { k--; }
    if k < 0 { return from_long(iso, 0) }
    let topv = BIN_R[k];
    let bpos = 31;
    while bpos > 0 && (topv & ((1 as long) << bpos)) == 0 { bpos--; }
    let hb = k * 32 + bpos;
    BI_R[0] = 0;
    let dn = 1;
    let bit = hb;
    while bit >= 0 {
        let carry = 0;
        let i = 0;
        while i < dn {
            let v = (BI_R[i] as long) * 2 + carry;
            BI_R[i] = (v % 10) as byte;
            carry = v / 10;
            i++;
        }
        if carry != 0 {
            if dn >= BI_MAX { bi_throw(iso, 2, "BigInt too large"); return 0 }
            BI_R[dn] = carry as byte;
            dn++;
        }
        let w = bit / 32;
        let bb = bit % 32;
        if (BIN_R[w] & ((1 as long) << bb)) != 0 {
            let c2 = 1;
            let j = 0;
            while j < dn && c2 != 0 {
                let v = (BI_R[j] as long) + 1;
                if v >= 10 { BI_R[j] = (v - 10) as byte; c2 = 1; }
                else { BI_R[j] = v as byte; c2 = 0; }
                j++;
            }
            if c2 != 0 {
                if dn >= BI_MAX { bi_throw(iso, 2, "BigInt too large"); return 0 }
                BI_R[dn] = 1 as byte;
                dn++;
            }
        }
        bit--;
    }
    BI_RN = dn;
    BI_RS = neg ? -1 : 1;
    bi_finish(iso)
}
def bit_and(iso: isolate.Isolate, a: long, b: long) noalloc -> long { bitop_impl(iso, a, b, 0) }
def bit_or(iso: isolate.Isolate, a: long, b: long) noalloc -> long { bitop_impl(iso, a, b, 1) }
def bit_xor(iso: isolate.Isolate, a: long, b: long) noalloc -> long { bitop_impl(iso, a, b, 2) }
def bit_not(iso: isolate.Isolate, a: long) noalloc -> long {
    let m1 = from_long(iso, -1);
    bitop_impl(iso, a, m1, 2)
}

def shl(iso: isolate.Isolate, a: long, b: long) noalloc -> long {
    if !to_long_impl(iso, b) {
        if is_zero(iso, a) { return from_long(iso, 0) }
        bi_throw(iso, 2, "BigInt shift count too large");
        return 0
    }
    let count = BI_LONG_VAL;
    if count < 0 { return shr(iso, a, from_long(iso, 0 - count)) }
    let alen = bi_load_abs(iso, a, 0);
    if alen < 0 { bi_throw(iso, 2, "BigInt too large for shift"); return 0 }
    let sign = BI_AS;
    if alen == 0 { return from_long(iso, 0) }
    if count == 0 {
        for i in 0..alen { BI_R[i] = BI_A[i]; }
        BI_RN = alen; BI_RS = sign;
        return bi_finish(iso)
    }
    if count > 14000 { bi_throw(iso, 2, "BigInt too large"); return 0 }
    let n = alen;
    let steps = 0;
    while steps < count {
        let carry = 0;
        let i = 0;
        while i < n {
            let v = (BI_A[i] as long) * 2 + carry;
            BI_A[i] = (v % 10) as byte;
            carry = v / 10;
            i++;
        }
        if carry > 0 {
            if n >= BI_MAX { bi_throw(iso, 2, "BigInt too large"); return 0 }
            BI_A[n] = carry as byte;
            n++;
        }
        steps++;
    }
    for i in 0..n { BI_R[i] = BI_A[i]; }
    BI_RN = n;
    BI_RS = sign;
    bi_finish(iso)
}
def shr(iso: isolate.Isolate, a: long, b: long) noalloc -> long {
    if !to_long_impl(iso, b) {
        if is_zero(iso, a) { return from_long(iso, 0) }
        let l0 = bi_load_abs(iso, a, 0);
        if l0 < 0 { bi_throw(iso, 2, "BigInt too large for shift"); return 0 }
        return from_long(iso, BI_AS < 0 ? -1 : 0)
    }
    let count = BI_LONG_VAL;
    if count < 0 { return shl(iso, a, from_long(iso, 0 - count)) }
    let alen = bi_load_abs(iso, a, 0);
    if alen < 0 { bi_throw(iso, 2, "BigInt too large for shift"); return 0 }
    let sign = BI_AS;
    if alen == 0 { return from_long(iso, 0) }
    if count == 0 {
        for i in 0..alen { BI_R[i] = BI_A[i]; }
        BI_RN = alen; BI_RS = sign;
        return bi_finish(iso)
    }
    let n = alen;
    let rem_any = false;
    let steps = 0;
    while steps < count {
        let rem = 0;
        let i = n - 1;
        while i >= 0 {
            let v = (BI_A[i] as long) + rem * 10;
            BI_A[i] = (v / 2) as byte;
            rem = v % 2;
            i--;
        }
        if rem != 0 { rem_any = true; }
        while n > 0 && BI_A[n - 1] == 0 { n--; }
        steps++;
        if n == 0 {
            if sign < 0 { rem_any = true; }
            break
        }
    }
    for i in 0..n { BI_R[i] = BI_A[i]; }
    if sign < 0 && rem_any {
        let carry = 1;
        let i = 0;
        while i < n && carry > 0 {
            let v = (BI_R[i] as long) + carry;
            BI_R[i] = (v % 10) as byte;
            carry = v / 10;
            i++;
        }
        if carry > 0 {
            if n >= BI_MAX { bi_throw(iso, 2, "BigInt too large"); return 0 }
            BI_R[n] = carry as byte;
            n++;
        }
        BI_RN = n; BI_RS = -1;
        return bi_finish(iso)
    }
    if n == 0 { BI_RN = 0; BI_RS = 0; return bi_finish(iso) }
    BI_RN = n; BI_RS = sign;
    bi_finish(iso)
}

def is_less_f64(iso: isolate.Isolate, h: long, f: float) noalloc -> bool { cmp_f64(iso, h, f) < 0 }
