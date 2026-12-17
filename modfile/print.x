// Copyright 2018 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

// Module file printer.

module modfile

import bytes
import fmt
import strings

// Format returns a go.mod file as a byte slice, formatted in standard style.
export function format(f: &FileSyntax) -> [byte] {
    let pr = &Printer {}
    pr.file(f)
    let mutable b = pr.bytes()
    while (b.length() > 0) and (b[b.length() - 1] == '\n') and ((b.length() == 1) or (b[b.length() - 2] == '\n')) {
        b = b[..<b.length() - 1]
    }
    return b
}

// A printer collects the state during printing of a file or expression.
struct Printer {
    export bytes::Buffer,
    comment: [Comment],
    margin: integer,
}

// printf prints to the buffer.
function (p: &Printer).printf(format_1: string, args: [any]...) {
    fmt::fprintf(p, format_1, args...)
}

// indent returns the position on the current line, in bytes, 0-indexed.
function (p: &Printer).indent() -> integer {
    let b = p.bytes()
    let mutable n = 0
    while (n < b.length()) and (b[b.length() - 1 - n] != '\n') {
        n += 1
    }
    return n
}

// newline ends the current line, flushing end-of-line comments.
function (mutable p: &Printer).newline() {
    if p.comment.length() > 0 {
        p.printf(" ")
        for (i, com) in p.comment {
            if i > 0 {
                p.trim()
                p.printf("\n")
                {
                    let mutable i_1 = 0
                    while i_1 < p.margin {
                        p.printf("\t")
                        i_1 += 1
                    }
                }
            }
            p.printf("%s", strings::trim_space(com.token))
        }
        p.comment = p.comment[..<0]
    }
    p.trim()
    {
        let b = p.bytes()
        if (b.length() == 0) or ((b.length() >= 2) and (b[b.length() - 1] == '\n') and (b[b.length() - 2] == '\n')) {
        } else {
            p.printf("\n")
        }
    }
    {
        let mutable i_2 = 0
        while i_2 < p.margin {
            p.printf("\t")
            i_2 += 1
        }
    }
}

// trim removes trailing spaces and tabs from the current line.
function (p: &Printer).trim() {
    let b = p.bytes()
    let mutable n = b.length()
    while (n > 0) and ((b[n - 1] == '\t') or (b[n - 1] == ' ')) {
        n -= 1
    }
    p.truncate(n)
}

// file formats the given file into the print buffer.
function (p: &Printer).file(f: &FileSyntax) {
    for com in f.before {
        p.printf("%s", strings::trim_space(com.token))
        p.newline()
    }
    for (i, stmt) in f.stmt {
        when stmt is {
            &CommentBlock as x => {
                p.expr(x)
            }
            _ => {
                let x = stmt
                p.expr(x)
                p.newline()
            }
        }
        for com_1 in stmt.comment().after {
            p.printf("%s", strings::trim_space(com_1.token))
            p.newline()
        }
        if (i + 1) < f.stmt.length() {
            p.newline()
        }
    }
}

function (mutable p: &Printer).expr(x: Expr) {
    {
        let before = x.comment().before
        if before.length() > 0 {
            p.trim()
            if p.indent() > 0 {
                p.printf("\n")
            }
            {
                let mutable i = 0
                while i < p.margin {
                    p.printf("\t")
                    i += 1
                }
            }
            for com in before {
                p.printf("%s", strings::trim_space(com.token))
                p.newline()
            }
        }
    }
    when x is {
        _ => {
            let x_1 = x
            panic(fmt::errorf("printer: unexpected type %T", x_1))
        }
        &CommentBlock => {
        }
        &LParen => {
            p.printf("(")
        }
        &RParen => {
            p.printf(")")
        }
        &Line as x_1 => {
            p.tokens(x_1.token)
        }
        &LineBlock as x_1 => {
            p.tokens(x_1.token)
            p.printf(" ")
            p.expr(&x_1.l_paren)
            p.margin += 1
            for l in x_1.line {
                p.newline()
                p.expr(l)
            }
            p.margin -= 1
            p.newline()
            p.expr(&x_1.r_paren)
        }
    }
    p.comment = p.comment.extend(x.comment().suffix)
}

function (p: &Printer).tokens(tokens: [string]) {
    let mutable sep = ""
    for t in tokens {
        if (t == ",") or (t == ")") or (t == "]") or (t == "}") {
            sep = ""
        }
        p.printf("%s%s", sep, t)
        sep = " "
        if (t == "(") or (t == "[") or (t == "{") {
            sep = ""
        }
    }
}
