#!/usr/bin/env bash
# Run the full local conformance/leak gate: build + both test binaries.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
ycc build
out1="$(./build/yjs-test)"
echo "$out1" | tail -n 1
echo "$out1" | grep -q "checks passed" || { echo "phase1 suite failed" >&2; exit 1; }
out2="$(./build/yjs-modern-test)"
echo "$out2" | tail -n 1
echo "$out2" | grep -q "checks passed" || { echo "modern suite failed" >&2; exit 1; }
# CLI static ESM module smoke test (live bindings + defaults + namespaces).
tmp="$(mktemp -d)"
srv_pid=""
cleanup() {
  if [ -n "${srv_pid:-}" ]; then
    kill "$srv_pid" 2>/dev/null || true
    wait "$srv_pid" 2>/dev/null || true
  fi
  rm -rf "$tmp"
}
trap cleanup EXIT
cat > "$tmp/counter.js" <<'JS'
export let count = 0;
export function inc() { count++; return count; }
export default function read() { return count; }
JS
cat > "$tmp/main.js" <<'JS'
import read, { count, inc as bump } from './counter.js';
let before = count;
bump();
let after = count;
bump();
return [before, after, count, read()].join(':');
JS
mod_out="$(./build/yjs --no-jit "$tmp/main.js")"
case "$mod_out" in
  *0:1:2:2*) ;;
  *) echo "module smoke test failed: $mod_out" >&2; exit 1 ;;
esac
echo "module smoke: $mod_out"
cat > "$tmp/strict_mod.js" <<'JS'
export function thisKind(){ return this === undefined ? 'strict' : 'sloppy'; }
JS
cat > "$tmp/strict_main.js" <<'JS'
import { thisKind } from './strict_mod.js';
let r; try { undeclaredModuleVar = 1; r = 'bad'; } catch(e) { r = e.name; }
return thisKind() + ':' + r;
JS
strict_out="$(./build/yjs --no-jit "$tmp/strict_main.js")"
case "$strict_out" in
  *strict:ReferenceError*) ;;
  *) echo "module strict smoke test failed: $strict_out" >&2; exit 1 ;;
esac
echo "module strict smoke: $strict_out"
# Circular ESM: hoisted functions, live bindings, and TDZ errors.
cat > "$tmp/cyc_a.js" <<'JS'
import { bg } from './cyc_b.js';
export function af(){ return 'A'; }
export const av = bg();
export let count = 1;
export function setCount(v){ count = v; }
JS
cat > "$tmp/cyc_b.js" <<'JS'
import { af, count } from './cyc_a.js';
export function bg(){ return 'B' + af(); }
export function readCount(){ return count; }
JS
cat > "$tmp/main_cycle.js" <<'JS'
import { av, setCount } from './cyc_a.js';
import { readCount } from './cyc_b.js';
let before = readCount(); setCount(5); let after = readCount();
return av + ':' + before + ':' + after;
JS
cycle_out="$(./build/yjs --no-jit "$tmp/main_cycle.js")"
case "$cycle_out" in
  *"BA:1:5"*) ;;
  *) echo "circular ESM smoke test failed: $cycle_out" >&2; exit 1 ;;
esac
cat > "$tmp/tdz_a.js" <<'JS'
import { got } from './tdz_b.js';
export let ta = 1;
JS
cat > "$tmp/tdz_b.js" <<'JS'
import { ta } from './tdz_a.js';
export let got = ta;
JS
cat > "$tmp/tdz_main.js" <<'JS'
import './tdz_a.js';
return 'bad';
JS
if ./build/yjs --no-jit "$tmp/tdz_main.js" >"$tmp/tdz.out" 2>"$tmp/tdz.err"; then
  echo "circular ESM TDZ test unexpectedly succeeded" >&2; exit 1
fi
grep -q "ReferenceError" "$tmp/tdz.err" || { echo "circular ESM TDZ test did not report ReferenceError" >&2; exit 1; }
# Dynamic import with literal specifiers (top-level await and nested module).
cat > "$tmp/dyn.js" <<'JS'
export const value = 42;
export function dbl(n){ return n * 2; }
JS
cat > "$tmp/dyn_main.js" <<'JS'
let m = await import('./dyn.js');
return m.value + ':' + m.dbl(4);
JS
dyn_out="$(./build/yjs --no-jit "$tmp/dyn_main.js")"
case "$dyn_out" in
  *"42:8"*) ;;
  *) echo "dynamic import smoke test failed: $dyn_out" >&2; exit 1 ;;
esac
cat > "$tmp/dyn_helper.js" <<'JS'
export async function loadDyn(){ let m = await import('./dyn.js'); return m.value; }
JS
cat > "$tmp/dyn_main2.js" <<'JS'
import { loadDyn } from './dyn_helper.js';
return await loadDyn();
JS
dyn_out2="$(./build/yjs "$tmp/dyn_main2.js")"
case "$dyn_out2" in
  *42*) ;;
  *) echo "dynamic import in module smoke test failed: $dyn_out2" >&2; exit 1 ;;
esac
# Non-literal computed dynamic import: capability-gated preloaded modules under --allow-read roots.
dyncomp="$tmp/dyncomp"
mkdir -p "$dyncomp/sub"
cat > "$dyncomp/dyn_mod.js" <<'JS'
export const value = 42;
export function dbl(n){ return n * 2; }
JS
cat > "$dyncomp/sub/target.js" <<'JS'
export const value = 77;
JS
cat > "$dyncomp/sub/loader.js" <<'JS'
export async function load(name){ let m = await import("./" + name + ".js"); return m.value; }
JS
cat > "$dyncomp/comp_main.js" <<'JS'
let n = "dyn_mod";
let m = await import("./" + n + ".js");
let t = await import("./sub/" + "../" + "dyn_mod.js");
return m.value + ':' + m.dbl(4) + ':' + (m === t);
JS
dyn_comp1="$(./build/yjs --no-jit --allow-read="$dyncomp" "$dyncomp/comp_main.js")"
case "$dyn_comp1" in
  *"42:8:true"*) ;;
  *) echo "computed dynamic import smoke failed: $dyn_comp1" >&2; exit 1 ;;
esac
cat > "$dyncomp/comp_nested.js" <<'JS'
import { load } from "./sub/loader.js";
let v = await load("target");
return v;
JS
dyn_comp2="$(./build/yjs --no-jit --allow-read="$dyncomp" "$dyncomp/comp_nested.js")"
case "$dyn_comp2" in
  *77*) ;;
  *) echo "computed dynamic import nested module failed: $dyn_comp2" >&2; exit 1 ;;
esac
cat > "$dyncomp/comp_missing.js" <<'JS'
return import("./" + "nope" + ".js").then(()=> 'bad', e=> e.name + ':' + e.message);
JS
dyn_comp3="$(./build/yjs --no-jit --allow-read="$dyncomp" "$dyncomp/comp_missing.js")"
case "$dyn_comp3" in
  *"TypeError:Cannot find module"*) ;;
  *) echo "computed dynamic import missing-module test failed: $dyn_comp3" >&2; exit 1 ;;
esac
cat > "$dyncomp/bad_syntax.js" <<'JS'
let = ;
JS
cat > "$dyncomp/comp_bad.js" <<'JS'
return import("./" + "bad_syntax" + ".js").then(()=> 'bad', e=> e.name + ':' + e.message);
JS
dyn_comp4="$(./build/yjs --no-jit --allow-read="$dyncomp" "$dyncomp/comp_bad.js")"
case "$dyn_comp4" in
  *"SyntaxError"*) ;;
  *) echo "computed dynamic import bad-syntax test failed: $dyn_comp4" >&2; exit 1 ;;
esac
cat > "$dyncomp/comp_deny.js" <<'JS'
return import("../" + "secret" + ".js").then(()=> 'bad', e=> e.name + ':' + e.message);
JS
dyn_comp5="$(./build/yjs --no-jit --allow-read="$dyncomp" "$dyncomp/comp_deny.js")"
case "$dyn_comp5" in
  *"fs capability denied"*) ;;
  *) echo "computed dynamic import capability-denied test failed: $dyn_comp5" >&2; exit 1 ;;
esac
cat > "$dyncomp/comp_noroot.js" <<'JS'
return import("./" + "dyn_mod" + ".js").then(()=> 'bad', e=> e.name + ':' + e.message);
JS
dyn_comp6="$(./build/yjs --no-jit "$dyncomp/comp_noroot.js")"
case "$dyn_comp6" in
  *"fs capability denied"*) ;;
  *) echo "computed dynamic import no-grant test failed: $dyn_comp6" >&2; exit 1 ;;
esac
cat > "$dyncomp/comp_num.js" <<'JS'
return import(42).then(()=> 'bad', e=> e.name + ':' + e.message);
JS
dyn_comp7="$(./build/yjs --no-jit --allow-read="$dyncomp" "$dyncomp/comp_num.js")"
case "$dyn_comp7" in
  *"TypeError:Cannot find module"*) ;;
  *) echo "computed dynamic import non-string spec test failed: $dyn_comp7" >&2; exit 1 ;;
esac
echo "esm cycle/dynamic smoke: ok"
# Capability-gated fs smoke tests (default deny, read/write grants, traversal, async).
fsdir="$tmp/fsroot"
mkdir -p "$fsdir"
printf 'hello-fs' > "$fsdir/in.txt"
printf 'secret' > "$tmp/secret.txt"
fs_deny="$(./build/yjs --no-jit -e "let r; try { fs.readFileSync('$fsdir/in.txt'); r='bad'; } catch(e) { r=e.message; } return r;")"
case "$fs_deny" in
  *"fs capability denied"*) ;;
  *) echo "fs default-deny test failed: $fs_deny" >&2; exit 1 ;;
esac
fs_read="$(./build/yjs --no-jit --allow-read="$fsdir" -e "return fs.readFileSync('$fsdir/in.txt');")"
case "$fs_read" in
  *hello-fs*) ;;
  *) echo "fs read grant test failed: $fs_read" >&2; exit 1 ;;
esac
fs_write="$(./build/yjs --no-jit --allow-write="$fsdir" -e "fs.writeFileSync('$fsdir/out.txt','written-ok'); return 'ok';")"
case "$fs_write" in
  *ok*) ;;
  *) echo "fs write grant test failed: $fs_write" >&2; exit 1 ;;
esac
[ "$(cat "$fsdir/out.txt" 2>/dev/null)" = "written-ok" ] || { echo "fs write content mismatch" >&2; exit 1; }
fs_trav="$(./build/yjs --no-jit --allow-read="$fsdir" -e "let r; try { fs.readFileSync('$fsdir/../secret.txt'); r='bad'; } catch(e) { r=e.message; } return r;")"
case "$fs_trav" in
  *"invalid path"*) ;;
  *) echo "fs traversal rejection failed: $fs_trav" >&2; exit 1 ;;
esac
fs_async="$(./build/yjs --no-jit --allow-read="$fsdir" -e "return fs.readFile('$fsdir/in.txt').catch(e=>e.message);")"
case "$fs_async" in
  *hello-fs*) ;;
  *) echo "fs async read test failed: $fs_async" >&2; exit 1 ;;
esac
fs_async_deny="$(./build/yjs --no-jit -e "return fs.readFile('$fsdir/in.txt').catch(e=>e.message);")"
case "$fs_async_deny" in
  *"fs capability denied"*) ;;
  *) echo "fs async default-deny test failed: $fs_async_deny" >&2; exit 1 ;;
esac
fs_stat="$(./build/yjs --no-jit --allow-read="$fsdir" -e "let s=fs.statSync('$fsdir/in.txt'); return [s.size,s.isFile(),s.isDirectory(),s.isSymbolicLink()].join(',');")"
case "$fs_stat" in
  *8,true,false,false*) ;;
  *) echo "fs stat test failed: $fs_stat" >&2; exit 1 ;;
esac
fs_stat_dir="$(./build/yjs --no-jit --allow-read="$fsdir" -e "let s=fs.statSync('$fsdir'); return [s.isFile(),s.isDirectory()].join(',');")"
case "$fs_stat_dir" in
  *false,true*) ;;
  *) echo "fs dir stat test failed: $fs_stat_dir" >&2; exit 1 ;;
esac
fs_readdir="$(./build/yjs --no-jit --allow-read="$fsdir" -e "return fs.readdirSync('$fsdir').sort().join(',');")"
case "$fs_readdir" in
  *in.txt*out.txt*) ;;
  *) echo "fs readdir test failed: $fs_readdir" >&2; exit 1 ;;
esac
fs_stat_async="$(./build/yjs --no-jit --allow-read="$fsdir" -e "return fs.stat('$fsdir/in.txt').then(s=>s.size+':'+s.isFile()).catch(e=>e.message);")"
case "$fs_stat_async" in
  *8:true*) ;;
  *) echo "fs async stat test failed: $fs_stat_async" >&2; exit 1 ;;
esac
fs_readdir_async="$(./build/yjs --no-jit --allow-read="$fsdir" -e "return fs.readdir('$fsdir').then(a=>a.sort().join(',')).catch(e=>e.message);")"
case "$fs_readdir_async" in
  *in.txt*out.txt*) ;;
  *) echo "fs async readdir test failed: $fs_readdir_async" >&2; exit 1 ;;
esac
fs_stat_deny="$(./build/yjs --no-jit -e "let r; try { fs.statSync('$fsdir/in.txt'); r='bad'; } catch(e) { r=e.message; } return r;")"
case "$fs_stat_deny" in
  *"fs capability denied"*) ;;
  *) echo "fs stat default-deny test failed: $fs_stat_deny" >&2; exit 1 ;;
esac
ln -s in.txt "$fsdir/link.txt"
ln -s ../secret.txt "$fsdir/escape.txt"
fs_lstat="$(./build/yjs --no-jit --allow-read="$fsdir" -e "let a=fs.statSync('$fsdir/link.txt'); let b=fs.lstatSync('$fsdir/link.txt'); let c=fs.lstatSync('$fsdir/in.txt'); return [a.isFile(),a.isSymbolicLink(),b.isSymbolicLink(),c.isFile(),c.isSymbolicLink()].join(',');")"
case "$fs_lstat" in
  *"true,false,true,true,false"*) ;;
  *) echo "fs lstat symlink test failed: $fs_lstat" >&2; exit 1 ;;
esac
fs_lstat_async="$(./build/yjs --no-jit --allow-read="$fsdir" -e "return fs.lstat('$fsdir/link.txt').then(s=>s.isSymbolicLink()).catch(e=>e.message);")"
case "$fs_lstat_async" in
  *true*) ;;
  *) echo "fs async lstat test failed: $fs_lstat_async" >&2; exit 1 ;;
esac
python3 - "$fsdir" <<'PY'
import os, sys
d = sys.argv[1]
data = bytes(range(256)) * 781 + bytes(range(64))
open(os.path.join(d, "bin.dat"), "wb").write(data)
open(os.path.join(d, "big.dat"), "wb").write(b"x" * 262145)
PY
fs_bin_read="$(./build/yjs --no-jit --allow-read="$fsdir" -e "let u=fs.readFileSync('$fsdir/bin.dat',null); let a=fs.readFileSync('$fsdir/bin.dat',{encoding:null}); let ab=fs.readFileSync('$fsdir/bin.dat',{as:'arraybuffer'}); return [(u instanceof Uint8Array),(a instanceof Uint8Array),(ab instanceof ArrayBuffer),u.length,a.length,ab.byteLength,u[0],u[255],u[199999]].join('|');")"
case "$fs_bin_read" in
  *"true|true|true|200000|200000|200000|0|255|63"*) ;;
  *) echo "fs binary read test failed: $fs_bin_read" >&2; exit 1 ;;
esac
fs_bin_write="$(./build/yjs --no-jit --allow-read="$fsdir" --allow-write="$fsdir" -e "let u=fs.readFileSync('$fsdir/bin.dat',null); fs.writeFileSync('$fsdir/bin.out',u); let ab=fs.readFileSync('$fsdir/bin.dat',{as:'arraybuffer'}); fs.writeFileSync('$fsdir/bin2.out',ab); return fs.readFileSync('$fsdir/bin2.out',{as:'arraybuffer'}).byteLength;")"
cmp "$fsdir/bin.dat" "$fsdir/bin.out" || { echo "fs binary Uint8Array write mismatch" >&2; exit 1; }
cmp "$fsdir/bin.dat" "$fsdir/bin2.out" || { echo "fs binary ArrayBuffer write mismatch" >&2; exit 1; }
case "$fs_bin_write" in
  *200000*) ;;
  *) echo "fs binary write length test failed: $fs_bin_write" >&2; exit 1 ;;
esac
fs_bin_write_async="$(./build/yjs --no-jit --allow-read="$fsdir" --allow-write="$fsdir" -e "let u=fs.readFileSync('$fsdir/bin.dat',null); return fs.writeFile('$fsdir/bin3.out',u).then(()=>'ok');")"
case "$fs_bin_write_async" in
  *ok*) ;;
  *) echo "fs async binary write test failed: $fs_bin_write_async" >&2; exit 1 ;;
esac
cmp "$fsdir/bin.dat" "$fsdir/bin3.out" || { echo "fs async binary write mismatch" >&2; exit 1; }
fs_bin_async="$(./build/yjs --no-jit --allow-read="$fsdir" -e "return fs.readFile('$fsdir/bin.dat',null).then(u=>u.length+':'+u[255]);")"
case "$fs_bin_async" in
  *"200000:255"*) ;;
  *) echo "fs async binary read test failed: $fs_bin_async" >&2; exit 1 ;;
esac
fs_bin_too_big="$(./build/yjs --no-jit --allow-read="$fsdir" -e "try { fs.readFileSync('$fsdir/big.dat',null); return 'bad'; } catch(e) { return e.name+':'+e.message; }")"
case "$fs_bin_too_big" in
  *"RangeError:file too large"*) ;;
  *) echo "fs binary size limit test failed: $fs_bin_too_big" >&2; exit 1 ;;
esac
fs_escape="$(./build/yjs --no-jit --allow-read="$fsdir" -e "let r; try { r=fs.readFileSync('$fsdir/escape.txt'); } catch(e) { r='ERR:'+e.message; } return r;")"
case "$fs_escape" in
  *"ERR:fs operation failed"*) ;;
  *) echo "fs symlink escape test failed: $fs_escape" >&2; exit 1 ;;
esac
echo "fs capability smoke: ok"
# Capability-gated fetch smoke tests (default deny, grants, headers, body, abort).
portfile="$tmp/http_port"
cat > "$tmp/httpsrv.py" <<'PY'
import socket, sys, gzip, zlib
s = socket.socket()
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", 0))
s.listen(48)
sport = s.getsockname()[1]
open(sys.argv[1], "w").write(str(sport))
def read_req(c):
    data = b""
    while b"\r\n\r\n" not in data:
        chunk = c.recv(4096)
        if not chunk:
            break
        data += chunk
    head, sep, rest = data.partition(b"\r\n\r\n")
    lines = head.split(b"\r\n")
    if not lines or not lines[0]:
        return b"", b"", {}, b""
    parts = lines[0].split(b" ", 2)
    method = parts[0]
    path = parts[1] if len(parts) > 1 else b"/"
    headers = {}
    for line in lines[1:]:
        if b":" in line:
            k, v = line.split(b":", 1)
            headers[k.strip().lower()] = v.strip()
    cl = int(headers.get(b"content-length", b"0") or b"0")
    while len(rest) < cl:
        chunk = c.recv(4096)
        if not chunk:
            break
        rest += chunk
    return method, path, headers, rest[:cl]
for _ in range(48):
    try:
        c, _a = s.accept()
    except OSError:
        break
    try:
        method, path, headers, body = read_req(c)
        if path.startswith(b"/echo"):
            ct = headers.get(b"content-type", b"")
            xt = headers.get(b"x-test", b"")
            out = method + b"|" + body + b"|" + ct + b"|" + xt
            c.sendall(b"HTTP/1.1 200 OK\r\nContent-Length: " + str(len(out)).encode() + b"\r\n\r\n" + out)
            continue
        if path.startswith(b"/redir303"):
            c.sendall(b"HTTP/1.1 303 See Other\r\nLocation: /echo\r\nContent-Length: 0\r\n\r\n")
            continue
        if path.startswith(b"/redir307"):
            c.sendall(b"HTTP/1.1 307 Temporary Redirect\r\nLocation: /echo\r\nContent-Length: 0\r\n\r\n")
            continue
        if b"/chunked" in path:
            c.sendall(b"HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nTransfer-Encoding: chunked\r\n\r\n5\r\nHELLO\r\n6\r\n WORLD\r\n0\r\n\r\n")
            continue
        if b"/redir" in path:
            c.sendall(b"HTTP/1.1 302 Found\r\nLocation: /x\r\nContent-Length: 0\r\n\r\n")
            continue
        if b"/badredir" in path:
            c.sendall(b"HTTP/1.1 302 Found\r\nLocation: http://127.0.0.2:" + str(sport).encode() + b"/x\r\nContent-Length: 0\r\n\r\n")
            continue
        if b"/loop" in path:
            c.sendall(b"HTTP/1.1 302 Found\r\nLocation: /loop\r\nContent-Length: 0\r\n\r\n")
            continue
        if b"/gzip" in path:
            body = gzip.compress(b'{"gz":"ok","n":42}')
            c.sendall(b"HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Encoding: gzip\r\nSet-Cookie: a=1\r\nSet-Cookie: b=2\r\nContent-Length: " + str(len(body)).encode() + b"\r\n\r\n" + body)
            continue
        if b"/deflate" in path:
            body = zlib.compress(b"DEFLATE_OK_" * 20)
            c.sendall(b"HTTP/1.1 200 OK\r\nContent-Encoding: deflate\r\nContent-Length: " + str(len(body)).encode() + b"\r\n\r\n" + body)
            continue
        if b"/stream" in path:
            body = b"S" * 20000 + b"E" * 5000
            c.sendall(b"HTTP/1.1 200 OK\r\nContent-Length: " + str(len(body)).encode() + b"\r\n\r\n" + body)
            continue
        if b"/json" in path:
            body = b'{"a":1,"b":"x"}'
            hdr = b"Content-Type: application/json\r\nContent-Length: 16"
        elif b"/bytes" in path:
            body = b"ABC"
            hdr = b"Content-Type: application/octet-stream\r\nContent-Length: 3"
        else:
            body = b"HELLO"
            hdr = b"Content-Type: text/plain\r\nContent-Length: 5"
        c.sendall(b"HTTP/1.1 200 OK\r\n" + hdr + b"\r\n\r\n" + body)
    finally:
        c.close()
PY
python3 "$tmp/httpsrv.py" "$portfile" &
srv_pid=$!
for _i in $(seq 1 100); do [ -s "$portfile" ] && break; sleep 0.05; done
[ -s "$portfile" ] || { echo "fetch smoke server did not start" >&2; exit 1; }
hport="$(cat "$portfile")"
fetch_deny="$(./build/yjs --no-jit -e "return fetch('http://127.0.0.1:$hport/x').catch(e=>e.message);")"
case "$fetch_deny" in
  *"fetch is disabled: no network capability granted"*) ;;
  *) echo "fetch default-deny test failed: $fetch_deny" >&2; exit 1 ;;
esac
fetch_text="$(./build/yjs --no-jit --allow-net=127.0.0.1:$hport -e "return fetch('http://127.0.0.1:$hport/x').then(r=>r.text()).then(t=>t.length+':'+t).catch(e=>'ERR:'+e.message);")"
case "$fetch_text" in
  *"5:HELLO"*) ;;
  *) echo "fetch text test failed: $fetch_text" >&2; exit 1 ;;
esac
fetch_headers="$(./build/yjs --no-jit --allow-net=127.0.0.1:$hport -e "return fetch('http://127.0.0.1:$hport/x').then(r=>r.status+':'+r.statusText+':'+r.ok+':'+r.headers.get('content-length')+':'+r.headers.get('content-type')).catch(e=>'ERR:'+e.message);")"
case "$fetch_headers" in
  *"200:OK:true:5:text/plain"*) ;;
  *) echo "fetch headers test failed: $fetch_headers" >&2; exit 1 ;;
esac
fetch_post_str="$(./build/yjs --no-jit --allow-net=127.0.0.1:$hport -e "return fetch('http://127.0.0.1:$hport/echo',{method:'post',headers:{'X-Test':'hi','Content-Type':'text/custom'},body:'abc'}).then(r=>r.text()).catch(e=>'ERR:'+e.message);")"
case "$fetch_post_str" in
  *"POST|abc|text/custom|hi"*) ;;
  *) echo "fetch POST string/header test failed: $fetch_post_str" >&2; exit 1 ;;
esac
fetch_post_u8="$(./build/yjs --no-jit --allow-net=127.0.0.1:$hport -e "return fetch('http://127.0.0.1:$hport/echo',{method:'PATCH',body:new Uint8Array([65,66,67])}).then(r=>r.text()).catch(e=>'ERR:'+e.message);")"
case "$fetch_post_u8" in
  *"PATCH|ABC||"*) ;;
  *) echo "fetch PATCH Uint8Array body test failed: $fetch_post_u8" >&2; exit 1 ;;
esac
fetch_post_usp="$(./build/yjs --no-jit --allow-net=127.0.0.1:$hport -e "let p=new URLSearchParams(); p.append('a','1'); p.append('b','2'); return fetch('http://127.0.0.1:$hport/echo',{method:'POST',body:p}).then(r=>r.text()).catch(e=>'ERR:'+e.message);")"
case "$fetch_post_usp" in
  *"POST|a=1&b=2|application/x-www-form-urlencoded;charset=UTF-8|"*) ;;
  *) echo "fetch URLSearchParams body test failed: $fetch_post_usp" >&2; exit 1 ;;
esac
fetch_post_default_ct="$(./build/yjs --no-jit --allow-net=127.0.0.1:$hport -e "return fetch('http://127.0.0.1:$hport/echo',{method:'POST',body:'abc'}).then(r=>r.text()).catch(e=>'ERR:'+e.message);")"
case "$fetch_post_default_ct" in
  *"POST|abc|text/plain;charset=UTF-8|"*) ;;
  *) echo "fetch default content-type test failed: $fetch_post_default_ct" >&2; exit 1 ;;
esac
fetch_redir303="$(./build/yjs --no-jit --allow-net=127.0.0.1:$hport -e "return fetch('http://127.0.0.1:$hport/redir303',{method:'POST',body:'abc'}).then(r=>r.text()).catch(e=>'ERR:'+e.message);")"
case "$fetch_redir303" in
  *"GET|||"*) ;;
  *) echo "fetch 303 redirect body-drop test failed: $fetch_redir303" >&2; exit 1 ;;
esac
fetch_redir307="$(./build/yjs --no-jit --allow-net=127.0.0.1:$hport -e "return fetch('http://127.0.0.1:$hport/redir307',{method:'POST',body:'abc'}).then(r=>r.text()).catch(e=>'ERR:'+e.message);")"
case "$fetch_redir307" in
  *"POST|abc|text/plain;charset=UTF-8|"*) ;;
  *) echo "fetch 307 redirect preserve-body test failed: $fetch_redir307" >&2; exit 1 ;;
esac
fetch_get_body="$(./build/yjs --no-jit --allow-net=127.0.0.1:$hport -e "return fetch('http://127.0.0.1:$hport/echo',{method:'GET',body:'x'}).then(()=>'bad').catch(e=>e.message);")"
case "$fetch_get_body" in
  *"GET or HEAD cannot have a body"*) ;;
  *) echo "fetch GET-body rejection test failed: $fetch_get_body" >&2; exit 1 ;;
esac
fetch_bad_method="$(./build/yjs --no-jit --allow-net=127.0.0.1:$hport -e "return fetch('http://127.0.0.1:$hport/echo',{method:'BAD METHOD'}).then(()=>'bad').catch(e=>e.message);")"
case "$fetch_bad_method" in
  *"fetch: invalid method"*) ;;
  *) echo "fetch invalid-method test failed: $fetch_bad_method" >&2; exit 1 ;;
esac
fetch_json="$(./build/yjs --no-jit --allow-net=127.0.0.1:$hport -e "return fetch('http://127.0.0.1:$hport/json').then(r=>r.json()).then(j=>j.a+':'+j.b).catch(e=>'ERR:'+e.message);")"
case "$fetch_json" in
  *"1:x"*) ;;
  *) echo "fetch json test failed: $fetch_json" >&2; exit 1 ;;
esac
fetch_ab="$(./build/yjs --no-jit --allow-net=127.0.0.1:$hport -e "return fetch('http://127.0.0.1:$hport/bytes').then(r=>r.arrayBuffer()).then(ab=>new Uint8Array(ab).join(',')).catch(e=>'ERR:'+e.message);")"
case "$fetch_ab" in
  *"65,66,67"*) ;;
  *) echo "fetch arrayBuffer test failed: $fetch_ab" >&2; exit 1 ;;
esac
fetch_bad="$(./build/yjs --no-jit --allow-net=127.0.0.1:$hport -e "return fetch('ftp://127.0.0.1:$hport/x').catch(e=>e.message);")"
case "$fetch_bad" in
  *"unsupported URL"*) ;;
  *) echo "fetch unsupported-scheme test failed: $fetch_bad" >&2; exit 1 ;;
esac
fetch_abort="$(./build/yjs --no-jit --allow-net=127.0.0.1:$hport -e "let c=new AbortController(); c.abort(); return fetch('http://127.0.0.1:$hport/x',{signal:c.signal}).catch(e=>e.message);")"
case "$fetch_abort" in
  *"This operation was aborted"*) ;;
  *) echo "fetch abort test failed: $fetch_abort" >&2; exit 1 ;;
esac
fetch_chunked="$(./build/yjs --no-jit --allow-net=127.0.0.1:$hport -e "return fetch('http://127.0.0.1:$hport/chunked').then(r=>r.text()).catch(e=>'ERR:'+e.message);")"
case "$fetch_chunked" in
  *"HELLO WORLD"*) ;;
  *) echo "fetch chunked test failed: $fetch_chunked" >&2; exit 1 ;;
esac
fetch_redirect="$(./build/yjs --no-jit --allow-net=127.0.0.1:$hport -e "return fetch('http://127.0.0.1:$hport/redir').then(r=>r.text().then(t=>r.url+'|'+t)).catch(e=>'ERR:'+e.message);")"
case "$fetch_redirect" in
  *"/x|HELLO"*) ;;
  *) echo "fetch redirect test failed: $fetch_redirect" >&2; exit 1 ;;
esac
fetch_badredir="$(./build/yjs --no-jit --allow-net=127.0.0.1:$hport -e "return fetch('http://127.0.0.1:$hport/badredir').then(r=>'ok').catch(e=>e.message);")"
case "$fetch_badredir" in
  *"fetch is disabled: no network capability granted"*) ;;
  *) echo "fetch redirect capability test failed: $fetch_badredir" >&2; exit 1 ;;
esac
fetch_loop="$(./build/yjs --no-jit --allow-net=127.0.0.1:$hport -e "return fetch('http://127.0.0.1:$hport/loop').then(r=>'ok').catch(e=>e.message);")"
case "$fetch_loop" in
  *"fetch: too many redirects"*) ;;
  *) echo "fetch redirect loop test failed: $fetch_loop" >&2; exit 1 ;;
esac
fetch_gzip="$(./build/yjs --no-jit --allow-net=127.0.0.1:$hport -e "let h=new Headers([['X-Client','yjs']]); return fetch('http://127.0.0.1:$hport/gzip',{headers:h}).then(async r=>(r.headers instanceof Headers)+':'+r.headers.getSetCookie().join(',')+':'+(await r.json()).gz).catch(e=>'ERR:'+e.message);")"
case "$fetch_gzip" in
  *"true:a=1,b=2:ok"*) ;;
  *) echo "fetch gzip/Headers test failed: $fetch_gzip" >&2; exit 1 ;;
esac
fetch_deflate="$(./build/yjs --no-jit --allow-net=127.0.0.1:$hport -e "return fetch('http://127.0.0.1:$hport/deflate').then(r=>r.text()).then(t=>t.length+':'+t.slice(0,10)).catch(e=>'ERR:'+e.message);")"
case "$fetch_deflate" in
  *"220:DEFLATE_OK"*) ;;
  *) echo "fetch deflate test failed: $fetch_deflate" >&2; exit 1 ;;
esac
fetch_stream="$(./build/yjs --no-jit --allow-net=127.0.0.1:$hport -e "return fetch('http://127.0.0.1:$hport/stream').then(async r=>{ let rd=r.body.getReader(); let l=r.body.locked; let chunks=0,tot=0; while(true){ let x=await rd.read(); if(x.done) break; chunks++; tot+=x.value.length; } rd.releaseLock(); return l+':'+r.body.locked+':'+chunks+':'+tot+':'+r.bodyUsed; }).catch(e=>'ERR:'+e.message);")"
case "$fetch_stream" in
  *"true:false:2:25000:true"*) ;;
  *) echo "fetch stream reader test failed: $fetch_stream" >&2; exit 1 ;;
esac
fetch_dns_fail="$(./build/yjs --no-jit --allow-net=nonexistent.invalid:80 -e "return fetch('http://nonexistent.invalid/').then(()=>'bad').catch(e=>e.message);")"
case "$fetch_dns_fail" in
  *"DNS resolution failed"*) ;;
  *) echo "fetch DNS failure test failed: $fetch_dns_fail" >&2; exit 1 ;;
esac
# Local HTTPS/TLS server smoke test (untrusted cert rejection + verified --tls-ca + gzip + heap_delta=0)
tls_portfile="$tmp/tls_port"
openssl req -x509 -newkey rsa:2048 -nodes -keyout "$tmp/tls.key" -out "$tmp/tls.crt" -days 1 -subj "/CN=localhost" -addext "subjectAltName=DNS:localhost,IP:127.0.0.1" >/dev/null 2>&1
cat > "$tmp/tlssrv.py" <<'PY'
import socket, ssl, sys, gzip
ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
ctx.load_cert_chain(certfile=sys.argv[2], keyfile=sys.argv[3])
s = socket.socket()
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", 0))
s.listen(8)
open(sys.argv[1], "w").write(str(s.getsockname()[1]))
for _ in range(4):
    try:
        rc, _ = s.accept()
        c = ctx.wrap_socket(rc, server_side=True)
        _ = c.recv(4096)
        body = gzip.compress(b'{"tls":"verified"}')
        c.sendall(b"HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Encoding: gzip\r\nContent-Length: " + str(len(body)).encode() + b"\r\n\r\n" + body)
        try: c.unwrap()
        except Exception: pass
        c.close()
    except Exception:
        pass
s.close()
PY
python3 "$tmp/tlssrv.py" "$tls_portfile" "$tmp/tls.crt" "$tmp/tls.key" &
tls_pid=$!
for _i in $(seq 1 100); do [ -s "$tls_portfile" ] && break; sleep 0.05; done
[ -s "$tls_portfile" ] || { echo "tls smoke server did not start" >&2; exit 1; }
tport="$(cat "$tls_portfile")"
fetch_tls_reject="$(./build/yjs --no-jit --allow-net=localhost:$tport -e "return fetch('https://localhost:$tport/x').then(()=>'bad').catch(e=>'REJECT:'+e.message);")"
case "$fetch_tls_reject" in
  *"REJECT:fetch: network error"*) ;;
  *) echo "fetch TLS untrusted-cert rejection test failed: $fetch_tls_reject" >&2; exit 1 ;;
esac
fetch_tls_ok="$(./build/yjs --no-jit --allow-net=localhost:$tport --tls-ca="$tmp/tls.crt" -e "return fetch('https://localhost:$tport/x').then(r=>r.json()).then(j=>j.tls).catch(e=>'ERR:'+e.message);")"
case "$fetch_tls_ok" in
  *"verified"*"heap_delta=0"*) ;;
  *) echo "fetch TLS verified test failed: $fetch_tls_ok" >&2; exit 1 ;;
esac
kill "$tls_pid" 2>/dev/null || true
echo "fetch capability smoke: ok"
# Conformance runner self-tests (always) and optional external suites.
bash "$root/tests/run_external.sh" --self-test >/dev/null
echo "external runner self-test: ok"
python3 tests/run_test262.py --self-test >/dev/null
echo "test262 runner self-test: ok"
if [ "${YJS_SKIP_EXTERNAL:-0}" != "1" ]; then
  if [ -d tests/external/test262 ] || [ -d tests/external/wpt ] || [ -d tests/external/promises-aplus ]; then
    YJS_TEST262_ARGS="${YJS_TEST262_ARGS:---mode ${YJS_EXTERNAL_MODE:-interp} --max-show 3 --jobs ${YJS_EXTERNAL_JOBS:-8} --skip-feature immutable-arraybuffer --skip-feature await-dictionary --skip-feature cross-realm --skip-include detachArrayBuffer.js}" \
      bash "$root/tests/run_external.sh" || {
        if [ "${YJS_STRICT_EXTERNAL:-0}" = "1" ]; then
          exit 1
        fi
        echo "external suite baseline recorded (failures present; set YJS_STRICT_EXTERNAL=1 to gate)" >&2
      }
  fi
fi
