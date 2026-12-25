#!/usr/bin/env python3
"""Run a Test262 checkout against build/yjs (interpreter and JIT).

Usage:
  python3 tests/run_test262.py [--root tests/external/test262] [--yjs ./build/yjs]
                               [--filter SUBSTR] [--limit N] [--jobs N]
                               [--mode both|interp|jit] [--self-test]
"""
import argparse
import concurrent.futures
import os
import re
import shutil
import subprocess
import sys
import tempfile

HOST_PRELUDE = r'''
var $262 = (typeof $262 !== "undefined") ? $262 : {};
var __t262_global = (typeof globalThis !== "undefined") ? globalThis : this;
if (typeof globalThis !== "undefined" && !globalThis.$262) { globalThis.$262 = $262; }
(function(h, g){
  if (!h.global) { h.global = g; }
  if (!h.gc) { h.gc = function(){}; }
  if (!h.evalScript) { h.evalScript = function(){ throw new Error("$262.evalScript is unsupported"); }; }
  if (!h.detachArrayBuffer) { h.detachArrayBuffer = function(){ throw new Error("$262.detachArrayBuffer is unsupported"); }; }
  if (!h.createRealm) { h.createRealm = function(){ throw new Error("$262.createRealm is unsupported"); }; }
})($262, __t262_global);
'''

ASYNC_PRELUDE = r'''
var __t262_done = false;
function $DONE(err) {
  if (__t262_done) { return; }
  __t262_done = true;
  if (err !== undefined && err !== null) {
    var m = (err && err.name ? err.name + ": " : "") + (err && err.message !== undefined ? err.message : String(err));
    console.log("__T262_DONE_ERR__:" + m);
  } else {
    console.log("__T262_DONE_OK__");
  }
}
'''

ASYNC_SENTINEL = r'''
setTimeout(function(){ if (!__t262_done) { console.log("__T262_DONE_ERR__:timeout waiting for $DONE"); } }, 200);
'''


def parse_frontmatter(src):
    info = {
        "flags": set(),
        "includes": [],
        "negative": None,
        "features": [],
    }
    m = re.search(r"/\*---(.*?)---\*/", src, re.S)
    if not m:
        return info
    body = m.group(1).replace("\r\n", "\n")
    lines = body.split("\n")
    i = 0
    while i < len(lines):
        raw = lines[i]
        if not raw.strip():
            i += 1
            continue
        if raw.startswith(" ") or raw.startswith("\t"):
            i += 1
            continue
        if raw.startswith("---"):
            break
        if ":" not in raw:
            i += 1
            continue
        key, val = raw.split(":", 1)
        key = key.strip()
        val = val.strip()
        if key in ("flags", "includes", "features"):
            items = []
            if val.startswith("["):
                inner = val.strip().strip("[]")
                items = [x.strip() for x in inner.split(",") if x.strip()]
            elif val:
                items = [x.strip() for x in val.split(",") if x.strip()]
            else:
                j = i + 1
                while j < len(lines):
                    nxt = lines[j]
                    if not nxt.strip():
                        j += 1
                        continue
                    s = nxt.strip()
                    if s.startswith("-"):
                        items.append(s[1:].strip())
                        j += 1
                    else:
                        break
                i = j - 1
            if key == "flags":
                info["flags"].update(items)
            elif key == "includes":
                info["includes"].extend(items)
            else:
                info["features"].extend(items)
        elif key == "negative":
            neg = {"phase": "runtime", "type": "Error"}
            if val.startswith("{"):
                inner = val.strip().strip("{}")
                for part in inner.split(","):
                    if ":" in part:
                        k2, v2 = part.split(":", 1)
                        k2 = k2.strip()
                        v2 = v2.strip().strip("'\"")
                        if k2 in ("phase", "type"):
                            neg[k2] = v2
            elif not val:
                j = i + 1
                while j < len(lines):
                    nxt = lines[j]
                    if not nxt.strip():
                        j += 1
                        continue
                    if not (nxt.startswith(" ") or nxt.startswith("\t")):
                        break
                    s = nxt.strip()
                    if ":" in s:
                        k2, v2 = s.split(":", 1)
                        k2 = k2.strip()
                        v2 = v2.strip().strip("'\"")
                        if k2 in ("phase", "type"):
                            neg[k2] = v2
                    j += 1
                i = j - 1
            info["negative"] = neg
        i += 1
    return info


def observed_error_type(output):
    t = output or ""
    if "ReferenceError" in t:
        return "ReferenceError"
    if "RangeError" in t:
        return "RangeError"
    if "TypeError" in t:
        return "TypeError"
    if "URIError" in t:
        return "URIError"
    if "EvalError" in t:
        return "EvalError"
    if "SyntaxError" in t or "SYNTAX_ERR" in t:
        return "SyntaxError"
    return None


def strip_frontmatter(src):
    return re.sub(r"/\*---.*?---\*/", "", src, count=1, flags=re.S)


def build_source(src, info, strict, harness_dir):
    parts = []
    if strict:
        parts.append('"use strict";\n')
    is_async = "async" in info["flags"]
    if info["flags"] and "module" in info["flags"]:
        pass
    for name in ["sta.js", "assert.js"]:
        p = os.path.join(harness_dir, name)
        if os.path.isfile(p):
            with open(p, "r", encoding="utf-8") as f:
                parts.append(f.read() + "\n")
    for inc in info["includes"]:
        p = os.path.join(harness_dir, inc)
        if not os.path.isfile(p):
            return None, "missing include: " + inc
        with open(p, "r", encoding="utf-8") as f:
            parts.append(f.read() + "\n")
    parts.append(HOST_PRELUDE + "\n")
    if is_async:
        parts.append(ASYNC_PRELUDE + "\n")
    # Keep the original source (including frontmatter comment) intact.
    parts.append(src)
    if is_async:
        parts.append("\n" + ASYNC_SENTINEL + "\n")
    return "".join(parts), None


def run_one(yjs_path, src_path, source_text, mode, timeout):
    tmp_name = None
    try:
        test_dir = os.path.dirname(src_path)
        try:
            fd, tmp_name = tempfile.mkstemp(prefix=".yjs_t262_", suffix=".js", dir=test_dir)
            os.close(fd)
            with open(tmp_name, "w", encoding="utf-8") as f:
                f.write(source_text)
        except OSError:
            fd, tmp_name = tempfile.mkstemp(prefix="yjs_t262_", suffix=".js")
            os.close(fd)
            with open(tmp_name, "w", encoding="utf-8") as f:
                f.write(source_text)
        cmd = [yjs_path, "--no-jit" if mode == "interp" else "--jit", tmp_name]
        try:
            proc = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                  text=True, timeout=timeout)
        except subprocess.TimeoutExpired:
            return {"ok": False, "exit": -9, "out": "TIMEOUT"}
        out = (proc.stdout or "") + "\n" + (proc.stderr or "")
        return {"ok": True, "exit": proc.returncode, "out": out}
    finally:
        if tmp_name:
            try:
                os.unlink(tmp_name)
            except OSError:
                pass


def eval_result(test, variant, mode, run_res):
    neg = test["info"]["negative"]
    if not run_res["ok"]:
        return False, False, "timeout"
    rc = run_res["exit"]
    out = run_res["out"]
    if neg is None:
        if "async" in test["info"]["flags"]:
            if rc != 0:
                line = (out.strip().splitlines() or ["exit %d" % rc])[-1]
                return False, None, line
            if "__T262_DONE_ERR__" in out:
                msg = ""
                for ln in out.splitlines():
                    if "__T262_DONE_ERR__" in ln:
                        msg = ln.split("__T262_DONE_ERR__:", 1)[-1].strip()
                        break
                return False, None, msg or "$DONE(error)"
            if "__T262_DONE_OK__" in out:
                return True, None, ""
            return False, None, "$DONE was not called"
        if rc == 0:
            return True, None, ""
        obs = observed_error_type(out)
        line = (out.strip().splitlines() or ["exit %d" % rc])[-1]
        return False, None, line
    # Negative test: must fail and report the expected error type.
    want = neg.get("type", "Error")
    obs = observed_error_type(out)
    if rc != 0 and (obs == want or (want == "Error" and obs is None and "ERR" in out)):
        return True, want, ""
    if rc == 0:
        return False, None, "negative test exited 0"
    return False, obs, "expected %s got %s" % (want, obs)


def discover_tests(root, filters):
    test_dir = os.path.join(root, "test")
    tests = []
    for dirpath, dirnames, filenames in os.walk(test_dir):
        dirnames.sort()
        for fn in sorted(filenames):
            if not fn.endswith(".js") or fn.endswith("_FIXTURE.js"):
                continue
            full = os.path.join(dirpath, fn)
            rel = os.path.relpath(full, test_dir).replace(os.sep, "/")
            if filters and not any(flt in rel for flt in filters):
                continue
            tests.append((full, rel))
    return tests


def category_of(rel):
    parts = rel.split("/")
    if not parts:
        return "unknown"
    if parts[0] in ("language", "staging", "annexB", "intl402") or len(parts) == 1:
        return parts[0]
    return parts[0] + "/" + parts[1]


def run_suite(args):
    root = args.root
    harness_dir = os.path.join(root, "harness")
    if not os.path.isdir(os.path.join(root, "test")):
        print("test262: missing test/ under %s" % root, file=sys.stderr)
        return 2
    if not os.path.isdir(harness_dir):
        print("test262: missing harness/ under %s" % root, file=sys.stderr)
        return 2
    if not os.path.isfile(args.yjs):
        print("test262: yjs binary not found: %s" % args.yjs, file=sys.stderr)
        return 2

    tests = discover_tests(root, args.filter)
    if args.limit and args.limit > 0:
        tests = tests[:args.limit]
    if not tests:
        print("test262: no tests found under %s" % root, file=sys.stderr)
        return 2

    modes = ["interp", "jit"] if args.mode == "both" else [args.mode]
    records = []
    skipped = 0
    tasks = []
    for full, rel in tests:
        try:
            with open(full, "r", encoding="utf-8") as f:
                src = f.read()
        except OSError as e:
            records.append((rel, "read error: %s" % e, {m: (False, None, "read error") for m in modes}))
            continue
        info = parse_frontmatter(src)
        flags = info["flags"]
        skip_feats = set(getattr(args, "skip_feature", []) or [])
        hit_feats = [f for f in info["features"] if f in skip_feats]
        skip_incs = set(getattr(args, "skip_include", []) or [])
        hit_incs = [inc for inc in info["includes"] if inc in skip_incs]
        if hit_feats or hit_incs:
            skipped += 1
            parts = []
            if hit_feats: parts.append("feature(" + ", ".join(hit_feats) + ")")
            if hit_incs: parts.append("include(" + ", ".join(hit_incs) + ")")
            records.append((rel, "skip: " + "; ".join(parts), None))
            continue
        if "raw" in flags:
            variants = ["raw"]
        elif "module" in flags:
            variants = ["module"]
        elif "onlyStrict" in flags:
            variants = ["strict"]
        elif "noStrict" in flags:
            variants = ["sloppy"]
        else:
            variants = ["sloppy", "strict"]
        for var in variants:
            strict = (var == "strict")
            if var == "raw":
                source_text, err = src, None
            else:
                source_text, err = build_source(src, info, strict, harness_dir)
            if err:
                records.append((rel, "error: " + err, {m: (False, None, err) for m in modes}))
                continue
            for m in modes:
                tasks.append((rel, var, m, full, source_text, info))

    results = {}
    with concurrent.futures.ThreadPoolExecutor(max_workers=max(1, args.jobs)) as ex:
        futs = {}
        for t in tasks:
            rel, var, m, full, source_text, info = t
            fut = ex.submit(run_one, args.yjs, full, source_text, m, args.timeout)
            futs[fut] = t
        for fut in concurrent.futures.as_completed(futs):
            rel, var, m, full, source_text, info = futs[fut]
            try:
                rr = fut.result()
            except Exception as e:
                rr = {"ok": False, "exit": -1, "out": str(e)}
            fake_test = {"info": info}
            ok, obs, msg = eval_result(fake_test, var, m, rr)
            results.setdefault((rel, var), {})[m] = (ok, obs, msg)

    per_case = []
    for rel, var, m, full, source_text, info in tasks:
        pass
    seen = {}
    for (rel, var), mode_res in sorted(results.items()):
        seen.setdefault(rel, []).append((var, mode_res))
    for rel, var, m, full, source_text, info in tasks:
        if rel not in seen:
            seen[rel] = []
    # Build one record per (rel, variant).
    for key in sorted(results.keys()):
        rel, var = key
        mode_res = results[key]
        per_case.append((rel, var, mode_res))

    cats = {}
    failures = []
    parity_total = 0
    total_variants = 0
    passed_variants = 0
    for rel, var, mode_res in per_case:
        total_variants += 1
        ok_all = all(mode_res[m][0] for m in modes)
        if ok_all:
            passed_variants += 1
        else:
            msgs = []
            for m in modes:
                ok, obs, msg = mode_res[m]
                if not ok:
                    msgs.append("%s: %s" % (m, msg))
            failures.append((rel + ("" if var == "module" else " [" + var + "]"), "; ".join(msgs)))
        if len(modes) == 2:
            oi = mode_res["interp"][0]
            oj = mode_res["jit"][0]
            if oi != oj or mode_res["interp"][1] != mode_res["jit"][1]:
                parity_total += 1
        cat = category_of(rel)
        c = cats.setdefault(cat, {"total": 0, "pass": 0, "fail": 0, "skip": 0})
        c["total"] += 1
        if ok_all:
            c["pass"] += 1
        else:
            c["fail"] += 1
    # Skipped files are counted separately by category.
    for rel, reason, mres in records:
        if mres is None:
            cat = category_of(rel)
            c = cats.setdefault(cat, {"total": 0, "pass": 0, "fail": 0, "skip": 0})
            c["skip"] += 1
        else:
            # read/harness errors count as failures
            total_variants += 1
            cat = category_of(rel)
            c = cats.setdefault(cat, {"total": 0, "pass": 0, "fail": 0, "skip": 0})
            c["total"] += 1
            c["fail"] += 1
            failures.append((rel, reason))

    print("Test262 scorecard (root=%s, files=%d, variants=%d, skipped=%d, modes=%s):" %
          (root, len(tests), total_variants, skipped, "+".join(modes)))
    hdr = "  %-24s %7s %7s %7s %6s" % ("category", "total", "pass", "fail", "skip")
    print(hdr)
    total_pass = 0
    total_fail = 0
    total_skip = 0
    total_cases = 0
    for cat in sorted(cats.keys()):
        c = cats[cat]
        total_pass += c["pass"]
        total_fail += c["fail"]
        total_skip += c["skip"]
        total_cases += c["total"]
        print("  %-24s %7d %7d %7d %6d" % (cat[:24], c["total"], c["pass"], c["fail"], c["skip"]))
    rate = (100.0 * total_pass / total_cases) if total_cases else 0.0
    print("  %-24s %7d %7d %7d %6d  pass_rate=%.1f%%" %
          ("TOTAL", total_cases, total_pass, total_fail, total_skip, rate))
    if len(modes) == 2:
        print("  parity_diffs=%d" % parity_total)
    if failures:
        print("  first failures (%d shown of %d):" % (min(args.max_show, len(failures)), len(failures)))
        for name, msg in failures[:args.max_show]:
            print("    %s: %s" % (name, msg))
    ok = (total_fail == 0 and parity_total == 0)
    return 0 if ok else 1


def selftest(yjs_path):
    root = tempfile.mkdtemp(prefix="yjs_t262_selftest_")
    try:
        os.makedirs(os.path.join(root, "harness"))
        os.makedirs(os.path.join(root, "test", "language", "literals"))
        os.makedirs(os.path.join(root, "test", "language", "statements"))
        os.makedirs(os.path.join(root, "test", "language", "expressions"))
        os.makedirs(os.path.join(root, "test", "built-ins", "Array"))
        with open(os.path.join(root, "harness", "sta.js"), "w", encoding="utf-8") as f:
            f.write("var $262 = { evalScript: function(s){ return (0, eval)(s); } };\n")
        with open(os.path.join(root, "harness", "assert.js"), "w", encoding="utf-8") as f:
            f.write("""
function assert(cond, msg) { if (!cond) throw new Error(msg || 'assertion failed'); }
assert.sameValue = function(a, b, msg) {
  var same = (a === b) || (a !== a && b !== b);
  if (!same) throw new Error(msg || ('sameValue failed: ' + a + ' vs ' + b));
};
assert.notSameValue = function(a, b, msg) {
  var same = (a === b) || (a !== a && b !== b);
  if (same) throw new Error(msg || 'notSameValue failed');
};
assert.throws = function(fn, err, msg) {
  try { fn(); } catch(e) { if (err && !(e instanceof err)) throw new Error(msg || 'wrong error type'); return; }
  throw new Error(msg || 'did not throw');
};
""")
        with open(os.path.join(root, "harness", "compareArray.js"), "w", encoding="utf-8") as f:
            f.write("""
function compareArray(a, b) {
  if (a.length !== b.length) return false;
  for (var i = 0; i < a.length; i++) { if (a[i] !== b[i]) return false; }
  return true;
}
""")
        with open(os.path.join(root, "test", "language", "literals", "positive.js"), "w", encoding="utf-8") as f:
            f.write("""/*---
description: positive arithmetic
---*/
assert.sameValue(1 + 1, 2);
assert.sameValue('ab'.length, 2);
""")
        with open(os.path.join(root, "test", "language", "statements", "only_strict.js"), "w", encoding="utf-8") as f:
            f.write("""/*---
description: onlyStrict this binding
flags: [onlyStrict]
---*/
function strictThis(){ return this; }
assert.sameValue(strictThis(), undefined);
""")
        with open(os.path.join(root, "test", "language", "expressions", "neg_parse.js"), "w", encoding="utf-8") as f:
            f.write("""/*---
description: parse error expected
negative:
  phase: parse
  type: SyntaxError
---*/
var 1bad = 2;
""")
        with open(os.path.join(root, "test", "language", "expressions", "neg_runtime.js"), "w", encoding="utf-8") as f:
            f.write("""/*---
description: runtime ReferenceError expected
negative:
  phase: runtime
  type: ReferenceError
---*/
missingVariable;
""")
        with open(os.path.join(root, "test", "built-ins", "Array", "include_test.js"), "w", encoding="utf-8") as f:
            f.write("""/*---
description: include compareArray
includes: [compareArray.js]
---*/
assert(compareArray([1, 2, 3], [1, 2, 3]));
assert(!compareArray([1], [2]));
""")
        with open(os.path.join(root, "test", "built-ins", "Array", "async_done.js"), "w", encoding="utf-8") as f:
            f.write("""/*---
description: async $DONE marker and $262 host
flags: [async]
---*/
assert.sameValue(typeof $262, "object");
assert.sameValue(typeof $262.gc, "function");
Promise.resolve(3).then(function(v){ assert.sameValue(v, 3); $DONE(); });
""")
        with open(os.path.join(root, "test", "language", "literals", "raw_test.js"), "w", encoding="utf-8") as f:
            f.write("""/*---
description: raw test has no harness
flags: [raw]
---*/
if (1 + 1 !== 2) { throw new Error("raw failure"); }
""")
        with open(os.path.join(root, "test", "language", "literals", "feature_skip.js"), "w", encoding="utf-8") as f:
            f.write("""/*---
description: unsupported feature is skipped
features: [UnsupportedFeature]
---*/
throw new Error("should have been skipped");
""")
        ns = argparse.Namespace(
            root=root, yjs=yjs_path, filter=[], limit=0, jobs=4,
            mode="both", timeout=10, max_show=10, skip_feature=["UnsupportedFeature"], skip_include=[],
        )
        rc = run_suite(ns)
        if rc == 0:
            print("test262 self-test: ok")
        else:
            print("test262 self-test: FAILED", file=sys.stderr)
        return rc
    finally:
        shutil.rmtree(root, ignore_errors=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", default="tests/external/test262")
    ap.add_argument("--yjs", default=os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "build", "yjs"))
    ap.add_argument("--filter", action="append", default=[])
    ap.add_argument("--limit", type=int, default=0)
    ap.add_argument("--jobs", type=int, default=min(8, os.cpu_count() or 4))
    ap.add_argument("--mode", choices=["both", "interp", "jit"], default="both")
    ap.add_argument("--timeout", type=int, default=10)
    ap.add_argument("--max-show", type=int, default=20)
    ap.add_argument("--skip-feature", action="append", default=[])
    ap.add_argument("--skip-include", action="append", default=[])
    ap.add_argument("--self-test", action="store_true")
    args = ap.parse_args()
    if args.self_test:
        return selftest(args.yjs)
    return run_suite(args)


if __name__ == "__main__":
    sys.exit(main())
