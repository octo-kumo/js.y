#!/usr/bin/env bash
# Run external conformance suites when present under tests/external/.
# Usage: tests/run_external.sh [--self-test]
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

self_test=0
for arg in "$@"; do
  case "$arg" in
    --self-test) self_test=1 ;;
    -h|--help)
      echo "usage: tests/run_external.sh [--self-test]"
      exit 0
      ;;
    *)
      echo "run_external: unknown argument: $arg" >&2
      exit 2
      ;;
  esac
done

if [ ! -x ./build/yjs ]; then
  ycc build >/dev/null
fi

if [ "$self_test" = 1 ]; then
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  mkdir -p "$tmp/wpt/url/resources"
  cat > "$tmp/wpt/url/resources/urltestdata.json" <<'JSON'
[
  {
    "input": "http://example.com/a?x=1#h",
    "href": "http://example.com/a?x=1#h",
    "protocol": "http:",
    "host": "example.com",
    "hostname": "example.com",
    "port": "",
    "pathname": "/a",
    "search": "?x=1",
    "hash": "#h"
  },
  {
    "input": "/b",
    "base": "http://example.com/a/c",
    "href": "http://example.com/b",
    "pathname": "/b"
  },
  {
    "input": "http://example.com:8080/p",
    "href": "http://example.com:8080/p",
    "protocol": "http:",
    "host": "example.com:8080",
    "hostname": "example.com",
    "port": "8080",
    "pathname": "/p"
  },
  {
    "input": "HTTP://EXAMPLE.COM:80/a/./b/../c?x=1 2#h h",
    "href": "http://example.com/a/c?x=1%202#h%20h",
    "protocol": "http:",
    "host": "example.com",
    "port": "",
    "pathname": "/a/c",
    "search": "?x=1%202",
    "hash": "#h%20h"
  },
  {
    "input": "../b",
    "base": "http://example.com/a/c",
    "href": "http://example.com/b",
    "pathname": "/b"
  },
  {"input": "http://", "failure": true},
  {"input": "http://x:99999/", "failure": true},
  {"input": "http://a/%2e%2e/b", "href": "http://a/b", "pathname": "/b"},
  {"input": "http://2130706433/", "href": "http://127.0.0.1/", "hostname": "127.0.0.1"},
  {"input": "http://example.123/", "failure": true},
  {"input": "http://[::1]/", "href": "http://[::1]/", "hostname": "[::1]"},
  {"input": "http://[2001:0DB8:0:0:0:0:0:1]/", "href": "http://[2001:db8::1]/", "hostname": "[2001:db8::1]"},
  {"input": "https://m\u00fcnchen.de/path", "href": "https://xn--mnchen-3ya.de/path", "host": "xn--mnchen-3ya.de", "hostname": "xn--mnchen-3ya.de"},
  {"input": "http://b%C3%BCcher.de/", "href": "http://xn--bcher-kva.de/", "hostname": "xn--bcher-kva.de"},
  {"input": "https://fa\u00df.ExAmPlE/", "href": "https://xn--fa-hia.example/", "hostname": "xn--fa-hia.example"},
  {"input": "http://\uff27\uff4f.com/", "href": "http://go.com/", "host": "go.com"},
  {"input": "http://GOO\u200b\u2060\ufeffgoo.com/", "href": "http://googoo.com/", "host": "googoo.com"},
  {"input": "http://GOO\u00a0goo.com/", "failure": true},
  {"input": "http://%25/", "failure": true},
  {"input": "sc://fa\u00df.ExAmPlE/", "href": "sc://fa%C3%9F.ExAmPlE/", "host": "fa%C3%9F.ExAmPlE"},
  {"input": "http://127.0.0.1./", "href": "http://127.0.0.1/", "hostname": "127.0.0.1"},
  {"input": "file://0x7f.1/x", "hostname": "127.0.0.1"}
]
JSON
  python3 tests/wpt_url_runner.py --root "$tmp/wpt" --yjs ./build/yjs
  pa_out="$(./build/yjs --no-jit tests/promises_aplus_adapter.js 2>&1)"
  case "$pa_out" in
    *"__PROMISES_APLUS__ pass="*" fail=0 "*) ;;
    *) echo "promises-aplus adapter self-test failed: $pa_out" >&2; exit 1 ;;
  esac
  echo "external self-test: ok"
  exit 0
fi

any=0
rc=0
if [ -d tests/external/wpt ]; then
  any=1
  python3 tests/wpt_url_runner.py --root tests/external/wpt --yjs ./build/yjs || rc=1
else
  echo "run_external: WPT URL suite absent (expected tests/external/wpt/url/resources/urltestdata.json)"
fi

if [ -d tests/external/promises-aplus ]; then
  any=1
  if [ -x tests/external/promises-aplus/run-yjs.sh ]; then
    tests/external/promises-aplus/run-yjs.sh || rc=1
  elif [ -f tests/promises_aplus_adapter.js ]; then
    pa_out="$(./build/yjs --no-jit tests/promises_aplus_adapter.js 2>&1)" || rc=1
    echo "$pa_out" | tail -3
    case "$pa_out" in
      *"__PROMISES_APLUS__ pass="*" fail=0 "*) echo "promises-aplus adapter: ok" ;;
      *) echo "promises-aplus adapter: failed" >&2; rc=1 ;;
    esac
  else
    echo "run_external: promises-aplus suite present but no adapter runner found; skipping"
  fi
else
  echo "run_external: promises-aplus suite absent (expected tests/external/promises-aplus)"
fi

if [ -d tests/external/test262 ]; then
  any=1
  test262_args="${YJS_TEST262_ARGS:---mode interp --skip-feature immutable-arraybuffer --skip-feature await-dictionary --skip-feature cross-realm --skip-include detachArrayBuffer.js}"
  # shellcheck disable=SC2086
  python3 tests/run_test262.py --root tests/external/test262 --yjs ./build/yjs $test262_args || rc=1
else
  echo "run_external: test262 suite absent (expected tests/external/test262)"
fi

if [ "$any" = 0 ]; then
  echo "run_external: no external suites present; nothing to run"
fi
exit "$rc"
