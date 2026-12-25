#!/usr/bin/env python3
"""Run WPT URL urltestdata.json cases against build/yjs (interp and JIT).

Usage:
  python3 tests/wpt_url_runner.py --root tests/external/wpt [--yjs ./build/yjs]
                                  [--file PATH] [--mode both|interp|jit]
"""
import argparse
import json
import os
import subprocess
import sys
import tempfile

FIELDS = [
    "href", "origin", "protocol", "username", "password",
    "host", "hostname", "port", "pathname", "search", "hash",
]
BATCH = 25


def find_data(root, override):
    if override:
        return override
    candidates = [
        os.path.join(root, "url", "resources", "urltestdata.json"),
        os.path.join(root, "url", "urltestdata.json"),
        os.path.join(root, "urltestdata.json"),
    ]
    for p in candidates:
        if os.path.isfile(p):
            return p
    return None


def load_cases(path):
    with open(path, "r", encoding="utf-8") as f:
        raw = json.load(f)
    cases = []
    for item in raw:
        if not isinstance(item, dict) or "input" not in item:
            continue
        inp = item.get("input")
        if not isinstance(inp, str):
            continue
        base = item.get("base")
        if base is not None and not isinstance(base, str):
            continue
        failure = bool(item.get("failure"))
        expected = {}
        if not failure:
            for k in FIELDS:
                if k in item and isinstance(item[k], str):
                    expected[k] = item[k]
        cases.append({
            "input": inp,
            "base": base,
            "failure": failure,
            "expected": expected,
        })
    return cases


def make_batch_js(cases):
    lines = []
    lines.append("let WPT_FAILS = [];")
    lines.append("function wpt_str(x){ try { if (x === undefined) return 'undefined'; if (x === null) return 'null'; return String(x); } catch(e) { return 'ERR:' + e.name; } }")
    lines.append("function wpt_eq(i, field, got, want){ if (wpt_str(got) !== want) WPT_FAILS.push(i + ': ' + field + ' got=' + wpt_str(got) + ' want=' + want); }")
    for i, c in enumerate(cases):
        j_in = json.dumps(c["input"], ensure_ascii=True)
        if c["base"] is None:
            ctor = "new URL(%s)" % j_in
        else:
            ctor = "new URL(%s, %s)" % (j_in, json.dumps(c["base"], ensure_ascii=True))
        if c["failure"]:
            lines.append("try { let u%d = %s; WPT_FAILS.push('%d: expected failure but got ' + wpt_str(u%d.href)); } catch(e) { }" % (i, ctor, i, i))
        else:
            lines.append("try { let u%d = %s;" % (i, ctor))
            if not c["expected"]:
                # At least force a getter access so parse failures still surface.
                lines.append("  let _ = u%d.href;" % i)
            for k, v in c["expected"].items():
                lines.append("  wpt_eq(%d, '%s', u%d.%s, %s);" % (i, k, i, k, json.dumps(v, ensure_ascii=True)))
            lines.append("} catch(e) { WPT_FAILS.push('%d: threw ' + wpt_str(e.name)); }" % i)
    lines.append("for (let i = 0; i < WPT_FAILS.length; i++) console.log('WPT_FAIL ' + WPT_FAILS[i]);")
    lines.append("console.log('WPT_CHECKED ' + %d);" % len(cases))
    lines.append("return WPT_FAILS.length;")
    return "\n".join(lines) + "\n"


def run_batch(yjs, js_path, mode):
    cmd = [yjs, "--no-jit" if mode == "interp" else "--jit", js_path]
    try:
        proc = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                              text=True, errors="replace", timeout=20)
    except subprocess.TimeoutExpired:
        return ["batch timeout"], None
    fails = []
    checked = None
    for line in proc.stdout.splitlines() + proc.stderr.splitlines():
        s = line.strip()
        if s.startswith("WPT_FAIL "):
            fails.append(s[len("WPT_FAIL "):])
        elif s.startswith("WPT_CHECKED "):
            try:
                checked = int(s.split()[1])
            except ValueError:
                pass
    if proc.returncode != 0:
        detail = (proc.stderr or proc.stdout).strip().splitlines()
        msg = detail[-1] if detail else "exit %d" % proc.returncode
        fails.append("batch runtime failure: " + msg)
    return fails, checked


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", default="tests/external/wpt")
    ap.add_argument("--file", default=None)
    ap.add_argument("--yjs", default=os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "build", "yjs"))
    ap.add_argument("--mode", choices=["both", "interp", "jit"], default="both")
    ap.add_argument("--max-show", type=int, default=20)
    args = ap.parse_args()

    path = find_data(args.root, args.file)
    if not path or not os.path.isfile(path):
        print("wpt_url_runner: urltestdata.json not found under %s" % args.root, file=sys.stderr)
        return 2
    if not os.path.isfile(args.yjs):
        print("wpt_url_runner: yjs binary not found: %s" % args.yjs, file=sys.stderr)
        return 2
    cases = load_cases(path)
    if not cases:
        print("wpt_url_runner: no URL cases loaded from %s" % path, file=sys.stderr)
        return 2

    modes = ["interp", "jit"] if args.mode == "both" else [args.mode]
    failures = {m: [] for m in modes}
    checked = {m: 0 for m in modes}
    tmpdir = tempfile.mkdtemp(prefix="yjs_wpt_url_")
    try:
        for start in range(0, len(cases), BATCH):
            batch = cases[start:start + BATCH]
            js_path = os.path.join(tmpdir, "batch_%d.js" % start)
            with open(js_path, "w", encoding="utf-8") as f:
                f.write(make_batch_js(batch))
            for m in modes:
                fails, n = run_batch(args.yjs, js_path, m)
                got_checked = n if n is not None else 0
                for msg in fails:
                    # Prefix batch-local index with absolute case index.
                    if msg and msg.split(":", 1)[0].isdigit():
                        local = int(msg.split(":", 1)[0])
                        rest = msg.split(":", 1)[1].strip() if ":" in msg else ""
                        failures[m].append("case %d: %s" % (start + local, rest))
                    else:
                        failures[m].append(msg)
                checked[m] += got_checked
                missing = len(batch) - got_checked
                if n is None and fails:
                    # The diagnostic line already accounts for one failed item.
                    missing = max(0, missing - len(fails))
                for j in range(missing):
                    failures[m].append("case %d: missing output" % (start + got_checked + j))
    finally:
        for name in os.listdir(tmpdir):
            try:
                os.remove(os.path.join(tmpdir, name))
            except OSError:
                pass
        try:
            os.rmdir(tmpdir)
        except OSError:
            pass

    parity = 0
    if len(modes) == 2:
        # Compare failure sets by absolute case id for parity accounting.
        def ids(msgs):
            out = set()
            for x in msgs:
                if x.startswith("case "):
                    try:
                        out.add(int(x.split()[1].rstrip(":")))
                    except ValueError:
                        pass
            return out
        fi, fj = ids(failures["interp"]), ids(failures["jit"])
        parity = len(fi ^ fj)

    total = len(cases)
    print("WPT URL conformance: cases=%d" % total)
    any_fail = False
    for m in modes:
        fail_count = len(failures[m])
        passed = max(0, total - fail_count)
        rate = (100.0 * passed / total) if total else 0.0
        print("  %-6s passed=%d failed=%d pass_rate=%.1f%%" % (m, passed, fail_count, rate))
        if fail_count:
            any_fail = True
    if len(modes) == 2:
        print("  parity_diffs=%d" % parity)
        if parity:
            any_fail = True
    shown = 0
    for m in modes:
        for msg in failures[m][:max(0, args.max_show - shown)]:
            print("  FAIL[%s] %s" % (m, msg))
            shown += 1
        if shown >= args.max_show:
            break
    return 1 if any_fail else 0


if __name__ == "__main__":
    sys.exit(main())
