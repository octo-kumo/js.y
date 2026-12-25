// src/lexer.y — Zero-alloc JavaScript lexer writing directly into iso.tok_slab.
//
// ============================================================================
// TOKEN CONTRACT (read this before consuming tokens from src/compiler.y)
// ============================================================================
//
// Token slots are unchanged: 32 bytes at tok_base + idx * TOK_STRIDE.
//   +0  hdr: kind (bits 0..15) | line (bits 16..39) | col (bits 40..63)
//   +8  start: byte offset into iso.src_base
//   +16 len:   byte length
//   +24 val:   payload (see below)
// Accessors: tok_kind, tok_line, tok_col, tok_start, tok_len, tok_val, tok_eq_str.
// line/col are 1-based; col counts source bytes (not Unicode code points).
// All token kinds are 16-bit and fit the existing header packing.
//
// Existing token constants keep their original numeric values 0..51.
// New token constants start at 52 and are all prefixed TK_ (see the export list
// and constants below). tokenize(iso) has the same signature and contract:
// it fills iso.tok_len with tokens terminated by TK_EOF and returns true, or
// sets iso.last_status = STATUS_SYNTAX_ERR (or STATUS_OOM when the token slab is
// full) plus iso.last_line / iso.last_col and returns false. No Y heap is used.
//
// Payload conventions:
//   TK_STR
//     start/len = raw string body BETWEEN the quotes (escapes retained, not
//     decoded); line/col = opening quote. val = 0. (Unchanged from Phase 1.)
//   TK_INT
//     start/len = full integer literal (including 0x/0b/0o prefix and '_'
//     separators); val = integer value as a wrapping 64-bit long. Decimal
//     integers are always TK_INT, even beyond 2^53; val wraps modulo 2^64.
//   TK_FLOAT
//     start/len = full literal (including '.', exponent, '_' separators);
//     val = IEEE-754 binary64 bit pattern (math.fbits) of a best-effort parse.
//     The raw span is authoritative: a parser needing exact decimal rounding
//     (or huge/tiny literals) must re-parse the raw bytes.
//   TK_BIGINT
//     start/len = full literal INCLUDING the trailing 'n' suffix; val = low 64
//     bits (mod 2^64) of the numeric value. Parser must re-parse raw bytes for
//     values that do not fit in 64 bits.
//   TK_PRIVATE  (#name)
//     start/len = identifier NAME AFTER '#' (the '#' is NOT included, so raw
//     span is directly usable as a property key); line/col = position of '#'.
//     val = 0.
//   TK_REGEX
//     start = byte offset of the opening '/'; len = whole literal
//     '/body/flags' including both slashes and all flags.
//     val = (body_len << 8) | flag_mask, where body_len is the byte length of
//     the pattern BETWEEN the slashes (start+1 .. start+1+body_len) and
//     flag_mask is a bitmask of REGEX_FLAG_* (low 8 bits). The flags' raw text
//     follows the closing slash at start+1+body_len+1 .. start+len.
//     Helpers: tok_regex_body_len(iso, idx), tok_regex_flags(iso, idx).
//   Punctuators / operators: start = first char, len = token width, val = 0.
//   Keywords / TK_IDENT: start/len = full word, val = 0.
//
// IdentifierName after '.' and '?.': the lexer emits TK_IDENT for any
// identifier-shaped word (including keyword spellings such as `catch`,
// `default`, `true`) when the previous token is TK_DOT or TK_OPTCHAIN, because
// in JavaScript only a property name is grammatically possible there. This
// keeps old compiler code on `Promise.catch(...)` / `obj.catch` working.
// Everywhere else keyword spellings are emitted as their keyword token.
// Helpers exported for parsers that accept IdentifierName keywords in other
// positions (object literal keys, method names, import/export specifiers):
//   tok_is_keyword_kind(kind)           true for any keyword token (incl.
//                                       TK_TRUE/TK_FALSE/TK_NULL/TK_UNDEF)
//   tok_is_ident_name_kind(kind)        TK_IDENT or any keyword token
//   tok_is_contextual_keyword_kind(kind) TK_LET/TK_STATIC/TK_GET/TK_SET/
//                                       TK_OF/TK_FROM/TK_AS/TK_ASYNC/TK_AWAIT/
//                                       TK_YIELD (usable as identifiers in
//                                       some JavaScript contexts)
//
// ----------------------------------------------------------------------------
// TEMPLATE LITERAL TOKEN STREAM CONTRACT
// ----------------------------------------------------------------------------
// A template literal is tokenized into segments. For every segment token:
//   tok_start/tok_len = RAW bytes of the text between the delimiters (escape
//                       sequences are retained verbatim; the parser decodes
//                       them). Newlines and the raw CRLF bytes are retained.
//   val = 0.
//   tok_line/tok_col  = position of the leading delimiter: the opening
//                       backtick for HEAD/NOSUB, the '}' for MIDDLE/TAIL.
//
//   `abc`            -> TK_TEMPLATE_NOSUB  (raw "abc")
//   `a${expr}b`      -> TK_TEMPLATE_HEAD   (raw "a")
//                       <tokens of expr>
//                       TK_TEMPLATE_TAIL   (raw "b")
//   `a${e1}b${e2}c`  -> TK_TEMPLATE_HEAD   (raw "a")
//                       <tokens of e1>
//                       TK_TEMPLATE_MIDDLE (raw "b")
//                       <tokens of e2>
//                       TK_TEMPLATE_TAIL   (raw "c")
//
// Important details for the parser:
//   * The '}' that closes a `${...}` is consumed by the lexer and is NOT
//     emitted as TK_RBRACE; instead the MIDDLE or TAIL token takes its place.
//     A template literal expression parser must therefore terminate the
//     expression at TK_TEMPLATE_MIDDLE or TK_TEMPLATE_TAIL (like TK_RBRACE).
//   * Empty raw chunks are emitted as zero-length tokens (e.g. `${x}` gives
//     TAIL with len 0; `` empty template gives NOSUB with len 0).
//   * Braces inside the embedded expression are tracked: object literals,
//     blocks, and arrow/function bodies inside ${...} work, and a '}' closes
//     the substitution only at brace depth 0. Strings, comments, regex
//     literals and nested templates inside the expression are skipped/tokenized
//     without affecting brace depth.
//   * Templates nest arbitrarily (up to TMPL_MAX = 128 active substitutions);
//     inner template tokens appear between the outer HEAD/MIDDLE and the next
//     outer MIDDLE/TAIL. Exceeding TMPL_MAX is a syntax error.
//   * An escaped backtick (\`) or escaped dollar (\${) stays raw text; a
//     backslash consumes the next character during raw scanning.
//   * EOF before a closing backtick is STATUS_SYNTAX_ERR at the opening
//     backtick's line/col.
//
// ----------------------------------------------------------------------------
// REGEX LITERAL CONTRACT AND HEURISTIC
// ----------------------------------------------------------------------------
// The lexer decides '/': comments (`//`, `/*`) are recognized first. Otherwise
// a regex literal is scanned when the PREVIOUS emitted token is in a
// "regex-allowed" position, i.e. not:
//   TK_IDENT, TK_INT, TK_FLOAT, TK_BIGINT, TK_STR, TK_REGEX,
//   TK_TEMPLATE_NOSUB, TK_TEMPLATE_TAIL,
//   TK_TRUE, TK_FALSE, TK_NULL, TK_UNDEF, TK_THIS, TK_SUPER,
//   TK_RPAREN, TK_RBRACKET, TK_PLUSPLUS, TK_MINUSMINUS, TK_PRIVATE
// All other previous tokens (start of file, operators, '(', '[', '{', ',',
// ';', ':', '?', '=>', keywords that introduce expressions, template
// HEAD/MIDDLE, and '}') allow a regex literal. '}' is treated as a block
// terminator (regex allowed) rather than the end of an object literal
// expression. Known heuristic limitations:
//   * after ')' division is assumed: `if (x) /re/.test(y)` is mislexed
//     (parenthesize or assign the regex first);
//   * after an identifier-looking contextual keyword used as a variable
//     (`of / 2`, `async / 2`), the keyword token is not in the value list, so
//     a regex is allowed and `/ 2 ...` may be mislexed as a regex literal;
//   * a '/' after an object literal `}` is treated as a regex start
//     (e.g. `let x = {a:1} / 2` needs parentheses);
//   * character classes use a single in-class flag (not a nesting depth), so
//     deeply nested `[[...]]` classes under the v flag are not tracked
//     specially; a raw '/' inside a nested class may close the literal early.
// Flags are scanned as identifier-part characters and validated: only
// d,g,i,m,s,u,v,y are accepted, duplicates are syntax errors, and u+v together
// is a syntax error. Regex bodies may not contain raw line terminators.
//
// ----------------------------------------------------------------------------
// OTHER LIMITATIONS (ASCII lexing scope)
// ----------------------------------------------------------------------------
//   * Identifiers accept ASCII [A-Za-z_$] + digits and any byte >= 0x80 as a
//     continuation/start surrogate for UTF-8 identifiers; Unicode ID_Start
//     validation and \uXXXX / \u{...} identifier escapes are not decoded.
//     Keywords are matched on raw ASCII bytes only.
//   * Strings and templates keep escapes raw for the parser; the lexer only
//     validates termination and line continuations, not escape validity.
//   * Comments: `//`, `/* ... *\/`; HTML-like comments are not recognized.
//     Unterminated block comments are syntax errors.
//   * Numeric literals: decimal ints/floats/exponents, 0x/0b/0o, '_'
//     separators (only between digits; rejected after a leading 0, after a
//     radix prefix, adjacent to '.', exponent, or suffix), and `n` BigInt
//     suffix on integer literals. Legacy octal `0123` is lexed as decimal 123.
//     Hex/binary/octal floats are not part of JavaScript. `1.toString()` is a
//     syntax error (use `1..toString()`), matching JavaScript.
//   * '#!' at the very start of the file (and a leading UTF-8 BOM) is skipped.
//   * No host heap allocation and no Y heap allocation occur in tokenize or any
//     helper: only module-level fixed arrays/scalars and iso slab reads/writes.
// ============================================================================

import isolate;
import std.math as math;

export {
    // Existing token constants (numeric values 0..51 UNCHANGED).
    TK_EOF, TK_INT, TK_IDENT, TK_STR,
    TK_LET, TK_CONST, TK_VAR, TK_IF, TK_ELSE, TK_WHILE, TK_FOR, TK_RETURN,
    TK_TRUE, TK_FALSE, TK_NULL, TK_UNDEF, TK_DEBUGGER, TK_FUNCTION, TK_NEW, TK_ASYNC, TK_AWAIT, TK_THROW,
    TK_PLUS, TK_MINUS, TK_STAR, TK_SLASH, TK_PERCENT,
    TK_EQ, TK_EQEQ, TK_NEQ, TK_LT, TK_LE, TK_GT, TK_GE,
    TK_ANDAND, TK_OROR, TK_BANG,
    TK_PLUSPLUS, TK_MINUSMINUS, TK_PLUSEQ, TK_MINUSEQ,
    TK_LPAREN, TK_RPAREN, TK_LBRACE, TK_RBRACE, TK_LBRACKET, TK_RBRACKET, TK_SEMI, TK_COMMA, TK_DOT, TK_COLON,

    // New keywords (52..79).
    TK_BREAK, TK_CASE, TK_CATCH, TK_CLASS, TK_CONTINUE, TK_DEFAULT, TK_DELETE, TK_DO,
    TK_EXPORT, TK_EXTENDS, TK_FINALLY, TK_FROM, TK_GET, TK_IMPORT, TK_IN, TK_INSTANCEOF,
    TK_OF, TK_SET, TK_STATIC, TK_SUPER, TK_SWITCH, TK_THIS, TK_TRY, TK_TYPEOF,
    TK_VOID, TK_WITH, TK_YIELD, TK_AS,

    // New operators / punctuators (80..108).
    TK_EQEQEQ, TK_NEQEQ, TK_URSHIFT, TK_URSHIFTEQ, TK_POW, TK_POWEQ,
    TK_NULLISH, TK_OPTCHAIN, TK_ANDANDEQ, TK_OROREQ, TK_NULLISHEQ,
    TK_ARROW, TK_ELLIPSIS, TK_AMP, TK_PIPE, TK_CARET, TK_TILDE,
    TK_LSHIFT, TK_RSHIFT, TK_LSHIFTEQ, TK_RSHIFTEQ,
    TK_STAREQ, TK_DIVEQ, TK_PERCENTEQ, TK_AMPEQ, TK_PIPEEQ, TK_CARETEQ,
    TK_QUESTION, TK_PRIVATE,

    // Literals, template segments, regex (110..116).
    TK_FLOAT, TK_BIGINT,
    TK_TEMPLATE_HEAD, TK_TEMPLATE_MIDDLE, TK_TEMPLATE_TAIL, TK_TEMPLATE_NOSUB,
    TK_REGEX,
    REGEX_FLAG_D, REGEX_FLAG_G, REGEX_FLAG_I, REGEX_FLAG_M,
    REGEX_FLAG_S, REGEX_FLAG_U, REGEX_FLAG_V, REGEX_FLAG_Y,

    // Existing accessors / entry point (signatures unchanged).
    tokenize, tok_kind, tok_line, tok_col, tok_start, tok_len, tok_val, tok_eq_str, tok_decoded_eq_str,
    // New accessors / helpers.
    tok_regex_body_len, tok_regex_flags,
    tok_is_keyword_kind, tok_is_ident_name_kind, tok_is_contextual_keyword_kind
};

// Existing token values 0..51 are preserved exactly.
const TK_EOF        = 0;
const TK_INT        = 1;
const TK_IDENT      = 2;
const TK_LET        = 3;
const TK_CONST      = 4;
const TK_VAR        = 5;
const TK_IF         = 6;
const TK_ELSE       = 7;
const TK_WHILE      = 8;
const TK_FOR        = 9;
const TK_RETURN     = 10;
const TK_TRUE       = 11;
const TK_FALSE      = 12;
const TK_NULL       = 13;
const TK_UNDEF      = 14;
const TK_DEBUGGER   = 15;
const TK_FUNCTION   = 16;
const TK_STR        = 17;
const TK_NEW        = 18;
const TK_ASYNC      = 19;
const TK_AWAIT      = 50;
const TK_THROW      = 51;

const TK_PLUS       = 20;
const TK_MINUS      = 21;
const TK_STAR       = 22;
const TK_SLASH      = 23;
const TK_PERCENT    = 24;
const TK_EQ         = 25;
const TK_EQEQ       = 26;
const TK_NEQ        = 27;
const TK_LT         = 28;
const TK_LE         = 29;
const TK_GT         = 30;
const TK_GE         = 31;
const TK_ANDAND     = 32;
const TK_OROR       = 33;
const TK_BANG       = 34;
const TK_PLUSPLUS   = 35;
const TK_MINUSMINUS = 36;
const TK_PLUSEQ     = 37;
const TK_MINUSEQ    = 38;

const TK_LPAREN     = 40;
const TK_RPAREN     = 41;
const TK_LBRACE     = 42;
const TK_RBRACE     = 43;
const TK_SEMI       = 44;
const TK_COMMA      = 45;
const TK_DOT        = 46;
const TK_COLON      = 47;
const TK_LBRACKET   = 48;
const TK_RBRACKET   = 49;

// New keywords 52..79.
const TK_BREAK      = 52;
const TK_CASE       = 53;
const TK_CATCH      = 54;
const TK_CLASS      = 55;
const TK_CONTINUE   = 56;
const TK_DEFAULT    = 57;
const TK_DELETE     = 58;
const TK_DO         = 59;
const TK_EXPORT     = 60;
const TK_EXTENDS    = 61;
const TK_FINALLY    = 62;
const TK_FROM       = 63;
const TK_GET        = 64;
const TK_IMPORT     = 65;
const TK_IN         = 66;
const TK_INSTANCEOF = 67;
const TK_OF         = 68;
const TK_SET        = 69;
const TK_STATIC     = 70;
const TK_SUPER      = 71;
const TK_SWITCH     = 72;
const TK_THIS       = 73;
const TK_TRY        = 74;
const TK_TYPEOF     = 75;
const TK_VOID       = 76;
const TK_WITH       = 77;
const TK_YIELD      = 78;
const TK_AS         = 79;

// New operators / punctuators 80..108.
const TK_EQEQEQ     = 80;   // ===
const TK_NEQEQ      = 81;   // !==
const TK_URSHIFT    = 82;   // >>>
const TK_URSHIFTEQ  = 83;   // >>>=
const TK_POW        = 84;   // **
const TK_POWEQ      = 85;   // **=
const TK_NULLISH    = 86;   // ??
const TK_OPTCHAIN   = 87;   // ?.
const TK_ANDANDEQ   = 88;   // &&=
const TK_OROREQ     = 89;   // ||=
const TK_NULLISHEQ  = 90;   // ??=
const TK_ARROW      = 91;   // =>
const TK_ELLIPSIS   = 92;   // ...
const TK_AMP        = 93;   // &
const TK_PIPE       = 94;   // |
const TK_CARET      = 95;   // ^
const TK_TILDE      = 96;   // ~
const TK_LSHIFT     = 97;   // <<
const TK_RSHIFT     = 98;   // >>
const TK_LSHIFTEQ   = 99;   // <<=
const TK_RSHIFTEQ   = 100;  // >>=
const TK_STAREQ     = 101;  // *=
const TK_DIVEQ      = 102;  // /=
const TK_PERCENTEQ  = 103;  // %=
const TK_AMPEQ      = 104;  // &=
const TK_PIPEEQ     = 105;  // |=
const TK_CARETEQ    = 106;  // ^=
const TK_QUESTION   = 107;  // ?
const TK_PRIVATE    = 108;  // #name  (span = name only, without '#')

// Literals / template segments / regex 110..116.
const TK_FLOAT          = 110;
const TK_BIGINT         = 111;
const TK_TEMPLATE_HEAD  = 112; // `raw${
const TK_TEMPLATE_MIDDLE = 113; // }raw${
const TK_TEMPLATE_TAIL  = 114; // }raw`
const TK_TEMPLATE_NOSUB = 115; // `raw`
const TK_REGEX          = 116;

// Regex flag bitmask (stored in the low 8 bits of TK_REGEX tok_val).
const REGEX_FLAG_D = 1;
const REGEX_FLAG_G = 2;
const REGEX_FLAG_I = 4;
const REGEX_FLAG_M = 8;
const REGEX_FLAG_S = 16;
const REGEX_FLAG_U = 32;
const REGEX_FLAG_V = 64;
const REGEX_FLAG_Y = 128;

// Template substitution nesting limit (fixed static stack, no heap).
const TMPL_MAX = 128;

// ASCII character codes used by the scanner.
const CH_TAB    = 9;
const CH_LF     = 10;
const CH_VT     = 11;
const CH_FF     = 12;
const CH_CR     = 13;
const CH_SPACE  = 32;
const CH_BANG   = 33;
const CH_DQUOTE = 34;
const CH_HASH   = 35;
const CH_DOLLAR = 36;
const CH_PERCENT = 37;
const CH_AMP    = 38;
const CH_SQUOTE = 39;
const CH_LPAREN = 40;
const CH_RPAREN = 41;
const CH_STAR   = 42;
const CH_PLUS   = 43;
const CH_COMMA  = 44;
const CH_MINUS  = 45;
const CH_DOT    = 46;
const CH_SLASH  = 47;
const CH_ZERO   = 48;
const CH_COLON  = 58;
const CH_SEMI   = 59;
const CH_LT     = 60;
const CH_EQ     = 61;
const CH_GT     = 62;
const CH_QMARK  = 63;
const CH_UNDER  = 95;
const CH_BACKTICK = 96;
const CH_TILDE  = 126;
const CH_LBRACE = 123;
const CH_RBRACE = 125;
const CH_LBRACKET = 91;
const CH_RBRACKET = 93;
const CH_BACKSLASH = 92;

// ----------------------------------------------------------------------------
// Module-level lexer state (static storage; reset at the start of tokenize).
// The lexer is not re-entrant and not thread-safe; tokenize() resets all state
// on entry and processes one isolate synchronously.
// ----------------------------------------------------------------------------
let L_SRC = 0;          // iso.src_base
let L_N = 0;            // iso.src_len
let L_I = 0;            // current byte offset
let L_LINE = 1;         // current line (1-based)
let L_COL = 1;          // current column (1-based, byte counted)
let LX_PREV = -1;       // previous emitted token kind (for regex heuristic)

// Active template substitution stack: entries [0 .. TMPL_DEPTH-1].
// TMPL_BRACE tracks '{'/'}' nesting inside the current ${...} expression.
let TMPL_DEPTH = 0;
let TMPL_BRACE: [long; 128] = [0; 128];
let TMPL_OPEN_LINE: [long; 128] = [1; 128];
let TMPL_OPEN_COL: [long; 128] = [1; 128];

// ----------------------------------------------------------------------------
// Token accessors (signatures and semantics unchanged from Phase 1).
// ----------------------------------------------------------------------------
def tok_kind(iso: isolate.Isolate, idx: long) noalloc -> long {
    isolate.rd64(iso.tok_base + idx * isolate.TOK_STRIDE) & 0xffff
}
def tok_line(iso: isolate.Isolate, idx: long) noalloc -> long {
    (isolate.rd64(iso.tok_base + idx * isolate.TOK_STRIDE) >> 16) & 0xffffff
}
def tok_col(iso: isolate.Isolate, idx: long) noalloc -> long {
    (isolate.rd64(iso.tok_base + idx * isolate.TOK_STRIDE) >> 40) & 0xffffff
}
def tok_start(iso: isolate.Isolate, idx: long) noalloc -> long {
    isolate.rd64(iso.tok_base + idx * isolate.TOK_STRIDE + 8)
}
def tok_len(iso: isolate.Isolate, idx: long) noalloc -> long {
    isolate.rd64(iso.tok_base + idx * isolate.TOK_STRIDE + 16)
}
def tok_val(iso: isolate.Isolate, idx: long) noalloc -> long {
    isolate.rd64(iso.tok_base + idx * isolate.TOK_STRIDE + 24)
}

def tok_eq_str(iso: isolate.Isolate, start: long, n: long, s: str) noalloc -> bool {
    if n != len(s) { return false }
    for i in 0..n {
        if isolate.rd8(iso.src_base + start + i) != (s[i] as long) { return false }
    }
    true
}

def tok_decoded_eq_str(iso: isolate.Isolate, start: long, n: long, s: str) noalloc -> bool {
    let i = 0;
    let si = 0;
    let slen = len(s);
    while i < n {
        if si >= slen { return false }
        let c = isolate.rd8(iso.src_base + start + i);
        let cp = c;
        if c == 92 && i + 1 < n && isolate.rd8(iso.src_base + start + i + 1) == 117 {
            cp = 0;
            if i + 2 < n && isolate.rd8(iso.src_base + start + i + 2) == 123 {
                let j = i + 3;
                while j < n && isolate.rd8(iso.src_base + start + j) != 125 {
                    cp = cp * 16 + hex_val(isolate.rd8(iso.src_base + start + j));
                    j++;
                }
                i = j + 1;
            } else if i + 5 < n {
                for k in 0..4 {
                    cp = cp * 16 + hex_val(isolate.rd8(iso.src_base + start + i + 2 + k));
                }
                i += 6;
            } else {
                return false
            }
        } else {
            i++;
        }
        if cp != (s[si] as long) { return false }
        si++;
    }
    si == slen
}

// Regex payload helpers: TK_REGEX val = (body_len << 8) | flag_mask.
def tok_regex_body_len(iso: isolate.Isolate, idx: long) noalloc -> long {
    (tok_val(iso, idx) >> 8) & 0x00ffffffffffffff
}
def tok_regex_flags(iso: isolate.Isolate, idx: long) noalloc -> long {
    tok_val(iso, idx) & 0xff
}

// Token-kind classification helpers for parsers accepting IdentifierName
// keywords (object literal keys, methods, after dot, import/export specifiers).
// Keyword kinds: every identifier-shaped token classified as a keyword (also
// includes true/false/null/undefined; excludes TK_IDENT).
def tok_is_keyword_kind(kind: long) noalloc -> bool {
    if kind == TK_IDENT || kind == TK_EOF { return false }
    if kind == TK_LET || kind == TK_CONST || kind == TK_VAR { return true }
    if kind == TK_IF || kind == TK_ELSE || kind == TK_WHILE || kind == TK_FOR || kind == TK_RETURN { return true }
    if kind == TK_TRUE || kind == TK_FALSE || kind == TK_NULL || kind == TK_UNDEF { return true }
    if kind == TK_DEBUGGER || kind == TK_FUNCTION || kind == TK_NEW || kind == TK_ASYNC || kind == TK_AWAIT || kind == TK_THROW { return true }
    if kind == TK_BREAK || kind == TK_CASE || kind == TK_CATCH || kind == TK_CLASS || kind == TK_CONTINUE { return true }
    if kind == TK_DEFAULT || kind == TK_DELETE || kind == TK_DO || kind == TK_EXPORT || kind == TK_EXTENDS { return true }
    if kind == TK_FINALLY || kind == TK_FROM || kind == TK_GET || kind == TK_IMPORT || kind == TK_IN { return true }
    if kind == TK_INSTANCEOF || kind == TK_OF || kind == TK_SET || kind == TK_STATIC || kind == TK_SUPER { return true }
    if kind == TK_SWITCH || kind == TK_THIS || kind == TK_TRY || kind == TK_TYPEOF || kind == TK_VOID { return true }
    if kind == TK_WITH || kind == TK_YIELD || kind == TK_AS { return true }
    false
}

// TK_IDENT or any keyword token: legal in IdentifierName positions.
def tok_is_ident_name_kind(kind: long) noalloc -> bool {
    kind == TK_IDENT || tok_is_keyword_kind(kind)
}

// Contextual keywords that JavaScript permits as identifiers in some positions.
def tok_is_contextual_keyword_kind(kind: long) noalloc -> bool {
    if kind == TK_LET || kind == TK_STATIC || kind == TK_GET || kind == TK_SET { return true }
    if kind == TK_OF || kind == TK_FROM || kind == TK_AS { return true }
    if kind == TK_ASYNC || kind == TK_AWAIT || kind == TK_YIELD { return true }
    false
}

// Internal token emitter. Appends one 32-byte slot; updates LX_PREV on success.
def push_tok(iso: isolate.Isolate, kind: long, line: long, col: long, start: long, n: long, val: long) noalloc -> bool {
    if iso.tok_len >= isolate.TOK_CAP {
        iso.last_status = isolate.STATUS_OOM;
        return false
    }
    let p = iso.tok_base + iso.tok_len * isolate.TOK_STRIDE;
    let hdr = (kind & 0xffff) | ((line & 0xffffff) << 16) | ((col & 0xffffff) << 40);
    isolate.wr64(p + 0, hdr);
    isolate.wr64(p + 8, start);
    isolate.wr64(p + 16, n);
    isolate.wr64(p + 24, val);
    iso.tok_len++;
    LX_PREV = kind;
    true
}

def fail_syntax(iso: isolate.Isolate, line: long, col: long) noalloc -> bool {
    iso.last_status = isolate.STATUS_SYNTAX_ERR;
    iso.last_line = line;
    iso.last_col = col;
    false
}

// ----------------------------------------------------------------------------
// Character helpers.
// ----------------------------------------------------------------------------
def is_alpha(c: long) noalloc -> bool {
    (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95 || c == 36
}
def is_digit(c: long) noalloc -> bool { c >= 48 && c <= 57 }
def is_hex(c: long) noalloc -> bool {
    is_digit(c) || (c >= 65 && c <= 70) || (c >= 97 && c <= 102)
}
def hex_val(c: long) noalloc -> long {
    if c >= 48 && c <= 57 { return c - 48 }
    if c >= 65 && c <= 70 { return c - 55 }
    c - 87
}

// Identifier bytes: ASCII [A-Za-z_$] or any non-ASCII byte (UTF-8 surrogate;
// no Unicode category validation in this zero-alloc lexer).
def is_ident_start(c: long) noalloc -> bool {
    is_alpha(c) || c >= 128
}
def is_ident_part(c: long) noalloc -> bool {
    is_ident_start(c) || is_digit(c)
}

// Value of a digit byte in any base (0..15), or -1.
def digit_val(c: long) noalloc -> long {
    if c >= 48 && c <= 57 { return c - 48 }
    if c >= 65 && c <= 70 { return c - 55 }
    if c >= 97 && c <= 102 { return c - 87 }
    return -1
}

// Peek offset bytes ahead of current cursor (0 at/after EOF).
def peek(off: long) noalloc -> long {
    if L_I + off >= L_N { return 0 }
    isolate.rd8(L_SRC + L_I + off)
}

// Advance over n non-newline bytes.
def adv(n: long) noalloc -> void {
    L_I += n;
    L_COL += n;
}

// ----------------------------------------------------------------------------
// Keyword classification (all ES6–ES2025 keywords requested + existing ones).
// IdentifierName after '.' / '?.' is handled by the caller: scan_ident forces
// TK_IDENT there so keyword spellings work as property names.
// ----------------------------------------------------------------------------
def classify_ident(iso: isolate.Isolate, start: long, n: long) noalloc -> long {
    if tok_eq_str(iso, start, n, "let") { return TK_LET }
    if tok_eq_str(iso, start, n, "const") { return TK_CONST }
    if tok_eq_str(iso, start, n, "var") { return TK_VAR }
    if tok_eq_str(iso, start, n, "if") { return TK_IF }
    if tok_eq_str(iso, start, n, "else") { return TK_ELSE }
    if tok_eq_str(iso, start, n, "while") { return TK_WHILE }
    if tok_eq_str(iso, start, n, "for") { return TK_FOR }
    if tok_eq_str(iso, start, n, "return") { return TK_RETURN }
    if tok_eq_str(iso, start, n, "true") { return TK_TRUE }
    if tok_eq_str(iso, start, n, "false") { return TK_FALSE }
    if tok_eq_str(iso, start, n, "null") { return TK_NULL }
    if tok_eq_str(iso, start, n, "undefined") { return TK_UNDEF }
    if tok_eq_str(iso, start, n, "debugger") { return TK_DEBUGGER }
    if tok_eq_str(iso, start, n, "function") { return TK_FUNCTION }
    if tok_eq_str(iso, start, n, "new") { return TK_NEW }
    if tok_eq_str(iso, start, n, "async") { return TK_ASYNC }
    if tok_eq_str(iso, start, n, "await") { return TK_AWAIT }
    if tok_eq_str(iso, start, n, "throw") { return TK_THROW }
    if tok_eq_str(iso, start, n, "break") { return TK_BREAK }
    if tok_eq_str(iso, start, n, "case") { return TK_CASE }
    if tok_eq_str(iso, start, n, "catch") { return TK_CATCH }
    if tok_eq_str(iso, start, n, "class") { return TK_CLASS }
    if tok_eq_str(iso, start, n, "continue") { return TK_CONTINUE }
    if tok_eq_str(iso, start, n, "default") { return TK_DEFAULT }
    if tok_eq_str(iso, start, n, "delete") { return TK_DELETE }
    if tok_eq_str(iso, start, n, "do") { return TK_DO }
    if tok_eq_str(iso, start, n, "export") { return TK_EXPORT }
    if tok_eq_str(iso, start, n, "extends") { return TK_EXTENDS }
    if tok_eq_str(iso, start, n, "finally") { return TK_FINALLY }
    if tok_eq_str(iso, start, n, "from") { return TK_FROM }
    if tok_eq_str(iso, start, n, "get") { return TK_GET }
    if tok_eq_str(iso, start, n, "import") { return TK_IMPORT }
    if tok_eq_str(iso, start, n, "in") { return TK_IN }
    if tok_eq_str(iso, start, n, "instanceof") { return TK_INSTANCEOF }
    if tok_eq_str(iso, start, n, "of") { return TK_OF }
    if tok_eq_str(iso, start, n, "set") { return TK_SET }
    if tok_eq_str(iso, start, n, "static") { return TK_STATIC }
    if tok_eq_str(iso, start, n, "super") { return TK_SUPER }
    if tok_eq_str(iso, start, n, "switch") { return TK_SWITCH }
    if tok_eq_str(iso, start, n, "this") { return TK_THIS }
    if tok_eq_str(iso, start, n, "try") { return TK_TRY }
    if tok_eq_str(iso, start, n, "typeof") { return TK_TYPEOF }
    if tok_eq_str(iso, start, n, "void") { return TK_VOID }
    if tok_eq_str(iso, start, n, "with") { return TK_WITH }
    if tok_eq_str(iso, start, n, "yield") { return TK_YIELD }
    if tok_eq_str(iso, start, n, "as") { return TK_AS }
    TK_IDENT
}

// Scan an identifier starting at L_I. If the previous token was '.' or '?.',
// keyword spellings are emitted as TK_IDENT (IdentifierName / property name).
def scan_ident_uescape(iso: isolate.Isolate, is_start: bool) noalloc -> bool {
    let sl = L_LINE;
    let sc = L_COL;
    if L_I + 1 >= L_N || isolate.rd8(L_SRC + L_I) != 92 || isolate.rd8(L_SRC + L_I + 1) != 117 {
        return fail_syntax(iso, sl, sc)
    }
    let cp = 0;
    let step = 0;
    if L_I + 2 < L_N && isolate.rd8(L_SRC + L_I + 2) == 123 {
        let j = L_I + 3;
        let cnt = 0;
        while j < L_N && isolate.rd8(L_SRC + j) != 125 {
            let hc = isolate.rd8(L_SRC + j);
            if !is_hex(hc) { return fail_syntax(iso, sl, sc) }
            cp = cp * 16 + hex_val(hc);
            if cp > 0x10ffff { return fail_syntax(iso, sl, sc) }
            j++; cnt++;
        }
        if cnt < 1 || j >= L_N || isolate.rd8(L_SRC + j) != 125 { return fail_syntax(iso, sl, sc) }
        step = (j + 1) - L_I;
    } else {
        if L_I + 5 >= L_N { return fail_syntax(iso, sl, sc) }
        for k in 0..4 {
            let hc = isolate.rd8(L_SRC + L_I + 2 + k);
            if !is_hex(hc) { return fail_syntax(iso, sl, sc) }
            cp = cp * 16 + hex_val(hc);
        }
        step = 6;
    }
    if cp < 128 {
        if is_start {
            if !is_ident_start(cp) { return fail_syntax(iso, sl, sc) }
        } else {
            if !is_ident_part(cp) { return fail_syntax(iso, sl, sc) }
        }
    }
    L_I += step;
    L_COL += step;
    true
}

def scan_ident(iso: isolate.Isolate) noalloc -> bool {
    let start = L_I;
    let sl = L_LINE;
    let sc = L_COL;
    let has_escape = false;
    if isolate.rd8(L_SRC + L_I) == 92 {
        if !scan_ident_uescape(iso, true) { return false }
        has_escape = true;
    } else {
        L_I++; L_COL++;
    }
    while L_I < L_N {
        let ch = isolate.rd8(L_SRC + L_I);
        if ch == 92 && L_I + 1 < L_N && isolate.rd8(L_SRC + L_I + 1) == 117 {
            if !scan_ident_uescape(iso, false) { return false }
            has_escape = true;
        } else if is_ident_part(ch) {
            L_I++; L_COL++;
        } else {
            break
        }
    }
    let n = L_I - start;
    let kind = has_escape ? TK_IDENT : classify_ident(iso, start, n);
    if LX_PREV == TK_DOT || LX_PREV == TK_OPTCHAIN {
        kind = TK_IDENT;
    }
    push_tok(iso, kind, sl, sc, start, n, has_escape ? 1 : 0)
}

// Scan a private identifier '#name'. Token span excludes '#', so start/len
// point at the name; line/col point at the '#'.
def scan_private(iso: isolate.Isolate) noalloc -> bool {
    let sl = L_LINE;
    let sc = L_COL;
    L_I++; L_COL++; // '#'
    let name_start = L_I;
    L_I++; L_COL++; // first identifier byte (caller checked is_ident_start)
    while L_I < L_N && is_ident_part(isolate.rd8(L_SRC + L_I)) {
        L_I++; L_COL++;
    }
    push_tok(iso, TK_PRIVATE, sl, sc, name_start, L_I - name_start, 0)
}

// ----------------------------------------------------------------------------
// Comments.
// ----------------------------------------------------------------------------
def skip_line_comment() noalloc -> void {
    // cursor at "//"
    L_I += 2; L_COL += 2;
    while L_I < L_N {
        let ch = isolate.rd8(L_SRC + L_I);
        if ch == CH_LF || ch == CH_CR { break }
        L_I++; L_COL++;
    }
}

def skip_block_comment(iso: isolate.Isolate) noalloc -> bool {
    let sl = L_LINE;
    let sc = L_COL;
    L_I += 2; L_COL += 2; // "/*"
    while L_I < L_N {
        let ch = isolate.rd8(L_SRC + L_I);
        if ch == CH_STAR && L_I + 1 < L_N && isolate.rd8(L_SRC + L_I + 1) == CH_SLASH {
            L_I += 2; L_COL += 2;
            return true
        }
        if ch == CH_LF {
            L_I++; L_LINE++; L_COL = 1;
            continue;
        }
        if ch == CH_CR {
            L_I++;
            if L_I < L_N && isolate.rd8(L_SRC + L_I) == CH_LF { L_I++; }
            L_LINE++; L_COL = 1;
            continue;
        }
        L_I++; L_COL++;
    }
    fail_syntax(iso, sl, sc)
}

// ----------------------------------------------------------------------------
// String literal ("..." or '...').
// Raw body span excludes quotes; escapes are kept raw for the parser.
// ----------------------------------------------------------------------------
def scan_string(iso: isolate.Isolate, quote: long) noalloc -> bool {
    let sl = L_LINE;
    let sc = L_COL;
    L_I++; L_COL++; // opening quote
    let body_start = L_I;
    while L_I < L_N {
        let ch = isolate.rd8(L_SRC + L_I);
        if ch == quote {
            let body_len = L_I - body_start;
            L_I++; L_COL++;
            return push_tok(iso, TK_STR, sl, sc, body_start, body_len, 0)
        }
        if ch == CH_BACKSLASH {
            L_I++; L_COL++;
            if L_I >= L_N { break }
            let e = isolate.rd8(L_SRC + L_I);
            if e == CH_LF { L_I++; L_LINE++; L_COL = 1; continue; }
            if e == CH_CR {
                L_I++;
                if L_I < L_N && isolate.rd8(L_SRC + L_I) == CH_LF { L_I++; }
                L_LINE++; L_COL = 1;
                continue;
            }
            L_I++; L_COL++;
            continue;
        }
        if ch == CH_LF || ch == CH_CR { break }
        L_I++; L_COL++;
    }
    fail_syntax(iso, sl, sc)
}

// ----------------------------------------------------------------------------
// Template literal chunks.
// Scans raw content from L_I until an unescaped '`' or "${". Emits one token:
//   kind_close for '`'  (NOSUB or TAIL), kind_sub for "${" (HEAD or MIDDLE).
// Returns:  0 = closed with backtick (token emitted)
//           1 = ended with "${" (token emitted)
//          -1 = EOF before delimiter (no token; caller reports syntax error)
//          -2 = token slab full (STATUS_OOM already set by push_tok)
// Token start/len = raw content span; line/col passed in by caller (leading
// delimiter position). Cursor is left after the delimiter on 0/1.
// ----------------------------------------------------------------------------
def scan_template_chunk(iso: isolate.Isolate, tok_line: long, tok_col: long, kind_close: long, kind_sub: long) noalloc -> long {
    let body_start = L_I;
    while L_I < L_N {
        let ch = isolate.rd8(L_SRC + L_I);
        if ch == CH_BACKTICK {
            let body_len = L_I - body_start;
            L_I++; L_COL++;
            if !push_tok(iso, kind_close, tok_line, tok_col, body_start, body_len, 0) { return -2 }
            return 0
        }
        if ch == CH_DOLLAR && L_I + 1 < L_N && isolate.rd8(L_SRC + L_I + 1) == CH_LBRACE {
            let body_len = L_I - body_start;
            L_I += 2; L_COL += 2; // "${"
            if !push_tok(iso, kind_sub, tok_line, tok_col, body_start, body_len, 0) { return -2 }
            return 1
        }
        if ch == CH_BACKSLASH {
            L_I++; L_COL++;
            if L_I >= L_N { break }
            let e = isolate.rd8(L_SRC + L_I);
            if e == CH_LF { L_I++; L_LINE++; L_COL = 1; continue; }
            if e == CH_CR {
                L_I++;
                if L_I < L_N && isolate.rd8(L_SRC + L_I) == CH_LF { L_I++; }
                L_LINE++; L_COL = 1;
                continue;
            }
            L_I++; L_COL++;
            continue;
        }
        if ch == CH_LF { L_I++; L_LINE++; L_COL = 1; continue; }
        if ch == CH_CR {
            L_I++;
            if L_I < L_N && isolate.rd8(L_SRC + L_I) == CH_LF { L_I++; }
            L_LINE++; L_COL = 1;
            continue;
        }
        L_I++; L_COL++;
    }
    return -1
}

// Called with cursor at the opening '`'.
def scan_template_start(iso: isolate.Isolate) noalloc -> bool {
    let open_line = L_LINE;
    let open_col = L_COL;
    L_I++; L_COL++; // consume '`'
    let r = scan_template_chunk(iso, open_line, open_col, TK_TEMPLATE_NOSUB, TK_TEMPLATE_HEAD);
    if r == -1 { return fail_syntax(iso, open_line, open_col) }
    if r == -2 { return false }
    if r == 1 {
        if TMPL_DEPTH >= TMPL_MAX {
            return fail_syntax(iso, open_line, open_col)
        }
        TMPL_BRACE[TMPL_DEPTH] = 0;
        TMPL_OPEN_LINE[TMPL_DEPTH] = open_line;
        TMPL_OPEN_COL[TMPL_DEPTH] = open_col;
        TMPL_DEPTH++;
    }
    true
}

// Called with cursor at '}' when TMPL_DEPTH > 0 and top brace depth == 0.
// Consumes '}' and scans the next raw chunk, emitting MIDDLE or TAIL.
def scan_template_continuation(iso: isolate.Isolate) noalloc -> bool {
    let brace_line = L_LINE;
    let brace_col = L_COL;
    let open_line = TMPL_OPEN_LINE[TMPL_DEPTH - 1];
    let open_col = TMPL_OPEN_COL[TMPL_DEPTH - 1];
    L_I++; L_COL++; // consume '}'
    let r = scan_template_chunk(iso, brace_line, brace_col, TK_TEMPLATE_TAIL, TK_TEMPLATE_MIDDLE);
    if r == -1 { return fail_syntax(iso, open_line, open_col) }
    if r == -2 { return false }
    if r == 0 {
        TMPL_DEPTH--;
    } else {
        TMPL_BRACE[TMPL_DEPTH - 1] = 0;
    }
    true
}

// ----------------------------------------------------------------------------
// Numeric literals.
// ----------------------------------------------------------------------------

// Scan a run of digits/separators at L_I in the given base.
// Returns the number of digits consumed, or -1 for a malformed separator
// (separator at start/end/consecutive, or separator not followed by a digit).
def scan_digits(base: long) noalloc -> long {
    let count = 0;
    let last_sep = false;
    while L_I < L_N {
        let ch = isolate.rd8(L_SRC + L_I);
        if ch == CH_UNDER {
            if count == 0 || last_sep { return -1 }
            last_sep = true;
            L_I++; L_COL++;
            continue;
        }
        let d = digit_val(ch);
        if d < 0 || d >= base { break }
        count++;
        last_sep = false;
        L_I++; L_COL++;
    }
    if last_sep { return -1 }
    count
}

// Scan a decimal exponent ('e'/'E' [+-]? digits) at L_I. Cursor at e/E.
def scan_exponent(iso: isolate.Isolate, sl: long, sc: long) noalloc -> bool {
    L_I++; L_COL++; // e/E
    if L_I < L_N {
        let sg = isolate.rd8(L_SRC + L_I);
        if sg == CH_PLUS || sg == CH_MINUS { L_I++; L_COL++; }
    }
    let ec = scan_digits(10);
    if ec <= 0 { return fail_syntax(iso, sl, sc) }
    true
}

// Wrapping 64-bit integer value from a raw literal slice (skips non-digits of
// base, underscores, radix prefix letters 0x/0b/0o and trailing 'n').
def wrap_mul_add(v: long, base: long, d: long) noalloc -> long {
    // Exact modulo-2^64 multiply-add using 32-bit halves (no signed overflow trap).
    let lo = v & 0xffffffff;
    let hi = (v >> 32) & 0xffffffff;
    let plo = lo * base + d;
    let carry = plo >> 32;
    let low = plo & 0xffffffff;
    let high = (hi * base + carry) & 0xffffffff;
    (high << 32) | low
}

def parse_int_raw(start: long, len: long, base: long) noalloc -> long {
    let v = 0;
    let end = start + len;
    let i = start;
    while i < end {
        let d = digit_val(isolate.rd8(L_SRC + i));
        if d >= 0 && d < base {
            v = wrap_mul_add(v, base, d);
        }
        i++;
    }
    v
}

// Best-effort decimal float parse -> IEEE-754 binary64 bit pattern.
// Up to 18 significant decimal digits are accumulated exactly in a long, then
// converted to float once and scaled by a single power of ten; this gives
// correctly rounded results for the common literal shapes (e.g. 0.1, 3.14,
// 1.5e-2) without heap allocation. The raw span remains authoritative for
// exact parsing in the compiler.
def parse_float_bits(start: long, len: long) noalloc -> long {
    let sig = 0;
    let count = 0;
    let frac = 0;
    let e10 = 0;
    let seen_dot = false;
    let started = false;
    let exp_parsed = 0;
    let i = start;
    let end = start + len;
    while i < end {
        let ch = isolate.rd8(L_SRC + i);
        if ch == CH_UNDER { i++; continue; }
        if ch == CH_DOT {
            seen_dot = true;
            i++;
            continue;
        }
        if ch == 101 || ch == 69 { // e/E
            i++;
            let neg = false;
            if i < end {
                let sg = isolate.rd8(L_SRC + i);
                if sg == CH_PLUS { i++; }
                else if sg == CH_MINUS { neg = true; i++; }
            }
            let ev = 0;
            while i < end {
                let ec = isolate.rd8(L_SRC + i);
                if ec == CH_UNDER { i++; continue; }
                if ev < 100000 {
                    ev = ev * 10 + (ec - CH_ZERO);
                }
                i++;
            }
            exp_parsed = neg ? -ev : ev;
            break;
        }
        let d = ch - CH_ZERO;
        if seen_dot {
            if count < 18 {
                frac++;
                if started || d != 0 {
                    started = true;
                    sig = sig * 10 + d;
                    count++;
                }
            }
            // Fractional digits beyond 18 significant digits are lower-order
            // than binary64 precision: ignore them.
        } else {
            if !started && d == 0 {
                // Leading integer zero: no significance, no exponent change.
            } else if count < 18 {
                started = true;
                sig = sig * 10 + d;
                count++;
            } else {
                // Dropped integer digit: compensate magnitude.
                e10++;
            }
        }
        i++;
    }
    if sig == 0 { return math.fbits(0.0) }
    let total_exp = exp_parsed + e10 - frac;
    if total_exp > 400 { return math.fbits(1.0 / 0.0) }
    if total_exp < -400 { return math.fbits(0.0) }
    let m = sig as float;
    if total_exp > 0 {
        if total_exp <= 308 {
            let scale = 1.0;
            let k = total_exp;
            while k > 0 { scale = scale * 10.0; k--; }
            m = m * scale;
        } else {
            let k = total_exp;
            while k > 0 { m = m * 10.0; k--; }
        }
    } else if total_exp < 0 {
        if total_exp >= -308 {
            let scale = 1.0;
            let k = -total_exp;
            while k > 0 { scale = scale * 10.0; k--; }
            m = m / scale;
        } else {
            let k = -total_exp;
            while k > 0 { m = m / 10.0; k--; }
        }
    }
    math.fbits(m)
}

// Scan a numeric literal starting at L_I. leading_dot is true for ".5" where
// the caller already verified L_I is '.' and L_I+1 is a digit.
def scan_number(iso: isolate.Isolate, leading_dot: bool) noalloc -> bool {
    let start = L_I;
    let sl = L_LINE;
    let sc = L_COL;
    let is_float = false;
    let is_bigint = false;

    if leading_dot {
        is_float = true;
        L_I++; L_COL++; // '.'
        let fc = scan_digits(10);
        if fc <= 0 { return fail_syntax(iso, sl, sc) }
        if L_I < L_N {
            let ec = isolate.rd8(L_SRC + L_I);
            if ec == 101 || ec == 69 {
                if !scan_exponent(iso, sl, sc) { return false }
            }
        }
    } else {
        let c0 = isolate.rd8(L_SRC + L_I);
        let base = 10;
        let use_radix = false;
        let radix = 10;
        if c0 == CH_ZERO && L_I + 1 < L_N {
            let c1 = isolate.rd8(L_SRC + L_I + 1);
            if c1 == 120 || c1 == 88 { radix = 16; use_radix = true; }
            else if c1 == 98 || c1 == 66 { radix = 2; use_radix = true; }
            else if c1 == 111 || c1 == 79 { radix = 8; use_radix = true; }
        }
        if use_radix {
            L_I += 2; L_COL += 2;
            let dc = scan_digits(radix);
            if dc <= 0 { return fail_syntax(iso, sl, sc) }
            if L_I < L_N && isolate.rd8(L_SRC + L_I) == 110 { // 'n'
                is_bigint = true;
                L_I++; L_COL++;
            }
            if L_I < L_N {
                let nc = isolate.rd8(L_SRC + L_I);
                if is_ident_part(nc) { return fail_syntax(iso, sl, sc) }
            }
            let nlen = L_I - start;
            let v = parse_int_raw(start, nlen, radix);
            if is_bigint {
                return push_tok(iso, TK_BIGINT, sl, sc, start, nlen, v)
            }
            return push_tok(iso, TK_INT, sl, sc, start, nlen, v)
        }
        // Decimal. Numeric separators are not allowed in a 0-prefixed decimal
        // integer run (0_1, 00_1); 0.1_2 and 0e1_0 are fine (fraction/exponent).
        let dc = scan_digits(base);
        if dc <= 0 { return fail_syntax(iso, sl, sc) }
        if c0 == CH_ZERO && (L_I - start) > 1 {
            let j = start;
            while j < L_I {
                if isolate.rd8(L_SRC + j) == CH_UNDER { return fail_syntax(iso, sl, sc) }
                j++;
            }
        }
        if L_I < L_N && isolate.rd8(L_SRC + L_I) == CH_DOT {
            is_float = true;
            L_I++; L_COL++;
            let fc = scan_digits(10); // fractional digits optional ("1." valid)
            if fc < 0 { return fail_syntax(iso, sl, sc) }
        }
        if L_I < L_N {
            let ec = isolate.rd8(L_SRC + L_I);
            if ec == 101 || ec == 69 {
                is_float = true;
                if !scan_exponent(iso, sl, sc) { return false }
            }
        }
    }

    // BigInt suffix is only valid on an integer literal (no '.' or exponent).
    if !is_float && L_I < L_N && isolate.rd8(L_SRC + L_I) == 110 {
        is_bigint = true;
        L_I++; L_COL++;
    }
    // Reject immediately adjacent identifier characters / invalid digits
    // (123abc, 1.2n, 0b102, 1e2n, ...).
    if L_I < L_N {
        let nc = isolate.rd8(L_SRC + L_I);
        if is_ident_part(nc) { return fail_syntax(iso, sl, sc) }
    }
    let nlen = L_I - start;
    if is_bigint {
        let v = parse_int_raw(start, nlen, 10);
        return push_tok(iso, TK_BIGINT, sl, sc, start, nlen, v)
    }
    if is_float {
        let bits = parse_float_bits(start, nlen);
        return push_tok(iso, TK_FLOAT, sl, sc, start, nlen, bits)
    }
    let v = parse_int_raw(start, nlen, 10);
    push_tok(iso, TK_INT, sl, sc, start, nlen, v)
}

// ----------------------------------------------------------------------------
// Regex literal scanning (called with cursor at '/', only when allowed).
// ----------------------------------------------------------------------------
def regex_flag_bit(c: long) noalloc -> long {
    if c == 100 { return REGEX_FLAG_D } // d
    if c == 103 { return REGEX_FLAG_G } // g
    if c == 105 { return REGEX_FLAG_I } // i
    if c == 109 { return REGEX_FLAG_M } // m
    if c == 115 { return REGEX_FLAG_S } // s
    if c == 117 { return REGEX_FLAG_U } // u
    if c == 118 { return REGEX_FLAG_V } // v
    if c == 121 { return REGEX_FLAG_Y } // y
    0
}

// True when a regex literal may start after previous token kind k.
def regex_allowed_after(k: long) noalloc -> bool {
    if k < 0 { return true } // start of file
    if k == TK_IDENT || k == TK_INT || k == TK_FLOAT || k == TK_BIGINT { return false }
    if k == TK_STR || k == TK_REGEX { return false }
    if k == TK_TEMPLATE_NOSUB || k == TK_TEMPLATE_TAIL { return false }
    if k == TK_TRUE || k == TK_FALSE || k == TK_NULL || k == TK_UNDEF { return false }
    if k == TK_THIS || k == TK_SUPER { return false }
    if k == TK_RPAREN || k == TK_RBRACKET { return false }
    if k == TK_PLUSPLUS || k == TK_MINUSMINUS || k == TK_PRIVATE { return false }
    // TK_RBRACE is deliberately regex-allowed (block end / statement boundary).
    true
}

def scan_regex(iso: isolate.Isolate) noalloc -> bool {
    let start = L_I;
    let sl = L_LINE;
    let sc = L_COL;
    L_I++; L_COL++; // opening '/'
    let body_start = L_I;
    let in_class = false;
    while L_I < L_N {
        let ch = isolate.rd8(L_SRC + L_I);
        if ch == CH_LF || ch == CH_CR { break }
        if ch == CH_BACKSLASH {
            L_I++; L_COL++;
            if L_I >= L_N { break }
            let e = isolate.rd8(L_SRC + L_I);
            if e == CH_LF || e == CH_CR { break } // raw line terminator not allowed
            L_I++; L_COL++;
            continue;
        }
        if ch == CH_LBRACKET {
            in_class = true;
            L_I++; L_COL++;
            continue;
        }
        if ch == CH_RBRACKET {
            if in_class { in_class = false; }
            L_I++; L_COL++;
            continue;
        }
        if ch == CH_SLASH && !in_class {
            let body_end = L_I;
            L_I++; L_COL++; // closing '/'
            let flags = 0;
            while L_I < L_N && is_ident_part(isolate.rd8(L_SRC + L_I)) {
                let fc = isolate.rd8(L_SRC + L_I);
                let fl = L_LINE;
                let fco = L_COL;
                let bit = regex_flag_bit(fc);
                if bit == 0 { return fail_syntax(iso, fl, fco) }
                if (flags & bit) != 0 { return fail_syntax(iso, fl, fco) }
                flags = flags | bit;
                L_I++; L_COL++;
            }
            if (flags & (REGEX_FLAG_U | REGEX_FLAG_V)) == (REGEX_FLAG_U | REGEX_FLAG_V) {
                return fail_syntax(iso, sl, sc)
            }
            let body_len = body_end - body_start;
            let total_len = L_I - start;
            let val = (body_len << 8) | flags;
            return push_tok(iso, TK_REGEX, sl, sc, start, total_len, val)
        }
        L_I++; L_COL++;
    }
    fail_syntax(iso, sl, sc)
}

// ----------------------------------------------------------------------------
// Operators / punctuators (single- and multi-character).
// Cursor is at the first char; L_I/L_COL advance on success.
// ----------------------------------------------------------------------------
def punct(iso: isolate.Isolate, kind: long, sl: long, sc: long, start: long, n: long) noalloc -> bool {
    if !push_tok(iso, kind, sl, sc, start, n, 0) { return false }
    L_I += n;
    L_COL += n;
    true
}

def scan_punct(iso: isolate.Isolate) noalloc -> bool {
    let start = L_I;
    let sl = L_LINE;
    let sc = L_COL;
    let c = peek(0);
    let n1 = peek(1);
    let n2 = peek(2);
    let n3 = peek(3);

    if c == CH_PLUS {
        if n1 == CH_PLUS { return punct(iso, TK_PLUSPLUS, sl, sc, start, 2) }
        if n1 == CH_EQ { return punct(iso, TK_PLUSEQ, sl, sc, start, 2) }
        return punct(iso, TK_PLUS, sl, sc, start, 1)
    }
    if c == CH_MINUS {
        if n1 == CH_MINUS { return punct(iso, TK_MINUSMINUS, sl, sc, start, 2) }
        if n1 == CH_EQ { return punct(iso, TK_MINUSEQ, sl, sc, start, 2) }
        return punct(iso, TK_MINUS, sl, sc, start, 1)
    }
    if c == CH_STAR {
        if n1 == CH_STAR {
            if n2 == CH_EQ { return punct(iso, TK_POWEQ, sl, sc, start, 3) }
            return punct(iso, TK_POW, sl, sc, start, 2)
        }
        if n1 == CH_EQ { return punct(iso, TK_STAREQ, sl, sc, start, 2) }
        return punct(iso, TK_STAR, sl, sc, start, 1)
    }
    if c == CH_PERCENT {
        if n1 == CH_EQ { return punct(iso, TK_PERCENTEQ, sl, sc, start, 2) }
        return punct(iso, TK_PERCENT, sl, sc, start, 1)
    }
    if c == CH_EQ {
        if n1 == CH_EQ {
            if n2 == CH_EQ { return punct(iso, TK_EQEQEQ, sl, sc, start, 3) }
            return punct(iso, TK_EQEQ, sl, sc, start, 2)
        }
        if n1 == CH_GT { return punct(iso, TK_ARROW, sl, sc, start, 2) }
        return punct(iso, TK_EQ, sl, sc, start, 1)
    }
    if c == CH_BANG {
        if n1 == CH_EQ {
            if n2 == CH_EQ { return punct(iso, TK_NEQEQ, sl, sc, start, 3) }
            return punct(iso, TK_NEQ, sl, sc, start, 2)
        }
        return punct(iso, TK_BANG, sl, sc, start, 1)
    }
    if c == CH_LT {
        if n1 == CH_LT {
            if n2 == CH_EQ { return punct(iso, TK_LSHIFTEQ, sl, sc, start, 3) }
            return punct(iso, TK_LSHIFT, sl, sc, start, 2)
        }
        if n1 == CH_EQ { return punct(iso, TK_LE, sl, sc, start, 2) }
        return punct(iso, TK_LT, sl, sc, start, 1)
    }
    if c == CH_GT {
        if n1 == CH_GT {
            if n2 == CH_GT {
                if n3 == CH_EQ { return punct(iso, TK_URSHIFTEQ, sl, sc, start, 4) }
                return punct(iso, TK_URSHIFT, sl, sc, start, 3)
            }
            if n2 == CH_EQ { return punct(iso, TK_RSHIFTEQ, sl, sc, start, 3) }
            return punct(iso, TK_RSHIFT, sl, sc, start, 2)
        }
        if n1 == CH_EQ { return punct(iso, TK_GE, sl, sc, start, 2) }
        return punct(iso, TK_GT, sl, sc, start, 1)
    }
    if c == CH_AMP {
        if n1 == CH_AMP {
            if n2 == CH_EQ { return punct(iso, TK_ANDANDEQ, sl, sc, start, 3) }
            return punct(iso, TK_ANDAND, sl, sc, start, 2)
        }
        if n1 == CH_EQ { return punct(iso, TK_AMPEQ, sl, sc, start, 2) }
        return punct(iso, TK_AMP, sl, sc, start, 1)
    }
    if c == 124 { // '|'
        if n1 == 124 {
            if n2 == CH_EQ { return punct(iso, TK_OROREQ, sl, sc, start, 3) }
            return punct(iso, TK_OROR, sl, sc, start, 2)
        }
        if n1 == CH_EQ { return punct(iso, TK_PIPEEQ, sl, sc, start, 2) }
        return punct(iso, TK_PIPE, sl, sc, start, 1)
    }
    if c == 94 { // '^'
        if n1 == CH_EQ { return punct(iso, TK_CARETEQ, sl, sc, start, 2) }
        return punct(iso, TK_CARET, sl, sc, start, 1)
    }
    if c == CH_TILDE {
        return punct(iso, TK_TILDE, sl, sc, start, 1)
    }
    if c == CH_QMARK {
        if n1 == CH_QMARK {
            if n2 == CH_EQ { return punct(iso, TK_NULLISHEQ, sl, sc, start, 3) }
            return punct(iso, TK_NULLISH, sl, sc, start, 2)
        }
        if n1 == CH_DOT && !is_digit(n2) {
            return punct(iso, TK_OPTCHAIN, sl, sc, start, 2)
        }
        return punct(iso, TK_QUESTION, sl, sc, start, 1)
    }
    if c == CH_DOT {
        if n1 == CH_DOT && n2 == CH_DOT {
            return punct(iso, TK_ELLIPSIS, sl, sc, start, 3)
        }
        return punct(iso, TK_DOT, sl, sc, start, 1)
    }
    if c == CH_LPAREN { return punct(iso, TK_LPAREN, sl, sc, start, 1) }
    if c == CH_RPAREN { return punct(iso, TK_RPAREN, sl, sc, start, 1) }
    if c == CH_LBRACKET { return punct(iso, TK_LBRACKET, sl, sc, start, 1) }
    if c == CH_RBRACKET { return punct(iso, TK_RBRACKET, sl, sc, start, 1) }
    if c == CH_SEMI { return punct(iso, TK_SEMI, sl, sc, start, 1) }
    if c == CH_COMMA { return punct(iso, TK_COMMA, sl, sc, start, 1) }
    if c == CH_COLON { return punct(iso, TK_COLON, sl, sc, start, 1) }
    // '@' decorators, stray '\\', stray '#', lone characters: syntax error.
    fail_syntax(iso, sl, sc)
}

// ----------------------------------------------------------------------------
// Entry point: tokenize the bytes loaded in iso.src_base[0..src_len).
// Resets all static state; no Y heap allocation; fills iso.tok_slab and
// appends TK_EOF. Returns true on success.
// ----------------------------------------------------------------------------
def lex_uws(iso: isolate.Isolate, pos: long, n: long) noalloc -> long {
    let c = isolate.rd8(iso.src_base + pos);
    if c == 0xC2 && pos + 1 < n && isolate.rd8(iso.src_base + pos + 1) == 0xA0 { return 2 }
    if c == 0xE1 && pos + 2 < n && isolate.rd8(iso.src_base + pos + 1) == 0x9A
        && isolate.rd8(iso.src_base + pos + 2) == 0x80 { return 3 }
    if c == 0xE2 && pos + 2 < n {
        let b1 = isolate.rd8(iso.src_base + pos + 1);
        let b2 = isolate.rd8(iso.src_base + pos + 2);
        if b1 == 0x80 {
            if b2 >= 0x80 && b2 <= 0x8A { return 3 }
            if b2 == 0xA8 || b2 == 0xA9 { return -3 }
            if b2 == 0xAF { return 3 }
        }
        if b1 == 0x81 && b2 == 0x9F { return 3 }
    }
    if c == 0xE3 && pos + 2 < n && isolate.rd8(iso.src_base + pos + 1) == 0x80
        && isolate.rd8(iso.src_base + pos + 2) == 0x80 { return 3 }
    if c == 0xEF && pos + 2 < n && isolate.rd8(iso.src_base + pos + 1) == 0xBB
        && isolate.rd8(iso.src_base + pos + 2) == 0xBF { return 3 }
    0
}

def tokenize(iso: isolate.Isolate) noalloc -> bool {
    iso.tok_len = 0;
    L_SRC = iso.src_base;
    L_N = iso.src_len;
    L_I = 0;
    L_LINE = 1;
    L_COL = 1;
    LX_PREV = -1;
    TMPL_DEPTH = 0;

    // Optional UTF-8 BOM at the very start (not counted in the column).
    if L_N >= 3 && isolate.rd8(L_SRC) == 239 && isolate.rd8(L_SRC + 1) == 187 && isolate.rd8(L_SRC + 2) == 191 {
        L_I = 3;
    }
    // Optional hashbang "#!" at the very start of the script.
    if L_I + 1 < L_N && isolate.rd8(L_SRC + L_I) == CH_HASH && isolate.rd8(L_SRC + L_I + 1) == CH_BANG {
        L_I += 2; L_COL += 2;
        while L_I < L_N {
            let hc = isolate.rd8(L_SRC + L_I);
            if hc == CH_LF || hc == CH_CR { break }
            L_I++; L_COL++;
        }
    }

    while L_I < L_N {
        let c = isolate.rd8(L_SRC + L_I);

        // Whitespace (including \v and \f) and line terminators.
        if c == CH_SPACE || c == CH_TAB || c == CH_VT || c == CH_FF {
            L_I++; L_COL++;
            continue;
        }
        if c == CH_LF {
            L_I++; L_LINE++; L_COL = 1;
            continue;
        }
        if c == CH_CR {
            L_I++;
            if L_I < L_N && isolate.rd8(L_SRC + L_I) == CH_LF { L_I++; }
            L_LINE++; L_COL = 1;
            continue;
        }
        if c >= 0x80 {
            let uw = lex_uws(iso, L_I, L_N);
            if uw < 0 {
                L_I += -uw;
                L_LINE++;
                L_COL = 1;
                continue;
            }
            if uw > 0 {
                L_I += uw;
                L_COL++;
                continue;
            }
        }

        // Comments.
        if c == CH_SLASH && L_I + 1 < L_N {
            let n1 = isolate.rd8(L_SRC + L_I + 1);
            if n1 == CH_SLASH { skip_line_comment(); continue; }
            if n1 == CH_STAR {
                if !skip_block_comment(iso) { return false }
                continue;
            }
        }

        let start = L_I;
        let sl = L_LINE;
        let sc = L_COL;

        // String literals.
        if c == CH_DQUOTE || c == CH_SQUOTE {
            if !scan_string(iso, c) { return false }
            continue;
        }

        // Template literal start.
        if c == CH_BACKTICK {
            if !scan_template_start(iso) { return false }
            continue;
        }

        // Numeric literals: digits, or '.' followed by a digit.
        if is_digit(c) {
            if !scan_number(iso, false) { return false }
            continue;
        }
        if c == CH_DOT && L_I + 1 < L_N && is_digit(isolate.rd8(L_SRC + L_I + 1)) {
            if !scan_number(iso, true) { return false }
            continue;
        }

        // Identifiers / keywords (including Unicode escape sequences \uXXXX / \u{...}).
        if is_ident_start(c) || (c == 92 && L_I + 1 < L_N && isolate.rd8(L_SRC + L_I + 1) == 117) {
            if !scan_ident(iso) { return false }
            continue;
        }

        // Private identifier '#name' (hashbang already handled at offset 0).
        if c == CH_HASH {
            if L_I + 1 < L_N && is_ident_start(isolate.rd8(L_SRC + L_I + 1)) {
                if !scan_private(iso) { return false }
                continue;
            }
            return fail_syntax(iso, sl, sc)
        }

        // '/' is regex or division. Comments were handled above.
        if c == CH_SLASH {
            if regex_allowed_after(LX_PREV) {
                if !scan_regex(iso) { return false }
                continue;
            }
            if L_I + 1 < L_N && isolate.rd8(L_SRC + L_I + 1) == CH_EQ {
                if !punct(iso, TK_DIVEQ, sl, sc, start, 2) { return false }
                continue;
            }
            if !punct(iso, TK_SLASH, sl, sc, start, 1) { return false }
            continue;
        }

        // Braces: track nesting inside the current ${...} expression, and a
        // '}' at depth 0 resumes the enclosing template literal.
        if c == CH_LBRACE {
            if TMPL_DEPTH > 0 {
                TMPL_BRACE[TMPL_DEPTH - 1] = TMPL_BRACE[TMPL_DEPTH - 1] + 1;
            }
            if !punct(iso, TK_LBRACE, sl, sc, start, 1) { return false }
            continue;
        }
        if c == CH_RBRACE {
            if TMPL_DEPTH > 0 {
                if TMPL_BRACE[TMPL_DEPTH - 1] > 0 {
                    TMPL_BRACE[TMPL_DEPTH - 1] = TMPL_BRACE[TMPL_DEPTH - 1] - 1;
                    if !punct(iso, TK_RBRACE, sl, sc, start, 1) { return false }
                    continue;
                }
                if !scan_template_continuation(iso) { return false }
                continue;
            }
            if !punct(iso, TK_RBRACE, sl, sc, start, 1) { return false }
            continue;
        }

        // Remaining operators / punctuators (or syntax error).
        if !scan_punct(iso) { return false }
    }

    // EOF inside an unterminated ${...} substitution: report at the opening '`'.
    if TMPL_DEPTH > 0 {
        let ol = TMPL_OPEN_LINE[TMPL_DEPTH - 1];
        let oc = TMPL_OPEN_COL[TMPL_DEPTH - 1];
        return fail_syntax(iso, ol, oc)
    }

    push_tok(iso, TK_EOF, L_LINE, L_COL, L_N, 0, 0)
}
