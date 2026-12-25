// tests/modern_test.y — Modern JavaScript features, host APIs, GC reclaim,
// hardening, and Interpreter/JIT parity (modernized yjs).

import std.test;
import value;
import isolate;
import lexer;
import compiler;
import vm;
import jit;

def check_num(name: str, src: str, want: long, fuel: long) -> void {
    let iso = isolate.create(fuel);
    test.ck(name + ": isolate create", iso.valid, "mmap failed");
    defer isolate.destroy(iso);
    let h0 = heap_used();
    let ok_src = isolate.load_source_bytes(iso, src);
    let ok_lex = ok_src && lexer.tokenize(iso);
    let ok_cmp = ok_lex && compiler.compile(iso);
    let st_i = ok_cmp ? vm.run(iso) : isolate.STATUS_ERR;
    let res_i = isolate.rd64(iso.reg_base);
    let ok_jit = ok_cmp && jit.compile_jit(iso);
    let st_j = ok_jit ? jit.run_jit(iso) : isolate.STATUS_ERR;
    let res_j = isolate.rd64(iso.reg_base);
    let h1 = heap_used();
    test.ck(name + ": compile", ok_cmp, "compile failed");
    test.ck_eq(name + ": interp status", st_i, isolate.STATUS_OK);
    test.ck_eq(name + ": interp value", res_i, want);
    test.ck_eq(name + ": jit status", st_j, isolate.STATUS_OK);
    test.ck_eq(name + ": jit value", res_j, want);
    test.ck_eq(name + ": heap_delta", h1 - h0, 0);
}

def check_str(name: str, src: str, want: str, fuel: long) -> void {
    let iso = isolate.create(fuel);
    test.ck(name + ": isolate create", iso.valid, "mmap failed");
    defer isolate.destroy(iso);
    let h0 = heap_used();
    let ok_src = isolate.load_source_bytes(iso, src);
    let ok_lex = ok_src && lexer.tokenize(iso);
    let ok_cmp = ok_lex && compiler.compile(iso);
    let st_i = ok_cmp ? vm.run(iso) : isolate.STATUS_ERR;
    let res_i = isolate.rd64(iso.reg_base);
    let ok_jit = ok_cmp && jit.compile_jit(iso);
    let st_j = ok_jit ? jit.run_jit(iso) : isolate.STATUS_ERR;
    let res_j = isolate.rd64(iso.reg_base);
    let h1 = heap_used();
    test.ck(name + ": compile", ok_cmp, "compile failed");
    test.ck_eq(name + ": interp status", st_i, isolate.STATUS_OK);
    test.ck_eq(name + ": jit status", st_j, isolate.STATUS_OK);
    test.ck(name + ": interp is str", value.js_is_handle(res_i, value.TAG_STR), "not string");
    test.ck(name + ": jit is str", value.js_is_handle(res_j, value.TAG_STR), "not string");
    test.ck(name + ": interp==jit", isolate.str_eq(iso, res_i, res_j), "str mismatch");
    region {
        test.ck(name + ": interp text", isolate.str_to_y(iso, res_i) == want, "text mismatch");
        test.ck(name + ": jit text", isolate.str_to_y(iso, res_j) == want, "text mismatch");
    }
    test.ck_eq(name + ": heap_delta", h1 - h0, 0);
}

def check_promise_num(name: str, src: str, want: long, fuel: long) -> void {
    let iso = isolate.create(fuel);
    test.ck(name + ": isolate create", iso.valid, "mmap failed");
    defer isolate.destroy(iso);
    let h0 = heap_used();
    let ok_src = isolate.load_source_bytes(iso, src);
    let ok_lex = ok_src && lexer.tokenize(iso);
    let ok_cmp = ok_lex && compiler.compile(iso);
    let st = ok_cmp ? vm.run(iso) : isolate.STATUS_ERR;
    let res = isolate.rd64(iso.reg_base);
    let h1 = heap_used();
    test.ck_eq(name + ": status", st, isolate.STATUS_OK);
    test.ck(name + ": is promise", value.js_is_handle(res, value.TAG_PROMISE), "not promise");
    test.ck_eq(name + ": fulfilled state", isolate.prom_state(iso, res), isolate.PROM_FULFILLED);
    test.ck_eq(name + ": value", isolate.prom_value(iso, res), want);
    test.ck_eq(name + ": heap_delta", h1 - h0, 0);
}

def check_syntax_error(name: str, src: str) -> void {
    let iso = isolate.create(10000);
    test.ck(name + ": isolate create", iso.valid, "mmap failed");
    defer isolate.destroy(iso);
    let h0 = heap_used();
    let ok_src = isolate.load_source_bytes(iso, src);
    let ok_lex = ok_src && lexer.tokenize(iso);
    let ok_cmp = ok_lex && compiler.compile(iso);
    let h1 = heap_used();
    test.ck(name + ": rejected", !ok_cmp && iso.last_status == isolate.STATUS_SYNTAX_ERR, "expected syntax error");
    test.ck_eq(name + ": heap_delta", h1 - h0, 0);
}

def check_jit_native(name: str, src: str, want: long, fuel: long) -> void {
    let iso = isolate.create(fuel);
    test.ck(name + ": isolate create", iso.valid, "mmap failed");
    defer isolate.destroy(iso);
    let h0 = heap_used();
    let ok = isolate.load_source_bytes(iso, src) && lexer.tokenize(iso) && compiler.compile(iso);
    let st_i = ok ? vm.run(iso) : isolate.STATUS_ERR;
    let res_i = isolate.rd64(iso.reg_base);
    let ok_j = ok && jit.compile_jit(iso);
    let st_j = ok_j ? jit.run_jit(iso) : isolate.STATUS_ERR;
    let res_j = isolate.rd64(iso.reg_base);
    let h1 = heap_used();
    test.ck_eq(name + ": interp status", st_i, isolate.STATUS_OK);
    test.ck_eq(name + ": interp value", res_i, want);
    test.ck_eq(name + ": jit status", st_j, isolate.STATUS_OK);
    test.ck_eq(name + ": jit value", res_j, want);
    test.ck(name + ": native compiled", iso.jit_len > 3, "jit used fallback stub");
    test.ck(name + ": native hits", iso.jit_native_hits > 0, "no native iterations");
    test.ck_eq(name + ": heap_delta", h1 - h0, 0);
}

def check_jit_bailout_str(name: str, src: str, want: str, fuel: long) -> void {
    let iso = isolate.create(fuel);
    test.ck(name + ": isolate create", iso.valid, "mmap failed");
    defer isolate.destroy(iso);
    let h0 = heap_used();
    let ok = isolate.load_source_bytes(iso, src) && lexer.tokenize(iso) && compiler.compile(iso);
    let st_i = ok ? vm.run(iso) : isolate.STATUS_ERR;
    let res_i = isolate.rd64(iso.reg_base);
    let ok_j = ok && jit.compile_jit(iso);
    let st_j = ok_j ? jit.run_jit(iso) : isolate.STATUS_ERR;
    let res_j = isolate.rd64(iso.reg_base);
    let h1 = heap_used();
    test.ck_eq(name + ": interp status", st_i, isolate.STATUS_OK);
    test.ck_eq(name + ": jit status", st_j, isolate.STATUS_OK);
    test.ck(name + ": interp is str", value.js_is_handle(res_i, value.TAG_STR), "not string");
    test.ck(name + ": jit is str", value.js_is_handle(res_j, value.TAG_STR), "not string");
    region {
        test.ck(name + ": interp text", isolate.str_to_y(iso, res_i) == want, "text mismatch");
        test.ck(name + ": jit text", isolate.str_to_y(iso, res_j) == want, "text mismatch");
    }
    test.ck(name + ": took native bailout", iso.jit_bailouts > 0, "expected bailout to VM");
    test.ck_eq(name + ": heap_delta", h1 - h0, 0);
}

def check_jit_speed(name: str, src: str, want: long, fuel: long) -> void {
    let iso_i = isolate.create(fuel);
    let iso_j = isolate.create(fuel);
    test.ck(name + ": isolate create", iso_i.valid && iso_j.valid, "mmap failed");
    defer isolate.destroy(iso_i);
    defer isolate.destroy(iso_j);
    let h0 = heap_used();
    let ok_i = isolate.load_source_bytes(iso_i, src) && lexer.tokenize(iso_i) && compiler.compile(iso_i);
    let ok_j = isolate.load_source_bytes(iso_j, src) && lexer.tokenize(iso_j) && compiler.compile(iso_j);
    let ok_c = ok_j && jit.compile_jit(iso_j);
    if ok_i && ok_c {
        let t0 = clock_us();
        let st_i = vm.run(iso_i);
        let ti = clock_us() - t0;
        let t1 = clock_us();
        let st_j = jit.run_jit(iso_j);
        let tj = clock_us() - t1;
        let h1 = heap_used();
        test.ck_eq(name + ": interp status", st_i, isolate.STATUS_OK);
        test.ck_eq(name + ": jit status", st_j, isolate.STATUS_OK);
        test.ck_eq(name + ": interp value", isolate.rd64(iso_i.reg_base), want);
        test.ck_eq(name + ": jit value", isolate.rd64(iso_j.reg_base), want);
        test.ck(name + ": native hits", iso_j.jit_native_hits > 0, "no native iterations");
        test.ck(name + ": >=15x faster", tj > 0 && ti >= tj * 15, "speedup below 15x");
        test.ck_eq(name + ": heap_delta", h1 - h0, 0);
    } else {
        test.ck(name + ": compile", false, "compile failed");
    }
}

// --- Language semantics ---
check_num("optional_nullish",
    "let a=null; let b={x:{y:5}}; return (a?.x ?? 7) + (b?.x?.y ?? 0) + (a ?? 3);", 15, 10000);
check_num("logical_assign",
    "let a=0; a ||= 5; let b=7; b &&= 9; let c=null; c ??= 4; return a+b+c;", 18, 10000);
check_num("destructuring_assignment",
    "let a,b; [a,b]=[1,2]; let o={}; ({x:o.x}={x:5}); let rest,extra; ({a:rest,...extra}={a:9,b:8}); return a+b+o.x+rest+extra.b;", 25, 10000);
check_num("destructure_defaults",
    "function f(a,{b=2}={},...r){return a+b+r.length;} let [x=3,y=4]=[undefined,5]; return f(1,{},7,8)+x+y;", 13, 10000);
check_num("labeled_switch_loop",
    "let s=0; outer: for(let i=0;i<4;i++){ switch(i){ case 2: continue outer; default: s+=i; } if(i===3) break; } return s;", 4, 10000);
check_num("try_catch_finally",
    "let s=0; function f(){ try { throw 1; } catch(e){ return e+2; } finally { s+=10; } } let r=f(); return r+s;", 13, 10000);
check_str("template_interp", "let name='y'; return `hi ${name}! ${1+2}`;", "hi y! 3", 10000);

// --- Classes ---
check_num("class_fields_private_super",
    "class A{ x=1; #p=2; get v(){return this.x+this.#p;} set v(z){this.x=z;} m(){return 10;} } class B extends A{ y=3; get v(){return super.v+this.y;} set v(z){super.v=z;} m(){return super.m()+5;} } let b=new B(); b.v=4; return b.v + b.m();", 24, 10000);
check_num("class_static_blocks",
    "class A{ static z=2; static { this.w=3; } static get s(){return this.z+this.w;} } return A.s;", 5, 10000);
check_num("class_expr_new_target",
    "let K=class{constructor(x){this.x=x;}}; function F(){ return new.target===F; } let f=new F(); return new K(7).x + (f?1:0);", 8, 10000);
check_num("object_proto_and_methods",
    "let p={m(){return 4;}}; let o={__proto__:p, x:3, get y(){return this.x+1;}}; return o.m()+o.y;", 8, 10000);

// --- Generators / iterators ---
check_num("generator_basic",
    "function* g(){ yield 1; yield 2; return 3; } let it=g(); let a=it.next(); let b=it.next(); let c=it.next(); let d=it.next(); return a.value*100+b.value*10+c.value+(c.done?1:0)+(d.done?1:0);", 125, 10000);
check_str("generator_yield_star",
    "function* g(){ yield* [1,2]; yield 3; } let s=''; for(let v of g()) s+=v; return s;", "123", 10000);
check_str("iterators_and_spread",
    "let s=new Set([1,2,3]); let a=[...s].map(x=>x*2); let it=[7,8].values(); return a.join(',')+':'+it.next().value+it.next().value;", "2,4,6:78", 10000);
check_str("gen_return_finally_basic",
    "let log=[]; function* g(){ try { yield 1; } finally { log.push('fin'); } } let it=g(); let a=it.next(); let b=it.return(5); return [a.value,a.done,b.value,b.done,log.join(',')].join('|');",
    "1|false|5|true|fin", 10000);
check_str("gen_return_finally_yield",
    "let log=[]; function* g(){ try { yield 1; } finally { log.push('fin'); yield 2; } } let it=g(); let a=it.next(); let b=it.return(5); let c=it.next('R'); return [a.value,a.done,b.value,b.done,c.value,c.done,log.join(',')].join('|');",
    "1|false|2|false|5|true|fin", 10000);
check_str("gen_return_finally_override",
    "function* g1(){ try { yield 1; } finally { return 99; } } let it=g1(); it.next(); let b=it.return(5); let r1=b.value+':'+b.done; function* g2(){ try { yield 1; } finally { throw 'F'; } } let it2=g2(); it2.next(); let r2; try { it2.return(5); r2='bad'; } catch(e){ r2='caught:'+e; } return r1+'|'+r2;",
    "99:true|caught:F", 10000);
check_str("gen_throw_catch",
    "let log=[]; function* g(){ try { yield 1; } catch(e){ log.push('c:'+e); return 7; } } let it=g(); it.next(); let b=it.throw('E'); return b.value+':'+b.done+':'+log.join(',');",
    "7:true:c:E", 10000);
check_str("gen_throw_finally_propagates",
    "let log=[]; function* g(){ try { yield 1; } finally { log.push('fin'); } } let it=g(); it.next(); let r; try { it.throw('E'); } catch(e){ r='caught:'+e; } return r+'|'+log.join(',');",
    "caught:E|fin", 10000);
check_str("gen_return_prestart",
    "let log=[]; function* g(){ log.push('body'); try { yield 1; } finally { log.push('fin'); } } let it=g(); let b=it.return(5); return [b.value,b.done,log.join(',')].join('|');",
    "5|true|", 10000);
check_str("gen_try_catch_finally_return",
    "let log=[]; function* g(){ try { yield 1; } catch(e){ log.push('catch:'+e); } finally { log.push('fin'); } } let it=g(); it.next(); let b=it.return(5); return [b.value,b.done,log.join(',')].join('|');",
    "5|true|fin", 10000);
check_str("gen_try_catch_finally_throw",
    "let log=[]; function* g(){ try { yield 1; } catch(e){ log.push('catch:'+e); } finally { log.push('fin'); } } let it=g(); it.next(); let b=it.throw('E'); return [b.value,b.done,log.join(',')].join('|');",
    "|true|catch:E,fin", 10000);
check_str("gen_nested_finally_return",
    "let log=[]; function* g(){ try { try { yield 1; } finally { log.push('inner'); yield 2; } } finally { log.push('outer'); yield 3; } } let it=g(); let a=it.next(); let b=it.return(10); let c=it.next(); let d=it.next(); let e=it.next(); return [a.value,a.done,b.value,b.done,c.value,c.done,d.value,d.done,e.value,e.done,log.join(',')].join('|');",
    "1|false|2|false|3|false|10|true||true|inner,outer", 20000);
check_str("yield_star_throw_forward",
    "let log=[]; let inner={ [Symbol.iterator](){return this}, next(){return {value:1,done:false}}, throw(e){log.push('throw:'+e); return {value:2,done:true}} }; let it=(function*(){ let r=yield* inner; return 'R'+r; })(); let a=it.next(); let b=it.throw('E'); return [a.value,a.done,b.value,b.done,log.join(',')].join('|');",
    "1|false|R2|true|throw:E", 10000);
check_str("yield_star_throw_missing_closes",
    "let log=[]; let inner={ [Symbol.iterator](){return this}, next(){return {value:1,done:false}}, return(){log.push('ret'); return {value:9,done:true}} }; let it=(function*(){ try { yield* inner; } catch(e){ log.push('caught:'+e.name); return 'C'; } })(); let a=it.next(); let b=it.throw('E'); return [a.value,a.done,b.value,b.done,log.join(',')].join('|');",
    "1|false|C|true|ret,caught:TypeError", 10000);
check_str("yield_star_return_forward",
    "let log=[]; let n=0; let inner={ [Symbol.iterator](){return this}, next(){return {value:1,done:false}}, return(v){ n++; if(n===1){ log.push('r1:'+v); return {value:7,done:false}; } log.push('r2:'+v); return {value:v+10,done:true}; } }; let it=(function*(){ try { yield* inner; } finally { log.push('fin'); } })(); let a=it.next(); let b=it.return(5); let c=it.return(6); return [a.value,a.done,b.value,b.done,c.value,c.done,log.join(',')].join('|');",
    "1|false|7|false|16|true|r1:5,r2:6,fin", 10000);
check_str("yield_star_missing_return",
    "let log=[]; let inner={ [Symbol.iterator](){return this}, next(){return {value:1,done:false}} }; let it=(function*(){ try { yield* inner; } finally { log.push('fin'); } })(); let a=it.next(); let b=it.return(9); return [a.value,a.done,b.value,b.done,log.join(',')].join('|');",
    "1|false|9|true|fin", 10000);
check_str("yield_star_sequence_return",
    "let log=[]; let it=(function*(){ try { yield* [1,2,3]; } finally { log.push('fin'); } })(); let a=it.next(); let b=it.return(7); return [a.value,a.done,b.value,b.done,log.join(',')].join('|');",
    "1|false|7|true|fin", 10000);
check_str("yield_star_close_error",
    "let log=[]; let inner={ [Symbol.iterator](){return this}, next(){return {value:1,done:false}}, return(){log.push('ret'); throw 'RERR';} }; let it=(function*(){ try { yield* inner; return 'bad'; } catch(e){ log.push('caught:'+e); return 'C'; } finally { log.push('fin'); } })(); let a=it.next(); let b=it.return(9); return [a.value,a.done,b.value,b.done,log.join(',')].join('|');",
    "1|false|C|true|ret,caught:RERR,fin", 10000);
check_str("yield_star_nested_generator_return",
    "let log=[]; function* inner(){ try { yield 1; } finally { log.push('ifin'); yield 2; } } function* outer(){ try { let v=yield* inner(); return 'end'+v; } finally { log.push('ofin'); } } let it=outer(); let a=it.next(); let b=it.return(5); let c=it.next(); let d=it.next(); return [a.value,a.done,b.value,b.done,c.value,c.done,d.value,d.done,log.join(',')].join('|');",
    "1|false|2|false|end5|true||true|ifin,ofin", 20000);
check_str("async_gen_return_finally_yield",
    "let log=[]; async function* g(){ try { yield 1; } finally { log.push('fin'); yield 2; } } let it=g(); let a=await it.next(); let b=await it.return(5); let c=await it.next(); return [a.value,a.done,b.value,b.done,c.value,c.done,log.join(',')].join('|');",
    "1|false|2|false|5|true|fin", 10000);
check_str("async_gen_throw_finally_yield",
    "let log=[]; async function* g(){ try { yield 1; } finally { log.push('fin'); yield 2; } } let it=g(); let a=await it.next(); let b=await it.throw('E'); let r; try { await it.next(); r='bad'; } catch(e){ r='caught:'+e; } return [a.value,a.done,b.value,b.done,log.join(','),r].join('|');",
    "1|false|2|false|fin|caught:E", 10000);
check_str("async_gen_return_finally_override",
    "async function* g(){ try { yield 1; } finally { return 99; } } let it=g(); await it.next(); let b=await it.return(5); return b.value+':'+b.done;",
    "99:true", 10000);
check_str("async_yield_star_return_forward",
    "let log=[]; let ai={ [Symbol.asyncIterator](){return this}, next(){return Promise.resolve({value:1,done:false})}, return(v){log.push('r:'+v); return Promise.resolve({value:'D',done:true})} }; async function* g(){ try { yield* ai; } finally { log.push('fin'); } } let it=g(); let a=await it.next(); let b=await it.return(5); return [a.value,a.done,b.value,b.done,log.join(',')].join('|');",
    "1|false|D|true|r:5,fin", 10000);
check_str("async_yield_star_throw_forward",
    "let log=[]; let ai={ [Symbol.asyncIterator](){return this}, next(){return Promise.resolve({value:1,done:false})}, throw(e){log.push('t:'+e); return Promise.resolve({value:'TE',done:true})} }; async function* g(){ let r=yield* ai; return 'R'+r; } let it=g(); let a=await it.next(); let b=await it.throw('E'); return [a.value,a.done,b.value,b.done,log.join(',')].join('|');",
    "1|false|RTE|true|t:E", 10000);

// --- Async / Promise ---
check_num("async_await_basic",
    "async function f(){ let a=await Promise.resolve(10); let b=await Promise.resolve(20); return a+b; } let r=0; f().then(v=>{r=v;}); return 0;", 0, 10000);
check_promise_num("async_await_value",
    "async function f(){ let a=await Promise.resolve(10); let b=await Promise.resolve(20); return a+b; } f();", 30, 10000);
check_promise_num("async_try_catch",
    "async function f(){ try { await Promise.reject('bad'); } catch(e){ return 7; } } f();", 7, 10000);
check_promise_num("async_throw_catch",
    "async function f(){ throw new Error('boom'); } f().catch(e=>42);", 42, 10000);
check_promise_num("promise_thenable",
    "Promise.resolve({then(res){res(11);}}).then(x=>x+1);", 12, 10000);
check_promise_num("promise_all",
    "Promise.all([Promise.resolve(1),2,Promise.resolve(3)]).then(a=>a[0]+a[1]+a[2]);", 6, 10000);
check_promise_num("promise_combinators",
    "Promise.allSettled([Promise.reject('x'),Promise.resolve(2)]).then(a=>a.length);", 2, 10000);
check_promise_num("promise_any",
    "Promise.any([Promise.reject(1),Promise.resolve(9)]);", 9, 10000);
check_promise_num("promise_race",
    "Promise.race([Promise.resolve(4),Promise.reject(5)]);", 4, 10000);
check_promise_num("promise_with_resolvers",
    "let r=Promise.withResolvers(); r.resolve(8); r.promise;", 8, 10000);
check_promise_num("queue_microtask",
    "new Promise(res=>queueMicrotask(()=>res(21)));", 21, 10000);
check_promise_num("timers_order",
    "new Promise(res=>{ let out=''; Promise.resolve().then(()=>{out+='m';}); setTimeout(()=>{ out+='t'; res(out==='mt'?1:0); },5); });", 1, 10000);
check_promise_num("timers_clear_interval",
    "new Promise(res=>{ let c=0; let id=setInterval(()=>{ c++; if(c===3){ clearInterval(id); res(c); } },0); });", 3, 10000);

// --- Collections ---
check_str("collections",
    "let m=new Map([['a',1],['b',2]]); m.set('c',3); let s=new Set([1,2,2,3]); let k={}; let wm=new WeakMap([[k,7]]); let ws=new WeakSet([k]); return m.get('a')+m.size+':'+s.size+':'+wm.get(k)+':'+ws.has(k)+':'+[...m.keys()].join('');", "4:3:7:true:abc", 10000);
check_str("from_entries_iterable",
    "let m=new Map([['x',1],['y',2]]); function* g(){yield ['z',3];} let o=Object.fromEntries(m); let o2=Object.fromEntries(g()); return o.x+','+o2.z;", "1,3", 10000);

// --- Binary data ---
check_num("typed_arrays",
    "let u=new Uint8Array([1,255,256,-1]); let i=new Int32Array(2); i[0]=123456789; let f=new Float32Array([1.5,0.1]); let g=new Float64Array([1.25]); return u[0]+u[1]+u[2]+u[3]+i[0]+Math.round(f[0]*10)+Math.round(f[1]*10)+g[0]*4;", 123457321, 10000);
check_str("arraybuffer_dataview",
    "let b=new ArrayBuffer(8); let d=new DataView(b); d.setInt32(0,123456); d.setFloat64(0,3.25); let a=b.slice(1,3); return d.getFloat64(0)+':'+a.byteLength;", "3.25:2", 10000);
check_str("text_codec",
    "let e=new TextEncoder(); let d=new TextDecoder(); let b=e.encode('hé😀'); return b.length+':'+d.decode(b);", "7:hé😀", 10000);

// --- RegExp / String ---
check_num("regex_core",
    "let m=/(\\d+)-(\\d+)/.exec('x12-34y'); return (+m[1])*100+(+m[2])+m.index*10000;", 11234, 10000);
check_str("regex_global_replace",
    "return 'a1b22c333'.match(/\\d+/g).join('|') + ':' + 'a1b2c3'.replace(/\\d/g, x=>String(Number(x)*2));", "1|22|333:a2b4c6", 10000);
check_str("regex_split_search",
    "return 'a1b2'.split(/\\d/).join('-') + ':' + 'abc'.search(/b./) + ':' + /^[a-z]+$/.test('hello');", "a-b-:1:true", 10000);
check_str("regex_matchall",
    "let s=''; for(let m of 'x1y2'.matchAll(/\\d/g)) s+=m[0]; return s;", "12", 10000);
check_str("string_methods",
    "return '  Hi  '.trim().toUpperCase()+':'+'abc'.padStart(5,'0')+':'+'a-b'.replaceAll('-','+')+':'+String.fromCodePoint(0x1F600).codePointAt(0).toString(16);", "HI:00abc:a+b:1f600", 10000);

// --- Proxy / Reflect ---
check_num("proxy_reflect",
    "let t={x:1}; let p=new Proxy(t,{get(o,k){ return k==='y'?40:o[k]; }, set(o,k,v){ o[k]=v*2; return true; }, has(o,k){ return k==='y'||k in o; }}); p.x=5; let r=(p.x)+(p.y)+((('y' in p)&&('z' in p))?0:100); return Reflect.get(p,'y')+r;", 190, 10000);
check_str("proxy_apply_construct",
    "let f=function(a,b){return a+b;}; let P=new Proxy(f,{apply(t,th,args){return t(args[0],args[1])*10;}, construct(t,args){return {v:args[0]+1};}}); let g=function(x){this.x=x;}; let C=new Proxy(g,{construct(t,args){return {v:args[0]+1};}}); return P(2,3)+','+new C(5).v+','+typeof P;", "50,6,function", 10000);

// --- Host APIs ---
check_str("date_iso",
    "return new Date(0).toISOString()+':'+Date.UTC(2020,0,1);", "1970-01-01T00:00:00.000Z:1577836800000", 10000);
check_str("json_roundtrip",
    "let o={a:1,b:[true,null,'x']}; let s=JSON.stringify(o); let p=JSON.parse(s); return s+':'+p.b[2];", "{\"a\":1,\"b\":[true,null,\"x\"]}:x", 10000);
check_str("url_searchparams",
    "let u=new URL('https://user:pass@example.com:8080/a/b?x=1&y=2#frag'); let p=new URLSearchParams('b=2&a=1'); p.sort(); let p2=new URLSearchParams(); p2.append('q','a b'); return u.hostname+'|'+u.port+'|'+u.pathname+'|'+u.hash+'|'+p.toString()+'|'+p2.toString();", "example.com|8080|/a/b|#frag|a=1&b=2|q=a%20b", 10000);
check_num("abort_controller",
    "let c=new AbortController(); let n=0; c.signal.addEventListener('abort',()=>{n=7;}); c.abort('stop'); return n+(c.signal.aborted?1:0)+(c.signal.reason==='stop'?10:0);", 18, 10000);
check_num("structured_clone",
    "let o={a:1,b:[2,{c:3}]}; let c=structuredClone(o); c.b[1].c=9; return o.b[1].c*10+c.b[1].c;", 39, 10000);
check_str("crypto_and_misc",
    "let a=new Uint8Array(8); crypto.getRandomValues(a); return (a.length===8)+':'+ArrayBuffer.isView(a)+':'+Math.max(1,5,3)+':'+Math.hypot(3,4);", "true:true:5:5", 10000);

// --- ESM export syntax and Unicode strings ---
check_num("esm_exports", "export const A=2; export function f(x){return x*3;} export class C{ m(){return 4;} } return A+f(3)+new C().m();", 15, 10000);
check_str("unicode_strings", "return 'héllo😀'.slice(1,5)+':'+[...'ab'].join('-');", "éllo:a-b", 10000);

// --- GC and hardening gates ---
{
    let iso = isolate.create(100000);
    defer isolate.destroy(iso);
    let h0 = heap_used();
    isolate.load_source_bytes(iso, "let a=[]; for(let i=0;i<5000;i++){ let o={v:i}; a.push(o.v); } let s=0; for(let i=0;i<200;i++){ let p=Promise.resolve(i); } return a.length;");
    lexer.tokenize(iso);
    compiler.compile(iso);
    let st = vm.run(iso);
    let h1 = heap_used();
    test.ck_eq("gc_stress: status", st, isolate.STATUS_OK);
    test.ck_eq("gc_stress: result", isolate.rd64(iso.reg_base), 5000);
    test.ck("gc_stress: slabs reclaimed after sweep", iso.obj_live < 200 && iso.arr_live < 200, "too many live slabs");
    test.ck_eq("gc_stress: zero host heap", h1 - h0, 0);
}

{
    // Strict hardening / memory safety: object cap produces clean OOM, not crash.
    let iso = isolate.create(20000000);
    defer isolate.destroy(iso);
    let h0 = heap_used();
    isolate.load_source_bytes(iso, "let a=[]; for(let i=0;i<100000;i++){ a.push({x:i}); } return a.length;");
    lexer.tokenize(iso);
    let cok = compiler.compile(iso);
    let st = cok ? vm.run(iso) : isolate.STATUS_ERR;
    let h1 = heap_used();
    test.ck_eq("gc_cap: status OOM", st, isolate.STATUS_OOM);
    test.ck_eq("gc_cap: zero host heap", h1 - h0, 0);
}

{
    // Suspended-frame cleanup: completed generators and async continuations release slabs.
    let iso = isolate.create(100000);
    let h0 = heap_used();
    isolate.load_source_bytes(iso, "function* g(){ yield 1; yield 2; return 3; } let it=g(); while(!it.next().done){ } function* h(){ try { yield 1; } finally { yield 2; } } let ih=h(); ih.next(); ih.return(5); ih.next(); async function f(){ return await Promise.resolve(7); } f().then(v=>v);");
    lexer.tokenize(iso);
    compiler.compile(iso);
    let st = vm.run(iso);
    let h1 = heap_used();
    test.ck_eq("frame_cleanup: status", st, isolate.STATUS_OK);
    test.ck_eq("frame_cleanup: gen_live", iso.gen_live, 0);
    test.ck_eq("frame_cleanup: async_live", iso.async_live, 0);
    test.ck_eq("frame_cleanup: zero host heap", h1 - h0, 0);
    isolate.destroy(iso);
    test.ck_eq("teardown: obj_live zero", iso.obj_live, 0);
    test.ck_eq("teardown: arr_live zero", iso.arr_live, 0);
    test.ck_eq("teardown: str_live zero", iso.str_live, 0);
    test.ck_eq("teardown: clo_live zero", iso.clo_live, 0);
    test.ck_eq("teardown: env_live zero", iso.env_live, 0);
    test.ck_eq("teardown: prom_live zero", iso.prom_live, 0);
    test.ck_eq("teardown: async_live zero", iso.async_live, 0);
    test.ck_eq("teardown: gen_live zero", iso.gen_live, 0);
}

check_num("async_arrow",
    "let f=async x=>{ return (await Promise.resolve(x))*2; }; return 0;", 0, 10000);
check_promise_num("async_arrow_value",
    "let f=async x=>{ let a=await Promise.resolve(x); return a*2; }; f(21);", 42, 10000);
check_promise_num("promise_finally_ok",
    "Promise.resolve(3).finally(()=>9);", 3, 10000);
check_str("promise_finally_reject",
    "let r=''; Promise.reject('e').finally(()=>9).catch(x=>{r=x;}); return 'x';", "x", 10000);
check_str("json_pretty_replacer",
    "return JSON.stringify({a:1,b:[2]},null,2)==='{\\n  \"a\": 1,\\n  \"b\": [\\n    2\\n  ]\\n}' ? 'ok' : 'bad';", "ok", 10000);
check_num("json_reviver",
    "return JSON.parse('{\"a\":1,\"b\":2}',(k,v)=>typeof v==='number'?v*2:v).a + JSON.parse('{\"a\":1,\"b\":2}',(k,v)=>typeof v==='number'?v*2:v).b;", 6, 10000);

// --- BigInt ---
check_num("bigint_typeof",
    "return typeof 10n === 'bigint' && typeof BigInt(2) === 'bigint' ? 1 : 0;", 1, 10000);
check_str("bigint_arith",
    "let a=123456789012345678901234567890n; let b=987654321n; return String(a+b)+'|'+String(a*b)+'|'+String(a/7n)+'|'+String(a%7n)+'|'+String(2n**100n);",
    "123456789012345678902222222211|121932631124828532112482853211126352690|17636684144620811271604938270|0|1267650600228229401496703205376", 10000);
check_str("bigint_loop",
    "let s=0n; for(let i=0n;i<5n;i++){ s+=i; } return String(s)+':'+String(255n.toString(16))+':'+String(BigInt.asUintN(8,-1n));",
    "10:ff:255", 10000);
check_num("bigint_coercions",
    "let ok=1; if(10n==10){}else ok=0; if(10n===10) ok=0; if(10n<20n){}else ok=0; if(Number(10n)===10){}else ok=0; try { 1n + 1; ok=0; } catch(e) { } return ok;", 1, 10000);

// --- Async generators, for-await, top-level await ---
check_num("top_level_await",
    "let x = await Promise.resolve(21); let y = await 21; return x + y;", 42, 10000);
check_str("top_level_for_await",
    "let out=''; for await (const x of [Promise.resolve(1),2,3]) out += x; return out;", "123", 10000);
check_num("async_generator_for_await",
    "let s=0; async function* g(){ yield 1; yield await Promise.resolve(2); yield 3; } for await (const x of g()) s+=x; return s;", 6, 10000);
check_promise_num("async_generator_next",
    "async function* g(){ yield 5; } g().next().then(r=>r.value);", 5, 10000);

check_str("tagged_templates",
    "function tag(s,...v){ return s.join('|')+':'+s.raw.join('|')+':'+v.join(','); } let x=2; return tag`a${x}b${x+1}c`+'/'+String.raw`a\\nb${1+2}c`;",
    "a|b|c:a|b|c:2,3/a\\nb3c", 10000);
check_str("regex_lookaround_backref_groups",
    "let a=/foo(?=bar)/.test('foobar')+','+/foo(?!bar)/.test('foobaz'); let m=/(?<y>\\d{4})-(?<m>\\d{2})/.exec('2024-05'); let b=/(\\w+)\\s+\\1/.exec('hi hi there')[0]; return a+':'+m.groups.y+'-'+m.groups.m+':'+b+':'+'abc'.replace(/(?<x>b)/,'[$<x>]');",
    "true,true:2024-05:hi hi:a[b]c", 10000);
check_str("date_methods",
    "let d=new Date('2024-05-15T12:34:56.789Z'); let a=d.getUTCFullYear()+'-'+(d.getUTCMonth()+1)+'-'+d.getUTCDate()+' '+d.getUTCHours()+':'+d.getUTCMinutes()+':'+d.getUTCSeconds()+'.'+d.getUTCMilliseconds(); d.setTime(0); let b=d.toISOString(); return a+'|'+b;",
    "2024-5-15 12:34:56.789|1970-01-01T00:00:00.000Z", 10000);
check_str("typedarray_callbacks",
    "let a=new Int32Array([1,2,3]); let b=a.map(x=>x*2); let c=a.filter(x=>x>1); return (b.constructor===Int32Array)+','+b.join(',')+':'+c.join(',')+':'+a.reduce((s,x)=>s+x,0)+':'+a.some(x=>x>2)+':'+new Uint8Array([3,1,2]).sort().join(',');",
    "true,2,4,6:2,3:6:true:1,2,3", 10000);

check_num("for_await_async_iterator",
    "let obj={ [Symbol.asyncIterator](){ let i=0; return { next(){ i++; return Promise.resolve(i<=3 ? {value:i,done:false} : {value:undefined,done:true}); } }; } }; let s=0; for await (const x of obj) s+=x; return s;",
    6, 10000);
check_str("structured_clone_cycle",
    "let o={a:1}; o.self=o; let c=structuredClone(o); return (c!==o)+','+(c.self===c)+','+c.a;",
    "true,true,1", 10000);
check_promise_num("thenable_job_ordering",
    "new Promise(res=>{ let order=[]; let t={then(r){order.push('then'); r(1);}}; Promise.resolve(t).then(()=>{order.push('done'); res(order.join(',')==='sync,then,done'?1:0);}); order.push('sync'); });",
    1, 10000);

// --- Promise/A+ edge behavior ---
check_promise_num("promise_thenable_async_edge",
    "new Promise(res=>{ let calls=0; let order=[]; let t={get then(){ calls++; return function(r){ order.push('then'); r(7); }; }}; Promise.resolve(t).then(v=>{ order.push('v'+v); res(calls===1 && order.join(',')==='sync,then,v7' ? 1 : 0); }); order.push('sync'); });",
    1, 10000);
check_promise_num("promise_thenable_throw_rejects",
    "Promise.resolve({then(){ throw new TypeError('boom'); }}).catch(e=>e.name==='TypeError'?1:0);",
    1, 10000);
check_promise_num("promise_self_thenable_rejects",
    "let t={then(r){ r(t); }}; Promise.resolve(t).catch(e=>e.name==='TypeError'?1:0);",
    1, 10000);
check_promise_num("promise_resolve_identity",
    "let p=Promise.resolve(5); let q=Promise.resolve(p); return q.then(v=>(q===p && v===5)?1:0);",
    1, 10000);
check_promise_num("promise_executor_throw_after_resolve",
    "new Promise((res)=>{ res(3); throw new Error('ignored'); }).then(v=>v===3?1:0);",
    1, 10000);

// --- Modern stdlib extensions ---
check_str("set_map_operations",
    "let a=new Set([1,2,3]); let b=new Set([2,3,4]); let u=[...a.union(b)].join(','); let i=[...a.intersection(b)].join(','); let d=[...a.difference(b)].join(','); let x=[...a.symmetricDifference(b)].join(','); let m1=new Map([['x',1],['y',2]]); let m2=new Map([['y',2],['z',3]]); return u+'|'+i+'|'+d+'|'+x+'|'+(a.isSubsetOf(b))+','+(new Set([1,2])).isSubsetOf(a)+','+m1.isSubsetOf(m2)+','+[...m1.union(m2)].length;",
    "1,2,3,4|2,3|1|1,4|false,true,false,3", 10000);
check_str("group_by",
    "let r=Object.groupBy([1,8,3,12,5], x=>x%2?'odd':'even'); let m=Map.groupBy([1,2,3,4], x=>x%2); return r.odd.join(',')+'|'+r.even.join(',')+'|'+m.get(1).join(',')+'|'+m.get(0).join(',');",
    "1,3,5|8,12|1,3|2,4", 10000);
check_num("error_cause",
    "let e=new Error('m',{cause:{code:5}}); return (e.message==='m'&&e.cause.code===5&&Object.keys(e).length===0)?1:0;", 1, 10000);
check_str("sort_large_stable",
    "let a=[]; for(let i=0;i<1200;i++) a.push((i*37)%1200); a.sort((x,y)=>x-y); let ok=a[0]===0&&a[1199]===1199; for(let i=1;i<a.length;i++) if(a[i]<a[i-1]) ok=false; let b=[{k:1,v:'a'},{k:0,v:'b'},{k:1,v:'c'},{k:0,v:'d'}]; b.sort((x,y)=>x.k-y.k); return ok+','+b.map(x=>x.v).join('');",
    "true,bdac", 5000000);

check_str("async_generator_pending_await",
    "async function* g(){ yield 1; let x=await new Promise(r=>setTimeout(()=>r(5),0)); yield x; let y=await new Promise(r=>setTimeout(()=>r(2),0)); yield x+y; } let out=[]; for await (const x of g()) out.push(x); return out.join(',');",
    "1,5,7", 100000);
check_str("async_generator_await_reject_catch",
    "async function* g(){ try { await Promise.reject('bad'); } catch(e) { yield 'caught:'+e; } yield 'after'; } let out=[]; for await (const x of g()) out.push(x); return out.join(',');",
    "caught:bad,after", 100000);
check_str("async_generator_await_reject_uncaught",
    "async function* g(){ await new Promise((res,rej)=>setTimeout(()=>rej(new TypeError('boom')),0)); yield 1; } try { for await (const x of g()) {} } catch(e) { return e.name+':'+e.message; }",
    "TypeError:boom", 100000);

check_str("json_tojson_replacer_getters",
    "let o={a:1,toJSON(){return {x:2};}}; let a=JSON.stringify(o); let b=JSON.stringify({a:1,b:2},(k,v)=>k==='b'?undefined:v); let c=JSON.stringify({get x(){return 5;},y:2}); let d=JSON.stringify([10,20],(k,v)=>typeof v==='number'?v+1:v); let e=JSON.stringify(1n,(k,v)=>typeof v==='bigint'?v.toString():v); return a+'|'+b+'|'+c+'|'+d+'|'+e;",
    "{\"x\":2}|{\"a\":1}|{\"x\":5,\"y\":2}|[11,21]|\"1\"", 100000);
check_num("json_replacer_cycle_throws",
    "let o={}; o.self=o; try { JSON.stringify(o); return 0; } catch(e) { return e.name==='TypeError'?1:0; }",
    1, 100000);

check_str("aggregate_error_promise_any",
    "let e=new AggregateError([1,2],'m',{cause:3}); let a=e.name+':'+e.message+':'+e.errors.join(',')+':'+e.cause+':'+(e instanceof Error); let b=await Promise.any([Promise.reject('a'),Promise.reject('b')]).catch(x=>x.name+':'+x.errors.join(',')); return a+'|'+b;",
    "AggregateError:m:1,2:3:true|AggregateError:a,b", 100000);

check_str("host_api_extensions",
    "let id=crypto.randomUUID(); let a=URL.canParse('https://example.com/a')+','+URL.canParse('not a url')+','+URL.canParse('/x','https://a.com/y'); let p=URL.parse('not a url'); let u=URL.parse('https://x.com/a?b=1'); let sz=new URLSearchParams('a=1&b=2&a=3').size; let s=AbortSignal.abort('why'); let c=new AbortController(); let any=AbortSignal.any([c.signal]); let ev=false; any.addEventListener('abort',()=>ev=true); c.abort('x'); return (id.length===36)+','+a+','+(p===null)+','+u.host+','+sz+','+s.aborted+','+s.reason+','+(any.aborted&&any.reason==='x'&&ev);",
    "true,true,false,true,true,x.com,3,true,why,true", 100000);
check_num("abort_signal_timeout",
    "let s=AbortSignal.timeout(5); let ev=false; s.addEventListener('abort',()=>ev=true); await new Promise(r=>setTimeout(r,20)); return (s.aborted&&ev&&s.reason.message.includes('timeout'))?1:0;",
    1, 100000);

check_str("tdz_blocks",
    "function f(){ try { return x; } catch(e){ return e.name; } let x=2; } let r=f(); let r2; { try { r2=x; } catch(e){ r2=e.name; } let x=3; } return r+':'+r2;",
    "ReferenceError:ReferenceError", 10000);
check_syntax_error("early_error_duplicate_let", "let a=1; let a=2;");
check_syntax_error("early_error_let_var", "let a=1; var a=2;");
check_syntax_error("early_error_const_init", "const x;");
check_syntax_error("early_error_param_let", "function f(a){ let a=2; }");
check_num("object_literal_super",
    "let base={x(){return 3;},y:4,get v(){return 10;}}; let o={__proto__:base, v:7, m(){return super.x()+super.y+super.v+this.v;}}; return o.m();",
    24, 10000);
check_str("weak_collections_and_keys",
    "let r=[]; try{ new WeakMap().set(1,2); r.push('bad'); }catch(e){ r.push(e.name); } try{ new WeakSet([1]); r.push('bad'); }catch(e){ r.push(e.name); } try{ new Map(5); r.push('bad'); }catch(e){ r.push(e.name); } r.push([...new Set('ab')].join('')); r.push(Object.keys('xy').join(',')); r.push(Object.keys([3,4]).join(',')); let wm=new WeakMap(); let k={}; wm.set(k,9); r.push(wm.get(k)); return r.join('|');",
    "TypeError|TypeError|TypeError|ab|0,1|0,1|9", 10000);
check_str("proxy_proto_chain_and_keys",
    "let got=false; let p=new Proxy({},{get(t,k,r){ got=(r===o); return k==='x'?42:undefined; }}); let o=Object.create(p); let v=o.x; let q=new Proxy({},{ownKeys(){return ['a'];},getOwnPropertyDescriptor(){return {enumerable:true};}}); return v+':'+got+':'+Object.keys(q).join(',');",
    "42:true:a", 10000);
check_num("for_of_non_iterable_throws",
    "let ok=0; try{ for (let x of 5) {} }catch(e){ ok += e.name==='TypeError'?1:0; } try{ for (let x of {}) {} }catch(e){ ok += e.name==='TypeError'?1:0; } return ok;",
    2, 10000);

check_promise_num("promise_combinator_noniterable_rejects",
    "let p=Promise.all(5); return p.catch(e=>e.name==='TypeError' && p instanceof Promise ? 1 : 0);",
    1, 10000);

check_str("ieee_division_negzero",
    "let a=-0; return (1/0)+','+(-1/0)+','+(0/0)+','+(1/a)+','+Object.is(a,0)+','+Object.is(a,-0)+','+Object.is(Math.round(-0.5),-0)+','+String(a);",
    "Infinity,-Infinity,NaN,-Infinity,false,true,true,0", 10000);
check_str("symbol_description_and_splice",
    "let s=Symbol('desc'); let e=Symbol(); let a=[1,2,3]; let r1=a.splice(1,1); let b=[1,2,3,4]; let r2=b.splice(1,2,9); let c=[1,2,3]; let r0=c.splice(); return s.description+':'+s.toString()+':'+(e.description===undefined)+'|'+r1.join(',')+':'+a.join(',')+':'+r2.join(',')+':'+b.join(',')+':'+r0.length+':'+c.join(',');",
    "desc:Symbol(desc):true|2:1,3:2,3:1,9,4:0:1,2,3", 10000);

check_str("symbol_coercion_errors",
    "let r=String(Symbol('a'))+':'; let names=[]; try{ ''+Symbol('a'); }catch(e){ names.push(e.name); } try{ Number(Symbol()); }catch(e){ names.push(e.name); } try{ +Symbol(); }catch(e){ names.push(e.name); } try{ `${Symbol()}`; }catch(e){ names.push(e.name); } return r+names.join(',');",
    "Symbol(a):TypeError,TypeError,TypeError,TypeError", 10000);
check_str("object_freeze_seal_extensible",
    "let o={a:1}; Object.preventExtensions(o); o.b=2; let e1=Object.isExtensible(o)+':'+Object.isExtensible({})+':'+o.b; let f={a:1}; Object.freeze(f); f.a=9; delete f.a; let e2=f.a+':'+Object.isFrozen(f)+':'+Object.isSealed(f)+':'+Object.isExtensible(f); let s={a:1}; Object.seal(s); s.a=5; s.b=2; delete s.a; let e3=s.a+':'+s.b+':'+Object.isSealed(s)+':'+Object.isFrozen(s); return e1+'|'+e2+'|'+e3;",
    "false:true:undefined|1:true:true:false|5:undefined:true:false", 10000);
check_str("own_props_arrays_strings",
    "return Object.prototype.hasOwnProperty.call([1,2],'0')+','+Object.prototype.hasOwnProperty.call('ab','1')+','+Object.prototype.hasOwnProperty.call('ab','length')+','+Object.prototype.hasOwnProperty.call('ab','2')+'|'+Object.getOwnPropertyNames([1,2]).join(',')+'|'+Object.getOwnPropertyNames('ab').join(',');",
    "true,true,true,false|0,1,length|0,1,length", 10000);

check_str("array_generic_methods",
    "let a={0:'a',1:'b',length:2}; let s=Array.prototype.slice.call(a).join(',')+'|'+Array.prototype.join.call(a,'-')+'|'+Array.prototype.indexOf.call(a,'b'); let o={0:1,length:1}; let n=Array.prototype.push.call(o,2,3); let r={0:3,1:1,2:2,length:3}; Array.prototype.reverse.call(r); let m=Array.prototype.map.call('xy',c=>c.toUpperCase()).join(''); return s+'|'+n+':'+o[1]+','+o[2]+':'+o.length+'|'+r[0]+','+r[2]+'|'+m;",
    "a,b|a-b|1|3:2,3:3|2,3|XY", 10000);
check_num("sort_nan_comparator_stable",
    "let a=[3,1,2]; a.sort((x,y)=>NaN); let b=[{k:1,v:'a'},{k:0,v:'b'},{k:1,v:'c'},{k:0,v:'d'}]; b.sort((x,y)=>x.k-y.k); return (a.join(',')==='3,1,2' && b.map(x=>x.v).join('')==='bdac')?1:0;",
    1, 10000);

check_str("function_name_length_prototype",
    "function f(a,b){} function g(a,b=1,c){} function h(a,...r){} function p({a=1},[b]){} let o={m(x,y){}}; return f.name+':'+f.length+':'+g.length+':'+h.length+':'+p.length+':'+o.m.name+':'+o.m.length+':'+(f.prototype.constructor===f)+':'+(new f() instanceof f);",
    "f:2:1:1:2:m:2:true:true", 10000);

check_str("to_primitive_and_date",
    "let o={valueOf(){return 5;},toString(){return 'x';}}; let h={[Symbol.toPrimitive](hint){return hint;}}; let d=new Date(0); return String(o)+'|'+Number(o)+'|'+(o+1)+'|'+(`${o}`)+'|'+(`${h}`)+'|'+d.getTime()+'|'+(+d)+'|'+d.toString().slice(0,15);",
    "x|5|6|x|string|0|0|Thu Jan 01 1970", 100000);
check_str("property_key_coercion",
    "let k={toString(){return 'a';}}; let o={}; o[k]=1; let pre=o.a+':'+o[k]; let inres=('a' in o)+','+(k in o); let d=delete o[k]; let o2={x:7}; let k2={toString(){return 'x';}}; return pre+':'+inres+':'+d+':'+o.a+':'+o2[k2];",
    "1:1:true,true:true:undefined:7", 100000);
check_str("class_binding_tdz",
    "let r; try { r=C; } catch(e){ r=e.name; } class C{} C=5; return r+':'+C;",
    "ReferenceError:5", 100000);
check_num("class_static_proto",
    "class A { static x=1; } class B extends A {} return B.x===1 && Object.getPrototypeOf(B)===A ? 1 : 0;",
    1, 10000);

check_str("non_constructible_new",
    "let r=[]; let a=()=>{}; try{ new a(); r.push('bad'); }catch(e){ r.push(e.name); } let o={m(){}}; try{ new o.m(); r.push('bad'); }catch(e){ r.push(e.name); } function* g(){} try{ new g(); r.push('bad'); }catch(e){ r.push(e.name); } function F(){} r.push(new F() instanceof F); class C{} r.push(new C() instanceof C); return r.join('|');",
    "TypeError|TypeError|TypeError|true|true", 10000);

check_str("tostringtag_and_computed_accessors",
    "let o={[Symbol.toStringTag]:'Custom'}; class C { get [Symbol.toStringTag](){ return 'Cee'; } get ['x'](){return 5;} ['m'](){return 1;} } let c=new C(); let obj={get ['x'](){return this.v || 7;}, set ['x'](v){this.v=v;}}; obj.x=9; let d1=Object.getOwnPropertyDescriptor(C.prototype,'m'); let d2=Object.getOwnPropertyDescriptor({['n'](){return 2;}},'n'); return Object.prototype.toString.call(o)+'|'+Object.prototype.toString.call(c)+'|'+c.x+'+'+c.m()+'|'+obj.x+'|'+d1.enumerable+','+d1.writable+','+d2.enumerable+','+d2.writable;",
    "[object Custom]|[object Cee]|5+1|9|false,true,true,true", 100000);
check_str("array_string_length_descriptors",
    "let d1=Object.getOwnPropertyDescriptor([1,2],'length'); let d2=Object.getOwnPropertyDescriptor('ab','1'); let d3=Object.getOwnPropertyDescriptor('ab','length'); return d1.value+','+d1.writable+','+d1.enumerable+','+d1.configurable+'|'+d2.value+','+d2.writable+','+d2.enumerable+'|'+d3.value+','+d3.enumerable;",
    "2,true,false,false|b,false,true|2,false", 10000);

check_str("typedarray_iterable_and_strict_regex",
    "let a=new Uint8Array(new Int32Array([1,2,300])); let b=new Uint8Array(new Set([3,4])); let c=new Float64Array((function*(){yield 5; yield 6;})()); let r1=[]; let r2=[]; try{ 'aaa'.replaceAll(/a/,'x'); r1.push('bad'); }catch(e){ r1.push(e.name); } try{ 'abc'.matchAll(/b/); r2.push('bad'); }catch(e){ r2.push(e.name); } return a.join(',')+'|'+b.join(',')+'|'+c.join(',')+'|'+r1.join('')+'|'+r2.join('')+'|'+Object.hasOwn('ab','length')+','+Object.hasOwn([1],'length');",
    "1,2,44|3,4|5,6|TypeError|TypeError|true,true", 100000);

check_str("url_accessors_and_searchparams_sync",
    "let u=new URL('https://example.com/a/b?x=1#h'); u.pathname='/z'; u.search='?q=2'; u.hash='#f'; let h1=u.href; u.searchParams.append('y','3'); let h2=u.href; let g=u.searchParams.get('q'); u.searchParams.sort(); let h3=u.href; u.href='https://other.org/p?k=v'; let r=u.host+':'+u.pathname+':'+u.searchParams.get('k'); let b=new URL('https://a.com/dir/page'); let rel=new URL('/x',b); return h1+'|'+h2+'|'+g+'|'+h3+'|'+r+'|'+rel.href;",
    "https://example.com/z?q=2#f|https://example.com/z?q=2&y=3#f|2|https://example.com/z?q=2&y=3#f|other.org:/p:v|https://a.com/x", 100000);

check_str("strict_this_and_arguments_object",
    "function sloppy(){ return this===globalThis; } function strict(){ 'use strict'; return this===undefined; } function boxed(){ return typeof this+':'+this.valueOf()+':'+(this instanceof Number); } function strictCall(){ 'use strict'; return typeof this+':'+this; } let argsO=(function(){ return Array.isArray(arguments)+':'+Object.prototype.toString.call(arguments)+':'+arguments.callee.name+':'+arguments.length+':'+Array.from(arguments).join(','); })(1,2); class C { m(){ let f=()=>this; return f()===this; } } return sloppy()+','+strict()+','+boxed.call(5)+','+strictCall.call(5)+','+argsO+','+new C().m();",
    "true,true,object:5:true,number:5,false:[object Arguments]::2:1,2,true", 100000);
check_str("primitive_wrappers_and_tostringtag",
    "let n=new Number(5); let st=new String('ab'); let b=new Boolean(false); let o=Object(7); return n.valueOf()+','+typeof n+':'+st.toUpperCase()+':'+b.valueOf()+':'+(o instanceof Number)+':'+Object.prototype.toString.call(o)+':'+Object.prototype.toString.call(st);",
    "5,object:AB:false:true:[object Number]:[object String]", 10000);

check_str("requires_new_and_valueof_types",
    "let r=[]; try{ Map(); r.push('bad'); }catch(e){ r.push(e.name); } try{ new Symbol(); r.push('bad'); }catch(e){ r.push(e.name); } try{ URL('https://x.com'); r.push('bad'); }catch(e){ r.push(e.name); } let n=new Number(5); let st=new String('ab'); return r.join('|')+'|'+typeof n+':'+typeof n.valueOf()+':'+n.valueOf()+'|'+typeof st+':'+st.length+':'+st[1]+'|'+Object.keys(st).join(',');",
    "TypeError|TypeError|TypeError|object:number:5|object:2:b|0,1", 100000);

check_str("strict_assignment_and_tdz_store",
    "let r=[]; function tdz(){ q=1; } try{ tdz(); r.push('bad'); }catch(e){ r.push(e.name); } let q; function sf(){ 'use strict'; undeclaredY=2; } try{ sf(); r.push('bad'); }catch(e){ r.push(e.name); } var ok=0; try{ parseInt=5; ok=1; }catch(e){ ok=0; } return r.join('|')+':'+ok;",
    "ReferenceError|ReferenceError:1", 100000);
check_str("strict_global_assign_directive",
    "\"use strict\"; let r; try{ zzzNotDeclared=1; r='bad'; }catch(e){ r=e.name; } return r;",
    "ReferenceError", 10000);

check_str("array_define_property_and_strict_callee",
    "let a=[]; Object.defineProperty(a,'x',{value:3}); Object.defineProperty(a,'g',{get(){return 7;}}); let k=Object.keys(a).join(','); let d=Object.getOwnPropertyDescriptor(a,'x'); let r; function f(){ 'use strict'; return arguments.callee; } try{ f(); r='bad'; }catch(e){ r=e.name; } function g(){ return arguments.callee===g; } return a.x+'|'+a.g+'|'+k+'|'+d.value+'|'+r+'|'+g();",
    "3|7||3|TypeError|true", 100000);

check_str("array_spread_join_and_proxy_isarray",
    "let o={0:'a',1:'b',length:2,[Symbol.isConcatSpreadable]:true}; let a=[1,2]; a[Symbol.isConcatSpreadable]=false; let p=new Proxy([1,2],{}); return [1].concat(o,3).join(',')+'|'+[0].concat(a).length+':'+[0].concat(a)[1]+'|'+[{toString(){return 'x';}},2].join('-')+'|'+Array.isArray(p)+':'+Object.prototype.toString.call(p)+':'+p[1];",
    "1,a,b,3|3:1|x-2|true:[object Array]:2", 100000);

check_str("builtin_argument_to_primitive_coercion",
    "let o={toString(){return 'b';}}; let p={valueOf(){return -3;}}; let r='abc'.includes(o)+':'+'abc'.indexOf(o)+':'+'x'.concat(o,o)+':'+'x'.padStart(3,{toString(){return '0';}})+':'+'aaa'.replace({toString(){return 'a';}},'b'); let sp='xxabyy'.split({toString(){return 'ab';}}).join('|'); let re='a1b2'.replace(/[0-9]/g,(m)=>Number(m)+1); let cb='aaa'.replaceAll('a',(m,i)=>i); return r+'|'+sp+'|'+re+'|'+cb+'|'+Math.abs(p)+':'+Math.max({valueOf(){return 5;}},2);",
    "true:1:xbb:00x:baa|xx|yy|a2b3|012|3:5", 100000);

check_str("date_error_uri_object_coercion",
    "let d=new Date(2020,0,1,0,0,0); d.setFullYear({valueOf(){return 2021;}}); let utc=Date.UTC({valueOf(){return 2020;}},0,1); let d2=new Date({valueOf(){return 0;}}); let e=new Error({toString(){return 'msg';}}); let e2=Error({toString(){return 'm';}}); return d.getFullYear()+'|'+utc+'|'+d2.getTime()+'|'+e.message+'|'+e2.name+':'+e2.message+'|'+encodeURIComponent({toString(){return 'a b';}})+'|'+isNaN({valueOf(){return 1;}})+':'+isFinite({valueOf(){return 2;}});",
    "2021|1577836800000|0|msg|Error:m|a%20b|false:true", 100000);

check_str("object_accessors_symbols_and_builtin_metadata",
    "let src={get a(){return 5;}}; let t=Object.assign({},src); let u={...src}; let vals=Object.values(src).join(','); let ent=Object.entries(src)[0].join('='); let sy=Symbol('s'); let so={a:1,[sy]:2}; let st=Object.assign({},so); let sp={...so}; let syms=Object.getOwnPropertySymbols(so); let md={}; let d=Object.getOwnPropertyDescriptor(Array.prototype,'map'); let r=typeof md; return t.a+'|'+u.a+'|'+vals+'|'+ent+'|'+st[sy]+'|'+sp[sy]+'|'+syms.length+':'+(syms[0]===sy)+'|'+Array.name+':'+Array.length+':'+Object.keys.name+':'+Object.keys.length+':'+String.prototype.slice.length+':'+d.value.name+':'+d.value.length;",
    "5|5|5|a=5|2|2|1:true|Array:1:keys:1:2:map:1", 100000);

check_str("regexp_lookbehind",
    "let r=/(?<=a)b/.test('ab')+':'+/(?<=a)b/.test('cb')+':'+/(?<!a)b/.test('cb')+':'+/(?<!a)b/.test('ab'); let m=/(?<=(a))b/.exec('ab'); let rep='foobar'.replace(/(?<=foo)bar/,'X'); let z=/(?<=a+)/.exec('baa'); return r+'|'+m[1]+'|'+rep+'|'+z.index;",
    "true:false:true:false|a|fooX|2", 100000);

check_str("numeric_property_key_order",
    "let o={'10':1,'2':2,'1':3,'b':4,'a':5}; let s={...o}; return Object.keys(o).join(',')+'|'+Object.entries(o).map(e=>e[0]+'='+e[1]).join(',')+'|'+Object.keys(s).join(',');",
    "1,2,10,b,a|1=3,2=2,10=1,b=4,a=5|1,2,10,b,a", 100000);

check_str("proxy_meta_traps",
    "let p=new Proxy({}, {getPrototypeOf(t){return Array.prototype;},setPrototypeOf(t,v){return v===Object.prototype;},defineProperty(t,k,d){return true;},getOwnPropertyDescriptor(t,k){return {value:9,writable:true,enumerable:true,configurable:true};},isExtensible(t){return false;},preventExtensions(t){return true;},ownKeys(t){return ['a','b'];}}); let g=Object.getPrototypeOf(p)===Array.prototype; let sp=Object.setPrototypeOf(p,Object.prototype)===p; let dp=Object.defineProperty(p,'x',{value:1})===p; let gd=Object.getOwnPropertyDescriptor(p,'x').value; let ie=Object.isExtensible(p); let pe=Object.preventExtensions(p)===p; let names=Object.getOwnPropertyNames(p).join(','); let rp=Reflect.getPrototypeOf(p)===Array.prototype; let rpe=Reflect.preventExtensions({}); return [g,sp,dp,gd,ie,pe,names,rp,rpe].join('|');",
    "true|true|true|9|false|true|a,b|true|true", 100000);

check_str("strict_class_method_strict",
    "function sloppy(a,a){ return a; } let r=sloppy(1,2); class C { m(){ undeclaredClassVar=1; } } let s2; try{ new C().m(); s2='bad'; }catch(e){ s2=e.name; } return r+':'+s2;",
    "2:ReferenceError", 100000);
check_syntax_error("early_error_strict_dup_params", "function f(a,a){ 'use strict'; }");
check_syntax_error("early_error_arrow_dup_params", "let f=(a,a)=>a;");
check_syntax_error("early_error_class_dup_params", "class C { m(a,a){ return a; } }");
check_syntax_error("early_error_strict_default_dup", "function f(a=1,a){ 'use strict'; }");

check_syntax_error("early_error_strict_delete_ident", "'use strict'; let a=1; delete a;");
check_syntax_error("early_error_strict_delete_param", "function f(a){ 'use strict'; return delete a; }");

check_str("get_own_property_names_order_and_filtering",
    "let s=Symbol('s'); let o={'2':1,'1':2,a:3,[s]:4}; let names=Object.getOwnPropertyNames(o).join(','); let syms=Object.getOwnPropertySymbols(o).length; let a=[]; Object.defineProperty(a,'x',{value:1,enumerable:true}); let an=Object.getOwnPropertyNames(a).join(','); let sn=Object.getOwnPropertyNames(new String('ab')).join(','); let rk=Reflect.ownKeys(o); let rks=rk.length+':'+rk[0]+','+rk[1]+','+rk[2]+','+typeof rk[3]; return names+'|'+syms+'|'+an+'|'+sn+'|'+rks;",
    "1,2,a|1|length,x|0,1,length|4:1,2,a,symbol", 100000);

check_str("string_replace_dollar_patterns",
    "let q=String.fromCharCode(36,39); let r1='abc'.replace('b', '[$&][$`]['+q+']'); let r2='a-b-c'.replaceAll('-','[$&]'); let r3='ab'.replace('', '[$`][$&]['+q+']'); return r1+'|'+r2+'|'+r3;",
    "a[b][a][c]c|a[-]b[-]c|[][][ab]ab", 100000);

check_str("reflect_receiver_newtarget_apply",
    "let o={get x(){return this.v;}}; let r={v:7}; let g=Reflect.get(o,'x',r); let proto={set x(v){this.v=v*2;}}; let t={}; let sobj=Reflect.set(proto,'x',5,t); function F(x){this.x=x;} function N(){} N.prototype={tag:'n'}; let inst=Reflect.construct(F,[3],N); let f=(a,b)=>a+b; let al={0:2,1:3,length:2}; let ap=Reflect.apply(f,null,al); let plain={a:1}; let rs=Reflect.set(plain,'a',9); return g+'|'+sobj+':'+t.v+'|'+inst.x+':'+inst.tag+':'+(inst instanceof N)+'|'+ap+'|'+rs+':'+plain.a;",
    "7|true:10|3:n:true|5|true:9", 100000);

check_str("bigint_large_shifts",
    "return (1n<<100n).toString()+'|'+((-1n)>>100n)+':'+((-5n)>>1n)+':'+((-4n)>>1n)+'|'+(1n<<-1n)+':'+(2n>>-1n)+':'+(-3n>>1n)+'|'+((1n<<1000n)>>999n);",
    "1267650600228229401496703205376|-1:-3:-2|0:4:-2|2", 100000);

check_str("math_hyperbolic_and_string_wellformed",
    "let m=[Math.fround(1.5),Math.fround(0.1),Math.log1p(0),Math.expm1(0),Math.sinh(0),Math.cosh(0),Math.tanh(0),Math.asinh(0),Math.acosh(1),Math.atanh(0)].join(','); let h=Math.asinh(-1).toFixed(4)+','+Math.acosh(2).toFixed(4)+','+Math.atanh(0.5).toFixed(4)+','+Math.sinh(1).toFixed(4)+','+Math.cosh(1).toFixed(4)+','+Math.tanh(1).toFixed(4); let bad=String.fromCharCode(0xD800); let pair=String.fromCharCode(0xD83D,0xDE00); return m+'|'+h+'|'+'abc'.isWellFormed()+':'+pair.isWellFormed()+':'+bad.isWellFormed()+':'+bad.toWellFormed().charCodeAt(0).toString(16)+':'+pair.toWellFormed().length;",
    "1.5,0.10000000149011612,0,0,0,1,0,0,0,0|-0.8814,1.3170,0.5493,1.1752,1.5431,0.7616|true:true:false:fffd:2", 100000);

check_str("bigint_large_bitwise",
    "let small=[5n&3n,5n|2n,5n^3n,~5n,~(-1n),~0n].join(','); let neg=[-5n&3n,-5n|3n,-5n^3n,-5n&-3n,-5n|-3n,-5n^-3n].join(','); let a=1n<<100n; let b=a|1n; let big=[b&a,b^1n,b|a].join(','); let x=(1n<<200n)-1n; return small+'|'+neg+'|'+big+'|'+(x&0xffn)+':'+((x^0xffn)&0xffn);",
    "1,7,6,-6,0,-1|3,-5,-8,-7,-1,6|1267650600228229401496703205376,1267650600228229401496703205376,1267650600228229401496703205377|255:0", 100000);

check_str("yield_star_arbitrary_iterables",
    "function* h(){ yield 1; yield 2; return 9; } function* g(){ let r=yield* h(); yield r; } let seq=[...g()].join(','); let iterable={ [Symbol.iterator](){ let i=0; return { next(){ return i<3 ? {value:i++,done:false} : {value:'end',done:true}; } }; } }; function* g2(){ return yield* iterable; } let it=g2(); let out=[]; for(let k=0;k<5;k++){ let r=it.next(); out.push(r.value+':'+r.done); } return seq+'|'+out.join(',');",
    "1,2,9|0:false,1:false,2:false,end:true,undefined:true", 100000);
check_str("yield_star_forward_next_value",
    "let log=[]; let it={i:0,next(v){log.push(String(v)); if(this.i++===0)return {value:10,done:false}; return {value:v===undefined?'u':v,done:true};},[Symbol.iterator](){return this;}}; function* g(){let r=yield* it; return 'R'+r;} let gi=g(); let a=gi.next('ignored'); let b=gi.next(42); return [a.value,a.done,b.value,b.done,log.join(',')].join('|');",
    "10|false|R42|true|undefined,42", 10000);
check_str("yield_star_forward_generator_value",
    "function* g2(){ let x=yield 1; return x+10; } function* h(){ let r=yield* g2(); yield 'after:'+r; } let hi=h(); let r1=hi.next(); let r2=hi.next(5); let r3=hi.next(); return [r1.value,r1.done,r2.value,r2.done,r3.value,r3.done].join('|');",
    "1|false|after:15|false||true", 10000);

check_str("json_parse_negative_zero",
    "let n=JSON.parse('-0'); let n2=JSON.parse('-0.0e3'); let n3=JSON.parse('0'); return Object.is(n,-0)+':'+(1/n)+'|'+Object.is(n2,-0)+':'+(1/n2)+'|'+Object.is(n3,-0);",
    "true:-Infinity|true:-Infinity|false", 10000);

// --- Strict-mode static checks ---
check_syntax_error("strict_legacy_octal_int", "'use strict'; return 077;");
check_syntax_error("strict_legacy_octal_08", "'use strict'; return 08;");
check_syntax_error("strict_legacy_octal_float", "'use strict'; return 08.5;");
check_syntax_error("strict_octal_escape_1", "'use strict'; return '\\1';");
check_syntax_error("strict_octal_escape_07", "'use strict'; return '\\07';");
check_syntax_error("strict_octal_escape_8", "'use strict'; return '\\8';");
check_syntax_error("strict_octal_escape_00", "'use strict'; return '\\00';");
check_syntax_error("strict_multi_directive",
    "'use asm'; 'use strict'; return delete zz;");
check_syntax_error("strict_dup_params_multi_directive",
    "function f(a,a){ 'use asm'; 'use strict'; }");
check_syntax_error("strict_with_top", "'use strict'; with({}){}");
check_syntax_error("strict_with_nested_fn",
    "'use strict'; function f(){ with({}){} }");
check_syntax_error("strict_with_class_method", "class C { m(){ with({}){} } }");
check_syntax_error("strict_class_field_delete", "class C { x = (delete a); }");
check_syntax_error("strict_class_field_octal", "class C { x = 077; }");
check_syntax_error("class_field_arguments_ref", "class C { x = arguments; }");
check_syntax_error("class_field_arrow_arguments_ref", "class C { x = () => arguments; }");
check_syntax_error("class_static_block_arguments_ref", "class C { static { arguments; } }");
check_syntax_error("class_field_typeof_arguments", "class C { x = typeof arguments; }");
check_syntax_error("class_field_arguments_assign", "class C { x = arguments = 1; }");
check_syntax_error("class_field_arguments_update", "class C { x = arguments++; }");
check_num("class_field_nested_function_arguments",
    "class C { x = function(){ return arguments.length; }; } return new C().x(1,2);",
    2, 10000);
check_num("class_static_block_nested_function_arguments",
    "class C { static { this.g = function(){ return arguments.length; }; } } return C.g(1,2,3);",
    3, 10000);
check_syntax_error("template_octal_escape_1", "return `\\1`;");
check_syntax_error("template_octal_escape_08", "return `\\08`;");
check_syntax_error("template_octal_escape_8", "return `\\8`;");
check_syntax_error("template_invalid_hex", "return `\\x4`;");
check_syntax_error("template_invalid_unicode", "return `\\u12`;");
check_str("template_escape_valid",
    "return `\\x41\\u0041\\u{42}`+':'+`\\0`.length;",
    "AAB:1", 10000);
check_str("tagged_template_invalid_cooked_undefined",
    "function tag(s){ return (s[0]===undefined)+'|'+s.raw[0]+'|'+(s[1]===undefined)+'|'+s.raw[1]; } return tag`a\\1b${2}c\\8d`;",
    "true|a\\1b|true|c\\8d", 10000);
check_str("tagged_template_valid_cooked_and_raw",
    "function tag(s){ return s[0]+'|'+s.raw[0]; } return tag`\\x41\\u0042`;",
    "AB|\\x41\\u0042", 10000);
check_syntax_error("strict_delete_paren_identifier", "'use strict'; delete (x);");
check_syntax_error("strict_delete_double_paren_identifier", "'use strict'; delete ((x));");
check_str("delete_general_member_chains",
    "let o={a:{b:{x:1}},y:2}; let k='y'; let r1=delete o.a.b.x; let i1=('x' in o.a.b); let r2=delete o[k]; let i2=('y' in o); let r3=delete (o).a; let i3=('a' in o); return [r1,i1,r2,i2,r3,i3].join('|');",
    "true|false|true|false|true|false", 10000);
check_str("delete_parenthesized_and_nonrefs",
    "let o={x:1}; let r1=delete (o.x); let i1=('x' in o); let n=0; function f(){ n++; return {y:2}; } let r2=delete f().y; let r3=delete (1); let r4=delete 1; let r5=delete (1,2); let r6=typeof delete o.x; return [r1,i1,r2,n,r3,r4,r5,r6].join('|');",
    "true|false|true|1|true|true|true|boolean", 10000);
check_str("delete_identifier_sloppy_and_primitives",
    "let a=1; let r1=delete a; let r2=delete (a); let r3=delete ((a)); let r4=delete Math; let r5=delete 'abc'.length; let r6=delete (1).toString; let arr=[1,2]; arr.x=1; let r7=delete arr.x; let r8=delete arr['x']; let r9=('x' in arr); return [r1,r2,r3,r4,r5,r6,r7,r8,r9].join('|');",
    "false|false|false|false|true|true|true|true|false", 10000);
check_str("delete_optional_chain",
    "let o={x:1}; let a=delete o?.x; let ax=o.x===undefined; let b=delete o?.x; let n=null; let c=delete n?.x; let p={a:{b:3}}; let d=delete p?.a.b; let pb=p.a.b===undefined; let q={ get t(){ return null; } }; let e=delete q.t?.x; let q2obj={x:4}; let q2={ get t(){ return q2obj; } }; let f=delete q2.t?.x; let q2x=q2obj.x===undefined; let klog=''; let k={toString(){klog+='K'; return 'x';}}; let m=null; let g=delete m?.[k]; let m2={x:7}; let h=delete m2?.[k]; let o2={x:1}; let j=delete (o2?.x); let o2x=o2.x===undefined; let ic=delete n?.(); return [a,ax,b,c,d,pb,e,f,q2x,g,klog,h,m2.x===undefined,j,o2x,ic].join('|');",
    "true|true|true|true|true|true|true|true|true|true|K|true|true|true|true|true", 15000);
check_str("delete_call_rooted_receiver",
    "let log=[]; let o={x:1,y:2,z:3}; let f=function(){log.push('F'); return o;}; let k={toString(){log.push('K'); return 'y';}}; let r1=delete f().x; let i1=('x' in o); let r2=delete f()[k]; let i2=('y' in o); let r3=delete (f()).z; let i3=('z' in o); return [r1,i1,r2,i2,r3,i3,log.join('')].join('|');",
    "true|false|true|false|true|false|FFKF", 15000);
check_str("delete_call_optional_shortcircuit",
    "let o={x:1}; let f=function(){return o;}; let n=null; let klog=''; let k={toString(){klog+='K'; return 'x';}}; let a=delete f()?.[k]; let ax=('x' in o); let b=delete n?.[k]; let c=delete n?.x; let d=delete f()?.missing; return [a,ax,b,c,d,klog].join('|');",
    "true|false|true|true|true|K", 15000);
check_str("delete_call_strict_nonconfigurable",
    "let o={}; Object.defineProperty(o,'x',{value:1,configurable:false}); function f(){return o;} function sd(){'use strict'; return delete f().x;} let r1; try { r1=sd(); } catch(e){ r1=e.name; } let r2=delete f().x; let inx=('x' in o); return [r1,r2,inx].join('|');",
    "TypeError|false|true", 15000);
check_str("function_name_length_descriptors",
    "let dn=Object.getOwnPropertyDescriptor(Function.prototype,'name'); let dl=Object.getOwnPropertyDescriptor(Function.prototype,'length'); function f(a,b){} let d=Object.getOwnPropertyDescriptor(f,'name'); let l=Object.getOwnPropertyDescriptor(f,'length'); Object.defineProperty(f,'name',{value:'g'}); let n1=f.name; let r1=delete f.name; let n2=f.name; let r2=delete f.length; let m=Array.prototype.map; let md=Object.getOwnPropertyDescriptor(m,'name'); let r3=delete m.name; let mn=m.name; let ml=m.length; Object.defineProperty(m,'name',{value:'map',writable:false,enumerable:false,configurable:true}); return [dn.value,dn.writable,dn.configurable,dl.value,dl.writable,dl.configurable,d.value,d.writable,d.configurable,l.value,l.writable,l.configurable,n1,r1,n2,r2,r3,mn,ml,md.value].join('|');",
    "|false|true|0|false|true|f|false|true|2|false|true|g|true||true|true||1|map", 20000);
check_str("function_reflection_names",
    "function f(){} f.z=1; let names=Object.getOwnPropertyNames(f).sort().join(','); let keys=Object.keys(f).join(','); return names+'|'+keys+'|'+(typeof Object.getOwnPropertyDescriptor(f,'name'));",
    "length,name,prototype,z||object", 10000);
check_str("array_length_define_writable",
    "let a=[1,2,3]; Object.defineProperty(a,'length',{value:2,writable:false}); let d=Object.getOwnPropertyDescriptor(a,'length'); let pushErr=''; try{ a.push(4); }catch(e){ pushErr=e.name; } a.length=5; return [a.join(','),d.value,d.writable,d.enumerable,d.configurable,pushErr,a.length].join('|');",
    "1,2|2|false|false|false|TypeError|2", 10000);
check_str("array_length_truncation_guards",
    "let a=[1,2,3]; Object.defineProperty(a,'2',{configurable:false}); let err=''; try{ Object.defineProperty(a,'length',{value:1}); }catch(e){ err=e.name; } let bad=[]; for(let v of [1.5,-1,'x']){ try{ Object.defineProperty(a,'length',{value:v}); bad.push('ok'); }catch(e){ bad.push(e.name); } } let b=[]; Object.defineProperty(b,'2',{value:5}); return [a.length,a.join(','),err,bad.join(','),b.length,b[2],(2 in b)].join('|');",
    "3|1,2,3|TypeError|RangeError,RangeError,RangeError|3|5|true", 15000);
check_str("array_element_attrs_descriptors",
    "let a=[1,2,3]; Object.defineProperty(a,'1',{value:20,writable:false,enumerable:false}); let d=Object.getOwnPropertyDescriptor(a,'1'); a[1]=99; let keys=Object.keys(a).join(','); let names=Object.getOwnPropertyNames(a).join(','); return [d.value,d.writable,d.enumerable,d.configurable,a[1],keys,names].join('|');",
    "20|false|false|true|20|0,2|0,1,2,length", 15000);
check_str("array_delete_nonconfigurable",
    "let a=[1,2,3]; Object.defineProperty(a,'1',{configurable:false}); let r1=delete a[1]; let r2; function sd(){'use strict'; return delete a[1];} try { r2=sd(); } catch(e){ r2=e.name; } let b=[1,2]; let r3=delete b[5]; let l=b.length; let has5=5 in b; return [r1,r2,r3,l,has5].join('|');",
    "false|TypeError|true|2|false", 15000);
check_str("object_define_property_merge",
    "let o={}; Object.defineProperty(o,'x',{value:1,writable:true,enumerable:true,configurable:true}); Object.defineProperty(o,'x',{value:2}); let d=Object.getOwnPropertyDescriptor(o,'x'); Object.defineProperty(o,'y',{value:3,writable:true,enumerable:true,configurable:false}); Object.defineProperty(o,'y',{value:4}); let d2=Object.getOwnPropertyDescriptor(o,'y'); let e1=''; try{Object.defineProperty(o,'y',{writable:false}); e1='ok';}catch(e){e1=e.name;} return [d.value,d.writable,d.enumerable,d.configurable,d2.value,d2.writable,e1].join('|');",
    "2|true|true|true|4|true|ok", 15000);
check_syntax_error("strict_eval_binding", "'use strict'; var eval=1;");
check_syntax_error("strict_arguments_binding", "'use strict'; let arguments=1;");
check_syntax_error("strict_eval_assign", "'use strict'; eval = 1;");
check_syntax_error("strict_arguments_assign", "'use strict'; arguments = 2;");
check_syntax_error("strict_eval_update", "'use strict'; eval++;");
check_syntax_error("strict_arguments_update", "'use strict'; arguments--;");
check_syntax_error("strict_eval_destructuring", "'use strict'; [eval] = [1];");
check_syntax_error("strict_param_eval_assign",
    "function f(eval){ 'use strict'; eval = 2; }");
check_syntax_error("strict_let_binding", "'use strict'; var let=1;");
check_syntax_error("strict_reserved_binding", "'use strict'; var implements=1;");
check_syntax_error("strict_non_simple_param_fn",
    "function f(a=1){ 'use strict'; }");
check_syntax_error("strict_non_simple_param_arrow",
    "(a=1)=>{ 'use strict'; }");
check_syntax_error("strict_leading_zero_bigint", "return 01n;");
check_syntax_error("strict_class_name_eval", "class eval {}");
check_str("strict_leading_semicolon_not_directive",
    "; 'use strict'; return String(delete zz);", "false", 10000);
check_str("strict_newline_continuation_not_directive",
    "function f(){ 'use strict'\n+ 1; return String(delete zz); } return f();",
    "false", 10000);
check_str("strict_class_field_nested_fn",
    "class C { x = (function(){ return this===undefined; })(); } return new C().x ? 'true':'false';",
    "true", 10000);
check_str("strict_class_heritage_assign",
    "let r; try { class C extends (y=3) {} r='bad'; } catch(e){ r=e.name; } return r;",
    "ReferenceError", 10000);
check_str("strict_escaped_use_strict_not_directive",
    "function f(){ 'use\\x20strict'; return String(delete zz); } return f();",
    "false", 10000);

// --- Sloppy-mode mapped arguments ---
check_str("mapped_arguments_initial_reads",
    "function f(a,b){return [a,b,arguments[0],arguments[1],arguments.length].join(',')} return f(1,2);",
    "1,2,1,2,2", 10000);
check_str("mapped_arguments_bidirectional",
    "function f(a){arguments[0]+=2;a*=2;return [a,arguments[0]].join(',')} return f(1);",
    "6,6", 10000);
check_str("mapped_arguments_closures",
    "function f(a){let g=()=>{a=7};g();let x=arguments[0];function h(){return a}arguments[0]=9;return [x,h(),arguments[0]].join(',')} return f(1);",
    "7,9,9", 10000);
check_str("mapped_arguments_escaped_closure",
    "function f(a){let g=v=>{a=v};let h=()=>a;return {ar:arguments,g:g,h:h}} let o=f(1);o.g(7);let x=o.ar[0];o.ar[0]=9;return [x,o.h(),o.ar[0]].join(',');",
    "7,9,9", 10000);
check_str("mapped_arguments_array_methods",
    "function f(a){a=5;return Array.from(arguments).join(',')+';'+arguments.join(',')} return f(1);",
    "5;5", 10000);
check_str("mapped_arguments_delete",
    "function f(a){let d=delete arguments[0];let v=arguments[0];a=9;let w=arguments[0];arguments[0]=7;return [d,v===undefined,w===undefined,a,arguments[0]].join(',')} return f(1);",
    "true,true,true,9,7", 10000);
check_str("mapped_arguments_duplicate_last_wins",
    "function f(a,a){return [a,arguments[0],arguments[1]].join(',')} return f(1,2);",
    "2,1,2", 10000);
check_str("mapped_arguments_duplicate_alias",
    "function f(a,a){a=9;let x=arguments[0];let y=arguments[1];arguments[0]=7;let z=a;arguments[1]=8;return [x,y,z,a,arguments[0],arguments[1]].join(',')} return f(1,2);",
    "1,9,9,8,7,8", 10000);
check_str("mapped_arguments_duplicate_missing",
    "function f(a,a){a=9;arguments[0]=7;arguments[1]=8;return [a,arguments[0],arguments[1]].join(',')} return f(1);",
    "9,7,8", 10000);
check_str("mapped_arguments_generator",
    "function* g(a){yield 1;a=2;yield arguments[0]} let it=g(1);return it.next().value+','+it.next().value;",
    "1,2", 10000);
check_str("mapped_arguments_strict_unmapped",
    "function f(a){'use strict';arguments[0]=5;a=6;let c;try{arguments.callee}catch(e){c=e.name}return [a,arguments[0],c].join(',')} return f(1);",
    "6,5,TypeError", 10000);
check_str("mapped_arguments_default_unmapped",
    "function f(a=1){a=5;arguments[0]=7;return [a,arguments[0]].join(',')} return f(2);",
    "5,7", 10000);
check_str("mapped_arguments_rest_unmapped",
    "function f(...a){a[0]=5;arguments[0]=7;return [arguments[0],a[0]].join(',')} return f(1);",
    "7,5", 10000);
check_str("mapped_arguments_destructuring_unmapped",
    "function f({x}){x=5;return [x,arguments[0].x].join(',')} return f({x:1});",
    "5,1", 10000);
check_num("mapped_arguments_class_method_unmapped",
    "class C{m(a){arguments[0]=5;return a}} return new C().m(1);", 1, 10000);
check_str("mapped_arguments_markers_and_expando",
    "function f(a){arguments.x=1;arguments[0]=5;return [arguments.callee===f,Array.isArray(arguments),Object.prototype.toString.call(arguments),arguments.x,a,Object.keys(arguments).join(';')].join('|')} return f(1);",
    "true|false|[object Arguments]|1|5|0;x", 10000);
check_str("mapped_arguments_param_named_arguments_excluded",
    "function f(arguments){arguments=9;return typeof arguments+','+arguments} return f(7);",
    "number,9", 10000);
check_str("getter_throw_propagates",
    "let o={}; Object.defineProperty(o,'x',{get:function(){throw new ReferenceError('boom')}}); try { o.x; return 'bad'; } catch(e) { return e.name+':'+e.message; }",
    "ReferenceError:boom", 10000);
check_str("getter_tdz_reference_error",
    "function f(){ let o={}; Object.defineProperty(o,'x',{get:function(){return y;}}); try { return o.x; } catch(e) { return e.name; } let y=7; } return f();",
    "ReferenceError", 10000);
check_str("url_normalization_absolute",
    "let u=new URL('HTTP://EXAMPLE.COM:80/a/./b/../c?x=1 2#h h'); return [u.href,u.protocol,u.host,u.port,u.pathname,u.search,u.hash,u.origin].join('|');",
    "http://example.com/a/c?x=1%202#h%20h|http:|example.com||/a/c|?x=1%202|#h%20h|http://example.com", 15000);
check_str("url_relative_resolution",
    "let b=new URL('http://example.com/a/c'); let out=[]; for (let s of ['../b','/d','?q=2','#f','//other.com:8080/x','','.']) { out.push(new URL(s,b).href); } return out.join('|');",
    "http://example.com/b|http://example.com/d|http://example.com/a/c?q=2|http://example.com/a/c#f|http://other.com:8080/x|http://example.com/a/c|http://example.com/a/", 15000);
check_str("url_invalid_and_ports",
    "let out=[]; for (let s of ['not a url','http://','http://exa mple.com','http://x:99999/','http://x:080/','https://x:080/']) { try { out.push(new URL(s).href); } catch(e) { out.push(e.name); } } return out.join('|');",
    "TypeError|TypeError|TypeError|TypeError|http://x/|https://x:80/", 15000);
check_str("url_opaque_and_file",
    "let u=new URL('mailto:foo@bar?x=1'); let f=new URL('file:///tmp/a/../b'); return [u.href,u.protocol,u.host,u.pathname,u.search,u.origin,f.href,f.host,f.pathname,f.origin].join('|');",
    "mailto:foo@bar?x=1|mailto:||foo@bar|?x=1|null|file:///tmp/b||/tmp/b|null", 15000);
check_str("url_setter_normalization",
    "let u=new URL('https://example.com/a/b?x=1#h'); u.pathname='/z/./q/../w'; u.search='?a=1 2'; u.hash='#h h'; u.username='a b'; u.port='443'; let h1=u.href; u.host='EXAMPLE.COM:8443'; let h2=u.href; u.href='https://other.org/p?k=v'; return h1+'|'+h2+'|'+u.href+'|'+u.searchParams.get('k');",
    "https://a%20b@example.com/z/w?a=1%202#h%20h|https://a%20b@example.com:8443/z/w?a=1%202#h%20h|https://other.org/p?k=v|v", 15000);
check_str("url_setter_invalid_href_ignored",
    "let u=new URL('https://example.com/a'); let out=[]; try { u.href='http://'; out.push('no'); } catch(e) { out.push(e.name); } try { u.href='/rel'; out.push('no'); } catch(e) { out.push(e.name); } out.push(u.href); return out.join('|');",
    "TypeError|TypeError|https://example.com/a", 15000);
check_str("url_idna_unicode_hosts",
    "let a=new URL('https://münchen.de/path'); let b=new URL('http://bücher.de/'); let c=new URL('https://faß.ExAmPlE/'); let d=new URL('http://BÜCHER.DE./'); let e=new URL('http://b%C3%BCcher.de/'); return [a.href,b.host,c.host,d.host,e.host].join('|');",
    "https://xn--mnchen-3ya.de/path|xn--bcher-kva.de|xn--fa-hia.example|xn--bcher-kva.de.|xn--bcher-kva.de", 20000);
check_str("url_idna_mapping_and_nonspecial",
    "let a=new URL('http://Ｇｏ.com/').host; let b=new URL('http://www.foo。bar.com/').host; let z=String.fromCharCode(0x200B,0x2060,0xFEFF); let c=new URL('http://GOO'+z+'goo.com/').host; let d=new URL('sc://faß.ExAmPlE/').href; let e=new URL('non-special://H%4fSt/path').host; let f=new URL('file://0x7f.1/x').host; let g=new URL('file://a'+String.fromCharCode(0xAD)+'b/p').host; return [a,b,c,d,e,f,g].join('|');",
    "go.com|www.foo.bar.com|googoo.com|sc://fa%C3%9F.ExAmPlE/|H%4fSt|127.0.0.1|ab", 25000);
check_str("url_idna_rejections",
    "let vals=['http://GOO'+String.fromCharCode(0xA0)+'goo.com/','http://'+String.fromCharCode(0xFDD0)+'zyx.com/','https://'+String.fromCharCode(0xFFFD)+'/','http://%25/','http://ho%25st/','http://%zz%66%a.com/','ftp://example.com%80/','http://'+String.fromCharCode(0xFF05,0xFF14,0xFF11)+'.com/','http://example.com'+String.fromCharCode(0xFF0F)+'foo/','file://'+String.fromCharCode(0xAD)+'/p','http://💩.123/','https://'+String.fromCharCode(0xFFFF)+'y/','http://'+String.fromCharCode(0x05D0)+'a.com/','http://a'+String.fromCharCode(0x200C)+'b.com/','http://bücher.xn--/']; let out=[]; for (let s of vals) { try { new URL(s); out.push('BAD'); } catch(e) { out.push(e.name); } } return out.join(',');",
    "TypeError,TypeError,TypeError,TypeError,TypeError,TypeError,TypeError,TypeError,TypeError,TypeError,TypeError,TypeError,TypeError,TypeError,TypeError", 30000);
check_str("url_ipv4_trailing_dot_file",
    "let a=new URL('http://127.0.0.1./').host; let b=new URL('http://1.2.3.4../').host; let c=new URL('http://example.com./').host; let d=new URL('file://0x7f.1/x').host; let e=new URL('http://[2001:db8::1]:8080/').host; return [a,b,c,d,e].join('|');",
    "127.0.0.1|1.2.3.4..|example.com.|127.0.0.1|[2001:db8::1]:8080", 15000);
check_str("url_setter_host_idna",
    "let u=new URL('https://example.com/a'); u.host='bücher.de:8080'; let h=u.host; u.hostname='münchen.de'; let h2=u.host; return h+'|'+h2;",
    "xn--bcher-kva.de:8080|xn--mnchen-3ya.de:8080", 15000);
check_str("url_setter_markers_and_guards",
    "let u=new URL('https://x/a'); u.search='?'; let h1=u.href; let s1=u.search; u.hash='#'; let h2=u.href; let hh=u.hash; let f=new URL('file:///x'); f.username='a'; f.password='b'; f.port='8080'; let m=new URL('mailto:a@b'); m.pathname='/z'; return [h1,s1,h2,hh,f.href,m.href].join('|');",
    "https://x/a?||https://x/a?#||file:///x|mailto:a@b", 15000);
check_str("url_query_malformed_lenient",
    "let u=new URL('http://example.org/test?%GH=a+b'); return u.search+'|'+u.searchParams.get('%GH')+'|'+(u.searchParams.get('a b')===null);",
    "?%GH=a+b|a b|true", 15000);
check_str("url_percent_dot_segments",
    "let out=[]; for(let s of ['http://a/%2e%2e/b','http://a/a/%2e./b','http://a/a/.%2E/b','http://a/a/b/%2e%2e/%2e%2e/c','http://a/a/%2e%2e%2e/b']) { out.push(new URL(s).pathname); } return out.join('|');",
    "/b|/b|/b|/c|/a/%2e%2e%2e/b", 15000);
check_str("url_ipv4_canonicalization",
    "let out=[]; for(let s of ['http://0x7f.0.0.1/','http://127.1/','http://2130706433/','http://127.0.0.1/','http://1.2.3.4/','http://0177.0.0.1/','http://example.123/','http://1.2.3.999/']) { try { out.push(new URL(s).hostname); } catch(e) { out.push('ERR:'+e.name); } } return out.join('|');",
    "127.0.0.1|127.0.0.1|127.0.0.1|127.0.0.1|1.2.3.4|127.0.0.1|ERR:TypeError|ERR:TypeError", 15000);
check_str("url_ipv6_canonicalization",
    "let out=[]; for(let s of ['http://[::1]/','http://[0:0:0:0:0:0:0:1]/','http://[2001:0DB8:0:0:0:0:0:1]/','http://[2001:db8:0:1:0:0:0:1]/','http://[::ffff:192.168.0.1]/','http://[1:2:3:4:5:6:7:8]:8080/','http://[1::]/','http://[::]/','http://[1:2:3:4:5:6:7:8:9]/','http://[1::2::3]/','http://[:::]/','http://[gggg::1]/']) { try { let u=new URL(s); out.push(u.host+'|'+u.hostname); } catch(e) { out.push('ERR:'+e.name); } } return out.join('~');",
    "[::1]|[::1]~[::1]|[::1]~[2001:db8::1]|[2001:db8::1]~[2001:db8:0:1::1]|[2001:db8:0:1::1]~[::ffff:c0a8:1]|[::ffff:c0a8:1]~[1:2:3:4:5:6:7:8]:8080|[1:2:3:4:5:6:7:8]~[1::]|[1::]~[::]|[::]~ERR:TypeError~ERR:TypeError~ERR:TypeError~ERR:TypeError", 20000);

// --- ES2025 built-ins: Uint8Array base64/hex and Array.fromAsync ---
check_str("u8_base64_roundtrip",
    "let u=new Uint8Array([0,1,2,250,251,252,253,254,255]); let b=u.toBase64(); let bu=u.toBase64({alphabet:'base64url'}); let rb=Uint8Array.fromBase64(b); let ru=Uint8Array.fromBase64(bu,{alphabet:'base64url'}); return [b,bu,u.toHex(),Array.from(rb).join(','),Array.from(ru).join(',')].join('|');",
    "AAEC+vv8/f7/|AAEC-vv8_f7_|000102fafbfcfdfeff|0,1,2,250,251,252,253,254,255|0,1,2,250,251,252,253,254,255", 20000);
check_str("u8_base64_options",
    "let u=new Uint8Array([1,2]); let a=u.toBase64({omitPadding:true}); let b=u.toBase64({alphabet:'base64url'}); let c=Uint8Array.fromBase64('AQI',{lastChunkHandling:'loose'}).join(','); let d=Uint8Array.fromBase64('AQI=',{lastChunkHandling:'strict'}).join(','); let bad=[]; try{Uint8Array.fromBase64('AQI',{lastChunkHandling:'strict'})}catch(e){bad.push(e.name)} try{Uint8Array.fromBase64('A')}catch(e){bad.push(e.name)} try{Uint8Array.fromHex('zz')}catch(e){bad.push(e.name)} try{Uint8Array.fromBase64('AQ',{alphabet:'bad'})}catch(e){bad.push(e.name)} return [a,b,c,d,bad.join(',')].join('|');",
    "AQI|AQI=|1,2|1,2|SyntaxError,SyntaxError,SyntaxError,TypeError", 20000);
check_str("u8_base64_set_methods",
    "let a=new Uint8Array(4); let r=a.setFromBase64('AQIDBA=='); let h=new Uint8Array(4); let r2=h.setFromHex('0a0b0c'); let p=new Uint8Array(4); let r3=p.setFromBase64('AQIDBA',{lastChunkHandling:'stop-before-partial'}); let q=new Uint8Array(2); let r4=q.setFromHex('cafe'); return [r.read,r.written,r2.read,r2.written,r3.read,r3.written,a.join(','),h.slice(0,3).join(','),p.slice(0,3).join(','),r4.read,r4.written,q.join(',')].join('|');",
    "8|4|6|3|4|3|1,2,3,4|10,11,12|1,2,3|4|2|202,254", 20000);
check_str("u8_base64_subarray",
    "let u=new Uint8Array([9,1,2,3,9]); let s=u.subarray(1,4); let a=new Uint8Array(4); a[0]=9; let r=a.setFromBase64('AQID',{lastChunkHandling:'strict'}); let h=new Uint8Array([9,9]); h.setFromHex('0a0b'); return [s.toBase64(),s.toHex(),r.read,r.written,a.join(','),h.join(',')].join('|');",
    "AQID|010203|4|3|1,2,3,0|10,11", 20000);
check_str("u8_base64_metadata",
    "let a=Uint8Array.fromBase64,b=Uint8Array.fromHex,c=Uint8Array.prototype.toBase64,d=Uint8Array.prototype.toHex,e=Uint8Array.prototype.setFromBase64,f=Uint8Array.prototype.setFromHex,g=Array.fromAsync; return [a.length,b.length,c.length,d.length,e.length,f.length,g.length,a.name,c.name,g.name].join(',');",
    "1,1,0,0,1,1,1,fromBase64,toBase64,fromAsync", 15000);
check_promise_num("from_async_array",
    "Array.fromAsync([1,2,3]).then(a=>a.length===3&&a[0]===1&&a[2]===3?1:0);", 1, 20000);
check_promise_num("from_async_iterable",
    "Array.fromAsync(new Set([4,5])).then(a=>a[0]+a[1]);", 9, 20000);
check_promise_num("from_async_array_like",
    "Array.fromAsync({length:2,0:'a',1:'b'}).then(a=>a.join(',')==='a,b'?1:0);", 1, 20000);
check_promise_num("from_async_mapper",
    "Array.fromAsync([1,2,3],x=>x*3).then(a=>a.reduce((s,v)=>s+v,0));", 18, 20000);
check_promise_num("from_async_async_mapper",
    "Array.fromAsync([1,2],async x=>{await Promise.resolve(); return x+10;}).then(a=>a[0]+a[1]);", 23, 20000);
check_promise_num("from_async_async_generator",
    "async function* g(){ yield 1; await Promise.resolve(); yield 2; } Array.fromAsync(g()).then(a=>a.join(',')==='1,2'?1:0);", 1, 20000);
check_promise_num("from_async_reject_propagates",
    "Array.fromAsync([1],x=>Promise.reject(42)).catch(e=>e);", 42, 20000);
check_promise_num("from_async_reject_invalid",
    "Array.fromAsync(null).catch(e=>e.name==='TypeError'?1:0);", 1, 20000);

// --- Fetch Headers class ---
check_str("headers_basic",
    "let h=new Headers([['X-Foo',' a '],['x-foo','b'],['Set-Cookie','c1=1'],['set-cookie','c2=2']]); h.set('Content-Type','text/plain'); h.append('X-Tmp','1'); h.delete('x-tmp'); return [h.get('X-FOO'),h.get('missing')===null,h.has('content-type'),h.has('x-tmp'),h.getSetCookie().join('|')].join('#');",
    "a, b#true#true#false#c1=1|c2=2", 20000);
check_str("headers_iter_foreach",
    "let h=new Headers({B:'2',a:'1'}); h.append('a','3'); h.append('Set-Cookie','k1=v1'); h.append('Set-Cookie','k2=v2'); let fe=[]; h.forEach((v,k)=>fe.push(k+'='+v)); let ks=[]; for(let k of h.keys()) ks.push(k); let es=[]; for(let [k,v] of h) es.push(k+':'+v); return [fe.join(','),ks.join(','),es.join(',')].join('|');",
    "a=1, 3,b=2,set-cookie=k1=v1,set-cookie=k2=v2|a,b,set-cookie,set-cookie|a:1, 3,b:2,set-cookie:k1=v1,set-cookie:k2=v2", 25000);
check_str("headers_copy_and_validation",
    "let h1=new Headers({X:'1'}); let h2=new Headers(h1); h1.set('x','2'); let errs=[]; try{new Headers([['bad name','v']]);}catch(e){errs.push(e.name);} try{new Headers([['ok','a'+String.fromCharCode(10)+'b']]);}catch(e){errs.push(e.name);} try{Headers();}catch(e){errs.push(e.name);} return [h1.get('x'),h2.get('x'),errs.join(',')].join('|');",
    "2|1|TypeError,TypeError,TypeError", 20000);

// --- Native x86-64 JIT loop lowering, IC guards, bailout, and speed ---
check_jit_native("jit_numeric_loop",
    "let s=0; let i=0; while(i<20000){ s=s+i; i=i+1; } return s;",
    199990000, 1000000);
check_jit_native("jit_prop_read_loop",
    "let o={x:1,y:2}; let s=0; let i=0; while(i<10000){ s=s+o.x; i=i+1; } return s;",
    10000, 1000000);
check_jit_native("jit_prop_write_loop",
    "let o={x:1}; let i=0; while(i<1000){ o.x=i; i=i+1; } return o.x;",
    999, 1000000);
check_jit_native("jit_arr_read_loop",
    "let a=[1,2,3,4]; let s=0; let i=0; while(i<10000){ s=s+a[i&3]; i=i+1; } return s;",
    25000, 1000000);
check_jit_native("jit_arr_write_loop",
    "let a=[0,0,0,0]; let i=0; while(i<1000){ a[i&3]=i; i=i+1; } return a[0]+a[1]+a[2]+a[3];",
    3990, 1000000);
check_jit_bailout_str("jit_bailout_string_concat",
    "let s=\"\"; let i=0; while(i<3){ s=s+\"a\"; i=i+1; } return s;",
    "aaa", 10000);
check_jit_bailout_str("jit_bailout_f64",
    "let s=0.5; let i=0; while(i<4){ s=s+0.5; i=i+1; } return String(s);",
    "2.5", 10000);
check_jit_native("jit_f64_arith_loop",
    "let s=0.5; let i=0; while(i<20000){ s=s+0.25; i=i+1; } return s*4;",
    20002, 2000000);
check_jit_native("jit_mixed_int_f64_loop",
    "let s=1; let i=0; while(i<10000){ s=s+0.5; i=i+1; } return s*2;",
    10002, 2000000);
check_jit_native("jit_div_sub_loop",
    "let s=8; let i=0; while(i<5){ s=s/2; i=i+1; } return s*400;",
    100, 2000000);
check_jit_native("jit_neg_loop",
    "let x=3.5; let t=0; let j=0; while(j<4){ t=t-(-x); x=x+1.0; j=j+1; } return t*10;",
    200, 2000000);
check_jit_native("jit_f64_compare_loop",
    "let s=0; let x=0.5; let i=0; while(i<10){ if(x<1.0){s=s+1;} if(x<=0.5){s=s+2;} if(x>0.0){s=s+4;} if(x>=0.5){s=s+8;} if(x===0.5){s=s+16;} if(x!==1.0){s=s+32;} x=x+1.0; i=i+1; } return s;",
    459, 2000000);
check_jit_native("jit_nan_compare_loop",
    "let n=0; let s=0; let i=0; while(i<3){ n=0/0; n=n+0.5; if(n===n){s=s+1;} if(n!==n){s=s+2;} if(n<1){s=s+4;} if(n<=1){s=s+8;} if(n>1){s=s+16;} if(n>=1){s=s+32;} i=i+1; } return s;",
    6, 2000000);
check_jit_native("jit_neg_zero_loop",
    "let z=-0.0; let s=0; let i=0; while(i<3){ if(z===0){s=s+1;} if(z<0){s=s+2;} if(z>0){s=s+4;} if(1/z<0){s=s+8;} z=z+0.0; i=i+1; } return s;",
    11, 2000000);
check_jit_native("jit_int_overflow_to_f64",
    "let n=9007199254740991; let s=0; let i=0; while(i<3){ n=n+1; if(n===9007199254740992){s=s+1;} i=i+1; } return s;",
    3, 2000000);
check_jit_speed("jit_speed_numeric",
    "let s=0; let i=0; while(i<150000){ s=s+i; i=i+1; } return s;",
    11249925000, 10000000);
check_jit_speed("jit_speed_prop_read",
    "let o={x:1,y:2}; let s=0; let i=0; while(i<150000){ s=s+o.x; i=i+1; } return s;",
    150000, 10000000);
check_jit_speed("jit_speed_arr_read",
    "let a=[1,2,3,4]; let s=0; let i=0; while(i<150000){ s=s+a[i&3]; i=i+1; } return s;",
    375000, 10000000);

// --- Native x86-64 full-function OP_CALL/OP_RET & multi-frame bailout ---
check_jit_native("jit_native_call_fib",
    "function fib(n){ if(n<=1) return n; return fib(n-1)+fib(n-2); } return fib(18);",
    2584, 2000000);
check_jit_native("jit_native_call_mutual",
    "function isEven(n){ if(n===0) return 1; return isOdd(n-1); } function isOdd(n){ if(n===0) return 0; return isEven(n-1); } return isEven(40)*10 + isOdd(41);",
    11, 2000000);
check_jit_native("jit_native_call_in_loop",
    "function sq(x){ return x*x; } let s=0; let i=0; while(i<500){ s=s+sq(i); i=i+1; } return s;",
    41541750, 2000000);
check_jit_bailout_str("jit_multiframe_bailout_str",
    "function inner(n){ if(n===0) return \"done\"; return inner(n-1)+\"!\"; } return inner(4);",
    "done!!!!", 50000);
check_jit_bailout_str("jit_multiframe_throw_unwind",
    "function inner(n){ if(n===0) throw new Error(\"boom\"); return inner(n-1)+1; } function outer(n){ try { return inner(n); } catch(e) { return e.message; } } return outer(5);",
    "boom", 50000);
check_jit_speed("jit_speed_fib",
    "function fib(n){ if(n<=1) return n; return fib(n-1)+fib(n-2); } return fib(22);",
    17711, 10000000);

exit(test.report())
