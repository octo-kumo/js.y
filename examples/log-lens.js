#!/usr/bin/env node
// log-lens.js — summarize a small access log using modern (and slightly obscure) JS.

const BATCH_SIZE = 4;

const LOG_INPUT = String.raw`
2026-12-25T09:00:01Z 10.0.0.4 GET /api/orders?page=1 HTTP/2 200 512 42
2026-12-25T09:00:04Z 10.0.0.7 GET /api/orders?page=2 HTTP/2 200 768 51
2026-12-25T09:00:09Z 10.0.0.4 POST /api/orders HTTP/2 201 240 118
2026-12-25T09:00:11Z 10.0.0.9 GET /api/orders?token=s3cr3t HTTP/2 401 0 12
2026-12-25T09:00:14Z 10.0.0.4 GET /api/users/42 HTTP/2 200 1024 31
2026-12-25T09:00:18Z 10.0.0.7 GET /api/users/43 HTTP/2 404 128 19
2026-12-25T09:00:21Z 10.0.0.4 DELETE /api/sessions/abc HTTP/2 204 0 27
2026-12-25T09:00:26Z 10.0.0.9 GET /api/reports/daily?format=csv&token=xyz HTTP/2 200 2048 240
2026-12-25T09:00:29Z 10.0.0.9 GET /api/reports/daily?format=json HTTP/2 503 64 89
2026-12-25T09:00:32Z 10.0.0.7 PATCH /api/users/42 HTTP/2 200 96 73
2026-12-25T09:00:35Z 10.0.0.4 GET /api/health HTTP/2 200 16 4
2026-12-25T09:00:39Z 10.0.0.4 HEAD /api/health HTTP/2 200 - 2
2026-12-25T09:00:42Z 10.0.0.4 POST /api/orders HTTP/2 500 32 305
2026-12-25T09:00:45Z 10.0.0.9 GET /api/orders?token=abcdef HTTP/2 299 bytes=10 latency=whatever
2026-12-25T09:00:49Z 10.0.0.4 get /api/health HTTP/2 200 8 3
`.trim();

const LOG_RE = new RegExp(
  String.raw`^(?<time>\S+)\s+(?<ip>\S+)\s+(?<method>\p{Lu}+)\s+(?<target>\S+)\s+HTTP\/\d(?:\.\d)?\s+(?<status>[1-5]\d{2})\s+(?<bytes>\d+|-)\s+(?<ms>\d+)$`,
  'du',
);

// Lookbehind locates the secret value; d-flag indices let us mask it in place.
const SECRET_RE = /(?<=[?&](?:token|key)=)[^&\s"]+/dg;

function redact(text) {
  const chunks = [];
  let cursor = 0;
  for (const match of text.matchAll(SECRET_RE)) {
    const [start, end] = match.indices[0];
    chunks.push(text.slice(cursor, start), '*'.repeat(end - start));
    cursor = end;
  }
  chunks.push(text.slice(cursor));
  return chunks.join('');
}

class Duration {
  static #slowLimit;
  static {
    Duration.#slowLimit = 100;
  }

  #ms;

  constructor(ms) {
    this.#ms = Number(ms);
  }

  get slow() {
    return this.#ms >= Duration.#slowLimit;
  }

  [Symbol.toPrimitive](hint) {
    return hint === 'string' ? `${this.#ms}ms` : this.#ms;
  }

  get [Symbol.toStringTag]() {
    return 'Duration';
  }
}

function tick() {
  const { promise, resolve } = Promise.withResolvers();
  queueMicrotask(resolve);
  return promise;
}

class LogSource {
  #lines;

  constructor(raw) {
    this.#lines = raw.split('\n');
  }

  *[Symbol.iterator]() {
    for (const [index, line] of this.#lines.entries()) {
      const text = line.trimEnd();
      if (text.trim()) {
        yield { lineNo: index + 1, text };
      }
    }
  }

  async *[Symbol.asyncIterator]() {
    let batch = [];
    for (const record of this) {
      batch.push(record);
      if (batch.length === BATCH_SIZE) {
        await tick();
        yield batch;
        batch = [];
      }
    }
    if (batch.length > 0) {
      await tick();
      yield batch;
    }
  }
}

function parseLine(record) {
  const match = LOG_RE.exec(record.text);
  if (!match) {
    return {
      ok: false,
      error: {
        lineNo: record.lineNo,
        reason: 'request line does not match grammar',
        preview: redact(record.text),
      },
    };
  }

  const { groups } = match;
  const path = groups.target.split('?', 1)[0];
  const route = path
    .replace(/\/\d+(?=\/|$)/g, '/:id')
    .replace(/(?<=\/sessions\/)[\w-]+$/u, ':session');

  return {
    ok: true,
    entry: {
      lineNo: record.lineNo,
      method: groups.method,
      route,
      status: Number(groups.status),
      bytes: groups.bytes === '-' ? 0n : BigInt(groups.bytes),
      duration: new Duration(groups.ms),
    },
  };
}

const batches = await Array.fromAsync(new LogSource(LOG_INPUT));
const settled = await Promise.allSettled(
  batches.map(async (batch) => {
    await tick();
    const results = Iterator.from(batch).map(parseLine).toArray();
    return {
      valid: Iterator.from(results).filter((result) => result.ok).map((result) => result.entry).toArray(),
      invalid: Iterator.from(results).filter((result) => !result.ok).map((result) => result.error).toArray(),
    };
  }),
);

const entries = [];
const problems = [];
for (const outcome of settled) {
  if (outcome.status === 'rejected') {
    throw new AggregateError([outcome.reason], 'log batch failed unexpectedly');
  }
  entries.push(...outcome.value.valid);
  problems.push(...outcome.value.invalid);
}

// Autovivify a bucket whenever a new route is indexed.
const routeStats = new Proxy(Object.create(null), {
  get(target, prop, receiver) {
    if (typeof prop === 'string' && !Reflect.has(target, prop)) {
      Reflect.set(target, prop, {
        hits: 0,
        errors: 0,
        bytes: 0n,
        max: new Duration(0),
        methods: new Set(),
      });
    }
    return Reflect.get(target, prop, receiver);
  },
});

let totalBytes = 0n;
let errorCount = 0;
let slowCount = 0;

for (const { route, method, status, bytes, duration } of entries) {
  const stats = routeStats[route];
  stats.hits++;
  stats.bytes += bytes;
  stats.methods.add(method);
  if (duration.slow) slowCount++;
  if (duration > stats.max) stats.max = duration;
  if (status >= 400) {
    stats.errors++;
    errorCount++;
  }
  totalBytes += bytes;
}

async function* routeRows(stats) {
  for (const route of Object.keys(stats).toSorted()) {
    const item = stats[route];
    yield {
      route,
      hits: item.hits,
      errors: item.errors,
      bytes: item.bytes,
      maxMs: Number(item.max),
      methods: [...item.methods].toSorted().join(','),
    };
  }
}

const rows = await Array.fromAsync(routeRows(routeStats));

const snapshot = structuredClone({
  rows,
  totals: {
    lines: entries.length + problems.length,
    valid: entries.length,
    malformed: problems.length,
    totalBytes,
    errors: errorCount,
    slow: slowCount,
  },
  malformed: problems,
});

const byClass = Object.groupBy(entries, ({ status }) => `${Math.floor(status / 100)}xx`);
const classLines = Object.entries(byClass)
  .toSorted(([a], [b]) => (a < b ? -1 : a > b ? 1 : 0))
  .map(([label, items]) => `${label}: ${items.length}`);

const byMethod = Map.groupBy(entries, ({ method }) => method);
const methodLines = Array.from(byMethod)
  .toSorted(([a], [b]) => (a < b ? -1 : a > b ? 1 : 0))
  .map(([method, items]) => `${method}: ${items.length}`);

const allRoutes = new Set(snapshot.rows.map(({ route }) => route));
const erroredRoutes = new Set(entries.filter(({ status }) => status >= 400).map(({ route }) => route));
const slowRoutes = new Set(entries.filter(({ duration }) => duration.slow).map(({ route }) => route));
const healthyRoutes = allRoutes.difference(erroredRoutes);
const alertingRoutes = erroredRoutes.union(slowRoutes);
const overlappingRoutes = erroredRoutes.intersection(slowRoutes);

const slowestLines = entries
  .filter(({ duration }) => duration.slow)
  .toSorted((a, b) => Number(b.duration) - Number(a.duration) || a.lineNo - b.lineNo)
  .slice(0, 3)
  .map((entry, index) => `${index + 1}. ${entry.duration} ${entry.method} ${entry.route} (line ${entry.lineNo})`);

const malformed = new AggregateError(snapshot.malformed, `${snapshot.totals.malformed} malformed log lines`);
const malformedLines = malformed.errors.map(
  ({ lineNo, reason, preview }) => `line ${lineNo}: ${reason} | ${preview}`,
);

const formatInt = (value) => String(value).replace(/\B(?=(\d{3})+(?!\d))/g, ',');
const cell = (value, width, align = 'left') =>
  align === 'right' ? String(value).padStart(width) : String(value).padEnd(width);

const routeLines = [
  [
    cell('ROUTE', 22),
    cell('HITS', 4, 'right'),
    cell('ERR', 4, 'right'),
    cell('BYTES', 7, 'right'),
    cell('MAX', 5, 'right'),
    'METHODS',
  ].join('  '),
  ...snapshot.rows.map(({ route, hits, errors, bytes, maxMs, methods }) =>
    [
      cell(route, 22),
      cell(hits, 4, 'right'),
      cell(errors, 4, 'right'),
      cell(formatInt(bytes), 7, 'right'),
      cell(`${maxMs}ms`, 5, 'right'),
      methods,
    ].join('  '),
  ),
];

const sections = [
  [
    'LOG LENS',
    `lines ${snapshot.totals.lines} | valid ${snapshot.totals.valid} | malformed ${snapshot.totals.malformed}`,
    `bytes ${formatInt(snapshot.totals.totalBytes)} | errors ${snapshot.totals.errors} | slow(>=100ms) ${snapshot.totals.slow}`,
  ].join('\n'),
  ['ROUTES', ...routeLines].join('\n'),
  ['STATUS CLASSES', ...classLines].join('\n'),
  ['METHODS', ...methodLines].join('\n'),
  [
    'ROUTE HEALTH',
    `routes ${allRoutes.size} | healthy ${healthyRoutes.size} | errored ${erroredRoutes.size} | slow ${slowRoutes.size} | alerting ${alertingRoutes.size} | overlap ${overlappingRoutes.size}`,
  ].join('\n'),
  ['SLOWEST', ...slowestLines].join('\n'),
  [`MALFORMED (${malformed.errors.length})`, ...malformedLines].join('\n'),
];

console.log(sections.join('\n\n'));
