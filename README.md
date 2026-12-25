# yjs

A standalone, capability-sandboxed JavaScript runtime and native x86-64 JIT compiler written in **Y** (`ycc`).

`yjs` is built for deterministic, zero-host-heap-growth execution: it compiles with `--gc=never`, runs all VM, JIT, GC, and host I/O hot paths as `noalloc`, isolates all JavaScript memory inside `PROT_NONE`-guarded `mmap` slabs with deterministic mark/sweep cycle collection, and enforces W^X (`PROT_RW` emit → `PROT_RX` execute) on JIT code pages.

## Highlights

- **ES6–ES2025 core language & built-ins**: Classes (fields, private fields/methods, static blocks, computed accessors, TDZ), destructuring and full iterator protocol, generators, async/await, async generators, `for await`, top-level `await`, static and dynamic ESM with circular live bindings, Promises/A+ (`then`/`catch`/`finally`, combinators, `Promise.try`, `Promise.withResolvers`, species/subclasses), `Array.fromAsync`, Proxy/Reflect, BigInt, TypedArrays (with `fromBase64`/`toBase64`/`fromHex`/`toHex`), Map/Set/WeakMap/WeakSet (including ES2025 set methods), RegExp (lookaround, lookbehind, named groups, backreferences), `structuredClone`, `Object.groupBy`, `AggregateError`, and strict-mode semantics.
- **Native x86-64 JIT**: Loop-region and full-function `OP_CALL`/`OP_RET` native code generation with SSE2 `f64` arithmetic, monomorphic property inline-cache guards, dense array fast paths, and multi-frame bailout/exception unwinding into the bytecode VM (measured **582× speedup** on `fib(25)` with `heap_delta=0` and 100% interpreter/JIT parity).
- **Security & memory invariants**:
  - Compiled with `gc = "never"` and `harden = "strict,-mdwe,-no-raw"` (`y.toml`).
  - `PROT_NONE`-guarded `mmap` slabs with hard OOM ceilings and zero teardown leaks.
  - W^X JIT code slab (never simultaneously writable and executable).
  - Deny-by-default capability flags for filesystem and network access, `openat2(..., RESOLVE_BENEATH)` path confinement, and resolved-IP SSRF/DNS-rebinding protection.
- **Host & Web APIs**: Event loop, timers, microtasks, WPT-conformant `URL` and `URLSearchParams`, `TextEncoder`/`TextDecoder`, `AbortController`/`AbortSignal`, standalone `Headers`, `crypto` (`getRandomValues`, `randomUUID`), `performance.now`, `DebugHook`, capability-gated `fs`, and HTTP/HTTPS `fetch` (DNS resolution, redirects with capability re-check, `gzip`/`deflate` decompression, streaming `Response.body.getReader()`, and mandatory TLS certificate verification).

## Building

Requires `ycc` on Linux x86-64:

```bash
ycc build -W extra .
```

This produces three binaries in `build/`:
- `build/yjs` — CLI runtime
- `build/yjs-test` — core Phase 1 test suite (360 checks)
- `build/yjs-modern-test` — modern language, JIT, and built-in test suite (2,422 checks)

## Usage

```bash
./build/yjs [OPTIONS] (-e CODE | FILE)
```

### CLI Options

| Flag | Description |
| --- | --- |
| `--jit` | Run with native x86-64 JIT enabled (default). |
| `--no-jit` | Run in bytecode interpreter mode only. |
| `--bench` | Run both interpreter and JIT modes and report timing/speedup. |
| `--fuel N` | Set execution instruction fuel budget (default: `10000000`). |
| `--allow-read=DIR` | Grant read access to an absolute directory path (repeatable; confined via `openat2` `RESOLVE_BENEATH`). |
| `--allow-write=DIR` | Grant write access to an absolute directory path (repeatable; confined via `openat2` `RESOLVE_BENEATH`). |
| `--allow-net=HOST[:PORT]` | Grant outbound network access to `HOST`, `HOST:PORT`, or `HOST:*` (repeatable). |
| `--tls-ca=PATH` | Specify an absolute path to a PEM CA bundle for HTTPS certificate verification. |
| `-e CODE` | Evaluate inline JavaScript code. |
| `-h`, `--help` | Print CLI usage. |

### Examples

```bash
# Evaluate inline JavaScript
./build/yjs -e 'return [1, 2, 3].map(x => x * x).join(",");'

# Compare interpreter vs JIT performance
./build/yjs --bench -e 'function fib(n){ return n < 2 ? n : fib(n-1) + fib(n-2); } return fib(25);'

# Run an ES module with read capability
./build/yjs --allow-read=/path/to/app /path/to/app/main.js

# Fetch JSON over HTTPS with an explicit network capability
./build/yjs --allow-net=example.com:443 -e 'return fetch("https://example.com/").then(r => r.status);'
```

## Testing & Conformance

Run the full build, unit tests, capability smoke tests, and external conformance suites:

```bash
YJS_STRICT_EXTERNAL=1 bash tests/run_all.sh
```

Run the targeted Test262 suite in JIT mode:

```bash
python3 tests/run_test262.py --root tests/external/test262 --yjs ./build/yjs --mode jit --jobs 8 \
  --skip-feature immutable-arraybuffer --skip-feature await-dictionary \
  --skip-feature cross-realm --skip-include detachArrayBuffer.js
```

### Verified Conformance Summary

| Suite | Result | Notes |
| --- | --- | --- |
| `yjs-test` | **360 / 360** (100%) | Core VM, GC, NaN-boxing, hardening, W^X |
| `yjs-modern-test` | **2,422 / 2,422** (100%) | ES6–ES2025, JIT calls/bailouts, `Headers` |
| WPT URL (`urltestdata.json`) | **987 / 987** (100%) | Both `interp` and `jit`, **0 parity diffs** |
| Promises/A+ adapter | **19 / 19** (100%) | Core deferred adapter contract, `heap_delta=0` |
| Targeted Test262 (`interp` & `jit`) | **2,340 / 2,340** (100%) | `Array.fromAsync`, `Promise`, `Uint8Array`, `async-generator`, `async-arrow-function` (96 capability skips, 0 crashes) |

See `tests/external/SCORECARD.md` for full breakdown and pinned commit hashes.

## Project Layout

```text
y.toml                     Package manifest (gc=never, strict hardening)
src/
  main.y                   CLI argument parser, capability wiring, runner
  value.y                  NaN-boxed JS value representation and type tags
  isolate.y                Slab allocator, mark/sweep GC, shapes, capabilities
  lexer.y                  JavaScript tokenizer (Unicode escapes, regex, templates)
  compiler.y               Parser, early-error checks, bytecode & exception-table emitter
  vm.y                     Bytecode interpreter, inline caches, async/generator frames
  jit.y                    W^X x86-64 JIT compiler (loops, native calls, multi-frame bailout)
  ops.y                    ECMAScript abstract operations, coercions, number formatting
  builtins.y               Standard library, URL/WPT parser, Headers, fs, DNS/TLS fetch
  bigint.y                 Arbitrary-precision BigInt arithmetic and formatting
  module_loader.y          Static & dynamic ESM loader with live bindings and cycle support
  native_ids.y             Native builtin function ID table
tests/
  run_all.sh               End-to-end build, test, smoke, and conformance gate
  phase1_test.y            Core runtime & GC tests
  modern_test.y            ES6–ES2025, JIT, and host API tests
  wpt_url_runner.py        WPT URL conformance runner (interp/jit parity)
  run_test262.py           Parallel Test262 runner (strict/non-strict/async/module/negative)
  run_external.sh          External suite orchestrator
  external/SCORECARD.md    Pinned external suite baseline and results
```

## Current Scope & Limitations

- **Platform**: Linux x86-64 only (no ARM64 JIT backend).
- **Test262 scope**: Verified against a 2,340-variant targeted subset rather than the full ~50,000-test upstream Test262 repository.
- **Unimplemented Web / ES specs**: `Intl` (ECMA-402), WebAssembly, `SharedArrayBuffer`/`Atomics`/Workers, `WeakRef`/`FinalizationRegistry`, `Temporal`, `ShadowRealm`/multi-realm, resizable/detached `ArrayBuffer`, and full WHATWG Streams (`WritableStream`/`TransformStream`/piping).
- **Networking**: HTTPS uses `/usr/bin/openssl s_client` via raw syscalls (HTTP/1.1 only; no HTTP/2 or keep-alive connection pooling).
