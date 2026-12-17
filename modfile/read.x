// Copyright 2018 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module modfile

import bytes
import errors
import fmt
import os
import slices
import strconv
import strings
import unicode
import unicode.utf8

// A Position describes an arbitrary source position in a file, including the
// file, line, column, and byte offset.
export struct Position {
    export line: integer `json:"Line"`,
    export line_rune: integer `json:"LineRune"`,
    export byte: integer `json:"Byte"`,
}

// add returns the position at the end of s, assuming it starts at p.
function (mutable p: Position).add(mutable s: string) -> Position {
    p.byte += s.length()
    {
        let n = strings::count(s, "\n")
        if n > 0 {
            p.line += n
            s = s[strings::last_index(s, "\n") + 1..]
            p.line_rune = 1
        }
    }
    p.line_rune += utf8::rune_count_in_string(s)
    return p
}

// An Expr represents an input element.
export interface Expr {
    function span() -> (Position, Position)
    function comment() -> &Comments
}

// A Comment represents a single // comment.
export struct Comment {
    export start: Position `json:"Start"`,
    export token: string `json:"Token"`,
    export suffix: boolean `json:"Suffix"`,
}

// Comments collects the comments associated with an expression.
export struct Comments {
    export before: [Comment] `json:"Before"`,
    export suffix: [Comment] `json:"Suffix"`,
    export after: [Comment] `json:"After"`,
}

// Comment returns the receiver. This isn't useful by itself, but
// a [Comments] struct is embedded into all the expression
// implementation types, and this gives each of those a Comment
// method to satisfy the Expr interface.
export function (c: &Comments).comment() -> &Comments {
    return c
}

// A FileSyntax represents an entire go.mod file.
export struct FileSyntax {
    export name: string `json:"Name"`,
    export Comments,
    export stmt: [Expr] `json:"Stmt"`,
}

export function (x: &FileSyntax).span() -> (Position, Position) {
    let mutable start: Position = Position {}
    _ = start
    let mutable end: Position = Position {}
    _ = end
    if x.stmt.length() == 0 {
        return (start, end)
    }
    (start, _) = x.stmt[0].span()
    (_, end) = x.stmt[x.stmt.length() - 1].span()
    return (start, end)
}

// addLine adds a line containing the given tokens to the file.
//
// If the first token of the hint matches the first token of the
// line, the new line is added at the end of the block containing hint,
// extracting hint into a new block if it is not yet in one.
//
// If the hint is non-nil but its first token does not match,
// the new line is added after the block containing hint
// (or hint itself, if not in a block).
//
// If no hint is provided, addLine appends the line to the end of
// the last block with a matching first token,
// or to the end of the file if no such block exists.
function (mutable x: &FileSyntax).add_line(mutable hint: Expr, tokens: [string]...) -> &Line {
    if hint == nil {
        label 'loop_:
        for (_, stmt) in slices::backward(x.stmt) {
            when stmt is {
                &Line as stmt_1 => {
                    if (stmt_1.token != nil) and (stmt_1.token[0] == tokens[0]) {
                        hint = stmt_1
                        break 'loop_
                    }
                }
                &LineBlock as stmt_1 => {
                    if stmt_1.token[0] == tokens[0] {
                        hint = stmt_1
                        break 'loop_
                    }
                }
            }
        }
    }
    let new_line_after = function(i: integer) -> &Line {
        let new_1 = &Line { token: tokens }
        if i == x.stmt.length() {
            x.stmt = x.stmt.appending(new_1)
        } else {
            x.stmt = x.stmt.appending(nil)
            x.stmt[i + 2..].copy_from(x.stmt[i + 1..])
            x.stmt[i + 1] = new_1
        }
        return new_1
    }
    if hint != nil {
        for (i_1, stmt_2) in x.stmt {
            when stmt_2 is {
                &Line as stmt_3 => {
                    if stmt_3 == hint {
                        if (stmt_3.token == nil) or (stmt_3.token[0] != tokens[0]) {
                            return new_line_after(i_1)
                        }
                        stmt_3.in_block = true
                        let mutable block = &LineBlock { token: stmt_3.token[..<1], line: ([&Line]) { stmt_3 } }
                        stmt_3.token = stmt_3.token[1..]
                        x.stmt[i_1] = block
                        let new_2 = &Line { token: tokens[1..], in_block: true }
                        block.line = block.line.appending(new_2)
                        return new_2
                    }
                }
                &LineBlock as stmt_3 => {
                    if stmt_3 == hint {
                        if stmt_3.token[0] != tokens[0] {
                            return new_line_after(i_1)
                        }
                        let new_3 = &Line { token: tokens[1..], in_block: true }
                        stmt_3.line = stmt_3.line.appending(new_3)
                        return new_3
                    }
                    for (j, line) in stmt_3.line {
                        if line == hint {
                            if stmt_3.token[0] != tokens[0] {
                                return new_line_after(i_1)
                            }
                            stmt_3.line = stmt_3.line.appending(nil)
                            stmt_3.line[j + 2..].copy_from(stmt_3.line[j + 1..])
                            let new_4 = &Line { token: tokens[1..], in_block: true }
                            stmt_3.line[j + 1] = new_4
                            return new_4
                        }
                    }
                }
            }
        }
    }
    let new_5 = &Line { token: tokens }
    x.stmt = x.stmt.appending(new_5)
    return new_5
}

function (x: &FileSyntax).update_line(mutable line: &Line, mutable tokens: [string]...) {
    if line.in_block {
        tokens = tokens[1..]
    }
    line.token = tokens
}

// markRemoved modifies line so that it (and its end-of-line comment, if any)
// will be dropped by (*FileSyntax).Cleanup.
function (mutable line: &Line).mark_removed() {
    line.token = nil
    line.Comments.suffix = nil
}

// Cleanup cleans up the file syntax x after any edit operations.
// To avoid quadratic behavior, (*Line).markRemoved marks the line as dead
// by setting line.Token = nil but does not remove it from the slice
// in which it appears. After edits have all been indicated,
// calling Cleanup cleans out the dead lines.
export function (mutable x: &FileSyntax).cleanup() {
    let mutable w = 0
    for stmt in x.stmt {
        when stmt is {
            &Line as stmt_1 => {
                if stmt_1.token == nil {
                    continue
                }
            }
            &LineBlock as stmt_1 => {
                let mutable ww = 0
                for line in stmt_1.line {
                    if line.token != nil {
                        stmt_1.line[ww] = line
                        ww += 1
                    }
                }
                if ww == 0 {
                    continue
                }
                if (ww == 1) and (stmt_1.r_paren.Comments.before.length() == 0) {
                    *stmt_1.line[0] = Line { Comments: Comments { before: comments_add(stmt_1.before, stmt_1.line[0].before), suffix: comments_add(stmt_1.line[0].suffix, stmt_1.suffix), after: comments_add(stmt_1.line[0].after, stmt_1.after) }, token: strings_add(stmt_1.token, stmt_1.line[0].token) }
                    x.stmt[w] = stmt_1.line[0]
                    w += 1
                    continue
                }
                stmt_1.line = stmt_1.line[..<ww]
            }
        }
        x.stmt[w] = stmt
        w += 1
    }
    x.stmt = x.stmt[..<w]
}

function comments_add(x: [Comment], y: [Comment]) -> [Comment] {
    return x[..<x.length()].with_max_capacity(x.length()).extend(y)
}

function strings_add(x: [string], y: [string]) -> [string] {
    return x[..<x.length()].with_max_capacity(x.length()).extend(y)
}

// A CommentBlock represents a top-level block of comments separate
// from any rule.
export struct CommentBlock {
    export Comments,
    export start: Position `json:"Start"`,
}

export function (x: &CommentBlock).span() -> (Position, Position) {
    return (x.start, x.start)
}

// A Line is a single line of tokens.
export struct Line {
    export Comments,
    export start: Position `json:"Start"`,
    export token: [string] `json:"Token"`,
    export in_block: boolean `json:"InBlock"`,
    export end: Position `json:"End"`,
}

export function (x: &Line).span() -> (Position, Position) {
    return (x.start, x.end)
}

// A LineBlock is a factored block of lines, like
//
//	require (
//		"x"
//		"y"
//	)
export struct LineBlock {
    export Comments,
    export start: Position `json:"Start"`,
    export l_paren: LParen `json:"LParen"`,
    export token: [string] `json:"Token"`,
    export line: [&Line] `json:"Line"`,
    export r_paren: RParen `json:"RParen"`,
}

export function (x: &LineBlock).span() -> (Position, Position) {
    return (x.start, x.r_paren.pos.add(")"))
}

// An LParen represents the beginning of a parenthesized line block.
// It is a place to store suffix comments.
export struct LParen {
    export Comments,
    export pos: Position `json:"Pos"`,
}

export function (x: &LParen).span() -> (Position, Position) {
    return (x.pos, x.pos.add(")"))
}

// An RParen represents the end of a parenthesized line block.
// It is a place to store whole-line (before) comments.
export struct RParen {
    export Comments,
    export pos: Position `json:"Pos"`,
}

export function (x: &RParen).span() -> (Position, Position) {
    return (x.pos, x.pos.add(")"))
}

// An input represents a single input file being parsed.
struct Input {
    filename: string,
    complete: [byte],
    remaining: [byte],
    token_start: [byte],
    token: Token,
    pos: Position,
    comments: [Comment],
    file: &FileSyntax,
    parse_errors: ErrorList,
    pre: [Expr],
    post: [Expr],
}

function new_input(filename: string, data: [byte]) -> &Input {
    return &Input { filename: filename, complete: data, remaining: data, pos: Position { line: 1, line_rune: 1, byte: 0 } }
}

// parse parses the input file.
function parse_1(file: string, data: [byte]) -> (&FileSyntax, Error) {
    let mutable f: &FileSyntax = nil
    let mutable err: Error = nil
    function() {
        let mutable in = new_input(file, data)
        defer function() {
            {
                let e = recover()
                if (e != nil) and (e != &in.parse_errors) {
                    in.parse_errors = in.parse_errors.appending(ErrorValue { filename: in.filename, pos: in.pos, err: fmt::errorf("internal error: %v", e) })
                }
            }
            if (err == nil) and (in.parse_errors.length() > 0) {
                err = in.parse_errors
            }
        }()
        in.read_token()
        in.parse_file()
        if in.parse_errors.length() > 0 {
            (f, err) = (nil, in.parse_errors)
            return
        }
        in.file.name = in.filename
        in.assign_comments()
        (f, err) = (in.file, nil)
        return
    }()
    return (f, err)
}

// Error is called to report an error.
// Error does not return: it panics.
export function (mutable in: &Input).error(s: string) {
    in.parse_errors = in.parse_errors.appending(ErrorValue { filename: in.filename, pos: in.pos, err: errors::new(s) })
    panic(&in.parse_errors)
}

// eof reports whether the input has reached end of file.
function (in: &Input).eof() -> boolean {
    return in.remaining.length() == 0
}

// peekRune returns the next rune in the input without consuming it.
function (in: &Input).peek_rune() -> integer {
    if in.remaining.length() == 0 {
        return 0
    }
    let (r, _) = utf8::decode_rune(in.remaining)
    return (r as integer)
}

// peekPrefix reports whether the remaining input begins with the given prefix.
function (in: &Input).peek_prefix(prefix: string) -> boolean {
    {
        let mutable i = 0
        while i < prefix.length() {
            if (i >= in.remaining.length()) or (in.remaining[i] != prefix[i]) {
                return false
            }
            i += 1
        }
    }
    return true
}

// readRune consumes and returns the next rune in the input.
function (mutable in: &Input).read_rune() -> integer {
    if in.remaining.length() == 0 {
        in.error("internal lexer error: readRune at EOF")
    }
    let (r, size) = utf8::decode_rune(in.remaining)
    in.remaining = in.remaining[size..]
    if r == '\n' {
        in.pos.line += 1
        in.pos.line_rune = 1
    } else {
        in.pos.line_rune += 1
    }
    in.pos.byte += size
    return (r as integer)
}

struct Token {
    kind: TokenKind,
    pos: Position,
    end_pos: Position,
    text: string,
}

type TokenKind = integer

const EOF: TokenKind = -(0 + 1)
const EOLCOMMENT: TokenKind = -(1 + 1)
const IDENT: TokenKind = -(2 + 1)
const STRING: TokenKind = -(3 + 1)
const COMMENT: TokenKind = -(4 + 1)

function (k: TokenKind).is_comment() -> boolean {
    return (k == COMMENT) or (k == EOLCOMMENT)
}

// isEOL returns whether a token terminates a line.
function (k: TokenKind).is_eol() -> boolean {
    return (k == EOF) or (k == EOLCOMMENT) or (k == '\n')
}

// startToken marks the beginning of the next input token.
// It must be followed by a call to endToken, once the token's text has
// been consumed using readRune.
function (mutable in: &Input).start_token() {
    in.token_start = in.remaining
    in.token.text = ""
    in.token.pos = in.pos
}

// endToken marks the end of an input token.
// It records the actual token string in tok.text.
// A single trailing newline (LF or CRLF) will be removed from comment tokens.
function (mutable in: &Input).end_token(kind: TokenKind) {
    in.token.kind = kind
    let mutable text = (in.token_start[..<in.token_start.length() - in.remaining.length()] as string)
    if kind.is_comment() {
        if strings::has_suffix(text, "\r\n") {
            text = text[..<text.length() - 2]
        } else {
            text = strings::trim_suffix(text, "\n")
        }
    }
    in.token.text = text
    in.token.end_pos = in.pos
}

// peek returns the kind of the next token returned by lex.
function (in: &Input).peek() -> TokenKind {
    return in.token.kind
}

// lex is called from the parser to obtain the next input token.
function (in: &Input).lex() -> Token {
    let tok = in.token
    in.read_token()
    return tok
}

// readToken lexes the next token from the text and stores it in in.token.
function (mutable in: &Input).read_token() {
    while not in.eof() {
        let c = in.peek_rune()
        if (c == ' ') or (c == '\t') or (c == '\r') {
            in.read_rune()
            continue
        }
        if in.peek_prefix("//") {
            in.start_token()
            let i = bytes::last_index(in.complete[..<in.pos.byte], ("\n" as [byte]))
            let suffix = bytes::trim_space(in.complete[i + 1..<in.pos.byte]).length() > 0
            in.read_rune()
            in.read_rune()
            while (in.remaining.length() > 0) and (in.read_rune() != '\n') {
            }
            if not suffix {
                in.end_token(COMMENT)
                return
            }
            in.end_token(EOLCOMMENT)
            in.comments = in.comments.appending(Comment { start: in.token.pos, token: in.token.text, suffix: suffix })
            return
        }
        if in.peek_prefix("/*") {
            in.error("mod files must use // comments (not /* */ comments)")
        }
        break
    }
    in.start_token()
    if in.eof() {
        in.end_token(EOF)
        return
    }
    {
        let c_1 = in.peek_rune()
        when c_1 is {
            '\n' | '(' | ')' | '[' | ']' | '{' | '}' | ',' => {
                in.read_rune()
                in.end_token((c_1 as TokenKind))
                return
            }
            '"' | '`' => {
                let quote = c_1
                in.read_rune()
                loop {
                    if in.eof() {
                        in.pos = in.token.pos
                        in.error("unexpected EOF in string")
                    }
                    if in.peek_rune() == '\n' {
                        in.error("unexpected newline in string")
                    }
                    let c_2 = in.read_rune()
                    if c_2 == quote {
                        break
                    }
                    if (c_2 == '\\') and (quote != '`') {
                        if in.eof() {
                            in.pos = in.token.pos
                            in.error("unexpected EOF in string")
                        }
                        in.read_rune()
                    }
                }
                in.end_token(STRING)
                return
            }
        }
    }
    {
        let c_3 = in.peek_rune()
        if not is_ident(c_3) {
            in.error(fmt::sprintf("unexpected input character %#q", (c_3 as character)))
        }
    }
    while is_ident(in.peek_rune()) {
        if in.peek_prefix("//") {
            break
        }
        if in.peek_prefix("/*") {
            in.error("mod files must use // comments (not /* */ comments)")
        }
        in.read_rune()
    }
    in.end_token(IDENT)
}

// isIdent reports whether c is an identifier rune.
// We treat most printable runes as identifier runes, except for a handful of
// ASCII punctuation characters.
function is_ident(c: integer) -> boolean {
    {
        let r = (c as character)
        when r is {
            ' ' | '(' | ')' | '[' | ']' | '{' | '}' | ',' => {
                return false
            }
            _ => {
                return not unicode::is_space(r) and unicode::is_print(r)
            }
        }
    }
}

// order walks the expression adding it and its subexpressions to the
// preorder and postorder lists.
function (mutable in: &Input).order(x: Expr) {
    if x != nil {
        in.pre = in.pre.appending(x)
    }
    when x is {
        _ => {
            let x_1 = x
            panic(fmt::errorf("order: unexpected type %T", x_1))
        }
        nil => {
        }
        &LParen | &RParen => {
        }
        &CommentBlock => {
        }
        &Line => {
        }
        &FileSyntax as x_1 => {
            for stmt in x_1.stmt {
                in.order(stmt)
            }
        }
        &LineBlock as x_1 => {
            in.order(&x_1.l_paren)
            for l in x_1.line {
                in.order(l)
            }
            in.order(&x_1.r_paren)
        }
    }
    if x != nil {
        in.post = in.post.appending(x)
    }
}

// assignComments attaches comments to nearby syntax.
function (mutable in: &Input).assign_comments() {
    const DEBUG = false
    in.order(in.file)
    let mutable line: [Comment] = nil
    let mutable suffix: [Comment] = nil
    for com in in.comments {
        if com.suffix {
            suffix = suffix.appending(com)
        } else {
            line = line.appending(com)
        }
    }
    if DEBUG {
        for c in line {
            fmt::fprintf(os::stderr, "LINE %q :%d:%d #%d\n", c.token, c.start.line, c.start.line_rune, c.start.byte)
        }
    }
    for x in in.pre {
        let (start, _) = x.span()
        if DEBUG {
            fmt::fprintf(os::stderr, "pre %T :%d:%d #%d\n", x, start.line, start.line_rune, start.byte)
        }
        let mutable xcom = x.comment()
        while (line.length() > 0) and (start.byte >= line[0].start.byte) {
            if DEBUG {
                fmt::fprintf(os::stderr, "ASSIGN LINE %q #%d\n", line[0].token, line[0].start.byte)
            }
            xcom.before = xcom.before.appending(line[0])
            line = line[1..]
        }
    }
    in.file.after = in.file.after.extend(line)
    if DEBUG {
        for c_1 in suffix {
            fmt::fprintf(os::stderr, "SUFFIX %q :%d:%d #%d\n", c_1.token, c_1.start.line, c_1.start.line_rune, c_1.start.byte)
        }
    }
    for (_, x_1) in slices::backward(in.post) {
        let (start_1, end) = x_1.span()
        if DEBUG {
            fmt::fprintf(os::stderr, "post %T :%d:%d #%d :%d:%d #%d\n", x_1, start_1.line, start_1.line_rune, start_1.byte, end.line, end.line_rune, end.byte)
        }
        when x_1 is {
            &FileSyntax => {
                continue
            }
        }
        if start_1.line != end.line {
            continue
        }
        let mutable xcom_1 = x_1.comment()
        while (suffix.length() > 0) and (end.byte <= suffix[suffix.length() - 1].start.byte) {
            if DEBUG {
                fmt::fprintf(os::stderr, "ASSIGN SUFFIX %q #%d\n", suffix[suffix.length() - 1].token, suffix[suffix.length() - 1].start.byte)
            }
            xcom_1.suffix = xcom_1.suffix.appending(suffix[suffix.length() - 1])
            suffix = suffix[..<suffix.length() - 1]
        }
    }
    for x_2 in in.post {
        reverse_comments(x_2.comment().suffix)
    }
    in.file.before = in.file.before.extend(suffix)
}

// reverseComments reverses the []Comment list.
function reverse_comments(mutable list: [Comment]) {
    {
        let (mutable i, mutable j) = (0, list.length() - 1)
        while i < j {
            (list[i], list[j]) = (list[j], list[i])
            (i, j) = (i + 1, j - 1)
        }
    }
}

function (mutable in: &Input).parse_file() {
    in.file = &FileSyntax {}
    let mutable cb: &CommentBlock = nil
    loop {
        when in.peek() is {
            '\n' => {
                in.lex()
                if cb != nil {
                    in.file.stmt = in.file.stmt.appending(cb)
                    cb = nil
                }
            }
            COMMENT => {
                let tok = in.lex()
                if cb == nil {
                    cb = &CommentBlock { start: tok.pos }
                }
                let mutable com = cb.comment()
                com.before = com.before.appending(Comment { start: tok.pos, token: tok.text })
            }
            EOF => {
                if cb != nil {
                    in.file.stmt = in.file.stmt.appending(cb)
                }
                return
            }
            _ => {
                in.parse_stmt()
                if cb != nil {
                    in.file.stmt[in.file.stmt.length() - 1].comment().before = cb.before
                    cb = nil
                }
            }
        }
    }
}

function (mutable in: &Input).parse_stmt() {
    let tok = in.lex()
    let start = tok.pos
    let mutable end = tok.end_pos
    let mutable tokens = ([string]) { tok.text }
    loop {
        let tok_1 = in.lex()
        when {
            tok_1.kind.is_eol() => {
                in.file.stmt = in.file.stmt.appending(&Line { start: start, token: tokens, end: end })
                return
            }
            (tok_1.kind == '(') => {
                {
                    let next = in.peek()
                    if next.is_eol() {
                        in.file.stmt = in.file.stmt.appending(in.parse_line_block(start, tokens, tok_1))
                        return
                    } else if next == ')' {
                        let rparen = in.lex()
                        if in.peek().is_eol() {
                            in.lex()
                            in.file.stmt = in.file.stmt.appending(&LineBlock { start: start, token: tokens, l_paren: LParen { pos: tok_1.pos }, r_paren: RParen { pos: rparen.pos } })
                            return
                        }
                        tokens = tokens.appending_all([tok_1.text, rparen.text])
                    } else {
                        tokens = tokens.appending(tok_1.text)
                    }
                }
            }
            _ => {
                tokens = tokens.appending(tok_1.text)
                end = tok_1.end_pos
            }
        }
    }
}

function (in: &Input).parse_line_block(start: Position, token: [string], lparen: Token) -> &LineBlock {
    let mutable x = &LineBlock { start: start, token: token, l_paren: LParen { pos: lparen.pos } }
    let mutable comments: [Comment] = nil
    loop {
        when in.peek() is {
            EOLCOMMENT => {
                in.lex()
            }
            '\n' => {
                in.lex()
                if ((comments.length() == 0) and (x.line.length() > 0)) or ((comments.length() > 0) and (comments[comments.length() - 1].token != "")) {
                    comments = comments.appending(Comment {})
                }
            }
            COMMENT => {
                let tok = in.lex()
                comments = comments.appending(Comment { start: tok.pos, token: tok.text })
            }
            EOF => {
                in.error(fmt::sprintf("syntax error (unterminated block started at %s:%d:%d)", in.filename, x.start.line, x.start.line_rune))
            }
            ')' => {
                let rparen = in.lex()
                if (comments.length() == 1) and (comments[0] == (Comment {})) {
                    comments = nil
                }
                x.r_paren.before = comments
                x.r_paren.pos = rparen.pos
                if not in.peek().is_eol() {
                    in.error("syntax error (expected newline after closing paren)")
                }
                in.lex()
                return x
            }
            _ => {
                let l = in.parse_line()
                x.line = x.line.appending(l)
                l.comment().before = comments
                comments = nil
            }
        }
    }
}

function (in: &Input).parse_line() -> &Line {
    let tok = in.lex()
    if tok.kind.is_eol() {
        in.error("internal parse error: parseLine at end of line")
    }
    let start = tok.pos
    let mutable end = tok.end_pos
    let mutable tokens = ([string]) { tok.text }
    loop {
        let tok_1 = in.lex()
        if tok_1.kind.is_eol() {
            return &Line { start: start, token: tokens, end: end, in_block: true }
        }
        tokens = tokens.appending(tok_1.text)
        end = tok_1.end_pos
    }
}

let slash_slash = ("//" as [byte])
let module_str = ("module" as [byte])

// ModulePath returns the module path from the go.mod file text.
// If it cannot find a module path, it returns an empty string.
// It is tolerant of unrelated problems in the go.mod file.
export function module_path(mutable mod: [byte]) -> string {
    while mod.length() > 0 {
        let mutable line = mod
        mod = nil
        {
            let i = bytes::index_byte(line, '\n')
            if i >= 0 {
                (line, mod) = (line[..<i], line[i + 1..])
            }
        }
        {
            let i_1 = bytes::index(line, slash_slash)
            if i_1 >= 0 {
                line = line[..<i_1]
            }
        }
        line = bytes::trim_space(line)
        if not bytes::has_prefix(line, module_str) {
            continue
        }
        line = line[module_str.length()..]
        let n = line.length()
        line = bytes::trim_space(line)
        if (line.length() == n) or (line.length() == 0) {
            continue
        }
        if (line[0] == '"') or (line[0] == '`') {
            let (p, err) = strconv::unquote((line as string))
            if err != nil {
                return ""
            }
            return p
        }
        return (line as string)
    }
    return ""
}
