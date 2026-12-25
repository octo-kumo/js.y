"use strict";
// Promises/A+ deferred adapter runner for build/yjs (no host Node required).
// Exercises the adapter contract: deferred/resolved/rejected plus core
// asynchronous then/chaining/thenable requirements.

var adapter = {
    deferred: function () {
        var resolveFn;
        var rejectFn;
        var promise = new Promise(function (resolve, reject) {
            resolveFn = resolve;
            rejectFn = reject;
        });
        return { promise: promise, resolve: resolveFn, reject: rejectFn };
    },
    resolved: function (value) {
        return Promise.resolve(value);
    },
    rejected: function (reason) {
        return Promise.reject(reason);
    }
};

function equal(actual, expected, msg) {
    if (actual !== expected) {
        throw new Error((msg || "assertion failed") + ": got " + String(actual) + " want " + String(expected));
    }
}

function delay(ms) {
    return new Promise(function (resolve) { setTimeout(resolve, ms); });
}

var queue = [];
function test(name, fn) {
    queue.push({ name: name, fn: fn });
}

test("adapter methods exist", function () {
    equal(typeof adapter.deferred, "function");
    equal(typeof adapter.resolved, "function");
    equal(typeof adapter.rejected, "function");
    var d = adapter.deferred();
    equal(typeof d.then, "undefined");
    equal(typeof d.promise.then, "function");
    equal(typeof d.resolve, "function");
    equal(typeof d.reject, "function");
});

test("deferred resolve fulfills", function () {
    var d = adapter.deferred();
    d.resolve(42);
    return d.promise.then(function (v) { equal(v, 42); });
});

test("deferred reject rejects", function () {
    var d = adapter.deferred();
    d.reject("no");
    return d.promise.then(function () { throw new Error("should not fulfill"); }, function (r) { equal(r, "no"); });
});

test("resolved and rejected helpers", function () {
    return Promise.all([
        adapter.resolved(7).then(function (v) { equal(v, 7); }),
        adapter.rejected("bad").then(function () { throw new Error("should reject"); }, function (r) { equal(r, "bad"); })
    ]);
});

test("only the first resolve or reject counts", function () {
    var d = adapter.deferred();
    var log = [];
    d.promise.then(function (v) { log.push("f:" + v); }, function (r) { log.push("r:" + r); });
    d.resolve("a");
    d.reject("b");
    d.resolve("c");
    return delay(1).then(function () { equal(log.join(","), "f:a"); });
});

test("first reject wins over later resolve", function () {
    var d = adapter.deferred();
    var log = [];
    d.promise.then(function (v) { log.push("f:" + v); }, function (r) { log.push("r:" + r); });
    d.reject("x");
    d.resolve("y");
    d.reject("z");
    return delay(1).then(function () { equal(log.join(","), "r:x"); });
});

test("then callbacks run asynchronously", function () {
    var sync = true;
    var called = false;
    var p = adapter.resolved(1).then(function () {
        called = true;
        if (sync) { throw new Error("callback ran synchronously"); }
        return 2;
    });
    sync = false;
    return p.then(function (v) { equal(v, 2); equal(called, true); });
});

test("multiple then calls run in registration order", function () {
    var d = adapter.deferred();
    var log = [];
    d.promise.then(function (v) { log.push("a" + v); });
    d.promise.then(function (v) { log.push("b" + v); });
    d.promise.then(function (v) { log.push("c" + v); });
    d.resolve(5);
    return delay(1).then(function () { equal(log.join(","), "a5,b5,c5"); });
});

test("then returns chains and adopts returned promises", function () {
    return adapter.resolved(2)
        .then(function (v) { return v + 3; })
        .then(function (v) {
            equal(v, 5);
            var d = adapter.deferred();
            setTimeout(function () { d.resolve(v * 2); }, 1);
            return d.promise;
        })
        .then(function (v) { equal(v, 10); });
});

test("returned thenable is assimilated once", function () {
    var called = 0;
    var thenable = { then: function (res) { called++; res(7); } };
    return adapter.resolved(0)
        .then(function () { return thenable; })
        .then(function (v) { equal(v, 7); equal(called, 1, "then called once"); });
});

test("nested thenables are assimilated", function () {
    var inner = { then: function (res) { res(9); } };
    var outer = { then: function (res) { res(inner); } };
    return adapter.resolved(0).then(function () { return outer; }).then(function (v) { equal(v, 9); });
});

test("deferred resolve adopts a promise", function () {
    var d = adapter.deferred();
    var inner = adapter.deferred();
    d.resolve(inner.promise);
    setTimeout(function () { inner.resolve(13); }, 1);
    return d.promise.then(function (v) { equal(v, 13); });
});

test("deferred resolve assimilates a thenable", function () {
    var d = adapter.deferred();
    d.resolve({ then: function (res) { res(14); } });
    return d.promise.then(function (v) { equal(v, 14); });
});

test("throwing in onFulfilled rejects the returned promise", function () {
    return adapter.resolved(1)
        .then(function () { throw new Error("boom"); })
        .then(function () { throw new Error("should not fulfill"); }, function (e) { equal(e.message, "boom"); });
});

test("onRejected can recover", function () {
    return adapter.rejected("bad")
        .then(null, function (r) { equal(r, "bad"); return "recovered"; })
        .then(function (v) { equal(v, "recovered"); });
});

test("onRejected returning a rejected promise rejects", function () {
    var d = adapter.deferred();
    var p = adapter.rejected("bad").then(null, function () { return d.promise; });
    setTimeout(function () { d.reject("still-bad"); }, 1);
    return p.then(function () { throw new Error("should reject"); }, function (r) { equal(r, "still-bad"); });
});

test("non-function then arguments pass values through", function () {
    return adapter.resolved(11)
        .then(null, null)
        .then(undefined, 5)
        .then(function (v) { equal(v, 11); });
});

test("promise can have multiple independent chains", function () {
    var p = adapter.resolved(1);
    var p2 = p.then(function (v) { return v + 1; });
    var p3 = p.then(function (v) { return v + 10; });
    return Promise.all([p2, p3]).then(function (a) { equal(a.join(","), "2,11"); });
});

test("onFulfilled receives only one argument", function () {
    return adapter.resolved(1).then(function (v, extra) {
        equal(v, 1);
        equal(extra, undefined, "second argument should be undefined");
    });
});

var passed = 0;
var failed = 0;
var chain = Promise.resolve();
queue.forEach(function (item) {
    chain = chain.then(function () {
        return Promise.resolve()
            .then(function () { return item.fn(); })
            .then(function () { passed++; }, function (e) {
                failed++;
                console.log("FAIL " + item.name + ": " + (e && e.message ? e.message : String(e)));
            });
    });
});
chain.then(function () {
    console.log("__PROMISES_APLUS__ pass=" + passed + " fail=" + failed + " total=" + queue.length);
});
