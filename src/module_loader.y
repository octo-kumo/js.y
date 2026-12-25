// src/module_loader.y — Host-side static ESM preprocessor for the CLI.
// Supports common static import/export forms by lowering modules into
// cached function wrappers evaluated in a single guest isolate.

import std.fs;
import isolate;
import lexer;
import compiler;

export { has_module_syntax, expand_main, clear_roots, add_root, add_read_flag, set_entry };

let ML_ROOT_BYTES: [byte; 4096] = [0; 4096];
let ML_ROOT_OFF: [long; 16] = [0; 16];
let ML_ROOT_LEN: [long; 16] = [0; 16];
let ML_ROOT_USED = 0;
let ML_ROOT_N = 0;
let ML_ENTRY: [byte; 4096] = [0; 4096];
let ML_ENTRY_LEN = 0;

def set_entry(p: str) -> void {
    ML_ENTRY_LEN = 0;
    let i = 0;
    while i < p.length && ML_ENTRY_LEN < 4096 {
        ML_ENTRY[ML_ENTRY_LEN] = p.byte_at(i) as byte;
        ML_ENTRY_LEN = ML_ENTRY_LEN + 1;
        i++;
    }
}

def ml_is_entry(p: str) -> bool {
    if p.length != ML_ENTRY_LEN { return false }
    for i in 0..ML_ENTRY_LEN {
        if p.byte_at(i) != (ML_ENTRY[i] as long) { return false }
    }
    true
}

def clear_roots() -> void {
    ML_ROOT_N = 0;
    ML_ROOT_USED = 0;
}

def ml_store_root(s: str, start: long) -> void {
    if ML_ROOT_N >= 16 { return }
    let off = ML_ROOT_USED;
    let i = start;
    while i < s.length && ML_ROOT_USED < 4096 {
        ML_ROOT_BYTES[ML_ROOT_USED] = s.byte_at(i) as byte;
        ML_ROOT_USED = ML_ROOT_USED + 1;
        i++;
    }
    ML_ROOT_OFF[ML_ROOT_N] = off;
    ML_ROOT_LEN[ML_ROOT_N] = ML_ROOT_USED - off;
    ML_ROOT_N = ML_ROOT_N + 1;
}

def add_root(r: str) -> void {
    ml_store_root(r, 0);
}

def add_read_flag(a: str) -> void {
    if ML_ROOT_N < 16 && a.starts_with("--allow-read=") && a.length > 13 {
        ml_store_root(a, 13);
    }
}

def ml_root_str(i: long) -> str {
    let off = ML_ROOT_OFF[i];
    let ln = ML_ROOT_LEN[i];
    let bs: [byte] = [];
    for j in 0..ln { bs.push(ML_ROOT_BYTES[off + j]); }
    from_bytes(bs)
}

type ModState = {
    keys: [str; 64],
    count: long,
    out: str,
    deps: str,
    body: str,
    exports: str,
    err: str,
    roots: [str; 16],
    root_n: long,
    rt_count: long,
    err_ids: [str; 64],
    err_msgs: [str; 64],
    err_n: long
};

def has_module_syntax(src: str) -> bool {
    let lines = src.split("\n");
    for i in 0..lines.length {
        let t = lines[i].trim();
        if t.starts_with("import ") || t.starts_with("import\"") || t.starts_with("import'") || t.starts_with("export ") {
            return true
        }
        if t.index_of("import(") >= 0 || t.index_of("import (") >= 0 { return true }
    }
    false
}

def ml_line_dynamic_import(t: str) -> bool {
    if !t.starts_with("import") { return false }
    let p = 6;
    while p < t.length {
        let c = t.byte_at(p);
        if c == 32 || c == 9 || c == 10 || c == 13 { p++; } else { break }
    }
    p < t.length && t.byte_at(p) == 40
}

def is_alpha_b(c: long) -> bool { (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95 || c == 36 }
def is_digit_b(c: long) -> bool { c >= 48 && c <= 57 }
def is_id_part_b(c: long) -> bool { is_alpha_b(c) || is_digit_b(c) }

def skip_ws(s: str, i: long, e: long) -> long {
    let p = i;
    while p < e {
        let c = s.byte_at(p);
        if c == 32 || c == 9 || c == 10 || c == 13 { p++; } else { break }
    }
    p
}

def read_ident(s: str, i: long, e: long) -> str {
    let p = skip_ws(s, i, e);
    let st = p;
    if p < e && is_alpha_b(s.byte_at(p)) {
        p++;
        while p < e && is_id_part_b(s.byte_at(p)) { p++; }
    }
    s[st:p]
}

def dirname(path: str) -> str {
    let idx = path.last_index_of("/");
    if idx < 0 { return "." }
    if idx == 0 { return "/" }
    path[0:idx]
}

def norm_path(path: str) -> str {
    let s = path;
    let guard = 0;
    while guard < 32 {
        let i = s.index_of("/./");
        if i < 0 { break }
        s = s[0:i] + s[i + 2:s.length];
        guard++;
    }
    guard = 0;
    while s.starts_with("./") && guard < 32 {
        s = s[2:s.length];
        guard++;
    }
    s
}

def norm_root(r: str) -> str {
    let s = r;
    let guard = 0;
    while s.length > 1 && s.ends_with("/") && guard < 32 {
        s = s[0:s.length - 1];
        guard++;
    }
    if s == "" { return "/" }
    s
}

def resolve_spec(base_file: str, spec: str) -> str {
    if spec.starts_with("/") { return norm_path(spec) }
    if spec.starts_with(".") { return norm_path(dirname(base_file) + "/" + spec) }
    norm_path(spec)
}

def add_export_line(exports: str, exported: str, local: str) -> str {
    exports + "Object.defineProperty(__exports,\"" + exported + "\",{enumerable:true,get:function(){return " + local + ";} });\n"
}

def quote_path(stmt: str, start: long) -> str {
    let q1 = stmt.index_of("\"", start);
    let q2 = stmt.index_of("'", start);
    let q = q1;
    if q < 0 || (q2 >= 0 && q2 < q) { q = q2; }
    if q < 0 { return "" }
    let quote = stmt[q:q + 1];
    let qe = stmt.index_of(quote, q + 1);
    if qe < 0 { return "" }
    stmt[q + 1:qe]
}

def transform_spec_list(inner: str) -> str {
    let out = "{";
    let parts = inner.split(",");
    let first = true;
    for i in 0..parts.length {
        let t = parts[i].trim();
        if t == "" { continue }
        if !first { out = out + ", " }
        first = false;
        let idx = t.index_of(" as ");
        if idx >= 0 {
            let lhs = t[0:idx].trim();
            let rhs = t[idx + 4:t.length].trim();
            out = out + lhs + ": " + rhs
        } else {
            out = out + t
        }
    }
    out + " }"
}

def local_named_getters(exports: str, inner: str) -> str {
    let out = exports;
    let parts = inner.split(",");
    for i in 0..parts.length {
        let t = parts[i].trim();
        if t == "" { continue }
        let idx = t.index_of(" as ");
        let src = t;
        let dst = t;
        if idx >= 0 {
            src = t[0:idx].trim();
            dst = t[idx + 4:t.length].trim();
        }
        out = add_export_line(out, dst, src)
    }
    out
}

def named_getters(exports: str, inner: str, expr_base: str) -> str {
    let out = exports;
    let parts = inner.split(",");
    for i in 0..parts.length {
        let t = parts[i].trim();
        if t == "" { continue }
        let idx = t.index_of(" as ");
        let src = t;
        let dst = t;
        if idx >= 0 {
            src = t[0:idx].trim();
            dst = t[idx + 4:t.length].trim();
        }
        out = add_export_line(out, dst, expr_base + "." + src)
    }
    out
}

def ml_is_ident_start(c: long) -> bool { (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95 || c == 36 }
def ml_is_ident_part(c: long) -> bool { ml_is_ident_start(c) || (c >= 48 && c <= 57) }

def rewrite_idents_expr(src: str, rlocals: [str; 32], rexprs: [str; 32], rn: long) -> str {
    let out = "";
    let n = src.length;
    let i = 0;
    let prev_sig = 0;
    let stack: [long; 64] = [0; 64];
    let sp = 0;
    while i < n {
        let c = src.byte_at(i);
        if c == 34 || c == 39 {
            let q = c;
            let st = i;
            i++;
            while i < n {
                let cc = src.byte_at(i);
                if cc == 92 { i = i + 2; continue }
                i++;
                if cc == q { break }
            }
            out = out + src[st:i];
            prev_sig = q;
            continue
        }
        if c == 96 {
            let st = i;
            i++;
            while i < n {
                let cc = src.byte_at(i);
                if cc == 92 { i = i + 2; continue }
                if cc == 36 && i + 1 < n && src.byte_at(i + 1) == 123 {
                    out = out + src[st:i + 2];
                    i = i + 2;
                    let depth = 1;
                    let est = i;
                    while i < n && depth > 0 {
                        let ec = src.byte_at(i);
                        if ec == 123 { depth++; }
                        else if ec == 125 {
                            depth--;
                            if depth == 0 { break }
                        }
                        i++;
                    }
                    let inner = src[est:i];
                    out = out + rewrite_idents_expr(inner, rlocals, rexprs, rn);
                    if i < n { out = out + src[i:i + 1]; i++; }
                    st = i;
                    continue
                }
                if cc == 96 { i++; break }
                i++;
            }
            out = out + src[st:i];
            prev_sig = 96;
            continue
        }
        if c == 47 && i + 1 < n && src.byte_at(i + 1) == 47 {
            let st = i;
            i = i + 2;
            while i < n && src.byte_at(i) != 10 { i++; }
            out = out + src[st:i];
            continue
        }
        if c == 47 && i + 1 < n && src.byte_at(i + 1) == 42 {
            let st = i;
            i = i + 2;
            while i + 1 < n && !(src.byte_at(i) == 42 && src.byte_at(i + 1) == 47) { i++; }
            i = i + 2;
            if i > n { i = n; }
            out = out + src[st:i];
            continue
        }
        let regex_ok = prev_sig == 0 || !(prev_sig == 41 || prev_sig == 93 || prev_sig == 125 || prev_sig == 34 || prev_sig == 39 || prev_sig == 96 || (prev_sig >= 48 && prev_sig <= 57) || (prev_sig >= 65 && prev_sig <= 90) || (prev_sig >= 97 && prev_sig <= 122));
        if regex_ok && c == 47 && i + 1 < n && src.byte_at(i + 1) != 47 && src.byte_at(i + 1) != 42 {
            let st = i;
            i++;
            let in_class = false;
            while i < n {
                let rc = src.byte_at(i);
                if rc == 92 { i = i + 2; continue }
                if rc == 91 { in_class = true; }
                else if rc == 93 { in_class = false; }
                else if rc == 47 && !in_class { i++; break }
                else if rc == 10 { break }
                i++;
            }
            while i < n && ml_is_ident_part(src.byte_at(i)) { i++; }
            out = out + src[st:i];
            prev_sig = 41;
            continue
        }
        if ml_is_ident_start(c) {
            let st = i;
            i++;
            while i < n && ml_is_ident_part(src.byte_at(i)) { i++; }
            let ident = src[st:i];
            let ns = i;
            while ns < n {
                let nc = src.byte_at(ns);
                if nc == 32 || nc == 9 || nc == 10 || nc == 13 { ns++; } else { break }
            }
            let nextc = ns < n ? src.byte_at(ns) : 0;
            let rep = -1;
            if prev_sig != 46 {
                for m in 0..rn {
                    if rlocals[m] == ident { rep = m; break }
                }
            }
            if rep >= 0 {
                let top = sp > 0 ? stack[sp - 1] : 0;
                if top == 123 && nextc == 58 && (prev_sig == 123 || prev_sig == 44) {
                    out = out + ident;
                    prev_sig = 0;
                } else if top == 123 && (prev_sig == 123 || prev_sig == 44) && (nextc == 44 || nextc == 125) {
                    out = out + ident + ": " + rexprs[rep];
                    prev_sig = 41;
                } else {
                    out = out + "(" + rexprs[rep] + ")";
                    prev_sig = 41;
                }
            } else {
                out = out + ident;
                let kw = ident == "return" || ident == "typeof" || ident == "delete" || ident == "new" || ident == "throw" || ident == "case" || ident == "in" || ident == "of" || ident == "instanceof" || ident == "void" || ident == "yield" || ident == "await";
                if kw { prev_sig = 0; }
                else { prev_sig = src.byte_at(i - 1); }
            }
            continue
        }
        if c == 40 || c == 91 || c == 123 {
            if sp < 64 { stack[sp] = c; sp++; }
        } else if c == 41 || c == 93 || c == 125 {
            if sp > 0 { sp--; }
        }
        out = out + src[i:i + 1];
        if c != 32 && c != 9 && c != 10 && c != 13 { prev_sig = c; }
        i++;
    }
    out
}

def rewrite_idents(src: str, rw: str) -> str {
    if rw == "" { return src }
    let lines = rw.split("\n");
    let rlocals: [str; 32] = [""; 32];
    let rexprs: [str; 32] = [""; 32];
    let rn = 0;
    for li in 0..lines.length {
        let line = lines[li];
        if line == "" { continue }
        let sp = line.index_of(" ");
        if sp > 0 && rn < 32 {
            rlocals[rn] = line[0:sp];
            rexprs[rn] = line[sp + 1:line.length];
            rn++;
        }
    }
    if rn == 0 { return src }
    rewrite_idents_expr(src, rlocals, rexprs, rn)
}

def import_transformed(st: ModState, stmt: str, base_file: str, rw: [str; 1], deps: [str; 1]) -> str {
    let path = quote_path(stmt, 0);
    if path == "" { st.err = "invalid import statement"; return "" }
    let resolved = resolve_spec(base_file, path);
    if !load_mod(st, resolved) { return "" }
    let q1 = stmt.index_of("\"");
    let q2 = stmt.index_of("'");
    let q = q1;
    if q < 0 || (q2 >= 0 && q2 < q) { q = q2; }
    let left = stmt[6:q].trim();
    if left.ends_with(" from") { left = left[0:left.length - 5].trim(); }
    let mod_expr = "__module(\"" + resolved + "\")";
    deps[0] = deps[0] + mod_expr + ";\n";
    if left == "" { return "" }
    if left.starts_with("*") {
        let ai = left.index_of(" as ");
        if ai < 0 { st.err = "invalid namespace import"; return "" }
        let alias = left[ai + 4:left.length].trim();
        return "const " + alias + " = " + mod_expr + ";\n"
    }
    if left.starts_with("{") {
        let close = left.index_of("}", 1);
        if close < 0 { st.err = "invalid named import"; return "" }
        let inner = left[1:close];
        let parts = inner.split(",");
        for pi in 0..parts.length {
            let t = parts[pi].trim();
            if t == "" { continue }
            let ai = t.index_of(" as ");
            let src = t;
            let local = t;
            if ai >= 0 {
                src = t[0:ai].trim();
                local = t[ai + 4:t.length].trim();
            }
            if local != "" { rw[0] = rw[0] + local + " " + mod_expr + "." + src + "\n"; }
        }
        return ""
    }
    let comma = left.index_of(",");
    if comma >= 0 {
        let defname = left[0:comma].trim();
        let rest = left[comma + 1:left.length].trim();
        if defname != "" { rw[0] = rw[0] + defname + " " + mod_expr + ".default\n"; }
        if rest.starts_with("{") {
            let close = rest.index_of("}", 1);
            if close >= 0 {
                let inner = rest[1:close];
                let parts = inner.split(",");
                for pi in 0..parts.length {
                    let t = parts[pi].trim();
                    if t == "" { continue }
                    let ai = t.index_of(" as ");
                    let src = t;
                    let local = t;
                    if ai >= 0 {
                        src = t[0:ai].trim();
                        local = t[ai + 4:t.length].trim();
                    }
                    if local != "" { rw[0] = rw[0] + local + " " + mod_expr + "." + src + "\n"; }
                }
            }
            return ""
        } else if rest.starts_with("*") {
            let ai = rest.index_of(" as ");
            if ai >= 0 {
                let alias = rest[ai + 4:rest.length].trim();
                return "const " + alias + " = " + mod_expr + ";\n"
            }
        }
        return ""
    }
    rw[0] = rw[0] + left + " " + mod_expr + ".default\n";
    ""
}

def export_decl_names(exports: str, rest: str) -> str {
    let out = exports;
    let kw_end = 0;
    if rest.starts_with("const ") { kw_end = 6; }
    else if rest.starts_with("let ") { kw_end = 4; }
    else if rest.starts_with("var ") { kw_end = 4; }
    else { return out }
    let e = rest.length;
    let p = skip_ws(rest, kw_end, e);
    while p < e {
        p = skip_ws(rest, p, e);
        if p >= e { break }
        let c = rest.byte_at(p);
        if c == 125 || c == 93 { break }
        if is_alpha_b(c) {
            let name = read_ident(rest, p, e);
            if name == "" { break }
            out = add_export_line(out, name, name);
            p = p + name.length;
        } else if c == 123 || c == 91 {
            let depth = 1;
            p++;
            while p < e && depth > 0 {
                let cc = rest.byte_at(p);
                if cc == 123 || cc == 91 { depth++; p++; continue }
                if cc == 125 || cc == 93 { depth--; p++; continue }
                if is_alpha_b(cc) {
                    let q = p;
                    let ident = read_ident(rest, p, e);
                    q = p + ident.length;
                    let after = skip_ws(rest, q, e);
                    if !(after < e && rest.byte_at(after) == 58) {
                        out = add_export_line(out, ident, ident);
                    } else {
                        p = after + 1;
                        continue
                    }
                    p = q;
                    continue
                }
                p++;
            }
            continue
        } else { break }
        let depth = 0;
        let inst = 0;
        while p < e {
            let cc = rest.byte_at(p);
            if inst != 0 {
                if cc == 92 { p = p + 2; continue }
                if cc == inst { inst = 0; }
                p++; continue
            }
            if cc == 34 || cc == 39 || cc == 96 { inst = cc; p++; continue }
            if cc == 40 || cc == 91 || cc == 123 { depth++; p++; continue }
            if cc == 41 || cc == 93 || cc == 125 { if depth > 0 { depth--; } p++; continue }
            if depth == 0 && cc == 44 { p++; break }
            if depth == 0 && cc == 59 { p = e; break }
            p++;
        }
    }
    out
}

def ml_skip_js_string(src: str, i: long, n: long) -> long {
    let q = src.byte_at(i);
    let p = i + 1;
    while p < n {
        let c = src.byte_at(p);
        if c == 92 { p = p + 2; continue }
        p++;
        if c == q { break }
    }
    p
}

def ml_find_close_paren(src: str, open_i: long, n: long) -> long {
    let depth = 0;
    let i = open_i;
    while i < n {
        let c = src.byte_at(i);
        if c == 47 && i + 1 < n && src.byte_at(i + 1) == 47 {
            while i < n && src.byte_at(i) != 10 { i++; }
            continue
        }
        if c == 47 && i + 1 < n && src.byte_at(i + 1) == 42 {
            i = i + 2;
            while i + 1 < n && !(src.byte_at(i) == 42 && src.byte_at(i + 1) == 47) { i++; }
            if i + 1 < n { i = i + 2; } else { i = n; }
            continue
        }
        if c == 34 || c == 39 || c == 96 {
            i = ml_skip_js_string(src, i, n);
            continue
        }
        if c == 40 {
            depth++;
        } else if c == 41 {
            depth--;
            if depth == 0 { return i }
        }
        i++;
    }
    return -1
}

def transform_dyn_imports(st: ModState, src: str, base_file: str) -> str {
    let out = "";
    let i = 0;
    let n = src.length;
    while i < n {
        let c = src.byte_at(i);
        if c == 47 && i + 1 < n && src.byte_at(i + 1) == 47 {
            let st = i;
            while i < n && src.byte_at(i) != 10 { i++; }
            out = out + src[st:i];
            continue
        }
        if c == 47 && i + 1 < n && src.byte_at(i + 1) == 42 {
            let st = i;
            i = i + 2;
            while i + 1 < n && !(src.byte_at(i) == 42 && src.byte_at(i + 1) == 47) { i++; }
            if i + 1 < n { i = i + 2; } else { i = n; }
            out = out + src[st:i];
            continue
        }
        if c == 34 || c == 39 || c == 96 {
            let q = c;
            let st = i;
            i++;
            while i < n {
                let cc = src.byte_at(i);
                if cc == 92 { i = i + 2; continue }
                i++;
                if cc == q { break }
            }
            out = out + src[st:i];
            continue
        }
        if c == 105 && i + 6 <= n
            && src.byte_at(i + 1) == 109 && src.byte_at(i + 2) == 112
            && src.byte_at(i + 3) == 111 && src.byte_at(i + 4) == 114
            && src.byte_at(i + 5) == 116 {
            let prev = i > 0 ? src.byte_at(i - 1) : 0;
            let next = i + 6 < n ? src.byte_at(i + 6) : 0;
            if !ml_is_ident_part(prev) && prev != 46 && !ml_is_ident_part(next) {
                let p = i + 6;
                while p < n && (src.byte_at(p) == 32 || src.byte_at(p) == 9 || src.byte_at(p) == 10 || src.byte_at(p) == 13) { p++; }
                if p < n && src.byte_at(p) == 40 {
                    let open_p = p;
                    p++;
                    while p < n && (src.byte_at(p) == 32 || src.byte_at(p) == 9 || src.byte_at(p) == 10 || src.byte_at(p) == 13) { p++; }
                    if p < n && (src.byte_at(p) == 34 || src.byte_at(p) == 39) {
                        let q = src.byte_at(p);
                        let sp = p + 1;
                        let e = sp;
                        while e < n && src.byte_at(e) != q {
                            if src.byte_at(e) == 92 { e = e + 2; continue }
                            e++;
                        }
                        if e < n {
                            let after = e + 1;
                            while after < n && (src.byte_at(after) == 32 || src.byte_at(after) == 9 || src.byte_at(after) == 10 || src.byte_at(after) == 13) { after++; }
                            if after < n && src.byte_at(after) == 41 {
                                let spec = src[sp:e];
                                let resolved = resolve_spec(base_file, spec);
                                if load_mod(st, resolved) {
                                    out = out + "Promise.resolve(__module(\"" + resolved + "\"))";
                                    i = after + 1;
                                    continue
                                } else {
                                    return ""
                                }
                            }
                        }
                    }
                    let close = ml_find_close_paren(src, open_p, n);
                    if close > open_p {
                        let inner = src[open_p + 1:close];
                        out = out + "__yjs_import((" + inner + "), \"" + base_file + "\")";
                        i = close + 1;
                        continue
                    }
                }
            }
        }
        out = out + src[i:i + 1];
        i++;
    }
    out
}

def process_module_source(st: ModState, src: str, base_file: str, is_main: bool) -> bool {
    let body = "";
    let exports = "";
    let rw: [str; 1] = [""; 1];
    let deps: [str; 1] = [""; 1];
    let lines = src.split("\n");
    let i = 0;
    while i < lines.length {
        let line = lines[i];
        let t = line.trim();
        if (t.starts_with("import ") || t.starts_with("import\"") || t.starts_with("import'")) && !ml_line_dynamic_import(t) {
            let stmt = t;
            while !stmt.contains(";") && !(stmt.index_of("\"") >= 0 && stmt.index_of("\"", stmt.index_of("\"") + 1) >= 0) && !(stmt.index_of("'") >= 0 && stmt.index_of("'", stmt.index_of("'") + 1) >= 0) && i + 1 < lines.length {
                i++;
                stmt = stmt + " " + lines[i].trim();
            }
            let tr = import_transformed(st, stmt, base_file, rw, deps);
            if st.err != "" { return false }
            body = body + tr;
            i++;
            continue
        }
        if t.starts_with("export ") {
            let rest = t[7:t.length].trim();
            if rest.starts_with("default") {
                let dr = rest[7:rest.length].trim();
                if dr.starts_with("async function") || dr.starts_with("function") || dr.starts_with("class") {
                    let transformed = dr;
                    let local = "";
                    if dr.starts_with("async function") {
                        let after_kw = dr[14:dr.length].trim();
                        if after_kw.starts_with("*") { after_kw = after_kw[1:after_kw.length].trim(); }
                        if after_kw.starts_with("(") {
                            transformed = "async function __default" + dr[14:dr.length];
                            local = "__default"
                        } else {
                            local = read_ident(dr, 15, dr.length);
                            if local == "" { st.err = "invalid default export"; return false }
                        }
                    } else if dr.starts_with("function") {
                        let after_kw = dr[8:dr.length].trim();
                        if after_kw.starts_with("*") { after_kw = after_kw[1:after_kw.length].trim(); }
                        if after_kw.starts_with("(") {
                            transformed = "function __default" + dr[8:dr.length];
                            local = "__default"
                        } else {
                            local = read_ident(dr, 8, dr.length);
                            if local == "" { st.err = "invalid default export"; return false }
                        }
                    } else {
                        let after_kw = dr[5:dr.length].trim();
                        if after_kw.starts_with("{") || after_kw.starts_with("extends") {
                            transformed = "class __default" + dr[5:dr.length];
                            local = "__default"
                        } else {
                            local = read_ident(dr, 5, dr.length);
                            if local == "" { st.err = "invalid default export"; return false }
                        }
                    }
                    body = body + transformed + "\n";
                    if !is_main { exports = add_export_line(exports, "default", local) }
                } else {
                    if dr == "" { st.err = "empty default export"; return false }
                    body = body + "const __default = " + dr + "\n";
                    if !is_main { exports = add_export_line(exports, "default", "__default") }
                }
                i++;
                continue
            }
            if rest.starts_with("{") {
                let close = rest.index_of("}", 1);
                if close < 0 { st.err = "invalid export list"; return false }
                let inner = rest[1:close];
                let after = rest[close + 1:rest.length].trim();
                if after.starts_with("from") {
                    let path = quote_path(after, 0);
                    let resolved = resolve_spec(base_file, path);
                    if !load_mod(st, resolved) { return false }
                    if is_main { body = body + "__reexport(__exports, __module(\"" + resolved + "\"));\n"; }
                    else { exports = named_getters(exports, inner, "__module(\"" + resolved + "\")"); }
                } else if !is_main {
                    exports = local_named_getters(exports, inner);
                }
                i++;
                continue
            }
            if rest.starts_with("*") {
                let path = quote_path(rest, 0);
                let resolved = resolve_spec(base_file, path);
                if !load_mod(st, resolved) { return false }
                if !is_main { body = body + "__reexport(__exports, __module(\"" + resolved + "\"));\n"; }
                i++;
                continue
            }
            if rest.starts_with("const ") || rest.starts_with("let ") || rest.starts_with("var ") {
                let full_stmt = rest;
                let bal = 0;
                let j = 0;
                let last_sig = 0;
                while j < full_stmt.length {
                    let c = full_stmt.byte_at(j);
                    if c == 40 || c == 123 || c == 91 { bal++; }
                    else if c == 41 || c == 125 || c == 93 { bal--; }
                    if c != 32 && c != 9 && c != 59 { last_sig = c; }
                    j++;
                }
                while (bal > 0 || last_sig == 61 || last_sig == 43 || last_sig == 45 || last_sig == 44 || last_sig == 42 || last_sig == 63 || last_sig == 58) && i + 1 < lines.length {
                    i++;
                    full_stmt = full_stmt + " " + lines[i].trim();
                    bal = 0;
                    j = 0;
                    last_sig = 0;
                    while j < full_stmt.length {
                        let c = full_stmt.byte_at(j);
                        if c == 40 || c == 123 || c == 91 { bal++; }
                        else if c == 41 || c == 125 || c == 93 { bal--; }
                        if c != 32 && c != 9 && c != 59 { last_sig = c; }
                        j++;
                    }
                }
                body = body + full_stmt + "\n";
                if !is_main { exports = export_decl_names(exports, full_stmt) }
                i++;
                continue
            }
            if rest.starts_with("function ") || rest.starts_with("async function") || rest.starts_with("class ") || rest.starts_with("function*") {
                body = body + rest + "\n";
                if !is_main {
                    let local = "";
                    if rest.starts_with("function*") {
                        local = read_ident(rest, 9, rest.length);
                    } else if rest.starts_with("function") {
                        local = read_ident(rest, 8, rest.length);
                    } else if rest.starts_with("async function") {
                        let p = 14;
                        if p < rest.length && rest.byte_at(p) == 42 { p++; }
                        local = read_ident(rest, p, rest.length);
                    } else {
                        local = read_ident(rest, 5, rest.length);
                    }
                    if local == "" { st.err = "invalid export declaration"; return false }
                    exports = add_export_line(exports, local, local);
                }
                i++;
                continue
            }
            body = body + rest + "\n";
            i++;
            continue
        }
        body = body + line + "\n";
        i++;
    }
    let final_body = rewrite_idents(body, rw[0]);
    let final_exports = rewrite_idents(exports, rw[0]);
    let expanded_body = transform_dyn_imports(st, final_body, base_file);
    if st.err != "" { return false }
    final_body = expanded_body;
    st.body = final_body;
    st.exports = final_exports;
    st.deps = deps[0];
    true
}

def cache_has(st: ModState, path: str) -> bool {
    for i in 0..st.count {
        if st.keys[i] == path { return true }
    }
    false
}

def load_mod(st: ModState, path: str) -> bool {
    if st.err != "" { return false }
    let p = norm_path(path);
    if cache_has(st, p) { return true }
    if st.count >= 64 { st.err = "too many modules"; return false }
    st.keys[st.count] = p;
    st.count = st.count + 1;
    let txt = "";
    match fs.read_text(p, 1048576) {
        { value: v } => { txt = v },
        { error: e } => { let _ = e; st.err = "cannot read module " + p; return false }
    }
    if !process_module_source(st, txt, p, false) { return false }
    st.out = st.out + "__def(\"" + p + "\", function(__exports){\n" + st.exports + st.deps + st.body + "});\n";
    true
}

def rt_record_error(st: ModState, id: str, msg: str) -> void {
    if st.err_n < 64 {
        st.err_ids[st.err_n] = id;
        st.err_msgs[st.err_n] = msg;
        st.err_n = st.err_n + 1;
    }
}

def rt_preload(st: ModState, path: str) -> void {
    let p = norm_path(path);
    if cache_has(st, p) || ml_is_entry(p) || st.rt_count >= 48 { return }
    for i in 0..st.err_n { if st.err_ids[i] == p { return } }
    let txt = "";
    match fs.read_text(p, 65536) {
        { value: v } => { txt = v },
        { error: e } => { let _ = e; return }
    }
    let old_count = st.count;
    let old_out = st.out;
    st.keys[st.count] = p;
    st.count = st.count + 1;
    st.err = "";
    let ok = process_module_source(st, txt, p, false);
    if !ok || st.err != "" {
        st.out = old_out;
        st.count = old_count;
        st.err = "";
        rt_record_error(st, p, "module has invalid syntax");
        return
    }
    let wrapper = "__def(\"" + p + "\", function(__exports){\n" + st.exports + st.deps + st.body + "});\n";
    let viso = isolate.create(1000);
    let vok = viso.valid;
    if vok {
        vok = isolate.load_source_bytes(viso, wrapper) && lexer.tokenize(viso) && compiler.compile(viso);
    }
    if viso.valid { isolate.destroy(viso); }
    if !vok {
        st.out = old_out;
        st.count = old_count;
        st.err = "";
        rt_record_error(st, p, "module has invalid syntax");
        return
    }
    st.out = st.out + wrapper;
    st.rt_count = st.rt_count + 1;
    st.err = "";
}

def rt_scan_dir(st: ModState, dir: str, depth: long) -> void {
    if depth > 8 || st.rt_count >= 48 { return }
    match fs.list_dir(dir) {
        { value: names } => {
            for i in 0..names.length {
                if st.rt_count >= 48 { break }
                let name = names[i];
                let full = dir == "/" ? "/" + name : dir + "/" + name;
                if name.ends_with(".js") || name.ends_with(".mjs") {
                    rt_preload(st, full);
                } else if depth < 8 {
                    rt_scan_dir(st, full, depth + 1);
                }
            }
        },
        { error: e } => { let _ = e; }
    }
}

def rt_scan_roots(st: ModState) -> void {
    for i in 0..st.root_n {
        rt_scan_dir(st, st.roots[i], 0);
    }
}

def expand_main(path: str, src: str, errbox: [str; 1]) -> str {
    let st: ModState = {
        keys: [""; 64], count: 0, out: "", deps: "", body: "", exports: "", err: "",
        roots: [""; 16], root_n: 0, rt_count: 0,
        err_ids: [""; 64], err_msgs: [""; 64], err_n: 0
    };
    if !process_module_source(st, src, path, true) { errbox[0] = st.err; return "" }
    if st.err != "" { errbox[0] = st.err; return "" }
    errbox[0] = "";
    let main_body = st.body;
    let main_deps = st.deps;
    for i in 0..ML_ROOT_N {
        if i < 16 {
            st.roots[i] = norm_root(ml_root_str(i));
            st.root_n = st.root_n + 1;
        }
    }
    rt_scan_roots(st);
    let roots_js = "let __yjs_roots = [";
    for i in 0..st.root_n {
        if i > 0 { roots_js = roots_js + ", "; }
        roots_js = roots_js + "\"" + st.roots[i] + "\"";
    }
    roots_js = roots_js + "];\n";
    let errors_js = "let __yjs_errors = Object.create(null);\n";
    for i in 0..st.err_n {
        errors_js = errors_js + "__yjs_errors[\"" + st.err_ids[i] + "\"] = \"" + st.err_msgs[i] + "\";\n";
    }
    let prelude = "\"use strict\"; let __mods = Object.create(null);\n"
        + "let __modfns = Object.create(null);\n"
        + "function __def(id, fn){ if (__modfns[id] === undefined && __mods[id] === undefined && __yjs_errors[id] === undefined) __modfns[id] = fn; }\n"
        + "function __module(id){ let e = __mods[id]; if (e !== undefined) return e; if (__yjs_errors[id] !== undefined) throw new SyntaxError(__yjs_errors[id]); let fn = __modfns[id]; if (!fn) throw new TypeError('Cannot find module'); e = __mods[id] = {}; __modfns[id] = null; try { fn(e); } catch (err) { delete __mods[id]; throw err; } return e; }\n"
        + "function __reexport(t, s){ Object.keys(s).forEach(function(k){ if (Object.prototype.hasOwnProperty.call(t, k)) return; Object.defineProperty(t, k, { enumerable: true, configurable: true, get: function(){ return s[k]; } }); }); }\n"
        + "function __yjs_normroot(r){ while (r.length > 1 && r.charAt(r.length - 1) === '/') r = r.slice(0, -1); return r; }\n"
        + "function __yjs_resolve(spec, base){ let s = '' + spec; if (s.length === 0) return null; let p; if (s.charCodeAt(0) === 47) p = s; else { let bi = base.lastIndexOf('/'); let dir = bi < 0 ? '.' : (bi === 0 ? '/' : base.slice(0, bi)); p = dir + '/' + s; } if (p.charCodeAt(0) !== 47) p = '/' + p; let segs = p.split('/'); let out = []; for (let i = 0; i < segs.length; i++){ let seg = segs[i]; if (seg === '' || seg === '.') continue; if (seg === '..') { if (out.length > 0) out.pop(); continue; } out.push(seg); } return '/' + out.join('/'); }\n"
        + "function __yjs_allowed(id){ for (let i = 0; i < __yjs_roots.length; i++){ let r = __yjs_normroot(__yjs_roots[i]); if (r === '/' || id === r || id.indexOf(r + '/') === 0) return true; } return false; }\n"
        + "function __yjs_import(spec, base){ return Promise.resolve().then(function(){ let id = __yjs_resolve(spec, base); if (id === null) throw new TypeError('Invalid module specifier'); if (__mods[id] !== undefined || __modfns[id] !== undefined || __yjs_errors[id] !== undefined) return __module(id); if (__yjs_allowed(id)) throw new TypeError('Cannot find module'); throw new Error('fs capability denied: cannot read module'); }); }\n"
        + roots_js + errors_js;
    prelude + st.out + main_deps + main_body
}
