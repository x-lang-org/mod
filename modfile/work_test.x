// Copyright 2021 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module modfile

import bytes
import os
import path.filepath
import strings
import testing

// TODO(#45713): Update these tests once AddUse sets the module path.
let work_add_use_tests = ([struct { desc: string, in: string, path: string, module_path: string, out: string }]) { struct { desc: string, in: string, path: string, module_path: string, out: string } { desc: "empty", in: "", path: "foo", module_path: "bar", out: "use foo" }, struct { desc: string, in: string, path: string, module_path: string, out: string } { desc: "go_stmt_only", in: "go 1.17\n\t\t", path: "foo", module_path: "bar", out: "go 1.17\n\t\tuse foo\n\t\t" }, struct { desc: string, in: string, path: string, module_path: string, out: string } { desc: "use_line_present", in: "go 1.17\n\t\tuse baz", path: "foo", module_path: "bar", out: "go 1.17\n\t\tuse (\n\t\t\tbaz\n\t\t  foo\n\t\t)\n\t\t" }, struct { desc: string, in: string, path: string, module_path: string, out: string } { desc: "use_block_present", in: "go 1.17\n\t\tuse (\n\t\t\tbaz\n\t\t\tquux\n\t\t)\n\t\t", path: "foo", module_path: "bar", out: "go 1.17\n\t\tuse (\n\t\t\tbaz\n\t\t  quux\n\t\t\tfoo\n\t\t)\n\t\t" }, struct { desc: string, in: string, path: string, module_path: string, out: string } { desc: "use_and_replace_present", in: "go 1.17\n\t\tuse baz\n\t\treplace a => ./b\n\t\t", path: "foo", module_path: "bar", out: "go 1.17\n\t\tuse (\n\t\t\tbaz\n\t\t\tfoo\n\t\t)\n\t\treplace a => ./b\n\t\t" } }

let work_drop_use_tests = ([struct { desc: string, in: string, path: string, out: string }]) { struct { desc: string, in: string, path: string, out: string } { desc: "empty", in: "", path: "foo", out: "" }, struct { desc: string, in: string, path: string, out: string } { desc: "go_stmt_only", in: "go 1.17\n\t\t", path: "foo", out: "go 1.17\n\t\t" }, struct { desc: string, in: string, path: string, out: string } { desc: "single_use", in: "go 1.17\n\t\tuse foo", path: "foo", out: "go 1.17\n\t\t" }, struct { desc: string, in: string, path: string, out: string } { desc: "use_block", in: "go 1.17\n\t\tuse (\n\t\t\tfoo\n\t\t\tbar\n\t\t\tbaz\n\t\t)", path: "bar", out: "go 1.17\n\t\tuse (\n\t\t\tfoo\n\t\t\tbaz\n\t\t)" }, struct { desc: string, in: string, path: string, out: string } { desc: "use_multi", in: "go 1.17\n\t\tuse (\n\t\t\tfoo\n\t\t\tbar\n\t\t\tbaz\n\t\t)\n\t\tuse foo\n\t\tuse quux\n\t\tuse foo", path: "foo", out: "go 1.17\n\t\tuse (\n\t\t\tbar\n\t\t\tbaz\n\t\t)\n\t\tuse quux" } }

let work_add_go_tests = ([struct { desc: string, in: string, version: string, out: string }]) { struct { desc: string, in: string, version: string, out: string } { desc: "empty", in: "", version: "1.17", out: "go 1.17\n\t\t" }, struct { desc: string, in: string, version: string, out: string } { desc: "comment", in: "// this is a comment", version: "1.17", out: "// this is a comment\n\n\t\tgo 1.17" }, struct { desc: string, in: string, version: string, out: string } { desc: "use_after_replace", in: "\n\t\treplace example.com/foo => ../bar\n\t\tuse foo\n\t\t", version: "1.17", out: "\n\t\tgo 1.17\n\t\treplace example.com/foo => ../bar\n\t\tuse foo\n\t\t" }, struct { desc: string, in: string, version: string, out: string } { desc: "use_before_replace", in: "use foo\n\t\treplace example.com/foo => ../bar\n\t\t", version: "1.17", out: "\n\t\tgo 1.17\n\t\tuse foo\n\t\treplace example.com/foo => ../bar\n\t\t" }, struct { desc: string, in: string, version: string, out: string } { desc: "use_only", in: "use foo\n\t\t", version: "1.17", out: "\n\t\tgo 1.17\n\t\tuse foo\n\t\t" }, struct { desc: string, in: string, version: string, out: string } { desc: "already_have_go", in: "go 1.17\n\t\t", version: "1.18", out: "\n\t\tgo 1.18\n\t\t" } }

let work_add_toolchain_tests = ([struct { desc: string, in: string, version: string, out: string }]) { struct { desc: string, in: string, version: string, out: string } { desc: "empty", in: "", version: "go1.17", out: "toolchain go1.17\n\t\t" }, struct { desc: string, in: string, version: string, out: string } { desc: "aftergo", in: "// this is a comment\n\t\tuse foo\n\n\t\tgo 1.17\n\n\t\tuse bar\n\t\t", version: "go1.17", out: "// this is a comment\n\t\tuse foo\n\n\t\tgo 1.17\n\n\t\ttoolchain go1.17\n\n\t\tuse bar\n\t\t" }, struct { desc: string, in: string, version: string, out: string } { desc: "already_have_toolchain", in: "go 1.17\n\n\t\ttoolchain go1.18\n\t\t", version: "go1.19", out: "go 1.17\n\n\t\ttoolchain go1.19\n\t\t" } }

let work_sort_blocks_tests = ([struct { desc: string, in: string, out: string }]) { struct { desc: string, in: string, out: string } { desc: "use_duplicates_not_removed", in: "go 1.17\n\t\tuse foo\n\t\tuse bar\n\t\tuse (\n\t\t\tfoo\n\t\t)", out: "go 1.17\n\t\tuse foo\n\t\tuse bar\n\t\tuse (\n\t\t\tfoo\n\t\t)" }, struct { desc: string, in: string, out: string } { desc: "replace_duplicates_removed", in: "go 1.17\n\t\tuse foo\n\t\treplace x.y/z v1.0.0 => ./a\n\t\treplace x.y/z v1.1.0 => ./b\n\t\treplace (\n\t\t\tx.y/z v1.0.0 => ./c\n\t\t)\n\t\t", out: "go 1.17\n\t\tuse foo\n\t\treplace x.y/z v1.1.0 => ./b\n\t\treplace (\n\t\t\tx.y/z v1.0.0 => ./c\n\t\t)\n\t\t" } }

export function test_add_use(t: &testing::T) {
    for tt in work_add_use_tests {
        t.run(tt.desc, function(t_1: &testing::T) {
            test_work_edit(t_1, tt.in, tt.out, function(f: &WorkFile) -> Error {
                return f.add_use(tt.path, tt.module_path)
            })
        })
    }
}

export function test_drop_use(t: &testing::T) {
    for tt in work_drop_use_tests {
        t.run(tt.desc, function(t_1: &testing::T) {
            test_work_edit(t_1, tt.in, tt.out, function(f: &WorkFile) -> Error {
                {
                    let err = f.drop_use(tt.path)
                    if err != nil {
                        return err
                    }
                }
                f.cleanup()
                return nil
            })
        })
    }
}

export function test_work_add_go(t: &testing::T) {
    for tt in work_add_go_tests {
        t.run(tt.desc, function(t_1: &testing::T) {
            test_work_edit(t_1, tt.in, tt.out, function(f: &WorkFile) -> Error {
                return f.add_go_stmt(tt.version)
            })
        })
    }
}

export function test_work_add_toolchain(t: &testing::T) {
    for tt in work_add_toolchain_tests {
        t.run(tt.desc, function(t_1: &testing::T) {
            test_work_edit(t_1, tt.in, tt.out, function(f: &WorkFile) -> Error {
                return f.add_toolchain_stmt(tt.version)
            })
        })
    }
}

export function test_work_sort_blocks(t: &testing::T) {
    for tt in work_sort_blocks_tests {
        t.run(tt.desc, function(t_1: &testing::T) {
            test_work_edit(t_1, tt.in, tt.out, function(f: &WorkFile) -> Error {
                f.sort_blocks()
                return nil
            })
        })
    }
}

export function test_work_add_godebug(t: &testing::T) {
    for tt in add_godebug_tests {
        t.run(tt.desc, function(t_1: &testing::T) {
            let in = strings::replace_all(tt.in, "module m", "use foo")
            let out = strings::replace_all(tt.out, "module m", "use foo")
            test_work_edit(t_1, in, out, function(f: &WorkFile) -> Error {
                let err = f.add_godebug(tt.key, tt.value)
                f.cleanup()
                return err
            })
        })
    }
}

export function test_work_drop_godebug(t: &testing::T) {
    for tt in drop_godebug_tests {
        t.run(tt.desc, function(t_1: &testing::T) {
            let in = strings::replace_all(tt.in, "module m", "use foo")
            let out = strings::replace_all(tt.out, "module m", "use foo")
            test_work_edit(t_1, in, out, function(f: &WorkFile) -> Error {
                f.drop_godebug(tt.key)
                f.cleanup()
                return nil
            })
        })
    }
}

// Test that when files in the testdata directory are parsed
// and printed and parsed again, we get the same parse tree
// both times.
export function test_work_print_parse(t: &testing::T) {
    let (outs, mutable err) = filepath::glob("testdata/work/*")
    if err != nil {
        t.fatal(err)
    }
    for out in outs {
        let name = filepath::base(out)
        t.run(name, function(t_1: &testing::T) {
            t_1.parallel()
            let (data, mutable err_1) = os::read_file(out)
            if err_1 != nil {
                t_1.fatal(err_1)
            }
            let base = "testdata/work/" + filepath::base(out)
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
            let (pf1, _tmp_2) = parse_work(base, data, nil)
            err_1 = _tmp_2
            if err_1 != nil {
                t_1.errorf("should parse %v: %v", base, err_1)
            }
            if err_1 == nil {
                let (pf2, mutable err_3) = parse_work(base, ndata, nil)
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
                let ndata2 = format(pf1.syntax)
                let (pf3, _tmp_3) = parse_work(base, ndata2, nil)
                err_3 = _tmp_3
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

function test_work_edit(t: &testing::T, in: string, want: string, transform: (f: &WorkFile) -> Error) -> &WorkFile {
    t.helper()
    let parse_2 = parse_work
    let (f, mutable err) = parse_2("in", (in as [byte]), nil)
    if err != nil {
        t.fatal(err)
    }
    let (g, _tmp) = parse_2("out", (want as [byte]), nil)
    err = _tmp
    if err != nil {
        t.fatal(err)
    }
    let golden = format(g.syntax)
    {
        let mutable err_1 = transform(f)
        if err_1 != nil {
            t.fatal(err_1)
        }
    }
    let out = format(f.syntax)
    if err != nil {
        t.fatal(err)
    }
    if not bytes::equal(out, golden) {
        t.errorf("have:\n%s\nwant:\n%s", out, golden)
    }
    return f
}
