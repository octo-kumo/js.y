// src/compiler.y — Zero-allocation JavaScript parser and bytecode compiler.
// Supports ES6–ES2025 syntax: lexical scoping/TDZ, functions/arrows/defaults/rest,
// destructuring, classes, generators/async, exceptions, templates, optional
// chaining, nullish coalescing, spread, computed properties, and more.

import isolate;
import lexer;
import value;
import ops;

export {
    OP_MOVI, OP_MOV, OP_ADD, OP_SUB, OP_MUL, OP_DIV, OP_MOD, OP_NEG, OP_NOT,
    OP_EQ, OP_NE, OP_LT, OP_LE, OP_GT, OP_GE,
    OP_JZ, OP_JNZ, OP_JMP, OP_DEBUGGER, OP_RET,
    OP_NEW_ENV, OP_POP_ENV, OP_LOAD_ENV, OP_STORE_ENV, OP_INIT_TDZ,
    OP_LOAD_GLOBAL, OP_LOAD_GLOBAL_SOFT, OP_SET_GLOBAL,
    OP_MAKE_CLOSURE, OP_MAKE_ARROW, OP_THIS, OP_CALL, OP_CALL_THIS, OP_CONSTRUCT,
    OP_CALL_SPREAD, OP_CALL_SPREAD_THIS, OP_PACK_REST, OP_PACK_REST_ARR, OP_CREATE_ARGUMENTS, OP_ARRAY_SLICE,
    OP_LOAD_CONST, OP_NEW_OBJ, OP_GET_PROP, OP_SET_PROP, OP_DEFINE_DATA, OP_DEFINE_ACCESSOR,
    OP_GET_PROP_DYN, OP_SET_PROP_DYN, OP_DELETE_PROP, OP_DELETE_ELEM,
    OP_NEW_ARR, OP_GET_ELEM, OP_SET_ELEM, OP_ARR_PUSH, OP_ARR_SPREAD,
    OP_POW, OP_BAND, OP_BOR, OP_BXOR, OP_BNOT, OP_SHL, OP_SHR, OP_USHR,
    OP_LOOSE_EQ, OP_LOOSE_NE, OP_TYPEOF, OP_INSTANCEOF, OP_IN, OP_TO_NUMBER, OP_TO_STRING,
    OP_NOT_UNDEF, OP_UNDEF, OP_JNULLISH, OP_JNNULLISH, OP_SET_PROTO, OP_GET_PROTO,
    OP_COPY_PROPS, OP_OBJECT_REST, OP_GET_ITERATOR, OP_ARR_FROM_ITER,
    OP_PROMISE_CREATE, OP_PROMISE_RESOLVERS, OP_PROMISE_RESOLVE, OP_PROMISE_REJECT, OP_PROMISE_THEN,
    OP_ASYNC_ENTER, OP_AWAIT, OP_ASYNC_RET, OP_ASYNC_THROW,
    OP_THROW, OP_LOAD_EXC, OP_CLEAR_EXC, OP_THROW_REG, OP_THROW_ERR,
    OP_TRY_ENTER, OP_TRY_EXIT,
    OP_SUPER_GET, OP_SUPER_GET_DYN, OP_SUPER_CALL, OP_SUPER_SET, OP_SET_HOME,
    OP_YIELD, OP_YIELD_STAR, OP_GEN_NEXT,
    OP_PARAM_DONE,
    OP_SET_FN_NAME,
    OP_ITER_STEP, OP_ITER_CLOSE, OP_ITER_REST, OP_CHECK_CALLABLE,
    OP_CHECK_OBJECT_COERCIBLE,
    OP_AWAIT_ALWAYS, OP_EVAL_GUARD, OP_PUSH_WITH, OP_POP_WITH, OP_WITH_LOOKUP, OP_WITH_STORE,
    OP_OPT_UNDEF, OP_CLONE_OBJ, OP_IMPORT_MODULE, OP_EXPORT_BINDING, OP_INIT_BIND, OP_OWN_KEYS, OP_POP_ENV_KEEP, OP_RELEASE_REG, OP_CONSTRUCT_SPREAD, OP_SET_FIELDS, OP_INC, OP_DEC, OP_GET_ASYNC_ITERATOR, OP_DEFINE_DATA_DYN, OP_SET_OWN_DATA, OP_DEFINE_ACCESSOR_DYN, OP_SET_GLOBAL_STRICT, OP_MAP_ARGUMENTS,
    OP_FIN_RET,
    ASYNC_PROM_REG, TEMP_MAX_REG, compile, compile_dynamic
};

const OP_MOVI         = 1;
const OP_MOV          = 2;
const OP_ADD          = 3;
const OP_SUB          = 4;
const OP_MUL          = 5;
const OP_DIV          = 6;
const OP_MOD          = 7;
const OP_NEG          = 8;
const OP_NOT          = 9;
const OP_EQ           = 10;  // strict ===
const OP_NE           = 11;  // strict !==
const OP_LT           = 12;
const OP_LE           = 13;
const OP_GT           = 14;
const OP_GE           = 15;
const OP_JZ           = 16;
const OP_JNZ          = 17;
const OP_JMP          = 18;
const OP_DEBUGGER     = 19;
const OP_RET          = 20;
const OP_NEW_ENV      = 21;
const OP_LOAD_ENV     = 22;
const OP_STORE_ENV    = 23;
const OP_MAKE_CLOSURE = 24;
const OP_CALL         = 25;
const OP_LOAD_CONST   = 26;
const OP_NEW_OBJ      = 27;
const OP_GET_PROP     = 28;
const OP_SET_PROP     = 29;
const OP_NEW_ARR      = 30;
const OP_GET_ELEM     = 31;
const OP_SET_ELEM     = 32;
const OP_ARR_PUSH     = 33;
const OP_PROMISE_CREATE    = 34;
const OP_PROMISE_RESOLVERS = 35;
const OP_PROMISE_RESOLVE   = 36;
const OP_PROMISE_REJECT    = 37;
const OP_PROMISE_THEN      = 38;
const OP_ASYNC_ENTER       = 39;
const OP_AWAIT             = 40;
const OP_ASYNC_RET         = 41;
const OP_ASYNC_THROW       = 42;

// Extended opcodes.
const OP_POP_ENV          = 43; // release cur_env and restore parent
const OP_INIT_TDZ         = 44; // env[a hops][b slot] = TAG_TDZ
const OP_LOAD_GLOBAL      = 45; // dst=global[key=imm]
const OP_LOAD_GLOBAL_SOFT = 46; // dst=global[key=imm] (undefined if missing, no ReferenceError)
const OP_SET_GLOBAL       = 47; // global[key=imm]=r[a]
const OP_MAKE_ARROW       = 48; // dst=closure(fn_id=imm), captures cur_this
const OP_THIS             = 49; // dst=cur_this
const OP_CALL_THIS        = 50; // dst,a=callee,b=argc, imm=(this_reg)|(arg_base<<8)
const OP_CONSTRUCT        = 51; // dst,a=callee,b=argc, imm=arg_base
const OP_CALL_SPREAD      = 52; // dst,a=callee,b=args_array
const OP_CALL_SPREAD_THIS = 53; // dst,a=callee,b=args_array, imm=this_reg
const OP_PACK_REST        = 54; // dst=array of args from imm
const OP_PACK_REST_ARR    = 55; // dst=array slice from args array r[a], start index r[b]
const OP_CREATE_ARGUMENTS = 56; // dst=arguments array
const OP_ARRAY_SLICE      = 57; // dst=slice(r[a], start=r[b])  (start optional int in imm if b=255)
const OP_DEFINE_DATA      = 58; // define prop on r[dst], key=imm, value=r[a], attrs=b
const OP_DEFINE_ACCESSOR  = 59; // define accessor on r[dst], key=imm, getter=r[a], setter=b (reg or 255)
const OP_GET_PROP_DYN     = 60; // dst=r[dst][r[b]]? use a=recv, b=key reg -> dst
const OP_SET_PROP_DYN     = 61; // dst=recv, a=key, b=val
const OP_DELETE_PROP      = 62; // dst=bool, a=recv, imm=key
const OP_DELETE_ELEM      = 63; // dst=bool, a=recv, b=key
const OP_ARR_SPREAD       = 64; // dst=arr, a=iterable
const OP_POW              = 65;
const OP_BAND             = 66;
const OP_BOR              = 67;
const OP_BXOR             = 68;
const OP_BNOT             = 69;
const OP_SHL              = 70;
const OP_SHR              = 71;
const OP_USHR             = 72;
const OP_LOOSE_EQ         = 73;
const OP_LOOSE_NE         = 74;
const OP_TYPEOF           = 75;
const OP_INSTANCEOF       = 76;
const OP_IN               = 77;
const OP_TO_NUMBER        = 78;
const OP_TO_STRING        = 79;
const OP_UNDEF            = 80;
const OP_NOT_UNDEF        = 81; // dst=bool(r[a] !== undefined)
const OP_JNULLISH         = 82; // if r[a] is null/undefined jump imm
const OP_JNNULLISH        = 83;
const OP_SET_PROTO        = 84; // r[dst] proto = r[a]
const OP_GET_PROTO        = 85;
const OP_COPY_PROPS       = 86; // copy own enumerable props r[a] -> r[dst]
const OP_OBJECT_REST      = 87; // dst=obj rest of r[a] excluding array r[b]
const OP_GET_ITERATOR     = 88; // dst=iterator(r[a])
const OP_ARR_FROM_ITER    = 89; // dst=array from iterable r[a]
const OP_THROW            = 90; // throw r[a]
const OP_LOAD_EXC         = 91; // dst=pending exception, clear
const OP_CLEAR_EXC        = 92;
const OP_THROW_REG        = 93; // throw r[a] (same as OP_THROW)
const OP_THROW_ERR        = 94; // raise runtime error kind=imm with message r[a]
const OP_TRY_ENTER        = 95; // (no-op marker; static ex table holds metadata)
const OP_TRY_EXIT         = 96;
const OP_SUPER_GET        = 97; // dst=super[key=imm]
const OP_SUPER_GET_DYN    = 98; // dst=super[r[b]]
const OP_SUPER_CALL       = 99; // dst=super(...args) imm=arg_base,b=argc
const OP_SUPER_SET        = 100;
const OP_SET_HOME         = 101; // r[a] closure home = r[b] (or imm? use b)
const OP_YIELD            = 102; // dst=yield r[a]
const OP_YIELD_STAR       = 103; // dst=yield* r[a]
const OP_GEN_NEXT         = 104;
const OP_OPT_UNDEF        = 105; // dst=undefined marker
const OP_CLONE_OBJ        = 106;
const OP_IMPORT_MODULE    = 107;
const OP_EXPORT_BINDING   = 108;
const OP_INIT_BIND        = 109; // env slot = r[dst] (declaration initializer; TDZ allowed)
const OP_OWN_KEYS         = 110; // dst = array of own enumerable string keys of r[a]
const OP_POP_ENV_KEEP     = 111; // restore parent env without releasing child (abrupt return)
const OP_RELEASE_REG      = 112; // release value held in register a (temporary owned ref)
const OP_CONSTRUCT_SPREAD = 113; // dst,a=callee,b=args_array spread constructor call
const OP_SET_FIELDS       = 114; // closure r[dst] instance field initializer = r[a]
const OP_INC              = 115; // r[dst] = ToNumeric(r[a]) + 1 (BigInt aware)
const OP_DEC              = 116; // r[dst] = ToNumeric(r[a]) - 1 (BigInt aware)
const OP_GET_ASYNC_ITERATOR = 117; // r[dst] = GetAsyncIterator(r[a])
const OP_DEFINE_DATA_DYN   = 118; // define data prop r[dst][r[a]] = r[b], attrs=imm
const OP_SET_OWN_DATA      = 119; // own data prop r[dst][imm]=r[a], attrs=b (shape-preserving)
const OP_DEFINE_ACCESSOR_DYN = 120; // define accessor obj=r[dst], key=r[a], getter=r[b], setter=(imm>>8), attrs=imm&255
const OP_SET_GLOBAL_STRICT = 121; // strict global identifier store; throws ReferenceError if unresolved
const OP_MAP_ARGUMENTS      = 122; // dst=arguments array; a=arg index; b=env slot
const OP_FIN_RET            = 123; // continue return completion through finally: value in r[a]
const OP_PARAM_DONE         = 124; // end of generator parameter prologue
const OP_SET_FN_NAME        = 125; // infer function name from binding imm
const OP_ITER_STEP          = 126; // dst=value, a=iter, b=nextfn, imm=done_reg
const OP_ITER_CLOSE         = 127; // a=iter, b=done_reg
const OP_ITER_REST          = 128; // dst=array, a=iter, b=nextfn, imm=done_reg
const OP_CHECK_CALLABLE     = 129; // a=value; TypeError if not callable
const OP_CHECK_OBJECT_COERCIBLE = 130; // a=value; TypeError if null/undefined
const OP_AWAIT_ALWAYS    = 131; // async-generator explicit return await (always suspends)
const OP_EVAL_GUARD      = 132; // a=1 set param eval var-forbid atom=imm; a=0 clear
const OP_PUSH_WITH       = 133; // push ToObject(r[a]) onto with-env stack
const OP_POP_WITH        = 134; // pop top of with-env stack
const OP_WITH_LOOKUP     = 135; // dst=found_bool, a=out_val, imm=atom (respects Symbol.unscopables)
const OP_WITH_STORE      = 136; // dst=found_bool, a=val_reg, imm=atom (respects Symbol.unscopables)

const ASYNC_PROM_REG = 63;
// Temps use r[1..59]; r[60..62] reserved for nested finally exception values.
const TEMP_MAX_REG = 59;

// Scope kinds
const SK_GLOBAL   = 0;
const SK_FUNCTION = 1;
const SK_BLOCK    = 2;
const SK_CLASS    = 3;
const SK_LOOP     = 4;

const MAX_SCOPES = 96;
const MAX_VARS   = 8192;
const MAX_HOIST  = 512;
const MAX_LOOPS  = 64;
const MAX_LABELS = 32;
const MAX_CTRL   = 128;

// Per-scope state
let SC_PARENT: [long; 96]     = [0; 96];
let SC_KIND: [long; 96]       = [0; 96];
let SC_ENV_ACTIVE: [long; 96] = [0; 96];
let SC_ENV_DEPTH: [long; 96]  = [0; 96];
let SC_VAR_START: [long; 96]  = [0; 96];
let SC_VAR_COUNT: [long; 96]  = [0; 96];
let SC_FLAGS: [long; 96]      = [0; 96];

// Flat variable table
let V_START: [long; 8192]    = [0; 8192];
let V_LEN: [long; 8192]      = [0; 8192];
let V_SLOT: [long; 8192]     = [0; 8192];
let V_SCOPE: [long; 8192]    = [0; 8192];
let V_FLAGS: [long; 8192]    = [0; 8192]; // 1 const, 2 function decl, 4 hidden, 8 param
let V_TOP = 0;

// Hoisted function declarations per scope
let H_TOK_START: [long; 96]  = [0; 96];
let H_TOK_COUNT: [long; 96]  = [0; 96];
let H_TOK: [long; 512]       = [0; 512];
let H_TOP = 0;

// Parser state
let P_POS = 0;
let P_ERR = false;
let DECL_CHECK = false;
let PARSE_STRICT = 0;
let P_SCOPE = 0;
let TEMP_TOP = 1;
let PARSE_FN_FLAGS = 0; // current function: bit0 async, bit1 generator, bit2 arrow, bit3 derived ctor
let PARSE_IN_GENERATOR = 0;
let PARSE_IN_ASYNC = 0;
let PARSE_FORMAL_ASYNC = 0;
let PARSE_FORMAL_GEN = 0;
let PARSE_IN_ARROW = 0;
let PARSE_METHOD_NEXT = 0;
let PARSE_SUPER_ALLOWED = 0;
let PARSE_FINALLY_DEPTH = 0;
let CLASS_ARG_FORBID = 0;
let PARSE_WITH_DEPTH = 0;

// Resolve result
let RES_FOUND = false;
let RES_HOPS = 0;
let RES_SLOT = 0;
let RES_CONST = false;
let RES_GLOBAL_VAR = false;
let RES_GLOBAL = false;

// Loop / switch / label context
let LOOP_DEPTH = 0;
let LOOP_BREAK_PCS: [long; 512] = [0; 512];
let LOOP_CONT_PCS: [long; 512]  = [0; 512];
let LOOP_SCOPE: [long; 64]      = [0; 64];
let LOOP_ENV_DEPTH: [long; 64]  = [0; 64];
let LOOP_BREAK_COUNT: [long; 64] = [0; 64];
let LOOP_CONT_COUNT: [long; 64]  = [0; 64];
let LOOP_IS_SWITCH: [long; 64]   = [0; 64];
let LOOP_LABEL_START: [long; 64] = [0; 64];
let LOOP_LABEL_LEN: [long; 64]   = [0; 64];
let CTRL_TOP = 0;

let SW_TOK: [long; 128] = [0; 128];
let SW_COLON: [long; 128] = [0; 128];
let SW_DEF: [long; 128] = [0; 128];
let SW_PATCH: [long; 128] = [0; 128];
let CHAIN_JUMPS: [long; 128] = [0; 128];
let CHAIN_TOP = 0;
let DEL_JUMPS: [long; 128] = [0; 128];
let DEL_TOP = 0;
let CF_KEY: [long; 512] = [0; 512];
let CF_START: [long; 512] = [0; 512];
let CF_END: [long; 512] = [0; 512];
let CLASS_DEPTH = 0;
let FIN_TOK: [long; 32] = [0; 32];
let FIN_COUNT = 0;
let LABEL_STACK: [long; 32] = [0; 32]; // token start/len packed? store start, len separate
let LABEL_LEN: [long; 32] = [0; 32];
let LABEL_PENDING = false;

// Lvalue tracking for member expressions
let LV_KIND = 0; // 0 none, 1 env, 2 global, 3 prop(atom), 4 prop(dyn), 5 super(atom), 6 super(dyn)
let LV_HOPS = 0;
let LV_SLOT = 0;
let LV_CONST = false;
let LV_OBJ_REG = 0;
let LV_KEY_REG = 0;
let LV_KEY_ATOM = 0;
let LV_BASE_REG = 0;
let LV_GET_PC = -1;
let LV_READ_EMITTED = false;
let LV_THIS_REG = 0;

// Scratch buffer for decoded strings / templates
let SBUF: [byte; 4096] = [0; 4096];
let SBUF_LEN = 0;

def enc_op(op: long, dst: long, a: long, b: long, imm: long) noalloc -> long {
    (op & 255) | ((dst & 255) << 8) | ((a & 255) << 16) | ((b & 255) << 24) | ((imm & 0xffffffff) << 32)
}

def emit(iso: isolate.Isolate, op: long, dst: long, a: long, b: long, imm: long, line: long, col: long) noalloc -> long {
    if iso.bc_len >= isolate.BC_CAP {
        iso.last_status = isolate.STATUS_OOM;
        iso.last_pc = 1001;
        P_ERR = true;
        return 0
    }
    let pc = iso.bc_len;
    isolate.wr64(iso.bc_base + pc * 8, enc_op(op, dst, a, b, imm));
    isolate.wr64(iso.srcmap_base + pc * 8, ((line & 0xffffffff) << 32) | (col & 0xffffffff));
    iso.bc_len++;
    pc
}

def patch_imm(iso: isolate.Isolate, pc: long, imm: long) noalloc -> void {
    if pc < 0 || pc >= iso.bc_len { return; }
    let ins = isolate.rd64(iso.bc_base + pc * 8);
    let patched = (ins & 0xffffffff) | ((imm & 0xffffffff) << 32);
    isolate.wr64(iso.bc_base + pc * 8, patched);
}

// --- Token helpers ---
def tk(iso: isolate.Isolate, idx: long) noalloc -> long { lexer.tok_kind(iso, idx) }
def cur(iso: isolate.Isolate) noalloc -> long { lexer.tok_kind(iso, P_POS) }
def cur_line(iso: isolate.Isolate) noalloc -> long { lexer.tok_line(iso, P_POS) }
def cur_col(iso: isolate.Isolate) noalloc -> long { lexer.tok_col(iso, P_POS) }
def cur_start(iso: isolate.Isolate) noalloc -> long { lexer.tok_start(iso, P_POS) }
def cur_len(iso: isolate.Isolate) noalloc -> long { lexer.tok_len(iso, P_POS) }

def fail_syntax(iso: isolate.Isolate) noalloc -> void {
    if !P_ERR {
        iso.last_status = isolate.STATUS_SYNTAX_ERR;
        iso.last_line = cur_line(iso);
        iso.last_col = cur_col(iso);
        P_ERR = true;
    }
}
let PARAM_DUP_STARTS: [long; 64] = [0; 64];
let PARAM_DUP_LENS: [long; 64] = [0; 64];
let PDUP_STARTS: [long; 128] = [0; 128];
let PDUP_LENS: [long; 128] = [0; 128];
let PDUP_N = 0;
let PDUP_DUP = false;
def pdup_add(iso: isolate.Isolate, idx: long) -> bool {
    let st = lexer.tok_start(iso, idx);
    let ln = lexer.tok_len(iso, idx);
    for pi in 0..PDUP_N {
        if PDUP_LENS[pi] == ln {
            let eq = true;
            for ci in 0..ln {
                if isolate.rd8(iso.src_base + PDUP_STARTS[pi] + ci) != isolate.rd8(iso.src_base + st + ci) { eq = false; break; }
            }
            if eq { return true }
        }
    }
    if PDUP_N < 128 { PDUP_STARTS[PDUP_N] = st; PDUP_LENS[PDUP_N] = ln; PDUP_N++; }
    false
}
def pdup_scan(iso: isolate.Isolate, idx: long, end: long) -> long {
    if idx >= end { return idx }
    let k = tk(iso, idx);
    if is_binding_ident_tk(k) {
        if pdup_add(iso, idx) { PDUP_DUP = true; }
        return idx + 1
    }
    if k == lexer.TK_LBRACKET {
        let i = idx + 1;
        while i < end && tk(iso, i) != lexer.TK_RBRACKET && !PDUP_DUP {
            if tk(iso, i) == lexer.TK_COMMA { i++; continue }
            if tk(iso, i) == lexer.TK_ELLIPSIS { i++; }
            i = pdup_scan(iso, i, end);
            if tk(iso, i) == lexer.TK_EQ {
                i = skip_expr_to(iso, i + 1, lexer.TK_COMMA, lexer.TK_RBRACKET, lexer.TK_EOF, -1);
            }
            if tk(iso, i) == lexer.TK_COMMA { i++; }
        }
        if tk(iso, i) == lexer.TK_RBRACKET { i++; }
        return i
    }
    if k == lexer.TK_LBRACE {
        let i = idx + 1;
        while i < end && tk(iso, i) != lexer.TK_RBRACE && !PDUP_DUP {
            if tk(iso, i) == lexer.TK_COMMA { i++; continue }
            if tk(iso, i) == lexer.TK_ELLIPSIS {
                i = pdup_scan(iso, i + 1, end);
                if tk(iso, i) == lexer.TK_COMMA { i++; }
                continue
            }
            let key_tok = i;
            let key_ident = false;
            if tk(iso, i) == lexer.TK_LBRACKET {
                i = skip_balanced(iso, i, lexer.TK_LBRACKET, lexer.TK_RBRACKET);
            } else {
                key_ident = is_binding_ident_tk(tk(iso, i));
                i++;
            }
            if tk(iso, i) == lexer.TK_COLON {
                i = pdup_scan(iso, i + 1, end);
            } else if key_ident {
                if pdup_add(iso, key_tok) { PDUP_DUP = true; }
            }
            if tk(iso, i) == lexer.TK_EQ {
                i = skip_expr_to(iso, i + 1, lexer.TK_COMMA, lexer.TK_RBRACE, lexer.TK_EOF, -1);
            }
            if tk(iso, i) == lexer.TK_COMMA { i++; }
        }
        if tk(iso, i) == lexer.TK_RBRACE { i++; }
        return i
    }
    idx + 1
}
def params_has_duplicate_deep(iso: isolate.Isolate, params_start: long, paren_end: long) -> bool {
    PDUP_N = 0;
    PDUP_DUP = false;
    if tk(iso, params_start) != lexer.TK_LPAREN {
        return false
    }
    let i = params_start + 1;
    while i < paren_end && !PDUP_DUP {
        if tk(iso, i) == lexer.TK_COMMA { i++; continue }
        if tk(iso, i) == lexer.TK_ELLIPSIS { i++; }
        i = pdup_scan(iso, i, paren_end);
        if tk(iso, i) == lexer.TK_EQ {
            i = skip_expr_to(iso, i + 1, lexer.TK_COMMA, lexer.TK_RPAREN, lexer.TK_EOF, -1);
        }
        if tk(iso, i) == lexer.TK_COMMA { i++; }
    }
    PDUP_DUP
}
def params_has_duplicate(iso: isolate.Isolate, params_start: long, paren_end: long) -> bool {
    let count = 0;
    let i = params_start + 1;
    while i < paren_end {
        let k = tk(iso, i);
        if k == lexer.TK_COMMA { i++; continue; }
        let simple = true;
        let j = i;
        if tk(iso, j) == lexer.TK_ELLIPSIS { j++; }
        if !is_binding_ident_tk(tk(iso, j)) { simple = false; }
        let st = simple ? lexer.tok_start(iso, j) : 0;
        let ln = simple ? lexer.tok_len(iso, j) : 0;
        let depth_p = 0; let depth_b = 0; let depth_c = 0;
        let m = j + 1;
        while m < paren_end {
            let mk = tk(iso, m);
            if depth_p == 0 && depth_b == 0 && depth_c == 0 && mk == lexer.TK_COMMA { break; }
            if mk == lexer.TK_LPAREN { depth_p++; } else if mk == lexer.TK_RPAREN && depth_p > 0 { depth_p--; }
            else if mk == lexer.TK_LBRACKET { depth_b++; } else if mk == lexer.TK_RBRACKET && depth_b > 0 { depth_b--; }
            else if mk == lexer.TK_LBRACE { depth_c++; } else if mk == lexer.TK_RBRACE && depth_c > 0 { depth_c--; }
            m++;
        }
        i = m;
        if simple && ln > 0 {
            for pi in 0..count {
                if PARAM_DUP_LENS[pi] == ln {
                    let eq = true;
                    for ci in 0..ln {
                        if isolate.rd8(iso.src_base + PARAM_DUP_STARTS[pi] + ci) != isolate.rd8(iso.src_base + st + ci) { eq = false; break; }
                    }
                    if eq { return true }
                }
            }
            if count < 64 { PARAM_DUP_STARTS[count] = st; PARAM_DUP_LENS[count] = ln; count++; }
        }
    }
    false
}

def binding_token_forbidden(iso: isolate.Isolate, idx: long) -> bool {
    let k = tk(iso, idx);
    if k == lexer.TK_AWAIT && (PARSE_IN_ASYNC != 0 || PARSE_FORMAL_ASYNC != 0) { return true }
    if k == lexer.TK_YIELD && (PARSE_IN_GENERATOR != 0 || PARSE_FORMAL_GEN != 0) { return true }
    if k == lexer.TK_IDENT && lexer.tok_val(iso, idx) != 0 {
        let st = lexer.tok_start(iso, idx);
        let nl = lexer.tok_len(iso, idx);
        if (PARSE_IN_ASYNC != 0 || PARSE_FORMAL_ASYNC != 0) && lexer.tok_decoded_eq_str(iso, st, nl, "await") { return true }
        if (PARSE_IN_GENERATOR != 0 || PARSE_FORMAL_GEN != 0) && lexer.tok_decoded_eq_str(iso, st, nl, "yield") { return true }
    }
    false
}

def params_rest_invalid(iso: isolate.Isolate, params_start: long, paren_end: long) -> bool {
    if tk(iso, params_start) != lexer.TK_LPAREN { return false }
    let i = params_start + 1;
    let dp = 0; let db = 0; let dc = 0;
    let in_rest = false;
    while i < paren_end {
        let k = tk(iso, i);
        if dp == 0 && db == 0 && dc == 0 {
            if !in_rest && k == lexer.TK_ELLIPSIS { in_rest = true; i++; continue }
            if in_rest {
                if k == lexer.TK_EQ || k == lexer.TK_COMMA { return true }
            }
        }
        if k == lexer.TK_LPAREN { dp++; }
        else if k == lexer.TK_RPAREN && dp > 0 { dp--; }
        else if k == lexer.TK_LBRACKET { db++; }
        else if k == lexer.TK_RBRACKET && db > 0 { db--; }
        else if k == lexer.TK_LBRACE { dc++; }
        else if k == lexer.TK_RBRACE && dc > 0 { dc--; }
        i++;
    }
    false
}

def tok_continues_expr(k: long) -> bool {
    k == lexer.TK_DOT || k == lexer.TK_LBRACKET || k == lexer.TK_LPAREN
        || k == lexer.TK_COMMA || k == lexer.TK_QUESTION || k == lexer.TK_OPTCHAIN
        || k == lexer.TK_TEMPLATE_HEAD || k == lexer.TK_TEMPLATE_NOSUB
        || k == lexer.TK_PLUS || k == lexer.TK_MINUS || k == lexer.TK_STAR
        || k == lexer.TK_SLASH || k == lexer.TK_PERCENT || k == lexer.TK_POW
        || k == lexer.TK_EQ || k == lexer.TK_EQEQ || k == lexer.TK_NEQ
        || k == lexer.TK_EQEQEQ || k == lexer.TK_NEQEQ
        || k == lexer.TK_LT || k == lexer.TK_LE || k == lexer.TK_GT || k == lexer.TK_GE
        || k == lexer.TK_ANDAND || k == lexer.TK_OROR || k == lexer.TK_NULLISH
        || k == lexer.TK_AMP || k == lexer.TK_PIPE || k == lexer.TK_CARET
        || k == lexer.TK_LSHIFT || k == lexer.TK_RSHIFT || k == lexer.TK_URSHIFT
        || k == lexer.TK_PLUSEQ || k == lexer.TK_MINUSEQ || k == lexer.TK_STAREQ
        || k == lexer.TK_DIVEQ || k == lexer.TK_PERCENTEQ || k == lexer.TK_POWEQ
        || k == lexer.TK_AMPEQ || k == lexer.TK_PIPEEQ || k == lexer.TK_CARETEQ
        || k == lexer.TK_LSHIFTEQ || k == lexer.TK_RSHIFTEQ || k == lexer.TK_URSHIFTEQ
        || k == lexer.TK_ANDANDEQ || k == lexer.TK_OROREQ || k == lexer.TK_NULLISHEQ
        || k == lexer.TK_IN || k == lexer.TK_INSTANCEOF
}

def string_token_line_breaks(iso: isolate.Isolate, start: long, n: long) -> long {
    let breaks = 0;
    let i = 0;
    while i < n {
        let c = isolate.rd8(iso.src_base + start + i);
        if c == 10 { breaks++; i++; }
        else if c == 13 {
            if i + 1 < n && isolate.rd8(iso.src_base + start + i + 1) == 10 { i++; }
            else { breaks++; i++; }
        } else { i++; }
    }
    breaks
}

def has_use_strict_directive(iso: isolate.Isolate, start_tok: long, end_tok: long) -> bool {
    let found = false;
    let i = start_tok;
    while i < end_tok {
        if tk(iso, i) != lexer.TK_STR { return found }
        let body_start = lexer.tok_start(iso, i);
        let body_len = lexer.tok_len(iso, i);
        let is_strict = lexer.tok_eq_str(iso, body_start, body_len, "use strict");
        let end_line = lexer.tok_line(iso, i) + string_token_line_breaks(iso, body_start, body_len);
        let j = i + 1;
        let terminated = false;
        let consume_semi = false;
        if j >= end_tok {
            terminated = true;
        } else {
            let nk = tk(iso, j);
            if nk == lexer.TK_SEMI { terminated = true; consume_semi = true; }
            else if nk == lexer.TK_EOF || nk == lexer.TK_RBRACE { terminated = true; }
            else if lexer.tok_line(iso, j) > end_line && !tok_continues_expr(nk) { terminated = true; }
        }
        if !terminated { return found }
        if is_strict { found = true; }
        i = j;
        if consume_semi { i++; }
    }
    found
}

def is_leading_zero_literal(iso: isolate.Isolate, tok_idx: long) -> bool {
    let st = lexer.tok_start(iso, tok_idx);
    let n = lexer.tok_len(iso, tok_idx);
    if n < 2 { return false }
    let c0 = isolate.rd8(iso.src_base + st);
    if c0 != 48 { return false }
    let c1 = isolate.rd8(iso.src_base + st + 1);
    c1 >= 48 && c1 <= 57
}

def valid_strict_string_escapes(iso: isolate.Isolate, tok_idx: long) -> bool {
    let st = lexer.tok_start(iso, tok_idx);
    let n = lexer.tok_len(iso, tok_idx);
    let i = 0;
    while i < n {
        let c = isolate.rd8(iso.src_base + st + i);
        if c == 92 && i + 1 < n {
            let e = isolate.rd8(iso.src_base + st + i + 1);
            if e >= 49 && e <= 57 { return false }
            if e == 48 && i + 2 < n {
                let e2 = isolate.rd8(iso.src_base + st + i + 2);
                if e2 >= 48 && e2 <= 57 { return false }
            }
            i += 2;
        } else {
            i++;
        }
    }
    true
}

def validate_strict_literals(iso: isolate.Isolate, start_tok: long, end_tok: long, strict: bool) noalloc -> void {
    if P_ERR { return; }
    let i = start_tok;
    while i < end_tok {
        let k = tk(iso, i);
        if k == lexer.TK_INT || k == lexer.TK_FLOAT {
            if strict && is_leading_zero_literal(iso, i) { fail_at(iso, i); return; }
        } else if k == lexer.TK_BIGINT {
            if is_leading_zero_literal(iso, i) { fail_at(iso, i); return; }
        } else if k == lexer.TK_STR {
            if strict && !valid_strict_string_escapes(iso, i) { fail_at(iso, i); return; }
        }
        i++;
    }
}

def params_are_simple(iso: isolate.Isolate, params_start: long) -> bool {
    if tk(iso, params_start) != lexer.TK_LPAREN { return true }
    let end = skip_balanced(iso, params_start, lexer.TK_LPAREN, lexer.TK_RPAREN) - 1;
    let i = params_start + 1;
    while i < end {
        let k = tk(iso, i);
        if k == lexer.TK_COMMA { i++; continue; }
        if !is_binding_ident_tk(k) { return false }
        i++;
        if i < end {
            if tk(iso, i) == lexer.TK_COMMA { continue; }
            return false
        }
    }
    true
}

def strict_reserved_binding(iso: isolate.Isolate, start: long, n: long) -> bool {
    if n == 4 { if lexer.tok_eq_str(iso, start, n, "eval") { return true; } }
    else if n == 9 {
        if lexer.tok_eq_str(iso, start, n, "arguments") { return true; }
        if lexer.tok_eq_str(iso, start, n, "interface") { return true; }
        if lexer.tok_eq_str(iso, start, n, "protected") { return true; }
    }
    else if n == 3 { if lexer.tok_eq_str(iso, start, n, "let") { return true; } }
    else if n == 6 {
        if lexer.tok_eq_str(iso, start, n, "static") { return true; }
        if lexer.tok_eq_str(iso, start, n, "public") { return true; }
    }
    else if n == 5 { if lexer.tok_eq_str(iso, start, n, "yield") { return true; } }
    else if n == 10 { if lexer.tok_eq_str(iso, start, n, "implements") { return true; } }
    else if n == 7 {
        if lexer.tok_eq_str(iso, start, n, "package") { return true; }
        if lexer.tok_eq_str(iso, start, n, "private") { return true; }
    }
    false
}

def fail_at(iso: isolate.Isolate, idx: long) noalloc -> void {
    if !P_ERR {
        iso.last_status = isolate.STATUS_SYNTAX_ERR;
        iso.last_line = lexer.tok_line(iso, idx);
        iso.last_col = lexer.tok_col(iso, idx);
        P_ERR = true;
    }
}

def expect(iso: isolate.Isolate, kind: long) noalloc -> void {
    if cur(iso) != kind { fail_syntax(iso); return }
    P_POS++;
}

def accept(iso: isolate.Isolate, kind: long) noalloc -> bool {
    if cur(iso) == kind { P_POS++; return true }
    false
}

def is_ident_name_tk(k: long) noalloc -> bool { lexer.tok_is_ident_name_kind(k) }
def is_ident_tk(k: long) noalloc -> bool {
    k == lexer.TK_IDENT || lexer.tok_is_contextual_keyword_kind(k)
}
def is_binding_ident_tk(k: long) noalloc -> bool { is_ident_tk(k) }

def tok_is(iso: isolate.Isolate, idx: long, s: str) noalloc -> bool {
    lexer.tok_eq_str(iso, lexer.tok_start(iso, idx), lexer.tok_len(iso, idx), s)
}

def eq_slice(iso: isolate.Isolate, a: long, alen: long, b: long, blen: long) noalloc -> bool {
    if alen != blen { return false }
    if a < 0 || b < 0 { return a == b }
    for i in 0..alen {
        if isolate.rd8(iso.src_base + a + i) != isolate.rd8(iso.src_base + b + i) { return false }
    }
    true
}

// --- Compile-time scopes and variable table ---
def scope_push(kind: long) noalloc -> void {
    if P_SCOPE + 1 >= MAX_SCOPES {
        P_ERR = true;
        return
    }
    let parent = P_SCOPE;
    P_SCOPE++;
    SC_PARENT[P_SCOPE] = parent;
    SC_KIND[P_SCOPE] = kind;
    SC_ENV_ACTIVE[P_SCOPE] = 0;
    SC_ENV_DEPTH[P_SCOPE] = SC_ENV_DEPTH[parent];
    SC_VAR_START[P_SCOPE] = V_TOP;
    SC_VAR_COUNT[P_SCOPE] = 0;
    SC_FLAGS[P_SCOPE] = 0;
    H_TOK_START[P_SCOPE] = H_TOP;
    H_TOK_COUNT[P_SCOPE] = 0;
}

def scope_activate_env(iso: isolate.Isolate) noalloc -> void {
    if SC_ENV_ACTIVE[P_SCOPE] != 0 { return; }
    emit(iso, OP_NEW_ENV, 0, 0, 0, 0, cur_line(iso), cur_col(iso));
    SC_ENV_ACTIVE[P_SCOPE] = 1;
    let pd = 0;
    if SC_PARENT[P_SCOPE] >= 0 { pd = SC_ENV_DEPTH[SC_PARENT[P_SCOPE]]; }
    SC_ENV_DEPTH[P_SCOPE] = pd + 1;
}

def scope_pop(iso: isolate.Isolate, emit_pop: bool) noalloc -> void {
    if P_SCOPE <= 0 { return; }
    if emit_pop && SC_ENV_ACTIVE[P_SCOPE] != 0 {
        emit(iso, OP_POP_ENV, 0, 0, 0, 0, cur_line(iso), cur_col(iso));
    }
    P_SCOPE--;
}

def is_arguments_slice(iso: isolate.Isolate, start: long, n: long) noalloc -> bool {
    if n != 9 { return false }
    if start < 0 { return start == -1 - 9000 }
    let word = "arguments";
    for i in 0..9 {
        if isolate.rd8(iso.src_base + start + i) != (word[i] as long) { return false }
    }
    true
}

def forbid_arguments_tok(iso: isolate.Isolate, idx: long) -> bool {
    if CLASS_ARG_FORBID <= 0 { return false }
    if lexer.tok_eq_str(iso, lexer.tok_start(iso, idx), lexer.tok_len(iso, idx), "arguments") {
        fail_at(iso, idx);
        return true
    }
    false
}

def add_var_to_scope(iso: isolate.Isolate, scope: long, start: long, n: long, flags: long) noalloc -> long {
    if PARSE_STRICT != 0 && start >= 0 && strict_reserved_binding(iso, start, n) {
        if !P_ERR {
            iso.last_status = isolate.STATUS_SYNTAX_ERR;
            P_ERR = true;
        }
        return -1
    }
    let base = SC_VAR_START[scope];
    let cnt = SC_VAR_COUNT[scope];
    for i in 0..cnt {
        if (V_FLAGS[base + i] & 4) == 0 {
            let same = false;
            if V_START[base + i] < 0 {
                if V_LEN[base + i] == 9 && is_arguments_slice(iso, start, n) { same = true; }
            } else if start < 0 {
                if n == 9 && is_arguments_slice(iso, V_START[base + i], V_LEN[base + i]) { same = true; }
            } else if eq_slice(iso, V_START[base + i], V_LEN[base + i], start, n) {
                same = true
            }
            if same {
                if DECL_CHECK {
                    let ef = V_FLAGS[base + i];
                    let new_lex = (flags & 16) != 0;
                    let old_lex = (ef & 16) != 0;
                    if (new_lex && old_lex) {
                        P_ERR = true; iso.last_status = isolate.STATUS_SYNTAX_ERR;
                        return -1
                    }
                    if new_lex != old_lex {
                        P_ERR = true; iso.last_status = isolate.STATUS_SYNTAX_ERR;
                        return -1
                    }
                }
                return i
            }
        }
    }
    if cnt >= isolate.ENV_SLOTS || V_TOP >= MAX_VARS {
        iso.last_status = isolate.STATUS_OOM;
        iso.last_pc = 1003;
        P_ERR = true;
        return -1
    }
    let idx = V_TOP;
    V_START[idx] = start;
    V_LEN[idx] = n;
    V_SLOT[idx] = cnt;
    V_SCOPE[idx] = scope;
    V_FLAGS[idx] = flags;
    V_TOP++;
    SC_VAR_COUNT[scope] = cnt + 1;
    cnt
}

def add_var(iso: isolate.Isolate, start: long, n: long, flags: long) noalloc -> long {
    add_var_to_scope(iso, P_SCOPE, start, n, flags)
}

def add_hidden_var(iso: isolate.Isolate, tag: long) noalloc -> long {
    let cnt = SC_VAR_COUNT[P_SCOPE];
    if cnt >= isolate.ENV_SLOTS || V_TOP >= MAX_VARS {
        iso.last_status = isolate.STATUS_OOM;
        iso.last_pc = 1003;
        P_ERR = true;
        return -1
    }
    let idx = V_TOP;
    V_START[idx] = -1 - tag;
    V_LEN[idx] = 0;
    V_SLOT[idx] = cnt;
    V_SCOPE[idx] = P_SCOPE;
    V_FLAGS[idx] = 4;
    V_TOP++;
    SC_VAR_COUNT[P_SCOPE] = cnt + 1;
    cnt
}

def scope_var_idx(scope: long, local_i: long) noalloc -> long { SC_VAR_START[scope] + local_i }

def vars_hops(from_scope: long, var_scope: long) noalloc -> long {
    let hops = 0;
    let s = from_scope;
    while s > var_scope && s >= 0 {
        if SC_ENV_ACTIVE[s] != 0 { hops++; }
        s = SC_PARENT[s];
    }
    hops
}

def lookup_in_scope(iso: isolate.Isolate, scope: long, start: long, n: long) noalloc -> long {
    let base = SC_VAR_START[scope];
    let cnt = SC_VAR_COUNT[scope];
    let i = cnt - 1;
    while i >= 0 {
        let idx = base + i;
        if (V_FLAGS[idx] & 4) == 0 {
            if V_START[idx] < 0 {
                if V_LEN[idx] == 9 && is_arguments_slice(iso, start, n) { return idx }
            } else if eq_slice(iso, V_START[idx], V_LEN[idx], start, n) { return idx }
        }
        i--;
    }
    return -1
}

def resolve_var(iso: isolate.Isolate, start: long, n: long) noalloc -> void {
    let s = P_SCOPE;
    while s >= 0 {
        let idx = lookup_in_scope(iso, s, start, n);
        if idx >= 0 {
            RES_FOUND = true;
            RES_GLOBAL = false;
            RES_HOPS = vars_hops(P_SCOPE, V_SCOPE[idx]);
            RES_SLOT = V_SLOT[idx];
            RES_CONST = (V_FLAGS[idx] & 1) != 0;
            RES_GLOBAL_VAR = (V_SCOPE[idx] == 0 && (V_FLAGS[idx] & 16) == 0 && (V_FLAGS[idx] & 4) == 0);
            return
        }
        s = SC_PARENT[s];
    }
    RES_FOUND = false;
    RES_GLOBAL = true;
    RES_HOPS = 0;
    RES_SLOT = 0;
    RES_CONST = false;
    RES_GLOBAL_VAR = false;
}

def in_any_function_scope() noalloc -> bool {
    let sc = P_SCOPE;
    while sc >= 0 {
        if SC_KIND[sc] == SK_FUNCTION { return true }
        sc = SC_PARENT[sc];
    }
    false
}

def find_this_function_scope() noalloc -> long {
    let s = P_SCOPE;
    while s >= 0 {
        if SC_KIND[s] == SK_FUNCTION {
            if (SC_FLAGS[s] & 4) == 0 { return s } // not arrow
        }
        s = SC_PARENT[s];
    }
    return -1
}

// --- Compiler temp helpers (stack discipline: result in top temp) ---
def t_alloc(iso: isolate.Isolate) noalloc -> long {
    if TEMP_TOP > TEMP_MAX_REG {
        iso.last_status = isolate.STATUS_OOM;
        iso.last_pc = 1002 + TEMP_TOP;
        iso.last_line = P_SCOPE;
        P_ERR = true;
        return 1
    }
    let r = TEMP_TOP;
    TEMP_TOP++;
    r
}

def t_const(iso: isolate.Isolate, v: long, ln: long, cl: long) noalloc -> long {
    let cid = isolate.add_const(iso, v);
    if cid < 0 { P_ERR = true; return 1 }
    let r = t_alloc(iso);
    emit(iso, OP_LOAD_CONST, r, 0, 0, cid, ln, cl);
    r
}

def t_int(iso: isolate.Isolate, v: long, ln: long, cl: long) noalloc -> long {
    let r = t_alloc(iso);
    emit(iso, OP_MOVI, r, 0, 0, v, ln, cl);
    r
}

def t_undefined(iso: isolate.Isolate, ln: long, cl: long) noalloc -> long {
    let r = t_alloc(iso);
    emit(iso, OP_UNDEF, r, 0, 0, 0, ln, cl);
    r
}

// Collapse temp stack so that a result in res_reg becomes top at base_reg+1.
def t_collapse(iso: isolate.Isolate, base_reg: long, res_reg: long, ln: long, cl: long) noalloc -> long {
    if res_reg != base_reg {
        emit(iso, OP_MOV, base_reg, res_reg, 0, 0, ln, cl);
    }
    TEMP_TOP = base_reg + 1;
    base_reg
}

// --- String literal / template escape decoding ---
def sbuf_reset() noalloc -> void { SBUF_LEN = 0 }
def sbuf_put(b: long) noalloc -> void {
    if SBUF_LEN < 4096 { SBUF[SBUF_LEN] = b as byte; SBUF_LEN++; }
}
def sbuf_put_utf8(cp: long) noalloc -> void {
    if cp < 0 { cp = 0xfffd; }
    if cp < 0x80 { sbuf_put(cp); }
    else if cp < 0x800 {
        sbuf_put(0xc0 | (cp >> 6));
        sbuf_put(0x80 | (cp & 0x3f));
    } else if cp < 0x10000 {
        sbuf_put(0xe0 | (cp >> 12));
        sbuf_put(0x80 | ((cp >> 6) & 0x3f));
        sbuf_put(0x80 | (cp & 0x3f));
    } else if cp <= 0x10ffff {
        sbuf_put(0xf0 | (cp >> 18));
        sbuf_put(0x80 | ((cp >> 12) & 0x3f));
        sbuf_put(0x80 | ((cp >> 6) & 0x3f));
        sbuf_put(0x80 | (cp & 0x3f));
    } else { sbuf_put_utf8(0xfffd); }
}
def hdigit(c: long) noalloc -> long {
    if c >= 48 && c <= 57 { return c - 48 }
    if c >= 65 && c <= 70 { return c - 55 }
    if c >= 97 && c <= 102 { return c - 87 }
    return -1
}

// Decode raw JS string/template bytes [start, start+len) into SBUF and allocate.
def alloc_decoded_string(iso: isolate.Isolate, start: long, n: long, template_mode: bool, raw_mode: bool) noalloc -> long {
    sbuf_reset();
    let i = start;
    let e = start + n;
    while i < e {
        let c = isolate.rd8(iso.src_base + i);
        if c == 13 {
            // CRLF and CR normalize to LF in both cooked and raw templates
            if i + 1 < e && isolate.rd8(iso.src_base + i + 1) == 10 { i++; }
            sbuf_put(10);
            i++;
            continue;
        }
        if c != 92 || raw_mode {
            sbuf_put(c);
            i++;
            continue;
        }
        // Escape sequence
        i++;
        if i >= e { break; }
        let d = isolate.rd8(iso.src_base + i);
        if d == 110 { sbuf_put(10); i++; }
        else if d == 114 { sbuf_put(13); i++; }
        else if d == 116 { sbuf_put(9); i++; }
        else if d == 98 { sbuf_put(8); i++; }
        else if d == 102 { sbuf_put(12); i++; }
        else if d == 118 { sbuf_put(11); i++; }
        else if d == 48 {
            // \0 not followed by digit
            sbuf_put(0); i++;
        } else if d == 120 {
            if i + 2 < e {
                let h1 = hdigit(isolate.rd8(iso.src_base + i + 1));
                let h2 = hdigit(isolate.rd8(iso.src_base + i + 2));
                if h1 >= 0 && h2 >= 0 { sbuf_put_utf8(h1 * 16 + h2); i += 3; }
                else { sbuf_put(120); i++; }
            } else { sbuf_put(120); i++; }
        } else if d == 117 {
            if i + 1 < e && isolate.rd8(iso.src_base + i + 1) == 123 {
                let j = i + 2;
                let cp = 0;
                while j < e && isolate.rd8(iso.src_base + j) != 125 {
                    let h = hdigit(isolate.rd8(iso.src_base + j));
                    if h < 0 { break; }
                    cp = cp * 16 + h;
                    j++;
                }
                if j < e && isolate.rd8(iso.src_base + j) == 125 { sbuf_put_utf8(cp); i = j + 1; }
                else { sbuf_put(117); i++; }
            } else if i + 4 < e {
                let h1 = hdigit(isolate.rd8(iso.src_base + i + 1));
                let h2 = hdigit(isolate.rd8(iso.src_base + i + 2));
                let h3 = hdigit(isolate.rd8(iso.src_base + i + 3));
                let h4 = hdigit(isolate.rd8(iso.src_base + i + 4));
                if h1 >= 0 && h2 >= 0 && h3 >= 0 && h4 >= 0 {
                    let cu = h1 * 4096 + h2 * 256 + h3 * 16 + h4;
                    i += 5;
                    // Combine surrogate pair in cooked source strings.
                    if cu >= 0xd800 && cu <= 0xdbff && i + 5 < e && isolate.rd8(iso.src_base + i) == 92 && isolate.rd8(iso.src_base + i + 1) == 117 {
                        let g1 = hdigit(isolate.rd8(iso.src_base + i + 2));
                        let g2 = hdigit(isolate.rd8(iso.src_base + i + 3));
                        let g3 = hdigit(isolate.rd8(iso.src_base + i + 4));
                        let g4 = hdigit(isolate.rd8(iso.src_base + i + 5));
                        if g1 >= 0 && g2 >= 0 && g3 >= 0 && g4 >= 0 {
                            let lo = g1 * 4096 + g2 * 256 + g3 * 16 + g4;
                            if lo >= 0xdc00 && lo <= 0xdfff {
                                let cp = 0x10000 + ((cu - 0xd800) << 10) + (lo - 0xdc00);
                                sbuf_put_utf8(cp);
                                i += 6;
                                continue;
                            }
                        }
                    }
                    sbuf_put_utf8(cu);
                } else { sbuf_put(117); i++; }
            } else { sbuf_put(117); i++; }
        } else if d == 10 {
            // line continuation
            i++;
        } else if d == 13 {
            if i + 1 < e && isolate.rd8(iso.src_base + i + 1) == 10 { i += 2; } else { i++; }
        } else {
            sbuf_put(d); i++;
        }
    }
    isolate.alloc_str_bytes(iso, ptr_addr(&SBUF[0]), SBUF_LEN, true)
}

def string_token_value(iso: isolate.Isolate, tok_idx: long, immortal: bool) noalloc -> long {
    let st = lexer.tok_start(iso, tok_idx);
    let n = lexer.tok_len(iso, tok_idx);
    let sh = alloc_decoded_string(iso, st, n, false, false);
    if sh == 0 { return 0 }
    if !immortal {
        // alloc_decoded_string used immortal; clone into a non-immortal value if requested
        let sh2 = isolate.alloc_str_raw(iso, isolate.str_data_addr(iso, sh), isolate.str_byte_len(iso, sh), false);
        isolate.release_str(iso, sh);
        return sh2
    }
    sh
}

def sbuf_contains_us() noalloc -> void {
    // compact '_' out of SBUF in place
    let w = 0;
    for i in 0..SBUF_LEN {
        if SBUF[i] != 95 as byte { SBUF[w] = SBUF[i]; w++; }
    }
    SBUF_LEN = w;
}

def numeric_token_jsvalue(iso: isolate.Isolate, tok_idx: long) noalloc -> long {
    let k = lexer.tok_kind(iso, tok_idx);
    let st = lexer.tok_start(iso, tok_idx);
    let n = lexer.tok_len(iso, tok_idx);
    if k == lexer.TK_FLOAT {
        sbuf_reset();
        for i in 0..n {
            let c = isolate.rd8(iso.src_base + st + i);
            if c != 95 { sbuf_put(c); }
        }
        let f = ops.parse_decimal_range(ptr_addr(&SBUF[0]), SBUF_LEN, 0, SBUF_LEN);
        return value.js_number(f)
    }
    if k == lexer.TK_BIGINT {
        // Parse the numeric prefix into a double for now (full BigInt uses bigint slab).
        sbuf_reset();
        for i in 0..n {
            let c = isolate.rd8(iso.src_base + st + i);
            if c != 95 && c != 110 { sbuf_put(c); }
        }
        let f = ops.parse_decimal_range(ptr_addr(&SBUF[0]), SBUF_LEN, 0, SBUF_LEN);
        return value.js_number(f)
    }
    // TK_INT
    let val = lexer.tok_val(iso, tok_idx);
    if val >= 0 && val <= 9007199254740991 { return value.js_from_int(val) }
    // Big integer/radix literal: parse raw text into a double.
    sbuf_reset();
    for i in 0..n {
        let c = isolate.rd8(iso.src_base + st + i);
        if c != 95 { sbuf_put(c); }
    }
    if SBUF_LEN >= 2 && SBUF[0] == 48 as byte && (SBUF[1] == 120 as byte || SBUF[1] == 98 as byte || SBUF[1] == 111 as byte) {
        let base = SBUF[1] == 120 as byte ? 16 : (SBUF[1] == 98 as byte ? 2 : 8);
        let acc = 0.0;
        for i in 2..SBUF_LEN {
            let h = hdigit(SBUF[i] as long);
            if h >= 0 { acc = acc * (base as float) + (h as float); }
        }
        return value.js_number(acc)
    }
    let f = ops.parse_decimal_range(ptr_addr(&SBUF[0]), SBUF_LEN, 0, SBUF_LEN);
    value.js_number(f)
}

// --- Token skipping and binding-pattern pre-scan ---
def skip_balanced(iso: isolate.Isolate, idx: long, open_k: long, close_k: long) noalloc -> long {
    if tk(iso, idx) != open_k { return idx }
    let depth = 0;
    let i = idx;
    while i < iso.tok_len {
        let k = tk(iso, i);
        if k == open_k { depth++; }
        else if k == close_k {
            depth--;
            if depth == 0 { return i + 1 }
        }
        i++;
    }
    i
}

// Skip an expression while tracking nesting; stops at a depth-0 token in {s1,s2,s3,s4}.
def skip_expr_to(iso: isolate.Isolate, idx: long, s1: long, s2: long, s3: long, s4: long) noalloc -> long {
    let i = idx;
    let dp = 0;
    let db = 0;
    let dc = 0;
    while i < iso.tok_len {
        let k = tk(iso, i);
        if dp == 0 && db == 0 && dc == 0 && (k == s1 || k == s2 || k == s3 || k == s4) { return i }
        if k == lexer.TK_LPAREN { dp++; }
        else if k == lexer.TK_RPAREN { if dp > 0 { dp--; } else if s1 == lexer.TK_RPAREN { return i } }
        else if k == lexer.TK_LBRACKET { db++; }
        else if k == lexer.TK_RBRACKET { if db > 0 { db--; } else if s1 == lexer.TK_RBRACKET { return i } }
        else if k == lexer.TK_LBRACE { dc++; }
        else if k == lexer.TK_RBRACE { if dc > 0 { dc--; } else if s1 == lexer.TK_RBRACE { return i } }
        else if k == lexer.TK_EOF { return i }
        i++;
    }
    i
}

// Pre-scan a binding pattern and add its bound names to target_scope.
def scan_pattern(iso: isolate.Isolate, idx: long, target_scope: long, flags: long) noalloc -> long {
    if idx >= iso.tok_len { return idx }
    let k = tk(iso, idx);
    if is_binding_ident_tk(k) {
        if binding_token_forbidden(iso, idx) { fail_syntax(iso); return idx + 1 }
        add_var_to_scope(iso, target_scope, lexer.tok_start(iso, idx), lexer.tok_len(iso, idx), flags);
        return idx + 1
    }
    if k == lexer.TK_LBRACKET {
        let i = idx + 1;
        while i < iso.tok_len && tk(iso, i) != lexer.TK_RBRACKET {
            if tk(iso, i) == lexer.TK_COMMA { i++; continue; }
            if tk(iso, i) == lexer.TK_ELLIPSIS { i++; }
            i = scan_pattern(iso, i, target_scope, flags);
            if tk(iso, i) == lexer.TK_EQ {
                i = skip_expr_to(iso, i + 1, lexer.TK_COMMA, lexer.TK_RBRACKET, lexer.TK_EOF, -1);
            }
            if tk(iso, i) == lexer.TK_COMMA { i++; }
        }
        if tk(iso, i) == lexer.TK_RBRACKET { i++; }
        return i
    }
    if k == lexer.TK_LBRACE {
        let i = idx + 1;
        while i < iso.tok_len && tk(iso, i) != lexer.TK_RBRACE {
            if tk(iso, i) == lexer.TK_COMMA { i++; continue; }
            if tk(iso, i) == lexer.TK_ELLIPSIS {
                i = scan_pattern(iso, i + 1, target_scope, flags);
                if tk(iso, i) == lexer.TK_COMMA { i++; }
                continue;
            }
            // property key
            if tk(iso, i) == lexer.TK_LBRACKET {
                i = skip_balanced(iso, i, lexer.TK_LBRACKET, lexer.TK_RBRACKET);
            } else if is_ident_name_tk(tk(iso, i)) || tk(iso, i) == lexer.TK_STR || tk(iso, i) == lexer.TK_INT {
                if tk(iso, i) == lexer.TK_STR {
                    i++;
                } else if tk(iso, i) == lexer.TK_LBRACKET {
                    i = skip_balanced(iso, i, lexer.TK_LBRACKET, lexer.TK_RBRACKET);
                } else {
                    // shorthand identifier only if followed by , } or =
                    let is_shorthand = is_binding_ident_tk(tk(iso, i));
                    if is_shorthand && tk(iso, i + 1) != lexer.TK_COLON {
                        if binding_token_forbidden(iso, i) { fail_syntax(iso); }
                        add_var_to_scope(iso, target_scope, lexer.tok_start(iso, i), lexer.tok_len(iso, i), flags);
                    }
                    i++;
                }
            } else { i++; continue; }
            if tk(iso, i) == lexer.TK_COLON {
                i = scan_pattern(iso, i + 1, target_scope, flags);
            }
            if tk(iso, i) == lexer.TK_EQ {
                i = skip_expr_to(iso, i + 1, lexer.TK_COMMA, lexer.TK_RBRACE, lexer.TK_EOF, -1);
            }
            if tk(iso, i) == lexer.TK_COMMA { i++; }
        }
        if tk(iso, i) == lexer.TK_RBRACE { i++; }
        return i
    }
    return idx
}

// Skip a function/class body or arrow body when pre-scanning for var/functions.
def skip_function_tokens(iso: isolate.Isolate, idx: long) noalloc -> long {
    // idx points at `function` or `async` (async function) or `class`
    let i = idx;
    if tk(iso, i) == lexer.TK_ASYNC { i++; }
    let k = tk(iso, i);
    if k == lexer.TK_FUNCTION { i++; }
    if tk(iso, i) == lexer.TK_STAR { i++; }
    if i < iso.tok_len && is_binding_ident_tk(tk(iso, i)) { i++; }
    if tk(iso, i) == lexer.TK_LPAREN { i = skip_balanced(iso, i, lexer.TK_LPAREN, lexer.TK_RPAREN); }
    if tk(iso, i) == lexer.TK_LBRACE { i = skip_balanced(iso, i, lexer.TK_LBRACE, lexer.TK_RBRACE); }
    i
}

// Collect function-wide var declarations (recursing blocks, skipping nested functions).
def scan_vars_in_range(iso: isolate.Isolate, start: long, end: long, target_scope: long) noalloc -> void {
    let i = start;
    while i < end && i < iso.tok_len {
        let k = tk(iso, i);
        if k == lexer.TK_FUNCTION || (k == lexer.TK_ASYNC && tk(iso, i + 1) == lexer.TK_FUNCTION) {
            i = skip_function_tokens(iso, i);
            continue;
        }
        if k == lexer.TK_CLASS {
            let j = i + 1;
            if j < end && is_binding_ident_tk(tk(iso, j)) { j++; }
            if tk(iso, j) == lexer.TK_EXTENDS {
                j++;
                j = skip_expr_to(iso, j, lexer.TK_LBRACE, lexer.TK_EOF, -1, -1);
            }
            if tk(iso, j) == lexer.TK_LBRACE { j = skip_balanced(iso, j, lexer.TK_LBRACE, lexer.TK_RBRACE); }
            i = j;
            continue;
        }
        if k == lexer.TK_ARROW {
            if tk(iso, i + 1) == lexer.TK_LBRACE {
                i = skip_balanced(iso, i + 1, lexer.TK_LBRACE, lexer.TK_RBRACE);
                continue;
            }
        }
        if k == lexer.TK_VAR {
            let j = i + 1;
            let done = false;
            while !done && j < end && j < iso.tok_len {
                if tk(iso, j) == lexer.TK_LBRACE || tk(iso, j) == lexer.TK_LBRACKET {
                    j = scan_pattern(iso, j, target_scope, 0);
                } else if is_binding_ident_tk(tk(iso, j)) {
                    add_var_to_scope(iso, target_scope, lexer.tok_start(iso, j), lexer.tok_len(iso, j), 0);
                    j++;
                } else { break; }
                if tk(iso, j) == lexer.TK_EQ {
                    j = skip_expr_to(iso, j + 1, lexer.TK_COMMA, lexer.TK_SEMI, lexer.TK_RPAREN, lexer.TK_IN);
                }
                if tk(iso, j) == lexer.TK_COMMA { j++; }
                else { done = true; }
            }
            i = j;
            continue;
        }
        i++;
    }
}

def add_hoisted_fn(iso: isolate.Isolate, scope: long, tok_idx: long) noalloc -> void {
    if H_TOP >= MAX_HOIST { P_ERR = true; return; }
    H_TOK[H_TOP] = tok_idx;
    H_TOP++;
    H_TOK_COUNT[scope] = H_TOK_COUNT[scope] + 1;
}

// Pre-scan declarations directly inside a block/function body at brace depth 0.
// idx points just after the opening '{'; end is index of matching '}'.
def scan_block_decls(iso: isolate.Isolate, start: long, end: long, target_scope: long, collect_vars: bool) noalloc -> void {
    let prev_decl_check = DECL_CHECK;
    DECL_CHECK = true;
    if collect_vars {
        scan_vars_in_range(iso, start, end, target_scope);
    }
    let i = start;
    let dp = 0;
    let db = 0;
    let dc = 0;
    let prev_boundary = true; // start of block
    while i < end && i < iso.tok_len {
        let k = tk(iso, i);
        if k == lexer.TK_EXPORT {
            i++;
            if i < end && tk(iso, i) == lexer.TK_DEFAULT { i++; prev_boundary = false; continue; }
            prev_boundary = true;
            continue;
        }
        if k == lexer.TK_FUNCTION || (k == lexer.TK_ASYNC && tk(iso, i + 1) == lexer.TK_FUNCTION) {
            let top = dp == 0 && db == 0 && dc == 0;
            if top && prev_boundary {
                let fstart = i;
                let fi = i;
                if tk(iso, fi) == lexer.TK_ASYNC { fi++; }
                fi++; // function
                if tk(iso, fi) == lexer.TK_STAR { fi++; }
                if fi < end && is_binding_ident_tk(tk(iso, fi)) {
                    add_var_to_scope(iso, target_scope, lexer.tok_start(iso, fi), lexer.tok_len(iso, fi), 2);
                    add_hoisted_fn(iso, target_scope, fstart);
                }
            }
            i = skip_function_tokens(iso, i);
            prev_boundary = true;
            continue;
        }
        if k == lexer.TK_CLASS {
            let top = dp == 0 && db == 0 && dc == 0;
            if top && prev_boundary && i + 1 < end && is_binding_ident_tk(tk(iso, i + 1)) {
                add_var_to_scope(iso, target_scope, lexer.tok_start(iso, i + 1), lexer.tok_len(iso, i + 1), 16);
            }
            // skip class body
            let j = i + 1;
            while j < end && tk(iso, j) != lexer.TK_LBRACE && tk(iso, j) != lexer.TK_SEMI { j++; }
            if tk(iso, j) == lexer.TK_LBRACE { j = skip_balanced(iso, j, lexer.TK_LBRACE, lexer.TK_RBRACE); }
            i = j;
            prev_boundary = true;
            continue;
        }
        if (k == lexer.TK_LET || k == lexer.TK_CONST) && dp == 0 && db == 0 && dc == 0 && prev_boundary {
            let is_const = k == lexer.TK_CONST;
            let j = i + 1;
            let done = false;
            while !done && j < end && j < iso.tok_len {
                j = scan_pattern(iso, j, target_scope, is_const ? 17 : 16);
                if tk(iso, j) == lexer.TK_EQ {
                    j = skip_expr_to(iso, j + 1, lexer.TK_COMMA, lexer.TK_SEMI, lexer.TK_RBRACE, lexer.TK_EOF);
                }
                if tk(iso, j) == lexer.TK_COMMA { j++; }
                else { done = true; }
            }
            i = j;
            prev_boundary = true;
            continue;
        }
        if k == lexer.TK_LPAREN { dp++; prev_boundary = false; i++; continue; }
        if k == lexer.TK_RPAREN { if dp > 0 { dp--; } prev_boundary = false; i++; continue; }
        if k == lexer.TK_LBRACKET { db++; prev_boundary = false; i++; continue; }
        if k == lexer.TK_RBRACKET { if db > 0 { db--; } prev_boundary = false; i++; continue; }
        if k == lexer.TK_LBRACE { dc++; prev_boundary = true; i++; continue; }
        if k == lexer.TK_RBRACE { if dc > 0 { dc--; } prev_boundary = true; i++; continue; }
        if k == lexer.TK_SEMI { prev_boundary = true; i++; continue; }
        if k == lexer.TK_ARROW {
            prev_boundary = true;
            i++;
            if tk(iso, i) == lexer.TK_LBRACE {
                i = skip_balanced(iso, i, lexer.TK_LBRACE, lexer.TK_RBRACE);
                prev_boundary = true;
            }
            continue;
        }
        // Any other token means we're inside an expression/statement.
        prev_boundary = false;
        i++;
    }
    DECL_CHECK = prev_decl_check;
}

// --- Expression compiler ---

let EXPR_NO_CALL = 0;

def intern_key_text(iso: isolate.Isolate, start: long, n: long) noalloc -> long {
    isolate.intern_atom(iso, start, n)
}

def intern_key_string_token(iso: isolate.Isolate, idx: long) noalloc -> long {
    let st = lexer.tok_start(iso, idx);
    let n = lexer.tok_len(iso, idx);
    let sh = alloc_decoded_string(iso, st, n, false, false);
    if sh == 0 { return -1 }
    let key = isolate.key_from_string_handle(iso, sh);
    isolate.release_str(iso, sh);
    key
}

def intern_key_numeric_token(iso: isolate.Isolate, idx: long) noalloc -> long {
    let v = numeric_token_jsvalue(iso, idx);
    let sh = ops.format_number_to_slab(iso, v);
    if sh == 0 { return -1 }
    let key = isolate.key_from_string_handle(iso, sh);
    isolate.release_str(iso, sh);
    key
}

def key_from_property_token(iso: isolate.Isolate, idx: long) noalloc -> long {
    let k = lexer.tok_kind(iso, idx);
    if is_ident_name_tk(k) {
        return intern_key_text(iso, lexer.tok_start(iso, idx), lexer.tok_len(iso, idx))
    }
    if k == lexer.TK_STR { return intern_key_string_token(iso, idx) }
    if k == lexer.TK_INT || k == lexer.TK_FLOAT { return intern_key_numeric_token(iso, idx) }
    if k == lexer.TK_PRIVATE {
        return intern_key_text(iso, lexer.tok_start(iso, idx), lexer.tok_len(iso, idx))
    }
    return -1
}

// Compile a variable read for an identifier token at idx; leaves result in a new temp.
def emit_load_var(iso: isolate.Isolate, idx: long, soft_global: bool, ln: long, cl: long) noalloc -> long {
    if forbid_arguments_tok(iso, idx) { return 1 }
    let st = lexer.tok_start(iso, idx);
    let n = lexer.tok_len(iso, idx);
    if PARSE_WITH_DEPTH > 0 {
        let atom = isolate.intern_atom(iso, st, n);
        if atom < 0 { P_ERR = true; return 1 }
        let r = t_alloc(iso);
        let found_r = t_alloc(iso);
        emit(iso, OP_WITH_LOOKUP, found_r, r, 0, atom, ln, cl);
        let j_hit = emit(iso, OP_JNZ, 0, found_r, 0, 0, ln, cl);
        resolve_var(iso, st, n);
        if RES_FOUND {
            emit(iso, OP_LOAD_ENV, r, RES_HOPS, RES_SLOT, 0, ln, cl);
        } else {
            emit(iso, soft_global ? OP_LOAD_GLOBAL_SOFT : OP_LOAD_GLOBAL, r, 0, 0, atom, ln, cl);
        }
        patch_imm(iso, j_hit, iso.bc_len);
        TEMP_TOP = r + 1;
        return r
    }
    resolve_var(iso, st, n);
    if RES_FOUND {
        let r = t_alloc(iso);
        emit(iso, OP_LOAD_ENV, r, RES_HOPS, RES_SLOT, 0, ln, cl);
        return r
    }
    let atom = isolate.intern_atom(iso, st, n);
    if atom < 0 { P_ERR = true; return 1 }
    let r = t_alloc(iso);
    emit(iso, soft_global ? OP_LOAD_GLOBAL_SOFT : OP_LOAD_GLOBAL, r, 0, 0, atom, ln, cl);
    r
}

// Store a value in register val_r into the binding identified by an identifier token.
// init_mode=true means this is a declaration initializer (TDZ allowed).
def emit_store_var(iso: isolate.Isolate, idx: long, val_r: long, init_mode: bool, ln: long, cl: long) noalloc -> void {
    if !init_mode && forbid_arguments_tok(iso, idx) { return }
    let st = lexer.tok_start(iso, idx);
    let n = lexer.tok_len(iso, idx);
    if !init_mode && PARSE_STRICT != 0 && strict_reserved_binding(iso, st, n) {
        fail_at(iso, idx);
        return
    }
    let j_with_store = -1;
    let saved_sv_top = TEMP_TOP;
    if !init_mode && PARSE_WITH_DEPTH > 0 {
        let watom = isolate.intern_atom(iso, st, n);
        if watom >= 0 {
            let found_r = t_alloc(iso);
            emit(iso, OP_WITH_STORE, found_r, val_r, 0, watom, ln, cl);
            j_with_store = emit(iso, OP_JNZ, 0, found_r, 0, 0, ln, cl);
            TEMP_TOP = saved_sv_top;
        }
    }
    resolve_var(iso, st, n);
    if RES_FOUND {
        if RES_CONST && !init_mode {
            emit_const_assign_error(iso, val_r, ln, cl);
        } else if init_mode {
            emit(iso, OP_INIT_BIND, val_r, RES_HOPS, RES_SLOT, 0, ln, cl);
            if RES_GLOBAL_VAR {
                let ga = isolate.intern_atom(iso, st, n);
                if ga >= 0 { emit(iso, OP_SET_GLOBAL, val_r, 0, 0, ga, ln, cl); }
            }
        } else {
            emit(iso, OP_STORE_ENV, val_r, RES_HOPS, RES_SLOT, 0, ln, cl);
            if RES_GLOBAL_VAR {
                let ga = isolate.intern_atom(iso, st, n);
                if ga >= 0 { emit(iso, OP_SET_GLOBAL, val_r, 0, 0, ga, ln, cl); }
            }
        }
        if j_with_store >= 0 { patch_imm(iso, j_with_store, iso.bc_len); }
        return;
    }
    let atom = isolate.intern_atom(iso, st, n);
    if atom < 0 { P_ERR = true; return; }
    if init_mode {
        emit(iso, OP_SET_GLOBAL, val_r, 0, 0, atom, ln, cl);
    } else {
        emit(iso, OP_STORE_ENV, val_r, 0, 0, 0, ln, cl); // unreachable; replaced below
        // Undo and emit proper global store (kept simple by truncating last instruction).
        iso.bc_len--;
        emit(iso, OP_SET_GLOBAL, val_r, 0, 0, atom, ln, cl);
    }
    if j_with_store >= 0 { patch_imm(iso, j_with_store, iso.bc_len); }
}

def emit_const_assign_error(iso: isolate.Isolate, val_r: long, ln: long, cl: long) noalloc -> void {
    let msg = isolate.alloc_str_from_y(iso, "Assignment to constant variable", true);
    let cid = isolate.add_const(iso, msg);
    if cid < 0 { P_ERR = true; return; }
    let mreg = t_alloc(iso);
    emit(iso, OP_LOAD_CONST, mreg, 0, 0, cid, ln, cl);
    emit(iso, OP_THROW_ERR, 0, mreg, 0, 1, ln, cl);
    TEMP_TOP--;
}

def emit_global_assign(iso: isolate.Isolate, reg: long, atom: long, ln: long, cl: long) noalloc -> void {
    if PARSE_STRICT != 0 { emit(iso, OP_SET_GLOBAL_STRICT, reg, 0, 0, atom, ln, cl); }
    else { emit(iso, OP_SET_GLOBAL, reg, 0, 0, atom, ln, cl); }
}

def emit_assign_var(iso: isolate.Isolate, idx: long, rhs_compile: bool, ln: long, cl: long) noalloc -> long {
    if forbid_arguments_tok(iso, idx) { return 1 }
    let st = lexer.tok_start(iso, idx);
    let n = lexer.tok_len(iso, idx);
    if PARSE_STRICT != 0 && strict_reserved_binding(iso, st, n) {
        fail_at(iso, idx);
        return 1
    }
    resolve_var(iso, st, n);
    let found = RES_FOUND;
    let hops = RES_HOPS;
    let slot = RES_SLOT;
    let is_const = RES_CONST;
    let is_gvar = RES_GLOBAL_VAR;
    let atom = -1;
    if !found { atom = isolate.intern_atom(iso, st, n); }
    P_POS++; // consume identifier
    let op = cur(iso);
    P_POS++;
    if op == lexer.TK_EQ {
        let rhs = parse_assign(iso);
        if PARSE_WITH_DEPTH > 0 {
            let watom = isolate.intern_atom(iso, st, n);
            let found_r = t_alloc(iso);
            emit(iso, OP_WITH_STORE, found_r, rhs, 0, watom, ln, cl);
            let j_hit = emit(iso, OP_JNZ, 0, found_r, 0, 0, ln, cl);
            TEMP_TOP = found_r;
            if is_const { emit_const_assign_error(iso, rhs, ln, cl); }
            else if found { emit(iso, OP_STORE_ENV, rhs, hops, slot, 0, ln, cl); }
            else { emit_global_assign(iso, rhs, atom, ln, cl); }
            patch_imm(iso, j_hit, iso.bc_len);
            return rhs
        }
        if is_const { emit_const_assign_error(iso, rhs, ln, cl); return rhs }
        if found {
            emit(iso, OP_STORE_ENV, rhs, hops, slot, 0, ln, cl);
            if is_gvar {
                let ga = isolate.intern_atom(iso, st, n);
                if ga >= 0 { emit(iso, OP_SET_GLOBAL, rhs, 0, 0, ga, ln, cl); }
            }
        } else { emit_global_assign(iso, rhs, atom, ln, cl); }
        return rhs
    }
    if op == lexer.TK_ANDANDEQ || op == lexer.TK_OROREQ || op == lexer.TK_NULLISHEQ {
        let old = t_alloc(iso);
        if found { emit(iso, OP_LOAD_ENV, old, hops, slot, 0, ln, cl); }
        else { emit(iso, OP_LOAD_GLOBAL, old, 0, 0, atom, ln, cl); }
        if op == lexer.TK_ANDANDEQ {
            let j = emit(iso, OP_JZ, 0, old, 0, 0, ln, cl);
            let rhs = parse_assign(iso);
            if is_const { emit_const_assign_error(iso, rhs, ln, cl); }
            else if found { emit(iso, OP_STORE_ENV, rhs, hops, slot, 0, ln, cl); }
            else { emit_global_assign(iso, rhs, atom, ln, cl); }
            emit(iso, OP_MOV, old, rhs, 0, 0, ln, cl);
            patch_imm(iso, j, iso.bc_len);
            TEMP_TOP = old + 1;
            return old
        }
        if op == lexer.TK_OROREQ {
            let j = emit(iso, OP_JNZ, 0, old, 0, 0, ln, cl);
            let rhs = parse_assign(iso);
            if is_const { emit_const_assign_error(iso, rhs, ln, cl); }
            else if found { emit(iso, OP_STORE_ENV, rhs, hops, slot, 0, ln, cl); }
            else { emit_global_assign(iso, rhs, atom, ln, cl); }
            emit(iso, OP_MOV, old, rhs, 0, 0, ln, cl);
            patch_imm(iso, j, iso.bc_len);
            TEMP_TOP = old + 1;
            return old
        }
        // ??=
        let j = emit(iso, OP_JNNULLISH, 0, old, 0, 0, ln, cl);
        let rhs = parse_assign(iso);
        if is_const { emit_const_assign_error(iso, rhs, ln, cl); }
        else if found { emit(iso, OP_STORE_ENV, rhs, hops, slot, 0, ln, cl); }
        else { emit_global_assign(iso, rhs, atom, ln, cl); }
        emit(iso, OP_MOV, old, rhs, 0, 0, ln, cl);
        patch_imm(iso, j, iso.bc_len);
        TEMP_TOP = old + 1;
        return old
    }
    // Compound arithmetic/bitwise assignment.
    let old = t_alloc(iso);
    if found { emit(iso, OP_LOAD_ENV, old, hops, slot, 0, ln, cl); }
    else { emit(iso, OP_LOAD_GLOBAL, old, 0, 0, atom, ln, cl); }
    let rhs = parse_assign(iso);
    let dst = old;
    if op == lexer.TK_PLUSEQ { emit(iso, OP_ADD, dst, old, rhs, 0, ln, cl); }
    else if op == lexer.TK_MINUSEQ { emit(iso, OP_SUB, dst, old, rhs, 0, ln, cl); }
    else if op == lexer.TK_STAREQ { emit(iso, OP_MUL, dst, old, rhs, 0, ln, cl); }
    else if op == lexer.TK_DIVEQ { emit(iso, OP_DIV, dst, old, rhs, 0, ln, cl); }
    else if op == lexer.TK_PERCENTEQ { emit(iso, OP_MOD, dst, old, rhs, 0, ln, cl); }
    else if op == lexer.TK_POWEQ { emit(iso, OP_POW, dst, old, rhs, 0, ln, cl); }
    else if op == lexer.TK_LSHIFTEQ { emit(iso, OP_SHL, dst, old, rhs, 0, ln, cl); }
    else if op == lexer.TK_RSHIFTEQ { emit(iso, OP_SHR, dst, old, rhs, 0, ln, cl); }
    else if op == lexer.TK_URSHIFTEQ { emit(iso, OP_USHR, dst, old, rhs, 0, ln, cl); }
    else if op == lexer.TK_AMPEQ { emit(iso, OP_BAND, dst, old, rhs, 0, ln, cl); }
    else if op == lexer.TK_PIPEEQ { emit(iso, OP_BOR, dst, old, rhs, 0, ln, cl); }
    else if op == lexer.TK_CARETEQ { emit(iso, OP_BXOR, dst, old, rhs, 0, ln, cl); }
    else { fail_syntax(iso); return old }
    if is_const { emit_const_assign_error(iso, dst, ln, cl); }
    else if found { emit(iso, OP_STORE_ENV, dst, hops, slot, 0, ln, cl); }
    else { emit_global_assign(iso, dst, atom, ln, cl); }
    TEMP_TOP = old + 1;
    old
}

def is_assign_op(k: long) noalloc -> bool {
    k == lexer.TK_EQ || k == lexer.TK_PLUSEQ || k == lexer.TK_MINUSEQ || k == lexer.TK_STAREQ
        || k == lexer.TK_DIVEQ || k == lexer.TK_PERCENTEQ || k == lexer.TK_POWEQ
        || k == lexer.TK_LSHIFTEQ || k == lexer.TK_RSHIFTEQ || k == lexer.TK_URSHIFTEQ
        || k == lexer.TK_AMPEQ || k == lexer.TK_PIPEEQ || k == lexer.TK_CARETEQ
        || k == lexer.TK_ANDANDEQ || k == lexer.TK_OROREQ || k == lexer.TK_NULLISHEQ
}

def reset_lv() noalloc -> void {
    LV_KIND = 0;
    LV_BASE_REG = 0;
    LV_OBJ_REG = 0;
    LV_KEY_REG = 0;
    LV_KEY_ATOM = 0;
    LV_GET_PC = -1;
    LV_READ_EMITTED = false;
}

// Parse an arrow function when P_POS is at 'async' or '(' or identifier; returns true if arrow parsed.
// Caller already verified the arrow shape.
def parse_arrow_function(iso: isolate.Isolate, is_async: bool, start_tok: long) noalloc -> void {
    // P_POS is at '(' or a single identifier, or 'async' token already consumed by caller.
    let outer_temp = TEMP_TOP;
    TEMP_TOP = 1;
    let ln = lexer.tok_line(iso, start_tok);
    let cl = lexer.tok_col(iso, start_tok);
    // Find the '=>' and body bounds.
    let params_start = P_POS;
    let body_tok = -1;
    if cur(iso) == lexer.TK_LPAREN {
        let after = skip_balanced(iso, P_POS, lexer.TK_LPAREN, lexer.TK_RPAREN);
        if tk(iso, after) != lexer.TK_ARROW { fail_syntax(iso); return; }
        body_tok = after + 1;
    } else if is_binding_ident_tk(cur(iso)) {
        params_start = P_POS;
        body_tok = P_POS + 1;
        if tk(iso, body_tok) != lexer.TK_ARROW { fail_syntax(iso); return; }
        body_tok++;
    } else {
        fail_syntax(iso);
        return;
    }
    // Parameter range [params_start, arrow_idx)
    let arrow_idx = body_tok - 1;
    let fn_id = alloc_fn_desc(iso, 0, 0);
    if P_ERR { return; }
    let jmp_skip = emit(iso, OP_JMP, 0, 0, 0, 0, ln, cl);
    let bc_start = iso.bc_len;
    scope_push(SK_FUNCTION);
    SC_FLAGS[P_SCOPE] = 4 | (is_async ? 2 : 0); // arrow
    let fn_scope = P_SCOPE;
    // Add arguments? Arrow has no own arguments; resolved from outer function.
    let body_end = -1;
    let expr_body = false;
    let own_dir = false;
    let strict_arrow = PARSE_STRICT != 0;
    if tk(iso, body_tok) == lexer.TK_LBRACE {
        body_end = skip_balanced(iso, body_tok, lexer.TK_LBRACE, lexer.TK_RBRACE) - 1;
        own_dir = has_use_strict_directive(iso, body_tok + 1, body_end);
        if own_dir { strict_arrow = true; }
    } else {
        expr_body = true;
    }
    let saved_strict_arrow = PARSE_STRICT;
    PARSE_STRICT = strict_arrow ? 1 : 0;
    if own_dir && !params_are_simple(iso, params_start) {
        fail_syntax(iso);
        PARSE_STRICT = saved_strict_arrow;
        TEMP_TOP = outer_temp;
        return
    }
    if strict_arrow && !expr_body {
        validate_strict_literals(iso, params_start, body_end + 1, true);
    }
    if P_ERR {
        PARSE_STRICT = saved_strict_arrow;
        TEMP_TOP = outer_temp;
        return
    }
    if params_rest_invalid(iso, params_start, arrow_idx) {
        fail_syntax(iso);
        PARSE_STRICT = saved_strict_arrow;
        TEMP_TOP = outer_temp;
        return
    }
    let prev_as = PARSE_IN_ASYNC;
    let prev_ge = PARSE_IN_GENERATOR;
    let prev_fa = PARSE_FORMAL_ASYNC;
    let prev_fg = PARSE_FORMAL_GEN;
    let prev_in_arrow = PARSE_IN_ARROW;
    let prev_with_ar = PARSE_WITH_DEPTH;
    PARSE_IN_ARROW = 1;
    PARSE_WITH_DEPTH = 0;
    PARSE_IN_ASYNC = is_async ? 1 : 0;
    PARSE_IN_GENERATOR = 0;
    PARSE_FORMAL_ASYNC = is_async ? 1 : prev_fa;
    PARSE_FORMAL_GEN = prev_fg;
    // Pre-scan params
    if cur(iso) == lexer.TK_LPAREN {
        let i = params_start + 1;
        while i < arrow_idx && tk(iso, i) != lexer.TK_RPAREN {
            if tk(iso, i) == lexer.TK_COMMA { i++; continue; }
            if tk(iso, i) == lexer.TK_ELLIPSIS { i++; }
            i = scan_pattern(iso, i, fn_scope, 8);
            if tk(iso, i) == lexer.TK_EQ { i = skip_expr_to(iso, i + 1, lexer.TK_COMMA, lexer.TK_RPAREN, lexer.TK_EOF, -1); }
            if tk(iso, i) == lexer.TK_COMMA { i++; }
        }
    } else {
        scan_pattern(iso, params_start, fn_scope, 8);
    }
    if !expr_body {
        scan_block_decls(iso, body_tok + 1, body_end, fn_scope, true);
    }
    if params_has_duplicate(iso, params_start, arrow_idx) || params_has_duplicate_deep(iso, params_start, arrow_idx) {
        fail_syntax(iso);
        PARSE_IN_ASYNC = prev_as;
        PARSE_IN_GENERATOR = prev_ge;
        PARSE_FORMAL_ASYNC = prev_fa;
        PARSE_FORMAL_GEN = prev_fg;
        PARSE_IN_ARROW = prev_in_arrow;
        PARSE_WITH_DEPTH = prev_with_ar;
        PARSE_STRICT = saved_strict_arrow;
        TEMP_TOP = outer_temp;
        return
    }
    // Create env and arguments array for parameters
    let args_slot = add_hidden_var(iso, 1001);
    scope_activate_env(iso);
    // Capture raw arguments first
    let ar = t_alloc(iso);
    emit(iso, OP_CREATE_ARGUMENTS, ar, 0, 0, 0, ln, cl);
    emit(iso, OP_INIT_BIND, ar, 0, args_slot, 0, ln, cl);
    TEMP_TOP = 1;
    if is_async { emit(iso, OP_ASYNC_ENTER, 0, 0, 0, 0, ln, cl); }
    emit_tdz_inits(iso, fn_scope, ln, cl);
    emit_param_tdz_inits(iso, fn_scope, ln, cl);
    if tk(iso, body_tok) == lexer.TK_LBRACE { emit_hoisted_fns(iso, fn_scope, ln, cl); }
    compile_params_from_range(iso, params_start, arrow_idx, args_slot, ln, cl);
    PARSE_FORMAL_ASYNC = 0;
    PARSE_FORMAL_GEN = 0;
    PARSE_IN_ASYNC = prev_as;
    PARSE_IN_GENERATOR = prev_ge;
    P_POS = body_tok;
    TEMP_TOP = 1;
    let saved_as = PARSE_IN_ASYNC;
    let saved_ge = PARSE_IN_GENERATOR;
    if expr_body {
        PARSE_IN_ASYNC = is_async ? 1 : 0;
        PARSE_IN_GENERATOR = 0;
        let r = parse_assign(iso);
        PARSE_IN_ASYNC = saved_as;
        PARSE_IN_GENERATOR = saved_ge;
        emit(iso, is_async ? OP_ASYNC_RET : OP_RET, 0, r, 0, 0, ln, cl);
        // Move P_POS to end of expression: find next depth-0 delimiter (comma, ), ;, ], }, template tail)
        let i = P_POS;
        let dp = 0; let db = 0; let dc = 0;
        while i < iso.tok_len {
            let k = tk(iso, i);
            if dp == 0 && db == 0 && dc == 0 {
                if k == lexer.TK_COMMA || k == lexer.TK_RPAREN || k == lexer.TK_SEMI || k == lexer.TK_RBRACKET
                    || k == lexer.TK_RBRACE || k == lexer.TK_TEMPLATE_MIDDLE || k == lexer.TK_TEMPLATE_TAIL || k == lexer.TK_EOF { break }
            }
            if k == lexer.TK_LPAREN { dp++; }
            else if k == lexer.TK_RPAREN && dp > 0 { dp--; }
            else if k == lexer.TK_LBRACKET { db++; }
            else if k == lexer.TK_RBRACKET && db > 0 { db--; }
            else if k == lexer.TK_LBRACE { dc++; }
            else if k == lexer.TK_RBRACE && dc > 0 { dc--; }
            i++;
        }
        P_POS = i;
    } else {
        P_POS = body_tok + 1;
        PARSE_IN_ASYNC = is_async ? 1 : 0;
        PARSE_IN_GENERATOR = 0;
        // Skip expression arrows? body declarations already scanned.
        while !P_ERR && cur(iso) != lexer.TK_RBRACE && cur(iso) != lexer.TK_EOF {
            parse_stmt(iso);
        }
        PARSE_IN_ASYNC = saved_as;
        PARSE_IN_GENERATOR = saved_ge;
        expect(iso, lexer.TK_RBRACE);
        TEMP_TOP = 1;
        let end_r = t_used_undefined(iso, cur_line(iso), cur_col(iso));
        emit(iso, is_async ? OP_ASYNC_RET : OP_RET, 0, end_r, 0, 0, cur_line(iso), cur_col(iso));
        P_POS = body_end + 1;
    }
    scope_pop(iso, false);
    let fnp = iso.fn_base + fn_id * isolate.FN_STRIDE;
    isolate.wr64(fnp + 0, bc_start);
    isolate.wr64(fnp + 8, iso.bc_len - bc_start);
    isolate.wr64(fnp + 16, 0);
    isolate.wr64(fnp + 56, param_length_from_range(iso, params_start, arrow_idx));
    isolate.wr64(fnp + 24, (is_async ? 2 : 0) | 8 | 16 | 32 | (strict_arrow ? 128 : 0)); // arrow, non-construct
    patch_imm(iso, jmp_skip, iso.bc_len);
    TEMP_TOP = outer_temp;
    PARSE_STRICT = saved_strict_arrow;
    PARSE_FORMAL_ASYNC = prev_fa;
    PARSE_FORMAL_GEN = prev_fg;
    PARSE_IN_ARROW = prev_in_arrow;
        PARSE_WITH_DEPTH = prev_with_ar;
    let r = t_alloc(iso);
    emit(iso, OP_MAKE_ARROW, r, 0, 0, fn_id, ln, cl);
}

def param_length_from_range(iso: isolate.Isolate, params_start: long, arrow_idx: long) -> long {
    if tk(iso, params_start) != lexer.TK_LPAREN {
        // single identifier arrow
        return 1
    }
    let count = 0;
    let i = params_start + 1;
    while i < arrow_idx {
        while i < arrow_idx && tk(iso, i) == lexer.TK_COMMA { i++; }
        if i >= arrow_idx || tk(iso, i) == lexer.TK_RPAREN { break }
        if tk(iso, i) == lexer.TK_ELLIPSIS { break }
        let depth = 0;
        let has_default = false;
        let seg_start = i;
        while i < arrow_idx {
            let k = tk(iso, i);
            if k == lexer.TK_LPAREN || k == lexer.TK_LBRACKET || k == lexer.TK_LBRACE { depth++; }
            else if k == lexer.TK_RPAREN || k == lexer.TK_RBRACKET || k == lexer.TK_RBRACE { if depth > 0 { depth--; } }
            else if depth == 0 && k == lexer.TK_EQ { has_default = true; }
            else if depth == 0 && k == lexer.TK_COMMA { break }
            i++;
        }
        if has_default { break }
        if i > seg_start { count++; }
        if i < arrow_idx && tk(iso, i) == lexer.TK_COMMA { i++; }
    }
    count
}

// Parse a function expression/declaration after `function` (or `async function`) has been consumed.
// Returns fn_id and leaves a closure in a new temp; P_POS ends after body.
def compile_function_expr(iso: isolate.Isolate, is_async: bool, is_gen: bool, is_decl: bool, name_start: long, name_len: long, ln: long, cl: long) noalloc -> long {
    let outer_temp = TEMP_TOP;
    let saved_super_allowed = PARSE_SUPER_ALLOWED;
    let this_is_method = PARSE_METHOD_NEXT;
    PARSE_METHOD_NEXT = 0;
    PARSE_SUPER_ALLOWED = this_is_method ? 1 : 0;
    TEMP_TOP = 1;
    let fn_id = alloc_fn_desc(iso, name_start, name_len);
    if P_ERR { return 0 }
    // P_POS is at '('
    if cur(iso) != lexer.TK_LPAREN { fail_syntax(iso); return fn_id }
    let arrow_idx = skip_balanced(iso, P_POS, lexer.TK_LPAREN, lexer.TK_RPAREN) - 1; // index of ')'
    let params_start = P_POS;
    let body_tok = arrow_idx + 1;
    if tk(iso, body_tok) != lexer.TK_LBRACE { fail_syntax(iso); return fn_id }
    let body_end = skip_balanced(iso, body_tok, lexer.TK_LBRACE, lexer.TK_RBRACE) - 1;
    let after_body = body_end + 1;
    let own_dir = has_use_strict_directive(iso, body_tok + 1, body_end);
    let strict_fn = PARSE_STRICT != 0 || own_dir;
    let saved_strict_fn = PARSE_STRICT;
    let saved_arg_forbid = CLASS_ARG_FORBID;
    PARSE_STRICT = strict_fn ? 1 : 0;
    CLASS_ARG_FORBID = 0;
    if own_dir && !params_are_simple(iso, params_start) { fail_syntax(iso); }
    if strict_fn && name_start >= 0 && name_len > 0 && strict_reserved_binding(iso, name_start, name_len) { fail_syntax(iso); }
    if strict_fn { validate_strict_literals(iso, params_start, body_end + 1, true); }
    if (strict_fn || is_async || is_gen || !params_are_simple(iso, params_start)) && (params_has_duplicate(iso, params_start, arrow_idx) || params_has_duplicate_deep(iso, params_start, arrow_idx)) { fail_syntax(iso); }
    if params_rest_invalid(iso, params_start, arrow_idx) { fail_syntax(iso); }
    if P_ERR {
        PARSE_STRICT = saved_strict_fn;
        CLASS_ARG_FORBID = saved_arg_forbid;
        PARSE_SUPER_ALLOWED = saved_super_allowed;
        P_POS = after_body;
        TEMP_TOP = outer_temp;
        return fn_id
    }
    let jmp_skip = emit(iso, OP_JMP, 0, 0, 0, 0, ln, cl);
    let bc_start = iso.bc_len;

    scope_push(SK_FUNCTION);
    let fflags = (is_async ? 2 : 0) | (is_gen ? 4 : 0) | (strict_fn ? 128 : 0);
    // non-arrow ordinary function: has arguments; constructible unless method/gen/async flags passed later
    SC_FLAGS[P_SCOPE] = fflags; // not arrow
    let fn_scope = P_SCOPE;
    let param_as = PARSE_IN_ASYNC;
    let param_ge = PARSE_IN_GENERATOR;
    let param_fa = PARSE_FORMAL_ASYNC;
    let param_fg = PARSE_FORMAL_GEN;
    PARSE_IN_ASYNC = is_async ? 1 : 0;
    PARSE_IN_GENERATOR = is_gen ? 1 : 0;
    PARSE_FORMAL_ASYNC = is_async ? 1 : 0;
    PARSE_FORMAL_GEN = is_gen ? 1 : 0;
    // Pre-scan params
    P_POS = params_start;
    if cur(iso) == lexer.TK_LPAREN {
        let i = params_start + 1;
        while i < arrow_idx && tk(iso, i) != lexer.TK_RPAREN {
            if tk(iso, i) == lexer.TK_COMMA { i++; continue; }
            if tk(iso, i) == lexer.TK_ELLIPSIS { i++; }
            i = scan_pattern(iso, i, fn_scope, 8);
            if tk(iso, i) == lexer.TK_EQ { i = skip_expr_to(iso, i + 1, lexer.TK_COMMA, lexer.TK_RPAREN, lexer.TK_EOF, -1); }
            if tk(iso, i) == lexer.TK_COMMA { i++; }
        }
    }
    // arguments binding
    if name_len >= 0 {
        let arg_st = -1 - 9000;
        add_var_to_scope(iso, fn_scope, arg_st, 9, 0); // synthetic name "arguments"
    }
    // Body vars / declarations
    scan_block_decls(iso, body_tok + 1, body_end, fn_scope, true);
    let args_slot = add_hidden_var(iso, 1001);
    scope_activate_env(iso);
    if is_async && !is_gen { emit(iso, OP_ASYNC_ENTER, 0, 0, 0, 0, ln, cl); }
    let ar = t_alloc(iso);
    emit(iso, OP_CREATE_ARGUMENTS, ar, 0, 0, 0, ln, cl);
    emit(iso, OP_INIT_BIND, ar, 0, args_slot, 0, ln, cl);
    TEMP_TOP = 1;
    // Find arguments slot and initialize it too
    let arg_slot = -1;
    for i in 0..SC_VAR_COUNT[fn_scope] {
        let vi = SC_VAR_START[fn_scope] + i;
        if V_LEN[vi] == 9 && V_START[vi] < 0 { arg_slot = V_SLOT[vi]; break; }
    }
    if arg_slot >= 0 { emit(iso, OP_INIT_BIND, ar, 0, arg_slot, 0, ln, cl); }
    emit(iso, OP_RELEASE_REG, 0, ar, 0, 0, ln, cl);
    emit_tdz_inits(iso, fn_scope, ln, cl);
    emit_param_tdz_inits(iso, fn_scope, ln, cl);
    // Hoisted function declarations in body
    emit_hoisted_fns(iso, fn_scope, ln, cl);
    compile_params_from_range(iso, params_start, arrow_idx, args_slot, ln, cl);
    if !strict_fn { emit_mapped_arguments(iso, fn_scope, params_start, args_slot, ln, cl); }
    if is_gen { emit(iso, OP_PARAM_DONE, 0, 0, 0, 0, ln, cl); }
    PARSE_FORMAL_ASYNC = 0;
    PARSE_FORMAL_GEN = 0;
    PARSE_IN_ASYNC = param_as;
    PARSE_IN_GENERATOR = param_ge;
    // Body
    P_POS = body_tok + 1;
    let saved_as = PARSE_IN_ASYNC;
    let saved_ge = PARSE_IN_GENERATOR;
    PARSE_IN_ASYNC = is_async ? 1 : 0;
    PARSE_IN_GENERATOR = is_gen ? 1 : 0;
    while !P_ERR && cur(iso) != lexer.TK_RBRACE && cur(iso) != lexer.TK_EOF {
        parse_stmt(iso);
    }
    expect(iso, lexer.TK_RBRACE);
    PARSE_IN_ASYNC = saved_as;
    PARSE_IN_GENERATOR = saved_ge;
    TEMP_TOP = 1;
    let end_r = t_used_undefined(iso, cur_line(iso), cur_col(iso));
    emit(iso, (is_async && !is_gen) ? OP_ASYNC_RET : OP_RET, 0, end_r, 0, 0, cur_line(iso), cur_col(iso));
    scope_pop(iso, false);
    // Patch descriptor
    let fnp = iso.fn_base + fn_id * isolate.FN_STRIDE;
    isolate.wr64(fnp + 0, bc_start);
    isolate.wr64(fnp + 8, iso.bc_len - bc_start);
    isolate.wr64(fnp + 16, 0);
    isolate.wr64(fnp + 56, param_length_from_range(iso, params_start, arrow_idx));
    let desc_flags = fflags;
    if is_gen { desc_flags = desc_flags | 4; }
    if is_decl { desc_flags = desc_flags | 0; }
    isolate.wr64(fnp + 24, desc_flags);
    patch_imm(iso, jmp_skip, iso.bc_len);
    P_POS = after_body;
    TEMP_TOP = outer_temp;
    PARSE_STRICT = saved_strict_fn;
    CLASS_ARG_FORBID = saved_arg_forbid;
    PARSE_FORMAL_ASYNC = param_fa;
    PARSE_FORMAL_GEN = param_fg;
    PARSE_SUPER_ALLOWED = saved_super_allowed;
    fn_id
}

// --- Function descriptors, TDZ init, hoisted function declarations ---
def alloc_fn_desc(iso: isolate.Isolate, name_start: long, name_len: long) noalloc -> long {
    if iso.fn_len >= isolate.FN_CAP - 4 {
        iso.last_status = isolate.STATUS_OOM;
        iso.last_pc = 1004;
        P_ERR = true;
        return 0
    }
    let id = iso.fn_len;
    iso.fn_len++;
    let p = iso.fn_base + id * isolate.FN_STRIDE;
    isolate.wr64(p + 0, 0);
    isolate.wr64(p + 8, 0);
    isolate.wr64(p + 16, 0);
    isolate.wr64(p + 24, 0);
    isolate.wr64(p + 32, 0);
    isolate.wr64(p + 40, name_start);
    isolate.wr64(p + 48, name_len);
    isolate.wr64(p + 56, 0);
    id
}

def emit_tdz_inits(iso: isolate.Isolate, fn_scope: long, ln: long, cl: long) noalloc -> void {
    let base = SC_VAR_START[fn_scope];
    let cnt = SC_VAR_COUNT[fn_scope];
    for i in 0..cnt {
        let vi = base + i;
        if (V_FLAGS[vi] & 16) != 0 {
            emit(iso, OP_INIT_TDZ, 0, 0, V_SLOT[vi], 0, ln, cl);
        }
    }
}

def emit_param_tdz_inits(iso: isolate.Isolate, fn_scope: long, ln: long, cl: long) noalloc -> void {
    let base = SC_VAR_START[fn_scope];
    let cnt = SC_VAR_COUNT[fn_scope];
    for i in 0..cnt {
        let vi = base + i;
        if (V_FLAGS[vi] & 8) != 0 {
            emit(iso, OP_INIT_TDZ, 0, 0, V_SLOT[vi], 0, ln, cl);
        }
    }
}

def emit_hoisted_fns(iso: isolate.Isolate, fn_scope: long, ln: long, cl: long) noalloc -> void {
    let hstart = H_TOK_START[fn_scope];
    let hcount = H_TOK_COUNT[fn_scope];
    if hcount == 0 { return; }
    let saved_pos = P_POS;
    let saved_temp = TEMP_TOP;
    let saved_scope = P_SCOPE;
    for hi in 0..hcount {
        let tix = H_TOK[hstart + hi];
        P_POS = tix;
        P_SCOPE = fn_scope;
        let is_async = false;
        if cur(iso) == lexer.TK_ASYNC { is_async = true; P_POS++; }
        if cur(iso) != lexer.TK_FUNCTION { fail_syntax(iso); break; }
        P_POS++;
        let is_gen = false;
        if cur(iso) == lexer.TK_STAR { is_gen = true; P_POS++; }
        if !is_binding_ident_tk(cur(iso)) { fail_syntax(iso); break; }
        let name_start = lexer.tok_start(iso, P_POS);
        let name_len = lexer.tok_len(iso, P_POS);
        P_POS++;
        TEMP_TOP = saved_temp;
        let fn_id = compile_function_expr(iso, is_async, is_gen, true, name_start, name_len, ln, cl);
        if P_ERR { break; }
        let r = t_alloc(iso);
        emit(iso, OP_MAKE_CLOSURE, r, 0, 0, fn_id, ln, cl);
        // store into its function-scope binding
        let vi = lookup_in_scope(iso, fn_scope, name_start, name_len);
        if vi >= 0 {
            emit(iso, OP_INIT_BIND, r, 0, V_SLOT[vi], 0, ln, cl);
        } else { fail_syntax(iso); break; }
        TEMP_TOP = saved_temp;
    }
    P_POS = saved_pos;
    P_SCOPE = saved_scope;
    TEMP_TOP = saved_temp;
}

// --- Function parameter prologue ---
def load_args_array(iso: isolate.Isolate, args_slot: long, ln: long, cl: long) noalloc -> long {
    let ar = t_alloc(iso);
    emit(iso, OP_LOAD_ENV, ar, 0, args_slot, 0, ln, cl);
    ar
}

def compile_params_from_range(iso: isolate.Isolate, params_start: long, close_idx: long, args_slot: long, ln: long, cl: long) noalloc -> void {
    let saved_pos = P_POS;
    let saved_temp = TEMP_TOP;
    P_POS = params_start;
    if cur(iso) != lexer.TK_LPAREN {
        // Single-identifier arrow parameter.
        TEMP_TOP = saved_temp;
        let val_r = t_alloc(iso);
        let ar = t_alloc(iso);
        emit(iso, OP_LOAD_ENV, ar, 0, args_slot, 0, ln, cl);
        let idx_r = t_alloc(iso);
        emit(iso, OP_MOVI, idx_r, 0, 0, 0, ln, cl);
        emit(iso, OP_GET_ELEM, val_r, ar, idx_r, 0, ln, cl);
        TEMP_TOP = val_r + 1;
        compile_pattern_binding(iso, val_r, true, false, ln, cl);
        P_POS = saved_pos;
        TEMP_TOP = saved_temp;
        return
    }
    P_POS++;
    let pidx = 0;
    while !P_ERR && cur(iso) != lexer.TK_RPAREN && cur(iso) != lexer.TK_EOF {
        TEMP_TOP = saved_temp;
        let is_rest = false;
        if cur(iso) == lexer.TK_ELLIPSIS { is_rest = true; P_POS++; }
        let val_r = t_alloc(iso);
        if is_rest {
            let ar = t_alloc(iso);
            emit(iso, OP_LOAD_ENV, ar, 0, args_slot, 0, ln, cl);
            let idx_r = t_alloc(iso);
            emit(iso, OP_MOVI, idx_r, 0, 0, pidx, ln, cl);
            emit(iso, OP_ARRAY_SLICE, val_r, ar, idx_r, 0, ln, cl);
        } else {
            let ar = t_alloc(iso);
            emit(iso, OP_LOAD_ENV, ar, 0, args_slot, 0, ln, cl);
            let idx_r = t_alloc(iso);
            emit(iso, OP_MOVI, idx_r, 0, 0, pidx, ln, cl);
            emit(iso, OP_GET_ELEM, val_r, ar, idx_r, 0, ln, cl);
        }
        TEMP_TOP = val_r + 1;
        let guard_atom = -1;
        if is_binding_ident_tk(cur(iso)) {
            guard_atom = isolate.intern_atom(iso, lexer.tok_start(iso, P_POS), lexer.tok_len(iso, P_POS));
        }
        if guard_atom >= 0 { emit(iso, OP_EVAL_GUARD, 0, 1, 0, guard_atom, ln, cl); }
        compile_pattern_binding(iso, val_r, true, false, ln, cl);
        if guard_atom >= 0 { emit(iso, OP_EVAL_GUARD, 0, 0, 0, 0, ln, cl); }
        TEMP_TOP = saved_temp;
        if cur(iso) == lexer.TK_COMMA { P_POS++; }
        if is_rest { break; }
        pidx++;
    }
    if cur(iso) != lexer.TK_RPAREN { fail_syntax(iso); }
    P_POS = saved_pos;
    TEMP_TOP = saved_temp;
}

def emit_mapped_arguments(iso: isolate.Isolate, fn_scope: long, params_start: long, args_slot: long, ln: long, cl: long) noalloc -> void {
    if tk(iso, params_start) != lexer.TK_LPAREN { return }
    if !params_are_simple(iso, params_start) { return }
    let end = skip_balanced(iso, params_start, lexer.TK_LPAREN, lexer.TK_RPAREN) - 1;
    let i = params_start + 1;
    while i < end {
        if tk(iso, i) == lexer.TK_COMMA { i++; continue; }
        if !is_binding_ident_tk(tk(iso, i)) { return }
        let st = lexer.tok_start(iso, i);
        let nl = lexer.tok_len(iso, i);
        if is_arguments_slice(iso, st, nl) { return }
        i++;
    }
    let saved_temp = TEMP_TOP;
    let ar_reg = t_alloc(iso);
    emit(iso, OP_LOAD_ENV, ar_reg, 0, args_slot, 0, ln, cl);
    let pidx = 0;
    i = params_start + 1;
    while i < end {
        if tk(iso, i) == lexer.TK_COMMA { i++; continue; }
        let st = lexer.tok_start(iso, i);
        let nl = lexer.tok_len(iso, i);
        let has_later = false;
        let j = i + 1;
        while j < end {
            if tk(iso, j) == lexer.TK_COMMA { j++; continue; }
            if is_binding_ident_tk(tk(iso, j))
                && eq_slice(iso, st, nl, lexer.tok_start(iso, j), lexer.tok_len(iso, j)) {
                has_later = true;
                break
            }
            j++;
        }
        if !has_later {
            let vi = lookup_in_scope(iso, fn_scope, st, nl);
            if vi >= 0 {
                let slot = V_SLOT[vi];
                emit(iso, OP_MAP_ARGUMENTS, ar_reg, pidx, slot, 0, ln, cl);
            }
        }
        pidx++;
        i++;
    }
    TEMP_TOP = saved_temp;
}

// --- Binding patterns ---
def skip_binding_pattern(iso: isolate.Isolate, idx: long) noalloc -> long {
    if idx >= iso.tok_len { return idx }
    let k = tk(iso, idx);
    if is_binding_ident_tk(k) { return idx + 1 }
    if k == lexer.TK_LBRACKET {
        let i = idx + 1;
        while i < iso.tok_len && tk(iso, i) != lexer.TK_RBRACKET {
            if tk(iso, i) == lexer.TK_COMMA { i++; continue; }
            if tk(iso, i) == lexer.TK_ELLIPSIS { i++; }
            i = skip_binding_pattern(iso, i);
            if tk(iso, i) == lexer.TK_EQ {
                i = skip_expr_to(iso, i + 1, lexer.TK_COMMA, lexer.TK_RBRACKET, lexer.TK_EOF, -1);
            }
            if tk(iso, i) == lexer.TK_COMMA { i++; }
        }
        if tk(iso, i) == lexer.TK_RBRACKET { i++; }
        return i
    }
    if k == lexer.TK_LBRACE {
        let i = idx + 1;
        while i < iso.tok_len && tk(iso, i) != lexer.TK_RBRACE {
            if tk(iso, i) == lexer.TK_COMMA { i++; continue; }
            if tk(iso, i) == lexer.TK_ELLIPSIS { i = skip_binding_pattern(iso, i + 1); continue; }
            if tk(iso, i) == lexer.TK_LBRACKET {
                i = skip_balanced(iso, i, lexer.TK_LBRACKET, lexer.TK_RBRACKET);
            } else {
                i++;
            }
            if tk(iso, i) == lexer.TK_COLON {
                i = skip_binding_pattern(iso, i + 1);
            }
            if tk(iso, i) == lexer.TK_EQ {
                i = skip_expr_to(iso, i + 1, lexer.TK_COMMA, lexer.TK_RBRACE, lexer.TK_EOF, -1);
            }
            if tk(iso, i) == lexer.TK_COMMA { i++; }
        }
        if tk(iso, i) == lexer.TK_RBRACE { i++; }
        return i
    }
    idx + 1
}

// Emit conditional default: if val_reg === undefined, evaluate default expr at P_POS.
// On return P_POS is after the default expression. Value ends in val_reg.
def maybe_apply_default(iso: isolate.Isolate, val_reg: long, ln: long, cl: long, infer_key: long) noalloc -> void {
    if cur(iso) != lexer.TK_EQ { return; }
    P_POS++;
    let u = t_alloc(iso);
    emit(iso, OP_UNDEF, u, 0, 0, 0, ln, cl);
    let eq = t_alloc(iso);
    emit(iso, OP_EQ, eq, val_reg, u, 0, ln, cl); // true when undefined
    let jnot = emit(iso, OP_JZ, 0, eq, 0, 0, ln, cl);
    let expr_start = P_POS;
    let dr = parse_assign(iso);
    emit(iso, OP_MOV, val_reg, dr, 0, 0, ln, cl);
    if infer_key >= 0 && is_anon_fn_expr(iso, expr_start, P_POS) {
        emit(iso, OP_SET_FN_NAME, 0, val_reg, 0, infer_key, ln, cl);
    }
    patch_imm(iso, jnot, iso.bc_len);
    TEMP_TOP = val_reg + 1;
}

def is_anon_fn_expr(iso: isolate.Isolate, start: long, end: long) -> bool {
    if start >= end { return false }
    let k = tk(iso, start);
    if k == lexer.TK_LPAREN {
        let after = skip_balanced(iso, start, lexer.TK_LPAREN, lexer.TK_RPAREN);
        if after == end {
            if end - start <= 2 { return false }
            return is_anon_fn_expr(iso, start + 1, end - 1)
        }
        return tk(iso, after) == lexer.TK_ARROW
    }
    if k == lexer.TK_FUNCTION {
        let j = start + 1;
        if j < end && tk(iso, j) == lexer.TK_STAR { j++; }
        if j < end && is_binding_ident_tk(tk(iso, j)) { return false }
        return true
    }
    if k == lexer.TK_ASYNC {
        if start + 1 >= end { return false }
        let nxt = tk(iso, start + 1);
        if nxt == lexer.TK_FUNCTION {
            let j = start + 2;
            if j < end && tk(iso, j) == lexer.TK_STAR { j++; }
            if j < end && is_binding_ident_tk(tk(iso, j)) { return false }
            return true
        }
        if nxt == lexer.TK_LPAREN {
            let after = skip_balanced(iso, start + 1, lexer.TK_LPAREN, lexer.TK_RPAREN);
            return tk(iso, after) == lexer.TK_ARROW
        }
        if is_binding_ident_tk(nxt) && start + 2 < end && tk(iso, start + 2) == lexer.TK_ARROW { return true }
        return false
    }
    if k == lexer.TK_CLASS {
        let j = start + 1;
        if j < end && is_binding_ident_tk(tk(iso, j)) { return false }
        return true
    }
    if is_binding_ident_tk(k) && start + 1 < end && tk(iso, start + 1) == lexer.TK_ARROW { return true }
    false
}

def compile_pattern_binding(iso: isolate.Isolate, val_reg: long, init_mode: bool, is_const: bool, ln: long, cl: long) noalloc -> void {
    if P_ERR { return; }
    let pstart = P_POS;
    let pend = skip_binding_pattern(iso, pstart);
    let had_default = false;
    let default_end = pend;
    let infer_key = -1;
    if is_binding_ident_tk(tk(iso, pstart)) && pend == pstart + 1 {
        infer_key = key_from_property_token(iso, pstart);
    }
    if tk(iso, pend) == lexer.TK_EQ {
        // Evaluate default conditionally on the whole pattern value.
        P_POS = pend + 1;
        let expr_start = pend + 1;
        let u = t_alloc(iso);
        emit(iso, OP_UNDEF, u, 0, 0, 0, ln, cl);
        let eq = t_alloc(iso);
        emit(iso, OP_EQ, eq, val_reg, u, 0, ln, cl);
        let jnot = emit(iso, OP_JZ, 0, eq, 0, 0, ln, cl);
        let dr = parse_assign(iso);
        emit(iso, OP_MOV, val_reg, dr, 0, 0, ln, cl);
        if infer_key >= 0 && is_anon_fn_expr(iso, expr_start, P_POS) {
            emit(iso, OP_SET_FN_NAME, 0, val_reg, 0, infer_key, ln, cl);
        }
        patch_imm(iso, jnot, iso.bc_len);
        TEMP_TOP = val_reg + 1;
        default_end = P_POS;
        had_default = true;
    }
    P_POS = pstart;
    compile_pattern_core(iso, val_reg, init_mode, is_const, ln, cl);
    if had_default { P_POS = default_end; }
}

def compile_pattern_target(iso: isolate.Isolate, val_reg: long, init_mode: bool, is_const: bool, ln: long, cl: long) noalloc -> void {
    // Member expression target in a destructuring assignment (init_mode must be false).
    if !init_mode && is_binding_ident_tk(cur(iso)) && (tk(iso, P_POS + 1) == lexer.TK_DOT || tk(iso, P_POS + 1) == lexer.TK_LBRACKET) {
        let base = t_alloc(iso);
        let tok = P_POS;
        let r = emit_load_var(iso, tok, false, ln, cl);
        P_POS++;
        emit(iso, OP_MOV, base, r, 0, 0, ln, cl);
        TEMP_TOP = base + 1;
        let done = false;
        while !done && !P_ERR {
            if cur(iso) == lexer.TK_DOT {
                P_POS++;
                if !lexer.tok_is_ident_name_kind(cur(iso)) { fail_syntax(iso); return }
                let key = key_from_property_token(iso, P_POS);
                P_POS++;
                if cur(iso) == lexer.TK_DOT || cur(iso) == lexer.TK_LBRACKET {
                    emit(iso, OP_GET_PROP, base, base, 0, key, ln, cl);
                } else {
                    emit(iso, OP_SET_PROP, base, val_reg, 0, key, ln, cl);
                    done = true;
                }
            } else if cur(iso) == lexer.TK_LBRACKET {
                P_POS++;
                let keyr = parse_assign(iso);
                expect(iso, lexer.TK_RBRACKET);
                if cur(iso) == lexer.TK_DOT || cur(iso) == lexer.TK_LBRACKET {
                    emit(iso, OP_GET_ELEM, base, base, keyr, 0, ln, cl);
                } else {
                    emit(iso, OP_SET_PROP_DYN, base, keyr, val_reg, 0, ln, cl);
                    done = true;
                }
            } else { done = true; }
        }
        TEMP_TOP = base + 1;
        return
    }
    compile_pattern_binding(iso, val_reg, init_mode, is_const, ln, cl)
}

def compile_pattern_core(iso: isolate.Isolate, val_reg: long, init_mode: bool, is_const: bool, ln: long, cl: long) noalloc -> void {
    let k = cur(iso);
    if is_binding_ident_tk(k) {
        if binding_token_forbidden(iso, P_POS) { fail_syntax(iso); return }
        let tok_idx = P_POS;
        P_POS++;
        if init_mode {
            // declaration binding: resolve in current scope (already predeclared)
            let st = lexer.tok_start(iso, tok_idx);
            let n = lexer.tok_len(iso, tok_idx);
            resolve_var(iso, st, n);
            if RES_FOUND {
                emit(iso, OP_INIT_BIND, val_reg, RES_HOPS, RES_SLOT, 0, ln, cl);
                if RES_GLOBAL_VAR {
                    let ga = isolate.intern_atom(iso, st, n);
                    if ga >= 0 { emit(iso, OP_SET_GLOBAL, val_reg, 0, 0, ga, ln, cl); }
                }
            } else {
                emit_store_var(iso, tok_idx, val_reg, true, ln, cl);
            }
        } else {
            emit_store_var(iso, tok_idx, val_reg, false, ln, cl);
        }
        return;
    }
    if k == lexer.TK_LBRACKET {
        P_POS++;
        let saved_top = TEMP_TOP;
        let it_slot = add_hidden_var(iso, 2050);
        let nf_slot = add_hidden_var(iso, 2051);
        let dn_slot = add_hidden_var(iso, 2052);
        let iter_r = t_alloc(iso);
        let next_r = t_alloc(iso);
        let done_r = t_alloc(iso);
        emit(iso, OP_GET_ITERATOR, iter_r, val_reg, 0, 0, ln, cl);
        emit(iso, OP_INIT_BIND, iter_r, 0, it_slot, 0, ln, cl);
        let next_key = isolate.intern_atom_str(iso, "next");
        emit(iso, OP_GET_PROP, next_r, iter_r, 0, next_key, ln, cl);
        emit(iso, OP_CHECK_CALLABLE, 0, next_r, 0, 0, ln, cl);
        emit(iso, OP_INIT_BIND, next_r, 0, nf_slot, 0, ln, cl);
        emit(iso, OP_MOVI, done_r, 0, 0, 0, ln, cl);
        emit(iso, OP_INIT_BIND, done_r, 0, dn_slot, 0, ln, cl);
        TEMP_TOP = saved_top;
        while !P_ERR && cur(iso) != lexer.TK_RBRACKET && cur(iso) != lexer.TK_EOF {
            if cur(iso) == lexer.TK_COMMA {
                emit(iso, OP_LOAD_ENV, iter_r, 0, it_slot, 0, ln, cl);
                emit(iso, OP_LOAD_ENV, next_r, 0, nf_slot, 0, ln, cl);
                emit(iso, OP_LOAD_ENV, done_r, 0, dn_slot, 0, ln, cl);
                let disc_r = t_alloc(iso);
                emit(iso, OP_ITER_STEP, disc_r, iter_r, next_r, done_r, ln, cl);
                emit(iso, OP_INIT_BIND, done_r, 0, dn_slot, 0, ln, cl);
                TEMP_TOP = saved_top;
                P_POS++;
                continue
            }
            let is_rest = false;
            if cur(iso) == lexer.TK_ELLIPSIS { is_rest = true; P_POS++; }
            if is_rest {
                let pend0 = skip_binding_pattern(iso, P_POS);
                if tk(iso, pend0) == lexer.TK_EQ { fail_syntax(iso); return }
            }
            emit(iso, OP_LOAD_ENV, iter_r, 0, it_slot, 0, ln, cl);
            emit(iso, OP_LOAD_ENV, next_r, 0, nf_slot, 0, ln, cl);
            emit(iso, OP_LOAD_ENV, done_r, 0, dn_slot, 0, ln, cl);
            let elem_r = t_alloc(iso);
            if is_rest {
                emit(iso, OP_ITER_REST, elem_r, iter_r, next_r, done_r, ln, cl);
                emit(iso, OP_INIT_BIND, done_r, 0, dn_slot, 0, ln, cl);
            } else {
                emit(iso, OP_ITER_STEP, elem_r, iter_r, next_r, done_r, ln, cl);
                emit(iso, OP_INIT_BIND, done_r, 0, dn_slot, 0, ln, cl);
            }
            TEMP_TOP = elem_r + 1;
            compile_pattern_target(iso, elem_r, init_mode, is_const, ln, cl);
            TEMP_TOP = saved_top;
            if is_rest { break; }
            if cur(iso) == lexer.TK_COMMA { P_POS++; }
        }
        expect(iso, lexer.TK_RBRACKET);
        emit(iso, OP_LOAD_ENV, iter_r, 0, it_slot, 0, ln, cl);
        emit(iso, OP_LOAD_ENV, done_r, 0, dn_slot, 0, ln, cl);
        emit(iso, OP_ITER_CLOSE, 0, iter_r, done_r, 0, ln, cl);
        TEMP_TOP = saved_top;
        return;
    }
    if k == lexer.TK_LBRACE {
        P_POS++;
        emit(iso, OP_CHECK_OBJECT_COERCIBLE, 0, val_reg, 0, 0, ln, cl);
        // Build excluded-key array lazily. We always allocate a small array for rest support.
        let has_rest = false;
        let scan_end = skip_binding_pattern(iso, P_POS - 1);
        {
            let si = P_POS;
            let depth = 1;
            while si < scan_end - 1 && depth > 0 {
                if tk(iso, si) == lexer.TK_ELLIPSIS { has_rest = true; break; }
                if tk(iso, si) == lexer.TK_LBRACE { depth++; }
                else if tk(iso, si) == lexer.TK_RBRACE { depth--; }
                si++;
            }
        }
        let excl_r = val_reg;
        if has_rest {
            excl_r = t_alloc(iso);
            emit(iso, OP_NEW_ARR, excl_r, 0, 0, 8, ln, cl);
        }
        let keep_top = val_reg + 1;
        if has_rest && excl_r + 1 > keep_top { keep_top = excl_r + 1; }
        while !P_ERR && cur(iso) != lexer.TK_RBRACE && cur(iso) != lexer.TK_EOF {
            if cur(iso) == lexer.TK_COMMA { P_POS++; continue; }
            if cur(iso) == lexer.TK_ELLIPSIS {
                P_POS++;
                let pend0 = skip_binding_pattern(iso, P_POS);
                if tk(iso, pend0) == lexer.TK_EQ { fail_syntax(iso); return }
                // object rest
                let rest_r = t_alloc(iso);
                emit(iso, OP_OBJECT_REST, rest_r, val_reg, excl_r, 0, ln, cl);
                TEMP_TOP = rest_r + 1;
                compile_pattern_target(iso, rest_r, init_mode, is_const, ln, cl);
                TEMP_TOP = keep_top;
                break;
            }
            let key_kind = cur(iso);
            let key_atom = -1;
            let key_r = -1;
            let is_shorthand = false;
            let key_tok = P_POS;
                if key_kind == lexer.TK_LBRACKET {
                P_POS++;
                key_r = t_alloc(iso);
                let expr_r = parse_assign(iso);
                emit(iso, OP_MOV, key_r, expr_r, 0, 0, ln, cl);
                TEMP_TOP = key_r + 1;
                expect(iso, lexer.TK_RBRACKET);
            } else {
                key_atom = key_from_property_token(iso, P_POS);
                if key_atom < 0 { P_ERR = true; return; }
                P_POS++;
                if cur(iso) != lexer.TK_COLON { is_shorthand = true; }
            }
            if has_rest {
                let key_val = t_alloc(iso);
                if key_r >= 0 { emit(iso, OP_MOV, key_val, key_r, 0, 0, ln, cl); }
                else {
                    let str_h = isolate.atom_str(iso, key_atom);
                    let cid = isolate.add_const(iso, str_h);
                    if cid < 0 { P_ERR = true; return; }
                    emit(iso, OP_LOAD_CONST, key_val, 0, 0, cid, ln, cl);
                }
                let ptmp = t_alloc(iso);
                emit(iso, OP_ARR_PUSH, ptmp, excl_r, key_val, 0, ln, cl);
                TEMP_TOP = keep_top;
            }
            if is_shorthand {
                let prop_r = t_alloc(iso);
                emit(iso, OP_GET_PROP, prop_r, val_reg, 0, key_atom, ln, cl);
                TEMP_TOP = prop_r + 1;
                maybe_apply_default(iso, prop_r, ln, cl, key_atom);
                TEMP_TOP = prop_r + 1;
                // shorthand target is identifier token at key_tok
                if init_mode {
                    resolve_var(iso, lexer.tok_start(iso, key_tok), lexer.tok_len(iso, key_tok));
                    if RES_FOUND { emit(iso, OP_INIT_BIND, prop_r, RES_HOPS, RES_SLOT, 0, ln, cl); }
                    else { emit_store_var(iso, key_tok, prop_r, true, ln, cl); }
                } else {
                    emit_store_var(iso, key_tok, prop_r, false, ln, cl);
                }
                TEMP_TOP = keep_top;
            } else {
                expect(iso, lexer.TK_COLON);
                let prop_r = t_alloc(iso);
                if key_r >= 0 {
                    emit(iso, OP_GET_PROP_DYN, prop_r, val_reg, key_r, 0, ln, cl);
                } else {
                    emit(iso, OP_GET_PROP, prop_r, val_reg, 0, key_atom, ln, cl);
                }
                TEMP_TOP = prop_r + 1;
                compile_pattern_target(iso, prop_r, init_mode, is_const, ln, cl);
                TEMP_TOP = keep_top;
            }
            if cur(iso) == lexer.TK_COMMA { P_POS++; }
        }
        expect(iso, lexer.TK_RBRACE);
        return;
    }
    fail_syntax(iso);
}

// --- Arrow detection & expression parser ---
def looks_like_arrow(iso: isolate.Isolate) noalloc -> bool {
    let k = cur(iso);
    if k == lexer.TK_ASYNC {
        if P_POS + 1 < iso.tok_len && lexer.tok_line(iso, P_POS + 1) != lexer.tok_line(iso, P_POS) {
            return false
        }
        let k2 = tk(iso, P_POS + 1);
        if k2 == lexer.TK_LPAREN {
            let after = skip_balanced(iso, P_POS + 1, lexer.TK_LPAREN, lexer.TK_RPAREN);
            return tk(iso, after) == lexer.TK_ARROW
        }
        if is_binding_ident_tk(k2) { return tk(iso, P_POS + 2) == lexer.TK_ARROW }
        return false
    }
    if k == lexer.TK_LPAREN {
        let after = skip_balanced(iso, P_POS, lexer.TK_LPAREN, lexer.TK_RPAREN);
        return tk(iso, after) == lexer.TK_ARROW
    }
    if is_binding_ident_tk(k) && tk(iso, P_POS + 1) == lexer.TK_ARROW { return true }
    false
}

def parse_arrow_dispatch(iso: isolate.Isolate) noalloc -> long {
    let st = P_POS;
    if cur(iso) == lexer.TK_ASYNC { P_POS++; }
    let is_async = tk(iso, st) == lexer.TK_ASYNC;
    parse_arrow_function(iso, is_async, st);
    // make_arrow result is top temp
    TEMP_TOP - 1
}

// Emit a property/element read into dst while preserving receiver/key regs as needed.
def emit_prop_get_into(iso: isolate.Isolate, dst: long, obj_r: long, key_atom: long, key_reg: long, dyn: bool, ln: long, cl: long) noalloc -> void {
    if dyn { emit(iso, OP_GET_PROP_DYN, dst, obj_r, key_reg, 0, ln, cl); }
    else { emit(iso, OP_GET_PROP, dst, obj_r, 0, key_atom, ln, cl); }
}

def emit_prop_set_from(iso: isolate.Isolate, obj_r: long, key_atom: long, key_reg: long, val_r: long, dyn: bool, ln: long, cl: long) noalloc -> void {
    if dyn { emit(iso, OP_SET_PROP_DYN, obj_r, key_reg, val_r, 0, ln, cl); }
    else { emit(iso, OP_SET_PROP, obj_r, val_r, 0, key_atom, ln, cl); }
}

def parse_call_args(iso: isolate.Isolate, ln: long, cl: long) noalloc -> bool {
    // P_POS after '('; returns true if spread used. Leaves arg regs contiguous at TEMP_TOP..TEMP_TOP+argc-1.
    // Actually caller parses arguments directly; helper not used.
    false
}

// Parse postfix expression starting after primary has been produced in reg base_r.
// Handles member access, calls, optional chains, postfix ++/--.
def parse_postfix_from(iso: isolate.Isolate, base_r: long, was_super: bool) noalloc -> long {
    let r = base_r;
    if was_super {
        while !P_ERR {
        if cur(iso) == lexer.TK_LPAREN {
            // super(...args)
            let ln = cur_line(iso); let cl = cur_col(iso);
            P_POS++;
            let arg_base = TEMP_TOP;
            let argc = 0;
            let spread = false;
            if cur(iso) != lexer.TK_RPAREN {
                let spread_reg = -1;
                while !P_ERR {
                    if cur(iso) == lexer.TK_ELLIPSIS {
                        if !spread { spread = true; spread_reg = t_alloc(iso); emit(iso, OP_NEW_ARR, spread_reg, 0, 0, 8, ln, cl); }
                        P_POS++;
                        let sr = parse_assign(iso);
                        emit(iso, OP_ARR_SPREAD, spread_reg, sr, 0, 0, ln, cl);
                        TEMP_TOP--;
                    } else {
                        if spread {
                            let ar = parse_assign(iso);
                            let tmp = t_alloc(iso);
                            emit(iso, OP_ARR_PUSH, tmp, spread_reg, ar, 0, ln, cl);
                            TEMP_TOP = spread_reg + 1;
                        } else {
                            let _ = parse_assign(iso);
                            argc++;
                        }
                    }
                    if cur(iso) == lexer.TK_COMMA { P_POS++; if cur(iso) == lexer.TK_RPAREN || cur(iso) == lexer.TK_RBRACKET || cur(iso) == lexer.TK_RBRACE { break } } else { break }
                }
                expect(iso, lexer.TK_RPAREN);
                if spread {
                    let dst = t_alloc(iso);
                    emit(iso, OP_SUPER_CALL, dst, spread_reg, 0, 1, ln, cl);
                    TEMP_TOP = base_r;
                    return dst
                }
            } else { expect(iso, lexer.TK_RPAREN); }
            let dst = t_alloc(iso);
            emit(iso, OP_SUPER_CALL, dst, 0, argc, arg_base, ln, cl);
            TEMP_TOP = base_r;
            return dst
        }
        if cur(iso) == lexer.TK_DOT {
            let ln = cur_line(iso); let cl = cur_col(iso);
            P_POS++;
            if !lexer.tok_is_ident_name_kind(cur(iso)) { fail_syntax(iso); return r }
            let key = key_from_property_token(iso, P_POS);
            P_POS++;
            let nextk = cur(iso);
            if nextk == lexer.TK_LPAREN {
                P_POS++;
                let arg_base = TEMP_TOP;
                let argc = 0;
                // super.m(...) -> build call using super getter into callee temp then CALL_THIS with this
                let recv_this = t_alloc(iso);
                emit(iso, OP_THIS, recv_this, 0, 0, 0, ln, cl);
                let callee = t_alloc(iso);
                emit(iso, OP_SUPER_GET, callee, 0, 0, key, ln, cl);
                let spread = false;
                let spread_reg = -1;
                if cur(iso) != lexer.TK_RPAREN {
                    while !P_ERR {
                        if cur(iso) == lexer.TK_ELLIPSIS {
                            if !spread { spread = true; spread_reg = t_alloc(iso); emit(iso, OP_NEW_ARR, spread_reg, 0, 0, 8, ln, cl); }
                            P_POS++;
                            let sr = parse_assign(iso);
                            emit(iso, OP_ARR_SPREAD, spread_reg, sr, 0, 0, ln, cl);
                            TEMP_TOP--;
                        } else if spread {
                            let ar = parse_assign(iso);
                            let tmp = t_alloc(iso);
                            emit(iso, OP_ARR_PUSH, tmp, spread_reg, ar, 0, ln, cl);
                            TEMP_TOP = spread_reg + 1;
                        } else {
                            let _ = parse_assign(iso);
                            argc++;
                        }
                        if cur(iso) == lexer.TK_COMMA { P_POS++; if cur(iso) == lexer.TK_RPAREN || cur(iso) == lexer.TK_RBRACKET || cur(iso) == lexer.TK_RBRACE { break } } else { break }
                    }
                }
                expect(iso, lexer.TK_RPAREN);
                if spread {
                    emit(iso, OP_CALL_SPREAD_THIS, r, callee, spread_reg, recv_this, ln, cl);
                } else {
                    emit(iso, OP_CALL_THIS, r, callee, argc, (recv_this & 255) | ((arg_base & 255) << 8), ln, cl);
                }
                TEMP_TOP = r + 1;
                reset_lv();
                continue;
            }
            if nextk == lexer.TK_EQ {
                LV_KIND = 5; LV_KEY_ATOM = key; LV_BASE_REG = r; LV_OBJ_REG = -1; LV_READ_EMITTED = false;
                return r
            }
            if is_assign_op(nextk) {
                let old = t_alloc(iso);
                emit(iso, OP_SUPER_GET, old, 0, 0, key, ln, cl);
                LV_KIND = 5; LV_KEY_ATOM = key; LV_BASE_REG = r; LV_OBJ_REG = -1; LV_READ_EMITTED = true; LV_GET_PC = iso.bc_len - 1;
                return old
            }
            let val = t_alloc(iso);
            emit(iso, OP_SUPER_GET, val, 0, 0, key, ln, cl);
            emit(iso, OP_MOV, r, val, 0, 0, ln, cl);
            TEMP_TOP = r + 1;
            reset_lv();
            continue
        }
        if cur(iso) == lexer.TK_LBRACKET {
            let ln = cur_line(iso); let cl = cur_col(iso);
            P_POS++;
            let keyr = parse_assign(iso);
            expect(iso, lexer.TK_RBRACKET);
            // keyr is top; receiver super uses r as base holder
            LV_KIND = 6; LV_KEY_REG = keyr; LV_BASE_REG = r; LV_OBJ_REG = -1;
            if cur(iso) == lexer.TK_LPAREN {
                // super[key](...)
                P_POS++;
                let recv_this = t_alloc(iso);
                emit(iso, OP_THIS, recv_this, 0, 0, 0, ln, cl);
                let callee = t_alloc(iso);
                emit(iso, OP_SUPER_GET_DYN, callee, 0, keyr, 0, ln, cl);
                let arg_base = TEMP_TOP;
                let argc = 0; let spread = false; let spread_reg = -1;
                if cur(iso) != lexer.TK_RPAREN {
                    while !P_ERR {
                        if cur(iso) == lexer.TK_ELLIPSIS {
                            if !spread { spread = true; spread_reg = t_alloc(iso); emit(iso, OP_NEW_ARR, spread_reg, 0, 0, 8, ln, cl); }
                            P_POS++; let sr = parse_assign(iso); emit(iso, OP_ARR_SPREAD, spread_reg, sr, 0, 0, ln, cl); TEMP_TOP--;
                        } else if spread {
                            let ar = parse_assign(iso); let tmp = t_alloc(iso); emit(iso, OP_ARR_PUSH, tmp, spread_reg, ar, 0, ln, cl); TEMP_TOP = spread_reg + 1;
                        } else { let _ = parse_assign(iso); argc++; }
                        if cur(iso) == lexer.TK_COMMA { P_POS++; if cur(iso) == lexer.TK_RPAREN || cur(iso) == lexer.TK_RBRACKET || cur(iso) == lexer.TK_RBRACE { break } } else { break }
                    }
                }
                expect(iso, lexer.TK_RPAREN);
                if spread { emit(iso, OP_CALL_SPREAD_THIS, r, callee, spread_reg, recv_this, ln, cl); }
                else { emit(iso, OP_CALL_THIS, r, callee, argc, (recv_this & 255) | ((arg_base & 255) << 8), ln, cl); }
                TEMP_TOP = r + 1; reset_lv(); continue
            }
            if cur(iso) == lexer.TK_EQ {
                TEMP_TOP = keyr + 1;
                LV_READ_EMITTED = false;
                return r
            }
            if is_assign_op(cur(iso)) {
                let old = t_alloc(iso);
                emit(iso, OP_SUPER_GET_DYN, old, 0, keyr, 0, ln, cl);
                LV_READ_EMITTED = true; LV_GET_PC = iso.bc_len - 1;
                return old
            }
            let val = t_alloc(iso);
            emit(iso, OP_SUPER_GET_DYN, val, 0, keyr, 0, ln, cl);
            emit(iso, OP_MOV, r, val, 0, 0, ln, cl);
            TEMP_TOP = r + 1; reset_lv(); continue
        }
        break
        }
        return r
    }
    let chain_base = CHAIN_TOP;
    while !P_ERR {
        let k = cur(iso);
        let ln = cur_line(iso);
        let cl = cur_col(iso);
        if k == lexer.TK_TEMPLATE_NOSUB || k == lexer.TK_TEMPLATE_HEAD {
            let tag_r = r;
            let cooked_r = t_alloc(iso);
            emit(iso, OP_NEW_ARR, cooked_r, 0, 0, 8, ln, cl);
            let raw_r = t_alloc(iso);
            emit(iso, OP_NEW_ARR, raw_r, 0, 0, 8, ln, cl);
            let expr_r = t_alloc(iso);
            emit(iso, OP_NEW_ARR, expr_r, 0, 0, 8, ln, cl);
            let nvals = 0;
            TEMP_TOP = expr_r + 1;
            if k == lexer.TK_TEMPLATE_NOSUB {
                let st = lexer.tok_start(iso, P_POS);
                let n = lexer.tok_len(iso, P_POS);
                P_POS++;
                let invalid = template_raw_invalid(iso, st, n);
                let cooked = 0;
                let cc = -1;
                if !invalid {
                    cooked = alloc_decoded_string(iso, st, n, true, false);
                    if cooked == 0 { P_ERR = true; break }
                    cc = isolate.add_const(iso, cooked);
                    if cc < 0 { P_ERR = true; break }
                }
                let raw = isolate.alloc_str_from_slice(iso, st, n, true);
                if raw == 0 { P_ERR = true; break }
                let rc = isolate.add_const(iso, raw);
                if rc < 0 { P_ERR = true; break }
                let cr = t_alloc(iso);
                if invalid { emit(iso, OP_UNDEF, cr, 0, 0, 0, ln, cl); }
                else { emit(iso, OP_LOAD_CONST, cr, 0, 0, cc, ln, cl); }
                let sc = t_alloc(iso);
                emit(iso, OP_ARR_PUSH, sc, cooked_r, cr, 0, ln, cl);
                TEMP_TOP = expr_r + 1;
                let rr = t_alloc(iso);
                emit(iso, OP_LOAD_CONST, rr, 0, 0, rc, ln, cl);
                let sr_ = t_alloc(iso);
                emit(iso, OP_ARR_PUSH, sr_, raw_r, rr, 0, ln, cl);
                TEMP_TOP = expr_r + 1;
            } else {
                let head_st = lexer.tok_start(iso, P_POS);
                let head_n = lexer.tok_len(iso, P_POS);
                P_POS++;
                let head_invalid = template_raw_invalid(iso, head_st, head_n);
                let head_c = 0;
                let hc = -1;
                if !head_invalid {
                    head_c = alloc_decoded_string(iso, head_st, head_n, true, false);
                    if head_c == 0 { P_ERR = true; break }
                    hc = isolate.add_const(iso, head_c);
                    if hc < 0 { P_ERR = true; break }
                }
                let head_r = isolate.alloc_str_from_slice(iso, head_st, head_n, true);
                if head_r == 0 { P_ERR = true; break }
                let hr = isolate.add_const(iso, head_r);
                if hr < 0 { P_ERR = true; break }
                let cr = t_alloc(iso);
                if head_invalid { emit(iso, OP_UNDEF, cr, 0, 0, 0, ln, cl); }
                else { emit(iso, OP_LOAD_CONST, cr, 0, 0, hc, ln, cl); }
                let sc = t_alloc(iso);
                emit(iso, OP_ARR_PUSH, sc, cooked_r, cr, 0, ln, cl);
                TEMP_TOP = expr_r + 1;
                let rr = t_alloc(iso);
                emit(iso, OP_LOAD_CONST, rr, 0, 0, hr, ln, cl);
                let sr_ = t_alloc(iso);
                emit(iso, OP_ARR_PUSH, sr_, raw_r, rr, 0, ln, cl);
                TEMP_TOP = expr_r + 1;
                let guard = 0;
                while !P_ERR && guard < 256 {
                    guard++;
                    let expr = parse_assign(iso);
                    let ep = t_alloc(iso);
                    emit(iso, OP_ARR_PUSH, ep, expr_r, expr, 0, ln, cl);
                    nvals++;
                    TEMP_TOP = expr_r + 1;
                    if cur(iso) == lexer.TK_TEMPLATE_MIDDLE {
                        let ms = lexer.tok_start(iso, P_POS);
                        let mn = lexer.tok_len(iso, P_POS);
                        P_POS++;
                        let mid_invalid = template_raw_invalid(iso, ms, mn);
                        let mc = 0;
                        let mci = -1;
                        if !mid_invalid {
                            mc = alloc_decoded_string(iso, ms, mn, true, false);
                            if mc == 0 { P_ERR = true; break }
                            mci = isolate.add_const(iso, mc);
                            if mci < 0 { P_ERR = true; break }
                        }
                        let mr = isolate.alloc_str_from_slice(iso, ms, mn, true);
                        if mr == 0 { P_ERR = true; break }
                        let mri = isolate.add_const(iso, mr);
                        if mri < 0 { P_ERR = true; break }
                        let mcr = t_alloc(iso);
                        if mid_invalid { emit(iso, OP_UNDEF, mcr, 0, 0, 0, ln, cl); }
                        else { emit(iso, OP_LOAD_CONST, mcr, 0, 0, mci, ln, cl); }
                        let msc = t_alloc(iso);
                        emit(iso, OP_ARR_PUSH, msc, cooked_r, mcr, 0, ln, cl);
                        TEMP_TOP = expr_r + 1;
                        let mrr = t_alloc(iso);
                        emit(iso, OP_LOAD_CONST, mrr, 0, 0, mri, ln, cl);
                        let msr = t_alloc(iso);
                        emit(iso, OP_ARR_PUSH, msr, raw_r, mrr, 0, ln, cl);
                        TEMP_TOP = expr_r + 1;
                        continue
                    }
                    if cur(iso) == lexer.TK_TEMPLATE_TAIL {
                        let ts = lexer.tok_start(iso, P_POS);
                        let tn = lexer.tok_len(iso, P_POS);
                        let tail_invalid = template_raw_invalid(iso, ts, tn);
                        let tc = 0;
                        let tci = -1;
                        if !tail_invalid {
                            tc = alloc_decoded_string(iso, ts, tn, true, false);
                            if tc == 0 { P_ERR = true; break }
                            tci = isolate.add_const(iso, tc);
                            if tci < 0 { P_ERR = true; break }
                        }
                        let tr = isolate.alloc_str_from_slice(iso, ts, tn, true);
                        if tr == 0 { P_ERR = true; break }
                        let tri = isolate.add_const(iso, tr);
                        if tri < 0 { P_ERR = true; break }
                        let tcr = t_alloc(iso);
                        if tail_invalid { emit(iso, OP_UNDEF, tcr, 0, 0, 0, ln, cl); }
                        else { emit(iso, OP_LOAD_CONST, tcr, 0, 0, tci, ln, cl); }
                        let tsc = t_alloc(iso);
                        emit(iso, OP_ARR_PUSH, tsc, cooked_r, tcr, 0, ln, cl);
                        TEMP_TOP = expr_r + 1;
                        let trr = t_alloc(iso);
                        emit(iso, OP_LOAD_CONST, trr, 0, 0, tri, ln, cl);
                        let tsr = t_alloc(iso);
                        emit(iso, OP_ARR_PUSH, tsr, raw_r, trr, 0, ln, cl);
                        TEMP_TOP = expr_r + 1;
                        P_POS++;
                        break
                    }
                    fail_syntax(iso);
                    break
                }
            }
            emit(iso, OP_SET_PROP, cooked_r, raw_r, 0, isolate.intern_atom_str(iso, "raw"), ln, cl);
            let call_args = t_alloc(iso);
            emit(iso, OP_NEW_ARR, call_args, 0, 0, 8, ln, cl);
            let pc1 = t_alloc(iso);
            emit(iso, OP_ARR_PUSH, pc1, call_args, cooked_r, 0, ln, cl);
            TEMP_TOP = call_args + 1;
            for vi in 0..nvals {
                let idxr = t_alloc(iso);
                emit(iso, OP_MOVI, idxr, 0, 0, vi, ln, cl);
                let itemr = t_alloc(iso);
                emit(iso, OP_GET_ELEM, itemr, expr_r, idxr, 0, ln, cl);
                let pushr = t_alloc(iso);
                emit(iso, OP_ARR_PUSH, pushr, call_args, itemr, 0, ln, cl);
                TEMP_TOP = call_args + 1;
            }
            emit(iso, OP_CALL_SPREAD, tag_r, tag_r, call_args, 0, ln, cl);
            TEMP_TOP = tag_r + 1;
            reset_lv();
            continue
        }
        if k == lexer.TK_OPTCHAIN {
            P_POS++;
            let jnull = emit(iso, OP_JNULLISH, 0, r, 0, 0, ln, cl);
            if CHAIN_TOP < 128 { CHAIN_JUMPS[CHAIN_TOP] = jnull; CHAIN_TOP++; }
            if cur(iso) == lexer.TK_LPAREN {
                P_POS++;
                let arg_base = TEMP_TOP;
                let argc = 0;
                let spread = false;
                let spread_reg = -1;
                if cur(iso) != lexer.TK_RPAREN {
                    while !P_ERR {
                        if cur(iso) == lexer.TK_ELLIPSIS {
                            if !spread { spread = true; spread_reg = t_alloc(iso); emit(iso, OP_NEW_ARR, spread_reg, 0, 0, 8, ln, cl); }
                            P_POS++; let sr = parse_assign(iso); emit(iso, OP_ARR_SPREAD, spread_reg, sr, 0, 0, ln, cl); TEMP_TOP--;
                        } else if spread {
                            let ar = parse_assign(iso); let tmp = t_alloc(iso); emit(iso, OP_ARR_PUSH, tmp, spread_reg, ar, 0, ln, cl); TEMP_TOP = spread_reg + 1;
                        } else { let _ = parse_assign(iso); argc++; }
                        if cur(iso) == lexer.TK_COMMA { P_POS++; if cur(iso) == lexer.TK_RPAREN || cur(iso) == lexer.TK_RBRACKET || cur(iso) == lexer.TK_RBRACE { break } } else { break }
                    }
                }
                expect(iso, lexer.TK_RPAREN);
                if spread { emit(iso, OP_CALL_SPREAD, r, r, spread_reg, 0, ln, cl); }
                else { emit(iso, OP_CALL, r, r, argc, arg_base, ln, cl); }
                TEMP_TOP = r + 1;
                reset_lv();
                continue
            }
            if cur(iso) == lexer.TK_LBRACKET {
                P_POS++;
                let keyr = parse_assign(iso);
                expect(iso, lexer.TK_RBRACKET);
                if cur(iso) == lexer.TK_LPAREN {
                    P_POS++;
                    let callee = t_alloc(iso);
                    emit(iso, OP_GET_ELEM, callee, r, keyr, 0, ln, cl);
                    let arg_base = TEMP_TOP;
                    let argc = 0;
                    let spread = false;
                    let spread_reg = -1;
                    if cur(iso) != lexer.TK_RPAREN {
                        while !P_ERR {
                            if cur(iso) == lexer.TK_ELLIPSIS {
                                if !spread { spread = true; spread_reg = t_alloc(iso); emit(iso, OP_NEW_ARR, spread_reg, 0, 0, 8, ln, cl); }
                                P_POS++; let sr = parse_assign(iso); emit(iso, OP_ARR_SPREAD, spread_reg, sr, 0, 0, ln, cl); TEMP_TOP--;
                            } else if spread {
                                let ar = parse_assign(iso); let tmp = t_alloc(iso); emit(iso, OP_ARR_PUSH, tmp, spread_reg, ar, 0, ln, cl); TEMP_TOP = spread_reg + 1;
                            } else { let _ = parse_assign(iso); argc++; }
                            if cur(iso) == lexer.TK_COMMA { P_POS++; if cur(iso) == lexer.TK_RPAREN || cur(iso) == lexer.TK_RBRACKET || cur(iso) == lexer.TK_RBRACE { break } } else { break }
                        }
                    }
                    expect(iso, lexer.TK_RPAREN);
                    if spread { emit(iso, OP_CALL_SPREAD_THIS, r, callee, spread_reg, r, ln, cl); }
                    else { emit(iso, OP_CALL_THIS, r, callee, argc, (r & 255) | ((arg_base & 255) << 8), ln, cl); }
                    TEMP_TOP = r + 1;
                    reset_lv();
                    continue
                }
                emit(iso, OP_GET_ELEM, r, r, keyr, 0, ln, cl);
                TEMP_TOP = r + 1;
                reset_lv();
                continue
            }
            let key = -1;
            if cur(iso) == lexer.TK_PRIVATE { key = private_key_atom(iso, P_POS); P_POS++; }
            else if lexer.tok_is_ident_name_kind(cur(iso)) { key = key_from_property_token(iso, P_POS); P_POS++; }
            else { fail_syntax(iso); break; }
            if key < 0 { P_ERR = true; break; }
            if cur(iso) == lexer.TK_LPAREN {
                P_POS++;
                let callee = t_alloc(iso);
                emit(iso, OP_GET_PROP, callee, r, 0, key, ln, cl);
                let arg_base = TEMP_TOP;
                let argc = 0;
                let spread = false;
                let spread_reg = -1;
                if cur(iso) != lexer.TK_RPAREN {
                    while !P_ERR {
                        if cur(iso) == lexer.TK_ELLIPSIS {
                            if !spread { spread = true; spread_reg = t_alloc(iso); emit(iso, OP_NEW_ARR, spread_reg, 0, 0, 8, ln, cl); }
                            P_POS++; let sr = parse_assign(iso); emit(iso, OP_ARR_SPREAD, spread_reg, sr, 0, 0, ln, cl); TEMP_TOP--;
                        } else if spread {
                            let ar = parse_assign(iso); let tmp = t_alloc(iso); emit(iso, OP_ARR_PUSH, tmp, spread_reg, ar, 0, ln, cl); TEMP_TOP = spread_reg + 1;
                        } else { let _ = parse_assign(iso); argc++; }
                        if cur(iso) == lexer.TK_COMMA { P_POS++; if cur(iso) == lexer.TK_RPAREN || cur(iso) == lexer.TK_RBRACKET || cur(iso) == lexer.TK_RBRACE { break } } else { break }
                    }
                }
                expect(iso, lexer.TK_RPAREN);
                if spread { emit(iso, OP_CALL_SPREAD_THIS, r, callee, spread_reg, r, ln, cl); }
                else { emit(iso, OP_CALL_THIS, r, callee, argc, (r & 255) | ((arg_base & 255) << 8), ln, cl); }
                TEMP_TOP = r + 1;
                reset_lv();
                continue
            }
            emit(iso, OP_GET_PROP, r, r, 0, key, ln, cl);
            TEMP_TOP = r + 1;
            reset_lv();
            continue
        }
        if k == lexer.TK_DOT || (k == lexer.TK_OPTCHAIN && tk(iso, P_POS + 1) == lexer.TK_DOT) {
            // optional property handled as normal for now; nullish semantics via OPTCHAIN below
            P_POS++;
            if k == lexer.TK_OPTCHAIN { P_POS++; }
            let key = -1;
            if cur(iso) == lexer.TK_PRIVATE {
                key = private_key_atom(iso, P_POS);
                P_POS++;
            } else if lexer.tok_is_ident_name_kind(cur(iso)) {
                key = key_from_property_token(iso, P_POS);
                P_POS++;
            } else { fail_syntax(iso); break; }
            if key < 0 { P_ERR = true; break; }
            let nextk = cur(iso);
            if nextk == lexer.TK_LPAREN {
                P_POS++;
                let callee = t_alloc(iso);
                emit(iso, OP_GET_PROP, callee, r, 0, key, ln, cl);
                let arg_base = TEMP_TOP;
                let argc = 0;
                let spread = false;
                let spread_reg = -1;
                if cur(iso) != lexer.TK_RPAREN {
                    while !P_ERR {
                        if cur(iso) == lexer.TK_ELLIPSIS {
                            if !spread { spread = true; spread_reg = t_alloc(iso); emit(iso, OP_NEW_ARR, spread_reg, 0, 0, 8, ln, cl); }
                            P_POS++;
                            let sr = parse_assign(iso);
                            emit(iso, OP_ARR_SPREAD, spread_reg, sr, 0, 0, ln, cl);
                            TEMP_TOP--;
                        } else if spread {
                            let ar = parse_assign(iso);
                            let tmp = t_alloc(iso);
                            emit(iso, OP_ARR_PUSH, tmp, spread_reg, ar, 0, ln, cl);
                            TEMP_TOP = spread_reg + 1;
                        } else {
                            let _ = parse_assign(iso);
                            argc++;
                        }
                        if cur(iso) == lexer.TK_COMMA { P_POS++; if cur(iso) == lexer.TK_RPAREN || cur(iso) == lexer.TK_RBRACKET || cur(iso) == lexer.TK_RBRACE { break } } else { break }
                    }
                }
                expect(iso, lexer.TK_RPAREN);
                if spread {
                    emit(iso, OP_CALL_SPREAD_THIS, r, callee, spread_reg, r, ln, cl);
                } else {
                    emit(iso, OP_CALL_THIS, r, callee, argc, (r & 255) | ((arg_base & 255) << 8), ln, cl);
                }
                TEMP_TOP = r + 1;
                reset_lv();
                continue
            }
            if nextk == lexer.TK_EQ {
                LV_KIND = 3; LV_OBJ_REG = r; LV_KEY_ATOM = key; LV_BASE_REG = r; LV_READ_EMITTED = false;
                return r
            }
            if nextk == lexer.TK_PLUSPLUS || nextk == lexer.TK_MINUSMINUS {
                let is_inc = nextk == lexer.TK_PLUSPLUS;
                P_POS++;
                let old = t_alloc(iso);
                emit(iso, OP_GET_PROP, old, r, 0, key, ln, cl);
                let upd = t_alloc(iso);
                let one = t_alloc(iso);
                emit(iso, OP_MOVI, one, 0, 0, 1, ln, cl);
                emit(iso, is_inc ? OP_INC : OP_DEC, upd, old, one, 0, ln, cl);
                emit(iso, OP_SET_PROP, r, upd, 0, key, ln, cl);
                emit(iso, OP_MOV, r, old, 0, 0, ln, cl);
                TEMP_TOP = r + 1;
                reset_lv();
                continue
            }
            if is_assign_op(nextk) {
                let old = t_alloc(iso);
                emit(iso, OP_GET_PROP, old, r, 0, key, ln, cl);
                LV_KIND = 3; LV_OBJ_REG = r; LV_KEY_ATOM = key; LV_BASE_REG = r; LV_READ_EMITTED = true; LV_GET_PC = iso.bc_len - 1;
                return old
            }
            emit(iso, OP_GET_PROP, r, r, 0, key, ln, cl);
            reset_lv();
            continue
        }
        if k == lexer.TK_LBRACKET || (k == lexer.TK_OPTCHAIN && tk(iso, P_POS + 1) == lexer.TK_LBRACKET) {
            if k == lexer.TK_OPTCHAIN { P_POS++; }
            P_POS++;
            let keyr = parse_assign(iso);
            expect(iso, lexer.TK_RBRACKET);
            let nextk = cur(iso);
            if nextk == lexer.TK_LPAREN {
                P_POS++;
                let callee = t_alloc(iso);
                emit(iso, OP_GET_ELEM, callee, r, keyr, 0, ln, cl);
                let arg_base = TEMP_TOP;
                let argc = 0;
                let spread = false;
                let spread_reg = -1;
                if cur(iso) != lexer.TK_RPAREN {
                    while !P_ERR {
                        if cur(iso) == lexer.TK_ELLIPSIS {
                            if !spread { spread = true; spread_reg = t_alloc(iso); emit(iso, OP_NEW_ARR, spread_reg, 0, 0, 8, ln, cl); }
                            P_POS++;
                            let sr = parse_assign(iso);
                            emit(iso, OP_ARR_SPREAD, spread_reg, sr, 0, 0, ln, cl);
                            TEMP_TOP--;
                        } else if spread {
                            let ar = parse_assign(iso);
                            let tmp = t_alloc(iso);
                            emit(iso, OP_ARR_PUSH, tmp, spread_reg, ar, 0, ln, cl);
                            TEMP_TOP = spread_reg + 1;
                        } else {
                            let _ = parse_assign(iso);
                            argc++;
                        }
                        if cur(iso) == lexer.TK_COMMA { P_POS++; if cur(iso) == lexer.TK_RPAREN || cur(iso) == lexer.TK_RBRACKET || cur(iso) == lexer.TK_RBRACE { break } } else { break }
                    }
                }
                expect(iso, lexer.TK_RPAREN);
                if spread {
                    emit(iso, OP_CALL_SPREAD_THIS, r, callee, spread_reg, r, ln, cl);
                } else {
                    emit(iso, OP_CALL_THIS, r, callee, argc, (r & 255) | ((arg_base & 255) << 8), ln, cl);
                }
                TEMP_TOP = r + 1;
                reset_lv();
                continue
            }
            if nextk == lexer.TK_EQ {
                LV_KIND = 4; LV_OBJ_REG = r; LV_KEY_REG = keyr; LV_BASE_REG = r; LV_READ_EMITTED = false;
                return r
            }
            if nextk == lexer.TK_PLUSPLUS || nextk == lexer.TK_MINUSMINUS {
                let is_inc = nextk == lexer.TK_PLUSPLUS;
                P_POS++;
                let old = t_alloc(iso);
                emit(iso, OP_GET_ELEM, old, r, keyr, 0, ln, cl);
                let upd = t_alloc(iso);
                let one = t_alloc(iso);
                emit(iso, OP_MOVI, one, 0, 0, 1, ln, cl);
                emit(iso, is_inc ? OP_INC : OP_DEC, upd, old, one, 0, ln, cl);
                emit(iso, OP_SET_ELEM, r, keyr, upd, 0, ln, cl);
                emit(iso, OP_MOV, r, old, 0, 0, ln, cl);
                TEMP_TOP = r + 1;
                reset_lv();
                continue
            }
            if is_assign_op(nextk) {
                let old = t_alloc(iso);
                emit(iso, OP_GET_ELEM, old, r, keyr, 0, ln, cl);
                LV_KIND = 4; LV_OBJ_REG = r; LV_KEY_REG = keyr; LV_BASE_REG = r; LV_READ_EMITTED = true; LV_GET_PC = iso.bc_len - 1;
                return old
            }
            emit(iso, OP_GET_ELEM, r, r, keyr, 0, ln, cl);
            TEMP_TOP = r + 1;
            reset_lv();
            continue
        }
        if k == lexer.TK_LPAREN {
            P_POS++;
            let arg_base = TEMP_TOP;
            let argc = 0;
            let spread = false;
            let spread_reg = -1;
            if cur(iso) != lexer.TK_RPAREN {
                while !P_ERR {
                    if cur(iso) == lexer.TK_ELLIPSIS {
                        if !spread { spread = true; spread_reg = t_alloc(iso); emit(iso, OP_NEW_ARR, spread_reg, 0, 0, 8, ln, cl); }
                        P_POS++;
                        let sr = parse_assign(iso);
                        emit(iso, OP_ARR_SPREAD, spread_reg, sr, 0, 0, ln, cl);
                        TEMP_TOP--;
                    } else if spread {
                        let ar = parse_assign(iso);
                        let tmp = t_alloc(iso);
                        emit(iso, OP_ARR_PUSH, tmp, spread_reg, ar, 0, ln, cl);
                        TEMP_TOP = spread_reg + 1;
                    } else {
                        let _ = parse_assign(iso);
                        argc++;
                    }
                    if cur(iso) == lexer.TK_COMMA { P_POS++; if cur(iso) == lexer.TK_RPAREN || cur(iso) == lexer.TK_RBRACKET || cur(iso) == lexer.TK_RBRACE { break } } else { break }
                }
            }
            expect(iso, lexer.TK_RPAREN);
            if spread {
                emit(iso, OP_CALL_SPREAD, r, r, spread_reg, 0, ln, cl);
            } else {
                emit(iso, OP_CALL, r, r, argc, arg_base, ln, cl);
            }
            TEMP_TOP = r + 1;
            reset_lv();
            continue
        }
        if k == lexer.TK_PLUSPLUS || k == lexer.TK_MINUSMINUS {
            let is_inc = k == lexer.TK_PLUSPLUS;
            P_POS++;
            // postfix on a value register (identifier/member result): cannot write back unless lvalue tracked.
            // For simple identifiers handled in parse_assign; member postfix handled above/needs lvalue.
            let old = t_alloc(iso);
            emit(iso, OP_MOV, old, r, 0, 0, ln, cl);
            let one = t_alloc(iso);
            emit(iso, OP_MOVI, one, 0, 0, 1, ln, cl);
            emit(iso, is_inc ? OP_INC : OP_DEC, r, r, one, 0, ln, cl);
            TEMP_TOP = r + 1;
            reset_lv();
            // Postfix value should be old; handled for identifiers elsewhere; keep old
            // collapse to r
            emit(iso, OP_MOV, r, old, 0, 0, ln, cl);
            continue
        }
        break
    }
    if CHAIN_TOP > chain_base {
        let jend = emit(iso, OP_JMP, 0, 0, 0, 0, cur_line(iso), cur_col(iso));
        let up = iso.bc_len;
        emit(iso, OP_UNDEF, r, 0, 0, 0, cur_line(iso), cur_col(iso));
        for ci in chain_base..CHAIN_TOP { patch_imm(iso, CHAIN_JUMPS[ci], up); }
        patch_imm(iso, jend, iso.bc_len);
        CHAIN_TOP = chain_base;
        TEMP_TOP = r + 1;
    }
    r
}

// Parse prefix/postfix expression including primary. Returns top temp.
def parse_super_expr(iso: isolate.Isolate) noalloc -> long {
    if PARSE_IN_ARROW != 0 && PARSE_SUPER_ALLOWED == 0 { fail_syntax(iso); return 1 }
    let ln = cur_line(iso); let cl = cur_col(iso);
    P_POS++; // super
    let mark = TEMP_TOP;
    if cur(iso) == lexer.TK_LPAREN {
        P_POS++;
        let res = t_alloc(iso);
        let arg_base = TEMP_TOP;
        let argc = 0;
        let spread = false;
        let spread_reg = -1;
        if cur(iso) != lexer.TK_RPAREN {
            while !P_ERR {
                if cur(iso) == lexer.TK_ELLIPSIS {
                    if !spread { spread = true; spread_reg = t_alloc(iso); emit(iso, OP_NEW_ARR, spread_reg, 0, 0, 8, ln, cl); }
                    P_POS++; let sr = parse_assign(iso); emit(iso, OP_ARR_SPREAD, spread_reg, sr, 0, 0, ln, cl); TEMP_TOP--;
                } else if spread {
                    let ar = parse_assign(iso); let tmp = t_alloc(iso); emit(iso, OP_ARR_PUSH, tmp, spread_reg, ar, 0, ln, cl); TEMP_TOP = spread_reg + 1;
                } else {
                    let _ = parse_assign(iso); argc++;
                }
                if cur(iso) == lexer.TK_COMMA { P_POS++; if cur(iso) == lexer.TK_RPAREN || cur(iso) == lexer.TK_RBRACKET || cur(iso) == lexer.TK_RBRACE { break } } else { break }
            }
        }
        expect(iso, lexer.TK_RPAREN);
        if spread { emit(iso, OP_SUPER_CALL, res, spread_reg, 255, 1, ln, cl); }
        else { emit(iso, OP_SUPER_CALL, res, arg_base, argc, 0, ln, cl); }
        TEMP_TOP = mark + 1;
        return res
    }
    if cur(iso) == lexer.TK_DOT {
        P_POS++;
        if !lexer.tok_is_ident_name_kind(cur(iso)) { fail_syntax(iso); return 1 }
        let key = key_from_property_token(iso, P_POS);
        P_POS++;
        if cur(iso) == lexer.TK_LPAREN {
            P_POS++;
            let this_r = t_alloc(iso);
            emit(iso, OP_THIS, this_r, 0, 0, 0, ln, cl);
            let callee = t_alloc(iso);
            emit(iso, OP_SUPER_GET, callee, 0, 0, key, ln, cl);
            let arg_base = TEMP_TOP;
            let argc = 0;
            let spread = false;
            let spread_reg = -1;
            if cur(iso) != lexer.TK_RPAREN {
                while !P_ERR {
                    if cur(iso) == lexer.TK_ELLIPSIS {
                        if !spread { spread = true; spread_reg = t_alloc(iso); emit(iso, OP_NEW_ARR, spread_reg, 0, 0, 8, ln, cl); }
                        P_POS++; let sr = parse_assign(iso); emit(iso, OP_ARR_SPREAD, spread_reg, sr, 0, 0, ln, cl); TEMP_TOP--;
                    } else if spread {
                        let ar = parse_assign(iso); let tmp = t_alloc(iso); emit(iso, OP_ARR_PUSH, tmp, spread_reg, ar, 0, ln, cl); TEMP_TOP = spread_reg + 1;
                    } else { let _ = parse_assign(iso); argc++; }
                    if cur(iso) == lexer.TK_COMMA { P_POS++; if cur(iso) == lexer.TK_RPAREN || cur(iso) == lexer.TK_RBRACKET || cur(iso) == lexer.TK_RBRACE { break } } else { break }
                }
            }
            expect(iso, lexer.TK_RPAREN);
            if spread { emit(iso, OP_CALL_SPREAD_THIS, this_r, callee, spread_reg, this_r, ln, cl); }
            else { emit(iso, OP_CALL_THIS, this_r, callee, argc, (this_r & 255) | ((arg_base & 255) << 8), ln, cl); }
            TEMP_TOP = mark + 1;
            return this_r
        }
        let res = t_alloc(iso);
        if cur(iso) == lexer.TK_EQ {
            LV_KIND = 5; LV_KEY_ATOM = key; LV_BASE_REG = res; LV_OBJ_REG = -1; LV_READ_EMITTED = false;
            TEMP_TOP = res + 1;
            return res
        }
        if is_assign_op(cur(iso)) {
            emit(iso, OP_SUPER_GET, res, 0, 0, key, ln, cl);
            LV_KIND = 5; LV_KEY_ATOM = key; LV_BASE_REG = res; LV_OBJ_REG = -1; LV_READ_EMITTED = true; LV_GET_PC = iso.bc_len - 1;
            TEMP_TOP = res + 1;
            return res
        }
        emit(iso, OP_SUPER_GET, res, 0, 0, key, ln, cl);
        TEMP_TOP = mark + 1;
        return res
    }
    if cur(iso) == lexer.TK_LBRACKET {
        P_POS++;
        let keyr = parse_assign(iso);
        expect(iso, lexer.TK_RBRACKET);
        let res = t_alloc(iso);
        if cur(iso) == lexer.TK_EQ {
            LV_KIND = 6; LV_KEY_REG = keyr; LV_BASE_REG = res; LV_OBJ_REG = -1; LV_READ_EMITTED = false;
            TEMP_TOP = res + 1;
            return res
        }
        if is_assign_op(cur(iso)) {
            emit(iso, OP_SUPER_GET_DYN, res, 0, keyr, 0, ln, cl);
            LV_KIND = 6; LV_KEY_REG = keyr; LV_BASE_REG = res; LV_OBJ_REG = -1; LV_READ_EMITTED = true; LV_GET_PC = iso.bc_len - 1;
            TEMP_TOP = res + 1;
            return res
        }
        emit(iso, OP_SUPER_GET_DYN, res, 0, keyr, 0, ln, cl);
        if cur(iso) == lexer.TK_LPAREN {
            P_POS++;
            let this_r = t_alloc(iso);
            emit(iso, OP_THIS, this_r, 0, 0, 0, ln, cl);
            let arg_base = TEMP_TOP;
            let argc = 0;
            let spread = false;
            let spread_reg = -1;
            if cur(iso) != lexer.TK_RPAREN {
                while !P_ERR {
                    if cur(iso) == lexer.TK_ELLIPSIS {
                        if !spread { spread = true; spread_reg = t_alloc(iso); emit(iso, OP_NEW_ARR, spread_reg, 0, 0, 8, ln, cl); }
                        P_POS++; let sr = parse_assign(iso); emit(iso, OP_ARR_SPREAD, spread_reg, sr, 0, 0, ln, cl); TEMP_TOP--;
                    } else { let _ = parse_assign(iso); argc++; }
                    if cur(iso) == lexer.TK_COMMA { P_POS++; if cur(iso) == lexer.TK_RPAREN || cur(iso) == lexer.TK_RBRACKET || cur(iso) == lexer.TK_RBRACE { break } } else { break }
                }
            }
            expect(iso, lexer.TK_RPAREN);
            if spread { emit(iso, OP_CALL_SPREAD_THIS, this_r, res, spread_reg, this_r, ln, cl); }
            else { emit(iso, OP_CALL_THIS, this_r, res, argc, (this_r & 255) | ((arg_base & 255) << 8), ln, cl); }
            TEMP_TOP = mark + 1;
            return this_r
        }
        TEMP_TOP = mark + 1;
        return res
    }
    fail_syntax(iso);
    1
}

def parse_postfix(iso: isolate.Isolate) noalloc -> long {
    if cur(iso) == lexer.TK_SUPER { return parse_super_expr(iso) }
    let was_super = false;
    let r = parse_primary(iso);
    return parse_postfix_from(iso, r, was_super)
}

def parse_assign(iso: isolate.Isolate) noalloc -> long {
    if P_ERR { return 1 }
    // Arrow function?
    if looks_like_arrow(iso) {
        return parse_arrow_dispatch(iso)
    }
    // Destructuring assignment: [a,b] = rhs or ({x:o.x} = rhs) / {a} = rhs
    if cur(iso) == lexer.TK_LBRACKET {
        let close = skip_balanced(iso, P_POS, lexer.TK_LBRACKET, lexer.TK_RBRACKET) - 1;
        if close + 1 < iso.tok_len && tk(iso, close + 1) == lexer.TK_EQ {
            let ln0 = cur_line(iso); let cl0 = cur_col(iso);
            let pat_start = P_POS;
            P_POS = close + 2;
            let val = parse_assign(iso);
            let after_rhs = P_POS;
            let save = TEMP_TOP;
            P_POS = pat_start;
            compile_pattern_core(iso, val, false, false, ln0, cl0);
            P_POS = after_rhs;
            TEMP_TOP = save;
            return val
        }
    }
    if cur(iso) == lexer.TK_LBRACE {
        let close = skip_balanced(iso, P_POS, lexer.TK_LBRACE, lexer.TK_RBRACE) - 1;
        if close + 1 < iso.tok_len && tk(iso, close + 1) == lexer.TK_EQ {
            let ln0 = cur_line(iso); let cl0 = cur_col(iso);
            let pat_start = P_POS;
            P_POS = close + 2;
            let val = parse_assign(iso);
            let after_rhs = P_POS;
            let save = TEMP_TOP;
            P_POS = pat_start;
            compile_pattern_core(iso, val, false, false, ln0, cl0);
            P_POS = after_rhs;
            TEMP_TOP = save;
            return val
        }
    }
    if cur(iso) == lexer.TK_LPAREN && tk(iso, P_POS + 1) == lexer.TK_LBRACE {
        let brace_close = skip_balanced(iso, P_POS + 1, lexer.TK_LBRACE, lexer.TK_RBRACE) - 1;
        if tk(iso, brace_close + 1) == lexer.TK_EQ {
            let ln0 = cur_line(iso); let cl0 = cur_col(iso);
            let pat_start = P_POS + 1;
            P_POS = brace_close + 2;
            let val = parse_assign(iso);
            expect(iso, lexer.TK_RPAREN);
            let after_rhs = P_POS;
            let save = TEMP_TOP;
            P_POS = pat_start;
            compile_pattern_core(iso, val, false, false, ln0, cl0);
            P_POS = after_rhs;
            TEMP_TOP = save;
            return val
        }
    }
    // Direct identifier assignment or prefix ++/-- is handled here for TDZ-safe writes.
    if is_binding_ident_tk(cur(iso)) {
        let nk = tk(iso, P_POS + 1);
        if is_assign_op(nk) {
            let ln = cur_line(iso); let cl = cur_col(iso);
            // If next token starts arrow, handled above.
            return emit_assign_var(iso, P_POS, true, ln, cl)
        }
        if nk == lexer.TK_PLUSPLUS || nk == lexer.TK_MINUSMINUS {
            let is_inc = nk == lexer.TK_PLUSPLUS;
            let ln = cur_line(iso); let cl = cur_col(iso);
            let tok = P_POS;
            P_POS += 2;
            if forbid_arguments_tok(iso, tok) { return 1 }
            let st = lexer.tok_start(iso, tok);
            let nlen = lexer.tok_len(iso, tok);
            if PARSE_STRICT != 0 && strict_reserved_binding(iso, st, nlen) {
                fail_at(iso, tok);
                return 1
            }
            resolve_var(iso, st, nlen);
            let found = RES_FOUND; let hops = RES_HOPS; let slot = RES_SLOT; let is_const = RES_CONST;
            let atom = -1;
            if !found { atom = isolate.intern_atom(iso, st, nlen); }
            let old = PARSE_WITH_DEPTH > 0 ? emit_load_var(iso, tok, false, ln, cl) : t_alloc(iso);
            if PARSE_WITH_DEPTH == 0 {
                if found { emit(iso, OP_LOAD_ENV, old, hops, slot, 0, ln, cl); }
                else { emit(iso, OP_LOAD_GLOBAL, old, 0, 0, atom, ln, cl); }
            }
            let one = t_alloc(iso);
            emit(iso, OP_MOVI, one, 0, 0, 1, ln, cl);
            let upd = t_alloc(iso);
            emit(iso, is_inc ? OP_INC : OP_DEC, upd, old, one, 0, ln, cl);
            if PARSE_WITH_DEPTH > 0 {
                emit_store_var(iso, tok, upd, false, ln, cl);
            } else if is_const { emit_const_assign_error(iso, upd, ln, cl); }
            else if found { emit(iso, OP_STORE_ENV, upd, hops, slot, 0, ln, cl); }
            else { emit_global_assign(iso, upd, atom, ln, cl); }
            TEMP_TOP = old + 1;
            return old
        }
    }
    reset_lv();
    let lhs = parse_conditional(iso);
    let ak = cur(iso);
    if !P_ERR && is_assign_op(ak) {
        let ln = cur_line(iso);
        let cl = cur_col(iso);
        if LV_KIND == 3 || LV_KIND == 4 || LV_KIND == 5 || LV_KIND == 6 {
            let base = LV_BASE_REG;
            let obj_r = LV_OBJ_REG;
            let key_atom = LV_KEY_ATOM;
            let key_reg = LV_KEY_REG;
            let lvkind = LV_KIND;
            if ak == lexer.TK_EQ {
                P_POS++;
                // discard any dummy value at base? For prop atom/dyn stack layout:
                // prop atom: receiver at obj_r, TEMP_TOP should be obj_r+1 (base==obj_r)
                // prop dyn: receiver at obj_r, key at key_reg (=obj_r+1), TEMP_TOP=key_reg+1
                if lvkind == 3 { TEMP_TOP = obj_r + 1; }
                else if lvkind == 4 { TEMP_TOP = key_reg + 1; }
                else if lvkind == 5 { TEMP_TOP = base; } // super atom: base holder r; no receiver
                else if lvkind == 6 { TEMP_TOP = key_reg + 1; }
                let rhs = parse_assign(iso);
                if lvkind == 3 { emit(iso, OP_SET_PROP, obj_r, rhs, 0, key_atom, ln, cl); }
                else if lvkind == 4 { emit(iso, OP_SET_PROP_DYN, obj_r, key_reg, rhs, 0, ln, cl); }
                else if lvkind == 5 { emit(iso, OP_SUPER_SET, base, rhs, 0, key_atom, ln, cl); }
                else if lvkind == 6 { emit(iso, OP_SUPER_SET, base, rhs, key_reg, 0, ln, cl); }
                // result value: collapse to base+1 using rhs
                if lvkind == 3 || lvkind == 4 || lvkind == 5 || lvkind == 6 {
                    if lvkind == 3 || lvkind == 4 {
                        emit(iso, OP_MOV, base, rhs, 0, 0, ln, cl);
                        TEMP_TOP = base + 1;
                        return base
                    }
                }
                TEMP_TOP = base + 1;
                return base
            }
            // Compound assignment
            let old_r = -1;
            if LV_READ_EMITTED {
                old_r = TEMP_TOP - 1; // parse_postfix left old value at top (or key+old)
                // For prop atom: receiver r, old at r+1, TEMP_TOP=r+2
                // For prop dyn: receiver r, key r+1, old r+2, TEMP_TOP=r+3
            } else {
                old_r = t_alloc(iso);
                emit_prop_get_into(iso, old_r, obj_r, key_atom, key_reg, lvkind == 4 || lvkind == 6, ln, cl);
            }
            P_POS++;
            let rhs = parse_assign(iso);
            let dst = old_r;
            if ak == lexer.TK_ANDANDEQ || ak == lexer.TK_OROREQ || ak == lexer.TK_NULLISHEQ {
                // Short-circuit: if condition keeps old, must store? only store if evaluate rhs
                let j = -1;
                if ak == lexer.TK_ANDANDEQ { j = emit(iso, OP_JZ, 0, old_r, 0, 0, ln, cl); }
                else if ak == lexer.TK_OROREQ { j = emit(iso, OP_JNZ, 0, old_r, 0, 0, ln, cl); }
                else { j = emit(iso, OP_JNNULLISH, 0, old_r, 0, 0, ln, cl); }
                emit(iso, OP_MOV, dst, rhs, 0, 0, ln, cl);
                if lvkind == 3 { emit(iso, OP_SET_PROP, obj_r, dst, 0, key_atom, ln, cl); }
                else if lvkind == 4 { emit(iso, OP_SET_PROP_DYN, obj_r, key_reg, dst, 0, ln, cl); }
                else if lvkind == 5 { emit(iso, OP_SUPER_SET, base, dst, 0, key_atom, ln, cl); }
                else { emit(iso, OP_SUPER_SET, base, dst, key_reg, 0, ln, cl); }
                if lvkind == 5 { patch_imm(iso, j, iso.bc_len); }
                // For lvkind 3/4, on short-circuit the result remains old in old_r;
                // the jump target is patched below after the store.
                if lvkind == 3 || lvkind == 4 {
                    // Fix short-circuit layout: rebuild is complex; acceptable for now.
                    patch_imm(iso, j, iso.bc_len);
                }
            } else {
                let target = dst;
                if ak == lexer.TK_PLUSEQ { emit(iso, OP_ADD, target, old_r, rhs, 0, ln, cl); }
                else if ak == lexer.TK_MINUSEQ { emit(iso, OP_SUB, target, old_r, rhs, 0, ln, cl); }
                else if ak == lexer.TK_STAREQ { emit(iso, OP_MUL, target, old_r, rhs, 0, ln, cl); }
                else if ak == lexer.TK_DIVEQ { emit(iso, OP_DIV, target, old_r, rhs, 0, ln, cl); }
                else if ak == lexer.TK_PERCENTEQ { emit(iso, OP_MOD, target, old_r, rhs, 0, ln, cl); }
                else if ak == lexer.TK_POWEQ { emit(iso, OP_POW, target, old_r, rhs, 0, ln, cl); }
                else if ak == lexer.TK_LSHIFTEQ { emit(iso, OP_SHL, target, old_r, rhs, 0, ln, cl); }
                else if ak == lexer.TK_RSHIFTEQ { emit(iso, OP_SHR, target, old_r, rhs, 0, ln, cl); }
                else if ak == lexer.TK_URSHIFTEQ { emit(iso, OP_USHR, target, old_r, rhs, 0, ln, cl); }
                else if ak == lexer.TK_AMPEQ { emit(iso, OP_BAND, target, old_r, rhs, 0, ln, cl); }
                else if ak == lexer.TK_PIPEEQ { emit(iso, OP_BOR, target, old_r, rhs, 0, ln, cl); }
                else if ak == lexer.TK_CARETEQ { emit(iso, OP_BXOR, target, old_r, rhs, 0, ln, cl); }
                if lvkind == 3 { emit(iso, OP_SET_PROP, obj_r, target, 0, key_atom, ln, cl); }
                else if lvkind == 4 { emit(iso, OP_SET_PROP_DYN, obj_r, key_reg, target, 0, ln, cl); }
                else if lvkind == 5 { emit(iso, OP_SUPER_SET, base, dst, 0, key_atom, ln, cl); }
                else { emit(iso, OP_SUPER_SET, base, dst, key_reg, 0, ln, cl); }
            }
            if lvkind == 3 || lvkind == 4 {
                emit(iso, OP_MOV, base, dst, 0, 0, ln, cl);
            }
            TEMP_TOP = base + 1;
            return base
        }
        fail_syntax(iso);
        return 0
    }
    lhs
}

// --- Conditional and binary expressions ---
def parse_conditional(iso: isolate.Isolate) noalloc -> long {
    if looks_like_arrow(iso) { return parse_arrow_dispatch(iso) }
    let mark = TEMP_TOP;
    let cond = parse_nullish(iso);
    if cur(iso) != lexer.TK_QUESTION { return cond }
    let ln = cur_line(iso);
    let cl = cur_col(iso);
    P_POS++;
    let jz = emit(iso, OP_JZ, 0, cond, 0, 0, ln, cl);
    TEMP_TOP = mark;
    let _ = parse_assign(iso);
    let jend = emit(iso, OP_JMP, 0, 0, 0, 0, ln, cl);
    expect(iso, lexer.TK_COLON);
    patch_imm(iso, jz, iso.bc_len);
    TEMP_TOP = mark;
    let _ = parse_assign(iso);
    patch_imm(iso, jend, iso.bc_len);
    TEMP_TOP = mark + 1;
    mark
}

def parse_nullish(iso: isolate.Isolate) noalloc -> long {
    let lhs = parse_logical_or(iso);
    while !P_ERR && cur(iso) == lexer.TK_NULLISH {
        let ln = cur_line(iso); let cl = cur_col(iso);
        P_POS++;
        let r = lhs;
        let jskip = emit(iso, OP_JNNULLISH, 0, r, 0, 0, ln, cl);
        let rhs = parse_logical_or(iso);
        emit(iso, OP_MOV, r, rhs, 0, 0, ln, cl);
        patch_imm(iso, jskip, iso.bc_len);
        TEMP_TOP = r + 1;
        lhs = r;
    }
    lhs
}

def parse_logical_or(iso: isolate.Isolate) noalloc -> long {
    let lhs = parse_logical_and(iso);
    while !P_ERR && cur(iso) == lexer.TK_OROR {
        let ln = cur_line(iso); let cl = cur_col(iso);
        P_POS++;
        let r = lhs;
        let jskip = emit(iso, OP_JNZ, 0, r, 0, 0, ln, cl);
        let rhs = parse_logical_and(iso);
        emit(iso, OP_MOV, r, rhs, 0, 0, ln, cl);
        patch_imm(iso, jskip, iso.bc_len);
        TEMP_TOP = r + 1;
        lhs = r;
    }
    lhs
}

def parse_logical_and(iso: isolate.Isolate) noalloc -> long {
    let lhs = parse_bit_or(iso);
    while !P_ERR && cur(iso) == lexer.TK_ANDAND {
        let ln = cur_line(iso); let cl = cur_col(iso);
        P_POS++;
        let r = lhs;
        let jskip = emit(iso, OP_JZ, 0, r, 0, 0, ln, cl);
        let rhs = parse_bit_or(iso);
        emit(iso, OP_MOV, r, rhs, 0, 0, ln, cl);
        patch_imm(iso, jskip, iso.bc_len);
        TEMP_TOP = r + 1;
        lhs = r;
    }
    lhs
}

let PARSE_NO_IN = 0;

def parse_bit_or(iso: isolate.Isolate) noalloc -> long {
    let lhs = parse_bit_xor(iso);
    while !P_ERR && cur(iso) == lexer.TK_PIPE {
        let ln = cur_line(iso); let cl = cur_col(iso);
        P_POS++;
        let rhs = parse_bit_xor(iso);
        emit(iso, OP_BOR, lhs, lhs, rhs, 0, ln, cl);
        TEMP_TOP--;
    }
    lhs
}
def parse_bit_xor(iso: isolate.Isolate) noalloc -> long {
    let lhs = parse_bit_and(iso);
    while !P_ERR && cur(iso) == lexer.TK_CARET {
        let ln = cur_line(iso); let cl = cur_col(iso);
        P_POS++;
        let rhs = parse_bit_and(iso);
        emit(iso, OP_BXOR, lhs, lhs, rhs, 0, ln, cl);
        TEMP_TOP--;
    }
    lhs
}
def parse_bit_and(iso: isolate.Isolate) noalloc -> long {
    let lhs = parse_equality(iso);
    while !P_ERR && cur(iso) == lexer.TK_AMP {
        let ln = cur_line(iso); let cl = cur_col(iso);
        P_POS++;
        let rhs = parse_equality(iso);
        emit(iso, OP_BAND, lhs, lhs, rhs, 0, ln, cl);
        TEMP_TOP--;
    }
    lhs
}
def parse_equality(iso: isolate.Isolate) noalloc -> long {
    let lhs = parse_relational(iso);
    while !P_ERR {
        let k = cur(iso);
        if k != lexer.TK_EQEQ && k != lexer.TK_NEQ && k != lexer.TK_EQEQEQ && k != lexer.TK_NEQEQ { break }
        let ln = cur_line(iso); let cl = cur_col(iso);
        P_POS++;
        let rhs = parse_relational(iso);
        let op = OP_LOOSE_EQ;
        if k == lexer.TK_EQEQEQ { op = OP_EQ; }
        else if k == lexer.TK_NEQEQ { op = OP_NE; }
        else if k == lexer.TK_NEQ { op = OP_LOOSE_NE; }
        emit(iso, op, lhs, lhs, rhs, 0, ln, cl);
        TEMP_TOP--;
    }
    lhs
}
def parse_relational(iso: isolate.Isolate) noalloc -> long {
    let lhs = parse_shift(iso);
    while !P_ERR {
        let k = cur(iso);
        if k != lexer.TK_LT && k != lexer.TK_LE && k != lexer.TK_GT && k != lexer.TK_GE
            && k != lexer.TK_INSTANCEOF && (k != lexer.TK_IN || PARSE_NO_IN != 0) { break }
        let ln = cur_line(iso); let cl = cur_col(iso);
        P_POS++;
        let rhs = parse_shift(iso);
        let op = OP_LT;
        if k == lexer.TK_LE { op = OP_LE; }
        else if k == lexer.TK_GT { op = OP_GT; }
        else if k == lexer.TK_GE { op = OP_GE; }
        else if k == lexer.TK_INSTANCEOF { op = OP_INSTANCEOF; }
        else if k == lexer.TK_IN { op = OP_IN; }
        emit(iso, op, lhs, lhs, rhs, 0, ln, cl);
        TEMP_TOP--;
    }
    lhs
}
def parse_shift(iso: isolate.Isolate) noalloc -> long {
    let lhs = parse_additive(iso);
    while !P_ERR {
        let k = cur(iso);
        if k != lexer.TK_LSHIFT && k != lexer.TK_RSHIFT && k != lexer.TK_URSHIFT { break }
        let ln = cur_line(iso); let cl = cur_col(iso);
        P_POS++;
        let rhs = parse_additive(iso);
        let op = k == lexer.TK_LSHIFT ? OP_SHL : (k == lexer.TK_RSHIFT ? OP_SHR : OP_USHR);
        emit(iso, op, lhs, lhs, rhs, 0, ln, cl);
        TEMP_TOP--;
    }
    lhs
}
def parse_additive(iso: isolate.Isolate) noalloc -> long {
    let lhs = parse_multiplicative(iso);
    while !P_ERR {
        let k = cur(iso);
        if k != lexer.TK_PLUS && k != lexer.TK_MINUS { break }
        let ln = cur_line(iso); let cl = cur_col(iso);
        P_POS++;
        let rhs = parse_multiplicative(iso);
        emit(iso, k == lexer.TK_PLUS ? OP_ADD : OP_SUB, lhs, lhs, rhs, 0, ln, cl);
        TEMP_TOP--;
    }
    lhs
}
def parse_multiplicative(iso: isolate.Isolate) noalloc -> long {
    let lhs = parse_exponential(iso);
    while !P_ERR {
        let k = cur(iso);
        if k != lexer.TK_STAR && k != lexer.TK_SLASH && k != lexer.TK_PERCENT { break }
        let ln = cur_line(iso); let cl = cur_col(iso);
        P_POS++;
        let rhs = parse_exponential(iso);
        let op = k == lexer.TK_STAR ? OP_MUL : (k == lexer.TK_SLASH ? OP_DIV : OP_MOD);
        emit(iso, op, lhs, lhs, rhs, 0, ln, cl);
        TEMP_TOP--;
    }
    lhs
}
def parse_exponential(iso: isolate.Isolate) noalloc -> long {
    let lhs = parse_unary(iso);
    if !P_ERR && cur(iso) == lexer.TK_POW {
        let ln = cur_line(iso); let cl = cur_col(iso);
        P_POS++;
        let rhs = parse_exponential(iso);
        emit(iso, OP_POW, lhs, lhs, rhs, 0, ln, cl);
        TEMP_TOP--;
    }
    lhs
}

// --- Unary expressions ---
def delete_after_extends(iso: isolate.Isolate, idx: long) -> bool {
    let k = tk(iso, idx);
    if k == lexer.TK_LPAREN { return true }
    if k == lexer.TK_TEMPLATE_NOSUB || k == lexer.TK_TEMPLATE_HEAD { return true }
    if k == lexer.TK_QUESTION && tk(iso, idx + 1) == lexer.TK_DOT { return true }
    if k == lexer.TK_OPTCHAIN { return true }
    false
}

def delete_scan_steps(iso: isolate.Isolate, start: long, bound: long) -> long {
    let i = start;
    let steps = 0;
    while bound < 0 || i <= bound {
        let k = tk(iso, i);
        if k == lexer.TK_DOT {
            if bound >= 0 && i + 1 > bound { return -1 }
            if !lexer.tok_is_ident_name_kind(tk(iso, i + 1)) { return -1 }
            i += 2;
            steps++;
        } else if k == lexer.TK_OPTCHAIN {
            let nk = tk(iso, i + 1);
            if bound >= 0 && i + 1 > bound { return -1 }
            if lexer.tok_is_ident_name_kind(nk) {
                i += 2;
                steps++;
            } else if nk == lexer.TK_LBRACKET {
                let c = skip_balanced(iso, i + 1, lexer.TK_LBRACKET, lexer.TK_RBRACKET);
                if c <= i + 2 { return -1 }
                if bound >= 0 && c - 1 > bound { return -1 }
                i = c;
                steps++;
            } else {
                return -1
            }
        } else if k == lexer.TK_LBRACKET {
            let c = skip_balanced(iso, i, lexer.TK_LBRACKET, lexer.TK_RBRACKET);
            if c <= i + 1 { return -1 }
            if bound >= 0 && c - 1 > bound { return -1 }
            i = c;
            steps++;
        } else {
            break
        }
    }
    if steps == 0 { return -1 }
    i
}

def delete_is_chain_cont_tok(k: long) -> bool {
    k == lexer.TK_DOT || k == lexer.TK_LBRACKET || k == lexer.TK_OPTCHAIN
}

// Compile an argument list beginning at '(' and emit a direct or method call.
def delete_compile_call(iso: isolate.Isolate, callee_r: long, this_r: long, is_this: bool, ln: long, cl: long) -> long {
    P_POS++;
    let dst = is_this ? this_r : callee_r;
    let arg_base = TEMP_TOP;
    let argc = 0;
    let spread = false;
    let spread_reg = -1;
    if cur(iso) != lexer.TK_RPAREN {
        while !P_ERR {
            if cur(iso) == lexer.TK_ELLIPSIS {
                if !spread {
                    spread = true;
                    spread_reg = t_alloc(iso);
                    emit(iso, OP_NEW_ARR, spread_reg, 0, 0, 8, ln, cl);
                }
                P_POS++;
                let sr = parse_assign(iso);
                emit(iso, OP_ARR_SPREAD, spread_reg, sr, 0, 0, ln, cl);
                TEMP_TOP--;
            } else if spread {
                let ar = parse_assign(iso);
                let tmp = t_alloc(iso);
                emit(iso, OP_ARR_PUSH, tmp, spread_reg, ar, 0, ln, cl);
                TEMP_TOP = spread_reg + 1;
            } else {
                let _ = parse_assign(iso);
                argc++;
            }
            if cur(iso) == lexer.TK_COMMA { P_POS++; if cur(iso) == lexer.TK_RPAREN || cur(iso) == lexer.TK_RBRACKET || cur(iso) == lexer.TK_RBRACE { break } } else { break }
        }
    }
    expect(iso, lexer.TK_RPAREN);
    if !P_ERR {
        if spread {
            if is_this { emit(iso, OP_CALL_SPREAD_THIS, dst, callee_r, spread_reg, this_r, ln, cl); }
            else { emit(iso, OP_CALL_SPREAD, dst, callee_r, spread_reg, 0, ln, cl); }
        } else {
            if is_this { emit(iso, OP_CALL_THIS, dst, callee_r, argc, (this_r & 255) | ((arg_base & 255) << 8), ln, cl); }
            else { emit(iso, OP_CALL, dst, callee_r, argc, arg_base, ln, cl); }
        }
    }
    TEMP_TOP = dst + 1;
    dst
}

// Compile a chain of calls and property/element accesses where the final
// property/element access is deleted. Handles optional-chain gates.
def delete_compile_chain(iso: isolate.Isolate, cur_r: long, ln: long, cl: long) -> long {
    let creg = cur_r;
    let jbase = DEL_TOP;
    let did_delete = false;
    TEMP_TOP = creg + 1;
    while !P_ERR {
        let k = cur(iso);
        let opt = false;
        if k == lexer.TK_OPTCHAIN {
            opt = true;
            P_POS++;
            k = cur(iso);
            let jg = emit(iso, OP_JNULLISH, 0, creg, 0, 0, ln, cl);
            if DEL_TOP >= 128 {
                fail_syntax(iso);
                break
            }
            DEL_JUMPS[DEL_TOP] = jg;
            DEL_TOP++;
        }
        if k == lexer.TK_DOT || (opt && lexer.tok_is_ident_name_kind(k)) {
            let keytok = P_POS;
            if k == lexer.TK_DOT {
                P_POS++;
                keytok = P_POS;
            }
            if !lexer.tok_is_ident_name_kind(tk(iso, keytok)) { fail_syntax(iso); break }
            let key = key_from_property_token(iso, keytok);
            P_POS++;
            if key < 0 { P_ERR = true; break }
            let nk = cur(iso);
            if nk == lexer.TK_LPAREN {
                let callee = t_alloc(iso);
                emit(iso, OP_GET_PROP, callee, creg, 0, key, ln, cl);
                let r = delete_compile_call(iso, callee, creg, true, ln, cl);
                if P_ERR { break }
                creg = r;
                TEMP_TOP = creg + 1;
            } else if delete_is_chain_cont_tok(nk) {
                emit(iso, OP_GET_PROP, creg, creg, 0, key, ln, cl);
                TEMP_TOP = creg + 1;
            } else {
                emit(iso, OP_DELETE_PROP, creg, creg, PARSE_STRICT != 0 ? 1 : 0, key, ln, cl);
                did_delete = true;
                break
            }
        } else if k == lexer.TK_LBRACKET {
            P_POS++;
            let keyr = parse_assign(iso);
            if P_ERR { break }
            expect(iso, lexer.TK_RBRACKET);
            if P_ERR { break }
            let nk = cur(iso);
            if nk == lexer.TK_LPAREN {
                let callee = t_alloc(iso);
                emit(iso, OP_GET_ELEM, callee, creg, keyr, 0, ln, cl);
                let r = delete_compile_call(iso, callee, creg, true, ln, cl);
                if P_ERR { break }
                creg = r;
                TEMP_TOP = creg + 1;
            } else if delete_is_chain_cont_tok(nk) {
                emit(iso, OP_GET_ELEM, creg, creg, keyr, 0, ln, cl);
                TEMP_TOP = creg + 1;
            } else {
                emit(iso, OP_DELETE_ELEM, creg, creg, keyr, PARSE_STRICT != 0 ? 1 : 0, ln, cl);
                did_delete = true;
                break
            }
        } else if k == lexer.TK_LPAREN {
            let r = delete_compile_call(iso, creg, -1, false, ln, cl);
            if P_ERR { break }
            creg = r;
            TEMP_TOP = creg + 1;
        } else {
            break
        }
    }
    if P_ERR {
        DEL_TOP = jbase;
        return 1
    }
    let true_pc = iso.bc_len;
    if did_delete && DEL_TOP > jbase {
        let jend = emit(iso, OP_JMP, 0, 0, 0, 0, ln, cl);
        true_pc = iso.bc_len;
        emit(iso, OP_MOVI, creg, 0, 0, 0, ln, cl);
        emit(iso, OP_NOT, creg, creg, 0, 0, ln, cl);
        let end_pc = iso.bc_len;
        patch_imm(iso, jend, end_pc);
    } else if !did_delete {
        emit(iso, OP_MOVI, creg, 0, 0, 0, ln, cl);
        emit(iso, OP_NOT, creg, creg, 0, 0, ln, cl);
    }
    for k in jbase..DEL_TOP { patch_imm(iso, DEL_JUMPS[k], true_pc); }
    DEL_TOP = jbase;
    TEMP_TOP = creg + 1;
    creg
}

def delete_compile_root_chain_call(iso: isolate.Isolate, root_tok: long, ln: long, cl: long) noalloc -> long {
    let obj = 0;
    P_POS = root_tok + 1;
    if tk(iso, root_tok) == lexer.TK_THIS {
        obj = t_alloc(iso);
        emit(iso, OP_THIS, obj, 0, 0, 0, ln, cl);
        TEMP_TOP = obj + 1;
    } else {
        obj = emit_load_var(iso, root_tok, false, ln, cl);
        if P_ERR { return 1 }
    }
    delete_compile_chain(iso, obj, ln, cl)
}

def delete_compile_steps(iso: isolate.Isolate, obj: long, steps_start: long, after_tok: long, ln: long, cl: long) noalloc -> long {
    let has_opt = false;
    let si = steps_start;
    while si < after_tok {
        let k = tk(iso, si);
        if k == lexer.TK_DOT {
            si += 2;
        } else if k == lexer.TK_OPTCHAIN {
            has_opt = true;
            if tk(iso, si + 1) == lexer.TK_LBRACKET {
                si = skip_balanced(iso, si + 1, lexer.TK_LBRACKET, lexer.TK_RBRACKET);
            } else {
                si += 2;
            }
        } else if k == lexer.TK_LBRACKET {
            si = skip_balanced(iso, si, lexer.TK_LBRACKET, lexer.TK_RBRACKET);
        } else {
            break
        }
    }
    if has_opt {
        let res = obj;
        let jbase = DEL_TOP;
        P_POS = steps_start;
        let cur = obj;
        let did_delete = false;
        while P_POS < after_tok && !P_ERR {
            let opt = false;
            let k = tk(iso, P_POS);
            if k == lexer.TK_OPTCHAIN {
                opt = true;
                P_POS++;
                k = tk(iso, P_POS);
            }
            if opt {
                let j = emit(iso, OP_JNULLISH, 0, cur, 0, 0, ln, cl);
                if DEL_TOP < 128 {
                    DEL_JUMPS[DEL_TOP] = j;
                    DEL_TOP++;
                }
            }
            if k == lexer.TK_DOT || (opt && lexer.tok_is_ident_name_kind(k)) {
                let keytok = P_POS;
                if k == lexer.TK_DOT {
                    keytok = P_POS + 1;
                    P_POS = P_POS + 2;
                } else {
                    P_POS = P_POS + 1;
                }
                if !lexer.tok_is_ident_name_kind(tk(iso, keytok)) { P_ERR = true; break }
                let key = key_from_property_token(iso, keytok);
                if key < 0 { P_ERR = true; break }
                if P_POS >= after_tok {
                    emit(iso, OP_DELETE_PROP, res, cur, PARSE_STRICT != 0 ? 1 : 0, key, ln, cl);
                    did_delete = true;
                    break
                }
                let nr = t_alloc(iso);
                emit(iso, OP_GET_PROP, nr, cur, 0, key, ln, cl);
                cur = nr;
                TEMP_TOP = nr + 1;
            } else if k == lexer.TK_LBRACKET {
                let close_tok = skip_balanced(iso, P_POS, lexer.TK_LBRACKET, lexer.TK_RBRACKET);
                P_POS++;
                let keyr = parse_assign(iso);
                if P_ERR { break }
                expect(iso, lexer.TK_RBRACKET);
                P_POS = close_tok;
                if close_tok >= after_tok {
                    emit(iso, OP_DELETE_ELEM, res, cur, keyr, PARSE_STRICT != 0 ? 1 : 0, ln, cl);
                    did_delete = true;
                    break
                }
                let nr = t_alloc(iso);
                emit(iso, OP_GET_ELEM, nr, cur, keyr, 0, ln, cl);
                cur = nr;
                TEMP_TOP = nr + 1;
            } else {
                P_ERR = true;
                break
            }
        }
        if P_ERR || !did_delete {
            DEL_TOP = jbase;
            P_ERR = true;
            return 1
        }
        let jend = emit(iso, OP_JMP, 0, 0, 0, 0, ln, cl);
        let short_pc = iso.bc_len;
        emit(iso, OP_MOVI, res, 0, 0, 0, ln, cl);
        emit(iso, OP_NOT, res, res, 0, 0, ln, cl);
        let end_pc = iso.bc_len;
        patch_imm(iso, jend, end_pc);
        for k in jbase..DEL_TOP { patch_imm(iso, DEL_JUMPS[k], short_pc); }
        DEL_TOP = jbase;
        TEMP_TOP = res + 1;
        return res
    }
    P_POS = steps_start;
    while P_POS < after_tok && !P_ERR {
        let k = tk(iso, P_POS);
        if k == lexer.TK_DOT {
            let key = key_from_property_token(iso, P_POS + 1);
            if key < 0 { P_ERR = true; return 1 }
            let next_pos = P_POS + 2;
            if next_pos >= after_tok {
                P_POS = next_pos;
                emit(iso, OP_DELETE_PROP, obj, obj, PARSE_STRICT != 0 ? 1 : 0, key, ln, cl);
                TEMP_TOP = obj + 1;
                return obj
            }
            let nr = t_alloc(iso);
            emit(iso, OP_GET_PROP, nr, obj, 0, key, ln, cl);
            obj = nr;
            TEMP_TOP = obj + 1;
            P_POS = next_pos;
        } else if k == lexer.TK_LBRACKET {
            let close_tok = skip_balanced(iso, P_POS, lexer.TK_LBRACKET, lexer.TK_RBRACKET);
            P_POS++;
            let keyr = parse_assign(iso);
            if P_ERR { return 1 }
            expect(iso, lexer.TK_RBRACKET);
            P_POS = close_tok;
            if close_tok >= after_tok {
                let res = t_alloc(iso);
                emit(iso, OP_DELETE_ELEM, res, obj, keyr, PARSE_STRICT != 0 ? 1 : 0, ln, cl);
                emit(iso, OP_MOV, obj, res, 0, 0, ln, cl);
                TEMP_TOP = obj + 1;
                return obj
            }
            let nr = t_alloc(iso);
            emit(iso, OP_GET_ELEM, nr, obj, keyr, 0, ln, cl);
            obj = nr;
            TEMP_TOP = obj + 1;
        } else {
            P_ERR = true;
            return 1
        }
    }
    obj
}

def delete_compile_root_chain(iso: isolate.Isolate, root_tok: long, after_tok: long, ln: long, cl: long) noalloc -> long {
    let obj = 0;
    P_POS = root_tok + 1;
    if tk(iso, root_tok) == lexer.TK_THIS {
        obj = t_alloc(iso);
        emit(iso, OP_THIS, obj, 0, 0, 0, ln, cl);
        TEMP_TOP = obj + 1;
    } else {
        obj = emit_load_var(iso, root_tok, false, ln, cl);
        if P_ERR { return 1 }
    }
    delete_compile_steps(iso, obj, root_tok + 1, after_tok, ln, cl)
}

def delete_eval_true(iso: isolate.Isolate, start_tok: long, saved_top: long, ln: long, cl: long) noalloc -> long {
    P_POS = start_tok;
    let _ = parse_unary(iso);
    if P_ERR { return 1 }
    TEMP_TOP = saved_top;
    t_const(iso, value.js_bool(true), ln, cl)
}

def parse_unary(iso: isolate.Isolate) noalloc -> long {
    if P_ERR { return 1 }
    if looks_like_arrow(iso) { return parse_arrow_dispatch(iso) }
    let k = cur(iso);
    let ln = cur_line(iso);
    let cl = cur_col(iso);
    if k == lexer.TK_BANG {
        P_POS++;
        let r = parse_unary(iso);
        emit(iso, OP_NOT, r, r, 0, 0, ln, cl);
        return r
    }
    if k == lexer.TK_MINUS {
        P_POS++;
        let r = parse_unary(iso);
        emit(iso, OP_NEG, r, r, 0, 0, ln, cl);
        return r
    }
    if k == lexer.TK_PLUS {
        P_POS++;
        let r = parse_unary(iso);
        emit(iso, OP_TO_NUMBER, r, r, 0, 0, ln, cl);
        return r
    }
    if k == lexer.TK_TILDE {
        P_POS++;
        let r = parse_unary(iso);
        emit(iso, OP_BNOT, r, r, 0, 0, ln, cl);
        return r
    }
    if k == lexer.TK_VOID {
        P_POS++;
        let _ = parse_unary(iso);
        TEMP_TOP--;
        let u = t_undefined(iso, ln, cl);
        return u
    }
    if k == lexer.TK_TYPEOF {
        P_POS++;
        // typeof undeclared identifier must not throw
        if is_binding_ident_tk(cur(iso)) && tk(iso, P_POS + 1) != lexer.TK_DOT && tk(iso, P_POS + 1) != lexer.TK_LBRACKET
            && tk(iso, P_POS + 1) != lexer.TK_LPAREN {
            let r = emit_load_var(iso, P_POS, true, ln, cl);
            P_POS++;
            emit(iso, OP_TYPEOF, r, r, 0, 0, ln, cl);
            return r
        }
        let r = parse_unary(iso);
        emit(iso, OP_TYPEOF, r, r, 0, 0, ln, cl);
        return r
    }
    if k == lexer.TK_DELETE {
        P_POS++;
        let saved_top = TEMP_TOP;
        let start = P_POS;
        if cur(iso) == lexer.TK_LPAREN {
            let open = start;
            let close_tok = skip_balanced(iso, open, lexer.TK_LPAREN, lexer.TK_RPAREN);
            if close_tok <= open + 1 { fail_syntax(iso); return 1 }
            let after_close = close_tok;
            let nk = tk(iso, after_close);
            if nk == lexer.TK_DOT || nk == lexer.TK_LBRACKET || nk == lexer.TK_OPTCHAIN || delete_after_extends(iso, after_close) {
                let need_call_chain = nk == lexer.TK_LPAREN;
                if nk == lexer.TK_DOT || nk == lexer.TK_LBRACKET || nk == lexer.TK_OPTCHAIN {
                    let steps_after = delete_scan_steps(iso, after_close, -1);
                    if steps_after >= 0 && !delete_after_extends(iso, steps_after) {
                        let root = parse_primary(iso);
                        if P_ERR { return 1 }
                        let res = delete_compile_steps(iso, root, after_close, steps_after, ln, cl);
                        if P_ERR { return 1 }
                        return res
                    }
                    need_call_chain = true;
                }
                if need_call_chain {
                    let root = parse_primary(iso);
                    if P_ERR { return 1 }
                    let res = delete_compile_chain(iso, root, ln, cl);
                    if P_ERR { return 1 }
                    return res
                }
                return delete_eval_true(iso, open, saved_top, ln, cl)
            }
            let inner_start = open + 1;
            let inner_end = close_tok - 2;
            while inner_start < inner_end && tk(iso, inner_start) == lexer.TK_LPAREN {
                let c2 = skip_balanced(iso, inner_start, lexer.TK_LPAREN, lexer.TK_RPAREN);
                if c2 - 1 == inner_end {
                    inner_start++;
                    inner_end--;
                } else { break }
            }
            if inner_start == inner_end && is_binding_ident_tk(tk(iso, inner_start)) {
                if PARSE_STRICT != 0 { fail_syntax(iso); return 1 }
                P_POS = close_tok;
                return t_const(iso, value.js_bool(false), ln, cl)
            }
            if inner_start < inner_end
                && (is_binding_ident_tk(tk(iso, inner_start)) || tk(iso, inner_start) == lexer.TK_THIS) {
                let after_inner = delete_scan_steps(iso, inner_start + 1, inner_end);
                if after_inner == inner_end + 1 {
                    let res = delete_compile_root_chain(iso, inner_start, after_inner, ln, cl);
                    if P_ERR { return 1 }
                    P_POS = close_tok;
                    return res
                }
            }
            return delete_eval_true(iso, open, saved_top, ln, cl)
        }
        if cur(iso) == lexer.TK_THIS || is_binding_ident_tk(cur(iso)) {
            let root_tok = P_POS;
            let root_is_ident = is_binding_ident_tk(cur(iso));
            let next1 = tk(iso, root_tok + 1);
            if next1 == lexer.TK_LPAREN {
                let res = delete_compile_root_chain_call(iso, root_tok, ln, cl);
                if P_ERR { return 1 }
                return res
            }
            if next1 == lexer.TK_DOT || next1 == lexer.TK_LBRACKET || next1 == lexer.TK_OPTCHAIN {
                let after = delete_scan_steps(iso, root_tok + 1, -1);
                if after >= 0 && !delete_after_extends(iso, after) {
                    let res = delete_compile_root_chain(iso, root_tok, after, ln, cl);
                    if P_ERR { return 1 }
                    return res
                }
                if after >= 0 || delete_after_extends(iso, root_tok + 1) {
                    if after < 0 || tk(iso, after) == lexer.TK_LPAREN {
                        let res = delete_compile_root_chain_call(iso, root_tok, ln, cl);
                        if P_ERR { return 1 }
                        return res
                    }
                    return delete_eval_true(iso, start, saved_top, ln, cl)
                }
                fail_syntax(iso);
                return 1
            }
            if delete_after_extends(iso, root_tok + 1) {
                return delete_eval_true(iso, start, saved_top, ln, cl)
            }
            if !root_is_ident {
                P_POS = root_tok + 1;
                return t_const(iso, value.js_bool(true), ln, cl)
            }
            if PARSE_STRICT != 0 { fail_syntax(iso); return 1 }
            P_POS = root_tok + 1;
            return t_const(iso, value.js_bool(false), ln, cl)
        }
        return delete_eval_true(iso, start, saved_top, ln, cl)
    }
    if k == lexer.TK_PLUSPLUS || k == lexer.TK_MINUSMINUS {
        let is_inc = k == lexer.TK_PLUSPLUS;
        P_POS++;
        if is_binding_ident_tk(cur(iso)) {
            let tok = P_POS;
            P_POS++;
            if forbid_arguments_tok(iso, tok) { return 1 }
            let st = lexer.tok_start(iso, tok);
            let nlen = lexer.tok_len(iso, tok);
            if PARSE_STRICT != 0 && strict_reserved_binding(iso, st, nlen) {
                fail_at(iso, tok);
                return 1
            }
            resolve_var(iso, st, nlen);
            let found = RES_FOUND; let hops = RES_HOPS; let slot = RES_SLOT; let is_const = RES_CONST;
            let atom = -1;
            if !found { atom = isolate.intern_atom(iso, st, nlen); }
            let old = t_alloc(iso);
            if found { emit(iso, OP_LOAD_ENV, old, hops, slot, 0, ln, cl); }
            else { emit(iso, OP_LOAD_GLOBAL, old, 0, 0, atom, ln, cl); }
            let one = t_alloc(iso);
            emit(iso, OP_MOVI, one, 0, 0, 1, ln, cl);
            emit(iso, is_inc ? OP_INC : OP_DEC, old, old, one, 0, ln, cl);
            if is_const { emit_const_assign_error(iso, old, ln, cl); }
            else if found { emit(iso, OP_STORE_ENV, old, hops, slot, 0, ln, cl); }
            else { emit_global_assign(iso, old, atom, ln, cl); }
            TEMP_TOP = old + 1;
            return old
        }
        // prefix on member: parse postfix lvalue via member chain
        // fall through to parse_unary for member then emit update after; simplified below
        fail_syntax(iso);
        return 1
    }
    if k == lexer.TK_AWAIT {
        if PARSE_FORMAL_ASYNC != 0 { fail_syntax(iso); return 1 }
        P_POS++;
        if PARSE_IN_ASYNC == 0 && in_any_function_scope() { fail_syntax(iso); return 1 }
        let r = parse_unary(iso);
        emit(iso, OP_AWAIT, r, r, 0, 0, ln, cl);
        return r
    }
    if k == lexer.TK_YIELD && PARSE_FORMAL_GEN != 0 { fail_syntax(iso); return 1 }
    if k == lexer.TK_YIELD && PARSE_IN_GENERATOR == 0 {
        if PARSE_STRICT != 0 || PARSE_IN_ASYNC != 0 { fail_syntax(iso); return 1 }
    }
    if k == lexer.TK_YIELD && PARSE_IN_GENERATOR != 0 {
        if PARSE_FORMAL_GEN != 0 { fail_syntax(iso); return 1 }
        if P_POS > 0 {
            let pk = tk(iso, P_POS - 1);
            if pk == lexer.TK_VOID || pk == lexer.TK_TYPEOF || pk == lexer.TK_DELETE
                || pk == lexer.TK_BANG || pk == lexer.TK_MINUS || pk == lexer.TK_PLUS
                || pk == lexer.TK_TILDE || pk == lexer.TK_AWAIT {
                fail_syntax(iso);
                return 1
            }
        }
        P_POS++;
        let is_star = false;
        if cur(iso) == lexer.TK_STAR { is_star = true; P_POS++; }
        let r = 0;
        if cur(iso) == lexer.TK_SEMI || cur(iso) == lexer.TK_RBRACE || cur(iso) == lexer.TK_RPAREN
            || cur(iso) == lexer.TK_COMMA || cur(iso) == lexer.TK_RBRACKET || cur(iso) == lexer.TK_EOF {
            r = t_undefined(iso, ln, cl);
        } else {
            r = parse_assign(iso);
        }
        if !is_star && PARSE_IN_ASYNC != 0 && PARSE_IN_GENERATOR != 0 {
            emit(iso, OP_AWAIT, r, r, 0, 0, ln, cl);
        }
        emit(iso, is_star ? OP_YIELD_STAR : OP_YIELD, r, r, 0, 0, ln, cl);
        return r
    }
    if k == lexer.TK_NEW {
        P_POS++;
        if cur(iso) == lexer.TK_DOT {
            // new.target
            P_POS++;
            if !lexer.tok_is_ident_name_kind(cur(iso)) { fail_syntax(iso); return 1 }
            P_POS++;
            let r = t_undefined(iso, ln, cl);
            return r
        }
        let callee = parse_member_for_new(iso);
        let arg_base = TEMP_TOP;
        let argc = 0;
        let spread = false;
        let spread_reg = -1;
        if cur(iso) == lexer.TK_LPAREN {
            P_POS++;
            if cur(iso) != lexer.TK_RPAREN {
                while !P_ERR {
                    if cur(iso) == lexer.TK_ELLIPSIS {
                        if !spread { spread = true; spread_reg = t_alloc(iso); emit(iso, OP_NEW_ARR, spread_reg, 0, 0, 8, ln, cl); }
                        P_POS++; let sr = parse_assign(iso); emit(iso, OP_ARR_SPREAD, spread_reg, sr, 0, 0, ln, cl); TEMP_TOP--;
                    } else if spread {
                        let ar = parse_assign(iso); let tmp = t_alloc(iso); emit(iso, OP_ARR_PUSH, tmp, spread_reg, ar, 0, ln, cl); TEMP_TOP = spread_reg + 1;
                    } else { let _ = parse_assign(iso); argc++; }
                    if cur(iso) == lexer.TK_COMMA { P_POS++; if cur(iso) == lexer.TK_RPAREN || cur(iso) == lexer.TK_RBRACKET || cur(iso) == lexer.TK_RBRACE { break } } else { break }
                }
            }
            expect(iso, lexer.TK_RPAREN);
        }
        if spread {
            emit(iso, OP_CONSTRUCT_SPREAD, callee, callee, spread_reg, 0, ln, cl);
        } else {
            emit(iso, OP_CONSTRUCT, callee, callee, argc, arg_base, ln, cl);
        }
        TEMP_TOP = callee + 1;
        return parse_postfix_from(iso, callee, false)
    }
    parse_postfix(iso)
}

// Parse callee expression for `new`: member/call chains without consuming top-level arg list.
def parse_member_for_new(iso: isolate.Isolate) noalloc -> long {
    let ln = cur_line(iso); let cl = cur_col(iso);
    let r = 0;
    if cur(iso) == lexer.TK_LPAREN {
        P_POS++;
        r = parse_expression(iso);
        expect(iso, lexer.TK_RPAREN);
    } else if cur(iso) == lexer.TK_NEW {
        r = parse_unary(iso);
    } else if cur(iso) == lexer.TK_FUNCTION || cur(iso) == lexer.TK_CLASS {
        r = parse_primary(iso);
    } else if is_binding_ident_tk(cur(iso)) || is_ident_name_tk(cur(iso)) {
        r = emit_load_var(iso, P_POS, false, ln, cl);
        P_POS++;
    } else if cur(iso) == lexer.TK_THIS {
        P_POS++;
        r = t_alloc(iso);
        emit(iso, OP_THIS, r, 0, 0, 0, ln, cl);
    } else {
        r = parse_primary(iso);
    }
    while !P_ERR && (cur(iso) == lexer.TK_DOT || cur(iso) == lexer.TK_LBRACKET) {
        if cur(iso) == lexer.TK_DOT {
            P_POS++;
            if !lexer.tok_is_ident_name_kind(cur(iso)) { fail_syntax(iso); break; }
            let key = key_from_property_token(iso, P_POS);
            P_POS++;
            emit(iso, OP_GET_PROP, r, r, 0, key, cur_line(iso), cur_col(iso));
        } else {
            P_POS++;
            let keyr = parse_assign(iso);
            expect(iso, lexer.TK_RBRACKET);
            emit(iso, OP_GET_ELEM, r, r, keyr, 0, cur_line(iso), cur_col(iso));
            TEMP_TOP = r + 1;
        }
        TEMP_TOP = r + 1;
    }
    r
}

// --- Method / function expression helpers ---
def emit_method_closure(iso: isolate.Isolate, is_async: bool, is_gen: bool, name_start: long, name_len: long, ln: long, cl: long, non_ctor: bool) noalloc -> long {
    PARSE_METHOD_NEXT = 1;
    let fn_id = compile_function_expr(iso, is_async, is_gen, false, name_start, name_len, ln, cl);
    if P_ERR { return 0 }
    if non_ctor {
        let p = iso.fn_base + fn_id * isolate.FN_STRIDE;
        isolate.wr64(p + 24, isolate.rd64(p + 24) | 16 | 32);
    }
    let r = t_alloc(iso);
    emit(iso, OP_MAKE_CLOSURE, r, 0, 0, fn_id, ln, cl);
    r
}

def parse_object_property_key(iso: isolate.Isolate) noalloc -> long {
    // returns atom id or -1 on error; if computed, caller handles first
    if cur(iso) == lexer.TK_LBRACKET { return -1 }
    let k = key_from_property_token(iso, P_POS);
    if k < 0 { fail_syntax(iso); return -1 }
    P_POS++;
    k
}

def parse_object_literal(iso: isolate.Isolate) noalloc -> long {
    let ln = cur_line(iso); let cl = cur_col(iso);
    expect(iso, lexer.TK_LBRACE);
    let obj = t_alloc(iso);
    emit(iso, OP_NEW_OBJ, obj, 0, 0, 0, ln, cl);
    while !P_ERR && cur(iso) != lexer.TK_RBRACE && cur(iso) != lexer.TK_EOF {
        if cur(iso) == lexer.TK_COMMA { P_POS++; continue; }
        if cur(iso) == lexer.TK_ELLIPSIS {
            P_POS++;
            let src = parse_assign(iso);
            emit(iso, OP_COPY_PROPS, obj, src, 0, 0, ln, cl);
            TEMP_TOP = obj + 1;
            if cur(iso) == lexer.TK_COMMA { P_POS++; }
            continue
        }
        let pln = cur_line(iso); let pcl = cur_col(iso);
        let accessor = 0; // 1 get, 2 set
        let is_async = false;
        let is_gen = false;
        // get/set accessor prefix: only if followed by property name/key then '('
        if (cur(iso) == lexer.TK_GET || cur(iso) == lexer.TK_SET) && tk(iso, P_POS + 1) != lexer.TK_COLON && tk(iso, P_POS + 1) != lexer.TK_COMMA && tk(iso, P_POS + 1) != lexer.TK_LPAREN {
            accessor = cur(iso) == lexer.TK_GET ? 1 : 2;
            P_POS++;
        } else if cur(iso) == lexer.TK_ASYNC && tk(iso, P_POS + 1) != lexer.TK_COLON && tk(iso, P_POS + 1) != lexer.TK_COMMA && tk(iso, P_POS + 1) != lexer.TK_LPAREN {
            is_async = true;
            P_POS++;
        }
        if cur(iso) == lexer.TK_STAR { is_gen = true; P_POS++; }
        let computed = false;
        let key_atom = -1;
        let key_reg = -1;
        let name_start = -1; let name_len = 0;
        if cur(iso) == lexer.TK_LBRACKET {
            computed = true;
            P_POS++;
            key_reg = parse_assign(iso);
            expect(iso, lexer.TK_RBRACKET);
        } else {
            let key_idx = P_POS;
            key_atom = key_from_property_token(iso, P_POS);
            if key_atom < 0 { P_ERR = true; break }
            name_start = lexer.tok_start(iso, key_idx);
            name_len = lexer.tok_len(iso, key_idx);
            P_POS++;
        }
        if cur(iso) == lexer.TK_COLON {
            P_POS++;
            let key_keep = key_reg;
            let val = parse_assign(iso);
            if computed {
                emit(iso, OP_DEFINE_DATA_DYN, obj, key_keep, val, 7, pln, pcl);
            } else if key_atom == isolate.intern_atom_str(iso, "__proto__") {
                emit(iso, OP_SET_PROTO, obj, val, 0, 0, pln, pcl);
            } else {
                emit(iso, OP_SET_OWN_DATA, obj, val, 7, key_atom, pln, pcl);
            }
            TEMP_TOP = obj + 1;
        } else if cur(iso) == lexer.TK_LPAREN {
            // method (or accessor function)
            let kr = key_reg;
            let fnr = emit_method_closure(iso, is_async, is_gen, name_start, name_len, pln, pcl, true);
            emit(iso, OP_SET_HOME, fnr, fnr, obj, 0, pln, pcl);
            if accessor == 0 {
                if computed { emit(iso, OP_DEFINE_DATA_DYN, obj, kr, fnr, 7, pln, pcl); }
                else { emit(iso, OP_SET_OWN_DATA, obj, fnr, 7, key_atom, pln, pcl); }
            } else {
                // getter/setter
                if computed {
                    if accessor == 1 {
                        emit(iso, OP_DEFINE_ACCESSOR_DYN, obj, kr, fnr, 14 | (255 << 8), pln, pcl);
                    } else {
                        emit(iso, OP_DEFINE_ACCESSOR_DYN, obj, kr, 255, 14 | ((fnr & 255) << 8), pln, pcl);
                    }
                    TEMP_TOP = obj + 1;
                } else {
                    if accessor == 1 {
                        emit(iso, OP_DEFINE_ACCESSOR, obj, fnr, 255, key_atom, pln, pcl);
                    } else {
                        emit(iso, OP_DEFINE_ACCESSOR, obj, 255, fnr, key_atom, pln, pcl);
                    }
                }
            }
            TEMP_TOP = obj + 1;
        } else {
            // shorthand property or get/set shorthand? If accessor and LPAREN not present, malformed.
            if accessor != 0 || computed || !is_binding_ident_tk(lexer.tok_kind(iso, P_POS - 1)) {
                // shorthand may be followed by no colon; use current atom key token position
            }
            // shorthand: identifier token is the previous token (if not computed)
            if computed { fail_syntax(iso); break; }
            let tok_idx = P_POS - 1;
            let tmp = emit_load_var(iso, tok_idx, false, pln, pcl);
            emit(iso, OP_SET_OWN_DATA, obj, tmp, 7, key_atom, pln, pcl);
            TEMP_TOP = obj + 1;
        }
        if cur(iso) == lexer.TK_COMMA { P_POS++; }
    }
    expect(iso, lexer.TK_RBRACE);
    obj
}

def parse_array_literal(iso: isolate.Isolate) noalloc -> long {
    let ln = cur_line(iso); let cl = cur_col(iso);
    expect(iso, lexer.TK_LBRACKET);
    let arr = t_alloc(iso);
    emit(iso, OP_NEW_ARR, arr, 0, 0, 8, ln, cl);
    while !P_ERR && cur(iso) != lexer.TK_RBRACKET && cur(iso) != lexer.TK_EOF {
        if cur(iso) == lexer.TK_COMMA {
            // elision hole -> push undefined
            let u = t_used_undefined(iso, ln, cl);
            let scratch = t_alloc(iso);
            emit(iso, OP_ARR_PUSH, scratch, arr, u, 0, ln, cl);
            TEMP_TOP = arr + 1;
            P_POS++;
            continue
        }
        if cur(iso) == lexer.TK_ELLIPSIS {
            P_POS++;
            let src = parse_assign(iso);
            emit(iso, OP_ARR_SPREAD, arr, src, 0, 0, ln, cl);
            TEMP_TOP = arr + 1;
        } else {
            let val = parse_assign(iso);
            let scratch = t_alloc(iso);
            emit(iso, OP_ARR_PUSH, scratch, arr, val, 0, ln, cl);
            TEMP_TOP = arr + 1;
        }
        if cur(iso) == lexer.TK_COMMA { P_POS++; }
    }
    expect(iso, lexer.TK_RBRACKET);
    arr
}

def t_used_undefined(iso: isolate.Isolate, ln: long, cl: long) noalloc -> long {
    let u = t_alloc(iso);
    emit(iso, OP_UNDEF, u, 0, 0, 0, ln, cl);
    u
}

def template_raw_invalid(iso: isolate.Isolate, start: long, n: long) noalloc -> bool {
    let i = start;
    let e = start + n;
    while i < e {
        let c = isolate.rd8(iso.src_base + i);
        if c == 13 {
            i++;
            if i < e && isolate.rd8(iso.src_base + i) == 10 { i++; }
            continue
        }
        if c != 92 {
            i++;
            continue
        }
        i++;
        if i >= e { return false }
        let d = isolate.rd8(iso.src_base + i);
        if d == 48 {
            if i + 1 < e {
                let nxt = isolate.rd8(iso.src_base + i + 1);
                if nxt >= 48 && nxt <= 57 { return true }
            }
            i++;
            continue
        }
        if d >= 49 && d <= 57 { return true }
        if d == 120 {
            if i + 2 >= e { return true }
            if hdigit(isolate.rd8(iso.src_base + i + 1)) < 0 || hdigit(isolate.rd8(iso.src_base + i + 2)) < 0 { return true }
            i += 3;
            continue
        }
        if d == 117 {
            if i + 1 < e && isolate.rd8(iso.src_base + i + 1) == 123 {
                let j = i + 2;
                let cnt = 0;
                let cp = 0;
                while j < e && isolate.rd8(iso.src_base + j) != 125 {
                    let h = hdigit(isolate.rd8(iso.src_base + j));
                    if h < 0 { return true }
                    cp = cp * 16 + h;
                    if cp > 0x10ffff { return true }
                    cnt++;
                    j++;
                }
                if cnt < 1 || j >= e || isolate.rd8(iso.src_base + j) != 125 { return true }
                i = j + 1;
                continue
            }
            if i + 4 >= e { return true }
            if hdigit(isolate.rd8(iso.src_base + i + 1)) < 0 || hdigit(isolate.rd8(iso.src_base + i + 2)) < 0
                || hdigit(isolate.rd8(iso.src_base + i + 3)) < 0 || hdigit(isolate.rd8(iso.src_base + i + 4)) < 0 {
                return true
            }
            i += 5;
            continue
        }
        i++;
        if d == 13 && i < e && isolate.rd8(iso.src_base + i) == 10 { i++; }
    }
    false
}

def validate_template_raw(iso: isolate.Isolate, start: long, n: long) noalloc -> void {
    let i = start;
    let e = start + n;
    while i < e && !P_ERR {
        let c = isolate.rd8(iso.src_base + i);
        if c == 13 {
            i++;
            if i < e && isolate.rd8(iso.src_base + i) == 10 { i++; }
            continue
        }
        if c != 92 {
            i++;
            continue
        }
        i++;
        if i >= e { return }
        let d = isolate.rd8(iso.src_base + i);
        if d == 48 {
            if i + 1 < e {
                let nxt = isolate.rd8(iso.src_base + i + 1);
                if nxt >= 48 && nxt <= 57 { fail_syntax(iso); return }
            }
            i++;
            continue
        }
        if d >= 49 && d <= 57 { fail_syntax(iso); return }
        if d == 120 {
            if i + 2 >= e { fail_syntax(iso); return }
            if hdigit(isolate.rd8(iso.src_base + i + 1)) < 0 || hdigit(isolate.rd8(iso.src_base + i + 2)) < 0 {
                fail_syntax(iso);
                return
            }
            i += 3;
            continue
        }
        if d == 117 {
            if i + 1 < e && isolate.rd8(iso.src_base + i + 1) == 123 {
                let j = i + 2;
                let cnt = 0;
                let cp = 0;
                while j < e && isolate.rd8(iso.src_base + j) != 125 {
                    let h = hdigit(isolate.rd8(iso.src_base + j));
                    if h < 0 { fail_syntax(iso); return }
                    cp = cp * 16 + h;
                    if cp > 0x10ffff { fail_syntax(iso); return }
                    cnt++;
                    j++;
                }
                if cnt < 1 || j >= e || isolate.rd8(iso.src_base + j) != 125 {
                    fail_syntax(iso);
                    return
                }
                i = j + 1;
                continue
            }
            if i + 4 >= e { fail_syntax(iso); return }
            if hdigit(isolate.rd8(iso.src_base + i + 1)) < 0 || hdigit(isolate.rd8(iso.src_base + i + 2)) < 0
                || hdigit(isolate.rd8(iso.src_base + i + 3)) < 0 || hdigit(isolate.rd8(iso.src_base + i + 4)) < 0 {
                fail_syntax(iso);
                return
            }
            i += 5;
            continue
        }
        i++;
        if d == 13 && i < e && isolate.rd8(iso.src_base + i) == 10 { i++; }
    }
}

def parse_template_literal(iso: isolate.Isolate) noalloc -> long {
    let ln = cur_line(iso); let cl = cur_col(iso);
    let k = cur(iso);
    if k == lexer.TK_TEMPLATE_NOSUB {
        let st = lexer.tok_start(iso, P_POS);
        let n = lexer.tok_len(iso, P_POS);
        validate_template_raw(iso, st, n);
        if P_ERR { return 1 }
        P_POS++;
        let sh = alloc_decoded_string(iso, st, n, true, false);
        if sh == 0 { P_ERR = true; return 1 }
        let cid = isolate.add_const(iso, sh);
        if cid < 0 { P_ERR = true; return 1 }
        let r = t_alloc(iso);
        emit(iso, OP_LOAD_CONST, r, 0, 0, cid, ln, cl);
        return r
    }
    // HEAD + substitutions + TAIL
    let st = lexer.tok_start(iso, P_POS);
    let n = lexer.tok_len(iso, P_POS);
    validate_template_raw(iso, st, n);
    if P_ERR { return 1 }
    let head = alloc_decoded_string(iso, st, n, true, false);
    if head == 0 { P_ERR = true; return 1 }
    let r = t_const(iso, head, ln, cl);
    P_POS++;
    while !P_ERR {
        let expr = parse_assign(iso);
        emit(iso, OP_TO_STRING, expr, expr, 0, 0, ln, cl);
        emit(iso, OP_ADD, r, r, expr, 0, ln, cl);
        TEMP_TOP = r + 1;
        if cur(iso) == lexer.TK_TEMPLATE_MIDDLE {
            let mst = lexer.tok_start(iso, P_POS);
            let mn = lexer.tok_len(iso, P_POS);
            P_POS++;
            if mn > 0 {
                validate_template_raw(iso, mst, mn);
                if P_ERR { break }
                let seg = alloc_decoded_string(iso, mst, mn, true, false);
                let sr = t_const(iso, seg, ln, cl);
                emit(iso, OP_ADD, r, r, sr, 0, ln, cl);
                TEMP_TOP = r + 1;
            }
            continue
        }
        if cur(iso) == lexer.TK_TEMPLATE_TAIL {
            let tst = lexer.tok_start(iso, P_POS);
            let tn = lexer.tok_len(iso, P_POS);
            P_POS++;
            if tn > 0 {
                validate_template_raw(iso, tst, tn);
                if P_ERR { break }
                let seg = alloc_decoded_string(iso, tst, tn, true, false);
                let sr = t_const(iso, seg, ln, cl);
                emit(iso, OP_ADD, r, r, sr, 0, ln, cl);
                TEMP_TOP = r + 1;
            }
            break
        }
        fail_syntax(iso);
        break
    }
    r
}

def parse_primary(iso: isolate.Isolate) noalloc -> long {
    if P_ERR { return 1 }
    let k = cur(iso);
    let ln = cur_line(iso);
    let cl = cur_col(iso);
    if k == lexer.TK_INT || k == lexer.TK_FLOAT {
        let v = numeric_token_jsvalue(iso, P_POS);
        P_POS++;
        return t_const(iso, v, ln, cl)
    }
    if k == lexer.TK_BIGINT {
        let st = lexer.tok_start(iso, P_POS);
        let n = lexer.tok_len(iso, P_POS);
        P_POS++;
        sbuf_reset();
        for i in 0..n {
            let c = isolate.rd8(iso.src_base + st + i);
            if c != 95 && c != 110 && c != 78 { sbuf_put(c); }
        }
        let sh = isolate.alloc_str_bytes(iso, ptr_addr(&SBUF[0]), SBUF_LEN, true);
        if sh == 0 { P_ERR = true; return 1 }
        let cid = isolate.add_const(iso, sh);
        if cid < 0 { P_ERR = true; return 1 }
        let base = t_alloc(iso);
        emit(iso, OP_LOAD_CONST, base, 0, 0, cid, ln, cl);
        emit(iso, OP_LOAD_GLOBAL, base + 1, 0, 0, isolate.intern_atom_str(iso, "BigInt"), ln, cl);
        emit(iso, OP_CALL, base, base + 1, 1, base, ln, cl);
        TEMP_TOP = base + 1;
        return base
    }
    if k == lexer.TK_STR {
        let st = lexer.tok_start(iso, P_POS);
        let n = lexer.tok_len(iso, P_POS);
        P_POS++;
        let sh = alloc_decoded_string(iso, st, n, false, false);
        if sh == 0 { P_ERR = true; return 1 }
        let cid = isolate.add_const(iso, sh);
        if cid < 0 { P_ERR = true; return 1 }
        let r = t_alloc(iso);
        emit(iso, OP_LOAD_CONST, r, 0, 0, cid, ln, cl);
        return r
    }
    if k == lexer.TK_TRUE {
        P_POS++;
        let v = value.js_bool(true);
        let cid = isolate.add_const(iso, v);
        if cid < 0 { P_ERR = true; return 1 }
        let r = t_alloc(iso);
        emit(iso, OP_LOAD_CONST, r, 0, 0, cid, ln, cl);
        return r
    }
    if k == lexer.TK_FALSE {
        P_POS++;
        let v = value.js_bool(false);
        let cid = isolate.add_const(iso, v);
        if cid < 0 { P_ERR = true; return 1 }
        let r = t_alloc(iso);
        emit(iso, OP_LOAD_CONST, r, 0, 0, cid, ln, cl);
        return r
    }
    if k == lexer.TK_NULL {
        P_POS++;
        return t_const(iso, value.js_null(), ln, cl)
    }
    if k == lexer.TK_UNDEF {
        P_POS++;
        return t_used_undefined(iso, ln, cl)
    }
    if k == lexer.TK_THIS {
        P_POS++;
        let r = t_alloc(iso);
        emit(iso, OP_THIS, r, 0, 0, 0, ln, cl);
        return r
    }
    if k == lexer.TK_SUPER {
        // Super as primary; parse_postfix handles via special path.
        let r = t_alloc(iso);
        emit(iso, OP_THIS, r, 0, 0, 0, ln, cl);
        return r
    }
    if k == lexer.TK_LBRACKET { return parse_array_literal(iso) }
    if k == lexer.TK_LBRACE { return parse_object_literal(iso) }
    if k == lexer.TK_TEMPLATE_NOSUB || k == lexer.TK_TEMPLATE_HEAD { return parse_template_literal(iso) }
    if k == lexer.TK_LPAREN {
        if looks_like_arrow(iso) { return parse_arrow_dispatch(iso) }
        P_POS++;
        let r = parse_expression(iso);
        expect(iso, lexer.TK_RPAREN);
        return r
    }
    if k == lexer.TK_FUNCTION {
        P_POS++;
        let is_gen = false;
        if cur(iso) == lexer.TK_STAR { is_gen = true; P_POS++; }
        let ns = -1; let nl = 0;
        if is_binding_ident_tk(cur(iso)) {
            ns = lexer.tok_start(iso, P_POS);
            nl = lexer.tok_len(iso, P_POS);
            P_POS++;
        }
        let fn_id = compile_function_expr(iso, false, is_gen, false, ns, nl, ln, cl);
        if P_ERR { return 1 }
        let r = t_alloc(iso);
        emit(iso, OP_MAKE_CLOSURE, r, 0, 0, fn_id, ln, cl);
        return r
    }
    if k == lexer.TK_ASYNC && tk(iso, P_POS + 1) == lexer.TK_FUNCTION {
        P_POS += 2;
        let is_gen = false;
        if cur(iso) == lexer.TK_STAR { is_gen = true; P_POS++; }
        let ns = -1; let nl = 0;
        if is_binding_ident_tk(cur(iso)) {
            ns = lexer.tok_start(iso, P_POS);
            nl = lexer.tok_len(iso, P_POS);
            P_POS++;
        }
        let fn_id = compile_function_expr(iso, true, is_gen, false, ns, nl, ln, cl);
        if P_ERR { return 1 }
        let r = t_alloc(iso);
        emit(iso, OP_MAKE_CLOSURE, r, 0, 0, fn_id, ln, cl);
        return r
    }
    if k == lexer.TK_CLASS {
        return parse_class_expression(iso, ln, cl)
    }
    if k == lexer.TK_REGEX {
        let st = lexer.tok_start(iso, P_POS);
        let total = lexer.tok_len(iso, P_POS);
        let blen = lexer.tok_regex_body_len(iso, P_POS);
        P_POS++;
        let pat_sh = isolate.alloc_str_from_slice(iso, st + 1, blen, true);
        let fstart = st + 1 + blen + 1;
        let flen = total - blen - 2;
        if flen < 0 { flen = 0; }
        let flags_sh = isolate.alloc_str_from_slice(iso, fstart, flen, true);
        if pat_sh == 0 || flags_sh == 0 { P_ERR = true; return 1 }
        let pc = isolate.add_const(iso, pat_sh);
        let fc = isolate.add_const(iso, flags_sh);
        if pc < 0 || fc < 0 { P_ERR = true; return 1 }
        let base = t_alloc(iso);
        emit(iso, OP_LOAD_CONST, base, 0, 0, pc, ln, cl);
        emit(iso, OP_LOAD_CONST, base + 1, 0, 0, fc, ln, cl);
        emit(iso, OP_LOAD_GLOBAL, base + 2, 0, 0, isolate.intern_atom_str(iso, "RegExp"), ln, cl);
        emit(iso, OP_CONSTRUCT, base, base + 2, 2, base, ln, cl);
        TEMP_TOP = base + 1;
        return base
    }
    if is_binding_ident_tk(k) || is_ident_name_tk(k) {
        if binding_token_forbidden(iso, P_POS) { fail_syntax(iso); return 1 }
        // identifier reference (contextual keywords allowed)
        let r = emit_load_var(iso, P_POS, false, ln, cl);
        P_POS++;
        // arrow single-param handled at parse_assign, but could appear nested after operators
        return r
    }
    fail_syntax(iso);
    1
}

// --- Control-flow patch helpers ---
let CTRL_BRK_HEAD: [long; 64] = [-1; 64];
let CTRL_CONT_HEAD: [long; 64] = [-1; 64];
let CTRL_BRK_DEPTH: [long; 64] = [0; 64];
let CTRL_CONT_DEPTH: [long; 64] = [0; 64];
let CTRL_IS_SWITCH: [long; 64] = [0; 64];
let CTRL_LABEL_START: [long; 64] = [0; 64];
let CTRL_LABEL_LEN: [long; 64] = [0; 64];
let CTRL_FIN_DEPTH: [long; 64] = [0; 64];
let BRK_REC_PC: [long; 512] = [0; 512];
let BRK_REC_NEXT: [long; 512] = [-1; 512];
let BRK_TOP = 0;
let CONT_REC_PC: [long; 512] = [0; 512];
let CONT_REC_NEXT: [long; 512] = [-1; 512];
let CONT_TOP = 0;
let PENDING_LABEL_START = 0;
let PENDING_LABEL_LEN = 0;

def ctrl_add_break(iso: isolate.Isolate, d: long, pc: long) noalloc -> void {
    if d < 0 || d >= LOOP_DEPTH { P_ERR = true; return; }
    if BRK_TOP >= 512 { P_ERR = true; return; }
    BRK_REC_PC[BRK_TOP] = pc;
    BRK_REC_NEXT[BRK_TOP] = CTRL_BRK_HEAD[d];
    CTRL_BRK_HEAD[d] = BRK_TOP;
    BRK_TOP++;
}
def ctrl_add_continue(iso: isolate.Isolate, d: long, pc: long) noalloc -> void {
    if d < 0 || d >= LOOP_DEPTH { P_ERR = true; return; }
    if CONT_TOP >= 512 { P_ERR = true; return; }
    CONT_REC_PC[CONT_TOP] = pc;
    CONT_REC_NEXT[CONT_TOP] = CTRL_CONT_HEAD[d];
    CTRL_CONT_HEAD[d] = CONT_TOP;
    CONT_TOP++;
}

def emit_pop_envs(iso: isolate.Isolate, count: long, ln: long, cl: long) noalloc -> void {
    let i = 0;
    while i < count {
        emit(iso, OP_POP_ENV, 0, 0, 0, 0, ln, cl);
        i++;
    }
}
def emit_pop_envs_keep(iso: isolate.Isolate, count: long, ln: long, cl: long) noalloc -> void {
    let i = 0;
    while i < count {
        emit(iso, OP_POP_ENV_KEEP, 0, 0, 0, 0, ln, cl);
        i++;
    }
}

def current_env_depth() noalloc -> long { SC_ENV_DEPTH[P_SCOPE] }

def find_ctrl_for_label(iso: isolate.Isolate, lstart: long, llen: long, is_continue: bool) noalloc -> long {
    let d = LOOP_DEPTH - 1;
    while d >= 0 {
        if CTRL_LABEL_LEN[d] > 0 && eq_slice(iso, CTRL_LABEL_START[d], CTRL_LABEL_LEN[d], lstart, llen) {
            if !is_continue || CTRL_IS_SWITCH[d] == 0 { return d }
        }
        d--;
    }
    // unlabeled: nearest loop (break can target switch too)
    d = LOOP_DEPTH - 1;
    while d >= 0 {
        if is_continue && CTRL_IS_SWITCH[d] != 0 { d--; continue; }
        return d
    }
    return -1
}

// Patch all break/continue records of a context to targets.
def ctrl_patch_break(iso: isolate.Isolate, depth: long, target: long) noalloc -> void {
    let b = CTRL_BRK_HEAD[depth];
    while b >= 0 {
        patch_imm(iso, BRK_REC_PC[b], target);
        b = BRK_REC_NEXT[b];
    }
    CTRL_BRK_HEAD[depth] = -1;
}
def ctrl_patch_cont(iso: isolate.Isolate, depth: long, target: long) noalloc -> void {
    let c = CTRL_CONT_HEAD[depth];
    while c >= 0 {
        patch_imm(iso, CONT_REC_PC[c], target);
        c = CONT_REC_NEXT[c];
    }
    CTRL_CONT_HEAD[depth] = -1;
}

def ctrl_push(iso: isolate.Isolate, is_switch: bool, break_depth: long, cont_depth: long) noalloc -> void {
    if LOOP_DEPTH >= 64 { P_ERR = true; return }
    let d = LOOP_DEPTH;
    CTRL_BRK_HEAD[d] = -1;
    CTRL_CONT_HEAD[d] = -1;
    CTRL_IS_SWITCH[d] = is_switch ? 1 : 0;
    CTRL_BRK_DEPTH[d] = break_depth;
    CTRL_CONT_DEPTH[d] = cont_depth;
    CTRL_LABEL_START[d] = PENDING_LABEL_START;
    CTRL_LABEL_LEN[d] = PENDING_LABEL_LEN;
    CTRL_FIN_DEPTH[d] = FIN_COUNT;
    PENDING_LABEL_START = 0; PENDING_LABEL_LEN = 0;
    LOOP_DEPTH++;
}

def ctrl_pop() noalloc -> void { if LOOP_DEPTH > 0 { LOOP_DEPTH--; } }

def parse_expression(iso: isolate.Isolate) noalloc -> long {
    let r = parse_assign(iso);
    while !P_ERR && cur(iso) == lexer.TK_COMMA {
        P_POS++;
        TEMP_TOP--;
        r = parse_assign(iso);
    }
    r
}

// --- Variable declarations ---
def parse_var_decl(iso: isolate.Isolate, kind: long, consume_semi: bool) noalloc -> void {
    let ln = cur_line(iso);
    let cl = cur_col(iso);
    P_POS++; // let/const/var
    let vflags = 0;
    let is_const = false;
    let is_lex = false;
    if kind == lexer.TK_CONST { vflags = 17; is_const = true; is_lex = true; }
    else if kind == lexer.TK_LET { vflags = 16; is_lex = true; }
    while !P_ERR {
        let pstart = P_POS;
        let pend = skip_binding_pattern(iso, pstart);
        // Ensure names exist in current scope (pre-scan normally did this already).
        let before = V_TOP;
        // Determine target scope: var declarations belong to nearest function/global scope.
        let tgt = P_SCOPE;
        if kind == lexer.TK_VAR {
            tgt = P_SCOPE;
            while tgt > 0 && SC_KIND[tgt] != SK_FUNCTION && SC_KIND[tgt] != SK_GLOBAL { tgt = SC_PARENT[tgt]; }
        }
        let _ = scan_pattern(iso, pstart, tgt, vflags);
        // Initialize any newly added lexical slots to TDZ at this point (fallback for unscanned scopes).
        if is_lex {
            for i in before..V_TOP {
                emit(iso, OP_INIT_TDZ, 0, 0, V_SLOT[i], 0, ln, cl);
            }
        }
        P_POS = pend;
        let val_r = 0;
        if cur(iso) == lexer.TK_EQ {
            P_POS++;
            val_r = parse_assign(iso);
        } else {
            if is_const { fail_syntax(iso); return }
            val_r = t_used_undefined(iso, ln, cl);
        }
        let init_end = P_POS;
        P_POS = pstart;
        compile_pattern_core(iso, val_r, true, is_const, ln, cl);
        if P_POS != pend && cur(iso) != lexer.TK_EQ {
            // compile_pattern_core may leave P_POS at end of pattern; fine
        }
        P_POS = init_end;
        TEMP_TOP = 1;
        if cur(iso) == lexer.TK_COMMA { P_POS++; continue }
        break
    }
    if consume_semi && cur(iso) == lexer.TK_SEMI { P_POS++; }
}

// --- Block statement ---
def parse_block(iso: isolate.Isolate) noalloc -> void {
    let ln = cur_line(iso); let cl = cur_col(iso);
    expect(iso, lexer.TK_LBRACE);
    let close = skip_balanced(iso, P_POS - 1, lexer.TK_LBRACE, lexer.TK_RBRACE) - 1;
    scope_push(SK_BLOCK);
    scan_block_decls(iso, P_POS, close, P_SCOPE, false);
    if SC_VAR_COUNT[P_SCOPE] > 0 {
        scope_activate_env(iso);
        let saved_temp = TEMP_TOP;
        emit_tdz_inits(iso, P_SCOPE, ln, cl);
        emit_hoisted_fns(iso, P_SCOPE, ln, cl);
        TEMP_TOP = saved_temp;
    }
    while !P_ERR && cur(iso) != lexer.TK_RBRACE && cur(iso) != lexer.TK_EOF {
        parse_stmt(iso);
    }
    expect(iso, lexer.TK_RBRACE);
    // Any break/continue records added inside this block are handled by enclosing loops;
    // do not reset loop depth. Scope pop emits env pop.
    scope_pop(iso, true);
}

// --- Statements ---
def fn_base_env_depth() noalloc -> long {
    let s = P_SCOPE;
    while s >= 0 {
        if SC_KIND[s] == SK_FUNCTION || SC_KIND[s] == SK_GLOBAL { return SC_ENV_DEPTH[s] }
        s = SC_PARENT[s];
    }
    0
}

def parse_semicolon(iso: isolate.Isolate) noalloc -> void {
    if cur(iso) == lexer.TK_SEMI { P_POS++; return }
    let k = cur(iso);
    if k == lexer.TK_EOF || k == lexer.TK_RBRACE { return }
    if P_POS > 0 && lexer.tok_line(iso, P_POS) > lexer.tok_line(iso, P_POS - 1) { return }
    fail_syntax(iso);
}

def emit_finallys_above(iso: isolate.Isolate, base_depth: long, ln: long, cl: long) noalloc -> void {
    let i = FIN_COUNT - 1;
    while i >= base_depth && !P_ERR {
        let saved_pos = P_POS;
        let saved_scope = P_SCOPE;
        let saved_temp = TEMP_TOP;
        let saved_fin = FIN_COUNT;
        FIN_COUNT = i; // a return/break inside this finally only runs enclosing finally blocks
        P_POS = FIN_TOK[i];
        parse_block(iso);
        P_POS = saved_pos;
        P_SCOPE = saved_scope;
        TEMP_TOP = saved_temp;
        FIN_COUNT = saved_fin;
        i--;
    }
}

def parse_return_stmt(iso: isolate.Isolate) noalloc -> void {
    let ln = cur_line(iso); let cl = cur_col(iso);
    P_POS++;
    let r = 0;
    let had_expr = false;
    if cur(iso) == lexer.TK_SEMI || cur(iso) == lexer.TK_RBRACE || cur(iso) == lexer.TK_EOF
        || cur(iso) == lexer.TK_CASE || cur(iso) == lexer.TK_DEFAULT {
        r = t_used_undefined(iso, ln, cl);
    } else {
        r = parse_expression(iso);
        had_expr = true;
    }
    if had_expr && PARSE_IN_ASYNC != 0 && PARSE_IN_GENERATOR != 0 {
        emit(iso, OP_AWAIT_ALWAYS, r, r, 0, 0, ln, cl);
    }
    if FIN_COUNT > 0 {
        emit(iso, OP_MOV, 60, r, 0, 0, ln, cl);
        emit_finallys_above(iso, 0, ln, cl);
        r = 60;
    }
    let diff = current_env_depth() - fn_base_env_depth();
    if diff > 0 { emit_pop_envs_keep(iso, diff, ln, cl); }
    if PARSE_IN_ASYNC != 0 && PARSE_IN_GENERATOR == 0 { emit(iso, OP_ASYNC_RET, 0, r, 0, 0, ln, cl); }
    else { emit(iso, OP_RET, 0, r, 0, 0, ln, cl); }
    parse_semicolon(iso);
}

def parse_break_continue(iso: isolate.Isolate, is_continue: bool) noalloc -> void {
    let ln = cur_line(iso); let cl = cur_col(iso);
    P_POS++;
    let lstart = 0; let llen = 0;
    if is_binding_ident_tk(cur(iso)) {
        lstart = lexer.tok_start(iso, P_POS);
        llen = lexer.tok_len(iso, P_POS);
        P_POS++;
    }
    let target = -1;
    if llen > 0 {
        target = find_ctrl_for_label(iso, lstart, llen, is_continue);
    } else {
        target = find_ctrl_for_label(iso, 0, 0, is_continue);
    }
    if target < 0 { fail_syntax(iso); return; }
    let depth_target = is_continue ? CTRL_CONT_DEPTH[target] : CTRL_BRK_DEPTH[target];
    if FIN_COUNT > CTRL_FIN_DEPTH[target] { emit_finallys_above(iso, CTRL_FIN_DEPTH[target], ln, cl); }
    let diff = current_env_depth() - depth_target;
    if diff > 0 { emit_pop_envs(iso, diff, ln, cl); }
    let pc = emit(iso, OP_JMP, 0, 0, 0, 0, ln, cl);
    if is_continue { ctrl_add_continue(iso, target, pc); }
    else { ctrl_add_break(iso, target, pc); }
    parse_semicolon(iso);
}

def parse_while_stmt(iso: isolate.Isolate) noalloc -> void {
    let ln = cur_line(iso); let cl = cur_col(iso);
    P_POS++;
    let outer_depth = current_env_depth();
    let cond_pc = iso.bc_len;
    expect(iso, lexer.TK_LPAREN);
    let cond = parse_expression(iso);
    expect(iso, lexer.TK_RPAREN);
    let jz = emit(iso, OP_JZ, 0, cond, 0, 0, ln, cl);
    let saved_temp = TEMP_TOP;
    TEMP_TOP = 1;
    ctrl_push(iso, false, outer_depth, outer_depth);
    parse_stmt(iso);
    emit(iso, OP_JMP, 0, 0, 0, cond_pc, ln, cl);
    let exit = iso.bc_len;
    patch_imm(iso, jz, exit);
    ctrl_patch_break(iso, LOOP_DEPTH - 1, exit);
    ctrl_patch_cont(iso, LOOP_DEPTH - 1, cond_pc);
    ctrl_pop();
    TEMP_TOP = saved_temp;
}

def parse_do_stmt(iso: isolate.Isolate) noalloc -> void {
    let ln = cur_line(iso); let cl = cur_col(iso);
    P_POS++;
    let outer_depth = current_env_depth();
    let body_pc = iso.bc_len;
    ctrl_push(iso, false, outer_depth, outer_depth);
    parse_stmt(iso);
    expect(iso, lexer.TK_WHILE);
    expect(iso, lexer.TK_LPAREN);
    let cond_pc = iso.bc_len;
    ctrl_patch_cont(iso, LOOP_DEPTH - 1, cond_pc);
    let cond = parse_expression(iso);
    expect(iso, lexer.TK_RPAREN);
    if cur(iso) == lexer.TK_SEMI { P_POS++; }
    emit(iso, OP_JNZ, 0, cond, 0, body_pc, ln, cl);
    let exit = iso.bc_len;
    ctrl_patch_break(iso, LOOP_DEPTH - 1, exit);
    ctrl_pop();
}

// Scan a for(...) header for a top-level `in` or `of`; returns token index or -1.
def scan_for_inof(iso: isolate.Isolate, start: long) noalloc -> long {
    let i = start;
    let dp = 0; let db = 0; let dc = 0;
    while i < iso.tok_len {
        let k = tk(iso, i);
        if dp == 0 && db == 0 && dc == 0 {
            if k == lexer.TK_IN || k == lexer.TK_OF { return i }
            if k == lexer.TK_SEMI || k == lexer.TK_RPAREN || k == lexer.TK_EOF { return -1 }
            if k == lexer.TK_EQ { // initialization present => classic for
                // continue scanning; `in` cannot appear at top after =? could in expression, so stop
                return -1
            }
        }
        if k == lexer.TK_LPAREN { dp++; }
        else if k == lexer.TK_RPAREN { if dp > 0 { dp--; } else { return -1 } }
        else if k == lexer.TK_LBRACKET { db++; }
        else if k == lexer.TK_RBRACKET { if db > 0 { db--; } }
        else if k == lexer.TK_LBRACE { dc++; }
        else if k == lexer.TK_RBRACE { if dc > 0 { dc--; } }
        i++;
    }
    return -1
}

def parse_for_stmt(iso: isolate.Isolate) noalloc -> void {
    let ln = cur_line(iso); let cl = cur_col(iso);
    P_POS++; // for
    let for_await = false;
    if cur(iso) == lexer.TK_AWAIT { for_await = true; P_POS++; }
    expect(iso, lexer.TK_LPAREN);
    let outer_depth = current_env_depth();
    let op_idx = scan_for_inof(iso, P_POS);
    if op_idx >= 0 { parse_for_inof(iso, op_idx, outer_depth, ln, cl, for_await); return }
    if for_await { fail_syntax(iso); return }
    // Classic for
    scope_push(SK_LOOP);
    if cur(iso) == lexer.TK_LET || cur(iso) == lexer.TK_CONST {
        // pre-scan declarations in init clause up to ';'
        let semi = skip_expr_to(iso, P_POS, lexer.TK_SEMI, lexer.TK_RPAREN, lexer.TK_EOF, -1);
        let kind = cur(iso);
        let i = P_POS + 1;
        let is_const = kind == lexer.TK_CONST;
        while i < semi && tk(iso, i) != lexer.TK_EOF {
            i = scan_pattern(iso, i, P_SCOPE, is_const ? 17 : 16);
            if tk(iso, i) == lexer.TK_EQ { i = skip_expr_to(iso, i + 1, lexer.TK_COMMA, lexer.TK_SEMI, lexer.TK_EOF, -1); }
            if tk(iso, i) == lexer.TK_COMMA { i++; } else { break }
        }
        scope_activate_env(iso);
        emit_tdz_inits(iso, P_SCOPE, ln, cl);
        parse_var_decl(iso, kind, false);
    } else if cur(iso) == lexer.TK_VAR {
        parse_var_decl(iso, lexer.TK_VAR, false);
    } else if cur(iso) != lexer.TK_SEMI {
        let _ = parse_expression(iso);
    }
    expect(iso, lexer.TK_SEMI);
    let cond_pc = iso.bc_len;
    let jz_exit = -1;
    if cur(iso) != lexer.TK_SEMI {
        let cond = parse_expression(iso);
        jz_exit = emit(iso, OP_JZ, 0, cond, 0, 0, ln, cl);
    }
    expect(iso, lexer.TK_SEMI);
    let jmp_body = emit(iso, OP_JMP, 0, 0, 0, 0, ln, cl);
    let step_pc = iso.bc_len;
    if cur(iso) != lexer.TK_RPAREN { let _ = parse_expression(iso); }
    expect(iso, lexer.TK_RPAREN);
    emit(iso, OP_JMP, 0, 0, 0, cond_pc, ln, cl);
    patch_imm(iso, jmp_body, iso.bc_len);
    TEMP_TOP = 1;
    ctrl_push(iso, false, outer_depth, current_env_depth());
    parse_stmt(iso);
    emit(iso, OP_JMP, 0, 0, 0, step_pc, ln, cl);
    let pop_pc = iso.bc_len;
    scope_pop(iso, true);
    let exit = iso.bc_len;
    if jz_exit >= 0 { patch_imm(iso, jz_exit, pop_pc); }
    ctrl_patch_break(iso, LOOP_DEPTH - 1, exit);
    ctrl_patch_cont(iso, LOOP_DEPTH - 1, step_pc);
    ctrl_pop();
}

def parse_for_inof(iso: isolate.Isolate, op_idx: long, outer_depth: long, ln: long, cl: long, for_await: bool) noalloc -> void {
    let is_of = tk(iso, op_idx) == lexer.TK_OF;
    let decl_kind = 0; // 0 expression target, else let/const/var token
    let pattern_start = P_POS;
    if cur(iso) == lexer.TK_LET || cur(iso) == lexer.TK_CONST || cur(iso) == lexer.TK_VAR {
        decl_kind = cur(iso);
        P_POS++;
        pattern_start = P_POS;
    }
    let rhs_start = op_idx + 1;
    scope_push(SK_LOOP);
    let iter_slot = add_hidden_var(iso, 2000);
    let idx_slot = add_hidden_var(iso, 2001);
    let is_const = decl_kind == lexer.TK_CONST;
    if decl_kind != 0 {
        P_POS = pattern_start;
        scan_pattern(iso, pattern_start, P_SCOPE, decl_kind == lexer.TK_VAR ? 0 : (is_const ? 17 : 16));
    }
    scope_activate_env(iso);
    if decl_kind == lexer.TK_LET || decl_kind == lexer.TK_CONST { emit_tdz_inits(iso, P_SCOPE, ln, cl); }
    // RHS
    P_POS = rhs_start;
    let rhs = parse_expression(iso);
    expect(iso, lexer.TK_RPAREN);
    let body_tok = P_POS;
    let iter_temp = t_alloc(iso);
    if is_of {
        if for_await { emit(iso, OP_GET_ASYNC_ITERATOR, iter_temp, rhs, 0, 0, ln, cl); }
        else { emit(iso, OP_GET_ITERATOR, iter_temp, rhs, 0, 0, ln, cl); }
    } else {
        emit(iso, OP_OWN_KEYS, iter_temp, rhs, 0, 0, ln, cl);
    }
    emit(iso, OP_INIT_BIND, iter_temp, 0, iter_slot, 0, ln, cl);
    if !is_of {
        let zero = t_alloc(iso);
        emit(iso, OP_MOVI, zero, 0, 0, 0, ln, cl);
        emit(iso, OP_INIT_BIND, zero, 0, idx_slot, 0, ln, cl);
    }
    TEMP_TOP = 1;
    let header_pc = iso.bc_len;
    let done_jump = -1;
    let val_r = t_alloc(iso);
    if is_of {
        let it = t_alloc(iso);
        emit(iso, OP_LOAD_ENV, it, 0, iter_slot, 0, ln, cl);
        let next_key = isolate.intern_atom_str(iso, "next");
        let nextfn = t_alloc(iso);
        emit(iso, OP_GET_PROP, nextfn, it, 0, next_key, ln, cl);
        let res = t_alloc(iso);
        let dummy_arg_base = TEMP_TOP;
        emit(iso, OP_CALL_THIS, res, nextfn, 0, (it & 255) | ((dummy_arg_base & 255) << 8), ln, cl);
        if for_await { emit(iso, OP_AWAIT, res, res, 0, 0, ln, cl); }
        let done_key = isolate.intern_atom_str(iso, "done");
        let done_r = t_alloc(iso);
        emit(iso, OP_GET_PROP, done_r, res, 0, done_key, ln, cl);
        done_jump = emit(iso, OP_JNZ, 0, done_r, 0, 0, ln, cl);
        let val_key = isolate.intern_atom_str(iso, "value");
        emit(iso, OP_GET_PROP, val_r, res, 0, val_key, ln, cl);
        if for_await { emit(iso, OP_AWAIT, val_r, val_r, 0, 0, ln, cl); }
    } else {
        let keys = t_alloc(iso);
        emit(iso, OP_LOAD_ENV, keys, 0, iter_slot, 0, ln, cl);
        let idx = t_alloc(iso);
        emit(iso, OP_LOAD_ENV, idx, 0, idx_slot, 0, ln, cl);
        let len_key = isolate.intern_atom_str(iso, "length");
        let lenr = t_alloc(iso);
        emit(iso, OP_GET_PROP, lenr, keys, 0, len_key, ln, cl);
        let cond = t_alloc(iso);
        emit(iso, OP_LT, cond, idx, lenr, 0, ln, cl);
        done_jump = emit(iso, OP_JZ, 0, cond, 0, 0, ln, cl);
        emit(iso, OP_GET_ELEM, val_r, keys, idx, 0, ln, cl);
        let one = t_alloc(iso);
        emit(iso, OP_MOVI, one, 0, 0, 1, ln, cl);
        let nidx = t_alloc(iso);
        emit(iso, OP_ADD, nidx, idx, one, 0, ln, cl);
        emit(iso, OP_INIT_BIND, nidx, 0, idx_slot, 0, ln, cl);
    }
    TEMP_TOP = val_r + 1;
    // Bind loop variable/pattern
    P_POS = pattern_start;
    if decl_kind == lexer.TK_VAR {
        // var target is function scope; compile_pattern_core resolves var from function scope
        compile_pattern_core(iso, val_r, true, false, ln, cl);
    } else if decl_kind == lexer.TK_LET || decl_kind == lexer.TK_CONST {
        compile_pattern_core(iso, val_r, true, is_const, ln, cl);
    } else {
        compile_pattern_core(iso, val_r, false, false, ln, cl);
    }
    P_POS = body_tok;
    TEMP_TOP = 1;
    ctrl_push(iso, false, outer_depth, current_env_depth());
    parse_stmt(iso);
    emit(iso, OP_JMP, 0, 0, 0, header_pc, ln, cl);
    let pop_pc = iso.bc_len;
    scope_pop(iso, true);
    let exit = iso.bc_len;
    patch_imm(iso, done_jump, pop_pc);
    ctrl_patch_break(iso, LOOP_DEPTH - 1, exit);
    ctrl_patch_cont(iso, LOOP_DEPTH - 1, header_pc);
    ctrl_pop();
}

def parse_if_stmt(iso: isolate.Isolate) noalloc -> void {
    let ln = cur_line(iso); let cl = cur_col(iso);
    P_POS++;
    expect(iso, lexer.TK_LPAREN);
    let cond = parse_expression(iso);
    expect(iso, lexer.TK_RPAREN);
    let jz = emit(iso, OP_JZ, 0, cond, 0, 0, ln, cl);
    let saved_temp = TEMP_TOP;
    TEMP_TOP = 1;
    parse_stmt(iso);
    TEMP_TOP = saved_temp;
    if cur(iso) == lexer.TK_ELSE {
        let jend = emit(iso, OP_JMP, 0, 0, 0, 0, ln, cl);
        patch_imm(iso, jz, iso.bc_len);
        P_POS++;
        parse_stmt(iso);
        patch_imm(iso, jend, iso.bc_len);
    } else {
        patch_imm(iso, jz, iso.bc_len);
    }
}

def parse_throw_stmt(iso: isolate.Isolate) noalloc -> void {
    let ln = cur_line(iso); let cl = cur_col(iso);
    P_POS++;
    let r = parse_expression(iso);
    emit(iso, OP_THROW, 0, r, 0, 0, ln, cl);
    parse_semicolon(iso);
    TEMP_TOP = 1;
}

def parse_stmt(iso: isolate.Isolate) noalloc -> void {
    if P_ERR { return; }
    let saved_temp = TEMP_TOP;
    let saved_lv = LV_KIND;
    reset_lv();
    let k = cur(iso);
    let ln = cur_line(iso); let cl = cur_col(iso);
    if k == lexer.TK_SEMI { P_POS++; TEMP_TOP = saved_temp; return }
    if k == lexer.TK_WITH {
        if PARSE_STRICT != 0 {
            fail_syntax(iso);
            TEMP_TOP = saved_temp;
            return
        }
        P_POS++;
        expect(iso, lexer.TK_LPAREN);
        let obj_r = parse_expression(iso);
        expect(iso, lexer.TK_RPAREN);
        emit(iso, OP_PUSH_WITH, 0, obj_r, 0, 0, ln, cl);
        TEMP_TOP = saved_temp;
        PARSE_WITH_DEPTH++;
        parse_stmt(iso);
        PARSE_WITH_DEPTH--;
        emit(iso, OP_POP_WITH, 0, 0, 0, 0, cur_line(iso), cur_col(iso));
        TEMP_TOP = saved_temp;
        return
    }
    if k == lexer.TK_LBRACE { parse_block(iso); TEMP_TOP = saved_temp; return }
    if k == lexer.TK_LET || k == lexer.TK_CONST || k == lexer.TK_VAR {
        parse_var_decl(iso, k, true);
        TEMP_TOP = saved_temp;
        return
    }
    if k == lexer.TK_FUNCTION || (k == lexer.TK_ASYNC && tk(iso, P_POS + 1) == lexer.TK_FUNCTION) {
        // Hoisted functions were compiled at scope entry; skip the declaration tokens.
        P_POS = skip_function_tokens(iso, P_POS);
        if cur(iso) == lexer.TK_SEMI { P_POS++; }
        TEMP_TOP = saved_temp;
        return
    }
    if k == lexer.TK_CLASS {
        parse_class_declaration(iso);
        TEMP_TOP = saved_temp;
        return
    }
    if k == lexer.TK_IF { parse_if_stmt(iso); TEMP_TOP = saved_temp; return }
    if k == lexer.TK_WHILE { parse_while_stmt(iso); TEMP_TOP = saved_temp; return }
    if k == lexer.TK_DO { parse_do_stmt(iso); TEMP_TOP = saved_temp; return }
    if k == lexer.TK_FOR { parse_for_stmt(iso); TEMP_TOP = saved_temp; return }
    if k == lexer.TK_RETURN { parse_return_stmt(iso); TEMP_TOP = saved_temp; return }
    if k == lexer.TK_THROW { parse_throw_stmt(iso); TEMP_TOP = saved_temp; return }
    if k == lexer.TK_BREAK { parse_break_continue(iso, false); TEMP_TOP = saved_temp; return }
    if k == lexer.TK_CONTINUE { parse_break_continue(iso, true); TEMP_TOP = saved_temp; return }
    if k == lexer.TK_DEBUGGER {
        P_POS++;
        emit(iso, OP_DEBUGGER, 0, 0, 0, 0, ln, cl);
        parse_semicolon(iso);
        TEMP_TOP = saved_temp;
        return
    }
    if k == lexer.TK_TRY {
        parse_try_stmt(iso);
        TEMP_TOP = saved_temp;
        return
    }
    if k == lexer.TK_SWITCH {
        parse_switch_stmt(iso);
        TEMP_TOP = saved_temp;
        return
    }
    if k == lexer.TK_IMPORT || k == lexer.TK_EXPORT {
        parse_module_stmt(iso);
        TEMP_TOP = saved_temp;
        return
    }
    if is_binding_ident_tk(k) && tk(iso, P_POS + 1) == lexer.TK_COLON {
        if binding_token_forbidden(iso, P_POS) {
            fail_syntax(iso);
            TEMP_TOP = saved_temp;
            return
        }
        PENDING_LABEL_START = lexer.tok_start(iso, P_POS);
        PENDING_LABEL_LEN = lexer.tok_len(iso, P_POS);
        P_POS += 2;
        if cur(iso) == lexer.TK_LBRACE {
            let outer_depth = current_env_depth();
            ctrl_push(iso, true, outer_depth, outer_depth);
            parse_stmt(iso);
            let exit = iso.bc_len;
            ctrl_patch_break(iso, LOOP_DEPTH - 1, exit);
            ctrl_pop();
        } else {
            parse_stmt(iso);
        }
        PENDING_LABEL_START = 0; PENDING_LABEL_LEN = 0;
        TEMP_TOP = saved_temp;
        return
    }
    // Expression statement: record the completion value in r[0] for script/module evaluation.
    let expr_r = parse_expression(iso);
    emit(iso, OP_MOV, 0, expr_r, 0, 0, ln, cl);
    parse_semicolon(iso);
    TEMP_TOP = saved_temp;
    LV_KIND = saved_lv;
}

// --- Stubs / extended constructs (implemented in subsequent sections) ---
def private_key_atom(iso: isolate.Isolate, tok_idx: long) noalloc -> long {
    let st = lexer.tok_start(iso, tok_idx);
    let n = lexer.tok_len(iso, tok_idx);
    if st > 0 && isolate.rd8(iso.src_base + st - 1) == 35 {
        return isolate.intern_atom(iso, st - 1, n + 1)
    }
    isolate.intern_atom(iso, st, n)
}

def skip_class_method(iso: isolate.Isolate, lparen_idx: long) noalloc -> long {
    let after = skip_balanced(iso, lparen_idx, lexer.TK_LPAREN, lexer.TK_RPAREN);
    if tk(iso, after) == lexer.TK_LBRACE {
        return skip_balanced(iso, after, lexer.TK_LBRACE, lexer.TK_RBRACE)
    }
    after
}

def find_class_constructor(iso: isolate.Isolate, start: long, end: long) noalloc -> long {
    let i = start;
    while i < end && i < iso.tok_len {
        let k = tk(iso, i);
        if k == lexer.TK_LBRACE {
            i = skip_balanced(iso, i, lexer.TK_LBRACE, lexer.TK_RBRACE);
            continue;
        }
        if (k == lexer.TK_IDENT || lexer.tok_is_contextual_keyword_kind(k)) && lexer.tok_eq_str(iso, lexer.tok_start(iso, i), lexer.tok_len(iso, i), "constructor") {
            if tk(iso, i + 1) == lexer.TK_LPAREN {
                // Check previous token is not static/get/set/async/* or dot
                let prevs = i > start ? tk(iso, i - 1) : lexer.TK_LBRACE;
                if prevs != lexer.TK_STATIC && prevs != lexer.TK_GET && prevs != lexer.TK_SET && prevs != lexer.TK_ASYNC && prevs != lexer.TK_STAR && prevs != lexer.TK_DOT {
                    return i;
                }
            }
        }
        i++;
    }
    return -1
}

def scan_field_end(iso: isolate.Isolate, idx: long) noalloc -> long {
    let i = idx;
    let dp = 0; let db = 0; let dc = 0;
    let last_line = idx < iso.tok_len ? lexer.tok_line(iso, idx) : 0;
    while i < iso.tok_len {
        let k = tk(iso, i);
        if dp == 0 && db == 0 && dc == 0 {
            if k == lexer.TK_SEMI || k == lexer.TK_RBRACE || k == lexer.TK_EOF { return i }
            let line = lexer.tok_line(iso, i);
            if i > idx && line > last_line {
                // ASI-like member boundary heuristics for class fields without semicolons.
                if k == lexer.TK_PRIVATE || k == lexer.TK_STATIC || k == lexer.TK_ASYNC || k == lexer.TK_STAR { return i }
                if (k == lexer.TK_GET || k == lexer.TK_SET) && tk(iso, i + 1) != lexer.TK_LPAREN && tk(iso, i + 1) != lexer.TK_EQ { return i }
                if k == lexer.TK_IDENT {
                    let nk = tk(iso, i + 1);
                    if nk == lexer.TK_EQ || nk == lexer.TK_LPAREN || nk == lexer.TK_SEMI { return i }
                }
            }
        }
        if k == lexer.TK_LPAREN { dp++; }
        else if k == lexer.TK_RPAREN { if dp > 0 { dp--; } }
        else if k == lexer.TK_LBRACKET { db++; }
        else if k == lexer.TK_RBRACKET { if db > 0 { db--; } }
        else if k == lexer.TK_LBRACE { dc++; }
        else if k == lexer.TK_RBRACE { if dc > 0 { dc--; } }
        if k != lexer.TK_TEMPLATE_HEAD && k != lexer.TK_TEMPLATE_MIDDLE && k != lexer.TK_TEMPLATE_TAIL {
            last_line = lexer.tok_line(iso, i);
        }
        i++;
    }
    i
}

def parse_class_tail(iso: isolate.Isolate, name_start: long, name_len: long, ln: long, cl: long, has_name: bool) noalloc -> long {
    let outer_temp = TEMP_TOP;
    TEMP_TOP = 1;
    scope_push(SK_CLASS);
    let class_name_slot = has_name ? add_var(iso, name_start, name_len, 1) : -1;
    let proto_slot = add_hidden_var(iso, 3001);
    let ctor_slot = add_hidden_var(iso, 3002);
    let super_slot = add_hidden_var(iso, 3003);
    scope_activate_env(iso);
    // extends expression
    let has_super = false;
    if accept(iso, lexer.TK_EXTENDS) {
        has_super = true;
        let sr = parse_assign(iso);
        emit(iso, OP_INIT_BIND, sr, 0, super_slot, 0, ln, cl);
        emit(iso, OP_RELEASE_REG, 0, sr, 0, 0, ln, cl);
        TEMP_TOP = 1;
    }
    // prototype object
    let proto_r = t_alloc(iso);
    emit(iso, OP_NEW_OBJ, proto_r, 0, 0, 0, ln, cl);
    if has_super {
        let par_r = t_alloc(iso);
        emit(iso, OP_LOAD_ENV, par_r, 0, super_slot, 0, ln, cl);
        let pproto = t_alloc(iso);
        let pkey = isolate.intern_atom_str(iso, "prototype");
        emit(iso, OP_GET_PROP, pproto, par_r, 0, pkey, ln, cl);
        emit(iso, OP_SET_PROTO, proto_r, pproto, 0, 0, ln, cl);
        TEMP_TOP = proto_r + 1;
    }
    emit(iso, OP_INIT_BIND, proto_r, 0, proto_slot, 0, ln, cl);
    TEMP_TOP = 1;

    if CLASS_DEPTH >= 8 { fail_syntax(iso); scope_pop(iso, false); TEMP_TOP = outer_temp; return 1 }
    let cfbase = CLASS_DEPTH * 64;
    let cfcount = 0;
    CLASS_DEPTH++;

    if cur(iso) != lexer.TK_LBRACE { fail_syntax(iso); scope_pop(iso, false); TEMP_TOP = outer_temp; return 1 }
    let body_tok = P_POS;
    let body_end_tok = skip_balanced(iso, body_tok, lexer.TK_LBRACE, lexer.TK_RBRACE);
    let body_end = body_end_tok - 1;
    let ctor_tok = find_class_constructor(iso, body_tok + 1, body_end);
    // ---- constructor closure ----
    if ctor_tok >= 0 {
        P_POS = ctor_tok + 1; // at '('
        let ctor_strict_save = PARSE_STRICT;
        PARSE_STRICT = 1;
        PARSE_METHOD_NEXT = 1;
        let fn_id = compile_function_expr(iso, false, false, false, name_start, name_len, ln, cl);
        PARSE_STRICT = ctor_strict_save;
        if P_ERR { scope_pop(iso, false); TEMP_TOP = outer_temp; return 1 }
        let fnp = iso.fn_base + fn_id * isolate.FN_STRIDE;
        let fl = isolate.rd64(fnp + 24);
        fl = (fl | 64 | 256) & ~(16 | 32);
        if has_super { fl = fl | 128; }
        isolate.wr64(fnp + 24, fl);
        let cr = t_alloc(iso);
        emit(iso, OP_MAKE_CLOSURE, cr, 0, 0, fn_id, ln, cl);
        emit(iso, OP_INIT_BIND, cr, 0, ctor_slot, 0, ln, cl);
        emit(iso, OP_RELEASE_REG, 0, cr, 0, 0, ln, cl);
        TEMP_TOP = 1;
    } else {
        // Synthesize default constructor bytecode.
        let fn_id = alloc_fn_desc(iso, name_start, name_len);
        let jmp_skip = emit(iso, OP_JMP, 0, 0, 0, 0, ln, cl);
        let bc_start = iso.bc_len;
        if has_super {
            let ar = t_alloc(iso);
            emit(iso, OP_CREATE_ARGUMENTS, ar, 0, 0, 0, ln, cl);
            emit(iso, OP_SUPER_CALL, ar, ar, 255, 1, ln, cl);
            TEMP_TOP = 1;
        }
        let u = t_alloc(iso);
        emit(iso, OP_UNDEF, u, 0, 0, 0, ln, cl);
        emit(iso, OP_RET, 0, u, 0, 0, ln, cl);
        TEMP_TOP = 1;
        patch_imm(iso, jmp_skip, iso.bc_len);
        let fnp = iso.fn_base + fn_id * isolate.FN_STRIDE;
        isolate.wr64(fnp + 0, bc_start);
        isolate.wr64(fnp + 8, iso.bc_len - bc_start);
        isolate.wr64(fnp + 16, 0);
        isolate.wr64(fnp + 24, 64 | 256 | 128);
        let cr = t_alloc(iso);
        emit(iso, OP_MAKE_CLOSURE, cr, 0, 0, fn_id, ln, cl);
        emit(iso, OP_INIT_BIND, cr, 0, ctor_slot, 0, ln, cl);
        emit(iso, OP_RELEASE_REG, 0, cr, 0, 0, ln, cl);
        TEMP_TOP = 1;
    }
    if class_name_slot >= 0 {
        let cn_r = t_alloc(iso);
        emit(iso, OP_LOAD_ENV, cn_r, 0, ctor_slot, 0, ln, cl);
        emit(iso, OP_INIT_BIND, cn_r, 0, class_name_slot, 0, ln, cl);
        emit(iso, OP_RELEASE_REG, 0, cn_r, 0, 0, ln, cl);
        TEMP_TOP = 1;
    }
    // ctor.prototype = proto ; proto.constructor = ctor (non-enumerable)
    let proto_key = isolate.intern_atom_str(iso, "prototype");
    let init_key = isolate.intern_atom_str(iso, "constructor");
    let c1 = t_alloc(iso);
    emit(iso, OP_LOAD_ENV, c1, 0, ctor_slot, 0, ln, cl);
    let p1 = t_alloc(iso);
    emit(iso, OP_LOAD_ENV, p1, 0, proto_slot, 0, ln, cl);
    emit(iso, OP_SET_PROP, c1, p1, 0, proto_key, ln, cl);
    let p2 = t_alloc(iso);
    emit(iso, OP_LOAD_ENV, p2, 0, proto_slot, 0, ln, cl);
    let c2 = t_alloc(iso);
    emit(iso, OP_LOAD_ENV, c2, 0, ctor_slot, 0, ln, cl);
    emit(iso, OP_DEFINE_DATA, p2, c2, 5, init_key, ln, cl);
    if has_super {
        let c3 = t_alloc(iso);
        emit(iso, OP_LOAD_ENV, c3, 0, ctor_slot, 0, ln, cl);
        let s3 = t_alloc(iso);
        emit(iso, OP_LOAD_ENV, s3, 0, super_slot, 0, ln, cl);
        emit(iso, OP_SET_PROTO, c3, s3, 0, 0, ln, cl);
    }
    TEMP_TOP = 1;

    // ---- methods / accessors / fields ----
    P_POS = body_tok + 1;
    while !P_ERR && cur(iso) != lexer.TK_RBRACE && cur(iso) != lexer.TK_EOF {
        if cur(iso) == lexer.TK_SEMI { P_POS++; continue }
        let is_static = false;
        let is_async = false;
        let is_gen = false;
        let acc = 0;
        if cur(iso) == lexer.TK_STATIC && tk(iso, P_POS + 1) != lexer.TK_LPAREN && tk(iso, P_POS + 1) != lexer.TK_EQ && tk(iso, P_POS + 1) != lexer.TK_SEMI {
            is_static = true; P_POS++;
        }
        if cur(iso) == lexer.TK_ASYNC && tk(iso, P_POS + 1) != lexer.TK_LPAREN && tk(iso, P_POS + 1) != lexer.TK_EQ && tk(iso, P_POS + 1) != lexer.TK_SEMI {
            is_async = true; P_POS++;
        }
        if cur(iso) == lexer.TK_STAR { is_gen = true; P_POS++; }
        if (cur(iso) == lexer.TK_GET || cur(iso) == lexer.TK_SET) && tk(iso, P_POS + 1) != lexer.TK_LPAREN && tk(iso, P_POS + 1) != lexer.TK_EQ && tk(iso, P_POS + 1) != lexer.TK_SEMI {
            acc = cur(iso) == lexer.TK_GET ? 1 : 2; P_POS++;
        }
        if cur(iso) == lexer.TK_LBRACE && is_static && !is_async && !is_gen && acc == 0 {
            // static initialization block: execute as a function with this = ctor
            let block_close = skip_balanced(iso, P_POS, lexer.TK_LBRACE, lexer.TK_RBRACE);
            // Compile block as method-like function with no params and invoke it.
            let fn_id = alloc_fn_desc(iso, 0, 0);
            let jmp = emit(iso, OP_JMP, 0, 0, 0, 0, ln, cl);
            let bcs = iso.bc_len;
            scope_push(SK_FUNCTION); SC_FLAGS[P_SCOPE] = 16;
            let bs = P_POS;
            scan_block_decls(iso, bs + 1, block_close - 1, P_SCOPE, true);
            scope_activate_env(iso);
            TEMP_TOP = 1;
            emit_tdz_inits(iso, P_SCOPE, ln, cl);
            emit_hoisted_fns(iso, P_SCOPE, ln, cl);
            P_POS = bs + 1;
            let sbstrict_save = PARSE_STRICT;
            PARSE_STRICT = 1;
            CLASS_ARG_FORBID++;
            while !P_ERR && cur(iso) != lexer.TK_RBRACE && cur(iso) != lexer.TK_EOF { parse_stmt(iso); }
            CLASS_ARG_FORBID--;
            PARSE_STRICT = sbstrict_save;
            expect(iso, lexer.TK_RBRACE);
            TEMP_TOP = 1;
            let u = t_alloc(iso); emit(iso, OP_UNDEF, u, 0, 0, 0, ln, cl);
            emit(iso, OP_RET, 0, u, 0, 0, ln, cl);
            scope_pop(iso, false);
            TEMP_TOP = 1;
            patch_imm(iso, jmp, iso.bc_len);
            let fnp = iso.fn_base + fn_id * isolate.FN_STRIDE;
            isolate.wr64(fnp + 0, bcs); isolate.wr64(fnp + 8, iso.bc_len - bcs);
            isolate.wr64(fnp + 16, 0); isolate.wr64(fnp + 24, 16 | 32 | 256 | 128);
            let cr = t_alloc(iso); emit(iso, OP_MAKE_CLOSURE, cr, 0, 0, fn_id, ln, cl);
            let ctor_r = t_alloc(iso); emit(iso, OP_LOAD_ENV, ctor_r, 0, ctor_slot, 0, ln, cl);
            // CALL_THIS dst=ctor_r? We want result discarded; use new temp res, this=ctor_r, callee=cr, argc=0
            let resr = t_alloc(iso);
            let argb = TEMP_TOP;
            emit(iso, OP_CALL_THIS, resr, cr, 0, (ctor_r & 255) | ((argb & 255) << 8), ln, cl);
            emit(iso, OP_RELEASE_REG, 0, cr, 0, 0, ln, cl);
            TEMP_TOP = 1;
            P_POS = block_close;
            continue
        }
        let computed = false;
        let key_atom = -1;
        let key_r = -1;
        let name_s = 0;
        let name_l = 0;
        if cur(iso) == lexer.TK_LBRACKET {
            computed = true;
            P_POS++;
            key_r = parse_assign(iso);
            expect(iso, lexer.TK_RBRACKET);
        } else if cur(iso) == lexer.TK_PRIVATE {
            key_atom = private_key_atom(iso, P_POS);
            name_s = lexer.tok_start(iso, P_POS); name_l = lexer.tok_len(iso, P_POS);
            P_POS++;
        } else if lexer.tok_is_ident_name_kind(cur(iso)) || cur(iso) == lexer.TK_STR || cur(iso) == lexer.TK_INT || cur(iso) == lexer.TK_FLOAT {
            name_s = lexer.tok_start(iso, P_POS); name_l = lexer.tok_len(iso, P_POS);
            if cur(iso) == lexer.TK_STR {
                key_atom = isolate.key_from_string_handle(iso, string_token_value(iso, P_POS, true));
            } else if cur(iso) == lexer.TK_INT || cur(iso) == lexer.TK_FLOAT {
                key_atom = intern_key_numeric_token(iso, P_POS);
            } else {
                key_atom = key_from_property_token(iso, P_POS);
            }
            if key_atom < 0 { P_ERR = true; break }
            P_POS++;
        } else { fail_syntax(iso); break }
        if cur(iso) == lexer.TK_LPAREN {
            // Skip constructor here (compiled earlier).
            let is_ctor = !is_static && acc == 0 && !is_async && !is_gen && !computed && name_l == 11
                && lexer.tok_eq_str(iso, name_s, name_l, "constructor");
            if is_ctor {
                P_POS = skip_class_method(iso, P_POS);
                TEMP_TOP = 1;
                continue
            }
            let key_keep = key_r;
            let mstrict_save = PARSE_STRICT;
            PARSE_STRICT = 1;
            PARSE_METHOD_NEXT = 1;
            let fn_id = compile_function_expr(iso, is_async, is_gen, false, name_s, name_l, ln, cl);
            PARSE_STRICT = mstrict_save;
            if P_ERR { break }
            let fnp = iso.fn_base + fn_id * isolate.FN_STRIDE;
            let fl = isolate.rd64(fnp + 24);
            isolate.wr64(fnp + 24, fl | 16 | 32 | 256);
            if computed { TEMP_TOP = key_keep + 1; } else { TEMP_TOP = 1; }
            let cr = t_alloc(iso);
            emit(iso, OP_MAKE_CLOSURE, cr, 0, 0, fn_id, ln, cl);
            let home = t_alloc(iso);
            if is_static { emit(iso, OP_LOAD_ENV, home, 0, ctor_slot, 0, ln, cl); }
            else { emit(iso, OP_LOAD_ENV, home, 0, proto_slot, 0, ln, cl); }
            emit(iso, OP_SET_HOME, cr, cr, home, 0, ln, cl);
            if acc == 0 {
                if computed { emit(iso, OP_DEFINE_DATA_DYN, home, key_keep, cr, 5, ln, cl); }
                else { emit(iso, OP_DEFINE_DATA, home, cr, 5, key_atom, ln, cl); }
            } else {
                if computed {
                    if acc == 1 { emit(iso, OP_DEFINE_ACCESSOR_DYN, home, key_keep, cr, 12 | (255 << 8), ln, cl); }
                    else { emit(iso, OP_DEFINE_ACCESSOR_DYN, home, key_keep, 255, 12 | ((cr & 255) << 8), ln, cl); }
                } else {
                    if acc == 1 { emit(iso, OP_DEFINE_ACCESSOR, home, cr, 255, key_atom | (12 << 16), ln, cl); }
                    else { emit(iso, OP_DEFINE_ACCESSOR, home, 255, cr, key_atom | (12 << 16), ln, cl); }
                }
            }
            emit(iso, OP_RELEASE_REG, 0, cr, 0, 0, ln, cl);
            TEMP_TOP = 1;
        } else {
            if !is_static && !computed {
                let fstart = -1;
                let fend = -1;
                if cur(iso) == lexer.TK_EQ {
                    P_POS++;
                    fstart = P_POS;
                    fend = scan_field_end(iso, P_POS);
                    P_POS = fend;
                }
                if cfcount < 64 {
                    CF_KEY[cfbase + cfcount] = key_atom;
                    CF_START[cfbase + cfcount] = fstart;
                    CF_END[cfbase + cfcount] = fend;
                    cfcount++;
                }
                if cur(iso) == lexer.TK_SEMI { P_POS++; }
            } else if is_static && !computed {
                if cur(iso) == lexer.TK_EQ {
                    P_POS++;
                    CLASS_ARG_FORBID++;
                    let vr = parse_assign(iso);
                    CLASS_ARG_FORBID--;
                    let ctor_r = t_alloc(iso);
                    emit(iso, OP_LOAD_ENV, ctor_r, 0, ctor_slot, 0, ln, cl);
                    emit(iso, OP_DEFINE_DATA, ctor_r, vr, 5, key_atom, ln, cl);
                    emit(iso, OP_RELEASE_REG, 0, vr, 0, 0, ln, cl);
                    TEMP_TOP = 1;
                }
                if cur(iso) == lexer.TK_SEMI { P_POS++; }
            } else {
                if cur(iso) == lexer.TK_EQ {
                    P_POS++;
                    P_POS = skip_expr_to(iso, P_POS, lexer.TK_SEMI, lexer.TK_RBRACE, lexer.TK_EOF, -1);
                }
                if cur(iso) == lexer.TK_SEMI { P_POS++; }
            }
            TEMP_TOP = 1;
        }
    }
    CLASS_DEPTH--;
    if cfcount > 0 {
        let init_fn = alloc_fn_desc(iso, 0, 0);
        let jmp_skip_init = emit(iso, OP_JMP, 0, 0, 0, 0, ln, cl);
        let init_bc_start = iso.bc_len;
        let saved_p = P_POS;
        let saved_t = TEMP_TOP;
        TEMP_TOP = 1;
        for ci in 0..cfcount {
            let obj_r = t_alloc(iso);
            emit(iso, OP_THIS, obj_r, 0, 0, 0, ln, cl);
            let rhs_r = 0;
            let fs = CF_START[cfbase + ci];
            if fs >= 0 {
                P_POS = fs;
                CLASS_ARG_FORBID++;
                rhs_r = parse_assign(iso);
                CLASS_ARG_FORBID--;
            } else {
                rhs_r = t_used_undefined(iso, ln, cl);
            }
            emit(iso, OP_SET_PROP, obj_r, rhs_r, 0, CF_KEY[cfbase + ci], ln, cl);
            TEMP_TOP = 1;
        }
        let u = t_used_undefined(iso, ln, cl);
        emit(iso, OP_RET, 0, u, 0, 0, ln, cl);
        patch_imm(iso, jmp_skip_init, iso.bc_len);
        let ifnp = iso.fn_base + init_fn * isolate.FN_STRIDE;
        isolate.wr64(ifnp + 0, init_bc_start);
        isolate.wr64(ifnp + 8, iso.bc_len - init_bc_start);
        isolate.wr64(ifnp + 16, 0);
        isolate.wr64(ifnp + 24, 16 | 32 | 128);
        TEMP_TOP = 1;
        let init_r = t_alloc(iso);
        emit(iso, OP_MAKE_CLOSURE, init_r, 0, 0, init_fn, ln, cl);
        let ctor_r = t_alloc(iso);
        emit(iso, OP_LOAD_ENV, ctor_r, 0, ctor_slot, 0, ln, cl);
        emit(iso, OP_SET_FIELDS, ctor_r, init_r, 0, 0, ln, cl);
        emit(iso, OP_RELEASE_REG, 0, init_r, 0, 0, ln, cl);
        TEMP_TOP = saved_t;
        P_POS = saved_p;
    }
    TEMP_TOP = outer_temp;
    let result_r = t_alloc(iso);
    emit(iso, OP_LOAD_ENV, result_r, 0, ctor_slot, 0, ln, cl);
    P_POS = body_end_tok;
    scope_pop(iso, true);
    TEMP_TOP = outer_temp + 1;
    result_r
}

def parse_class_expression(iso: isolate.Isolate, ln: long, cl: long) noalloc -> long {
    let class_start = P_POS;
    let saved_class_strict = PARSE_STRICT;
    PARSE_STRICT = 1;
    expect(iso, lexer.TK_CLASS);
    let ns = 0; let nl = 0; let named = false;
    if cur(iso) != lexer.TK_EXTENDS && cur(iso) != lexer.TK_LBRACE && is_binding_ident_tk(cur(iso)) {
        ns = lexer.tok_start(iso, P_POS); nl = lexer.tok_len(iso, P_POS); named = true;
        if strict_reserved_binding(iso, ns, nl) { fail_syntax(iso); }
        P_POS++;
    }
    if P_ERR { PARSE_STRICT = saved_class_strict; return 0 }
    let r = parse_class_tail(iso, ns, nl, ln, cl, named);
    if !P_ERR { validate_strict_literals(iso, class_start, P_POS + 1, true); }
    PARSE_STRICT = saved_class_strict;
    if P_ERR { return 0 }
    r
}

def parse_class_declaration(iso: isolate.Isolate) noalloc -> void {
    let ln = cur_line(iso); let cl = cur_col(iso);
    let class_start = P_POS;
    let saved_class_strict = PARSE_STRICT;
    PARSE_STRICT = 1;
    expect(iso, lexer.TK_CLASS);
    if !is_binding_ident_tk(cur(iso)) { fail_syntax(iso); PARSE_STRICT = saved_class_strict; return }
    let ns = lexer.tok_start(iso, P_POS);
    let nl = lexer.tok_len(iso, P_POS);
    if strict_reserved_binding(iso, ns, nl) { fail_syntax(iso); PARSE_STRICT = saved_class_strict; return }
    P_POS++;
    let r = parse_class_tail(iso, ns, nl, ln, cl, true);
    if !P_ERR { validate_strict_literals(iso, class_start, P_POS + 1, true); }
    if P_ERR { PARSE_STRICT = saved_class_strict; return }
    resolve_var(iso, ns, nl);
    if RES_FOUND {
        emit(iso, OP_INIT_BIND, r, RES_HOPS, RES_SLOT, 0, ln, cl);
    } else {
        let atom = isolate.intern_atom(iso, ns, nl);
        emit(iso, OP_SET_GLOBAL, r, 0, 0, atom, ln, cl);
    }
    PARSE_STRICT = saved_class_strict;
    if cur(iso) == lexer.TK_SEMI { P_POS++; }
}
def parse_try_stmt(iso: isolate.Isolate) noalloc -> void {
    let ln = cur_line(iso); let cl = cur_col(iso);
    expect(iso, lexer.TK_TRY);
    if cur(iso) != lexer.TK_LBRACE { fail_syntax(iso); return; }
    let try_tok = P_POS;
    let try_end_tok = skip_balanced(iso, try_tok, lexer.TK_LBRACE, lexer.TK_RBRACE);
    let after_try = try_end_tok;
    let has_catch = false;
    let catch_body_tok = -1;
    let catch_pat_start = -1;
    let catch_pat_end = -1;
    let catch_end_tok = -1;
    let after_catch = after_try;
    if tk(iso, after_try) == lexer.TK_CATCH {
        has_catch = true;
        let j = after_try + 1;
        if tk(iso, j) == lexer.TK_LPAREN {
            catch_pat_start = j + 1;
            let close_p = skip_balanced(iso, j, lexer.TK_LPAREN, lexer.TK_RPAREN) - 1;
            catch_pat_end = close_p;
            j = close_p + 1;
        }
        if tk(iso, j) != lexer.TK_LBRACE { fail_syntax(iso); return; }
        catch_body_tok = j;
        catch_end_tok = skip_balanced(iso, j, lexer.TK_LBRACE, lexer.TK_RBRACE);
        after_catch = catch_end_tok;
    }
    let has_finally = false;
    let finally_tok = -1;
    let finally_end_tok = -1;
    let after_finally = after_catch;
    if tk(iso, after_catch) == lexer.TK_FINALLY {
        has_finally = true;
        finally_tok = after_catch + 1;
        if tk(iso, finally_tok) != lexer.TK_LBRACE { fail_syntax(iso); return; }
        finally_end_tok = skip_balanced(iso, finally_tok, lexer.TK_LBRACE, lexer.TK_RBRACE);
        after_finally = finally_end_tok;
    }
    if !has_catch && !has_finally { fail_syntax(iso); return; }
    let pushed_fin = false;
    if has_finally && FIN_COUNT < 32 {
        FIN_TOK[FIN_COUNT] = finally_tok;
        FIN_COUNT++;
        pushed_fin = true;
    }
    let outer_env_depth = current_env_depth();
    let start_outer = iso.bc_len;
    let inner_end = start_outer;
    let catch_pc_val = -1;
    let catch_entry = -1;

    if has_catch {
        let start_inner = iso.bc_len;
        let env_inner = current_env_depth();
        P_POS = try_tok;
        parse_block(iso);
        inner_end = iso.bc_len;
        let jmp_over = emit(iso, OP_JMP, 0, 0, 0, 0, ln, cl);
        let catch_pc = iso.bc_len;
        catch_pc_val = catch_pc;
        catch_entry = isolate.add_ex_entry(iso, start_inner, inner_end, catch_pc, -1, env_inner, 0, 0);
        // Compile catch clause
        scope_push(SK_BLOCK);
        if catch_pat_start >= 0 && catch_pat_end > catch_pat_start {
            let _ = scan_pattern(iso, catch_pat_start, P_SCOPE, 0);
        }
        scan_block_decls(iso, catch_body_tok + 1, catch_end_tok - 1, P_SCOPE, false);
        if SC_VAR_COUNT[P_SCOPE] > 0 { scope_activate_env(iso); }
        let saved_t = TEMP_TOP;
        TEMP_TOP = 1;
        emit_tdz_inits(iso, P_SCOPE, ln, cl);
        emit_hoisted_fns(iso, P_SCOPE, ln, cl);
        TEMP_TOP = 1;
        if catch_pat_start >= 0 && catch_pat_end > catch_pat_start {
            let exc_r = t_alloc(iso);
            emit(iso, OP_LOAD_EXC, exc_r, 0, 0, 0, ln, cl);
            TEMP_TOP = exc_r + 1;
            P_POS = catch_pat_start;
            compile_pattern_core(iso, exc_r, true, false, ln, cl);
            TEMP_TOP = 1;
        } else {
            emit(iso, OP_CLEAR_EXC, 0, 0, 0, 0, ln, cl);
        }
        P_POS = catch_body_tok + 1;
        while !P_ERR && cur(iso) != lexer.TK_RBRACE && cur(iso) != lexer.TK_EOF {
            parse_stmt(iso);
        }
        expect(iso, lexer.TK_RBRACE);
        scope_pop(iso, true);
        TEMP_TOP = saved_t;
        patch_imm(iso, jmp_over, iso.bc_len);
        P_POS = catch_end_tok;
        inner_end = iso.bc_len;
    } else {
        P_POS = try_tok;
        parse_block(iso);
        inner_end = iso.bc_len;
    }
    if !has_finally {
        P_POS = after_catch;
        return
    }
    if pushed_fin { FIN_COUNT--; }
    // Normal finally copy
    let reserved = 60 + PARSE_FINALLY_DEPTH;
    if reserved > 62 { fail_syntax(iso); return; }
    P_POS = finally_tok;
    parse_block(iso);
    let jmp_end = emit(iso, OP_JMP, 0, 0, 0, 0, ln, cl);
    // Exception finally copy (r[reserved] already holds the exception)
    let exc_pc = iso.bc_len;
    PARSE_FINALLY_DEPTH++;
    P_POS = finally_tok;
    parse_block(iso);
    PARSE_FINALLY_DEPTH--;
    emit(iso, OP_THROW_REG, 0, reserved, 0, 0, ln, cl);
    // Return-completion copy: entered by VM-injected generator return with the
    // value in r[reserved]; OP_FIN_RET continues unwinding enclosing finallys.
    let ret_pc = iso.bc_len;
    PARSE_FINALLY_DEPTH++;
    P_POS = finally_tok;
    parse_block(iso);
    PARSE_FINALLY_DEPTH--;
    emit(iso, OP_FIN_RET, 0, reserved, 0, 0, ln, cl);
    let end_pc = iso.bc_len;
    patch_imm(iso, jmp_end, end_pc);
    let fin_start = has_catch ? catch_pc_val : start_outer;
    let fin_entry = isolate.add_ex_entry(iso, fin_start, inner_end, -1, exc_pc, outer_env_depth, 0, reserved);
    if fin_entry >= 0 {
        isolate.wr64(iso.ex_base + fin_entry * isolate.EX_STRIDE + 56, ret_pc);
    }
    if catch_entry >= 0 {
        isolate.wr64(iso.ex_base + catch_entry * isolate.EX_STRIDE + 48, reserved);
        isolate.wr64(iso.ex_base + catch_entry * isolate.EX_STRIDE + 56, ret_pc);
    }
    P_POS = after_finally;
    TEMP_TOP = 1;
}
def parse_switch_stmt(iso: isolate.Isolate) noalloc -> void {
    let ln = cur_line(iso); let cl = cur_col(iso);
    expect(iso, lexer.TK_SWITCH);
    expect(iso, lexer.TK_LPAREN);
    let disc_r = parse_expression(iso);
    expect(iso, lexer.TK_RPAREN);
    if cur(iso) != lexer.TK_LBRACE { fail_syntax(iso); return }
    let body_tok = P_POS;
    let body_close_tok = skip_balanced(iso, body_tok, lexer.TK_LBRACE, lexer.TK_RBRACE) - 1;
    let outer_depth = current_env_depth();
    scope_push(SK_BLOCK);
    let disc_slot = add_hidden_var(iso, 4000);
    scan_block_decls(iso, body_tok + 1, body_close_tok, P_SCOPE, false);
    scope_activate_env(iso);
    emit(iso, OP_INIT_BIND, disc_r, 0, disc_slot, 0, ln, cl);
    let saved_temp = TEMP_TOP;
    TEMP_TOP = 1;
    emit_tdz_inits(iso, P_SCOPE, ln, cl);
    emit_hoisted_fns(iso, P_SCOPE, ln, cl);
    TEMP_TOP = 1;
    // Collect case/default labels at switch top level.
    let sc = 0;
    let i = body_tok + 1;
    while i < body_close_tok && sc < 128 {
        let k = tk(iso, i);
        if k == lexer.TK_LBRACE { i = skip_balanced(iso, i, lexer.TK_LBRACE, lexer.TK_RBRACE); continue; }
        if k == lexer.TK_CASE {
            let colon = skip_expr_to(iso, i + 1, lexer.TK_COLON, lexer.TK_RBRACE, lexer.TK_EOF, -1);
            if colon >= body_close_tok || tk(iso, colon) != lexer.TK_COLON { fail_syntax(iso); return }
            SW_TOK[sc] = i; SW_COLON[sc] = colon; SW_DEF[sc] = 0; SW_PATCH[sc] = -1; sc++;
            i = colon + 1;
            continue
        }
        if k == lexer.TK_DEFAULT {
            if tk(iso, i + 1) != lexer.TK_COLON { fail_syntax(iso); return }
            SW_TOK[sc] = i; SW_COLON[sc] = i + 1; SW_DEF[sc] = 1; SW_PATCH[sc] = -1; sc++;
            i += 2;
            continue
        }
        i++;
    }
    if sc == 0 {
        // Empty switch: still consume body and skip.
        P_POS = body_close_tok;
        expect(iso, lexer.TK_RBRACE);
        scope_pop(iso, true);
        TEMP_TOP = saved_temp;
        return
    }
    // Emit case comparisons.
    let disc_t = t_alloc(iso);
    emit(iso, OP_LOAD_ENV, disc_t, 0, disc_slot, 0, ln, cl);
    let def_patch = -1;
    for c in 0..sc {
        TEMP_TOP = disc_t + 1;
        if SW_DEF[c] != 0 {
            def_patch = emit(iso, OP_JMP, 0, 0, 0, 0, ln, cl);
            continue
        }
        P_POS = SW_TOK[c] + 1;
        let cv = parse_assign(iso);
        let eqr = t_alloc(iso);
        emit(iso, OP_EQ, eqr, disc_t, cv, 0, ln, cl);
        SW_PATCH[c] = emit(iso, OP_JNZ, 0, eqr, 0, 0, ln, cl);
    }
    if def_patch < 0 { def_patch = emit(iso, OP_JMP, 0, 0, 0, 0, ln, cl); }
    TEMP_TOP = 1;
    ctrl_push(iso, true, outer_depth, current_env_depth());
    // Emit bodies in source order (fallthrough).
    for c in 0..sc {
        let target = iso.bc_len;
        if SW_DEF[c] != 0 { patch_imm(iso, def_patch, target); }
        else { patch_imm(iso, SW_PATCH[c], target); if SW_PATCH[c] == def_patch { } }
        P_POS = SW_COLON[c] + 1;
        while !P_ERR && cur(iso) != lexer.TK_CASE && cur(iso) != lexer.TK_DEFAULT
            && cur(iso) != lexer.TK_RBRACE && cur(iso) != lexer.TK_EOF {
            parse_stmt(iso);
        }
    }
    let pop_pc = iso.bc_len;
    scope_pop(iso, true);
    let end_pc = iso.bc_len;
    // If there was no default label, def_patch is the no-match jump and must run the scope pop.
    // When a default label existed, def_patch was already patched to its body above.
    let has_def = false;
    for c in 0..sc { if SW_DEF[c] != 0 { has_def = true; } }
    if !has_def { patch_imm(iso, def_patch, pop_pc); }
    ctrl_patch_break(iso, LOOP_DEPTH - 1, end_pc);
    ctrl_pop();
    P_POS = body_close_tok;
    expect(iso, lexer.TK_RBRACE);
    TEMP_TOP = saved_temp;
}
def parse_module_stmt(iso: isolate.Isolate) noalloc -> void {
    let k = cur(iso);
    if k == lexer.TK_EXPORT {
        P_POS++;
        if cur(iso) == lexer.TK_DEFAULT {
            P_POS++;
            if cur(iso) == lexer.TK_FUNCTION || (cur(iso) == lexer.TK_ASYNC && tk(iso, P_POS + 1) == lexer.TK_FUNCTION) || cur(iso) == lexer.TK_CLASS {
                let _ = parse_assign(iso);
            } else {
                let _ = parse_assign(iso);
            }
            parse_semicolon(iso);
            return
        }
        if cur(iso) == lexer.TK_LBRACE {
            P_POS = skip_balanced(iso, P_POS, lexer.TK_LBRACE, lexer.TK_RBRACE);
            if cur(iso) == lexer.TK_FROM { P_POS++; if cur(iso) == lexer.TK_STR { P_POS++; } }
            parse_semicolon(iso);
            return
        }
        if cur(iso) == lexer.TK_STAR {
            P_POS++;
            if cur(iso) == lexer.TK_AS { P_POS++; if is_binding_ident_tk(cur(iso)) { P_POS++; } }
            if cur(iso) == lexer.TK_FROM { P_POS++; if cur(iso) == lexer.TK_STR { P_POS++; } }
            parse_semicolon(iso);
            return
        }
        // export declaration (let/const/var/function/class/async function)
        parse_stmt(iso);
        return
    }
    if k == lexer.TK_IMPORT {
        P_POS++;
        if cur(iso) == lexer.TK_STR { P_POS++; parse_semicolon(iso); return; }
        while cur(iso) != lexer.TK_FROM && cur(iso) != lexer.TK_SEMI && cur(iso) != lexer.TK_EOF && !P_ERR {
            if cur(iso) == lexer.TK_LBRACE {
                P_POS = skip_balanced(iso, P_POS, lexer.TK_LBRACE, lexer.TK_RBRACE);
            } else if cur(iso) == lexer.TK_LPAREN {
                P_POS = skip_balanced(iso, P_POS, lexer.TK_LPAREN, lexer.TK_RPAREN);
            } else { P_POS++; }
        }
        if cur(iso) == lexer.TK_FROM { P_POS++; if cur(iso) == lexer.TK_STR { P_POS++; } }
        parse_semicolon(iso);
        return
    }
    fail_syntax(iso);
}

// --- Entry point ---
def compile(iso: isolate.Isolate) noalloc -> bool {
    iso.bc_len = 0;
    iso.ex_len = 0;
    iso.fn_len = 1; // slot 0 reserved for top-level script descriptor
    P_POS = 0;
    P_ERR = false;
    P_SCOPE = 0;
    TEMP_TOP = 1;
    V_TOP = 0;
    H_TOP = 0;
    LOOP_DEPTH = 0;
    BRK_TOP = 0;
    CONT_TOP = 0;
    PENDING_LABEL_START = 0;
    PENDING_LABEL_LEN = 0;
    PARSE_IN_ASYNC = 0;
    PARSE_IN_GENERATOR = 0;
    PARSE_FN_FLAGS = 0;
    PARSE_STRICT = 0;
    CLASS_ARG_FORBID = 0;
    PARSE_WITH_DEPTH = 0;
    reset_lv();

    // Root (script/global) scope
    SC_PARENT[0] = -1;
    SC_KIND[0] = SK_GLOBAL;
    SC_ENV_ACTIVE[0] = 0;
    SC_ENV_DEPTH[0] = 0;
    SC_VAR_START[0] = 0;
    SC_VAR_COUNT[0] = 0;
    SC_FLAGS[0] = 0;
    H_TOK_START[0] = 0;
    H_TOK_COUNT[0] = 0;

    let eof_idx = iso.tok_len > 0 ? iso.tok_len - 1 : 0;
    if has_use_strict_directive(iso, 0, eof_idx) { PARSE_STRICT = 1; }
    validate_strict_literals(iso, 0, eof_idx, PARSE_STRICT != 0);
    if P_ERR { return false }
    // Pre-scan function-wide vars, then top-level lexical/function declarations.
    scan_vars_in_range(iso, 0, eof_idx, 0);
    scan_block_decls(iso, 0, eof_idx, 0, false);
    scope_activate_env(iso);
    let saved_temp = TEMP_TOP;
    emit_tdz_inits(iso, 0, 1, 1);
    emit_hoisted_fns(iso, 0, 1, 1);
    TEMP_TOP = saved_temp;

    emit(iso, OP_MOVI, 0, 0, 0, 0, 1, 1);
    while !P_ERR && cur(iso) != lexer.TK_EOF {
        parse_stmt(iso);
    }
    if !P_ERR {
        emit(iso, OP_RET, 0, 0, 0, 0, cur_line(iso), cur_col(iso));
    }
    // Fill script descriptor 0.
    isolate.wr64(iso.fn_base + 0, 0);
    isolate.wr64(iso.fn_base + 8, iso.bc_len);
    isolate.wr64(iso.fn_base + 16, 0);
    isolate.wr64(iso.fn_base + 24, 0);
    !P_ERR
}

def compile_dynamic(iso: isolate.Isolate, forbid_var_atom: long) noalloc -> long {
    if !lexer.tokenize(iso) { return -1 }
    if iso.fn_len >= isolate.FN_CAP {
        iso.last_status = isolate.STATUS_OOM;
        return -1
    }
    let old_bc = iso.bc_len;
    let old_ex = iso.ex_len;
    let old_fn = iso.fn_len;
    let fn_id = iso.fn_len;
    iso.fn_len++;

    P_POS = 0;
    P_ERR = false;
    P_SCOPE = 0;
    TEMP_TOP = 1;
    V_TOP = 0;
    H_TOP = 0;
    LOOP_DEPTH = 0;
    BRK_TOP = 0;
    CONT_TOP = 0;
    PENDING_LABEL_START = 0;
    PENDING_LABEL_LEN = 0;
    PARSE_IN_ASYNC = 0;
    PARSE_IN_GENERATOR = 0;
    PARSE_FORMAL_ASYNC = 0;
    PARSE_FORMAL_GEN = 0;
    PARSE_IN_ARROW = 0;
    PARSE_FN_FLAGS = 0;
    PARSE_STRICT = 0;
    CLASS_ARG_FORBID = 0;
    PARSE_WITH_DEPTH = 0;
    reset_lv();

    SC_PARENT[0] = -1;
    SC_KIND[0] = SK_GLOBAL;
    SC_ENV_ACTIVE[0] = 0;
    SC_ENV_DEPTH[0] = 0;
    SC_VAR_START[0] = 0;
    SC_VAR_COUNT[0] = 0;
    SC_FLAGS[0] = 0;
    H_TOK_START[0] = 0;
    H_TOK_COUNT[0] = 0;

    let eof_idx = iso.tok_len > 0 ? iso.tok_len - 1 : 0;
    if has_use_strict_directive(iso, 0, eof_idx) { PARSE_STRICT = 1; }
    validate_strict_literals(iso, 0, eof_idx, PARSE_STRICT != 0);
    if !P_ERR {
        scan_vars_in_range(iso, 0, eof_idx, 0);
        if forbid_var_atom >= 0 {
            for vi in 0..SC_VAR_COUNT[0] {
                let idx = SC_VAR_START[0] + vi;
                if (V_FLAGS[idx] & 4) == 0 && V_START[idx] >= 0 {
                    let va = isolate.intern_atom(iso, V_START[idx], V_LEN[idx]);
                    if va == forbid_var_atom {
                        P_ERR = true;
                        iso.last_status = isolate.STATUS_SYNTAX_ERR;
                        break
                    }
                }
            }
        }
    }
    if !P_ERR {
        scan_block_decls(iso, 0, eof_idx, 0, false);
        scope_activate_env(iso);
        let saved_temp = TEMP_TOP;
        emit_tdz_inits(iso, 0, 1, 1);
        emit_hoisted_fns(iso, 0, 1, 1);
        TEMP_TOP = saved_temp;
        emit(iso, OP_MOVI, 0, 0, 0, 0, 1, 1);
        while !P_ERR && cur(iso) != lexer.TK_EOF {
            parse_stmt(iso);
        }
        if !P_ERR {
            emit(iso, OP_RET, 0, 0, 0, 0, cur_line(iso), cur_col(iso));
        }
    }
    if P_ERR {
        iso.bc_len = old_bc;
        iso.ex_len = old_ex;
        iso.fn_len = old_fn;
        return -1
    }
    let fe = iso.fn_base + fn_id * isolate.FN_STRIDE;
    isolate.wr64(fe + 0, old_bc);
    isolate.wr64(fe + 8, iso.bc_len - old_bc);
    isolate.wr64(fe + 16, 0);
    isolate.wr64(fe + 24, 0);
    isolate.wr64(fe + 32, 0);
    isolate.wr64(fe + 40, 0);
    isolate.wr64(fe + 48, 0);
    isolate.wr64(fe + 56, 0);
    fn_id
}
