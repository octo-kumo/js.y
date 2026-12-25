// src/jit.y — W^X Baseline x86-64 Template JIT compiler (noalloc).
// Supports native x86-64 function calls, recursion depth guard, closures,
// lexical environments, Shape/Hidden Class objects, property get/set with
// transition caching, RC strings (concat, eq, .length), slab-backed RC Arrays
// (indexing, .length, .push, dynamic growth), inline fuel guards, and bailouts.
//
// Entry ABI:  long jit_entry(long* ctx /*rdi*/, long fuel /*rsi*/)
// Internal function ABI:
//   %rdi = current call frame register base (long*)
//   %r10 = remaining fuel
//   %r12 = &JIT_CTX[0]
//   %r13 = current call depth (0..MAX_DEPTH-1)
//   %r14 = current lexical Env handle
//   Returns: %rax = 0 (OK, result in 0(%rdi)) or (status << 32) | pc

import value;
import isolate;
import compiler;
import vm;
import std.math as math;

export { compile_jit, run_jit };

const SYS_MPROTECT = 10;
const PROT_RW = 3;
const PROT_RX = 5;

let PC_OFF: [long; 8192]   = [0; 8192];
let FIXUP_AT: [long; 2048] = [0; 2048];
let FIXUP_PC: [long; 2048] = [0; 2048];
let JIT_ARGS: [long; 6]    = [0; 6];
let JIT_RESUME_OFF         = 0;

// Shared context block passed in %r12:
//   [0]  +0:   reg_base        [8]  +64:  shape_base      [16] +128: arr_base
//   [1]  +8:   fn_base         [9]  +72:  shape_len       [17] +136: arr_free_head
//   [2]  +16:  clo_base        [10] +80:  obj_base        [18] +144: arr_live
//   [3]  +24:  env_base        [11] +88:  obj_free_head   [19] +152: elem_base
//   [4]  +32:  clo_free_head   [12] +96:  obj_live        [20] +160: elem_len
//   [5]  +40:  env_free_head   [13] +104: str_base
//   [6]  +48:  clo_live        [14] +112: str_free_head
//   [7]  +56:  env_live        [15] +120: str_live
//   [21] +168: fuel_rem        [28] +224: micro_head
//   [22] +176: prom_base       [29] +232: micro_tail
//   [23] +184: prom_free_head  [30] +240: micro_count
//   [24] +192: prom_live       [31] +248: async_base
//   [25] +200: react_base      [32] +256: async_free_head
//   [26] +208: react_free_head [33] +264: async_live
//   [27] +216: micro_base
let JIT_CTX: [long; 34]    = [0; 34];

def em8(base: long, n: long, v: long) noalloc -> long {
    isolate.wr8(base + n, v);
    n + 1
}

def em32(base: long, n: long, v: long) noalloc -> long {
    isolate.wr32(base + n, v);
    n + 4
}

def em64(base: long, n: long, v: long) noalloc -> long {
    isolate.wr64(base + n, v);
    n + 8
}

def patch_rel32(base: long, at: long, target: long) noalloc -> void {
    isolate.wr32(base + at, target - (at + 4));
}

// Emit: movabs $((status << 32) | pc), %rax; ret  (11 bytes)
def em_bailout(base: long, n: long, status: long, pc: long) noalloc -> long {
    let code = (status << 32) | (pc & 0xffffffff);
    n = em8(base, n, 0x48); n = em8(base, n, 0xb8); n = em64(base, n, code);
    em8(base, n, 0xc3)
}

// Emit: test %rdx, %rdx; jz +13; shl $32,%rdx; mov $pc,%eax; or %rdx,%rax; ret
def em_bailout_rdx(base: long, n: long, pc: long) noalloc -> long {
    n = em8(base, n, 0x48); n = em8(base, n, 0x85); n = em8(base, n, 0xd2);
    n = em8(base, n, 0x74); n = em8(base, n, 0x0d);
    n = em8(base, n, 0x48); n = em8(base, n, 0xc1); n = em8(base, n, 0xe2); n = em8(base, n, 32);
    n = em8(base, n, 0xb8); n = em32(base, n, pc);
    n = em8(base, n, 0x48); n = em8(base, n, 0x09); n = em8(base, n, 0xd0);
    em8(base, n, 0xc3)
}

def em_ld_rax(base: long, n: long, reg: long) noalloc -> long {
    n = em8(base, n, 0x48); n = em8(base, n, 0x8b); n = em8(base, n, 0x87);
    em32(base, n, reg * 8)
}

def em_st_rax(base: long, n: long, reg: long) noalloc -> long {
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0x87);
    em32(base, n, reg * 8)
}

def em_cmp(base: long, n: long, dst: long, a: long, b: long, setcc_op2: long) noalloc -> long {
    n = em_ld_rax(base, n, a);
    n = em8(base, n, 0x48); n = em8(base, n, 0x3b); n = em8(base, n, 0x87); n = em32(base, n, b * 8);
    n = em8(base, n, 0x0f); n = em8(base, n, setcc_op2); n = em8(base, n, 0xc0);
    n = em8(base, n, 0x48); n = em8(base, n, 0x0f); n = em8(base, n, 0xb6); n = em8(base, n, 0xc0);
    em_st_rax(base, n, dst)
}

def em_env_ptr(base: long, n: long, hops: long) noalloc -> long {
    n = em8(base, n, 0x4c); n = em8(base, n, 0x89); n = em8(base, n, 0xf1);
    for h in 0..hops {
        n = em8(base, n, 0x81); n = em8(base, n, 0xe1); n = em32(base, n, 0xffffff);
        n = em8(base, n, 0x48); n = em8(base, n, 0x6b); n = em8(base, n, 0xc9); n = em8(base, n, 96);
        n = em8(base, n, 0x49); n = em8(base, n, 0x03); n = em8(base, n, 0x4c); n = em8(base, n, 0x24); n = em8(base, n, 24);
        n = em8(base, n, 0x48); n = em8(base, n, 0x8b); n = em8(base, n, 0x49); n = em8(base, n, 24);
    }
    n = em8(base, n, 0x81); n = em8(base, n, 0xe1); n = em32(base, n, 0xffffff);
    n = em8(base, n, 0x48); n = em8(base, n, 0x6b); n = em8(base, n, 0xc9); n = em8(base, n, 96);
    n = em8(base, n, 0x49); n = em8(base, n, 0x03); n = em8(base, n, 0x4c); n = em8(base, n, 0x24); n = em8(base, n, 24);
    n
}

// --- Shared x86-64 Runtime Stubs ---

// stub_retain_val: input %rax = JSValue; clobbers ONLY %r15 and flags.
def emit_stub_retain_val(base: long, n: long) noalloc -> long {
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xc7);
    n = em8(base, n, 0x49); n = em8(base, n, 0xc1); n = em8(base, n, 0xef); n = em8(base, n, 48);
    // TAG_OBJ (0x7ffd)
    n = em8(base, n, 0x41); n = em8(base, n, 0x81); n = em8(base, n, 0xff); n = em32(base, n, 0x7ffd);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let j_chk_str = n; n = em32(base, n, 0);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xc7);
    n = em8(base, n, 0x41); n = em8(base, n, 0x81); n = em8(base, n, 0xe7); n = em32(base, n, 0xffffff);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x6b); n = em8(base, n, 0xff); n = em8(base, n, 96);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x03); n = em8(base, n, 0x7c); n = em8(base, n, 0x24); n = em8(base, n, 80);
    n = em8(base, n, 0x49); n = em8(base, n, 0x83); n = em8(base, n, 0x3f); n = em8(base, n, 0);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8e); let j_done1 = n; n = em32(base, n, 0);
    n = em8(base, n, 0x49); n = em8(base, n, 0xff); n = em8(base, n, 0x07);
    n = em8(base, n, 0xc3);

    patch_rel32(base, j_chk_str, n);
    // TAG_STR (0xfff8)
    n = em8(base, n, 0x41); n = em8(base, n, 0x81); n = em8(base, n, 0xff); n = em32(base, n, 0xfff8);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let j_chk_arr = n; n = em32(base, n, 0);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xc7);
    n = em8(base, n, 0x41); n = em8(base, n, 0x81); n = em8(base, n, 0xe7); n = em32(base, n, 0xffffff);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x6b); n = em8(base, n, 0xff); n = em8(base, n, 96);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x03); n = em8(base, n, 0x7c); n = em8(base, n, 0x24); n = em8(base, n, 104);
    n = em8(base, n, 0x49); n = em8(base, n, 0x83); n = em8(base, n, 0x3f); n = em8(base, n, 0);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8e); let j_done2 = n; n = em32(base, n, 0);
    n = em8(base, n, 0x49); n = em8(base, n, 0x81); n = em8(base, n, 0x3f); n = em32(base, n, isolate.STR_IMMORTAL_RC);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8d); let j_done3 = n; n = em32(base, n, 0);
    n = em8(base, n, 0x49); n = em8(base, n, 0xff); n = em8(base, n, 0x07);
    n = em8(base, n, 0xc3);

    patch_rel32(base, j_chk_arr, n);
    // TAG_ARR (0xfff9): r15 = idx * 48 + arr_base (128(%r12))
    n = em8(base, n, 0x41); n = em8(base, n, 0x81); n = em8(base, n, 0xff); n = em32(base, n, 0xfff9);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let j_chk_prom = n; n = em32(base, n, 0);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xc7);
    n = em8(base, n, 0x41); n = em8(base, n, 0x81); n = em8(base, n, 0xe7); n = em32(base, n, 0xffffff);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x6b); n = em8(base, n, 0xff); n = em8(base, n, 48);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x03); n = em8(base, n, 0xbc); n = em8(base, n, 0x24); n = em32(base, n, 128);
    n = em8(base, n, 0x49); n = em8(base, n, 0x83); n = em8(base, n, 0x3f); n = em8(base, n, 0);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8e); let j_done5 = n; n = em32(base, n, 0);
    n = em8(base, n, 0x49); n = em8(base, n, 0xff); n = em8(base, n, 0x07);
    n = em8(base, n, 0xc3);

    patch_rel32(base, j_chk_prom, n);
    // TAG_PROMISE (0xfffa): r15 = (idx << 6) + prom_base (176(%r12))
    n = em8(base, n, 0x41); n = em8(base, n, 0x81); n = em8(base, n, 0xff); n = em32(base, n, 0xfffa);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let j_done4 = n; n = em32(base, n, 0);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xc7);
    n = em8(base, n, 0x41); n = em8(base, n, 0x81); n = em8(base, n, 0xe7); n = em32(base, n, 0xffffff);
    n = em8(base, n, 0x49); n = em8(base, n, 0xc1); n = em8(base, n, 0xe7); n = em8(base, n, 6);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x03); n = em8(base, n, 0xbc); n = em8(base, n, 0x24); n = em32(base, n, 176);
    n = em8(base, n, 0x49); n = em8(base, n, 0x83); n = em8(base, n, 0x3f); n = em8(base, n, 0);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8e); let j_done6 = n; n = em32(base, n, 0);
    n = em8(base, n, 0x49); n = em8(base, n, 0xff); n = em8(base, n, 0x07);

    patch_rel32(base, j_done1, n); patch_rel32(base, j_done2, n);
    patch_rel32(base, j_done3, n); patch_rel32(base, j_done4, n);
    patch_rel32(base, j_done5, n); patch_rel32(base, j_done6, n);
    em8(base, n, 0xc3)
}

// stub_release_val: input %rax = JSValue; recursively releases strings, objects, and arrays.
def emit_stub_release_val(base: long, n: long) noalloc -> long {
    let entry = n;
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xc1);
    n = em8(base, n, 0x48); n = em8(base, n, 0xc1); n = em8(base, n, 0xe9); n = em8(base, n, 48);

    // TAG_STR (0xfff8)
    n = em8(base, n, 0x81); n = em8(base, n, 0xf9); n = em32(base, n, 0xfff8);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let j_chk_obj = n; n = em32(base, n, 0);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xc0);
    n = em8(base, n, 0x41); n = em8(base, n, 0x81); n = em8(base, n, 0xe0); n = em32(base, n, 0xffffff);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xc1);
    n = em8(base, n, 0x49); n = em8(base, n, 0xc1); n = em8(base, n, 0xe9); n = em8(base, n, 24);
    n = em8(base, n, 0x41); n = em8(base, n, 0x81); n = em8(base, n, 0xe1); n = em32(base, n, 255);
    n = em8(base, n, 0x4c); n = em8(base, n, 0x89); n = em8(base, n, 0xc6);
    n = em8(base, n, 0x48); n = em8(base, n, 0x6b); n = em8(base, n, 0xf6); n = em8(base, n, 96);
    n = em8(base, n, 0x49); n = em8(base, n, 0x03); n = em8(base, n, 0x74); n = em8(base, n, 0x24); n = em8(base, n, 104);
    n = em8(base, n, 0x48); n = em8(base, n, 0x83); n = em8(base, n, 0x3e); n = em8(base, n, 0);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8e); let js1 = n; n = em32(base, n, 0);
    n = em8(base, n, 0x48); n = em8(base, n, 0x81); n = em8(base, n, 0x3e); n = em32(base, n, isolate.STR_IMMORTAL_RC);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8d); let js2 = n; n = em32(base, n, 0);
    n = em8(base, n, 0x4c); n = em8(base, n, 0x39); n = em8(base, n, 0x4e); n = em8(base, n, 8);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let js3 = n; n = em32(base, n, 0);
    n = em8(base, n, 0x48); n = em8(base, n, 0xff); n = em8(base, n, 0x0e);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let js4 = n; n = em32(base, n, 0);
    n = em8(base, n, 0x48); n = em8(base, n, 0x8b); n = em8(base, n, 0x46); n = em8(base, n, 8);
    n = em8(base, n, 0x48); n = em8(base, n, 0xff); n = em8(base, n, 0xc0);
    n = em8(base, n, 0x48); n = em8(base, n, 0x3d); n = em32(base, n, 255);
    n = em8(base, n, 0x7e); n = em8(base, n, 0x05);
    n = em8(base, n, 0xb8); n = em32(base, n, 1);
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0x46); n = em8(base, n, 8);
    n = em8(base, n, 0x49); n = em8(base, n, 0x8b); n = em8(base, n, 0x44); n = em8(base, n, 0x24); n = em8(base, n, 112);
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0x46); n = em8(base, n, 16);
    n = em8(base, n, 0x48); n = em8(base, n, 0xc7); n = em8(base, n, 0x46); n = em8(base, n, 24); n = em32(base, n, 0);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x89); n = em8(base, n, 0x44); n = em8(base, n, 0x24); n = em8(base, n, 112);
    n = em8(base, n, 0x49); n = em8(base, n, 0xff); n = em8(base, n, 0x4c); n = em8(base, n, 0x24); n = em8(base, n, 120);
    n = em8(base, n, 0xc3);

    patch_rel32(base, j_chk_obj, n);
    // TAG_OBJ (0x7ffd)
    n = em8(base, n, 0x81); n = em8(base, n, 0xf9); n = em32(base, n, 0x7ffd);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let j_chk_arr = n; n = em32(base, n, 0);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xc0);
    n = em8(base, n, 0x41); n = em8(base, n, 0x81); n = em8(base, n, 0xe0); n = em32(base, n, 0xffffff);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xc1);
    n = em8(base, n, 0x49); n = em8(base, n, 0xc1); n = em8(base, n, 0xe9); n = em8(base, n, 24);
    n = em8(base, n, 0x41); n = em8(base, n, 0x81); n = em8(base, n, 0xe1); n = em32(base, n, 255);
    n = em8(base, n, 0x4c); n = em8(base, n, 0x89); n = em8(base, n, 0xc6);
    n = em8(base, n, 0x48); n = em8(base, n, 0x6b); n = em8(base, n, 0xf6); n = em8(base, n, 96);
    n = em8(base, n, 0x49); n = em8(base, n, 0x03); n = em8(base, n, 0x74); n = em8(base, n, 0x24); n = em8(base, n, 80);
    n = em8(base, n, 0x48); n = em8(base, n, 0x83); n = em8(base, n, 0x3e); n = em8(base, n, 0);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8e); let jo2 = n; n = em32(base, n, 0);
    n = em8(base, n, 0x4c); n = em8(base, n, 0x39); n = em8(base, n, 0x4e); n = em8(base, n, 8);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let jo3 = n; n = em32(base, n, 0);
    n = em8(base, n, 0x48); n = em8(base, n, 0xff); n = em8(base, n, 0x0e);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let jo4 = n; n = em32(base, n, 0);

    n = em8(base, n, 0x53); n = em8(base, n, 0x56);
    n = em8(base, n, 0x41); n = em8(base, n, 0x50); n = em8(base, n, 0x41); n = em8(base, n, 0x57);
    n = em8(base, n, 0x48); n = em8(base, n, 0x8b); n = em8(base, n, 0x5e); n = em8(base, n, 16);
    n = em8(base, n, 0x48); n = em8(base, n, 0xc1); n = em8(base, n, 0xe3); n = em8(base, n, 7);
    n = em8(base, n, 0x49); n = em8(base, n, 0x03); n = em8(base, n, 0x5c); n = em8(base, n, 0x24); n = em8(base, n, 64);
    n = em8(base, n, 0x48); n = em8(base, n, 0x8b); n = em8(base, n, 0x1b);
    n = em8(base, n, 0x45); n = em8(base, n, 0x31); n = em8(base, n, 0xff);
    let lp = n;
    n = em8(base, n, 0x49); n = em8(base, n, 0x39); n = em8(base, n, 0xdf);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8d); let j_lp_end = n; n = em32(base, n, 0);
    n = em8(base, n, 0x4a); n = em8(base, n, 0x8b); n = em8(base, n, 0x44); n = em8(base, n, 0xfe); n = em8(base, n, 32);
    n = em8(base, n, 0x4a); n = em8(base, n, 0xc7); n = em8(base, n, 0x44); n = em8(base, n, 0xfe); n = em8(base, n, 32); n = em32(base, n, 0);
    n = em8(base, n, 0x56); n = em8(base, n, 0x41); n = em8(base, n, 0x57);
    n = em8(base, n, 0xe8); let c_rec = n; n = em32(base, n, 0); patch_rel32(base, c_rec, entry);
    n = em8(base, n, 0x41); n = em8(base, n, 0x5f); n = em8(base, n, 0x5e);
    n = em8(base, n, 0x49); n = em8(base, n, 0xff); n = em8(base, n, 0xc7);
    n = em8(base, n, 0xe9); let j_lp = n; n = em32(base, n, 0); patch_rel32(base, j_lp, lp);
    patch_rel32(base, j_lp_end, n);
    n = em8(base, n, 0x41); n = em8(base, n, 0x5f); n = em8(base, n, 0x41); n = em8(base, n, 0x58);
    n = em8(base, n, 0x5e); n = em8(base, n, 0x5b);
    n = em8(base, n, 0x48); n = em8(base, n, 0x8b); n = em8(base, n, 0x46); n = em8(base, n, 8);
    n = em8(base, n, 0x48); n = em8(base, n, 0xff); n = em8(base, n, 0xc0);
    n = em8(base, n, 0x48); n = em8(base, n, 0x3d); n = em32(base, n, 255);
    n = em8(base, n, 0x7e); n = em8(base, n, 0x05);
    n = em8(base, n, 0xb8); n = em32(base, n, 1);
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0x46); n = em8(base, n, 8);
    n = em8(base, n, 0x49); n = em8(base, n, 0x8b); n = em8(base, n, 0x44); n = em8(base, n, 0x24); n = em8(base, n, 88);
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0x46); n = em8(base, n, 16);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x89); n = em8(base, n, 0x44); n = em8(base, n, 0x24); n = em8(base, n, 88);
    n = em8(base, n, 0x49); n = em8(base, n, 0xff); n = em8(base, n, 0x4c); n = em8(base, n, 0x24); n = em8(base, n, 96);
    n = em8(base, n, 0xc3);

    patch_rel32(base, j_chk_arr, n);
    // TAG_ARR (0xfff9)
    n = em8(base, n, 0x81); n = em8(base, n, 0xf9); n = em32(base, n, 0xfff9);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let ja1 = n; n = em32(base, n, 0);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xc0);
    n = em8(base, n, 0x41); n = em8(base, n, 0x81); n = em8(base, n, 0xe0); n = em32(base, n, 0xffffff);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xc1);
    n = em8(base, n, 0x49); n = em8(base, n, 0xc1); n = em8(base, n, 0xe9); n = em8(base, n, 24);
    n = em8(base, n, 0x41); n = em8(base, n, 0x81); n = em8(base, n, 0xe1); n = em32(base, n, 255);
    n = em8(base, n, 0x4c); n = em8(base, n, 0x89); n = em8(base, n, 0xc6);
    n = em8(base, n, 0x48); n = em8(base, n, 0x6b); n = em8(base, n, 0xf6); n = em8(base, n, 48);
    n = em8(base, n, 0x49); n = em8(base, n, 0x03); n = em8(base, n, 0xb4); n = em8(base, n, 0x24); n = em32(base, n, 128);
    n = em8(base, n, 0x48); n = em8(base, n, 0x83); n = em8(base, n, 0x3e); n = em8(base, n, 0);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8e); let ja2 = n; n = em32(base, n, 0);
    n = em8(base, n, 0x4c); n = em8(base, n, 0x39); n = em8(base, n, 0x4e); n = em8(base, n, 8);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let ja3 = n; n = em32(base, n, 0);
    n = em8(base, n, 0x48); n = em8(base, n, 0xff); n = em8(base, n, 0x0e);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let ja4 = n; n = em32(base, n, 0);

    // RC hit 0: recursively release all len elements in elem_slab
    n = em8(base, n, 0x53); n = em8(base, n, 0x56);
    n = em8(base, n, 0x41); n = em8(base, n, 0x50); n = em8(base, n, 0x41); n = em8(base, n, 0x57);
    // rbx = len (16(%rsi)); rsi = elem_base + eoff*8; r15 = 0
    n = em8(base, n, 0x48); n = em8(base, n, 0x8b); n = em8(base, n, 0x5e); n = em8(base, n, 16);
    n = em8(base, n, 0x48); n = em8(base, n, 0x8b); n = em8(base, n, 0x76); n = em8(base, n, 32);
    n = em8(base, n, 0x48); n = em8(base, n, 0xc1); n = em8(base, n, 0xe6); n = em8(base, n, 3);
    n = em8(base, n, 0x49); n = em8(base, n, 0x03); n = em8(base, n, 0xb4); n = em8(base, n, 0x24); n = em32(base, n, 152);
    n = em8(base, n, 0x45); n = em8(base, n, 0x31); n = em8(base, n, 0xff);
    let lpa = n;
    n = em8(base, n, 0x49); n = em8(base, n, 0x39); n = em8(base, n, 0xdf);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8d); let j_lpa_end = n; n = em32(base, n, 0);
    // rax = 0(%rsi, %r15, 8); movq $0, 0(%rsi, %r15, 8)
    n = em8(base, n, 0x4a); n = em8(base, n, 0x8b); n = em8(base, n, 0x04); n = em8(base, n, 0xfe);
    n = em8(base, n, 0x4a); n = em8(base, n, 0xc7); n = em8(base, n, 0x04); n = em8(base, n, 0xfe); n = em32(base, n, 0);
    n = em8(base, n, 0x56); n = em8(base, n, 0x41); n = em8(base, n, 0x57);
    n = em8(base, n, 0xe8); let c_reca = n; n = em32(base, n, 0); patch_rel32(base, c_reca, entry);
    n = em8(base, n, 0x41); n = em8(base, n, 0x5f); n = em8(base, n, 0x5e);
    n = em8(base, n, 0x49); n = em8(base, n, 0xff); n = em8(base, n, 0xc7);
    n = em8(base, n, 0xe9); let j_lpa = n; n = em32(base, n, 0); patch_rel32(base, j_lpa, lpa);
    patch_rel32(base, j_lpa_end, n);
    n = em8(base, n, 0x41); n = em8(base, n, 0x5f); n = em8(base, n, 0x41); n = em8(base, n, 0x58);
    n = em8(base, n, 0x5e); n = em8(base, n, 0x5b);
    // Bump gen (1..255), push idx (%r8) to arr_free_head (136(%r12)), dec arr_live (144(%r12))
    n = em8(base, n, 0x48); n = em8(base, n, 0x8b); n = em8(base, n, 0x46); n = em8(base, n, 8);
    n = em8(base, n, 0x48); n = em8(base, n, 0xff); n = em8(base, n, 0xc0);
    n = em8(base, n, 0x48); n = em8(base, n, 0x3d); n = em32(base, n, 255);
    n = em8(base, n, 0x7e); n = em8(base, n, 0x05);
    n = em8(base, n, 0xb8); n = em32(base, n, 1);
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0x46); n = em8(base, n, 8);
    n = em8(base, n, 0x49); n = em8(base, n, 0x8b); n = em8(base, n, 0x84); n = em8(base, n, 0x24); n = em32(base, n, 136);
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0x46); n = em8(base, n, 16);
    n = em8(base, n, 0x48); n = em8(base, n, 0xc7); n = em8(base, n, 0x46); n = em8(base, n, 24); n = em32(base, n, 0);
    n = em8(base, n, 0x48); n = em8(base, n, 0xc7); n = em8(base, n, 0x46); n = em8(base, n, 32); n = em32(base, n, 0);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x89); n = em8(base, n, 0x84); n = em8(base, n, 0x24); n = em32(base, n, 136);
    n = em8(base, n, 0x49); n = em8(base, n, 0xff); n = em8(base, n, 0x8c); n = em8(base, n, 0x24); n = em32(base, n, 144);

    patch_rel32(base, js1, n); patch_rel32(base, js2, n); patch_rel32(base, js3, n); patch_rel32(base, js4, n);
    patch_rel32(base, jo2, n); patch_rel32(base, jo3, n); patch_rel32(base, jo4, n);
    patch_rel32(base, ja1, n); patch_rel32(base, ja2, n); patch_rel32(base, ja3, n); patch_rel32(base, ja4, n);
    em8(base, n, 0xc3)
}

// stub_get_prop: %rax = recv, %rcx = key_id -> %rax = val, %rdx = 0 (OK) or STATUS_TYPE_ERR (8)
def emit_stub_get_prop(base: long, n: long) noalloc -> long {
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xc6);
    n = em8(base, n, 0x48); n = em8(base, n, 0xc1); n = em8(base, n, 0xee); n = em8(base, n, 48);

    // TAG_STR (0xfff8): .length
    n = em8(base, n, 0x81); n = em8(base, n, 0xfe); n = em32(base, n, 0xfff8);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let j_not_str = n; n = em32(base, n, 0);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xc0);
    n = em8(base, n, 0x41); n = em8(base, n, 0x81); n = em8(base, n, 0xe0); n = em32(base, n, 0xffffff);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xc1);
    n = em8(base, n, 0x49); n = em8(base, n, 0xc1); n = em8(base, n, 0xe9); n = em8(base, n, 24);
    n = em8(base, n, 0x41); n = em8(base, n, 0x81); n = em8(base, n, 0xe1); n = em32(base, n, 255);
    n = em8(base, n, 0x4c); n = em8(base, n, 0x89); n = em8(base, n, 0xc6);
    n = em8(base, n, 0x48); n = em8(base, n, 0x6b); n = em8(base, n, 0xf6); n = em8(base, n, 96);
    n = em8(base, n, 0x49); n = em8(base, n, 0x03); n = em8(base, n, 0x74); n = em8(base, n, 0x24); n = em8(base, n, 104);
    n = em8(base, n, 0x48); n = em8(base, n, 0x83); n = em8(base, n, 0x3e); n = em8(base, n, 0);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8e); let je_s1 = n; n = em32(base, n, 0);
    n = em8(base, n, 0x4c); n = em8(base, n, 0x39); n = em8(base, n, 0x4e); n = em8(base, n, 8);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let je_s2 = n; n = em32(base, n, 0);
    n = em8(base, n, 0x48); n = em8(base, n, 0x85); n = em8(base, n, 0xc9);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let j_ret0_1 = n; n = em32(base, n, 0);
    n = em8(base, n, 0x48); n = em8(base, n, 0x8b); n = em8(base, n, 0x46); n = em8(base, n, 16);
    n = em8(base, n, 0x31); n = em8(base, n, 0xd2); n = em8(base, n, 0xc3);

    patch_rel32(base, j_not_str, n);
    // TAG_ARR (0xfff9): .length
    n = em8(base, n, 0x81); n = em8(base, n, 0xfe); n = em32(base, n, 0xfff9);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let j_not_arr = n; n = em32(base, n, 0);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xc0);
    n = em8(base, n, 0x41); n = em8(base, n, 0x81); n = em8(base, n, 0xe0); n = em32(base, n, 0xffffff);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xc1);
    n = em8(base, n, 0x49); n = em8(base, n, 0xc1); n = em8(base, n, 0xe9); n = em8(base, n, 24);
    n = em8(base, n, 0x41); n = em8(base, n, 0x81); n = em8(base, n, 0xe1); n = em32(base, n, 255);
    n = em8(base, n, 0x4c); n = em8(base, n, 0x89); n = em8(base, n, 0xc6);
    n = em8(base, n, 0x48); n = em8(base, n, 0x6b); n = em8(base, n, 0xf6); n = em8(base, n, 48);
    n = em8(base, n, 0x49); n = em8(base, n, 0x03); n = em8(base, n, 0xb4); n = em8(base, n, 0x24); n = em32(base, n, 128);
    n = em8(base, n, 0x48); n = em8(base, n, 0x83); n = em8(base, n, 0x3e); n = em8(base, n, 0);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8e); let je_a1 = n; n = em32(base, n, 0);
    n = em8(base, n, 0x4c); n = em8(base, n, 0x39); n = em8(base, n, 0x4e); n = em8(base, n, 8);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let je_a2 = n; n = em32(base, n, 0);
    n = em8(base, n, 0x48); n = em8(base, n, 0x85); n = em8(base, n, 0xc9);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let j_ret0_a = n; n = em32(base, n, 0);
    n = em8(base, n, 0x48); n = em8(base, n, 0x8b); n = em8(base, n, 0x46); n = em8(base, n, 16);
    n = em8(base, n, 0x31); n = em8(base, n, 0xd2); n = em8(base, n, 0xc3);

    patch_rel32(base, j_not_arr, n);
    // TAG_OBJ (0x7ffd)
    n = em8(base, n, 0x81); n = em8(base, n, 0xfe); n = em32(base, n, 0x7ffd);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let je_o0 = n; n = em32(base, n, 0);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xc0);
    n = em8(base, n, 0x41); n = em8(base, n, 0x81); n = em8(base, n, 0xe0); n = em32(base, n, 0xffffff);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xc1);
    n = em8(base, n, 0x49); n = em8(base, n, 0xc1); n = em8(base, n, 0xe9); n = em8(base, n, 24);
    n = em8(base, n, 0x41); n = em8(base, n, 0x81); n = em8(base, n, 0xe1); n = em32(base, n, 255);
    n = em8(base, n, 0x4c); n = em8(base, n, 0x89); n = em8(base, n, 0xc6);
    n = em8(base, n, 0x48); n = em8(base, n, 0x6b); n = em8(base, n, 0xf6); n = em8(base, n, 96);
    n = em8(base, n, 0x49); n = em8(base, n, 0x03); n = em8(base, n, 0x74); n = em8(base, n, 0x24); n = em8(base, n, 80);
    n = em8(base, n, 0x48); n = em8(base, n, 0x83); n = em8(base, n, 0x3e); n = em8(base, n, 0);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8e); let je_o1 = n; n = em32(base, n, 0);
    n = em8(base, n, 0x4c); n = em8(base, n, 0x39); n = em8(base, n, 0x4e); n = em8(base, n, 8);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let je_o2 = n; n = em32(base, n, 0);

    n = em8(base, n, 0x4c); n = em8(base, n, 0x8b); n = em8(base, n, 0x46); n = em8(base, n, 16);
    n = em8(base, n, 0x49); n = em8(base, n, 0xc1); n = em8(base, n, 0xe0); n = em8(base, n, 7);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x03); n = em8(base, n, 0x44); n = em8(base, n, 0x24); n = em8(base, n, 64);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x8b); n = em8(base, n, 0x08);
    n = em8(base, n, 0x45); n = em8(base, n, 0x31); n = em8(base, n, 0xdb);

    let lp = n;
    n = em8(base, n, 0x4d); n = em8(base, n, 0x39); n = em8(base, n, 0xcb);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8d); let j_ret0_2 = n; n = em32(base, n, 0);
    n = em8(base, n, 0x43); n = em8(base, n, 0x8b); n = em8(base, n, 0x54); n = em8(base, n, 0x98); n = em8(base, n, 32);
    n = em8(base, n, 0x39); n = em8(base, n, 0xca);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x84); let j_found = n; n = em32(base, n, 0);
    n = em8(base, n, 0x49); n = em8(base, n, 0xff); n = em8(base, n, 0xc3);
    n = em8(base, n, 0xe9); let j_lp = n; n = em32(base, n, 0); patch_rel32(base, j_lp, lp);

    patch_rel32(base, j_found, n);
    n = em8(base, n, 0x4a); n = em8(base, n, 0x8b); n = em8(base, n, 0x44); n = em8(base, n, 0xde); n = em8(base, n, 32);
    n = em8(base, n, 0x31); n = em8(base, n, 0xd2);
    n = em8(base, n, 0xc3);

    patch_rel32(base, j_ret0_1, n); patch_rel32(base, j_ret0_a, n); patch_rel32(base, j_ret0_2, n);
    n = em8(base, n, 0x31); n = em8(base, n, 0xc0);
    n = em8(base, n, 0x31); n = em8(base, n, 0xd2);
    n = em8(base, n, 0xc3);

    patch_rel32(base, je_s1, n); patch_rel32(base, je_s2, n);
    patch_rel32(base, je_a1, n); patch_rel32(base, je_a2, n);
    patch_rel32(base, je_o0, n); patch_rel32(base, je_o1, n); patch_rel32(base, je_o2, n);
    n = em8(base, n, 0xba); n = em32(base, n, isolate.STATUS_TYPE_ERR);
    em8(base, n, 0xc3)
}

// stub_set_prop: %rax = recv, %rcx = key_id, %rdx = val -> %rdx = 0 (OK), 8 (TYPE_ERR), 5 (OOM)
def emit_stub_set_prop(base: long, n: long, stub_retain: long, stub_release: long) noalloc -> long {
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xc6);
    n = em8(base, n, 0x48); n = em8(base, n, 0xc1); n = em8(base, n, 0xee); n = em8(base, n, 48);
    n = em8(base, n, 0x81); n = em8(base, n, 0xfe); n = em32(base, n, 0x7ffd);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let je_t0 = n; n = em32(base, n, 0);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xc0);
    n = em8(base, n, 0x41); n = em8(base, n, 0x81); n = em8(base, n, 0xe0); n = em32(base, n, 0xffffff);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xc1);
    n = em8(base, n, 0x49); n = em8(base, n, 0xc1); n = em8(base, n, 0xe9); n = em8(base, n, 24);
    n = em8(base, n, 0x41); n = em8(base, n, 0x81); n = em8(base, n, 0xe1); n = em32(base, n, 255);
    n = em8(base, n, 0x4c); n = em8(base, n, 0x89); n = em8(base, n, 0xc6);
    n = em8(base, n, 0x48); n = em8(base, n, 0x6b); n = em8(base, n, 0xf6); n = em8(base, n, 96);
    n = em8(base, n, 0x49); n = em8(base, n, 0x03); n = em8(base, n, 0x74); n = em8(base, n, 0x24); n = em8(base, n, 80);
    n = em8(base, n, 0x48); n = em8(base, n, 0x83); n = em8(base, n, 0x3e); n = em8(base, n, 0);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8e); let je_t1 = n; n = em32(base, n, 0);
    n = em8(base, n, 0x4c); n = em8(base, n, 0x39); n = em8(base, n, 0x4e); n = em8(base, n, 8);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let je_t2 = n; n = em32(base, n, 0);

    n = em8(base, n, 0x4c); n = em8(base, n, 0x8b); n = em8(base, n, 0x46); n = em8(base, n, 16);
    n = em8(base, n, 0x49); n = em8(base, n, 0xc1); n = em8(base, n, 0xe0); n = em8(base, n, 7);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x03); n = em8(base, n, 0x44); n = em8(base, n, 0x24); n = em8(base, n, 64);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x8b); n = em8(base, n, 0x08);
    n = em8(base, n, 0x45); n = em8(base, n, 0x31); n = em8(base, n, 0xdb);

    let lp1 = n;
    n = em8(base, n, 0x4d); n = em8(base, n, 0x39); n = em8(base, n, 0xcb);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8d); let j_trans = n; n = em32(base, n, 0);
    n = em8(base, n, 0x43); n = em8(base, n, 0x8b); n = em8(base, n, 0x44); n = em8(base, n, 0x98); n = em8(base, n, 32);
    n = em8(base, n, 0x39); n = em8(base, n, 0xc8);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x84); let j_over = n; n = em32(base, n, 0);
    n = em8(base, n, 0x49); n = em8(base, n, 0xff); n = em8(base, n, 0xc3);
    n = em8(base, n, 0xe9); let j_lp1 = n; n = em32(base, n, 0); patch_rel32(base, j_lp1, lp1);

    patch_rel32(base, j_over, n);
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xd0);
    n = em8(base, n, 0xe8); let c_ret1 = n; n = em32(base, n, 0); patch_rel32(base, c_ret1, stub_retain);
    n = em8(base, n, 0x4a); n = em8(base, n, 0x8b); n = em8(base, n, 0x44); n = em8(base, n, 0xde); n = em8(base, n, 32);
    n = em8(base, n, 0x4a); n = em8(base, n, 0x89); n = em8(base, n, 0x54); n = em8(base, n, 0xde); n = em8(base, n, 32);
    n = em8(base, n, 0xe8); let c_rel1 = n; n = em32(base, n, 0); patch_rel32(base, c_rel1, stub_release);
    n = em8(base, n, 0x31); n = em8(base, n, 0xd2);
    n = em8(base, n, 0xc3);

    patch_rel32(base, j_trans, n);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x8b); n = em8(base, n, 0x78); n = em8(base, n, 24);
    n = em8(base, n, 0x45); n = em8(base, n, 0x31); n = em8(base, n, 0xdb);

    let lp2 = n;
    n = em8(base, n, 0x4d); n = em8(base, n, 0x39); n = em8(base, n, 0xfb);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8d); let j_new_shape = n; n = em32(base, n, 0);
    n = em8(base, n, 0x4b); n = em8(base, n, 0x8b); n = em8(base, n, 0x44); n = em8(base, n, 0xd8); n = em8(base, n, 64);
    n = em8(base, n, 0x48); n = em8(base, n, 0x39); n = em8(base, n, 0xc8);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x84); let j_hit = n; n = em32(base, n, 0);
    n = em8(base, n, 0x49); n = em8(base, n, 0xff); n = em8(base, n, 0xc3);
    n = em8(base, n, 0xe9); let j_lp2 = n; n = em32(base, n, 0); patch_rel32(base, j_lp2, lp2);

    patch_rel32(base, j_hit, n);
    n = em8(base, n, 0x4b); n = em8(base, n, 0x8b); n = em8(base, n, 0x44); n = em8(base, n, 0xd8); n = em8(base, n, 96);
    n = em8(base, n, 0xe9); let j_apply = n; n = em32(base, n, 0);

    patch_rel32(base, j_new_shape, n);
    n = em8(base, n, 0x49); n = em8(base, n, 0x83); n = em8(base, n, 0xf9); n = em8(base, n, isolate.SHAPE_MAX_PROPS);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8d); let jo_oom1 = n; n = em32(base, n, 0);
    n = em8(base, n, 0x49); n = em8(base, n, 0x8b); n = em8(base, n, 0x44); n = em8(base, n, 0x24); n = em8(base, n, 72);
    n = em8(base, n, 0x48); n = em8(base, n, 0x3d); n = em32(base, n, isolate.SHAPE_CAP);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8d); let jo_oom2 = n; n = em32(base, n, 0);
    n = em8(base, n, 0x49); n = em8(base, n, 0xff); n = em8(base, n, 0x44); n = em8(base, n, 0x24); n = em8(base, n, 72);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xc3);
    n = em8(base, n, 0x49); n = em8(base, n, 0xc1); n = em8(base, n, 0xe3); n = em8(base, n, 7);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x03); n = em8(base, n, 0x5c); n = em8(base, n, 0x24); n = em8(base, n, 64);

    n = em8(base, n, 0x41); n = em8(base, n, 0x57);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x8d); n = em8(base, n, 0x79); n = em8(base, n, 1);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x89); n = em8(base, n, 0x3b);
    n = em8(base, n, 0x4c); n = em8(base, n, 0x8b); n = em8(base, n, 0x7e); n = em8(base, n, 16);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x89); n = em8(base, n, 0x7b); n = em8(base, n, 8);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0x4b); n = em8(base, n, 16);
    n = em8(base, n, 0x49); n = em8(base, n, 0xc7); n = em8(base, n, 0x43); n = em8(base, n, 24); n = em32(base, n, 0);
    n = em8(base, n, 0x50);
    n = em8(base, n, 0x45); n = em8(base, n, 0x31); n = em8(base, n, 0xff);
    let lp3 = n;
    n = em8(base, n, 0x4d); n = em8(base, n, 0x39); n = em8(base, n, 0xcf);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8d); let j_lp3_end = n; n = em32(base, n, 0);
    n = em8(base, n, 0x43); n = em8(base, n, 0x8b); n = em8(base, n, 0x44); n = em8(base, n, 0xb8); n = em8(base, n, 32);
    n = em8(base, n, 0x43); n = em8(base, n, 0x89); n = em8(base, n, 0x44); n = em8(base, n, 0xbb); n = em8(base, n, 32);
    n = em8(base, n, 0x49); n = em8(base, n, 0xff); n = em8(base, n, 0xc7);
    n = em8(base, n, 0xe9); let j_lp3 = n; n = em32(base, n, 0); patch_rel32(base, j_lp3, lp3);
    patch_rel32(base, j_lp3_end, n);
    n = em8(base, n, 0x43); n = em8(base, n, 0x89); n = em8(base, n, 0x4c); n = em8(base, n, 0x8b); n = em8(base, n, 32);
    n = em8(base, n, 0x58);
    n = em8(base, n, 0x41); n = em8(base, n, 0x5f);

    n = em8(base, n, 0x49); n = em8(base, n, 0x83); n = em8(base, n, 0xff); n = em8(base, n, isolate.SHAPE_MAX_TRANS);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8d); let j_skip_cache = n; n = em32(base, n, 0);
    n = em8(base, n, 0x4b); n = em8(base, n, 0x89); n = em8(base, n, 0x4c); n = em8(base, n, 0xf8); n = em8(base, n, 64);
    n = em8(base, n, 0x4b); n = em8(base, n, 0x89); n = em8(base, n, 0x44); n = em8(base, n, 0xf8); n = em8(base, n, 96);
    n = em8(base, n, 0x49); n = em8(base, n, 0xff); n = em8(base, n, 0x40); n = em8(base, n, 24);

    patch_rel32(base, j_apply, n); patch_rel32(base, j_skip_cache, n);
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0x46); n = em8(base, n, 16);
    n = em8(base, n, 0x4a); n = em8(base, n, 0x89); n = em8(base, n, 0x54); n = em8(base, n, 0xce); n = em8(base, n, 32);
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xd0);
    n = em8(base, n, 0xe8); let c_ret2 = n; n = em32(base, n, 0); patch_rel32(base, c_ret2, stub_retain);
    n = em8(base, n, 0x31); n = em8(base, n, 0xd2);
    n = em8(base, n, 0xc3);

    patch_rel32(base, jo_oom1, n); patch_rel32(base, jo_oom2, n);
    n = em8(base, n, 0xba); n = em32(base, n, isolate.STATUS_OOM);
    n = em8(base, n, 0xc3);

    patch_rel32(base, je_t0, n); patch_rel32(base, je_t1, n); patch_rel32(base, je_t2, n);
    n = em8(base, n, 0xba); n = em32(base, n, isolate.STATUS_TYPE_ERR);
    em8(base, n, 0xc3)
}

// stub_str_concat: %rax = str_a, %rcx = str_b -> %rax = new_str, %rdx = 0 (OK) or STATUS_OOM (5)
def emit_stub_str_concat(base: long, n: long) noalloc -> long {
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xc0);
    n = em8(base, n, 0x41); n = em8(base, n, 0x81); n = em8(base, n, 0xe0); n = em32(base, n, 0xffffff);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x6b); n = em8(base, n, 0xc0); n = em8(base, n, 96);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x03); n = em8(base, n, 0x44); n = em8(base, n, 0x24); n = em8(base, n, 104);

    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xc9);
    n = em8(base, n, 0x41); n = em8(base, n, 0x81); n = em8(base, n, 0xe1); n = em32(base, n, 0xffffff);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x6b); n = em8(base, n, 0xc9); n = em8(base, n, 96);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x03); n = em8(base, n, 0x4c); n = em8(base, n, 0x24); n = em8(base, n, 104);

    n = em8(base, n, 0x49); n = em8(base, n, 0x8b); n = em8(base, n, 0x70); n = em8(base, n, 16);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x8b); n = em8(base, n, 0x59); n = em8(base, n, 16);
    n = em8(base, n, 0x4a); n = em8(base, n, 0x8d); n = em8(base, n, 0x04); n = em8(base, n, 0x1e);
    n = em8(base, n, 0x48); n = em8(base, n, 0x83); n = em8(base, n, 0xf8); n = em8(base, n, isolate.STR_MAX_BYTES);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8f); let j_oom1 = n; n = em32(base, n, 0);

    n = em8(base, n, 0x4d); n = em8(base, n, 0x8b); n = em8(base, n, 0x7c); n = em8(base, n, 0x24); n = em8(base, n, 112);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x85); n = em8(base, n, 0xff);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x88); let j_oom2 = n; n = em32(base, n, 0);

    n = em8(base, n, 0x4c); n = em8(base, n, 0x89); n = em8(base, n, 0xfa);
    n = em8(base, n, 0x48); n = em8(base, n, 0x6b); n = em8(base, n, 0xd2); n = em8(base, n, 96);
    n = em8(base, n, 0x49); n = em8(base, n, 0x03); n = em8(base, n, 0x54); n = em8(base, n, 0x24); n = em8(base, n, 104);
    n = em8(base, n, 0x48); n = em8(base, n, 0x8b); n = em8(base, n, 0x4a); n = em8(base, n, 16);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0x4c); n = em8(base, n, 0x24); n = em8(base, n, 112);
    n = em8(base, n, 0x49); n = em8(base, n, 0xff); n = em8(base, n, 0x44); n = em8(base, n, 0x24); n = em8(base, n, 120);
    n = em8(base, n, 0x48); n = em8(base, n, 0xc7); n = em8(base, n, 0x02); n = em32(base, n, 1);
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0x42); n = em8(base, n, 16);

    n = em8(base, n, 0x41); n = em8(base, n, 0x57);
    n = em8(base, n, 0x50);

    n = em8(base, n, 0x31); n = em8(base, n, 0xc9);
    let lpa = n;
    n = em8(base, n, 0x48); n = em8(base, n, 0x39); n = em8(base, n, 0xf1);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8d); let j_lpa_end = n; n = em32(base, n, 0);
    n = em8(base, n, 0x41); n = em8(base, n, 0x0f); n = em8(base, n, 0xb6); n = em8(base, n, 0x44); n = em8(base, n, 0x08); n = em8(base, n, 32);
    n = em8(base, n, 0x88); n = em8(base, n, 0x44); n = em8(base, n, 0x0a); n = em8(base, n, 32);
    n = em8(base, n, 0x48); n = em8(base, n, 0xff); n = em8(base, n, 0xc1);
    n = em8(base, n, 0xe9); let j_lpa = n; n = em32(base, n, 0); patch_rel32(base, j_lpa, lpa);
    patch_rel32(base, j_lpa_end, n);

    n = em8(base, n, 0x4c); n = em8(base, n, 0x8d); n = em8(base, n, 0x3c); n = em8(base, n, 0x32);
    n = em8(base, n, 0x31); n = em8(base, n, 0xc9);
    let lpb = n;
    n = em8(base, n, 0x4c); n = em8(base, n, 0x39); n = em8(base, n, 0xd9);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8d); let j_lpb_end = n; n = em32(base, n, 0);
    n = em8(base, n, 0x41); n = em8(base, n, 0x0f); n = em8(base, n, 0xb6); n = em8(base, n, 0x44); n = em8(base, n, 0x09); n = em8(base, n, 32);
    n = em8(base, n, 0x41); n = em8(base, n, 0x88); n = em8(base, n, 0x44); n = em8(base, n, 0x0f); n = em8(base, n, 32);
    n = em8(base, n, 0x48); n = em8(base, n, 0xff); n = em8(base, n, 0xc1);
    n = em8(base, n, 0xe9); let j_lpb = n; n = em32(base, n, 0); patch_rel32(base, j_lpb, lpb);
    patch_rel32(base, j_lpb_end, n);

    n = em8(base, n, 0x5e);
    n = em8(base, n, 0x48); n = em8(base, n, 0xb8); n = em64(base, n, 2166136261);
    n = em8(base, n, 0x31); n = em8(base, n, 0xc9);
    let lph = n;
    n = em8(base, n, 0x48); n = em8(base, n, 0x39); n = em8(base, n, 0xf1);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8d); let j_lph_end = n; n = em32(base, n, 0);
    n = em8(base, n, 0x44); n = em8(base, n, 0x0f); n = em8(base, n, 0xb6); n = em8(base, n, 0x44); n = em8(base, n, 0x0a); n = em8(base, n, 32);
    n = em8(base, n, 0x4c); n = em8(base, n, 0x31); n = em8(base, n, 0xc0);
    n = em8(base, n, 0x48); n = em8(base, n, 0x69); n = em8(base, n, 0xc0); n = em32(base, n, 16777619);
    n = em8(base, n, 0x89); n = em8(base, n, 0xc0);
    n = em8(base, n, 0x48); n = em8(base, n, 0xff); n = em8(base, n, 0xc1);
    n = em8(base, n, 0xe9); let j_lph = n; n = em32(base, n, 0); patch_rel32(base, j_lph, lph);
    patch_rel32(base, j_lph_end, n);
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0x42); n = em8(base, n, 24);

    n = em8(base, n, 0x41); n = em8(base, n, 0x5f);
    n = em8(base, n, 0x48); n = em8(base, n, 0x8b); n = em8(base, n, 0x42); n = em8(base, n, 8);
    n = em8(base, n, 0x48); n = em8(base, n, 0xc1); n = em8(base, n, 0xe0); n = em8(base, n, 24);
    n = em8(base, n, 0x4c); n = em8(base, n, 0x09); n = em8(base, n, 0xf8);
    n = em8(base, n, 0x49); n = em8(base, n, 0xbb); n = em64(base, n, value.TAG_STR);
    n = em8(base, n, 0x4c); n = em8(base, n, 0x09); n = em8(base, n, 0xd8);
    n = em8(base, n, 0x31); n = em8(base, n, 0xd2);
    n = em8(base, n, 0xc3);

    patch_rel32(base, j_oom1, n); patch_rel32(base, j_oom2, n);
    n = em8(base, n, 0xba); n = em32(base, n, isolate.STATUS_OOM);
    em8(base, n, 0xc3)
}

// stub_str_eq: %rax = str_a, %rcx = str_b -> %rax = 1 (eq) or 0 (ne)
def emit_stub_str_eq(base: long, n: long) noalloc -> long {
    n = em8(base, n, 0x48); n = em8(base, n, 0x39); n = em8(base, n, 0xc8);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x84); let j_ret1_a = n; n = em32(base, n, 0);

    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xc0);
    n = em8(base, n, 0x41); n = em8(base, n, 0x81); n = em8(base, n, 0xe0); n = em32(base, n, 0xffffff);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x6b); n = em8(base, n, 0xc0); n = em8(base, n, 96);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x03); n = em8(base, n, 0x44); n = em8(base, n, 0x24); n = em8(base, n, 104);

    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xc9);
    n = em8(base, n, 0x41); n = em8(base, n, 0x81); n = em8(base, n, 0xe1); n = em32(base, n, 0xffffff);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x6b); n = em8(base, n, 0xc9); n = em8(base, n, 96);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x03); n = em8(base, n, 0x4c); n = em8(base, n, 0x24); n = em8(base, n, 104);

    n = em8(base, n, 0x49); n = em8(base, n, 0x8b); n = em8(base, n, 0x50); n = em8(base, n, 16);
    n = em8(base, n, 0x49); n = em8(base, n, 0x3b); n = em8(base, n, 0x51); n = em8(base, n, 16);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let j_ret0_a = n; n = em32(base, n, 0);

    n = em8(base, n, 0x49); n = em8(base, n, 0x8b); n = em8(base, n, 0x70); n = em8(base, n, 24);
    n = em8(base, n, 0x49); n = em8(base, n, 0x3b); n = em8(base, n, 0x71); n = em8(base, n, 24);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let j_ret0_b = n; n = em32(base, n, 0);

    n = em8(base, n, 0x31); n = em8(base, n, 0xc9);
    let lp = n;
    n = em8(base, n, 0x48); n = em8(base, n, 0x39); n = em8(base, n, 0xd1);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8d); let j_ret1_b = n; n = em32(base, n, 0);
    n = em8(base, n, 0x41); n = em8(base, n, 0x0f); n = em8(base, n, 0xb6); n = em8(base, n, 0x44); n = em8(base, n, 0x08); n = em8(base, n, 32);
    n = em8(base, n, 0x41); n = em8(base, n, 0x0f); n = em8(base, n, 0xb6); n = em8(base, n, 0x74); n = em8(base, n, 0x09); n = em8(base, n, 32);
    n = em8(base, n, 0x39); n = em8(base, n, 0xf0);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let j_ret0_c = n; n = em32(base, n, 0);
    n = em8(base, n, 0x48); n = em8(base, n, 0xff); n = em8(base, n, 0xc1);
    n = em8(base, n, 0xe9); let j_lp = n; n = em32(base, n, 0); patch_rel32(base, j_lp, lp);

    patch_rel32(base, j_ret1_a, n); patch_rel32(base, j_ret1_b, n);
    n = em8(base, n, 0xb8); n = em32(base, n, 1);
    n = em8(base, n, 0xc3);

    patch_rel32(base, j_ret0_a, n); patch_rel32(base, j_ret0_b, n); patch_rel32(base, j_ret0_c, n);
    n = em8(base, n, 0x31); n = em8(base, n, 0xc0);
    em8(base, n, 0xc3)
}

// --- Array x86-64 Stubs ---

// stub_new_arr: %rcx = init_cap (>= 8) -> %rax = TAG_ARR handle, %rdx = 0 (OK) or 5 (OOM)
def emit_stub_new_arr(base: long, n: long) noalloc -> long {
    // r8 = arr_free_head (136(%r12)); if < 0 -> OOM
    n = em8(base, n, 0x4d); n = em8(base, n, 0x8b); n = em8(base, n, 0x84); n = em8(base, n, 0x24); n = em32(base, n, 136);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x85); n = em8(base, n, 0xc0);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x88); let j_oom1 = n; n = em32(base, n, 0);
    // r9 = elem_len (160(%r12)); rax = r9 + rcx; if > ELEM_CAP -> OOM
    n = em8(base, n, 0x4d); n = em8(base, n, 0x8b); n = em8(base, n, 0x8c); n = em8(base, n, 0x24); n = em32(base, n, 160);
    n = em8(base, n, 0x4a); n = em8(base, n, 0x8d); n = em8(base, n, 0x04); n = em8(base, n, 0x09); // lea (%rcx, %r9, 1), %rax? Wait: REX.X=1(r9), B=0(rcx) -> 0x4a!
    n = em8(base, n, 0x48); n = em8(base, n, 0x3d); n = em32(base, n, isolate.ELEM_CAP);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8f); let j_oom2 = n; n = em32(base, n, 0);
    // Commit elem_len = %rax
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0x84); n = em8(base, n, 0x24); n = em32(base, n, 160);
    // rsi = arr_p = r8 * 48 + arr_base (128(%r12))
    n = em8(base, n, 0x4c); n = em8(base, n, 0x89); n = em8(base, n, 0xc6);
    n = em8(base, n, 0x48); n = em8(base, n, 0x6b); n = em8(base, n, 0xf6); n = em8(base, n, 48);
    n = em8(base, n, 0x49); n = em8(base, n, 0x03); n = em8(base, n, 0xb4); n = em8(base, n, 0x24); n = em32(base, n, 128);
    // Pop arr_free_head = 16(%rsi); inc arr_live (144(%r12))
    n = em8(base, n, 0x48); n = em8(base, n, 0x8b); n = em8(base, n, 0x46); n = em8(base, n, 16);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0x84); n = em8(base, n, 0x24); n = em32(base, n, 136);
    n = em8(base, n, 0x49); n = em8(base, n, 0xff); n = em8(base, n, 0x84); n = em8(base, n, 0x24); n = em32(base, n, 144);
    // Initialize header: rc=1, len=0, cap=%rcx, eoff=%r9, flags=0
    n = em8(base, n, 0x48); n = em8(base, n, 0xc7); n = em8(base, n, 0x06); n = em32(base, n, 1);
    n = em8(base, n, 0x48); n = em8(base, n, 0xc7); n = em8(base, n, 0x46); n = em8(base, n, 16); n = em32(base, n, 0);
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0x4e); n = em8(base, n, 24);
    n = em8(base, n, 0x4c); n = em8(base, n, 0x89); n = em8(base, n, 0x4e); n = em8(base, n, 32);
    n = em8(base, n, 0x48); n = em8(base, n, 0xc7); n = em8(base, n, 0x46); n = em8(base, n, 40); n = em32(base, n, 0);
    // Zero-fill cap (%rcx) slots at rdx = elem_base (152(%r12)) + r9 * 8
    n = em8(base, n, 0x49); n = em8(base, n, 0x8b); n = em8(base, n, 0x94); n = em8(base, n, 0x24); n = em32(base, n, 152);
    n = em8(base, n, 0x4a); n = em8(base, n, 0x8d); n = em8(base, n, 0x14); n = em8(base, n, 0xca); // lea (%rdx, %r9, 8), %rdx
    n = em8(base, n, 0x45); n = em8(base, n, 0x31); n = em8(base, n, 0xdb); // xor %r11d, %r11d
    let lpz = n;
    n = em8(base, n, 0x49); n = em8(base, n, 0x39); n = em8(base, n, 0xcb); // cmp %rcx, %r11
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8d); let j_lpz_end = n; n = em32(base, n, 0);
    n = em8(base, n, 0x4a); n = em8(base, n, 0xc7); n = em8(base, n, 0x04); n = em8(base, n, 0xda); n = em32(base, n, 0);
    n = em8(base, n, 0x49); n = em8(base, n, 0xff); n = em8(base, n, 0xc3);
    n = em8(base, n, 0xe9); let j_lpz = n; n = em32(base, n, 0); patch_rel32(base, j_lpz, lpz);
    patch_rel32(base, j_lpz_end, n);
    // Build handle: gen = 8(%rsi); (TAG_ARR | (gen << 24) | r8) -> %rax; xor %edx, %edx; ret
    n = em8(base, n, 0x48); n = em8(base, n, 0x8b); n = em8(base, n, 0x46); n = em8(base, n, 8);
    n = em8(base, n, 0x48); n = em8(base, n, 0xc1); n = em8(base, n, 0xe0); n = em8(base, n, 24);
    n = em8(base, n, 0x4c); n = em8(base, n, 0x09); n = em8(base, n, 0xc0);
    n = em8(base, n, 0x49); n = em8(base, n, 0xbb); n = em64(base, n, value.TAG_ARR);
    n = em8(base, n, 0x4c); n = em8(base, n, 0x09); n = em8(base, n, 0xd8);
    n = em8(base, n, 0x31); n = em8(base, n, 0xd2);
    n = em8(base, n, 0xc3);

    patch_rel32(base, j_oom1, n); patch_rel32(base, j_oom2, n);
    n = em8(base, n, 0xba); n = em32(base, n, isolate.STATUS_OOM);
    em8(base, n, 0xc3)
}

// stub_arr_grow: %rsi = arr_p, %r11 = min_cap -> %r15 = 0 (OK) or 5 (OOM).
// Preserves %rsi, %rcx, %rdx.
def emit_stub_arr_grow(base: long, n: long) noalloc -> long {
    // push %rcx; push %rdx
    n = em8(base, n, 0x51); n = em8(base, n, 0x52);
    // r8 = new_cap = 24(%rsi) * 2 (min 8)
    n = em8(base, n, 0x4c); n = em8(base, n, 0x8b); n = em8(base, n, 0x46); n = em8(base, n, 24);
    n = em8(base, n, 0x49); n = em8(base, n, 0xd1); n = em8(base, n, 0xe0); // shl $1, %r8
    n = em8(base, n, 0x49); n = em8(base, n, 0x83); n = em8(base, n, 0xf8); n = em8(base, n, 8);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8d); let j_cap_ok = n; n = em32(base, n, 0);
    n = em8(base, n, 0x41); n = em8(base, n, 0xb8); n = em32(base, n, 8);
    patch_rel32(base, j_cap_ok, n);
    let lp_dbl = n;
    n = em8(base, n, 0x4d); n = em8(base, n, 0x39); n = em8(base, n, 0xd8); // cmp %r11, %r8
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8d); let j_dbl_end = n; n = em32(base, n, 0);
    n = em8(base, n, 0x49); n = em8(base, n, 0xd1); n = em8(base, n, 0xe0);
    n = em8(base, n, 0xe9); let j_dbl = n; n = em32(base, n, 0); patch_rel32(base, j_dbl, lp_dbl);
    patch_rel32(base, j_dbl_end, n);

    // r9 = new_off = elem_len (160(%r12)); rax = r9 + r8; if > ELEM_CAP -> OOM
    n = em8(base, n, 0x4d); n = em8(base, n, 0x8b); n = em8(base, n, 0x8c); n = em8(base, n, 0x24); n = em32(base, n, 160);
    n = em8(base, n, 0x4b); n = em8(base, n, 0x8d); n = em8(base, n, 0x04); n = em8(base, n, 0x08); // lea (%r8, %r9, 1), %rax
    n = em8(base, n, 0x48); n = em8(base, n, 0x3d); n = em32(base, n, isolate.ELEM_CAP);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8f); let j_oom = n; n = em32(base, n, 0);
    // Commit elem_len = %rax
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0x84); n = em8(base, n, 0x24); n = em32(base, n, 160);

    // Copy old_len (16(%rsi)) qwords from old_ptr (%rcx) to new_ptr (%rdx)
    // r15 = elem_base (152(%r12))
    n = em8(base, n, 0x4d); n = em8(base, n, 0x8b); n = em8(base, n, 0xbc); n = em8(base, n, 0x24); n = em32(base, n, 152);
    // rcx = elem_base + old_off(32(%rsi))*8
    n = em8(base, n, 0x48); n = em8(base, n, 0x8b); n = em8(base, n, 0x4e); n = em8(base, n, 32);
    n = em8(base, n, 0x49); n = em8(base, n, 0x8d); n = em8(base, n, 0x0c); n = em8(base, n, 0xcf); // lea (%r15, %rcx, 8), %rcx
    // rdx = elem_base + new_off(%r9)*8
    n = em8(base, n, 0x4b); n = em8(base, n, 0x8d); n = em8(base, n, 0x14); n = em8(base, n, 0xcf); // lea (%r15, %r9, 8), %rdx
    // r11 = old_len = 16(%rsi); r15 = 0
    n = em8(base, n, 0x4c); n = em8(base, n, 0x8b); n = em8(base, n, 0x5e); n = em8(base, n, 16);
    n = em8(base, n, 0x45); n = em8(base, n, 0x31); n = em8(base, n, 0xff);
    let lpc = n;
    n = em8(base, n, 0x4d); n = em8(base, n, 0x39); n = em8(base, n, 0xdf); // cmp %r11, %r15
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8d); let j_lpc_end = n; n = em32(base, n, 0);
    n = em8(base, n, 0x4a); n = em8(base, n, 0x8b); n = em8(base, n, 0x04); n = em8(base, n, 0xf9); // mov (%rcx,%r15,8), %rax
    n = em8(base, n, 0x4a); n = em8(base, n, 0x89); n = em8(base, n, 0x04); n = em8(base, n, 0xfa); // mov %rax, (%rdx,%r15,8)
    n = em8(base, n, 0x49); n = em8(base, n, 0xff); n = em8(base, n, 0xc7);
    n = em8(base, n, 0xe9); let j_lpc = n; n = em32(base, n, 0); patch_rel32(base, j_lpc, lpc);
    patch_rel32(base, j_lpc_end, n);

    // Zero-fill r15..r8-1 at (%rdx, %r15, 8)
    let lpz = n;
    n = em8(base, n, 0x4d); n = em8(base, n, 0x39); n = em8(base, n, 0xc7); // cmp %r8, %r15
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8d); let j_lpz_end = n; n = em32(base, n, 0);
    n = em8(base, n, 0x4a); n = em8(base, n, 0xc7); n = em8(base, n, 0x04); n = em8(base, n, 0xfa); n = em32(base, n, 0);
    n = em8(base, n, 0x49); n = em8(base, n, 0xff); n = em8(base, n, 0xc7);
    n = em8(base, n, 0xe9); let j_lpz = n; n = em32(base, n, 0); patch_rel32(base, j_lpz, lpz);
    patch_rel32(base, j_lpz_end, n);

    // Update header: cap = %r8, eoff = %r9; return %r15 = 0
    n = em8(base, n, 0x4c); n = em8(base, n, 0x89); n = em8(base, n, 0x46); n = em8(base, n, 24);
    n = em8(base, n, 0x4c); n = em8(base, n, 0x89); n = em8(base, n, 0x4e); n = em8(base, n, 32);
    n = em8(base, n, 0x45); n = em8(base, n, 0x31); n = em8(base, n, 0xff);
    n = em8(base, n, 0x5a); n = em8(base, n, 0x59);
    n = em8(base, n, 0xc3);

    patch_rel32(base, j_oom, n);
    n = em8(base, n, 0x41); n = em8(base, n, 0xbf); n = em32(base, n, isolate.STATUS_OOM);
    n = em8(base, n, 0x5a); n = em8(base, n, 0x59);
    em8(base, n, 0xc3)
}

// Helper: verify %rax is live TAG_ARR -> leaves arr_p in %rsi, jumps to err_fixups on fail
// stub_arr_get: %rax = recv, %rcx = idx -> %rax = val, %rdx = 0 (OK) or 8 (TYPE_ERR)
def emit_stub_arr_get(base: long, n: long) noalloc -> long {
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xc6);
    n = em8(base, n, 0x48); n = em8(base, n, 0xc1); n = em8(base, n, 0xee); n = em8(base, n, 48);
    n = em8(base, n, 0x81); n = em8(base, n, 0xfe); n = em32(base, n, 0xfff9);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let je0 = n; n = em32(base, n, 0);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xc0);
    n = em8(base, n, 0x41); n = em8(base, n, 0x81); n = em8(base, n, 0xe0); n = em32(base, n, 0xffffff);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xc1);
    n = em8(base, n, 0x49); n = em8(base, n, 0xc1); n = em8(base, n, 0xe9); n = em8(base, n, 24);
    n = em8(base, n, 0x41); n = em8(base, n, 0x81); n = em8(base, n, 0xe1); n = em32(base, n, 255);
    n = em8(base, n, 0x4c); n = em8(base, n, 0x89); n = em8(base, n, 0xc6);
    n = em8(base, n, 0x48); n = em8(base, n, 0x6b); n = em8(base, n, 0xf6); n = em8(base, n, 48);
    n = em8(base, n, 0x49); n = em8(base, n, 0x03); n = em8(base, n, 0xb4); n = em8(base, n, 0x24); n = em32(base, n, 128);
    n = em8(base, n, 0x48); n = em8(base, n, 0x83); n = em8(base, n, 0x3e); n = em8(base, n, 0);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8e); let je1 = n; n = em32(base, n, 0);
    n = em8(base, n, 0x4c); n = em8(base, n, 0x39); n = em8(base, n, 0x4e); n = em8(base, n, 8);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let je2 = n; n = em32(base, n, 0);

    // Bounds check: if idx < 0 || idx >= len (16(%rsi)) -> return 0
    n = em8(base, n, 0x48); n = em8(base, n, 0x85); n = em8(base, n, 0xc9);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x88); let j_oob1 = n; n = em32(base, n, 0);
    n = em8(base, n, 0x48); n = em8(base, n, 0x3b); n = em8(base, n, 0x4e); n = em8(base, n, 16);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8d); let j_oob2 = n; n = em32(base, n, 0);
    // r8 = eoff (32(%rsi)) + idx (%rcx); rax = elem_base[%r8]
    n = em8(base, n, 0x4c); n = em8(base, n, 0x8b); n = em8(base, n, 0x46); n = em8(base, n, 32);
    n = em8(base, n, 0x49); n = em8(base, n, 0x01); n = em8(base, n, 0xc8);
    n = em8(base, n, 0x49); n = em8(base, n, 0x8b); n = em8(base, n, 0x94); n = em8(base, n, 0x24); n = em32(base, n, 152);
    n = em8(base, n, 0x4a); n = em8(base, n, 0x8b); n = em8(base, n, 0x04); n = em8(base, n, 0xc2); // mov (%rdx,%r8,8), %rax
    n = em8(base, n, 0x31); n = em8(base, n, 0xd2);
    n = em8(base, n, 0xc3);

    patch_rel32(base, j_oob1, n); patch_rel32(base, j_oob2, n);
    n = em8(base, n, 0x31); n = em8(base, n, 0xc0);
    n = em8(base, n, 0x31); n = em8(base, n, 0xd2);
    n = em8(base, n, 0xc3);

    patch_rel32(base, je0, n); patch_rel32(base, je1, n); patch_rel32(base, je2, n);
    n = em8(base, n, 0xba); n = em32(base, n, isolate.STATUS_TYPE_ERR);
    em8(base, n, 0xc3)
}

// stub_arr_set: %rax = recv, %rcx = idx, %rdx = val -> %rdx = 0 (OK), 8 (TYPE_ERR), 5 (OOM)
def emit_stub_arr_set(base: long, n: long, stub_grow: long, stub_retain: long, stub_release: long) noalloc -> long {
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xc6);
    n = em8(base, n, 0x48); n = em8(base, n, 0xc1); n = em8(base, n, 0xee); n = em8(base, n, 48);
    n = em8(base, n, 0x81); n = em8(base, n, 0xfe); n = em32(base, n, 0xfff9);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let je0 = n; n = em32(base, n, 0);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xc0);
    n = em8(base, n, 0x41); n = em8(base, n, 0x81); n = em8(base, n, 0xe0); n = em32(base, n, 0xffffff);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xc1);
    n = em8(base, n, 0x49); n = em8(base, n, 0xc1); n = em8(base, n, 0xe9); n = em8(base, n, 24);
    n = em8(base, n, 0x41); n = em8(base, n, 0x81); n = em8(base, n, 0xe1); n = em32(base, n, 255);
    n = em8(base, n, 0x4c); n = em8(base, n, 0x89); n = em8(base, n, 0xc6);
    n = em8(base, n, 0x48); n = em8(base, n, 0x6b); n = em8(base, n, 0xf6); n = em8(base, n, 48);
    n = em8(base, n, 0x49); n = em8(base, n, 0x03); n = em8(base, n, 0xb4); n = em8(base, n, 0x24); n = em32(base, n, 128);
    n = em8(base, n, 0x48); n = em8(base, n, 0x83); n = em8(base, n, 0x3e); n = em8(base, n, 0);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8e); let je1 = n; n = em32(base, n, 0);
    n = em8(base, n, 0x4c); n = em8(base, n, 0x39); n = em8(base, n, 0x4e); n = em8(base, n, 8);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let je2 = n; n = em32(base, n, 0);

    // If idx < 0 -> no-op OK
    n = em8(base, n, 0x48); n = em8(base, n, 0x85); n = em8(base, n, 0xc9);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x88); let j_ok_noop = n; n = em32(base, n, 0);

    // If idx >= cap (24(%rsi)) -> grow(min_cap = idx + 1)
    n = em8(base, n, 0x48); n = em8(base, n, 0x3b); n = em8(base, n, 0x4e); n = em8(base, n, 24);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8c); let j_no_grow = n; n = em32(base, n, 0);
    n = em8(base, n, 0x4c); n = em8(base, n, 0x8d); n = em8(base, n, 0x59); n = em8(base, n, 1); // lea 1(%rcx), %r11
    n = em8(base, n, 0xe8); let c_grow = n; n = em32(base, n, 0); patch_rel32(base, c_grow, stub_grow);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x85); n = em8(base, n, 0xff);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let j_oom = n; n = em32(base, n, 0);
    patch_rel32(base, j_no_grow, n);

    // r8 = &elem_base[eoff + idx]
    n = em8(base, n, 0x4c); n = em8(base, n, 0x8b); n = em8(base, n, 0x46); n = em8(base, n, 32);
    n = em8(base, n, 0x49); n = em8(base, n, 0x01); n = em8(base, n, 0xc8);
    n = em8(base, n, 0x49); n = em8(base, n, 0xc1); n = em8(base, n, 0xe0); n = em8(base, n, 3);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x03); n = em8(base, n, 0x84); n = em8(base, n, 0x24); n = em32(base, n, 152);

    // Retain val (%rdx)
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xd0);
    n = em8(base, n, 0xe8); let c_ret = n; n = em32(base, n, 0); patch_rel32(base, c_ret, stub_retain);

    // If idx >= len (16(%rsi)): update len = idx + 1, write val, return OK
    n = em8(base, n, 0x48); n = em8(base, n, 0x3b); n = em8(base, n, 0x4e); n = em8(base, n, 16);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8c); let j_inb = n; n = em32(base, n, 0);
    n = em8(base, n, 0x48); n = em8(base, n, 0x8d); n = em8(base, n, 0x41); n = em8(base, n, 1);
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0x46); n = em8(base, n, 16);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0x10); // mov %rdx, (%r8)
    n = em8(base, n, 0x31); n = em8(base, n, 0xd2);
    n = em8(base, n, 0xc3);

    // In-bounds overwrite: old = (%r8); (%r8) = val; release(old); return OK
    patch_rel32(base, j_inb, n);
    n = em8(base, n, 0x49); n = em8(base, n, 0x8b); n = em8(base, n, 0x00); // mov (%r8), %rax
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0x10); // mov %rdx, (%r8)
    n = em8(base, n, 0xe8); let c_rel = n; n = em32(base, n, 0); patch_rel32(base, c_rel, stub_release);

    patch_rel32(base, j_ok_noop, n);
    n = em8(base, n, 0x31); n = em8(base, n, 0xd2);
    n = em8(base, n, 0xc3);

    patch_rel32(base, j_oom, n);
    n = em8(base, n, 0xba); n = em32(base, n, isolate.STATUS_OOM);
    n = em8(base, n, 0xc3);

    patch_rel32(base, je0, n); patch_rel32(base, je1, n); patch_rel32(base, je2, n);
    n = em8(base, n, 0xba); n = em32(base, n, isolate.STATUS_TYPE_ERR);
    em8(base, n, 0xc3)
}

// stub_arr_push: %rax = recv, %rdx = val -> %rax = new_len, %rdx = 0 (OK), 8 (TYPE_ERR), 5 (OOM)
def emit_stub_arr_push(base: long, n: long, stub_grow: long, stub_retain: long) noalloc -> long {
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xc6);
    n = em8(base, n, 0x48); n = em8(base, n, 0xc1); n = em8(base, n, 0xee); n = em8(base, n, 48);
    n = em8(base, n, 0x81); n = em8(base, n, 0xfe); n = em32(base, n, 0xfff9);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let je0 = n; n = em32(base, n, 0);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xc0);
    n = em8(base, n, 0x41); n = em8(base, n, 0x81); n = em8(base, n, 0xe0); n = em32(base, n, 0xffffff);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xc1);
    n = em8(base, n, 0x49); n = em8(base, n, 0xc1); n = em8(base, n, 0xe9); n = em8(base, n, 24);
    n = em8(base, n, 0x41); n = em8(base, n, 0x81); n = em8(base, n, 0xe1); n = em32(base, n, 255);
    n = em8(base, n, 0x4c); n = em8(base, n, 0x89); n = em8(base, n, 0xc6);
    n = em8(base, n, 0x48); n = em8(base, n, 0x6b); n = em8(base, n, 0xf6); n = em8(base, n, 48);
    n = em8(base, n, 0x49); n = em8(base, n, 0x03); n = em8(base, n, 0xb4); n = em8(base, n, 0x24); n = em32(base, n, 128);
    n = em8(base, n, 0x48); n = em8(base, n, 0x83); n = em8(base, n, 0x3e); n = em8(base, n, 0);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8e); let je1 = n; n = em32(base, n, 0);
    n = em8(base, n, 0x4c); n = em8(base, n, 0x39); n = em8(base, n, 0x4e); n = em8(base, n, 8);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let je2 = n; n = em32(base, n, 0);

    // rcx = len (16(%rsi)); if len >= cap (24(%rsi)) -> grow(len + 1)
    n = em8(base, n, 0x48); n = em8(base, n, 0x8b); n = em8(base, n, 0x4e); n = em8(base, n, 16);
    n = em8(base, n, 0x48); n = em8(base, n, 0x3b); n = em8(base, n, 0x4e); n = em8(base, n, 24);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8c); let j_no_grow = n; n = em32(base, n, 0);
    n = em8(base, n, 0x4c); n = em8(base, n, 0x8d); n = em8(base, n, 0x59); n = em8(base, n, 1);
    n = em8(base, n, 0xe8); let c_grow = n; n = em32(base, n, 0); patch_rel32(base, c_grow, stub_grow);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x85); n = em8(base, n, 0xff);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let j_oom = n; n = em32(base, n, 0);
    patch_rel32(base, j_no_grow, n);

    // Retain val (%rdx)
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xd0);
    n = em8(base, n, 0xe8); let c_ret = n; n = em32(base, n, 0); patch_rel32(base, c_ret, stub_retain);

    // r8 = elem_base + (eoff + len) * 8; (%r8) = val; len = len + 1 -> %rax
    n = em8(base, n, 0x4c); n = em8(base, n, 0x8b); n = em8(base, n, 0x46); n = em8(base, n, 32);
    n = em8(base, n, 0x49); n = em8(base, n, 0x01); n = em8(base, n, 0xc8);
    n = em8(base, n, 0x49); n = em8(base, n, 0xc1); n = em8(base, n, 0xe0); n = em8(base, n, 3);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x03); n = em8(base, n, 0x84); n = em8(base, n, 0x24); n = em32(base, n, 152);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0x10);
    n = em8(base, n, 0x48); n = em8(base, n, 0x8d); n = em8(base, n, 0x41); n = em8(base, n, 1);
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0x46); n = em8(base, n, 16);
    n = em8(base, n, 0x31); n = em8(base, n, 0xd2);
    n = em8(base, n, 0xc3);

    patch_rel32(base, j_oom, n);
    n = em8(base, n, 0xba); n = em32(base, n, isolate.STATUS_OOM);
    n = em8(base, n, 0xc3);

    patch_rel32(base, je0, n); patch_rel32(base, je1, n); patch_rel32(base, je2, n);
    n = em8(base, n, 0xba); n = em32(base, n, isolate.STATUS_TYPE_ERR);
    em8(base, n, 0xc3)
}


// --- Promise, Microtask & AsyncFrame x86-64 Stubs ---

// stub_prom_alloc: %rsi = state (0/1/2), %rdx = val -> %rax = handle, %rdx = 0 (OK) or 5 (OOM)
def emit_stub_prom_alloc(base: long, n: long, stub_retain: long) noalloc -> long {
    // rcx = prom_free_head (184(%r12)); if < 0 -> OOM
    n = em8(base, n, 0x49); n = em8(base, n, 0x8b); n = em8(base, n, 0x8c); n = em8(base, n, 0x24); n = em32(base, n, 184);
    n = em8(base, n, 0x48); n = em8(base, n, 0x85); n = em8(base, n, 0xc9);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x88); let j_oom = n; n = em32(base, n, 0);

    // r8 = (rcx << 6) + prom_base (176(%r12))
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xc8);
    n = em8(base, n, 0x49); n = em8(base, n, 0xc1); n = em8(base, n, 0xe0); n = em8(base, n, 6);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x03); n = em8(base, n, 0x84); n = em8(base, n, 0x24); n = em32(base, n, 176);

    // prom_free_head = 16(%r8)
    n = em8(base, n, 0x49); n = em8(base, n, 0x8b); n = em8(base, n, 0x40); n = em8(base, n, 16);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0x84); n = em8(base, n, 0x24); n = em32(base, n, 184);

    // 0(%r8) = 1; 16(%r8) = %rsi; 32(%r8) = -1; 40(%r8) = -1; 48(%r8) = 0; 56(%r8) = 0
    n = em8(base, n, 0x49); n = em8(base, n, 0xc7); n = em8(base, n, 0x00); n = em32(base, n, 1);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0x70); n = em8(base, n, 16);
    n = em8(base, n, 0x49); n = em8(base, n, 0xc7); n = em8(base, n, 0x40); n = em8(base, n, 24); n = em32(base, n, 0);
    n = em8(base, n, 0x49); n = em8(base, n, 0xc7); n = em8(base, n, 0x40); n = em8(base, n, 32); n = em32(base, n, -1);
    n = em8(base, n, 0x49); n = em8(base, n, 0xc7); n = em8(base, n, 0x40); n = em8(base, n, 40); n = em32(base, n, -1);
    n = em8(base, n, 0x49); n = em8(base, n, 0xc7); n = em8(base, n, 0x40); n = em8(base, n, 48); n = em32(base, n, 0);
    n = em8(base, n, 0x49); n = em8(base, n, 0xc7); n = em8(base, n, 0x40); n = em8(base, n, 56); n = em32(base, n, 0);

    // If state != 0: 24(%r8) = %rdx; retain(%rdx)
    n = em8(base, n, 0x48); n = em8(base, n, 0x85); n = em8(base, n, 0xf6);
    n = em8(base, n, 0x74); let j_pend = n; n = em8(base, n, 0);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0x50); n = em8(base, n, 24);
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xd0);
    n = em8(base, n, 0xe8); let c_ret = n; n = em32(base, n, 0); patch_rel32(base, c_ret, stub_retain);
    isolate.wr8(base + j_pend, n - (j_pend + 1));

    // prom_live++ (192(%r12))
    n = em8(base, n, 0x49); n = em8(base, n, 0xff); n = em8(base, n, 0x84); n = em8(base, n, 0x24); n = em32(base, n, 192);

    // Build handle: rax = (8(%r8) << 24) | rcx | TAG_PROMISE
    n = em8(base, n, 0x49); n = em8(base, n, 0x8b); n = em8(base, n, 0x40); n = em8(base, n, 8);
    n = em8(base, n, 0x48); n = em8(base, n, 0xc1); n = em8(base, n, 0xe0); n = em8(base, n, 24);
    n = em8(base, n, 0x48); n = em8(base, n, 0x09); n = em8(base, n, 0xc8);
    n = em8(base, n, 0x49); n = em8(base, n, 0xb9); n = em64(base, n, value.TAG_PROMISE);
    n = em8(base, n, 0x4c); n = em8(base, n, 0x09); n = em8(base, n, 0xc8);
    n = em8(base, n, 0x31); n = em8(base, n, 0xd2);
    n = em8(base, n, 0xc3);

    patch_rel32(base, j_oom, n);
    n = em8(base, n, 0xba); n = em32(base, n, isolate.STATUS_OOM);
    em8(base, n, 0xc3)
}

// stub_alloc_react: %rsi = kind, %rdx = target, %r8 = on_ful, %r9 = on_rej -> %rcx = ridx (-1 if OOM)
def emit_stub_alloc_react(base: long, n: long) noalloc -> long {
    n = em8(base, n, 0x49); n = em8(base, n, 0x8b); n = em8(base, n, 0x8c); n = em8(base, n, 0x24); n = em32(base, n, 208);
    n = em8(base, n, 0x48); n = em8(base, n, 0x85); n = em8(base, n, 0xc9);
    n = em8(base, n, 0x78); let j_oom = n; n = em8(base, n, 0);

    // r11 = rcx * 48 + react_base (200(%r12))
    n = em8(base, n, 0x4c); n = em8(base, n, 0x6b); n = em8(base, n, 0xd9); n = em8(base, n, 48);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x03); n = em8(base, n, 0x9c); n = em8(base, n, 0x24); n = em32(base, n, 200);

    // react_free_head = 8(%r11)
    n = em8(base, n, 0x4d); n = em8(base, n, 0x8b); n = em8(base, n, 0x7b); n = em8(base, n, 8);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x89); n = em8(base, n, 0xbc); n = em8(base, n, 0x24); n = em32(base, n, 208);

    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0x33);                   // 0(%r11) = %rsi
    n = em8(base, n, 0x49); n = em8(base, n, 0xc7); n = em8(base, n, 0x43); n = em8(base, n, 8); n = em32(base, n, -1);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0x53); n = em8(base, n, 16); // 16(%r11) = %rdx
    n = em8(base, n, 0x4d); n = em8(base, n, 0x89); n = em8(base, n, 0x43); n = em8(base, n, 24); // 24(%r11) = %r8
    n = em8(base, n, 0x4d); n = em8(base, n, 0x89); n = em8(base, n, 0x4b); n = em8(base, n, 32); // 32(%r11) = %r9
    n = em8(base, n, 0x49); n = em8(base, n, 0xc7); n = em8(base, n, 0x43); n = em8(base, n, 40); n = em32(base, n, 0);
    isolate.wr8(base + j_oom, n - (j_oom + 1));
    em8(base, n, 0xc3)
}

// stub_micro_enq: %rsi = kind, %rdx = state, %rax = val, %rcx = ridx -> %r15 = 0 (OK) or 5 (OOM)
// Preserves %r8, %r9, %rbx, %rdi, %r10, %r12, %r13, %r14.
def emit_stub_micro_enq(base: long, n: long, stub_retain: long) noalloc -> long {
    // if micro_count (240(%r12)) >= MICRO_CAP -> OOM
    n = em8(base, n, 0x49); n = em8(base, n, 0x81); n = em8(base, n, 0xbc); n = em8(base, n, 0x24); n = em32(base, n, 240); n = em32(base, n, isolate.MICRO_CAP);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8d); let j_oom = n; n = em32(base, n, 0);

    // retain %rax (stub_retain clobbers only %r15)
    n = em8(base, n, 0xe8); let c_ret = n; n = em32(base, n, 0); patch_rel32(base, c_ret, stub_retain);

    // r11 = micro_tail (232(%r12)); r15 = (r11 << 5) + micro_base (216(%r12))
    n = em8(base, n, 0x4d); n = em8(base, n, 0x8b); n = em8(base, n, 0x9c); n = em8(base, n, 0x24); n = em32(base, n, 232);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x89); n = em8(base, n, 0xdf);
    n = em8(base, n, 0x49); n = em8(base, n, 0xc1); n = em8(base, n, 0xe7); n = em8(base, n, 5);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x03); n = em8(base, n, 0xbc); n = em8(base, n, 0x24); n = em32(base, n, 216);

    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0x37);                   // 0(%r15) = %rsi
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0x57); n = em8(base, n, 8);  // 8(%r15) = %rdx
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0x47); n = em8(base, n, 16); // 16(%r15) = %rax
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0x4f); n = em8(base, n, 24); // 24(%r15) = %rcx

    // micro_tail = (r11 + 1) & (MICRO_CAP - 1); micro_count++
    n = em8(base, n, 0x49); n = em8(base, n, 0xff); n = em8(base, n, 0xc3);
    n = em8(base, n, 0x41); n = em8(base, n, 0x81); n = em8(base, n, 0xe3); n = em32(base, n, isolate.MICRO_CAP - 1);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x89); n = em8(base, n, 0x9c); n = em8(base, n, 0x24); n = em32(base, n, 232);
    n = em8(base, n, 0x49); n = em8(base, n, 0xff); n = em8(base, n, 0x84); n = em8(base, n, 0x24); n = em32(base, n, 240);

    n = em8(base, n, 0x45); n = em8(base, n, 0x31); n = em8(base, n, 0xff); // xor %r15d, %r15d
    n = em8(base, n, 0xc3);

    patch_rel32(base, j_oom, n);
    n = em8(base, n, 0x41); n = em8(base, n, 0xbf); n = em32(base, n, isolate.STATUS_OOM);
    em8(base, n, 0xc3)
}

// stub_prom_attach: %rax = prom_h, %rcx = ridx -> %rdx = 0 (OK), 8 (TYPE_ERR), 5 (OOM)
def emit_stub_prom_attach(base: long, n: long, stub_micro_enq: long) noalloc -> long {
    // Check tag == 0xfffa
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xc6);
    n = em8(base, n, 0x48); n = em8(base, n, 0xc1); n = em8(base, n, 0xee); n = em8(base, n, 48);
    n = em8(base, n, 0x81); n = em8(base, n, 0xfe); n = em32(base, n, 0xfffa);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let je0 = n; n = em32(base, n, 0);

    // r8 = idx, r9 = gen
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xc0);
    n = em8(base, n, 0x41); n = em8(base, n, 0x81); n = em8(base, n, 0xe0); n = em32(base, n, 0xffffff);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xc1);
    n = em8(base, n, 0x49); n = em8(base, n, 0xc1); n = em8(base, n, 0xe9); n = em8(base, n, 24);
    n = em8(base, n, 0x41); n = em8(base, n, 0x81); n = em8(base, n, 0xe1); n = em32(base, n, 255);

    // r8 = (r8 << 6) + prom_base (176(%r12)); check rc > 0 && gen == r9
    n = em8(base, n, 0x49); n = em8(base, n, 0xc1); n = em8(base, n, 0xe0); n = em8(base, n, 6);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x03); n = em8(base, n, 0x84); n = em8(base, n, 0x24); n = em32(base, n, 176);
    n = em8(base, n, 0x49); n = em8(base, n, 0x83); n = em8(base, n, 0x38); n = em8(base, n, 0);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8e); let je1 = n; n = em32(base, n, 0);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x39); n = em8(base, n, 0x48); n = em8(base, n, 8);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let je2 = n; n = em32(base, n, 0);

    // rdx = state = 16(%r8); if != 0 -> enqueue immediately
    n = em8(base, n, 0x49); n = em8(base, n, 0x8b); n = em8(base, n, 0x50); n = em8(base, n, 16);
    n = em8(base, n, 0x48); n = em8(base, n, 0x85); n = em8(base, n, 0xd2);
    n = em8(base, n, 0x74); let j_pend = n; n = em8(base, n, 0);

    // Already settled: r11 = rcx * 48 + react_base; rsi = 0(%r11); rax = 24(%r8); call stub_micro_enq
    n = em8(base, n, 0x4c); n = em8(base, n, 0x6b); n = em8(base, n, 0xd9); n = em8(base, n, 48);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x03); n = em8(base, n, 0x9c); n = em8(base, n, 0x24); n = em32(base, n, 200);
    n = em8(base, n, 0x49); n = em8(base, n, 0x8b); n = em8(base, n, 0x33);
    n = em8(base, n, 0x49); n = em8(base, n, 0x8b); n = em8(base, n, 0x40); n = em8(base, n, 24);
    n = em8(base, n, 0xe8); let c_enq = n; n = em32(base, n, 0); patch_rel32(base, c_enq, stub_micro_enq);
    n = em8(base, n, 0x4c); n = em8(base, n, 0x89); n = em8(base, n, 0xfa); // mov %r15, %rdx
    n = em8(base, n, 0xc3);

    // Pending: append rcx to react list on %r8
    isolate.wr8(base + j_pend, n - (j_pend + 1));
    n = em8(base, n, 0x4d); n = em8(base, n, 0x8b); n = em8(base, n, 0x48); n = em8(base, n, 40); // r9 = tail
    n = em8(base, n, 0x4d); n = em8(base, n, 0x85); n = em8(base, n, 0xc9);
    n = em8(base, n, 0x79); let j_has_tail = n; n = em8(base, n, 0);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0x48); n = em8(base, n, 32); // head = rcx
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0x48); n = em8(base, n, 40); // tail = rcx
    n = em8(base, n, 0x31); n = em8(base, n, 0xd2);
    n = em8(base, n, 0xc3);

    isolate.wr8(base + j_has_tail, n - (j_has_tail + 1));
    n = em8(base, n, 0x4d); n = em8(base, n, 0x6b); n = em8(base, n, 0xd9); n = em8(base, n, 48); // r11 = r9 * 48
    n = em8(base, n, 0x4d); n = em8(base, n, 0x03); n = em8(base, n, 0x9c); n = em8(base, n, 0x24); n = em32(base, n, 200);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0x4b); n = em8(base, n, 8);  // tail.next = rcx
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0x48); n = em8(base, n, 40); // tail = rcx
    n = em8(base, n, 0x31); n = em8(base, n, 0xd2);
    n = em8(base, n, 0xc3);

    patch_rel32(base, je0, n); patch_rel32(base, je1, n); patch_rel32(base, je2, n);
    n = em8(base, n, 0xba); n = em32(base, n, isolate.STATUS_TYPE_ERR);
    em8(base, n, 0xc3)
}

// stub_prom_settle: %rax = prom_h, %rsi = state (1/2), %rdx = val -> %rdx = 0 (OK) or 5 (OOM)
def emit_stub_prom_settle(base: long, n: long, stub_retain: long, stub_alloc_react: long, stub_micro_enq: long, stub_prom_attach: long) noalloc -> long {
    // Validate prom_h is live TAG_PROMISE; if not -> return OK (noop)
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xc1);
    n = em8(base, n, 0x48); n = em8(base, n, 0xc1); n = em8(base, n, 0xe9); n = em8(base, n, 48);
    n = em8(base, n, 0x81); n = em8(base, n, 0xf9); n = em32(base, n, 0xfffa);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let j_ok0 = n; n = em32(base, n, 0);

    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xc0);
    n = em8(base, n, 0x41); n = em8(base, n, 0x81); n = em8(base, n, 0xe0); n = em32(base, n, 0xffffff);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xc1);
    n = em8(base, n, 0x49); n = em8(base, n, 0xc1); n = em8(base, n, 0xe9); n = em8(base, n, 24);
    n = em8(base, n, 0x41); n = em8(base, n, 0x81); n = em8(base, n, 0xe1); n = em32(base, n, 255);
    n = em8(base, n, 0x49); n = em8(base, n, 0xc1); n = em8(base, n, 0xe0); n = em8(base, n, 6);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x03); n = em8(base, n, 0x84); n = em8(base, n, 0x24); n = em32(base, n, 176);
    n = em8(base, n, 0x49); n = em8(base, n, 0x83); n = em8(base, n, 0x38); n = em8(base, n, 0);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8e); let j_ok1 = n; n = em32(base, n, 0);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x39); n = em8(base, n, 0x48); n = em8(base, n, 8);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let j_ok2 = n; n = em32(base, n, 0);
    // If already settled (16(%r8) != 0) -> idempotent noop
    n = em8(base, n, 0x49); n = em8(base, n, 0x83); n = em8(base, n, 0x78); n = em8(base, n, 16); n = em8(base, n, 0);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let j_ok3 = n; n = em32(base, n, 0);

    // Check Promise assimilation: if %rsi == 1 && (%rdx >> 48) == 0xfffa
    n = em8(base, n, 0x48); n = em8(base, n, 0x83); n = em8(base, n, 0xfe); n = em8(base, n, 1);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let j_do_settle = n; n = em32(base, n, 0);
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xd1);
    n = em8(base, n, 0x48); n = em8(base, n, 0xc1); n = em8(base, n, 0xe9); n = em8(base, n, 48);
    n = em8(base, n, 0x81); n = em8(base, n, 0xf9); n = em32(base, n, 0xfffa);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let j_do_settle2 = n; n = em32(base, n, 0);

    // If self-resolution (%rdx == %rax) -> reject with STATUS_TYPE_ERR
    n = em8(base, n, 0x48); n = em8(base, n, 0x39); n = em8(base, n, 0xc2);
    n = em8(base, n, 0x75); let j_fwd = n; n = em8(base, n, 0);
    n = em8(base, n, 0xbe); n = em32(base, n, 2);
    n = em8(base, n, 0xba); n = em32(base, n, isolate.STATUS_TYPE_ERR);
    n = em8(base, n, 0xe9); let j_do_settle3 = n; n = em32(base, n, 0);

    // Forward: alloc REACT_FORWARD(3, target=%rax, 0, 0) and attach to %rdx
    isolate.wr8(base + j_fwd, n - (j_fwd + 1));
    n = em8(base, n, 0x52); // push %rdx (val_prom)
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xc2); // rdx = prom_h
    n = em8(base, n, 0xbe); n = em32(base, n, isolate.REACT_FORWARD);
    n = em8(base, n, 0x45); n = em8(base, n, 0x31); n = em8(base, n, 0xc0); // xor %r8d, %r8d
    n = em8(base, n, 0x45); n = em8(base, n, 0x31); n = em8(base, n, 0xc9); // xor %r9d, %r9d
    n = em8(base, n, 0xe8); let c_ar = n; n = em32(base, n, 0); patch_rel32(base, c_ar, stub_alloc_react);
    n = em8(base, n, 0x58); // pop %rax (val_prom)
    n = em8(base, n, 0x48); n = em8(base, n, 0x85); n = em8(base, n, 0xc9);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x88); let j_oom1 = n; n = em32(base, n, 0);
    n = em8(base, n, 0xe9); let j_att = n; n = em32(base, n, 0); patch_rel32(base, j_att, stub_prom_attach);

    // Direct settlement
    patch_rel32(base, j_do_settle, n); patch_rel32(base, j_do_settle2, n); patch_rel32(base, j_do_settle3, n);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0x70); n = em8(base, n, 16); // state
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0x50); n = em8(base, n, 24); // val
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xd0);
    n = em8(base, n, 0xe8); let c_ret = n; n = em32(base, n, 0); patch_rel32(base, c_ret, stub_retain);

    // Flush react list: r9 = 32(%r8); 32(%r8) = -1; 40(%r8) = -1
    n = em8(base, n, 0x4d); n = em8(base, n, 0x8b); n = em8(base, n, 0x48); n = em8(base, n, 32);
    n = em8(base, n, 0x49); n = em8(base, n, 0xc7); n = em8(base, n, 0x40); n = em8(base, n, 32); n = em32(base, n, -1);
    n = em8(base, n, 0x49); n = em8(base, n, 0xc7); n = em8(base, n, 0x40); n = em8(base, n, 40); n = em32(base, n, -1);

    let lp = n;
    n = em8(base, n, 0x4d); n = em8(base, n, 0x85); n = em8(base, n, 0xc9);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x88); let j_lp_done = n; n = em32(base, n, 0);

    // r11 = r9 * 48 + react_base; push next (8(%r11)); 8(%r11) = -1
    n = em8(base, n, 0x4d); n = em8(base, n, 0x6b); n = em8(base, n, 0xd9); n = em8(base, n, 48);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x03); n = em8(base, n, 0x9c); n = em8(base, n, 0x24); n = em32(base, n, 200);
    n = em8(base, n, 0x41); n = em8(base, n, 0xff); n = em8(base, n, 0x73); n = em8(base, n, 8);  // push 8(%r11)
    n = em8(base, n, 0x49); n = em8(base, n, 0xc7); n = em8(base, n, 0x43); n = em8(base, n, 8); n = em32(base, n, -1);

    // stub_micro_enq(rsi=kind=0(%r11), rdx=state=16(%r8), rax=val=24(%r8), rcx=r9)
    n = em8(base, n, 0x49); n = em8(base, n, 0x8b); n = em8(base, n, 0x33);
    n = em8(base, n, 0x49); n = em8(base, n, 0x8b); n = em8(base, n, 0x50); n = em8(base, n, 16);
    n = em8(base, n, 0x49); n = em8(base, n, 0x8b); n = em8(base, n, 0x40); n = em8(base, n, 24);
    n = em8(base, n, 0x4c); n = em8(base, n, 0x89); n = em8(base, n, 0xc9);
    n = em8(base, n, 0xe8); let c_enq = n; n = em32(base, n, 0); patch_rel32(base, c_enq, stub_micro_enq);
    n = em8(base, n, 0x41); n = em8(base, n, 0x59); // pop %r9
    n = em8(base, n, 0x4d); n = em8(base, n, 0x85); n = em8(base, n, 0xff);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let j_oom2 = n; n = em32(base, n, 0);
    n = em8(base, n, 0xe9); let j_back = n; n = em32(base, n, 0); patch_rel32(base, j_back, lp);

    patch_rel32(base, j_lp_done, n);
    patch_rel32(base, j_ok0, n); patch_rel32(base, j_ok1, n); patch_rel32(base, j_ok2, n); patch_rel32(base, j_ok3, n);
    n = em8(base, n, 0x31); n = em8(base, n, 0xd2);
    n = em8(base, n, 0xc3);

    patch_rel32(base, j_oom1, n); patch_rel32(base, j_oom2, n);
    n = em8(base, n, 0xba); n = em32(base, n, isolate.STATUS_OOM);
    em8(base, n, 0xc3)
}

// Native resolver/rejector function bodies for fn_slab[254] / fn_slab[255]
def emit_stub_prom_resolver_fn(base: long, n: long, state: long, stub_settle: long) noalloc -> long {
    n = em8(base, n, 0x4c); n = em8(base, n, 0x89); n = em8(base, n, 0xf0); // mov %r14, %rax (prom_h)
    n = em8(base, n, 0x48); n = em8(base, n, 0x8b); n = em8(base, n, 0x57); n = em8(base, n, 8); // mov 8(%rdi), %rdx (arg0)
    n = em8(base, n, 0xbe); n = em32(base, n, state);
    n = em8(base, n, 0xe8); let c_st = n; n = em32(base, n, 0); patch_rel32(base, c_st, stub_settle);
    n = em8(base, n, 0x48); n = em8(base, n, 0xc7); n = em8(base, n, 0x07); n = em32(base, n, 0); // 0(%rdi) = 0
    n = em8(base, n, 0x48); n = em8(base, n, 0x85); n = em8(base, n, 0xd2);
    n = em8(base, n, 0x75); n = em8(base, n, 0x03);
    n = em8(base, n, 0x31); n = em8(base, n, 0xc0); n = em8(base, n, 0xc3);
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xd0);
    n = em8(base, n, 0x48); n = em8(base, n, 0xc1); n = em8(base, n, 0xe0); n = em8(base, n, 32);
    em8(base, n, 0xc3)
}

// stub_prom_then: %rax = prom_h, %r8 = on_ful, %r9 = on_rej -> %rax = next_p, %rdx = 0/8/5
def emit_stub_prom_then(base: long, n: long, stub_prom_alloc: long, stub_alloc_react: long, stub_prom_attach: long) noalloc -> long {
    // Quick check prom_h is TAG_PROMISE & alive
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xc1);
    n = em8(base, n, 0x48); n = em8(base, n, 0xc1); n = em8(base, n, 0xe9); n = em8(base, n, 48);
    n = em8(base, n, 0x81); n = em8(base, n, 0xf9); n = em32(base, n, 0xfffa);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let je0 = n; n = em32(base, n, 0);

    // Save prom_h, on_ful, on_rej
    n = em8(base, n, 0x50); // push %rax (prom_h)
    n = em8(base, n, 0x41); n = em8(base, n, 0x50); // push %r8 (on_ful)
    n = em8(base, n, 0x41); n = em8(base, n, 0x51); // push %r9 (on_rej)

    // Allocate next_p = alloc_prom(0, 0)
    n = em8(base, n, 0x31); n = em8(base, n, 0xf6);
    n = em8(base, n, 0x31); n = em8(base, n, 0xd2);
    n = em8(base, n, 0xe8); let c_pa = n; n = em32(base, n, 0); patch_rel32(base, c_pa, stub_prom_alloc);
    n = em8(base, n, 0x48); n = em8(base, n, 0x85); n = em8(base, n, 0xd2);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let j_oom1 = n; n = em32(base, n, 0);

    // Pop on_rej -> r9, on_ful -> r8; push next_p (%rax); alloc_react(REACT_THEN=1, target=next_p, r8, r9)
    n = em8(base, n, 0x41); n = em8(base, n, 0x59); // pop %r9
    n = em8(base, n, 0x41); n = em8(base, n, 0x58); // pop %r8
    n = em8(base, n, 0x50);                         // push %rax (next_p)
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xc2); // rdx = next_p
    n = em8(base, n, 0xbe); n = em32(base, n, isolate.REACT_THEN);
    n = em8(base, n, 0xe8); let c_ar = n; n = em32(base, n, 0); patch_rel32(base, c_ar, stub_alloc_react);
    n = em8(base, n, 0x48); n = em8(base, n, 0x85); n = em8(base, n, 0xc9);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x88); let j_oom2 = n; n = em32(base, n, 0);

    // Pop next_p -> %rbx, pop prom_h -> %rax; attach(prom_h, ridx)
    n = em8(base, n, 0x5b); // pop %rbx (next_p)
    n = em8(base, n, 0x58); // pop %rax (prom_h)
    n = em8(base, n, 0xe8); let c_at = n; n = em32(base, n, 0); patch_rel32(base, c_at, stub_prom_attach);
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xd8); // mov %rbx, %rax
    n = em8(base, n, 0xc3);

    patch_rel32(base, j_oom1, n);
    n = em8(base, n, 0x48); n = em8(base, n, 0x83); n = em8(base, n, 0xc4); n = em8(base, n, 24);
    n = em8(base, n, 0xba); n = em32(base, n, isolate.STATUS_OOM);
    n = em8(base, n, 0xc3);

    patch_rel32(base, j_oom2, n);
    n = em8(base, n, 0x48); n = em8(base, n, 0x83); n = em8(base, n, 0xc4); n = em8(base, n, 16);
    n = em8(base, n, 0xba); n = em32(base, n, isolate.STATUS_OOM);
    n = em8(base, n, 0xc3);

    patch_rel32(base, je0, n);
    n = em8(base, n, 0xba); n = em32(base, n, isolate.STATUS_TYPE_ERR);
    em8(base, n, 0xc3)
}

// stub_await: %rax = awaited_val, %rsi = resume_pc, %rcx = resume_dst -> %rdx = 0 (OK) or 5 (OOM)
def emit_stub_await(base: long, n: long, stub_prom_alloc: long, stub_alloc_react: long, stub_prom_attach: long) noalloc -> long {
    n = em8(base, n, 0x56); // push %rsi (resume_pc)
    n = em8(base, n, 0x51); // push %rcx (resume_dst)

    // Check if %rax is a live TAG_PROMISE; if not, wrap in alloc_prom(FULFILLED, %rax)
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xc1);
    n = em8(base, n, 0x48); n = em8(base, n, 0xc1); n = em8(base, n, 0xe9); n = em8(base, n, 48);
    n = em8(base, n, 0x81); n = em8(base, n, 0xf9); n = em32(base, n, 0xfffa);
    n = em8(base, n, 0x75); let j_wrap1 = n; n = em8(base, n, 0);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xc0);
    n = em8(base, n, 0x41); n = em8(base, n, 0x81); n = em8(base, n, 0xe0); n = em32(base, n, 0xffffff);
    n = em8(base, n, 0x49); n = em8(base, n, 0xc1); n = em8(base, n, 0xe0); n = em8(base, n, 6);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x03); n = em8(base, n, 0x84); n = em8(base, n, 0x24); n = em32(base, n, 176);
    n = em8(base, n, 0x49); n = em8(base, n, 0x83); n = em8(base, n, 0x38); n = em8(base, n, 0);
    n = em8(base, n, 0x7f); let j_is_prom = n; n = em8(base, n, 0);

    isolate.wr8(base + j_wrap1, n - (j_wrap1 + 1));
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xc2); // rdx = val
    n = em8(base, n, 0xbe); n = em32(base, n, 1); // FULFILLED
    n = em8(base, n, 0xe8); let c_wrap = n; n = em32(base, n, 0); patch_rel32(base, c_wrap, stub_prom_alloc);
    n = em8(base, n, 0x48); n = em8(base, n, 0x85); n = em8(base, n, 0xd2);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); let j_oom1 = n; n = em32(base, n, 0);

    isolate.wr8(base + j_is_prom, n - (j_is_prom + 1));
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xc3); // mov %rax, %rbx (p_h)

    // Allocate AsyncFrame: r8 = async_free_head (256(%r12))
    n = em8(base, n, 0x4d); n = em8(base, n, 0x8b); n = em8(base, n, 0x84); n = em8(base, n, 0x24); n = em32(base, n, 256);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x85); n = em8(base, n, 0xc0);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x88); let j_oom2 = n; n = em32(base, n, 0);

    // r9 = r8 * 576 + async_base (248(%r12))
    n = em8(base, n, 0x4d); n = em8(base, n, 0x69); n = em8(base, n, 0xc8); n = em32(base, n, 576);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x03); n = em8(base, n, 0x8c); n = em8(base, n, 0x24); n = em32(base, n, 248);

    // async_free_head = 8(%r9)
    n = em8(base, n, 0x49); n = em8(base, n, 0x8b); n = em8(base, n, 0x41); n = em8(base, n, 8);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0x84); n = em8(base, n, 0x24); n = em32(base, n, 256);

    // 0(%r9) = 1; 8(%r9) = 504(%rdi) (r[63]); 16(%r9) = %r14 (cur_env)
    n = em8(base, n, 0x49); n = em8(base, n, 0xc7); n = em8(base, n, 0x01); n = em32(base, n, 1);
    n = em8(base, n, 0x48); n = em8(base, n, 0x8b); n = em8(base, n, 0x87); n = em32(base, n, 504);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0x41); n = em8(base, n, 8);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x89); n = em8(base, n, 0x71); n = em8(base, n, 16);

    // Copy 64 registers from (%rdi) to 64(%r9)
    n = em8(base, n, 0x45); n = em8(base, n, 0x31); n = em8(base, n, 0xdb); // xor %r11d, %r11d
    let lp = n;
    n = em8(base, n, 0x4a); n = em8(base, n, 0x8b); n = em8(base, n, 0x04); n = em8(base, n, 0xdf); // mov (%rdi,%r11,8), %rax
    n = em8(base, n, 0x4b); n = em8(base, n, 0x89); n = em8(base, n, 0x44); n = em8(base, n, 0xd9); n = em8(base, n, 64); // mov %rax, 64(%r9,%r11,8)
    n = em8(base, n, 0x49); n = em8(base, n, 0xff); n = em8(base, n, 0xc3);
    n = em8(base, n, 0x49); n = em8(base, n, 0x83); n = em8(base, n, 0xfb); n = em8(base, n, 64);
    n = em8(base, n, 0x7c); n = em8(base, n, (lp - (n + 1)) & 255);

    // async_live++ (264(%r12))
    n = em8(base, n, 0x49); n = em8(base, n, 0xff); n = em8(base, n, 0x84); n = em8(base, n, 0x24); n = em32(base, n, 264);

    // alloc_react(REACT_ASYNC_RESUME=2, target=af_idx(%r8), on_ful=resume_dst, on_rej=resume_pc)
    n = em8(base, n, 0x4c); n = em8(base, n, 0x89); n = em8(base, n, 0xc2); // mov %r8, %rdx (af_idx)
    n = em8(base, n, 0x41); n = em8(base, n, 0x58); // pop %r8 (resume_dst)
    n = em8(base, n, 0x41); n = em8(base, n, 0x59); // pop %r9 (resume_pc)
    n = em8(base, n, 0xbe); n = em32(base, n, isolate.REACT_ASYNC_RESUME);
    n = em8(base, n, 0xe8); let c_ar = n; n = em32(base, n, 0); patch_rel32(base, c_ar, stub_alloc_react);
    n = em8(base, n, 0x48); n = em8(base, n, 0x85); n = em8(base, n, 0xc9);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x88); let j_oom3 = n; n = em32(base, n, 0);

    // attach(p_h=%rbx, ridx=%rcx)
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xd8); // mov %rbx, %rax
    n = em8(base, n, 0xe9); let j_att = n; n = em32(base, n, 0); patch_rel32(base, j_att, stub_prom_attach);

    patch_rel32(base, j_oom1, n); patch_rel32(base, j_oom2, n);
    n = em8(base, n, 0x48); n = em8(base, n, 0x83); n = em8(base, n, 0xc4); n = em8(base, n, 16);
    patch_rel32(base, j_oom3, n);
    n = em8(base, n, 0xba); n = em32(base, n, isolate.STATUS_OOM);
    em8(base, n, 0xc3)
}

// --- Native x86-64 JIT: loop regions + full-function OP_CALL/OP_RET + multi-frame bailout ---
const NJ_MAX_DEPTH = 120;
const NJ_MAX_FNS = 512;

let NJ_PC_OFF: [long; 8192] = [0; 8192];
let NJ_FIX_AT: [long; 4096] = [0; 4096];
let NJ_FIX_PC: [long; 4096] = [0; 4096];
let NJ_FIX_N = 0;
let NJ_ARGS: [long; 6] = [0; 6];
let NJ_STATE: [long; 8] = [0; 8];
let NJ_FSBUF: [long; 1] = [0; 1];
let NJ_ENV_SLOTS: [long; 7680] = [0; 7680]; // NJ_MAX_DEPTH * 64
let NJ_FRAMES: [long; 960] = [0; 960];      // NJ_MAX_DEPTH * 8
let NJ_MAT_ENVS: [long; 128] = [0; 128];

let NJ_FN_VALID: [bool; 512] = [false; 512];
let NJ_FN_PRO_END: [long; 512] = [0; 512];
let NJ_FN_NPARAMS: [long; 512] = [0; 512];
let NJ_FN_PSLOTS: [long; 4096] = [0; 4096]; // 512 * 8
let NJ_FN_TDZ_MASK: [long; 512] = [0; 512];
let NJ_FN_MAX_SLOT: [long; 512] = [0; 512];

let NJ_COMPILED = false;
let NJ_START_PC = -1;
let NJ_START_SKIP = 1;
let NJ_ENTRY_OFF = 0;
let NJ_COMMON_EXIT_OFF = 0;

def nj_movabs_rax(base: long, n: long, v: long) noalloc -> long {
    n = em8(base, n, 0x48); n = em8(base, n, 0xb8); em64(base, n, v)
}

def nj_emit_common_exit(base: long, n: long) noalloc -> long {
    // [r15+40] = r14 (fuel_rem); [r15+24] = [r15+8] (bail_depth); rsp = [r15+48]; pop callee-saved; ret
    n = em8(base, n, 0x4d); n = em8(base, n, 0x89); n = em8(base, n, 0x77); n = em8(base, n, 40);
    n = em8(base, n, 0x49); n = em8(base, n, 0x8b); n = em8(base, n, 0x4f); n = em8(base, n, 8);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0x4f); n = em8(base, n, 24);
    n = em8(base, n, 0x49); n = em8(base, n, 0x8b); n = em8(base, n, 0x67); n = em8(base, n, 48);
    n = em8(base, n, 0x41); n = em8(base, n, 0x5f); // pop r15
    n = em8(base, n, 0x41); n = em8(base, n, 0x5e); // pop r14
    n = em8(base, n, 0x41); n = em8(base, n, 0x5d); // pop r13
    n = em8(base, n, 0x41); n = em8(base, n, 0x5c); // pop r12
    n = em8(base, n, 0x5b);                         // pop rbx
    em8(base, n, 0xc3)                              // ret
}

def nj_exit(base: long, n: long, status: long, pc: long) noalloc -> long {
    let code = (status << 32) | (pc & 0xffffffff);
    n = em8(base, n, 0x48); n = em8(base, n, 0xb8); n = em64(base, n, code);
    let at = n + 1;
    n = em8(base, n, 0xe9); n = em32(base, n, 0);
    patch_rel32(base, at, NJ_COMMON_EXIT_OFF);
    n
}

def nj_bail(base: long, n: long, pc: long) noalloc -> long {
    nj_exit(base, n, isolate.STATUS_BAILOUT, pc)
}

def nj_skip_exit(base: long, n: long, cc2: long, status: long, pc: long) noalloc -> long {
    let j = n;
    n = em8(base, n, 0x0f); n = em8(base, n, cc2); n = em32(base, n, 0);
    let after = nj_exit(base, n, status, pc);
    patch_rel32(base, j + 2, after);
    after
}

def nj_ld_reg(base: long, n: long, r: long) noalloc -> long {
    let m = n;
    m = em8(base, m, 0x49); m = em8(base, m, 0x8b); m = em8(base, m, 0x84);
    m = em8(base, m, 0x24); em32(base, m, r * 8)
}

def nj_ld_reg_rcx(base: long, n: long, r: long) noalloc -> long {
    let m = n;
    m = em8(base, m, 0x49); m = em8(base, m, 0x8b); m = em8(base, m, 0x8c);
    m = em8(base, m, 0x24); em32(base, m, r * 8)
}

def nj_st_reg(base: long, n: long, r: long) noalloc -> long {
    let m = n;
    m = em8(base, m, 0x49); m = em8(base, m, 0x89); m = em8(base, m, 0x84);
    m = em8(base, m, 0x24); em32(base, m, r * 8)
}

def nj_ld_env_rax(base: long, n: long, slot: long) noalloc -> long {
    let m = n;
    m = em8(base, m, 0x49); m = em8(base, m, 0x8b); m = em8(base, m, 0x85);
    em32(base, m, slot * 8)
}

def nj_st_env_rax(base: long, n: long, slot: long) noalloc -> long {
    let m = n;
    m = em8(base, m, 0x49); m = em8(base, m, 0x89); m = em8(base, m, 0x85);
    em32(base, m, slot * 8)
}

def nj_guard_raw_rax(base: long, n: long, pc: long) noalloc -> long {
    n = em8(base, n, 0x4c); n = em8(base, n, 0x39); n = em8(base, n, 0xd0);
    nj_skip_exit(base, n, 0x86, isolate.STATUS_BAILOUT, pc)
}

def nj_guard_raw_rcx(base: long, n: long, pc: long) noalloc -> long {
    n = em8(base, n, 0x4c); n = em8(base, n, 0x39); n = em8(base, n, 0xd1);
    nj_skip_exit(base, n, 0x86, isolate.STATUS_BAILOUT, pc)
}

def nj_movabs_rcx(base: long, n: long, v: long) noalloc -> long {
    n = em8(base, n, 0x48); n = em8(base, n, 0xb9); em64(base, n, v)
}

def nj_movq_rax_xmm(base: long, n: long, xmm: long) noalloc -> long {
    n = em8(base, n, 0x66); n = em8(base, n, 0x48); n = em8(base, n, 0x0f);
    n = em8(base, n, 0x6e); n = em8(base, n, 0xc0 | (xmm * 8));
    n
}

def nj_cvtsi2sd_rax_xmm(base: long, n: long, xmm: long) noalloc -> long {
    n = em8(base, n, 0xf2); n = em8(base, n, 0x48); n = em8(base, n, 0x0f);
    n = em8(base, n, 0x2a); n = em8(base, n, 0xc0 | (xmm * 8));
    n
}

def nj_load_number_xmm(base: long, n: long, src: long, xmm: long, pc: long) noalloc -> long {
    n = nj_ld_reg(base, n, src);
    n = em8(base, n, 0x4c); n = em8(base, n, 0x39); n = em8(base, n, 0xd0);
    let j_not_raw = n + 2;
    n = em8(base, n, 0x0f); n = em8(base, n, 0x87); n = em32(base, n, 0);
    n = nj_cvtsi2sd_rax_xmm(base, n, xmm);
    let j_done_raw = n + 1;
    n = em8(base, n, 0xe9); n = em32(base, n, 0);

    patch_rel32(base, j_not_raw, n);
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xc1);
    n = em8(base, n, 0x48); n = em8(base, n, 0xc1); n = em8(base, n, 0xe9); n = em8(base, n, 48);
    n = em8(base, n, 0x48); n = em8(base, n, 0x81); n = em8(base, n, 0xf9); n = em32(base, n, 0x7ff9);
    let j_not_int = n + 2;
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); n = em32(base, n, 0);
    n = em8(base, n, 0x48); n = em8(base, n, 0x63); n = em8(base, n, 0xc0);
    n = nj_cvtsi2sd_rax_xmm(base, n, xmm);
    let j_done_int = n + 1;
    n = em8(base, n, 0xe9); n = em32(base, n, 0);

    patch_rel32(base, j_not_int, n);
    n = em8(base, n, 0x48); n = em8(base, n, 0x81); n = em8(base, n, 0xf9); n = em32(base, n, 0xffff);
    let j_not_nan = n + 2;
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); n = em32(base, n, 0);
    n = nj_movabs_rax(base, n, value.QNAN_BASE);
    n = nj_movq_rax_xmm(base, n, xmm);
    let j_done_nan = n + 1;
    n = em8(base, n, 0xe9); n = em32(base, n, 0);

    patch_rel32(base, j_not_nan, n);
    n = em8(base, n, 0x48); n = em8(base, n, 0x81); n = em8(base, n, 0xf9); n = em32(base, n, 0x7ff8);
    let j_raw1 = n + 2;
    n = em8(base, n, 0x0f); n = em8(base, n, 0x82); n = em32(base, n, 0);
    n = em8(base, n, 0x48); n = em8(base, n, 0x81); n = em8(base, n, 0xf9); n = em32(base, n, 0x8000);
    let j_bail = n + 2;
    n = em8(base, n, 0x0f); n = em8(base, n, 0x82); n = em32(base, n, 0);
    n = em8(base, n, 0x48); n = em8(base, n, 0x81); n = em8(base, n, 0xf9); n = em32(base, n, 0xfff8);
    let j_raw2 = n + 2;
    n = em8(base, n, 0x0f); n = em8(base, n, 0x82); n = em32(base, n, 0);

    let bail_pos = n;
    n = nj_bail(base, n, pc);
    let raw_pos = n;
    n = em8(base, n, 0x66); n = em8(base, n, 0x48); n = em8(base, n, 0x0f);
    n = em8(base, n, 0x6e); n = em8(base, n, 0xc0 | (xmm * 8));
    let done_pos = n;
    patch_rel32(base, j_done_raw, done_pos);
    patch_rel32(base, j_done_int, done_pos);
    patch_rel32(base, j_done_nan, done_pos);
    patch_rel32(base, j_raw1, raw_pos);
    patch_rel32(base, j_raw2, raw_pos);
    patch_rel32(base, j_bail, bail_pos);
    n
}

def nj_number_from_xmm0(base: long, n: long) noalloc -> long {
    n = em8(base, n, 0x66); n = em8(base, n, 0x0f); n = em8(base, n, 0x2e); n = em8(base, n, 0xc0);
    let j_nan = n + 2;
    n = em8(base, n, 0x0f); n = em8(base, n, 0x8a); n = em32(base, n, 0);
    n = em8(base, n, 0x66); n = em8(base, n, 0x48); n = em8(base, n, 0x0f); n = em8(base, n, 0x7e); n = em8(base, n, 0xc2);
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xd1);
    n = em8(base, n, 0x48); n = em8(base, n, 0xc1); n = em8(base, n, 0xe9); n = em8(base, n, 52);
    n = em8(base, n, 0x81); n = em8(base, n, 0xe1); n = em32(base, n, 0x7ff);
    n = em8(base, n, 0x81); n = em8(base, n, 0xf9); n = em32(base, n, 0x7ff);
    let j_inf = n + 2;
    n = em8(base, n, 0x0f); n = em8(base, n, 0x84); n = em32(base, n, 0);
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xd1);
    n = em8(base, n, 0x48); n = em8(base, n, 0xd1); n = em8(base, n, 0xe1);
    n = em8(base, n, 0x48); n = em8(base, n, 0x85); n = em8(base, n, 0xc9);
    let j_zero = n + 2;
    n = em8(base, n, 0x0f); n = em8(base, n, 0x84); n = em32(base, n, 0);
    n = em8(base, n, 0x48); n = em8(base, n, 0x85); n = em8(base, n, 0xd2);
    let j_neg = n + 2;
    n = em8(base, n, 0x0f); n = em8(base, n, 0x88); n = em32(base, n, 0);

    n = nj_movabs_rax(base, n, math.fbits(9007199254740991.0));
    n = nj_movq_rax_xmm(base, n, 1);
    n = em8(base, n, 0x66); n = em8(base, n, 0x0f); n = em8(base, n, 0x2e); n = em8(base, n, 0xc1);
    let j_too_big = n + 2;
    n = em8(base, n, 0x0f); n = em8(base, n, 0x87); n = em32(base, n, 0);
    n = em8(base, n, 0xf2); n = em8(base, n, 0x48); n = em8(base, n, 0x0f); n = em8(base, n, 0x2c); n = em8(base, n, 0xc0);
    n = em8(base, n, 0xf2); n = em8(base, n, 0x48); n = em8(base, n, 0x0f); n = em8(base, n, 0x2a); n = em8(base, n, 0xc8);
    n = em8(base, n, 0x66); n = em8(base, n, 0x0f); n = em8(base, n, 0x2e); n = em8(base, n, 0xc8);
    let j_not_int = n + 2;
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); n = em32(base, n, 0);
    let j_done_int = n + 1;
    n = em8(base, n, 0xe9); n = em32(base, n, 0);

    let neg_pos = n;
    patch_rel32(base, j_neg, neg_pos);
    n = nj_movabs_rax(base, n, math.fbits(0.0 - 2147483648.0));
    n = nj_movq_rax_xmm(base, n, 1);
    n = em8(base, n, 0x66); n = em8(base, n, 0x0f); n = em8(base, n, 0x2e); n = em8(base, n, 0xc1);
    let j_below_min = n + 2;
    n = em8(base, n, 0x0f); n = em8(base, n, 0x82); n = em32(base, n, 0);
    n = em8(base, n, 0xf2); n = em8(base, n, 0x48); n = em8(base, n, 0x0f); n = em8(base, n, 0x2c); n = em8(base, n, 0xc0);
    n = em8(base, n, 0xf2); n = em8(base, n, 0x48); n = em8(base, n, 0x0f); n = em8(base, n, 0x2a); n = em8(base, n, 0xc8);
    n = em8(base, n, 0x66); n = em8(base, n, 0x0f); n = em8(base, n, 0x2e); n = em8(base, n, 0xc8);
    let j_neg_frac = n + 2;
    n = em8(base, n, 0x0f); n = em8(base, n, 0x85); n = em32(base, n, 0);
    n = em8(base, n, 0x89); n = em8(base, n, 0xc0);
    n = nj_movabs_rcx(base, n, value.TAG_INT);
    n = em8(base, n, 0x48); n = em8(base, n, 0x09); n = em8(base, n, 0xc8);
    let j_done_neg = n + 1;
    n = em8(base, n, 0xe9); n = em32(base, n, 0);

    let zero_pos = n;
    patch_rel32(base, j_zero, zero_pos);
    n = em8(base, n, 0x48); n = em8(base, n, 0x85); n = em8(base, n, 0xd2);
    let j_negzero = n + 2;
    n = em8(base, n, 0x0f); n = em8(base, n, 0x88); n = em32(base, n, 0);
    n = em8(base, n, 0x31); n = em8(base, n, 0xc0);
    let j_done_zero = n + 1;
    n = em8(base, n, 0xe9); n = em32(base, n, 0);

    let nan_pos = n;
    patch_rel32(base, j_nan, nan_pos);
    n = nj_movabs_rax(base, n, value.TAG_NAN);
    let j_done_nan = n + 1;
    n = em8(base, n, 0xe9); n = em32(base, n, 0);

    let raw_pos = n;
    patch_rel32(base, j_inf, raw_pos);
    patch_rel32(base, j_too_big, raw_pos);
    patch_rel32(base, j_not_int, raw_pos);
    patch_rel32(base, j_below_min, raw_pos);
    patch_rel32(base, j_neg_frac, raw_pos);
    patch_rel32(base, j_negzero, raw_pos);
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xd0);
    let done_pos = n;
    patch_rel32(base, j_done_int, done_pos);
    patch_rel32(base, j_done_neg, done_pos);
    patch_rel32(base, j_done_zero, done_pos);
    patch_rel32(base, j_done_nan, done_pos);
    n
}

def nj_check_safe_rax(base: long, n: long, pc: long) noalloc -> long {
    n = em8(base, n, 0x48); n = em8(base, n, 0xb9); n = em64(base, n, value.TAG_TDZ);
    n = em8(base, n, 0x48); n = em8(base, n, 0x39); n = em8(base, n, 0xc8);
    n = nj_skip_exit(base, n, 0x85, isolate.STATUS_BAILOUT, pc);
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xc1);
    n = em8(base, n, 0x48); n = em8(base, n, 0xc1); n = em8(base, n, 0xe9); n = em8(base, n, 48);
    n = em8(base, n, 0x48); n = em8(base, n, 0x81); n = em8(base, n, 0xf9);
    n = em32(base, n, 0xfff8);
    let j1 = n + 2;
    n = em8(base, n, 0x0f); n = em8(base, n, 0x82); n = em32(base, n, 0);
    n = em8(base, n, 0x48); n = em8(base, n, 0x81); n = em8(base, n, 0xf9);
    n = em32(base, n, 0xfffd);
    n = nj_skip_exit(base, n, 0x87, isolate.STATUS_BAILOUT, pc);
    patch_rel32(base, j1, n);
    n = em8(base, n, 0x48); n = em8(base, n, 0x81); n = em8(base, n, 0xf9);
    n = em32(base, n, 0x7ffd);
    let j2 = n + 2;
    n = em8(base, n, 0x0f); n = em8(base, n, 0x82); n = em32(base, n, 0);
    n = em8(base, n, 0x48); n = em8(base, n, 0x81); n = em8(base, n, 0xf9);
    n = em32(base, n, 0x7fff);
    n = nj_skip_exit(base, n, 0x87, isolate.STATUS_BAILOUT, pc);
    patch_rel32(base, j2, n);
    n
}

def nj_truthify(base: long, n: long, pc: long) noalloc -> long {
    n = em8(base, n, 0x4c); n = em8(base, n, 0x39); n = em8(base, n, 0xd0);
    let j_raw = n + 2;
    n = em8(base, n, 0x0f); n = em8(base, n, 0x86); n = em32(base, n, 0);
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xc1);
    n = em8(base, n, 0x48); n = em8(base, n, 0xc1); n = em8(base, n, 0xe9); n = em8(base, n, 48);
    n = em8(base, n, 0x48); n = em8(base, n, 0x81); n = em8(base, n, 0xf9);
    n = em32(base, n, 0x7ffa);
    let j_bool = n + 2;
    n = em8(base, n, 0x0f); n = em8(base, n, 0x84); n = em32(base, n, 0);
    n = nj_bail(base, n, pc);
    patch_rel32(base, j_bool, n);
    n = em8(base, n, 0xa8); n = em8(base, n, 0x01);
    let j_done = n + 1;
    n = em8(base, n, 0xe9); n = em32(base, n, 0);
    patch_rel32(base, j_raw, n);
    n = em8(base, n, 0x48); n = em8(base, n, 0x85); n = em8(base, n, 0xc0);
    n = em8(base, n, 0x0f); n = em8(base, n, 0x95); n = em8(base, n, 0xc0);
    patch_rel32(base, j_done, n);
    n
}

def nj_index_from_rax(base: long, n: long, pc: long) noalloc -> long {
    n = em8(base, n, 0x4c); n = em8(base, n, 0x39); n = em8(base, n, 0xd0);
    let j_raw = n + 2;
    n = em8(base, n, 0x0f); n = em8(base, n, 0x86); n = em32(base, n, 0);
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xc1);
    n = em8(base, n, 0x48); n = em8(base, n, 0xc1); n = em8(base, n, 0xe9); n = em8(base, n, 48);
    n = em8(base, n, 0x48); n = em8(base, n, 0x81); n = em8(base, n, 0xf9); n = em32(base, n, 0x7ff9);
    let j_int = n + 2;
    n = em8(base, n, 0x0f); n = em8(base, n, 0x84); n = em32(base, n, 0);
    n = nj_bail(base, n, pc);
    patch_rel32(base, j_int, n);
    n = em8(base, n, 0x85); n = em8(base, n, 0xc0);
    let j_nonneg = n + 2;
    n = em8(base, n, 0x0f); n = em8(base, n, 0x89); n = em32(base, n, 0);
    n = nj_bail(base, n, pc);
    patch_rel32(base, j_nonneg, n);
    n = em8(base, n, 0x25); n = em32(base, n, 0x7fffffff);
    let j_end = n + 1;
    n = em8(base, n, 0xe9); n = em32(base, n, 0);
    patch_rel32(base, j_raw, n);
    patch_rel32(base, j_end, n);
    n
}

def nj_obj_ic_guard(iso: isolate.Isolate, base: long, n: long, rr: long, pc: long, is_set: bool) noalloc -> long {
    n = nj_ld_reg(base, n, rr);
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xc1);
    n = em8(base, n, 0x48); n = em8(base, n, 0xc1); n = em8(base, n, 0xe9); n = em8(base, n, 48);
    n = em8(base, n, 0x48); n = em8(base, n, 0x81); n = em8(base, n, 0xf9); n = em32(base, n, 0x7ffd);
    n = nj_skip_exit(base, n, 0x84, isolate.STATUS_BAILOUT, pc);
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xc1);
    n = em8(base, n, 0x81); n = em8(base, n, 0xe1); n = em32(base, n, 0xffffff);
    n = em8(base, n, 0x48); n = em8(base, n, 0x81); n = em8(base, n, 0xf9); n = em32(base, n, 0x10000);
    n = nj_skip_exit(base, n, 0x82, isolate.STATUS_BAILOUT, pc);
    n = em8(base, n, 0x81); n = em8(base, n, 0xe1); n = em32(base, n, 0xffff);
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xc2);
    n = em8(base, n, 0x48); n = em8(base, n, 0xc1); n = em8(base, n, 0xea); n = em8(base, n, 24);
    n = em8(base, n, 0x81); n = em8(base, n, 0xe2); n = em32(base, n, 0xff);
    n = em8(base, n, 0x4c); n = em8(base, n, 0x6b); n = em8(base, n, 0xc1); n = em8(base, n, 96);
    n = em8(base, n, 0x49); n = em8(base, n, 0xb9); n = em64(base, n, iso.obj_base);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x01); n = em8(base, n, 0xc8);
    n = em8(base, n, 0x49); n = em8(base, n, 0x83); n = em8(base, n, 0x38); n = em8(base, n, 0);
    n = nj_skip_exit(base, n, 0x8f, isolate.STATUS_BAILOUT, pc);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x8b); n = em8(base, n, 0x48); n = em8(base, n, 8);
    n = em8(base, n, 0x49); n = em8(base, n, 0x81); n = em8(base, n, 0xe1); n = em32(base, n, 0xff);
    n = em8(base, n, 0x49); n = em8(base, n, 0x39); n = em8(base, n, 0xd1);
    n = nj_skip_exit(base, n, 0x84, isolate.STATUS_BAILOUT, pc);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xcb);
    n = em8(base, n, 0x49); n = em8(base, n, 0xc1); n = em8(base, n, 0xe3); n = em8(base, n, 5);
    n = em8(base, n, 0x49); n = em8(base, n, 0xb9); n = em64(base, n, iso.obj_meta_base);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x01); n = em8(base, n, 0xcb);
    n = em8(base, n, 0x49); n = em8(base, n, 0x83); n = em8(base, n, 0x7b); n = em8(base, n, 8); n = em8(base, n, 10);
    n = nj_skip_exit(base, n, 0x85, isolate.STATUS_BAILOUT, pc);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x8b); n = em8(base, n, 0x58); n = em8(base, n, 24);
    n = em8(base, n, 0x41); n = em8(base, n, 0xf7); n = em8(base, n, 0xc3);
    n = em32(base, n, is_set ? 12 : 4);
    n = nj_skip_exit(base, n, 0x84, isolate.STATUS_BAILOUT, pc);
    n = em8(base, n, 0x49); n = em8(base, n, 0x8b); n = em8(base, n, 0x48); n = em8(base, n, 16);
    n = em8(base, n, 0x48); n = em8(base, n, 0x83); n = em8(base, n, 0xc1); n = em8(base, n, 1);
    n = em8(base, n, 0x49); n = em8(base, n, 0xb9);
    n = em64(base, n, vm.jit_ic_shape_addr() + pc * 8);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x8b); n = em8(base, n, 0x19);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x85); n = em8(base, n, 0xdb);
    n = nj_skip_exit(base, n, 0x85, isolate.STATUS_BAILOUT, pc);
    n = em8(base, n, 0x4c); n = em8(base, n, 0x39); n = em8(base, n, 0xd9);
    n = nj_skip_exit(base, n, 0x84, isolate.STATUS_BAILOUT, pc);
    n = em8(base, n, 0x49); n = em8(base, n, 0xb9);
    n = em64(base, n, vm.jit_ic_slot_addr() + pc * 8);
    n = em8(base, n, 0x49); n = em8(base, n, 0x8b); n = em8(base, n, 0x11);
    n = em8(base, n, 0x48); n = em8(base, n, 0x83); n = em8(base, n, 0xfa); n = em8(base, n, 8);
    n = nj_skip_exit(base, n, 0x82, isolate.STATUS_BAILOUT, pc);
    n = em8(base, n, 0x81); n = em8(base, n, 0xe2); n = em32(base, n, 7);
    n
}

def nj_arr_guard(iso: isolate.Isolate, base: long, n: long, rr: long, pc: long) noalloc -> long {
    n = nj_ld_reg(base, n, rr);
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xc1);
    n = em8(base, n, 0x48); n = em8(base, n, 0xc1); n = em8(base, n, 0xe9); n = em8(base, n, 48);
    n = em8(base, n, 0x48); n = em8(base, n, 0x81); n = em8(base, n, 0xf9); n = em32(base, n, 0xfff9);
    n = nj_skip_exit(base, n, 0x84, isolate.STATUS_BAILOUT, pc);
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xc2);
    n = em8(base, n, 0x48); n = em8(base, n, 0xc1); n = em8(base, n, 0xea); n = em8(base, n, 24);
    n = em8(base, n, 0x81); n = em8(base, n, 0xe2); n = em32(base, n, 0xff);
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xc1);
    n = em8(base, n, 0x81); n = em8(base, n, 0xe1); n = em32(base, n, 0xffffff);
    n = em8(base, n, 0x48); n = em8(base, n, 0x81); n = em8(base, n, 0xf9); n = em32(base, n, 0x4000);
    n = nj_skip_exit(base, n, 0x82, isolate.STATUS_BAILOUT, pc);
    n = em8(base, n, 0x81); n = em8(base, n, 0xe1); n = em32(base, n, 0x3fff);
    n = em8(base, n, 0x4c); n = em8(base, n, 0x6b); n = em8(base, n, 0xc1); n = em8(base, n, 48);
    n = em8(base, n, 0x49); n = em8(base, n, 0xb9); n = em64(base, n, iso.arr_base);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x01); n = em8(base, n, 0xc8);
    n = em8(base, n, 0x49); n = em8(base, n, 0x83); n = em8(base, n, 0x38); n = em8(base, n, 0);
    n = nj_skip_exit(base, n, 0x8f, isolate.STATUS_BAILOUT, pc);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x8b); n = em8(base, n, 0x48); n = em8(base, n, 8);
    n = em8(base, n, 0x49); n = em8(base, n, 0x81); n = em8(base, n, 0xe1); n = em32(base, n, 0xff);
    n = em8(base, n, 0x49); n = em8(base, n, 0x39); n = em8(base, n, 0xd1);
    n = nj_skip_exit(base, n, 0x84, isolate.STATUS_BAILOUT, pc);
    n
}

// Emit OP_LOAD_ENV for any hops >= 0. hops==0 reads [r13 + slot*8]; hops>=1 walks from cur_parent_env ([r15+16]).
def nj_emit_load_env(iso: isolate.Isolate, base: long, n: long, dst: long, hops: long, slot: long, pc: long) noalloc -> long {
    if hops == 0 {
        n = nj_ld_env_rax(base, n, slot);
    } else {
        // rax = [r15 + 16] (cur_parent_env)
        n = em8(base, n, 0x49); n = em8(base, n, 0x8b); n = em8(base, n, 0x47); n = em8(base, n, 16);
        n = em8(base, n, 0x48); n = em8(base, n, 0x85); n = em8(base, n, 0xc0);
        n = nj_skip_exit(base, n, 0x85, isolate.STATUS_BAILOUT, pc);
        let h = hops - 1;
        while h > 0 {
            n = em8(base, n, 0x25); n = em32(base, n, 0xffffff);
            n = em8(base, n, 0x48); n = em8(base, n, 0x69); n = em8(base, n, 0xc0); n = em32(base, n, isolate.ENV_STRIDE);
            n = em8(base, n, 0x49); n = em8(base, n, 0xb9); n = em64(base, n, iso.env_base);
            n = em8(base, n, 0x4c); n = em8(base, n, 0x01); n = em8(base, n, 0xc8);
            n = em8(base, n, 0x48); n = em8(base, n, 0x8b); n = em8(base, n, 0x40); n = em8(base, n, 24);
            n = em8(base, n, 0x48); n = em8(base, n, 0x85); n = em8(base, n, 0xc0);
            n = nj_skip_exit(base, n, 0x85, isolate.STATUS_BAILOUT, pc);
            h--;
        }
        n = em8(base, n, 0x25); n = em32(base, n, 0xffffff);
        n = em8(base, n, 0x48); n = em8(base, n, 0x69); n = em8(base, n, 0xc0); n = em32(base, n, isolate.ENV_STRIDE);
        n = em8(base, n, 0x49); n = em8(base, n, 0xb9); n = em64(base, n, iso.env_base);
        n = em8(base, n, 0x4c); n = em8(base, n, 0x01); n = em8(base, n, 0xc8);
        n = em8(base, n, 0x48); n = em8(base, n, 0x8b); n = em8(base, n, 0x80); n = em32(base, n, 32 + slot * 8);
    }
    n = em8(base, n, 0x48); n = em8(base, n, 0xb9); n = em64(base, n, value.TAG_TDZ);
    n = em8(base, n, 0x48); n = em8(base, n, 0x39); n = em8(base, n, 0xc8);
    n = nj_skip_exit(base, n, 0x85, isolate.STATUS_BAILOUT, pc);
    nj_st_reg(base, n, dst)
}

// Emit native x86-64 OP_CALL: guards closure, checks JIT entry, records shadow frame, calls natively.
def nj_emit_op_call(iso: isolate.Isolate, base: long, n: long, dst: long, callee_r: long,
                    argc: long, arg_base: long, pc: long) noalloc -> long {
    if argc > 8 || arg_base + argc >= 64 || dst >= 64 || callee_r >= 64 {
        return nj_bail(base, n, pc)
    }
    // Load callee into rax
    n = nj_ld_reg(base, n, callee_r);
    // Tag must be TAG_CLOSURE (0x7fff)
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xc1);
    n = em8(base, n, 0x48); n = em8(base, n, 0xc1); n = em8(base, n, 0xe9); n = em8(base, n, 48);
    n = em8(base, n, 0x48); n = em8(base, n, 0x81); n = em8(base, n, 0xf9); n = em32(base, n, 0x7fff);
    n = nj_skip_exit(base, n, 0x84, isolate.STATUS_BAILOUT, pc);
    // idx in rcx (< CLO_CAP), gen in rdx
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xc1);
    n = em8(base, n, 0x81); n = em8(base, n, 0xe1); n = em32(base, n, 0xffffff);
    n = em8(base, n, 0x48); n = em8(base, n, 0x81); n = em8(base, n, 0xf9); n = em32(base, n, isolate.CLO_CAP);
    n = nj_skip_exit(base, n, 0x82, isolate.STATUS_BAILOUT, pc);
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xc2);
    n = em8(base, n, 0x48); n = em8(base, n, 0xc1); n = em8(base, n, 0xea); n = em8(base, n, 24);
    n = em8(base, n, 0x81); n = em8(base, n, 0xe2); n = em32(base, n, 0xff);
    // r8 = iso.clo_base + rcx * 80
    n = em8(base, n, 0x4c); n = em8(base, n, 0x6b); n = em8(base, n, 0xc1); n = em8(base, n, 80);
    n = em8(base, n, 0x49); n = em8(base, n, 0xb9); n = em64(base, n, iso.clo_base);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x01); n = em8(base, n, 0xc8);
    // rc > 0
    n = em8(base, n, 0x49); n = em8(base, n, 0x83); n = em8(base, n, 0x38); n = em8(base, n, 0);
    n = nj_skip_exit(base, n, 0x8f, isolate.STATUS_BAILOUT, pc);
    // gen == [r8 + 8] & 0xff
    n = em8(base, n, 0x4d); n = em8(base, n, 0x8b); n = em8(base, n, 0x48); n = em8(base, n, 8);
    n = em8(base, n, 0x49); n = em8(base, n, 0x81); n = em8(base, n, 0xe1); n = em32(base, n, 0xff);
    n = em8(base, n, 0x49); n = em8(base, n, 0x39); n = em8(base, n, 0xd1);
    n = nj_skip_exit(base, n, 0x84, isolate.STATUS_BAILOUT, pc);
    // flags: reject NATIVE(2)|ASYNC(8)|GENERATOR(16)|CLASS_CTOR(64)|BOUND(128) = 0xda
    n = em8(base, n, 0x4d); n = em8(base, n, 0x8b); n = em8(base, n, 0x48); n = em8(base, n, 40);
    n = em8(base, n, 0x49); n = em8(base, n, 0xf7); n = em8(base, n, 0xc1); n = em32(base, n, 0xda);
    n = nj_skip_exit(base, n, 0x84, isolate.STATUS_BAILOUT, pc);
    // rcx = callee_fid ([r8 + 16]); guard < iso.fn_len
    n = em8(base, n, 0x49); n = em8(base, n, 0x8b); n = em8(base, n, 0x48); n = em8(base, n, 16);
    n = em8(base, n, 0x48); n = em8(base, n, 0x81); n = em8(base, n, 0xf9); n = em32(base, n, iso.fn_len);
    n = nj_skip_exit(base, n, 0x82, isolate.STATUS_BAILOUT, pc);
    // r11 = [iso.fn_base + rcx*64 + 32]; guard != 0
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xcb);
    n = em8(base, n, 0x49); n = em8(base, n, 0xc1); n = em8(base, n, 0xe3); n = em8(base, n, 6);
    n = em8(base, n, 0x49); n = em8(base, n, 0xb9); n = em64(base, n, iso.fn_base);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x01); n = em8(base, n, 0xcb);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x8b); n = em8(base, n, 0x5b); n = em8(base, n, 32);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x85); n = em8(base, n, 0xdb);
    n = nj_skip_exit(base, n, 0x85, isolate.STATUS_BAILOUT, pc);
    // Depth guard: rdx = [r15 + 8] < NJ_MAX_DEPTH - 1
    n = em8(base, n, 0x49); n = em8(base, n, 0x8b); n = em8(base, n, 0x57); n = em8(base, n, 8);
    n = em8(base, n, 0x48); n = em8(base, n, 0x83); n = em8(base, n, 0xfa); n = em8(base, n, NJ_MAX_DEPTH - 1);
    n = nj_skip_exit(base, n, 0x82, isolate.STATUS_BAILOUT, pc);
    // Fuel decrement
    n = em8(base, n, 0x49); n = em8(base, n, 0xff); n = em8(base, n, 0xce);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x85); n = em8(base, n, 0xf6);
    n = nj_skip_exit(base, n, 0x8f, isolate.STATUS_TIMEOUT, pc);
    // native_hits++
    n = em8(base, n, 0x49); n = em8(base, n, 0xff); n = em8(base, n, 0x07);
    // Record shadow frame at rsi = rbx + rdx * 64
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xd6);
    n = em8(base, n, 0x48); n = em8(base, n, 0xc1); n = em8(base, n, 0xe6); n = em8(base, n, 6);
    n = em8(base, n, 0x48); n = em8(base, n, 0x01); n = em8(base, n, 0xde);
    // +0 ret_pc, +8 dst, +16 callee_fid, +24 caller_parent_env, +32 call_pc, +40 argc, +48 callee_clo, +56 callee_parent_env
    n = em8(base, n, 0x48); n = em8(base, n, 0xc7); n = em8(base, n, 0x46); n = em8(base, n, 0); n = em32(base, n, pc + 1);
    n = em8(base, n, 0x48); n = em8(base, n, 0xc7); n = em8(base, n, 0x46); n = em8(base, n, 8); n = em32(base, n, dst);
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0x4e); n = em8(base, n, 16);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x8b); n = em8(base, n, 0x4f); n = em8(base, n, 16);
    n = em8(base, n, 0x4c); n = em8(base, n, 0x89); n = em8(base, n, 0x4e); n = em8(base, n, 24);
    n = em8(base, n, 0x48); n = em8(base, n, 0xc7); n = em8(base, n, 0x46); n = em8(base, n, 32); n = em32(base, n, pc);
    n = em8(base, n, 0x48); n = em8(base, n, 0xc7); n = em8(base, n, 0x46); n = em8(base, n, 40); n = em32(base, n, argc);
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0x46); n = em8(base, n, 48);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x8b); n = em8(base, n, 0x48); n = em8(base, n, 24);
    n = em8(base, n, 0x4c); n = em8(base, n, 0x89); n = em8(base, n, 0x4e); n = em8(base, n, 56);
    // Copy arguments into callee register window [r12 + 512 + (1+i)*8]
    for i in 0..argc {
        n = nj_ld_reg(base, n, arg_base + i);
        n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0x84);
        n = em8(base, n, 0x24); n = em32(base, n, isolate.FRAME_STRIDE + (1 + i) * 8);
    }
    if argc < 8 {
        n = nj_movabs_rax(base, n, value.TAG_UNDEF);
        for i in argc..8 {
            n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0x84);
            n = em8(base, n, 0x24); n = em32(base, n, isolate.FRAME_STRIDE + (1 + i) * 8);
        }
    }
    // Push caller r13 and caller_parent_env ([r15+16]) (16 bytes -> aligned!)
    n = em8(base, n, 0x41); n = em8(base, n, 0x55);                         // push r13
    n = em8(base, n, 0x41); n = em8(base, n, 0xff); n = em8(base, n, 0x77); n = em8(base, n, 16); // push [r15+16]
    // Advance r12 += 512, cur_depth++, cur_parent_env = r9
    n = em8(base, n, 0x49); n = em8(base, n, 0x81); n = em8(base, n, 0xc4); n = em32(base, n, isolate.FRAME_STRIDE);
    n = em8(base, n, 0x49); n = em8(base, n, 0xff); n = em8(base, n, 0x47); n = em8(base, n, 8);
    n = em8(base, n, 0x4d); n = em8(base, n, 0x89); n = em8(base, n, 0x4f); n = em8(base, n, 16);
    // r13 = &NJ_ENV_SLOTS[0] + cur_depth * 512
    n = em8(base, n, 0x4d); n = em8(base, n, 0x8b); n = em8(base, n, 0x6f); n = em8(base, n, 8);
    n = em8(base, n, 0x49); n = em8(base, n, 0xc1); n = em8(base, n, 0xe5); n = em8(base, n, 9);
    n = nj_movabs_rcx(base, n, ptr_addr(&NJ_ENV_SLOTS[0]));
    n = em8(base, n, 0x49); n = em8(base, n, 0x01); n = em8(base, n, 0xcd);
    // call r11
    n = em8(base, n, 0x41); n = em8(base, n, 0xff); n = em8(base, n, 0xd3);
    // On return (rax = return value): restore cur_depth, r12, [r15+16], r13, store r[dst]
    n = em8(base, n, 0x49); n = em8(base, n, 0xff); n = em8(base, n, 0x4f); n = em8(base, n, 8);
    n = em8(base, n, 0x49); n = em8(base, n, 0x81); n = em8(base, n, 0xec); n = em32(base, n, isolate.FRAME_STRIDE);
    n = em8(base, n, 0x41); n = em8(base, n, 0x8f); n = em8(base, n, 0x47); n = em8(base, n, 16); // pop [r15+16]
    n = em8(base, n, 0x41); n = em8(base, n, 0x5d);                         // pop r13
    nj_st_reg(base, n, dst)
}

// Emit a single bytecode instruction inside either a loop region [lo..hi] or a function [lo..hi].
def nj_emit_inst(iso: isolate.Isolate, base: long, n: long, pc: long, lo: long, hi: long,
                 in_fn: bool, loop_hdr: long) noalloc -> long {
    let ins = isolate.rd64(iso.bc_base + pc * 8);
    let op = ins & 255;
    let dst = (ins >> 8) & 255;
    let a = (ins >> 16) & 255;
    let b2 = (ins >> 24) & 255;
    let imm = (ins >> 32) & 0xffffffff;
    if (imm & 0x80000000) != 0 { imm = imm | -4294967296; }

    if op == compiler.OP_MOVI {
        n = nj_movabs_rax(base, n, value.js_from_int(imm));
        n = nj_st_reg(base, n, dst);
    } else if op == compiler.OP_MOV {
        n = nj_ld_reg(base, n, a);
        n = nj_st_reg(base, n, dst);
    } else if op == compiler.OP_LOAD_CONST {
        n = nj_movabs_rax(base, n, isolate.get_const(iso, imm));
        n = nj_st_reg(base, n, dst);
    } else if op == compiler.OP_UNDEF {
        n = nj_movabs_rax(base, n, value.TAG_UNDEF);
        n = nj_st_reg(base, n, dst);
    } else if op == compiler.OP_EVAL_GUARD {
        // No-op when eval is not invoked.
    } else if op == compiler.OP_RELEASE_REG {
        // Safe for primitive/non-handle values; bail if holding a handle.
        n = nj_ld_reg(base, n, a);
        n = nj_check_safe_rax(base, n, pc);
        n = nj_movabs_rax(base, n, value.TAG_UNDEF);
        n = nj_st_reg(base, n, a);
    } else if op == compiler.OP_INIT_TDZ {
        if a == 0 && b2 < 64 {
            n = nj_movabs_rax(base, n, value.TAG_TDZ);
            n = nj_st_env_rax(base, n, b2);
        } else {
            n = nj_bail(base, n, pc);
        }
    } else if op == compiler.OP_INIT_BIND {
        if a == 0 && b2 < 64 && dst < 64 {
            n = nj_ld_reg(base, n, dst);
            n = nj_check_safe_rax(base, n, pc);
            n = nj_st_env_rax(base, n, b2);
        } else {
            n = nj_bail(base, n, pc);
        }
    } else if op == compiler.OP_LOAD_ENV {
        if b2 < 64 && dst < 64 && a <= 8 {
            n = nj_emit_load_env(iso, base, n, dst, a, b2, pc);
        } else {
            n = nj_bail(base, n, pc);
        }
    } else if op == compiler.OP_STORE_ENV {
        if a == 0 && b2 < 64 && dst < 64 {
            n = nj_ld_reg(base, n, dst);
            n = nj_check_safe_rax(base, n, pc);
            n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xc2);
            n = nj_ld_env_rax(base, n, b2);
            n = nj_check_safe_rax(base, n, pc);
            n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xd0);
            n = nj_st_env_rax(base, n, b2);
        } else {
            n = nj_bail(base, n, pc);
        }
    } else if op == compiler.OP_GET_PROP {
        n = nj_obj_ic_guard(iso, base, n, a, pc, false);
        n = em8(base, n, 0x49); n = em8(base, n, 0x8b); n = em8(base, n, 0x44);
        n = em8(base, n, 0xd0); n = em8(base, n, 0x20);
        n = nj_st_reg(base, n, dst);
    } else if op == compiler.OP_SET_PROP {
        n = nj_obj_ic_guard(iso, base, n, dst, pc, true);
        n = nj_ld_reg(base, n, a);
        n = nj_check_safe_rax(base, n, pc);
        n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xc6);
        n = em8(base, n, 0x49); n = em8(base, n, 0x8b); n = em8(base, n, 0x44);
        n = em8(base, n, 0xd0); n = em8(base, n, 0x20);
        n = nj_check_safe_rax(base, n, pc);
        n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xf0);
        n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0x44);
        n = em8(base, n, 0xd0); n = em8(base, n, 0x20);
    } else if op == compiler.OP_GET_ELEM {
        n = nj_arr_guard(iso, base, n, a, pc);
        n = nj_ld_reg(base, n, b2);
        n = nj_index_from_rax(base, n, pc);
        n = em8(base, n, 0x4d); n = em8(base, n, 0x8b); n = em8(base, n, 0x48); n = em8(base, n, 16);
        n = em8(base, n, 0x4c); n = em8(base, n, 0x39); n = em8(base, n, 0xc8);
        n = nj_skip_exit(base, n, 0x82, isolate.STATUS_BAILOUT, pc);
        n = em8(base, n, 0x45); n = em8(base, n, 0x31); n = em8(base, n, 0xdb);
        n = em8(base, n, 0x4c); n = em8(base, n, 0x39); n = em8(base, n, 0xc8);
        n = em8(base, n, 0x4d); n = em8(base, n, 0x19); n = em8(base, n, 0xdb);
        n = em8(base, n, 0x4c); n = em8(base, n, 0x21); n = em8(base, n, 0xd8);
        n = em8(base, n, 0x4d); n = em8(base, n, 0x8b); n = em8(base, n, 0x58); n = em8(base, n, 32);
        n = em8(base, n, 0x4c); n = em8(base, n, 0x01); n = em8(base, n, 0xd8);
        n = em8(base, n, 0x48); n = em8(base, n, 0xc1); n = em8(base, n, 0xe0); n = em8(base, n, 3);
        n = em8(base, n, 0x49); n = em8(base, n, 0xb9); n = em64(base, n, iso.elem_base);
        n = em8(base, n, 0x4c); n = em8(base, n, 0x01); n = em8(base, n, 0xc8);
        n = em8(base, n, 0x48); n = em8(base, n, 0x8b); n = em8(base, n, 0x00);
        n = nj_st_reg(base, n, dst);
    } else if op == compiler.OP_SET_ELEM || op == compiler.OP_SET_PROP_DYN {
        n = nj_arr_guard(iso, base, n, dst, pc);
        n = nj_ld_reg(base, n, a);
        n = nj_index_from_rax(base, n, pc);
        n = em8(base, n, 0x4d); n = em8(base, n, 0x8b); n = em8(base, n, 0x48); n = em8(base, n, 16);
        n = em8(base, n, 0x4c); n = em8(base, n, 0x39); n = em8(base, n, 0xc8);
        n = nj_skip_exit(base, n, 0x82, isolate.STATUS_BAILOUT, pc);
        n = em8(base, n, 0x45); n = em8(base, n, 0x31); n = em8(base, n, 0xdb);
        n = em8(base, n, 0x4c); n = em8(base, n, 0x39); n = em8(base, n, 0xc8);
        n = em8(base, n, 0x4d); n = em8(base, n, 0x19); n = em8(base, n, 0xdb);
        n = em8(base, n, 0x4c); n = em8(base, n, 0x21); n = em8(base, n, 0xd8);
        n = em8(base, n, 0x4d); n = em8(base, n, 0x8b); n = em8(base, n, 0x58); n = em8(base, n, 32);
        n = em8(base, n, 0x4c); n = em8(base, n, 0x01); n = em8(base, n, 0xd8);
        n = em8(base, n, 0x48); n = em8(base, n, 0xc1); n = em8(base, n, 0xe0); n = em8(base, n, 3);
        n = em8(base, n, 0x49); n = em8(base, n, 0xb9); n = em64(base, n, iso.elem_base);
        n = em8(base, n, 0x4c); n = em8(base, n, 0x01); n = em8(base, n, 0xc8);
        n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xc7);
        n = nj_ld_reg(base, n, b2);
        n = nj_check_safe_rax(base, n, pc);
        n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xc6);
        n = em8(base, n, 0x48); n = em8(base, n, 0x8b); n = em8(base, n, 0x07);
        n = nj_check_safe_rax(base, n, pc);
        n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0x37);
    } else if op == compiler.OP_ADD || op == compiler.OP_SUB || op == compiler.OP_MUL
        || op == compiler.OP_DIV {
        n = nj_load_number_xmm(base, n, a, 0, pc);
        n = nj_load_number_xmm(base, n, b2, 1, pc);
        let op2 = 0x58;
        if op == compiler.OP_SUB { op2 = 0x5c; }
        else if op == compiler.OP_MUL { op2 = 0x59; }
        else if op == compiler.OP_DIV { op2 = 0x5e; }
        n = em8(base, n, 0xf2); n = em8(base, n, 0x0f); n = em8(base, n, op2); n = em8(base, n, 0xc1);
        n = nj_number_from_xmm0(base, n);
        n = nj_st_reg(base, n, dst);
    } else if op == compiler.OP_NEG {
        n = nj_load_number_xmm(base, n, a, 0, pc);
        n = nj_movabs_rax(base, n, value.js_neg_zero());
        n = nj_movq_rax_xmm(base, n, 1);
        n = em8(base, n, 0x66); n = em8(base, n, 0x0f); n = em8(base, n, 0x57); n = em8(base, n, 0xc1);
        n = nj_number_from_xmm0(base, n);
        n = nj_st_reg(base, n, dst);
    } else if op == compiler.OP_MOD {
        n = nj_ld_reg(base, n, a); n = nj_guard_raw_rax(base, n, pc);
        n = nj_ld_reg_rcx(base, n, b2); n = nj_guard_raw_rcx(base, n, pc);
        n = em8(base, n, 0x48); n = em8(base, n, 0x85); n = em8(base, n, 0xc9);
        n = nj_skip_exit(base, n, 0x85, isolate.STATUS_BAILOUT, pc);
        n = em8(base, n, 0x31); n = em8(base, n, 0xd2);
        n = em8(base, n, 0x48); n = em8(base, n, 0xf7); n = em8(base, n, 0xf1);
        n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xd0);
        n = nj_st_reg(base, n, dst);
    } else if op == compiler.OP_INC || op == compiler.OP_DEC {
        n = nj_ld_reg(base, n, a); n = nj_guard_raw_rax(base, n, pc);
        if op == compiler.OP_INC {
            n = em8(base, n, 0x4c); n = em8(base, n, 0x39); n = em8(base, n, 0xd0);
            n = nj_skip_exit(base, n, 0x85, isolate.STATUS_BAILOUT, pc);
            n = em8(base, n, 0x48); n = em8(base, n, 0xff); n = em8(base, n, 0xc0);
        } else {
            n = em8(base, n, 0x48); n = em8(base, n, 0x85); n = em8(base, n, 0xc0);
            n = nj_skip_exit(base, n, 0x85, isolate.STATUS_BAILOUT, pc);
            n = em8(base, n, 0x48); n = em8(base, n, 0xff); n = em8(base, n, 0xc8);
        }
        n = nj_st_reg(base, n, dst);
    } else if op == compiler.OP_BAND || op == compiler.OP_BOR || op == compiler.OP_BXOR {
        n = nj_ld_reg(base, n, a); n = nj_guard_raw_rax(base, n, pc);
        n = em8(base, n, 0x48); n = em8(base, n, 0x3d); n = em32(base, n, 0x7fffffff);
        n = nj_skip_exit(base, n, 0x86, isolate.STATUS_BAILOUT, pc);
        n = nj_ld_reg_rcx(base, n, b2); n = nj_guard_raw_rcx(base, n, pc);
        n = em8(base, n, 0x48); n = em8(base, n, 0x81); n = em8(base, n, 0xf9);
        n = em32(base, n, 0x7fffffff);
        n = nj_skip_exit(base, n, 0x86, isolate.STATUS_BAILOUT, pc);
        if op == compiler.OP_BAND {
            n = em8(base, n, 0x48); n = em8(base, n, 0x21); n = em8(base, n, 0xc8);
        } else if op == compiler.OP_BOR {
            n = em8(base, n, 0x48); n = em8(base, n, 0x09); n = em8(base, n, 0xc8);
        } else {
            n = em8(base, n, 0x48); n = em8(base, n, 0x31); n = em8(base, n, 0xc8);
        }
        n = em8(base, n, 0x48); n = em8(base, n, 0xb9); n = em64(base, n, value.TAG_INT);
        n = em8(base, n, 0x48); n = em8(base, n, 0x09); n = em8(base, n, 0xc8);
        n = nj_st_reg(base, n, dst);
    } else if op == compiler.OP_EQ || op == compiler.OP_NE {
        n = nj_load_number_xmm(base, n, a, 0, pc);
        n = nj_load_number_xmm(base, n, b2, 1, pc);
        n = em8(base, n, 0x66); n = em8(base, n, 0x0f); n = em8(base, n, 0x2e); n = em8(base, n, 0xc1);
        n = em8(base, n, 0x0f); n = em8(base, n, 0x94); n = em8(base, n, 0xc0);
        n = em8(base, n, 0x0f); n = em8(base, n, 0x9b); n = em8(base, n, 0xc2);
        n = em8(base, n, 0x20); n = em8(base, n, 0xd0);
        if op == compiler.OP_NE {
            n = em8(base, n, 0x34); n = em8(base, n, 0x01);
        }
        n = em8(base, n, 0x0f); n = em8(base, n, 0xb6); n = em8(base, n, 0xc0);
        n = nj_movabs_rcx(base, n, value.TAG_BOOL);
        n = em8(base, n, 0x48); n = em8(base, n, 0x09); n = em8(base, n, 0xc8);
        n = nj_st_reg(base, n, dst);
    } else if op == compiler.OP_LT || op == compiler.OP_LE
        || op == compiler.OP_GT || op == compiler.OP_GE {
        n = nj_load_number_xmm(base, n, a, 0, pc);
        n = nj_load_number_xmm(base, n, b2, 1, pc);
        if op == compiler.OP_LT || op == compiler.OP_LE {
            n = em8(base, n, 0x66); n = em8(base, n, 0x0f); n = em8(base, n, 0x2e); n = em8(base, n, 0xc8);
        } else {
            n = em8(base, n, 0x66); n = em8(base, n, 0x0f); n = em8(base, n, 0x2e); n = em8(base, n, 0xc1);
        }
        let cc = 0x97;
        if op == compiler.OP_LE || op == compiler.OP_GE { cc = 0x93; }
        n = em8(base, n, 0x0f); n = em8(base, n, cc); n = em8(base, n, 0xc0);
        n = em8(base, n, 0x0f); n = em8(base, n, 0xb6); n = em8(base, n, 0xc0);
        n = nj_movabs_rcx(base, n, value.TAG_BOOL);
        n = em8(base, n, 0x48); n = em8(base, n, 0x09); n = em8(base, n, 0xc8);
        n = nj_st_reg(base, n, dst);
    } else if op == compiler.OP_JZ || op == compiler.OP_JNZ {
        n = nj_ld_reg(base, n, a);
        n = nj_truthify(base, n, pc);
        n = em8(base, n, 0x84); n = em8(base, n, 0xc0);
        let target = imm;
        if target >= lo && target <= hi {
            let at = n + 2;
            n = em8(base, n, 0x0f);
            n = em8(base, n, op == compiler.OP_JZ ? 0x84 : 0x85);
            n = em32(base, n, 0);
            if NJ_FIX_N >= 4096 { return -1 }
            NJ_FIX_AT[NJ_FIX_N] = at;
            NJ_FIX_PC[NJ_FIX_N] = target;
            NJ_FIX_N++;
        } else {
            n = nj_skip_exit(base, n, op == compiler.OP_JZ ? 0x85 : 0x84,
                isolate.STATUS_BAILOUT, target);
        }
    } else if op == compiler.OP_JMP {
        n = em8(base, n, 0x49); n = em8(base, n, 0xff); n = em8(base, n, 0xce);
        n = em8(base, n, 0x4d); n = em8(base, n, 0x85); n = em8(base, n, 0xf6);
        n = nj_skip_exit(base, n, 0x8f, isolate.STATUS_TIMEOUT, pc);
        let target = imm;
        if loop_hdr >= 0 && target == loop_hdr {
            n = em8(base, n, 0x49); n = em8(base, n, 0xff); n = em8(base, n, 0x07);
        }
        if target >= lo && target <= hi {
            let at = n + 1;
            n = em8(base, n, 0xe9); n = em32(base, n, 0);
            if NJ_FIX_N >= 4096 { return -1 }
            NJ_FIX_AT[NJ_FIX_N] = at;
            NJ_FIX_PC[NJ_FIX_N] = target;
            NJ_FIX_N++;
        } else {
            n = nj_exit(base, n, isolate.STATUS_BAILOUT, target);
        }
    } else if op == compiler.OP_CALL {
        n = nj_emit_op_call(iso, base, n, dst, a, b2, imm, pc);
    } else if op == compiler.OP_RET && in_fn {
        n = nj_ld_reg(base, n, a);
        n = em8(base, n, 0xc3);
    } else {
        n = nj_bail(base, n, pc);
    }
    n
}

// Analyze function fid (fid >= 1) to check if it is eligible for full-function native compilation.
def nj_analyze_fn(iso: isolate.Isolate, fid: long) noalloc -> bool {
    if fid <= 0 || fid >= NJ_MAX_FNS { return false }
    let fnp = iso.fn_base + fid * isolate.FN_STRIDE;
    let f_start = isolate.rd64(fnp + 0);
    let f_len = isolate.rd64(fnp + 8);
    let f_flags = isolate.rd64(fnp + 24);
    if f_len <= 2 || f_len > 256 || f_start <= 0 || f_start + f_len > iso.bc_len { return false }
    // Reject async (2) or generator (4)
    if (f_flags & 6) != 0 { return false }
    let f_end = f_start + f_len;
    let pc = f_start;

    // Must start with OP_NEW_ENV
    let ins0 = isolate.rd64(iso.bc_base + pc * 8);
    if (ins0 & 255) != compiler.OP_NEW_ENV { return false }
    pc++;

    let args_slot = -1;
    let arg_slot = -1;
    let tdz_mask = 0;
    let max_slot = 0;

    // Optional OP_CREATE_ARGUMENTS + OP_INIT_BIND (args_slot, optional arg_slot) + OP_RELEASE_REG
    if pc < f_end && (isolate.rd64(iso.bc_base + pc * 8) & 255) == compiler.OP_CREATE_ARGUMENTS {
        pc++;
        if pc < f_end && (isolate.rd64(iso.bc_base + pc * 8) & 255) == compiler.OP_INIT_BIND {
            let ib = isolate.rd64(iso.bc_base + pc * 8);
            args_slot = (ib >> 24) & 255;
            if args_slot > max_slot { max_slot = args_slot; }
            pc++;
        } else { return false }
        if pc < f_end && (isolate.rd64(iso.bc_base + pc * 8) & 255) == compiler.OP_INIT_BIND {
            let ib2 = isolate.rd64(iso.bc_base + pc * 8);
            arg_slot = (ib2 >> 24) & 255;
            if arg_slot > max_slot { max_slot = arg_slot; }
            pc++;
        }
        if pc < f_end && (isolate.rd64(iso.bc_base + pc * 8) & 255) == compiler.OP_RELEASE_REG {
            pc++;
        }
    }

    // Optional OP_INIT_TDZ sequence
    while pc < f_end && (isolate.rd64(iso.bc_base + pc * 8) & 255) == compiler.OP_INIT_TDZ {
        let it = isolate.rd64(iso.bc_base + pc * 8);
        let sl = (it >> 24) & 255;
        if sl < 62 { tdz_mask = tdz_mask | (1 << sl); }
        if sl > max_slot { max_slot = sl; }
        pc++;
    }

    // Simple parameter extraction loop:
    //   OP_LOAD_ENV ar, 0, args_slot
    //   OP_MOVI idx_r, pidx
    //   OP_GET_ELEM val_r, ar, idx_r
    //   [OP_EVAL_GUARD 1]
    //   OP_INIT_BIND val_r, 0, pslot
    //   [OP_EVAL_GUARD 0]
    let nparams = 0;
    while pc + 3 < f_end {
        let i0 = isolate.rd64(iso.bc_base + pc * 8);
        let i1 = isolate.rd64(iso.bc_base + (pc + 1) * 8);
        let i2 = isolate.rd64(iso.bc_base + (pc + 2) * 8);
        if (i0 & 255) == compiler.OP_LOAD_ENV && ((i0 >> 16) & 255) == 0 && ((i0 >> 24) & 255) == args_slot
            && (i1 & 255) == compiler.OP_MOVI && (i2 & 255) == compiler.OP_GET_ELEM {
            let p2 = pc + 3;
            if p2 < f_end && (isolate.rd64(iso.bc_base + p2 * 8) & 255) == compiler.OP_EVAL_GUARD { p2++; }
            if p2 < f_end && (isolate.rd64(iso.bc_base + p2 * 8) & 255) == compiler.OP_INIT_BIND {
                let ib = isolate.rd64(iso.bc_base + p2 * 8);
                if ((ib >> 16) & 255) != 0 { return false }
                let pslot = (ib >> 24) & 255;
                if nparams >= 8 || pslot >= 64 { return false }
                NJ_FN_PSLOTS[fid * 8 + nparams] = pslot;
                nparams++;
                if pslot > max_slot { max_slot = pslot; }
                p2++;
                if p2 < f_end && (isolate.rd64(iso.bc_base + p2 * 8) & 255) == compiler.OP_EVAL_GUARD { p2++; }
                pc = p2;
                continue
            }
        }
        break
    }

    // Optional emit_mapped_arguments sequence: OP_LOAD_ENV(0, args_slot) + 1..N OP_MAP_ARGUMENTS
    if pc + 1 < f_end {
        let im0 = isolate.rd64(iso.bc_base + pc * 8);
        let im1 = isolate.rd64(iso.bc_base + (pc + 1) * 8);
        if (im0 & 255) == compiler.OP_LOAD_ENV && ((im0 >> 16) & 255) == 0 && ((im0 >> 24) & 255) == args_slot
            && (im1 & 255) == compiler.OP_MAP_ARGUMENTS {
            pc++;
            while pc < f_end && (isolate.rd64(iso.bc_base + pc * 8) & 255) == compiler.OP_MAP_ARGUMENTS {
                pc++;
            }
        }
    }

    let pro_end = pc;
    if pro_end >= f_end { return false }

    // Scan body [pro_end .. f_end):
    // - Reject escaping envs (OP_MAKE_CLOSURE, OP_MAKE_ARROW, OP_NEW_ENV, OP_POP_ENV, OP_POP_ENV_KEEP)
    // - Reject any read/write of args_slot or arg_slot (needs materialized arguments object)
    // - Reject jumps back into the prologue [f_start .. pro_end)
    let has_ret = false;
    for p in pro_end..f_end {
        let ins = isolate.rd64(iso.bc_base + p * 8);
        let op = ins & 255;
        let a = (ins >> 16) & 255;
        let b2 = (ins >> 24) & 255;
        let imm = (ins >> 32) & 0xffffffff;
        if (imm & 0x80000000) != 0 { imm = imm | -4294967296; }
        if op == compiler.OP_MAKE_CLOSURE || op == compiler.OP_MAKE_ARROW
            || op == compiler.OP_NEW_ENV || op == compiler.OP_POP_ENV
            || op == compiler.OP_POP_ENV_KEEP || op == compiler.OP_PUSH_WITH
            || op == compiler.OP_POP_WITH {
            return false
        }
        if op == compiler.OP_LOAD_ENV || op == compiler.OP_STORE_ENV || op == compiler.OP_INIT_BIND {
            if a == 0 {
                if b2 == args_slot || b2 == arg_slot { return false }
                if b2 > max_slot { max_slot = b2; }
            }
        }
        if op == compiler.OP_JZ || op == compiler.OP_JNZ || op == compiler.OP_JMP {
            if imm >= f_start && imm < pro_end { return false }
        }
        if op == compiler.OP_RET { has_ret = true; }
    }
    if !has_ret { return false }
    if max_slot >= 64 { return false }

    NJ_FN_VALID[fid] = true;
    NJ_FN_PRO_END[fid] = pro_end;
    NJ_FN_NPARAMS[fid] = nparams;
    NJ_FN_TDZ_MASK[fid] = tdz_mask;
    NJ_FN_MAX_SLOT[fid] = max_slot;
    true
}

// Compile function fid into iso.jit_base starting at offset n. Returns new offset n, or -1 on overflow.
def nj_compile_fn(iso: isolate.Isolate, base: long, n: long, fid: long) noalloc -> long {
    let fnp = iso.fn_base + fid * isolate.FN_STRIDE;
    let f_start = isolate.rd64(fnp + 0);
    let f_len = isolate.rd64(fnp + 8);
    let f_end = f_start + f_len;
    let pro_end = NJ_FN_PRO_END[fid];
    let nparams = NJ_FN_NPARAMS[fid];
    let tdz_mask = NJ_FN_TDZ_MASK[fid];
    let max_slot = NJ_FN_MAX_SLOT[fid];

    if n + 4096 >= isolate.JIT_CAP { return -1 }
    let fn_off = n;

    // Function prologue: initialize local virtual env slots [0..max_slot]
    n = nj_movabs_rax(base, n, value.TAG_UNDEF);
    for s in 0..max_slot + 1 {
        if s < 62 && (tdz_mask & (1 << s)) != 0 { continue }
        n = nj_st_env_rax(base, n, s);
    }
    if tdz_mask != 0 {
        n = nj_movabs_rax(base, n, value.TAG_TDZ);
        for s in 0..max_slot + 1 {
            if s < 62 && (tdz_mask & (1 << s)) != 0 {
                n = nj_st_env_rax(base, n, s);
            }
        }
    }
    // Bind parameters from callee register window r[1 + i] into [r13 + pslot * 8]
    for i in 0..nparams {
        let pslot = NJ_FN_PSLOTS[fid * 8 + i];
        n = nj_ld_reg(base, n, 1 + i);
        n = nj_st_env_rax(base, n, pslot);
    }

    NJ_FIX_N = 0;
    for pc in pro_end..f_end {
        if n + 3072 >= isolate.JIT_CAP { return -1 }
        NJ_PC_OFF[pc] = n;
        n = nj_emit_inst(iso, base, n, pc, pro_end, f_end - 1, true, -1);
        if n < 0 { return -1 }
    }
    for i in 0..NJ_FIX_N {
        let tp = NJ_FIX_PC[i];
        if tp < pro_end || tp >= f_end { return -1 }
        patch_rel32(base, NJ_FIX_AT[i], NJ_PC_OFF[tp]);
    }
    if n >= isolate.JIT_CAP { return -1 }
    // Store absolute native entry address in function table slot +32
    isolate.wr64(fnp + 32, base + fn_off);
    n
}

def nj_region_valid(iso: isolate.Isolate, h: long, b: long) noalloc -> bool {
    if h <= 0 || b < h || b - h > 95 { return false }
    for pc in h..b + 1 {
        let ins = isolate.rd64(iso.bc_base + pc * 8);
        let op = ins & 255;
        let dst = (ins >> 8) & 255;
        let a = (ins >> 16) & 255;
        let b2 = (ins >> 24) & 255;
        let imm = (ins >> 32) & 0xffffffff;
        if (imm & 0x80000000) != 0 { imm = imm | -4294967296; }
        if op == compiler.OP_MOVI || op == compiler.OP_UNDEF {
            if dst >= 64 { return false }
        } else if op == compiler.OP_MOV || op == compiler.OP_INC || op == compiler.OP_DEC {
            if dst >= 64 || a >= 64 { return false }
        } else if op == compiler.OP_LOAD_CONST {
            if dst >= 64 || imm < 0 || imm >= iso.const_len { return false }
        } else if op == compiler.OP_LOAD_ENV {
            if a != 0 || b2 >= 64 || dst >= 64 { return false }
        } else if op == compiler.OP_STORE_ENV {
            if a != 0 || b2 >= 64 || dst >= 64 { return false }
        } else if op == compiler.OP_NEG {
            if dst >= 64 || a >= 64 { return false }
        } else if op == compiler.OP_ADD || op == compiler.OP_SUB || op == compiler.OP_MUL
            || op == compiler.OP_DIV || op == compiler.OP_MOD
            || op == compiler.OP_BAND || op == compiler.OP_BOR
            || op == compiler.OP_BXOR || op == compiler.OP_EQ || op == compiler.OP_NE
            || op == compiler.OP_LT || op == compiler.OP_LE || op == compiler.OP_GT
            || op == compiler.OP_GE {
            if dst >= 64 || a >= 64 || b2 >= 64 { return false }
        } else if op == compiler.OP_JZ || op == compiler.OP_JNZ {
            if a >= 64 || imm < 0 || imm > iso.bc_len { return false }
        } else if op == compiler.OP_JMP {
            if imm < 0 || imm > iso.bc_len { return false }
        } else if op == compiler.OP_GET_PROP {
            if dst >= 64 || a >= 64 || imm < 0 { return false }
        } else if op == compiler.OP_SET_PROP {
            if dst >= 64 || a >= 64 || imm < 0 { return false }
        } else if op == compiler.OP_GET_ELEM || op == compiler.OP_SET_ELEM
            || op == compiler.OP_SET_PROP_DYN {
            if dst >= 64 || a >= 64 || b2 >= 64 { return false }
        } else if op == compiler.OP_CALL {
            if dst >= 64 || a >= 64 || b2 > 8 || imm < 0 || imm + b2 >= 64 { return false }
        } else {
            return false
        }
    }
    true
}

// Emit top-level entry prologue (ABI callee-saved push + register setup).
def nj_emit_entry_prologue(iso: isolate.Isolate, base: long, n: long) noalloc -> long {
    n = em8(base, n, 0x53);                         // push rbx
    n = em8(base, n, 0x41); n = em8(base, n, 0x54); // push r12
    n = em8(base, n, 0x41); n = em8(base, n, 0x55); // push r13
    n = em8(base, n, 0x41); n = em8(base, n, 0x56); // push r14
    n = em8(base, n, 0x41); n = em8(base, n, 0x57); // push r15
    // rdi=reg_base, rsi=fuel, rdx=top_env, rcx=&NJ_STATE[0], r8=&NJ_FRAMES[0]
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xfc); // r12=rdi
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xf6); // r14=rsi
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xcf); // r15=rcx
    n = em8(base, n, 0x4c); n = em8(base, n, 0x89); n = em8(base, n, 0xc3); // rbx=r8
    // [r15+48] = rsp (entry_rsp), [r15+16] = rdx (cur_parent_env = top_env)
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0x67); n = em8(base, n, 48);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0x57); n = em8(base, n, 16);
    n = em8(base, n, 0x49); n = em8(base, n, 0xba); n = em64(base, n, value.MAX_SAFE_INT);
    // r13 = env_base + (top_env & 0xffffff)*ENV_STRIDE + 32
    n = em8(base, n, 0x48); n = em8(base, n, 0x89); n = em8(base, n, 0xd0);
    n = em8(base, n, 0x25); n = em32(base, n, 0xffffff);
    n = em8(base, n, 0x48); n = em8(base, n, 0x69); n = em8(base, n, 0xc0);
    n = em32(base, n, isolate.ENV_STRIDE);
    n = em8(base, n, 0x49); n = em8(base, n, 0xb9); n = em64(base, n, iso.env_base);
    n = em8(base, n, 0x4c); n = em8(base, n, 0x01); n = em8(base, n, 0xc8);
    n = em8(base, n, 0x48); n = em8(base, n, 0x83); n = em8(base, n, 0xc0); n = em8(base, n, 32);
    n = em8(base, n, 0x49); n = em8(base, n, 0x89); n = em8(base, n, 0xc5);
    n
}

def nj_compile_region(iso: isolate.Isolate, base: long, start_n: long, h: long, b: long) noalloc -> long {
    NJ_FIX_N = 0;
    let n = nj_emit_entry_prologue(iso, base, start_n);
    for pc in h..b + 1 {
        if n + 3072 >= isolate.JIT_CAP { return -1 }
        NJ_PC_OFF[pc] = n;
        n = nj_emit_inst(iso, base, n, pc, h, b, false, h);
        if n < 0 { return -1 }
    }
    for i in 0..NJ_FIX_N {
        let tp = NJ_FIX_PC[i];
        if tp < h || tp > b { return -1 }
        patch_rel32(base, NJ_FIX_AT[i], NJ_PC_OFF[tp]);
    }
    if n >= isolate.JIT_CAP { return -1 }
    n
}

// Find first top-level OP_CALL (skipping over compiled function bodies) for direct native call entry.
def nj_find_top_call(iso: isolate.Isolate) noalloc -> long {
    let pc = 0;
    while pc < iso.bc_len {
        let ins = isolate.rd64(iso.bc_base + pc * 8);
        let op = ins & 255;
        let dst = (ins >> 8) & 255;
        let a = (ins >> 16) & 255;
        let b2 = (ins >> 24) & 255;
        let imm = (ins >> 32) & 0xffffffff;
        if (imm & 0x80000000) != 0 { imm = imm | -4294967296; }
        // Skip forward jumps over function bodies
        if op == compiler.OP_JMP && imm > pc && imm < iso.bc_len {
            let is_fn_skip = false;
            for fid in 1..iso.fn_len {
                let fs = isolate.rd64(iso.fn_base + fid * isolate.FN_STRIDE + 0);
                if fs == pc + 1 { is_fn_skip = true; break }
            }
            if is_fn_skip { pc = imm; continue }
        }
        if op == compiler.OP_CALL && dst < 64 && a < 64 && b2 <= 8 && imm >= 0 && imm + b2 < 64 {
            let in_sub_fn = false;
            for fid in 1..iso.fn_len {
                let fs = isolate.rd64(iso.fn_base + fid * isolate.FN_STRIDE + 0);
                let fl = isolate.rd64(iso.fn_base + fid * isolate.FN_STRIDE + 8);
                if pc >= fs && pc < fs + fl { in_sub_fn = true; break }
            }
            if !in_sub_fn { return pc }
        }
        pc++;
    }
    return -1
}

// W^X code slab: emit shared exit, native JS functions (fid >= 1), and top-level native entry.
def compile_jit(iso: isolate.Isolate) noalloc -> bool {
    if iso.jit_exec {
        if syscall(SYS_MPROTECT, iso.jit_base, isolate.JIT_CAP, PROT_RW) != 0 {
            iso.last_status = isolate.STATUS_ERR;
            return false
        }
        iso.jit_exec = false
    }
    let base = iso.jit_base;
    NJ_COMPILED = false;
    NJ_START_PC = -1;
    NJ_START_SKIP = 1;
    NJ_ENTRY_OFF = 0;
    NJ_FIX_N = 0;

    // Clear all function JIT entry pointers first
    for fid in 0..iso.fn_len {
        isolate.wr64(iso.fn_base + fid * isolate.FN_STRIDE + 32, 0);
        if fid < NJ_MAX_FNS { NJ_FN_VALID[fid] = false; }
    }

    // 1. Emit shared exit trampoline at offset 0
    NJ_COMMON_EXIT_OFF = 0;
    let n = nj_emit_common_exit(base, 0);

    // 2. Analyze and compile all eligible JS functions (fid >= 1)
    let fn_compiled = 0;
    if iso.bc_len <= 8192 {
        let max_f = iso.fn_len;
        if max_f > NJ_MAX_FNS { max_f = NJ_MAX_FNS; }
        for fid in 1..max_f {
            if nj_analyze_fn(iso, fid) {
                let next_n = nj_compile_fn(iso, base, n, fid);
                if next_n > 0 {
                    n = next_n;
                    fn_compiled++;
                }
            }
        }
    }

    // 3. Emit top-level native entry:
    //    (A) Top-level loop region (including loops calling native JS functions)
    let h = -1;
    if iso.bc_len <= 8192 && iso.ex_len == 0 {
        let pc = 0;
        while pc < iso.bc_len && h < 0 {
            let ins = isolate.rd64(iso.bc_base + pc * 8);
            let op = ins & 255;
            let imm = (ins >> 32) & 0xffffffff;
            if (imm & 0x80000000) != 0 { imm = imm | -4294967296; }
            if op == compiler.OP_JMP && imm > 0 && imm < pc && NJ_FIX_N < 4096 {
                // Skip loops inside function bodies (those run natively when the function is called)
                let in_sub_fn = false;
                for fid in 1..iso.fn_len {
                    let fs = isolate.rd64(iso.fn_base + fid * isolate.FN_STRIDE + 0);
                    let fl = isolate.rd64(iso.fn_base + fid * isolate.FN_STRIDE + 8);
                    if imm >= fs && pc < fs + fl { in_sub_fn = true; break }
                }
                if !in_sub_fn && nj_region_valid(iso, imm, pc) {
                    let cand = nj_compile_region(iso, base, n, imm, pc);
                    if cand > 0 {
                        NJ_ENTRY_OFF = n;
                        n = cand;
                        h = imm;
                        NJ_COMPILED = true;
                        NJ_START_PC = imm;
                        NJ_START_SKIP = 1;
                    }
                }
            }
            pc++;
        }
    }

    //    (B) Direct top-level OP_CALL entry when functions compiled natively (even with try/catch!)
    if !NJ_COMPILED && fn_compiled > 0 && iso.bc_len <= 8192 {
        let call_pc = nj_find_top_call(iso);
        if call_pc >= 0 && n + 2048 < isolate.JIT_CAP {
            let ins = isolate.rd64(iso.bc_base + call_pc * 8);
            let dst = (ins >> 8) & 255;
            let a = (ins >> 16) & 255;
            let b2 = (ins >> 24) & 255;
            let imm = (ins >> 32) & 0xffffffff;
            if (imm & 0x80000000) != 0 { imm = imm | -4294967296; }
            NJ_ENTRY_OFF = n;
            n = nj_emit_entry_prologue(iso, base, n);
            n = nj_emit_op_call(iso, base, n, dst, a, b2, imm, call_pc);
            n = nj_exit(base, n, isolate.STATUS_BAILOUT, call_pc + 1);
            NJ_COMPILED = true;
            NJ_START_PC = call_pc;
            NJ_START_SKIP = 0;
        }
    }

    if !NJ_COMPILED {
        n = 0;
        NJ_ENTRY_OFF = 0;
        isolate.wr8(base + n, 0x31); n++;
        isolate.wr8(base + n, 0xc0); n++;
        isolate.wr8(base + n, 0xc3); n++;
    }
    if syscall(SYS_MPROTECT, base, isolate.JIT_CAP, PROT_RX) != 0 {
        iso.last_status = isolate.STATUS_ERR;
        return false
    }
    iso.jit_len = n;
    iso.jit_exec = true;
    iso.jit_fallback = !NJ_COMPILED;
    true
}

def sync_iso_to_ctx(iso: isolate.Isolate) noalloc -> void {
    JIT_CTX[0]  = iso.reg_base;
    JIT_CTX[1]  = iso.fn_base;
    JIT_CTX[2]  = iso.clo_base;
    JIT_CTX[3]  = iso.env_base;
    JIT_CTX[4]  = iso.clo_free_head;
    JIT_CTX[5]  = iso.env_free_head;
    JIT_CTX[6]  = iso.clo_live;
    JIT_CTX[7]  = iso.env_live;
    JIT_CTX[8]  = iso.shape_base;
    JIT_CTX[9]  = iso.shape_len;
    JIT_CTX[10] = iso.obj_base;
    JIT_CTX[11] = iso.obj_free_head;
    JIT_CTX[12] = iso.obj_live;
    JIT_CTX[13] = iso.str_base;
    JIT_CTX[14] = iso.str_free_head;
    JIT_CTX[15] = iso.str_live;
    JIT_CTX[16] = iso.arr_base;
    JIT_CTX[17] = iso.arr_free_head;
    JIT_CTX[18] = iso.arr_live;
    JIT_CTX[19] = iso.elem_base;
    JIT_CTX[20] = iso.elem_len;
    JIT_CTX[22] = iso.prom_base;
    JIT_CTX[23] = iso.prom_free_head;
    JIT_CTX[24] = iso.prom_live;
    JIT_CTX[25] = iso.react_base;
    JIT_CTX[26] = iso.react_free_head;
    JIT_CTX[27] = iso.micro_base;
    JIT_CTX[28] = iso.micro_head;
    JIT_CTX[29] = iso.micro_tail;
    JIT_CTX[30] = iso.micro_count;
    JIT_CTX[31] = iso.async_base;
    JIT_CTX[32] = iso.async_free_head;
    JIT_CTX[33] = iso.async_live;
}

def sync_ctx_to_iso(iso: isolate.Isolate) noalloc -> void {
    iso.clo_free_head   = JIT_CTX[4];
    iso.env_free_head   = JIT_CTX[5];
    iso.clo_live        = JIT_CTX[6];
    iso.env_live        = JIT_CTX[7];
    iso.shape_len       = JIT_CTX[9];
    iso.obj_free_head   = JIT_CTX[11];
    iso.obj_live        = JIT_CTX[12];
    iso.str_free_head   = JIT_CTX[14];
    iso.str_live        = JIT_CTX[15];
    iso.arr_free_head   = JIT_CTX[17];
    iso.arr_live        = JIT_CTX[18];
    iso.elem_len        = JIT_CTX[20];
    iso.prom_free_head  = JIT_CTX[23];
    iso.prom_live       = JIT_CTX[24];
    iso.react_free_head = JIT_CTX[26];
    iso.micro_head      = JIT_CTX[28];
    iso.micro_tail      = JIT_CTX[29];
    iso.micro_count     = JIT_CTX[30];
    iso.async_free_head = JIT_CTX[32];
    iso.async_live      = JIT_CTX[33];
}

// Materialize native shadow frames 0..bdepth-1 into VM frame_base + real lexical envs for seamless bailout.
def nj_materialize_frames(iso: isolate.Isolate, top_env: long, bdepth: long) noalloc -> bool {
    let top_edepth = vm.run_paused_env_depth();
    let global_this = isolate.intr_get(iso, isolate.INTR_GLOBAL);
    if global_this == 0 { global_this = value.js_undef(); }
    for k in 0..bdepth {
        let fbase = k * 8;
        let ret_pc = NJ_FRAMES[fbase + 0];
        let ret_dst = NJ_FRAMES[fbase + 1];
        let callee_fid = NJ_FRAMES[fbase + 2];
        let call_pc = NJ_FRAMES[fbase + 4];
        let callee_parent_env = NJ_FRAMES[fbase + 7];

        // Allocate real heap lexical env for frame k+1 and copy virtual slots
        let e_new = isolate.alloc_env(iso, callee_parent_env);
        if e_new == 0 {
            // Release already materialized envs on OOM
            for j in 0..k { let _ = isolate.release_env(iso, NJ_MAT_ENVS[j]); }
            return false
        }
        NJ_MAT_ENVS[k] = e_new;
        let slot_off = (k + 1) * 64;
        let max_s = (callee_fid > 0 && callee_fid < NJ_MAX_FNS) ? NJ_FN_MAX_SLOT[callee_fid] : 63;
        for s in 0..max_s + 1 {
            isolate.env_set(iso, e_new, 0, s, NJ_ENV_SLOTS[slot_off + s]);
        }

        // Write VM frame metadata for caller frame k
        let meta = iso.frame_base + k * isolate.FRAME_META_STRIDE;
        let caller_env = k == 0 ? top_env : NJ_MAT_ENVS[k - 1];
        let caller_argc = k == 0 ? 0 : NJ_FRAMES[(k - 1) * 8 + 5];
        let caller_clo = k == 0 ? 0 : NJ_FRAMES[(k - 1) * 8 + 6];
        let caller_edepth = k == 0 ? top_edepth : 1;
        let caller_this = global_this;
        if caller_clo != 0 && (isolate.closure_flags(iso, caller_clo) & isolate.CLO_FLAG_STRICT) != 0 {
            caller_this = value.js_undef();
        }
        isolate.wr64(meta + 0, ret_pc);
        isolate.wr64(meta + 8, ret_dst);
        isolate.wr64(meta + 16, callee_fid);
        isolate.wr64(meta + 24, caller_env);
        isolate.wr64(meta + 32, call_pc);
        isolate.wr64(meta + 40, caller_argc);
        isolate.wr64(meta + 48, caller_this);
        isolate.wr64(meta + 56, caller_clo);
        isolate.wr64(meta + 64, caller_edepth);
        isolate.wr64(meta + 72, 0);
    }
    true
}

def run_jit(iso: isolate.Isolate) noalloc -> long {
    if !iso.jit_exec {
        iso.last_status = isolate.STATUS_ERR;
        return isolate.STATUS_ERR
    }
    if iso.jit_fallback || !NJ_COMPILED {
        return vm.run(iso)
    }
    vm.run_begin(iso);
    let st = vm.run_until(iso, NJ_START_PC, NJ_START_SKIP);
    if st == isolate.STATUS_PAUSED {
        iso.last_status = isolate.STATUS_OK;
        let env = vm.run_paused_env();
        let fuel = vm.run_get_fuel();
        for i in 0..8 { NJ_STATE[i] = 0; }
        NJ_STATE[5] = fuel;
        NJ_STATE[7] = env;
        NJ_ARGS[0] = iso.reg_base;
        NJ_ARGS[1] = fuel;
        NJ_ARGS[2] = env;
        NJ_ARGS[3] = ptr_addr(&NJ_STATE[0]);
        NJ_ARGS[4] = ptr_addr(&NJ_FRAMES[0]);
        NJ_ARGS[5] = 0;
        let _ = syscall(158, 4099, ptr_addr(&NJ_FSBUF[0]));
        let fs = NJ_FSBUF[0];
        let raw = os_call("y_os_lib_call", iso.jit_base + NJ_ENTRY_OFF, &NJ_ARGS[0], 5, fs);
        let status = (raw >> 32) & 0xffffffff;
        let bpc = raw & 0xffffffff;
        let bdepth = NJ_STATE[3];
        iso.jit_native_hits = iso.jit_native_hits + NJ_STATE[0];
        vm.run_set_fuel(NJ_STATE[5]);
        if status == isolate.STATUS_BAILOUT {
            iso.jit_bailouts++;
            iso.last_pc = bpc;
            iso.last_status = isolate.STATUS_OK;
            if bdepth <= 0 {
                st = vm.run_resume(iso, bpc, env);
            } else {
                if !nj_materialize_frames(iso, env, bdepth) {
                    iso.last_status = isolate.STATUS_OOM;
                    vm.record_loc(iso, bpc);
                    vm.run_abort(iso);
                    return isolate.STATUS_OOM
                }
                let last_env = NJ_MAT_ENVS[bdepth - 1];
                let last_f = (bdepth - 1) * 8;
                let last_argc = NJ_FRAMES[last_f + 5];
                let last_clo = NJ_FRAMES[last_f + 6];
                let last_this = isolate.intr_get(iso, isolate.INTR_GLOBAL);
                if last_this == 0 || (last_clo != 0 && (isolate.closure_flags(iso, last_clo) & isolate.CLO_FLAG_STRICT) != 0) {
                    last_this = value.js_undef();
                }
                st = vm.run_resume_multi(iso, bpc, bdepth, last_env, last_clo, last_argc, 1, last_this);
            }
        } else if status == isolate.STATUS_TIMEOUT {
            iso.last_status = isolate.STATUS_TIMEOUT;
            vm.record_loc(iso, bpc);
            vm.run_abort(iso);
            return isolate.STATUS_TIMEOUT
        } else if status == 0 {
            st = isolate.STATUS_OK;
        } else {
            iso.last_status = status;
            vm.record_loc(iso, bpc);
            vm.run_abort(iso);
            return status
        }
    }
    if st != isolate.STATUS_OK {
        iso.last_status = st;
        vm.run_abort(iso);
        return st
    }
    vm.run_finish(iso)
}
