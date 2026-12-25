# External conformance scorecard (Round 85 — verified complete)

Pinned under `tests/external/`:

- `wpt/url/resources/urltestdata.json` — WPT URL test data (987 cases, 252,360 bytes, sha256 `3a3b289969b327a7801c62cc05001a441bb4b8acd64ef33c4b8b761f04640af3`)
- `promises-aplus/` — `promises-aplus/promises-tests` at `4786505fcb0cafabc5f5ce087e1df86358de2da6` (shallow clone)
- `test262/` — targeted Test262 subset at `3bdf15a6e251c469fea90cc613486b84272785a7`:
  - `harness/`
  - `test/built-ins/Array/fromAsync/`
  - `test/built-ins/Uint8Array/fromBase64/`, `fromHex/`, `prototype/`
  - `test/built-ins/Promise/`
  - `test/language/statements/async-generator/`
  - `test/language/expressions/async-arrow-function/`
  - 1,282 test files / 2,340 active script variants (+96 capability/feature skips)

## Round 85 final verification results

- `ycc build -W extra .`: **exit 0, 0 warnings** (`build/yjs`, `build/yjs-test`, `build/yjs-modern-test`)
- `YJS_STRICT_EXTERNAL=1 bash tests/run_all.sh`: **exit 0**
  - `./build/yjs-test`: **360 / 360** checks passed
  - `./build/yjs-modern-test`: **2,422 / 2,422** checks passed (includes Phase H native `OP_CALL`/`OP_RET`, multi-frame bailout/exception unwinding, `fib(22)` `>= 15×` speedup, and Phase I `Headers` tests)
  - Module smoke (`"0:1:2:2"`), strict module smoke (`"strict:ReferenceError"`), ESM cycle/dynamic import smoke (`ok`), `fs` capability smoke (`ok`), `fetch` capability smoke (`ok` — HTTP, redirects, `Headers`, `gzip`/`deflate` decompression, streaming `Response.body.getReader()`, DNS error handling, TLS untrusted-cert rejection, and `--tls-ca` verified HTTPS): all **`heap_delta=0`**
  - `tests/run_external.sh --self-test`: **ok** (WPT fixture 22/22 + Promises adapter 19/19)
  - `tests/run_test262.py --self-test`: **ok** (12/12 variants, 0 failures, 1 feature skip)
- JIT benchmark (`fib(25)`): **582× speedup** (`interp` 5,664,754 µs vs `jit` 9,737 µs, `heap_delta=0`)

### WPT URL (`interp` + `jit`)

```
python3 tests/wpt_url_runner.py --root tests/external/wpt --yjs ./build/yjs --mode both
```

```
WPT URL conformance: cases=987
  interp passed=987 failed=0 pass_rate=100.0%
  jit    passed=987 failed=0 pass_rate=100.0%
  parity_diffs=0
```

### Promises/A+ deferred adapter (`interp` + `jit`)

```
./build/yjs --no-jit tests/promises_aplus_adapter.js
./build/yjs          tests/promises_aplus_adapter.js
```

```
__PROMISES_APLUS__ pass=19 fail=0 total=19
```

This is the in-engine deferred/resolved/rejected adapter contract suite (19 checks, `heap_delta=0`), not the upstream 872-case Mocha suite.

### Targeted Test262 (`interp` and `jit`, `--jobs 8`)

```
python3 tests/run_test262.py --root tests/external/test262 --yjs ./build/yjs --mode interp --jobs 8 \
  --skip-feature immutable-arraybuffer --skip-feature await-dictionary \
  --skip-feature cross-realm --skip-include detachArrayBuffer.js

python3 tests/run_test262.py --root tests/external/test262 --yjs ./build/yjs --mode jit --jobs 8 \
  --skip-feature immutable-arraybuffer --skip-feature await-dictionary \
  --skip-feature cross-realm --skip-include detachArrayBuffer.js
```

```
Test262 scorecard (root=tests/external/test262, files=1282, variants=2340, skipped=96, modes=interp):
  category                   total    pass    fail   skip
  built-ins/Array              194     194       0      0
  built-ins/Promise           1302    1302       0     90
  built-ins/Uint8Array         128     128       0      6
  language                     716     716       0      0
  TOTAL                       2340    2340       0     96  pass_rate=100.0%

Test262 scorecard (root=tests/external/test262, files=1282, variants=2340, skipped=96, modes=jit):
  category                   total    pass    fail   skip
  built-ins/Array              194     194       0      0
  built-ins/Promise           1302    1302       0     90
  built-ins/Uint8Array         128     128       0      6
  language                     716     716       0      0
  TOTAL                       2340    2340       0     96  pass_rate=100.0%
```

`await-dictionary` tests (`Promise.allKeyed`/`allSettledKeyed`, ES2026 proposal), cross-realm tests (`$262.createRealm`), and immutable/detached ArrayBuffer tests (`immutable-arraybuffer`, `detachArrayBuffer.js`) are skipped as unsupported host/feature capabilities.

## Progression summary (Rounds 60–85)

- Round 60 pre-skip baseline: 1,406 / 2,504 = 56.2% (`parity_diffs=13`).
- Round 70 checkpoint: 2,320 / 2,340 = 99.1% (`interp`, 14 remaining language failures + intermittent parallel `exit -11` SIGSEGV).
- Round 71–85 (Phases G–J):
  - **Phase G**: Fixed intermittent `exit -11` SIGSEGV (`src/compiler.y`) and all 14 remaining Test262 `language` failures (`src/lexer.y`, `src/isolate.y`, `src/builtins.y`, `src/compiler.y`, `src/vm.y`) → **2,340 / 2,340 = 100.0%**, 0 crashes.
  - **Phase H**: Implemented full-function native x86-64 `OP_CALL`/`OP_RET` JIT (`a2-native-call`) and multi-frame bailout/exception unwinding (`a3-multi-bailout`) in `src/jit.y` and `src/vm.y`, plus nested `run_from` entry-state isolation (`VM_ENTRY_DEPTH` / `VM_KEEP_START_ENV`) → **582× speedup** on `fib(25)`, 100.0% `interp`/`jit` parity.
  - **Phase I**: Implemented pure-`noalloc` standalone `Headers` class, DNS hostname resolution (`/etc/hosts` + RFC 1035 UDP A-record with SSRF/DNS-rebinding guard), RFC 1951/1952 `gzip`/`deflate` INFLATE decompression, streaming `Response.body.getReader()`, and TLS/HTTPS (`--tls-ca` verified via `/usr/bin/openssl s_client`) with `heap_delta=0`.
  - **Phase J**: Full strict gate (`YJS_STRICT_EXTERNAL=1`), `-W extra` clean build, and 100.0% `interp` + `jit` Test262 & WPT URL verification.

## Scope notes

- Test262 modules/top-level-await fixture imports are best-effort; `$262.evalScript`/`detachArrayBuffer`/`createRealm` are stubs; `raw`/`async` flags are supported.
- The upstream `promises-aplus-tests` Mocha suite (872 cases) is not ported in-engine; only the 19-check core adapter suite is run.
