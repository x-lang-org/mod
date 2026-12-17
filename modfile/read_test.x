// Copyright 2018 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module modfile

import bytes
import fmt
import os
import os.exec
import path.filepath
import reflect
import strings
import testing

// exists reports whether the named file exists.
function exists(name: string) -> boolean {
    let (_, err) = os::stat(name)
    return err == nil
}

// Test that reading and then writing the golden files
// does not change their output.
export function test_print_golden(t: &testing::T) {
    let (outs, err) = filepath::glob("testdata/*.golden")
    if err != nil {
        t.fatal(err)
    }
    for out in outs {
        let name = strings::trim_suffix(filepath::base(out), ".golden")
        t.run(name, function(t_1: &testing::T) {
            t_1.parallel()
            test_print(t_1, out, out)
        })
    }
}

// testPrint is a helper for testing the printer.
// It reads the file named in, reformats it, and compares
// the result to the file named out.
function test_print(t: &testing::T, in: string, out: string) {
    let (data, mutable err) = os::read_file(in)
    if err != nil {
        t.error(err)
        return
    }
    let (golden, _tmp) = os::read_file(out)
    err = _tmp
    if err != nil {
        t.error(err)
        return
    }
    let base = "testdata/" + filepath::base(in)
    let (f, _tmp_1) = parse_1(in, data)
    err = _tmp_1
    if err != nil {
        t.error(err)
        return
    }
    let ndata = format(f)
    if not bytes::equal(ndata, golden) {
        t.errorf("formatted %s incorrectly: diff shows -golden, +ours", base)
        tdiff(t, (golden as string), (ndata as string))
        return
    }
}

// TestParsePunctuation verifies that certain ASCII punctuation characters
// (brackets, commas) are lexed as separate tokens, even when they're
// surrounded by identifier characters.
export function test_parse_punctuation(t: &testing::T) {
    for test in ([struct { desc: string, src: string, want: string }]) { struct { desc: string, src: string, want: string } { desc: "paren", src: "require ()", want: "require ( )" }, struct { desc: string, src: string, want: string } { desc: "brackets", src: "require []{},", want: "require [ ] { } ," }, struct { desc: string, src: string, want: string } { desc: "mix", src: "require a[b]c{d}e,", want: "require a [ b ] c { d } e ," }, struct { desc: string, src: string, want: string } { desc: "block_mix", src: "require (\n\ta[b]\n)", want: "require ( a [ b ] )" }, struct { desc: string, src: string, want: string } { desc: "interval", src: "require [v1.0.0, v1.1.0)", want: "require [ v1.0.0 , v1.1.0 )" } } {
        t.run(test.desc, function(t_1: &testing::T) {
            let (f, err) = parse_1("go.mod", (test.src as [byte]))
            if err != nil {
                t_1.fatalf("parsing %q: %v", test.src, err)
            }
            let mutable tokens: [string] = nil
            for stmt in f.stmt {
                when stmt is {
                    &Line as stmt_1 => {
                        tokens = tokens.extend(stmt_1.token)
                    }
                    &LineBlock as stmt_1 => {
                        tokens = tokens.extend(stmt_1.token)
                        tokens = tokens.appending("(")
                        for line in stmt_1.line {
                            tokens = tokens.extend(line.token)
                        }
                        tokens = tokens.appending(")")
                    }
                    _ => {
                        let stmt_1 = stmt
                        t_1.fatalf("parsing %q: unexpected statement of type %T", test.src, stmt_1)
                    }
                }
            }
            let got = strings::join(tokens, " ")
            if got != test.want {
                t_1.errorf("parsing %q: got %q, want %q", test.src, got, test.want)
            }
        })
    }
}

export function test_parse_lax(t: &testing::T) {
    let bad_file = ("module m\n\t\tsurprise attack\n\t\tx y (\n\t\t\tz\n\t\t)\n\t\texclude v1.2.3\n\t\treplace <-!!!\n\t\tretract v1.2.3 v1.2.4\n\t\tretract (v1.2.3, v1.2.4]\n\t\tretract v1.2.3 (\n\t\t\tkey1 value1\n\t\t\tkey2 value2\n\t\t)\n\t\trequire good v1.0.0\n\t" as [byte])
    let (f, err) = parse_lax("file", bad_file, nil)
    if err != nil {
        t.fatalf("ParseLax did not ignore irrelevant errors: %v", err)
    }
    if (f.module == nil) or (f.module.mod.path != "m") {
        t.errorf("module directive was not parsed")
    }
    if (f.require.length() != 1) or (f.require[0].mod.path != "good") {
        t.errorf("require directive at end of file was not parsed")
    }
}

// Test that when files in the testdata directory are parsed
// and printed and parsed again, we get the same parse tree
// both times.
export function test_print_parse(t: &testing::T) {
    let (outs, mutable err) = filepath::glob("testdata/*")
    if err != nil {
        t.fatal(err)
    }
    for out in outs {
        let name = filepath::base(out)
        if not strings::has_suffix(out, ".in") and not strings::has_suffix(out, ".golden") {
            continue
        }
        t.run(name, function(t_1: &testing::T) {
            t_1.parallel()
            let (data, mutable err_1) = os::read_file(out)
            if err_1 != nil {
                t_1.fatal(err_1)
            }
            let base = "testdata/" + filepath::base(out)
            let (f, _tmp) = parse_1(base, data)
            err_1 = _tmp
            if err_1 != nil {
                t_1.fatalf("parsing original: %v", err_1)
            }
            let mutable ndata = format(f)
            let (f2, _tmp_1) = parse_1(base, ndata)
            err_1 = _tmp_1
            if err_1 != nil {
                t_1.fatalf("parsing reformatted: %v", err_1)
            }
            let mutable eq = Eqchecker { file: base }
            {
                let mutable err_2 = eq.check(f, f2)
                if err_2 != nil {
                    t_1.errorf("not equal (parse/Format/parse): %v", err_2)
                }
            }
            let (pf1, _tmp_2) = parse(base, data, nil)
            err_1 = _tmp_2
            if err_1 != nil {
                when base is {
                    "testdata/block.golden" | "testdata/block.in" | "testdata/comment.golden" | "testdata/comment.in" | "testdata/rule1.golden" => {
                    }
                    _ => {
                        t_1.errorf("should parse %v: %v", base, err_1)
                    }
                }
            }
            if err_1 == nil {
                let (pf2, mutable err_3) = parse(base, ndata, nil)
                if err_3 != nil {
                    t_1.fatalf("Parsing reformatted: %v", err_3)
                }
                let mutable eq_1 = Eqchecker { file: base }
                {
                    let mutable err_4 = eq_1.check(pf1, pf2)
                    if err_4 != nil {
                        t_1.errorf("not equal (parse/Format/Parse): %v", err_4)
                    }
                }
                let (ndata2, _tmp_3) = pf1.format()
                err_3 = _tmp_3
                if err_3 != nil {
                    t_1.errorf("reformat: %v", err_3)
                }
                let (pf3, _tmp_4) = parse(base, ndata2, nil)
                err_3 = _tmp_4
                if err_3 != nil {
                    t_1.fatalf("Parsing reformatted2: %v", err_3)
                }
                eq_1 = Eqchecker { file: base }
                {
                    let mutable err_5 = eq_1.check(pf1, pf3)
                    if err_5 != nil {
                        t_1.errorf("not equal (Parse/Format/Parse): %v", err_5)
                    }
                }
                ndata = ndata2
            }
            {
                let (before, ok) = strings::cut_suffix(out, ".in")
                if ok {
                    let (golden, mutable err_6) = os::read_file(before + ".golden")
                    if err_6 != nil {
                        t_1.fatal(err_6)
                    }
                    if not bytes::equal(ndata, golden) {
                        t_1.errorf("formatted %s incorrectly: diff shows -golden, +ours", base)
                        tdiff(t_1, (golden as string), (ndata as string))
                        return
                    }
                }
            }
        })
    }
}

// An eqchecker holds state for checking the equality of two parse trees.
struct Eqchecker {
    file: string,
    pos: Position,
}

// errorf returns an error described by the printf-style format and arguments,
// inserting the current file position before the error text.
function (eq: &Eqchecker).errorf(format_1: string, args: [any]...) -> Error {
    return fmt::errorf("%s:%d: %s", eq.file, eq.pos.line, fmt::sprintf(format_1, args...))
}

// check checks that v and w represent the same parse tree.
// If not, it returns an error describing the first difference.
function (eq: &Eqchecker).check(v: any, w: any) -> Error {
    return eq.check_value(reflect::value_of(v), reflect::value_of(w))
}

let pos_type = reflect::type_for<Position>()
let comments_type = reflect::type_for<Comments>()

// checkValue checks that v and w represent the same parse tree.
// If not, it returns an error describing the first difference.
function (mutable eq: &Eqchecker).check_value(mutable v: reflect::Value, mutable w: reflect::Value) -> Error {
    let inner = function(mutable v_1: reflect::Value) -> reflect::Value {
        loop {
            if (v_1.kind() == reflect::INTERFACE) and not v_1.is_nil() {
                v_1 = v_1.elem()
                continue
            }
            break
        }
        return v_1
    }
    v = inner(v)
    w = inner(w)
    if (v.kind() == reflect::INVALID) and (w.kind() == reflect::INVALID) {
        return nil
    }
    if v.kind() == reflect::INVALID {
        return eq.errorf("nil interface became %s", w.type())
    }
    if w.kind() == reflect::INVALID {
        return eq.errorf("%s became nil interface", v.type())
    }
    if v.type() != w.type() {
        return eq.errorf("%s became %s", v.type(), w.type())
    }
    {
        let (p, ok) = try_as<Expr>(v.interface())
        if ok {
            (eq.pos, _) = p.span()
        }
    }
    when v.kind() is {
        _ => {
            return eq.errorf("unexpected type %s", v.type())
        }
        reflect::BOOL | reflect::INT | reflect::STRING => {
            let vi = v.interface()
            let wi = w.interface()
            if vi != wi {
                return eq.errorf("%v became %v", vi, wi)
            }
        }
        reflect::SLICE => {
            let vl = v.len()
            let wl = w.len()
            {
                let mutable i = 0
                while (i < vl) or (i < wl) {
                    if i >= vl {
                        return eq.errorf("unexpected %s", w.index(i).type())
                    }
                    if i >= wl {
                        return eq.errorf("missing %s", v.index(i).type())
                    }
                    {
                        let err = eq.check_value(v.index(i), w.index(i))
                        if err != nil {
                            return err
                        }
                    }
                    i += 1
                }
            }
        }
        reflect::STRUCT => {
            let t = v.type()
            let n = t.num_field()
            for i_1 in 0..<n {
                let tf = t.field(i_1)
                when {
                    _ => {
                        {
                            let err_1 = eq.check_value(v.field(i_1), w.field(i_1))
                            if err_1 != nil {
                                return err_1
                            }
                        }
                    }
                    (tf.type == pos_type) => {
                    }
                    (tf.type == comments_type) => {
                    }
                }
            }
        }
        reflect::POINTER | reflect::INTERFACE => {
            if v.is_nil() != w.is_nil() {
                if v.is_nil() {
                    return eq.errorf("unexpected %s", w.elem().type())
                }
                return eq.errorf("missing %s", v.elem().type())
            }
            {
                let err_2 = eq.check_value(v.elem(), w.elem())
                if err_2 != nil {
                    return err_2
                }
            }
        }
    }
    return nil
}

// diff returns the output of running diff on b1 and b2.
function diff(b1: [byte], b2: [byte]) -> ([byte], Error) {
    let mutable data: [byte] = nil
    let mutable err: Error = nil
    function() {
        let (f1, _tmp) = os::create_temp("", "testdiff")
        err = _tmp
        if err != nil {
            (data, err) = (nil, err)
            return
        }
        defer os::remove(f1.name())
        defer f1.close()
        let (f2, _tmp_1) = os::create_temp("", "testdiff")
        err = _tmp_1
        if err != nil {
            (data, err) = (nil, err)
            return
        }
        defer os::remove(f2.name())
        defer f2.close()
        f1.write(b1)
        f2.write(b2)
        (data, err) = exec::command("diff", "-u", f1.name(), f2.name()).combined_output()
        if data.length() > 0 {
            err = nil
        }
        return
    }()
    return (data, err)
}

// tdiff logs the diff output to t.Error.
function tdiff(t: &testing::T, a: string, b: string) {
    let (data, err) = diff((a as [byte]), (b as [byte]))
    if err != nil {
        t.error(err)
        return
    }
    t.error((data as string))
}

let module_path_tests = ([struct { input: [byte], expected: string }]) { struct { input: [byte], expected: string } { input: ("module \"github.com/rsc/vgotest\"" as [byte]), expected: "github.com/rsc/vgotest" }, struct { input: [byte], expected: string } { input: ("module github.com/rsc/vgotest" as [byte]), expected: "github.com/rsc/vgotest" }, struct { input: [byte], expected: string } { input: ("module  \"github.com/rsc/vgotest\"" as [byte]), expected: "github.com/rsc/vgotest" }, struct { input: [byte], expected: string } { input: ("module  github.com/rsc/vgotest" as [byte]), expected: "github.com/rsc/vgotest" }, struct { input: [byte], expected: string } { input: ("module `github.com/rsc/vgotest`" as [byte]), expected: "github.com/rsc/vgotest" }, struct { input: [byte], expected: string } { input: ("module \"github.com/rsc/vgotest/v2\"" as [byte]), expected: "github.com/rsc/vgotest/v2" }, struct { input: [byte], expected: string } { input: ("module github.com/rsc/vgotest/v2" as [byte]), expected: "github.com/rsc/vgotest/v2" }, struct { input: [byte], expected: string } { input: ("module \"gopkg.in/yaml.v2\"" as [byte]), expected: "gopkg.in/yaml.v2" }, struct { input: [byte], expected: string } { input: ("module gopkg.in/yaml.v2" as [byte]), expected: "gopkg.in/yaml.v2" }, struct { input: [byte], expected: string } { input: ("module \"gopkg.in/check.v1\"\n" as [byte]), expected: "gopkg.in/check.v1" }, struct { input: [byte], expected: string } { input: ("module \"gopkg.in/check.v1\n\"" as [byte]), expected: "" }, struct { input: [byte], expected: string } { input: ("module gopkg.in/check.v1\n" as [byte]), expected: "gopkg.in/check.v1" }, struct { input: [byte], expected: string } { input: ("module \"gopkg.in/check.v1\"\r\n" as [byte]), expected: "gopkg.in/check.v1" }, struct { input: [byte], expected: string } { input: ("module gopkg.in/check.v1\r\n" as [byte]), expected: "gopkg.in/check.v1" }, struct { input: [byte], expected: string } { input: ("module \"gopkg.in/check.v1\"\n\n" as [byte]), expected: "gopkg.in/check.v1" }, struct { input: [byte], expected: string } { input: ("module gopkg.in/check.v1\n\n" as [byte]), expected: "gopkg.in/check.v1" }, struct { input: [byte], expected: string } { input: ("module \n\"gopkg.in/check.v1\"\n\n" as [byte]), expected: "" }, struct { input: [byte], expected: string } { input: ("module \ngopkg.in/check.v1\n\n" as [byte]), expected: "" }, struct { input: [byte], expected: string } { input: ("module \"gopkg.in/check.v1\"asd" as [byte]), expected: "" }, struct { input: [byte], expected: string } { input: ("module \n\"gopkg.in/check.v1\"\n\n" as [byte]), expected: "" }, struct { input: [byte], expected: string } { input: ("module \ngopkg.in/check.v1\n\n" as [byte]), expected: "" }, struct { input: [byte], expected: string } { input: ("module \"gopkg.in/check.v1\"asd" as [byte]), expected: "" }, struct { input: [byte], expected: string } { input: ("module  \nmodule a/b/c " as [byte]), expected: "a/b/c" }, struct { input: [byte], expected: string } { input: ("module \"   \"" as [byte]), expected: "   " }, struct { input: [byte], expected: string } { input: ("module   " as [byte]), expected: "" }, struct { input: [byte], expected: string } { input: ("module \"  a/b/c  \"" as [byte]), expected: "  a/b/c  " }, struct { input: [byte], expected: string } { input: ("module \"github.com/rsc/vgotest1\" // with a comment" as [byte]), expected: "github.com/rsc/vgotest1" } }

export function test_module_path(t: &testing::T) {
    for test in module_path_tests {
        t.run((test.input as string), function(t_1: &testing::T) {
            let result = module_path(test.input)
            if result != test.expected {
                t_1.fatalf("ModulePath(%q): %s, want %s", (test.input as string), result, test.expected)
            }
        })
    }
}

export function test_parse_versions(t: &testing::T) {
    let tests = ([struct { desc: string, input: string, ok: boolean, lax_ok: boolean }]) { struct { desc: string, input: string, ok: boolean, lax_ok: boolean } { desc: "empty", input: "module m\ngo \n", ok: false }, struct { desc: string, input: string, ok: boolean, lax_ok: boolean } { desc: "one", input: "module m\ngo 1\n", ok: false }, struct { desc: string, input: string, ok: boolean, lax_ok: boolean } { desc: "two", input: "module m\ngo 1.22\n", ok: true }, struct { desc: string, input: string, ok: boolean, lax_ok: boolean } { desc: "three", input: "module m\ngo 1.22.333", ok: true }, struct { desc: string, input: string, ok: boolean, lax_ok: boolean } { desc: "before", input: "module m\ngo v1.2\n", ok: false }, struct { desc: string, input: string, ok: boolean, lax_ok: boolean } { desc: "after", input: "module m\ngo 1.2rc1\n", ok: true }, struct { desc: string, input: string, ok: boolean, lax_ok: boolean } { desc: "space", input: "module m\ngo 1.2 3.4\n", ok: false }, struct { desc: string, input: string, ok: boolean, lax_ok: boolean } { desc: "alt1", input: "module m\ngo 1.2.3\n", ok: true }, struct { desc: string, input: string, ok: boolean, lax_ok: boolean } { desc: "alt2", input: "module m\ngo 1.2rc1\n", ok: true }, struct { desc: string, input: string, ok: boolean, lax_ok: boolean } { desc: "alt3", input: "module m\ngo 1.2beta1\n", ok: true }, struct { desc: string, input: string, ok: boolean, lax_ok: boolean } { desc: "alt4", input: "module m\ngo 1.2.beta1\n", ok: false, lax_ok: true }, struct { desc: string, input: string, ok: boolean, lax_ok: boolean } { desc: "alt1", input: "module m\ngo v1.2.3\n", ok: false, lax_ok: true }, struct { desc: string, input: string, ok: boolean, lax_ok: boolean } { desc: "alt2", input: "module m\ngo v1.2rc1\n", ok: false, lax_ok: true }, struct { desc: string, input: string, ok: boolean, lax_ok: boolean } { desc: "alt3", input: "module m\ngo v1.2beta1\n", ok: false, lax_ok: true }, struct { desc: string, input: string, ok: boolean, lax_ok: boolean } { desc: "alt4", input: "module m\ngo v1.2.beta1\n", ok: false, lax_ok: true }, struct { desc: string, input: string, ok: boolean, lax_ok: boolean } { desc: "alt1", input: "module m\ngo v1.2\n", ok: false, lax_ok: true }, struct { desc: string, input: string, ok: boolean, lax_ok: boolean } { desc: "tool", input: "module m\ntoolchain go1.2\n", ok: true }, struct { desc: string, input: string, ok: boolean, lax_ok: boolean } { desc: "tool1", input: "module m\ntoolchain go1.2.3\n", ok: true }, struct { desc: string, input: string, ok: boolean, lax_ok: boolean } { desc: "tool2", input: "module m\ntoolchain go1.2rc1\n", ok: true }, struct { desc: string, input: string, ok: boolean, lax_ok: boolean } { desc: "tool3", input: "module m\ntoolchain go1.2rc1-gccgo\n", ok: true }, struct { desc: string, input: string, ok: boolean, lax_ok: boolean } { desc: "tool4", input: "module m\ntoolchain default\n", ok: true }, struct { desc: string, input: string, ok: boolean, lax_ok: boolean } { desc: "tool5", input: "module m\ntoolchain inconceivable!\n", ok: false, lax_ok: true } }
    t.run("Strict", function(t_1: &testing::T) {
        for test in tests {
            t_1.run(test.desc, function(t_2: &testing::T) {
                {
                    let (_, err) = parse("go.mod", (test.input as [byte]), nil)
                    if (err == nil) and not test.ok {
                        t_2.error("unexpected success")
                    } else if (err != nil) and test.ok {
                        t_2.errorf("unexpected error: %v", err)
                    }
                }
            })
        }
    })
    t.run("Lax", function(t_3: &testing::T) {
        for test_1 in tests {
            t_3.run(test_1.desc, function(t_4: &testing::T) {
                {
                    let (_, err_1) = parse_lax("go.mod", (test_1.input as [byte]), nil)
                    if (err_1 == nil) and not (test_1.ok or test_1.lax_ok) {
                        t_4.error("unexpected success")
                    } else if (err_1 != nil) and test_1.ok {
                        t_4.errorf("unexpected error: %v", err_1)
                    }
                }
            })
        }
    })
}

export function test_comments(t: &testing::T) {
    for test in ([struct { desc: string, input: string, want: string }]) { struct { desc: string, input: string, want: string } { desc: "comment_only", input: "\n// a\n// b\n", want: "\ncomments before \"// a\"\ncomments before \"// b\"\n" }, struct { desc: string, input: string, want: string } { desc: "line", input: "\n// a\n\n// b\nmodule m // c\n// d\n\n// e\n", want: "\ncomments before \"// a\"\nline before \"// b\"\nline suffix \"// c\"\ncomments before \"// d\"\ncomments before \"// e\"\n" }, struct { desc: string, input: string, want: string } { desc: "block", input: "\n// a\n\n// b\nblock ( // c\n\t// d\n\n\t// e\n\tx // f\n\t// g\n\n\t// h\n) // i\n// j\n\n// k\n", want: "\ncomments before \"// a\"\nblock before \"// b\"\nlparen suffix \"// c\"\nblockline before \"// d\"\nblockline before \"\"\nblockline before \"// e\"\nblockline suffix \"// f\"\nrparen before \"// g\"\nrparen before \"\"\nrparen before \"// h\"\nrparen suffix \"// i\"\ncomments before \"// j\"\ncomments before \"// k\"\n" }, struct { desc: string, input: string, want: string } { desc: "cr_removed", input: "// a\r\r\n", want: "comments before \"// a\\r\"" } } {
        t.run(test.desc, function(t_1: &testing::T) {
            let (f, err) = parse_lax("go.mod", (test.input as [byte]), nil)
            if err != nil {
                t_1.fatal(err)
            }
            let buf = (function() -> &bytes::Buffer { let mutable v = bytes::Buffer {}; return &v })()
            let print_comments = function(prefix: string, cs: &Comments) {
                for c in cs.before {
                    fmt::fprintf(buf, "%s before %q\n", prefix, c.token)
                }
                for c_1 in cs.suffix {
                    fmt::fprintf(buf, "%s suffix %q\n", prefix, c_1.token)
                }
                for c_2 in cs.after {
                    fmt::fprintf(buf, "%s after %q\n", prefix, c_2.token)
                }
            }
            print_comments("file", &f.syntax.Comments)
            for stmt in f.syntax.stmt {
                when stmt is {
                    &CommentBlock as stmt_1 => {
                        print_comments("comments", stmt_1.comment())
                    }
                    &Line as stmt_1 => {
                        print_comments("line", stmt_1.comment())
                    }
                    &LineBlock as stmt_1 => {
                        print_comments("block", stmt_1.comment())
                        print_comments("lparen", stmt_1.l_paren.comment())
                        for line in stmt_1.line {
                            print_comments("blockline", line.comment())
                        }
                        print_comments("rparen", stmt_1.r_paren.comment())
                    }
                }
            }
            let got = strings::trim_space(buf.string())
            let want = strings::trim_space(test.want)
            if got != want {
                t_1.errorf("got:\n%s\nwant:\n%s", got, want)
            }
        })
    }
}

export function test_cleanup(t: &testing::T) {
    for test in ([struct { desc: string, want: string, input: [Expr] }]) { struct { desc: string, want: string, input: [Expr] } { desc: "simple_lines", want: "line: module a\nline: require b v1.0.0\n", input: ([Expr]) { &Line { token: ([string]) { "module", "a" } }, &Line { token: ([string]) { "require", "b", "v1.0.0" } }, &Line { token: nil } } }, struct { desc: string, want: string, input: [Expr] } { desc: "line_block", want: "line: module a\nblock: require\nblockline: b v1.0.0\nblockline: c v1.0.0\n", input: ([Expr]) { &Line { token: ([string]) { "module", "a" } }, &LineBlock { token: ([string]) { "require" }, line: ([&Line]) { &Line { token: ([string]) { "b", "v1.0.0" }, in_block: true }, &Line { token: nil, in_block: true }, &Line { token: ([string]) { "c", "v1.0.0" }, in_block: true } } } } }, struct { desc: string, want: string, input: [Expr] } { desc: "collapse", want: "line: module a\nline: require b v1.0.0\n", input: ([Expr]) { &Line { token: ([string]) { "module", "a" } }, &LineBlock { token: ([string]) { "require" }, line: ([&Line]) { &Line { token: ([string]) { "b", "v1.0.0" }, in_block: true }, &Line { token: nil, in_block: true } } } } } } {
        t.run(test.desc, function(t_1: &testing::T) {
            let syntax = &FileSyntax { stmt: test.input }
            syntax.cleanup()
            let buf = (function() -> &bytes::Buffer { let mutable v = bytes::Buffer {}; return &v })()
            for stmt in syntax.stmt {
                when stmt is {
                    &Line as stmt_1 => {
                        fmt::fprintf(buf, "line: %v\n", strings::join(stmt_1.token, " "))
                    }
                    &LineBlock as stmt_1 => {
                        fmt::fprintf(buf, "block: %v\n", strings::join(stmt_1.token, " "))
                        for line in stmt_1.line {
                            fmt::fprintf(buf, "blockline: %v\n", strings::join(line.token, " "))
                        }
                    }
                }
            }
            let got = strings::trim_space(buf.string())
            let want = strings::trim_space(test.want)
            if got != want {
                t_1.errorf("got:\n%s\nwant:\n%s", got, want)
            }
        })
    }
}

// Issue 45130: File.Cleanup breaks references so future edits do nothing
export function test_cleanup_maintains_refs(t: &testing::T) {
    let line_b = &Line { token: ([string]) { "b", "v1.0.0" }, in_block: true }
    let syntax = &FileSyntax { stmt: ([Expr]) { &LineBlock { token: ([string]) { "require" }, line: ([&Line]) { line_b, &Line { token: nil, in_block: true } } } } }
    syntax.cleanup()
    if syntax.stmt[0] != line_b {
        t.errorf("got:\n%v\nwant:\n%v", syntax.stmt[0], line_b)
    }
}
