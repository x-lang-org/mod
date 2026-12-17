// Copyright 2018 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

// Package modfile implements a parser and formatter for go.mod files.
//
// The go.mod syntax is described in
// https://pkg.go.dev/cmd/go/#hdr-The_go_mod_file.
//
// The [Parse] and [ParseLax] functions both parse a go.mod file and return an
// abstract syntax tree. ParseLax ignores unknown statements and may be used to
// parse go.mod files that may have been developed with newer versions of Go.
//
// The [File] struct returned by Parse and ParseLax represent an abstract
// go.mod file. File has several methods like [File.AddNewRequire] and
// [File.DropReplace] that can be used to programmatically edit a file.
//
// The [Format] function formats a File back to a byte slice which can be
// written to a file.

module modfile

import cmp
import errors
import fmt
import path.filepath
import slices
import strconv
import strings
import unicode
import "golang.org/x/mod/internal/lazyregexp"
import "golang.org/x/mod/module" as module_val
import "golang.org/x/mod/semver"

// A File is the parsed, interpreted form of a go.mod file.
export struct File {
    export module: &Module `json:"Module"`,
    export go: &Go `json:"Go"`,
    export toolchain: &Toolchain `json:"Toolchain"`,
    export godebug: [&Godebug] `json:"Godebug"`,
    export require: [&Require] `json:"Require"`,
    export exclude: [&Exclude] `json:"Exclude"`,
    export replace: [&Replace] `json:"Replace"`,
    export retract: [&Retract] `json:"Retract"`,
    export tool: [&Tool] `json:"Tool"`,
    export ignore: [&Ignore] `json:"Ignore"`,
    export syntax: &FileSyntax `json:"Syntax"`,
}

// A Module is the module statement.
export struct Module {
    export mod: module_val::Version `json:"Mod"`,
    export deprecated: string `json:"Deprecated"`,
    export syntax: &Line `json:"Syntax"`,
}

// A Go is the go statement.
export struct Go {
    export version: string `json:"Version"`,
    export syntax: &Line `json:"Syntax"`,
}

// A Toolchain is the toolchain statement.
export struct Toolchain {
    export name: string `json:"Name"`,
    export syntax: &Line `json:"Syntax"`,
}

// A Godebug is a single godebug key=value statement.
export struct Godebug {
    export key: string `json:"Key"`,
    export value: string `json:"Value"`,
    export syntax: &Line `json:"Syntax"`,
}

// An Exclude is a single exclude statement.
export struct Exclude {
    export mod: module_val::Version `json:"Mod"`,
    export syntax: &Line `json:"Syntax"`,
}

// A Replace is a single replace statement.
export struct Replace {
    export old: module_val::Version `json:"Old"`,
    export new: module_val::Version `json:"New"`,
    export syntax: &Line `json:"Syntax"`,
}

// A Retract is a single retract statement.
export struct Retract {
    export VersionInterval,
    export rationale: string `json:"Rationale"`,
    export syntax: &Line `json:"Syntax"`,
}

// A Tool is a single tool statement.
export struct Tool {
    export path: string `json:"Path"`,
    export syntax: &Line `json:"Syntax"`,
}

// An Ignore is a single ignore statement.
export struct Ignore {
    export path: string `json:"Path"`,
    export syntax: &Line `json:"Syntax"`,
}

// A VersionInterval represents a range of versions with upper and lower bounds.
// Intervals are closed: both bounds are included. When Low is equal to High,
// the interval may refer to a single version ('v1.2.3') or an interval
// ('[v1.2.3, v1.2.3]'); both have the same representation.
export struct VersionInterval {
    export low: string `json:"Low"`,
    export high: string `json:"High"`,
}

// A Require is a single require statement.
export struct Require {
    export mod: module_val::Version `json:"Mod"`,
    export indirect: boolean `json:"Indirect"`,
    export syntax: &Line `json:"Syntax"`,
}

function (r: &Require).mark_removed() {
    r.syntax.mark_removed()
    *r = Require {}
}

function (mutable r: &Require).set_version(v: string) {
    r.mod.version = v
    {
        let mutable line = r.syntax
        if line.token.length() > 0 {
            if line.in_block {
                if (line.Comments.before.length() == 1) and (line.Comments.before[0].token.length() == 0) {
                    line.Comments.before = line.Comments.before[..<0]
                }
                if line.token.length() >= 2 {
                    line.token[1] = v
                }
            } else {
                if line.token.length() >= 3 {
                    line.token[2] = v
                }
            }
        }
    }
}

// setIndirect sets line to have (or not have) a "// indirect" comment.
function (mutable r: &Require).set_indirect(indirect: boolean) {
    r.indirect = indirect
    let mutable line = r.syntax
    if is_indirect(line) == indirect {
        return
    }
    if indirect {
        if line.suffix.length() == 0 {
            line.suffix = ([Comment]) { Comment { token: "// indirect", suffix: true } }
            return
        }
        let mutable com = &line.suffix[0]
        let text = strings::trim_space(strings::trim_prefix(com.token, (slash_slash as string)))
        if text == "" {
            com.token = "// indirect"
            return
        }
        com.token = "// indirect; " + text
        return
    }
    let f = strings::trim_space(strings::trim_prefix(line.suffix[0].token, (slash_slash as string)))
    if f == "indirect" {
        line.suffix = nil
        return
    }
    let mutable com_1 = &line.suffix[0]
    let i = strings::index(com_1.token, "indirect;")
    com_1.token = "//" + com_1.token[i + "indirect;".length()..]
}

// isIndirect reports whether line has a "// indirect" comment,
// meaning it is in go.mod only for its effect on indirect dependencies,
// so that it can be dropped entirely once the effective version of the
// indirect dependency reaches the given minimum version.
function is_indirect(line: &Line) -> boolean {
    if line.suffix.length() == 0 {
        return false
    }
    let f = strings::fields(strings::trim_prefix(line.suffix[0].token, (slash_slash as string)))
    return (((f.length() == 1) and (f[0] == "indirect")) or ((f.length() > 1) and (f[0] == "indirect;")))
}

export function (mutable f: &File).add_module_stmt(path: string) -> Error {
    if f.syntax == nil {
        f.syntax = &FileSyntax {}
    }
    if f.module == nil {
        f.module = &Module { mod: module_val::Version { path: path }, syntax: f.syntax.add_line(nil, "module", auto_quote(path)) }
    } else {
        f.module.mod.path = path
        f.syntax.update_line(f.module.syntax, "module", auto_quote(path))
    }
    return nil
}

export function (mutable f: &File).add_comment(text: string) {
    if f.syntax == nil {
        f.syntax = &FileSyntax {}
    }
    f.syntax.stmt = f.syntax.stmt.appending(&CommentBlock { Comments: Comments { before: ([Comment]) { Comment { token: text } } } })
}

export type VersionFixer = (path: string, version: string) -> (string, Error)

// errDontFix is returned by a VersionFixer to indicate the version should be
// left alone, even if it's not canonical.
let dont_fix_retract: VersionFixer = function(_: string, vers: string) -> (string, Error) {
    return (vers, nil)
}

// Parse parses and returns a go.mod file.
//
// file is the name of the file, used in positions and errors.
//
// data is the content of the file.
//
// fix is an optional function that canonicalizes module versions.
// If fix is nil, all module versions must be canonical ([module.CanonicalVersion]
// must return the same string).
export function parse(file: string, data: [byte], fix: VersionFixer) -> (&File, Error) {
    return parse_to_file(file, data, fix, true)
}

// ParseLax is like Parse but ignores unknown statements.
// It is used when parsing go.mod files other than the main module,
// under the theory that most statement types we add in the future will
// only apply in the main module, like exclude and replace,
// and so we get better gradual deployments if old go commands
// simply ignore those statements when found in go.mod files
// in dependencies.
export function parse_lax(file: string, data: [byte], fix: VersionFixer) -> (&File, Error) {
    return parse_to_file(file, data, fix, false)
}

function parse_to_file(file: string, data: [byte], fix: VersionFixer, strict: boolean) -> (&File, Error) {
    let mutable parsed: &File = nil
    let mutable err: Error = nil
    function() {
        let (fs, _tmp) = parse_1(file, data)
        err = _tmp
        if err != nil {
            (parsed, err) = (nil, err)
            return
        }
        let f = &File { syntax: fs }
        let mutable errs: ErrorList = nil
        defer function() {
            let old_len = errs.length()
            f.fix_retract(fix, &errs)
            if errs.length() > old_len {
                (parsed, err) = (nil, errs)
            }
        }()
        for x in fs.stmt {
            when x is {
                &Line as x_1 => {
                    f.add(&errs, nil, x_1, x_1.token[0], x_1.token[1..], fix, strict)
                }
                &LineBlock as x_1 => {
                    if x_1.token.length() > 1 {
                        if strict {
                            errs = errs.appending(ErrorValue { filename: file, pos: x_1.start, err: fmt::errorf("unknown block type: %s", strings::join(x_1.token, " ")) })
                        }
                        continue
                    }
                    when x_1.token[0] is {
                        _ => {
                            if strict {
                                errs = errs.appending(ErrorValue { filename: file, pos: x_1.start, err: fmt::errorf("unknown block type: %s", strings::join(x_1.token, " ")) })
                            }
                            continue
                        }
                        "module" | "godebug" | "require" | "exclude" | "replace" | "retract" | "tool" | "ignore" => {
                            for l in x_1.line {
                                f.add(&errs, x_1, l, x_1.token[0], l.token, fix, strict)
                            }
                        }
                    }
                }
            }
        }
        if errs.length() > 0 {
            (parsed, err) = (nil, errs)
            return
        }
        (parsed, err) = (f, nil)
        return
    }()
    return (parsed, err)
}

export let go_version_re = lazyregexp::new("^([1-9][0-9]*)\\.(0|[1-9][0-9]*)(\\.(0|[1-9][0-9]*))?([a-z]+[0-9]+)?$")

let lax_go_version_re = lazyregexp::new("^v?(([1-9][0-9]*)\\.(0|[1-9][0-9]*))([^0-9].*)$")

// Toolchains must be named beginning with `go1`,
// like "go1.20.3" or "go1.20.3-gccgo". As a special case, "default" is also permitted.
// Note that this regexp is a much looser condition than go/version.IsValid,
// for forward compatibility.
// (This code has to be work to identify new toolchains even if we tweak the syntax in the future.)
export let toolchain_re = lazyregexp::new("^default$|^go1($|\\.)")

function (mutable f: &File).add(errs: &ErrorList, block: &LineBlock, line: &Line, verb: string, mutable args: [string], fix: VersionFixer, strict: boolean) {
    if not strict {
        when verb is {
            "go" | "module" | "retract" | "require" | "ignore" => {
            }
            _ => {
                return
            }
        }
    }
    let wrap_mod_path_error = function(mod_path: string, err: Error) {
        *errs = (*errs).appending(ErrorValue { filename: f.syntax.name, pos: line.start, mod_path: mod_path, verb: verb, err: err })
    }
    let wrap_error = function(err_1: Error) {
        *errs = (*errs).appending(ErrorValue { filename: f.syntax.name, pos: line.start, err: err_1 })
    }
    let errorf = function(format_1: string, args_1: [any]...) {
        wrap_error(fmt::errorf(format_1, args_1...))
    }
    when verb is {
        _ => {
            errorf("unknown directive: %s", verb)
        }
        "go" => {
            if f.go != nil {
                errorf("repeated go statement")
                return
            }
            if args.length() != 1 {
                errorf("go directive expects exactly one argument")
                return
            } else if not go_version_re.match_string(args[0]) {
                let mutable fixed = false
                if not strict {
                    {
                        let m = lax_go_version_re.find_string_submatch(args[0])
                        if m != nil {
                            args[0] = m[1]
                            fixed = true
                        }
                    }
                }
                if not fixed {
                    errorf("invalid go version '%s': must match format 1.23.0", args[0])
                    return
                }
            }
            f.go = &Go { syntax: line }
            f.go.version = args[0]
        }
        "toolchain" => {
            if f.toolchain != nil {
                errorf("repeated toolchain statement")
                return
            }
            if args.length() != 1 {
                errorf("toolchain directive expects exactly one argument")
                return
            } else if not toolchain_re.match_string(args[0]) {
                errorf("invalid toolchain version '%s': must match format go1.23.0 or default", args[0])
                return
            }
            f.toolchain = &Toolchain { syntax: line }
            f.toolchain.name = args[0]
        }
        "module" => {
            if f.module != nil {
                errorf("repeated module statement")
                return
            }
            let deprecated = parse_deprecation(block, line)
            f.module = &Module { syntax: line, deprecated: deprecated }
            if args.length() != 1 {
                errorf("usage: module module/path")
                return
            }
            let (s, mutable err_2) = parse_string(&args[0])
            if err_2 != nil {
                errorf("invalid quoted string: %v", err_2)
                return
            }
            f.module.mod = module_val::Version { path: s }
        }
        "godebug" => {
            if (args.length() != 1) or strings::contains_any(args[0], "\"`',") {
                errorf("usage: godebug key=value")
                return
            }
            let (key, value, ok) = strings::cut(args[0], "=")
            if not ok {
                errorf("usage: godebug key=value")
                return
            }
            f.godebug = f.godebug.appending(&Godebug { key: key, value: value, syntax: line })
        }
        "require" | "exclude" => {
            if args.length() != 2 {
                errorf("usage: %s module/path v1.2.3", verb)
                return
            }
            let (s_1, mutable err_3) = parse_string(&args[0])
            if err_3 != nil {
                errorf("invalid quoted string: %v", err_3)
                return
            }
            let (v, _tmp) = parse_version(verb, s_1, &args[1], fix)
            err_3 = _tmp
            if err_3 != nil {
                wrap_error(err_3)
                return
            }
            let (path_major, _tmp_1) = module_path_major(s_1)
            err_3 = _tmp_1
            if err_3 != nil {
                wrap_error(err_3)
                return
            }
            {
                let mutable err_4 = module_val::check_path_major(v, path_major)
                if err_4 != nil {
                    wrap_mod_path_error(s_1, err_4)
                    return
                }
            }
            if verb == "require" {
                f.require = f.require.appending(&Require { mod: module_val::Version { path: s_1, version: v }, syntax: line, indirect: is_indirect(line) })
            } else {
                f.exclude = f.exclude.appending(&Exclude { mod: module_val::Version { path: s_1, version: v }, syntax: line })
            }
        }
        "replace" => {
            let (replace, wrappederr) = parse_replace(f.syntax.name, line, verb, args, fix)
            if wrappederr != nil {
                *errs = (*errs).appending(*wrappederr)
                return
            }
            f.replace = f.replace.appending(replace)
        }
        "retract" => {
            let rationale = parse_directive_comment(block, line)
            let (vi, mutable err_5) = parse_version_interval(verb, "", &args, dont_fix_retract)
            if err_5 != nil {
                if strict {
                    wrap_error(err_5)
                    return
                } else {
                    return
                }
            }
            if (args.length() > 0) and strict {
                errorf("unexpected token after version: %q", args[0])
                return
            }
            let retract = &Retract { VersionInterval: vi, rationale: rationale, syntax: line }
            f.retract = f.retract.appending(retract)
        }
        "tool" => {
            if args.length() != 1 {
                errorf("tool directive expects exactly one argument")
                return
            }
            let (s_2, mutable err_6) = parse_string(&args[0])
            if err_6 != nil {
                errorf("invalid quoted string: %v", err_6)
                return
            }
            f.tool = f.tool.appending(&Tool { path: s_2, syntax: line })
        }
        "ignore" => {
            if args.length() != 1 {
                errorf("ignore directive expects exactly one argument")
                return
            }
            let (s_3, mutable err_7) = parse_string(&args[0])
            if err_7 != nil {
                errorf("invalid quoted string: %v", err_7)
                return
            }
            f.ignore = f.ignore.appending(&Ignore { path: s_3, syntax: line })
        }
    }
}

function parse_replace(filename: string, line: &Line, verb: string, args: [string], fix: VersionFixer) -> (&Replace, &ErrorValue) {
    let wrap_mod_path_error = function(mod_path: string, err: Error) -> &ErrorValue {
        return &ErrorValue { filename: filename, pos: line.start, mod_path: mod_path, verb: verb, err: err }
    }
    let wrap_error = function(err_1: Error) -> &ErrorValue {
        return &ErrorValue { filename: filename, pos: line.start, err: err_1 }
    }
    let errorf = function(format_1: string, args_1: [any]...) -> &ErrorValue {
        return wrap_error(fmt::errorf(format_1, args_1...))
    }
    let mutable arrow = 2
    if (args.length() >= 2) and (args[1] == "=>") {
        arrow = 1
    }
    if (args.length() < (arrow + 2)) or (args.length() > (arrow + 3)) or (args[arrow] != "=>") {
        return (nil, errorf("usage: %s module/path [v1.2.3] => other/module v1.4\n\t or %s module/path [v1.2.3] => ../local/directory", verb, verb))
    }
    let (s, mutable err_2) = parse_string(&args[0])
    if err_2 != nil {
        return (nil, errorf("invalid quoted string: %v", err_2))
    }
    let (path_major, _tmp) = module_path_major(s)
    err_2 = _tmp
    if err_2 != nil {
        return (nil, wrap_mod_path_error(s, err_2))
    }
    let mutable v: string = ""
    if arrow == 2 {
        (v, err_2) = parse_version(verb, s, &args[1], fix)
        if err_2 != nil {
            return (nil, wrap_error(err_2))
        }
        {
            let mutable err_3 = module_val::check_path_major(v, path_major)
            if err_3 != nil {
                return (nil, wrap_mod_path_error(s, err_3))
            }
        }
    }
    let (ns, _tmp_1) = parse_string(&args[arrow + 1])
    err_2 = _tmp_1
    if err_2 != nil {
        return (nil, errorf("invalid quoted string: %v", err_2))
    }
    let mutable nv = ""
    if args.length() == (arrow + 2) {
        if not is_directory_path(ns) {
            if strings::contains(ns, "@") {
                return (nil, errorf("replacement module must match format 'path version', not 'path@version'"))
            }
            return (nil, errorf("replacement module without version must be directory path (rooted or starting with . or ..)"))
        }
        if (filepath::SEPARATOR == '/') and strings::contains(ns, "\\") {
            return (nil, errorf("replacement directory appears to be Windows path (on a non-windows system)"))
        }
    }
    if args.length() == (arrow + 3) {
        (nv, err_2) = parse_version(verb, ns, &args[arrow + 2], fix)
        if err_2 != nil {
            return (nil, wrap_error(err_2))
        }
        if is_directory_path(ns) {
            return (nil, errorf("replacement module directory path %q cannot have version", ns))
        }
    }
    return (&Replace { old: module_val::Version { path: s, version: v }, new: module_val::Version { path: ns, version: nv }, syntax: line }, nil)
}

// fixRetract applies fix to each retract directive in f, appending any errors
// to errs.
//
// Most versions are fixed as we parse the file, but for retract directives,
// the relevant module path is the one specified with the module directive,
// and that might appear at the end of the file (or not at all).
function (f: &File).fix_retract(fix: VersionFixer, errs: &ErrorList) {
    if fix == nil {
        return
    }
    let mutable path = ""
    if f.module != nil {
        path = f.module.mod.path
    }
    let mutable r: &Retract = nil
    let wrap_error = function(err: Error) {
        *errs = (*errs).appending(ErrorValue { filename: f.syntax.name, pos: r.syntax.start, err: err })
    }
    for r_1 in f.retract {
        r = r_1
        if path == "" {
            wrap_error(errors::new("no module directive found, so retract cannot be used"))
            return
        }
        let mutable args = r.syntax.token
        if args[0] == "retract" {
            args = args[1..]
        }
        let (vi, err_1) = parse_version_interval("retract", path, &args, fix)
        if err_1 != nil {
            wrap_error(err_1)
        }
        r.VersionInterval = vi
    }
}

function (mutable f: &WorkFile).add(errs: &ErrorList, line: &Line, verb: string, args: [string], fix: VersionFixer) {
    let wrap_error = function(err: Error) {
        *errs = (*errs).appending(ErrorValue { filename: f.syntax.name, pos: line.start, err: err })
    }
    let errorf = function(format_1: string, args_1: [any]...) {
        wrap_error(fmt::errorf(format_1, args_1...))
    }
    when verb is {
        _ => {
            errorf("unknown directive: %s", verb)
        }
        "go" => {
            if f.go != nil {
                errorf("repeated go statement")
                return
            }
            if args.length() != 1 {
                errorf("go directive expects exactly one argument")
                return
            } else if not go_version_re.match_string(args[0]) {
                errorf("invalid go version '%s': must match format 1.23.0", args[0])
                return
            }
            f.go = &Go { syntax: line }
            f.go.version = args[0]
        }
        "toolchain" => {
            if f.toolchain != nil {
                errorf("repeated toolchain statement")
                return
            }
            if args.length() != 1 {
                errorf("toolchain directive expects exactly one argument")
                return
            } else if not toolchain_re.match_string(args[0]) {
                errorf("invalid toolchain version '%s': must match format go1.23.0 or default", args[0])
                return
            }
            f.toolchain = &Toolchain { syntax: line }
            f.toolchain.name = args[0]
        }
        "godebug" => {
            if (args.length() != 1) or strings::contains_any(args[0], "\"`',") {
                errorf("usage: godebug key=value")
                return
            }
            let (key, value, ok) = strings::cut(args[0], "=")
            if not ok {
                errorf("usage: godebug key=value")
                return
            }
            f.godebug = f.godebug.appending(&Godebug { key: key, value: value, syntax: line })
        }
        "use" => {
            if args.length() != 1 {
                errorf("usage: %s local/dir", verb)
                return
            }
            let (s, err_1) = parse_string(&args[0])
            if err_1 != nil {
                errorf("invalid quoted string: %v", err_1)
                return
            }
            f.use = f.use.appending(&Use { path: s, syntax: line })
        }
        "replace" => {
            let (replace, wrappederr) = parse_replace(f.syntax.name, line, verb, args, fix)
            if wrappederr != nil {
                *errs = (*errs).appending(*wrappederr)
                return
            }
            f.replace = f.replace.appending(replace)
        }
    }
}

// IsDirectoryPath reports whether the given path should be interpreted as a directory path.
// Just like on the go command line, relative paths starting with a '.' or '..' path component
// and rooted paths are directory paths; the rest are module paths.
export function is_directory_path(ns: string) -> boolean {
    return (ns == ".") or strings::has_prefix(ns, "./") or strings::has_prefix(ns, ".\\") or (ns == "..") or strings::has_prefix(ns, "../") or strings::has_prefix(ns, "..\\") or strings::has_prefix(ns, "/") or strings::has_prefix(ns, "\\") or ((ns.length() >= 2) and ((('A' <= ns[0]) and (ns[0] <= 'Z')) or (('a' <= ns[0]) and (ns[0] <= 'z'))) and (ns[1] == ':'))
}

// MustQuote reports whether s must be quoted in order to appear as
// a single token in a go.mod line.
export function must_quote(s: string) -> boolean {
    for r in s {
        when r is {
            ' ' | '"' | '\'' | '`' => {
                return true
            }
            '(' | ')' | '[' | ']' | '{' | '}' | ',' => {
                if s.length() > 1 {
                    return true
                }
            }
            _ => {
                if not unicode::is_print(r) {
                    return true
                }
            }
        }
    }
    return (s == "") or strings::contains(s, "//") or strings::contains(s, "/*")
}

// AutoQuote returns s or, if quoting is required for s to appear in a go.mod,
// the quotation of s.
export function auto_quote(s: string) -> string {
    if must_quote(s) {
        return strconv::quote(s)
    }
    return s
}

function parse_version_interval(verb: string, path: string, args: &[string], fix: VersionFixer) -> (VersionInterval, Error) {
    let mutable toks = *args
    if (toks.length() == 0) or (toks[0] == "(") {
        return (VersionInterval {}, fmt::errorf("expected '[' or version"))
    }
    if toks[0] != "[" {
        let (v, mutable err) = parse_version(verb, path, &toks[0], fix)
        if err != nil {
            return (VersionInterval {}, err)
        }
        *args = toks[1..]
        return (VersionInterval { low: v, high: v }, nil)
    }
    toks = toks[1..]
    if toks.length() == 0 {
        return (VersionInterval {}, fmt::errorf("expected version after '['"))
    }
    let (low, mutable err_1) = parse_version(verb, path, &toks[0], fix)
    if err_1 != nil {
        return (VersionInterval {}, err_1)
    }
    toks = toks[1..]
    if (toks.length() == 0) or (toks[0] != ",") {
        return (VersionInterval {}, fmt::errorf("expected ',' after version"))
    }
    toks = toks[1..]
    if toks.length() == 0 {
        return (VersionInterval {}, fmt::errorf("expected version after ','"))
    }
    let (high, _tmp) = parse_version(verb, path, &toks[0], fix)
    err_1 = _tmp
    if err_1 != nil {
        return (VersionInterval {}, err_1)
    }
    toks = toks[1..]
    if (toks.length() == 0) or (toks[0] != "]") {
        return (VersionInterval {}, fmt::errorf("expected ']' after version"))
    }
    toks = toks[1..]
    *args = toks
    return (VersionInterval { low: low, high: high }, nil)
}

function parse_string(s: &string) -> (string, Error) {
    let mutable t = *s
    if strings::has_prefix(t, "\"") {
        let mutable err: Error = nil
        {
            (t, err) = strconv::unquote(t)
            if err != nil {
                return ("", err)
            }
        }
    } else if strings::contains_any(t, "\"'`") {
        return ("", fmt::errorf("unquoted string cannot contain quote"))
    }
    *s = auto_quote(t)
    return (t, nil)
}

let deprecated_re = lazyregexp::new("(?s)(?:^|\\n\\n)Deprecated: *(.*?)(?:$|\\n\\n)")

// parseDeprecation extracts the text of comments on a "module" directive and
// extracts a deprecation message from that.
//
// A deprecation message is contained in a paragraph within a block of comments
// that starts with "Deprecated:" (case sensitive). The message runs until the
// end of the paragraph and does not include the "Deprecated:" prefix. If the
// comment block has multiple paragraphs that start with "Deprecated:",
// parseDeprecation returns the message from the first.
function parse_deprecation(block: &LineBlock, line: &Line) -> string {
    let text = parse_directive_comment(block, line)
    let m = deprecated_re.find_string_submatch(text)
    if m == nil {
        return ""
    }
    return m[1]
}

// parseDirectiveComment extracts the text of comments on a directive.
// If the directive's line does not have comments and is part of a block that
// does have comments, the block's comments are used.
function parse_directive_comment(block: &LineBlock, line: &Line) -> string {
    let mutable comments = line.comment()
    if (block != nil) and (comments.before.length() == 0) and (comments.suffix.length() == 0) {
        comments = block.comment()
    }
    let groups = ([[Comment]]) { comments.before, comments.suffix }
    let mutable lines: [string] = nil
    for g in groups {
        for c in g {
            if not strings::has_prefix(c.token, "//") {
                continue
            }
            lines = lines.appending(strings::trim_space(strings::trim_prefix(c.token, "//")))
        }
    }
    return strings::join(lines, "\n")
}

export type ErrorList = [ErrorValue]

export function (e: ErrorList).error() -> string {
    let mutable err_strs = ([string])::with_length(e.length())
    for (i, err) in e {
        err_strs[i] = err.error()
    }
    return strings::join(err_strs, "\n")
}

export struct ErrorValue {
    export filename: string `json:"Filename"`,
    export pos: Position `json:"Pos"`,
    export verb: string `json:"Verb"`,
    export mod_path: string `json:"ModPath"`,
    export err: Error `json:"Err"`,
}

export function (e: &ErrorValue).error() -> string {
    let mutable pos: string = ""
    if e.pos.line_rune > 1 {
        pos = fmt::sprintf("%s:%d:%d: ", e.filename, e.pos.line, e.pos.line_rune)
    } else if e.pos.line > 0 {
        pos = fmt::sprintf("%s:%d: ", e.filename, e.pos.line)
    } else if e.filename != "" {
        pos = fmt::sprintf("%s: ", e.filename)
    }
    let mutable directive: string = ""
    if e.mod_path != "" {
        directive = fmt::sprintf("%s %s: ", e.verb, e.mod_path)
    } else if e.verb != "" {
        directive = fmt::sprintf("%s: ", e.verb)
    }
    return pos + directive + e.err.error()
}

export function (e: &ErrorValue).unwrap() -> Error {
    return e.err
}

function parse_version(verb: string, path: string, s: &string, fix: VersionFixer) -> (string, Error) {
    let (mutable t, err) = parse_string(s)
    if err != nil {
        return ("", &ErrorValue { verb: verb, mod_path: path, err: &module_val::InvalidVersionError { version: *s, err: err } })
    }
    if fix != nil {
        let (fixed, err_1) = fix(path, t)
        if err_1 != nil {
            {
                let (err_2, ok) = try_as<&module_val::ModuleError>(err_1)
                if ok {
                    return ("", &ErrorValue { verb: verb, mod_path: path, err: err_2.err })
                }
            }
            return ("", err_1)
        }
        t = fixed
    } else {
        let cv = module_val::canonical_version(t)
        if cv == "" {
            return ("", &ErrorValue { verb: verb, mod_path: path, err: &module_val::InvalidVersionError { version: t, err: errors::new("must be of the form v1.2.3") } })
        }
        t = cv
    }
    *s = t
    return (*s, nil)
}

function module_path_major(path: string) -> (string, Error) {
    let (_, major, ok) = module_val::split_path_version(path)
    if not ok {
        return ("", fmt::errorf("invalid module path"))
    }
    return (major, nil)
}

export function (f: &File).format() -> ([byte], Error) {
    return (format(f.syntax), nil)
}

// Cleanup cleans up the file f after any edit operations.
// To avoid quadratic behavior, modifications like [File.DropRequire]
// clear the entry but do not remove it from the slice.
// Cleanup cleans out all the cleared entries.
export function (mutable f: &File).cleanup() {
    let mutable w = 0
    for g in f.godebug {
        if g.key != "" {
            f.godebug[w] = g
            w += 1
        }
    }
    f.godebug = f.godebug[..<w]
    w = 0
    for r in f.require {
        if r.mod.path != "" {
            f.require[w] = r
            w += 1
        }
    }
    f.require = f.require[..<w]
    w = 0
    for x in f.exclude {
        if x.mod.path != "" {
            f.exclude[w] = x
            w += 1
        }
    }
    f.exclude = f.exclude[..<w]
    w = 0
    for r_1 in f.replace {
        if r_1.old.path != "" {
            f.replace[w] = r_1
            w += 1
        }
    }
    f.replace = f.replace[..<w]
    w = 0
    for r_2 in f.retract {
        if (r_2.low != "") or (r_2.high != "") {
            f.retract[w] = r_2
            w += 1
        }
    }
    f.retract = f.retract[..<w]
    f.syntax.cleanup()
}

export function (mutable f: &File).add_go_stmt(version: string) -> Error {
    if not go_version_re.match_string(version) {
        return fmt::errorf("invalid language version %q", version)
    }
    if f.go == nil {
        let mutable hint: Expr = nil
        if (f.module != nil) and (f.module.syntax != nil) {
            hint = f.module.syntax
        } else if f.syntax == nil {
            f.syntax = &FileSyntax {}
        }
        f.go = &Go { version: version, syntax: f.syntax.add_line(hint, "go", version) }
    } else {
        f.go.version = version
        f.syntax.update_line(f.go.syntax, "go", version)
    }
    return nil
}

// DropGoStmt deletes the go statement from the file.
export function (mutable f: &File).drop_go_stmt() {
    if f.go != nil {
        f.go.syntax.mark_removed()
        f.go = nil
    }
}

// DropToolchainStmt deletes the toolchain statement from the file.
export function (mutable f: &File).drop_toolchain_stmt() {
    if f.toolchain != nil {
        f.toolchain.syntax.mark_removed()
        f.toolchain = nil
    }
}

export function (mutable f: &File).add_toolchain_stmt(name: string) -> Error {
    if not toolchain_re.match_string(name) {
        return fmt::errorf("invalid toolchain name %q", name)
    }
    if f.toolchain == nil {
        let mutable hint: Expr = nil
        if (f.go != nil) and (f.go.syntax != nil) {
            hint = f.go.syntax
        } else if (f.module != nil) and (f.module.syntax != nil) {
            hint = f.module.syntax
        }
        f.toolchain = &Toolchain { name: name, syntax: f.syntax.add_line(hint, "toolchain", name) }
    } else {
        f.toolchain.name = name
        f.syntax.update_line(f.toolchain.syntax, "toolchain", name)
    }
    return nil
}

// AddGodebug sets the first godebug line for key to value,
// preserving any existing comments for that line and removing all
// other godebug lines for key.
//
// If no line currently exists for key, AddGodebug adds a new line
// at the end of the last godebug block.
export function (f: &File).add_godebug(key: string, value: string) -> Error {
    let mutable need = true
    for g in f.godebug {
        if g.key == key {
            if need {
                g.value = value
                f.syntax.update_line(g.syntax, "godebug", key + "=" + value)
                need = false
            } else {
                g.syntax.mark_removed()
                *g = Godebug {}
            }
        }
    }
    if need {
        f.add_new_godebug(key, value)
    }
    return nil
}

// addNewGodebug adds a new godebug key=value line at the end
// of the last godebug block, regardless of any existing godebug lines for key.
function (mutable f: &File).add_new_godebug(key: string, value: string) {
    let line = f.syntax.add_line(nil, "godebug", key + "=" + value)
    let g = &Godebug { key: key, value: value, syntax: line }
    f.godebug = f.godebug.appending(g)
}

// AddRequire sets the first require line for path to version vers,
// preserving any existing comments for that line and removing all
// other lines for path.
//
// If no line currently exists for path, AddRequire adds a new line
// at the end of the last require block.
export function (f: &File).add_require(path: string, vers: string) -> Error {
    let mutable need = true
    for r in f.require {
        if r.mod.path == path {
            if need {
                r.mod.version = vers
                f.syntax.update_line(r.syntax, "require", auto_quote(path), vers)
                need = false
            } else {
                r.syntax.mark_removed()
                *r = Require {}
            }
        }
    }
    if need {
        f.add_new_require(path, vers, false)
    }
    return nil
}

// AddNewRequire adds a new require line for path at version vers at the end of
// the last require block, regardless of any existing require lines for path.
export function (mutable f: &File).add_new_require(path: string, vers: string, indirect: boolean) {
    let line = f.syntax.add_line(nil, "require", auto_quote(path), vers)
    let r = &Require { mod: module_val::Version { path: path, version: vers }, syntax: line }
    r.set_indirect(indirect)
    f.require = f.require.appending(r)
}

// SetRequire updates the requirements of f to contain exactly req, preserving
// the existing block structure and line comment contents (except for 'indirect'
// markings) for the first requirement on each named module path.
//
// The Syntax field is ignored for the requirements in req.
//
// Any requirements not already present in the file are added to the block
// containing the last require line.
//
// The requirements in req must specify at most one distinct version for each
// module path.
//
// If any existing requirements may be removed, the caller should call
// [File.Cleanup] after all edits are complete.
export function (f: &File).set_require(req: [&Require]) {
    struct Elem {
        version: string,
        indirect: boolean,
    }
    let mutable need = ({string: Elem})::new()
    for r in req {
        {
            let (prev, dup) = need[r.mod.path]
            if dup and (prev.version != r.mod.version) {
                panic(fmt::errorf("SetRequire called with conflicting versions for path %s (%s and %s)", r.mod.path, prev.version, r.mod.version))
            }
        }
        need[r.mod.path] = Elem { version: r.mod.version, indirect: r.indirect }
    }
    for r_1 in f.require {
        let (e, ok) = need[r_1.mod.path]
        if ok {
            r_1.set_version(e.version)
            r_1.set_indirect(e.indirect)
        } else {
            r_1.mark_removed()
        }
        need.remove(r_1.mod.path)
    }
    for (path, e_1) in need {
        f.add_new_require(path, e_1.version, e_1.indirect)
    }
    f.sort_blocks()
}

// SetRequireSeparateIndirect updates the requirements of f to contain the given
// requirements. Comment contents (except for 'indirect' markings) are retained
// from the first existing requirement for each module path. Like SetRequire,
// SetRequireSeparateIndirect adds requirements for new paths in req,
// updates the version and "// indirect" comment on existing requirements,
// and deletes requirements on paths not in req. Existing duplicate requirements
// are deleted.
//
// As its name suggests, SetRequireSeparateIndirect puts direct and indirect
// requirements into two separate blocks, one containing only direct
// requirements, and the other containing only indirect requirements.
// SetRequireSeparateIndirect may move requirements between these two blocks
// when their indirect markings change. However, SetRequireSeparateIndirect
// won't move requirements from other blocks, especially blocks with comments.
//
// If the file initially has one uncommented block of requirements,
// SetRequireSeparateIndirect will split it into a direct-only and indirect-only
// block. This aids in the transition to separate blocks.
export function (f: &File).set_require_separate_indirect(req: [&Require]) {
    f.set_require_separate_indirect_1(req, false)
}

// SetRequireAtMostTwo is like SetRequireSeparateIndirect but it aggressively
// consolidates all requirements into at most two blocks (one direct, one indirect).
// It ignores existing blocks and comments when deciding where to place requirements.
export function (f: &File).set_require_at_most_two(req: [&Require]) {
    f.set_require_separate_indirect_1(req, true)
}

function (mutable f: &File).set_require_separate_indirect_1(req: [&Require], simplify: boolean) {
    let has_comments = function(c: Comments) -> boolean {
        return (c.before.length() > 0) or (c.after.length() > 0) or (c.suffix.length() > 1) or ((c.suffix.length() == 1) and (strings::trim_space(strings::trim_prefix(c.suffix[0].token, (slash_slash as string))) != "indirect"))
    }
    let move_req = function(mutable r: &Require, mutable block: &LineBlock) {
        let mutable line: &Line = nil
        if r.syntax == nil {
            line = &Line { token: ([string]) { auto_quote(r.mod.path), r.mod.version } }
            r.syntax = line
            if r.indirect {
                r.set_indirect(true)
            }
        } else {
            line = &Line {}
            *line = *r.syntax
            if not line.in_block and (line.token.length() > 0) and (line.token[0] == "require") {
                line.token = line.token[1..]
            }
            r.syntax.token = nil
            r.syntax = line
        }
        line.in_block = true
        block.line = block.line.appending(line)
    }
    let mutable need = ({string: &Require})::new()
    for r_1 in req {
        need[r_1.mod.path] = r_1
    }
    let mutable line_indirect = ({&Line: boolean})::new()
    for r_2 in f.require {
        {
            let n = need[r_2.mod.path]
            if n != nil {
                line_indirect[r_2.syntax] = n.indirect
            }
        }
    }
    // We may insert new requirements into the last uncommented
    // direct-only and indirect-only blocks. We may also move requirements
    // to the opposite block if their indirect markings change.
    let mutable last_direct_index = -1
    let mutable last_indirect_index = -1
    // If there are no direct-only or indirect-only blocks, a new block may
    // be inserted after the last require line or block.
    let mutable last_require_index = -1
    // If there's only one require line or block, and it's uncommented,
    // we'll move its requirements to the direct-only or indirect-only blocks.
    let mutable require_line_or_block_count = 0
    // Track the block each requirement belongs to (if any) so we can
    // move them later.
    let mutable line_to_block = ({&Line: &LineBlock})::new()
    let direct_block_comments: [Comment] = nil
    let indirect_block_comments: [Comment] = nil
    for (i, stmt) in f.syntax.stmt {
        when stmt is {
            &Line as stmt_1 => {
                if (stmt_1.token.length() == 0) or (stmt_1.token[0] != "require") {
                    continue
                }
                last_require_index = i
                require_line_or_block_count += 1
                if not has_comments(stmt_1.Comments) {
                    if is_indirect(stmt_1) {
                        last_indirect_index = i
                    } else {
                        last_direct_index = i
                    }
                }
            }
            &LineBlock as stmt_1 => {
                if (stmt_1.token.length() == 0) or (stmt_1.token[0] != "require") {
                    continue
                }
                last_require_index = i
                require_line_or_block_count += 1
                let mutable all_direct = (stmt_1.line.length() > 0) and not has_comments(stmt_1.Comments)
                let mutable all_indirect = (stmt_1.line.length() > 0) and not has_comments(stmt_1.Comments)
                for line_1 in stmt_1.line {
                    line_to_block[line_1] = stmt_1
                    if has_comments(line_1.Comments) {
                        all_direct = false
                        all_indirect = false
                    } else if is_indirect(line_1) {
                        all_direct = false
                    } else {
                        all_indirect = false
                    }
                }
                if all_direct {
                    last_direct_index = i
                }
                if all_indirect {
                    last_indirect_index = i
                }
                if simplify {
                    let mutable any_direct = false
                    for line_2 in stmt_1.line {
                        {
                            let (ind, ok) = line_indirect[line_2]
                            if ok and not ind {
                                any_direct = true
                                break
                            }
                        }
                    }
                    let mutable target = &direct_block_comments
                    if not any_direct and (stmt_1.line.length() > 0) {
                        target = &indirect_block_comments
                    }
                    if ((*target).length() > 0) and (stmt_1.Comments.before.length() > 0) {
                        *target = (*target).appending(Comment { token: "//" })
                    }
                    *target = (*target).extend(stmt_1.Comments.before)
                    stmt_1.Comments.before = nil
                }
            }
        }
    }
    let one_flat_uncommented_block = (require_line_or_block_count == 1) and not has_comments(*f.syntax.stmt[last_require_index].comment())
    let insert_block = function(i_1: integer) -> &LineBlock {
        let block_1 = &LineBlock { token: ([string]) { "require" } }
        f.syntax.stmt = f.syntax.stmt.appending(nil)
        f.syntax.stmt[i_1 + 1..].copy_from(f.syntax.stmt[i_1..])
        f.syntax.stmt[i_1] = block_1
        return block_1
    }
    let ensure_block = function(i_2: integer) -> &LineBlock {
        when f.syntax.stmt[i_2] is {
            &LineBlock as stmt_2 => {
                return stmt_2
            }
            &Line as stmt_2 => {
                let block_2 = &LineBlock { token: ([string]) { "require" }, line: ([&Line]) { stmt_2 } }
                stmt_2.token = stmt_2.token[1..]
                stmt_2.in_block = true
                f.syntax.stmt[i_2] = block_2
                return block_2
            }
            _ => {
                let mutable stmt_2 = f.syntax.stmt[i_2]
                panic(fmt::sprintf("unexpected statement: %v", stmt_2))
            }
        }
    }
    let mutable last_direct_block: &LineBlock = nil
    if last_direct_index < 0 {
        if last_indirect_index >= 0 {
            last_direct_index = last_indirect_index
            last_indirect_index += 1
        } else if last_require_index >= 0 {
            last_direct_index = last_require_index + 1
        } else {
            last_direct_index = f.syntax.stmt.length()
        }
        last_direct_block = insert_block(last_direct_index)
    } else {
        last_direct_block = ensure_block(last_direct_index)
    }
    let mutable last_indirect_block: &LineBlock = nil
    if last_indirect_index < 0 {
        last_indirect_index = last_direct_index + 1
        last_indirect_block = insert_block(last_indirect_index)
    } else {
        last_indirect_block = ensure_block(last_indirect_index)
    }
    if simplify {
        if direct_block_comments.length() > 0 {
            last_direct_block.Comments.before = last_direct_block.Comments.before.extend(direct_block_comments)
        }
        if indirect_block_comments.length() > 0 {
            last_indirect_block.Comments.before = last_indirect_block.Comments.before.extend(indirect_block_comments)
        }
    }
    let mutable have = ({string: &Require})::new()
    for r_3 in f.require {
        let path = r_3.mod.path
        if (need[path] == nil) or (have[path] != nil) {
            r_3.mark_removed()
            continue
        }
        have[r_3.mod.path] = r_3
        r_3.set_version(need[path].mod.version)
        r_3.set_indirect(need[path].indirect)
        if need[path].indirect and (simplify or one_flat_uncommented_block or (line_to_block[r_3.syntax] == last_direct_block)) {
            move_req(r_3, last_indirect_block)
        } else if not need[path].indirect and (simplify or one_flat_uncommented_block or (line_to_block[r_3.syntax] == last_indirect_block)) {
            move_req(r_3, last_direct_block)
        }
    }
    for (path_1, r_4) in need {
        if have[path_1] == nil {
            if r_4.indirect {
                move_req(r_4, last_indirect_block)
            } else {
                move_req(r_4, last_direct_block)
            }
            f.require = f.require.appending(r_4)
        }
    }
    f.sort_blocks()
}

export function (f: &File).drop_godebug(key: string) -> Error {
    for g in f.godebug {
        if g.key == key {
            g.syntax.mark_removed()
            *g = Godebug {}
        }
    }
    return nil
}

export function (f: &File).drop_require(path: string) -> Error {
    for r in f.require {
        if r.mod.path == path {
            r.syntax.mark_removed()
            *r = Require {}
        }
    }
    return nil
}

// AddExclude adds an exclude statement to the mod file. Errors if the provided
// version is not a canonical version string
export function (mutable f: &File).add_exclude(path: string, vers: string) -> Error {
    {
        let err = check_canonical_version(path, vers)
        if err != nil {
            return err
        }
    }
    let mutable hint: &Line = nil
    for x in f.exclude {
        if (x.mod.path == path) and (x.mod.version == vers) {
            return nil
        }
        if x.mod.path == path {
            hint = x.syntax
        }
    }
    f.exclude = f.exclude.appending(&Exclude { mod: module_val::Version { path: path, version: vers }, syntax: f.syntax.add_line(hint, "exclude", auto_quote(path), vers) })
    return nil
}

export function (f: &File).drop_exclude(path: string, vers: string) -> Error {
    for x in f.exclude {
        if (x.mod.path == path) and (x.mod.version == vers) {
            x.syntax.mark_removed()
            *x = Exclude {}
        }
    }
    return nil
}

export function (f: &File).add_replace(old_path: string, old_vers: string, new_path: string, new_vers: string) -> Error {
    return add_replace(f.syntax, &f.replace, old_path, old_vers, new_path, new_vers)
}

function add_replace(syntax: &FileSyntax, replace: &[&Replace], old_path: string, old_vers: string, new_path: string, new_vers: string) -> Error {
    let mutable need = true
    let old = module_val::Version { path: old_path, version: old_vers }
    let new_1 = module_val::Version { path: new_path, version: new_vers }
    let mutable tokens = ([string]) { "replace", auto_quote(old_path) }
    if old_vers != "" {
        tokens = tokens.appending(old_vers)
    }
    tokens = tokens.appending_all(["=>", auto_quote(new_path)])
    if new_vers != "" {
        tokens = tokens.appending(new_vers)
    }
    let mutable hint: &Line = nil
    for r in *replace {
        if (r.old.path == old_path) and ((old_vers == "") or (r.old.version == old_vers)) {
            if need {
                r.new = new_1
                syntax.update_line(r.syntax, tokens...)
                need = false
                continue
            }
            r.syntax.mark_removed()
            *r = Replace {}
        }
        if r.old.path == old_path {
            hint = r.syntax
        }
    }
    if need {
        *replace = (*replace).appending(&Replace { old: old, new: new_1, syntax: syntax.add_line(hint, tokens...) })
    }
    return nil
}

export function (f: &File).drop_replace(old_path: string, old_vers: string) -> Error {
    for r in f.replace {
        if (r.old.path == old_path) and (r.old.version == old_vers) {
            r.syntax.mark_removed()
            *r = Replace {}
        }
    }
    return nil
}

// AddRetract adds a retract statement to the mod file. Errors if the provided
// version interval does not consist of canonical version strings
export function (f: &File).add_retract(vi: VersionInterval, rationale: string) -> Error {
    let mutable path: string = ""
    if f.module != nil {
        path = f.module.mod.path
    }
    {
        let err = check_canonical_version(path, vi.high)
        if err != nil {
            return err
        }
    }
    {
        let err_1 = check_canonical_version(path, vi.low)
        if err_1 != nil {
            return err_1
        }
    }
    let mutable r = &Retract { VersionInterval: vi }
    if vi.low == vi.high {
        r.syntax = f.syntax.add_line(nil, "retract", auto_quote(vi.low))
    } else {
        r.syntax = f.syntax.add_line(nil, "retract", "[", auto_quote(vi.low), ",", auto_quote(vi.high), "]")
    }
    if rationale != "" {
        for line in strings::split_seq(rationale, "\n") {
            let com = Comment { token: "// " + line }
            r.syntax.comment().before = r.syntax.comment().before.appending(com)
        }
    }
    return nil
}

export function (f: &File).drop_retract(vi: VersionInterval) -> Error {
    for r in f.retract {
        if r.VersionInterval == vi {
            r.syntax.mark_removed()
            *r = Retract {}
        }
    }
    return nil
}

// AddTool adds a new tool directive with the given path.
// It does nothing if the tool line already exists.
export function (mutable f: &File).add_tool(path: string) -> Error {
    for t in f.tool {
        if t.path == path {
            return nil
        }
    }
    f.tool = f.tool.appending(&Tool { path: path, syntax: f.syntax.add_line(nil, "tool", path) })
    f.sort_blocks()
    return nil
}

// DropTool removes a tool directive with the given path.
// It does nothing if no such tool directive exists.
export function (f: &File).drop_tool(path: string) -> Error {
    for t in f.tool {
        if t.path == path {
            t.syntax.mark_removed()
            *t = Tool {}
        }
    }
    return nil
}

// AddIgnore adds a new ignore directive with the given path.
// It does nothing if the ignore line already exists.
export function (mutable f: &File).add_ignore(path: string) -> Error {
    for t in f.ignore {
        if t.path == path {
            return nil
        }
    }
    f.ignore = f.ignore.appending(&Ignore { path: path, syntax: f.syntax.add_line(nil, "ignore", path) })
    f.sort_blocks()
    return nil
}

// DropIgnore removes an ignore directive with the given path.
// It does nothing if no such ignore directive exists.
export function (f: &File).drop_ignore(path: string) -> Error {
    for t in f.ignore {
        if t.path == path {
            t.syntax.mark_removed()
            *t = Ignore {}
        }
    }
    return nil
}

export function (f: &File).sort_blocks() {
    f.remove_dups()
    const SEMANTIC_SORT_FOR_EXCLUDE_VERSION_V = "v1.21"
    let use_semantic_sort_for_exclude = (f.go != nil) and (semver::compare("v" + f.go.version, SEMANTIC_SORT_FOR_EXCLUDE_VERSION_V) >= 0)
    for stmt in f.syntax.stmt {
        let (block, ok) = try_as<&LineBlock>(stmt)
        if not ok {
            continue
        }
        let mutable less = compare_line
        if (block.token[0] == "exclude") and use_semantic_sort_for_exclude {
            less = compare_line_exclude
        } else if block.token[0] == "retract" {
            less = compare_line_retract
        }
        slices::sort_stable_func(block.line, less)
    }
}

// removeDups removes duplicate exclude, replace and tool directives.
//
// Earlier exclude and tool directives take priority.
//
// Later replace directives take priority.
//
// require directives are not de-duplicated. That's left up to higher-level
// logic (MVS).
//
// retract directives are not de-duplicated since comments are
// meaningful, and versions may be retracted multiple times.
function (f: &File).remove_dups() {
    remove_dups(f.syntax, &f.exclude, &f.replace, &f.tool, &f.ignore)
}

function remove_dups(mutable syntax: &FileSyntax, exclude: &[&Exclude], replace: &[&Replace], tool: &[&Tool], ignore: &[&Ignore]) {
    let mutable kill = ({&Line: boolean})::new()
    if exclude != nil {
        let mutable have_exclude = ({module_val::Version: boolean})::new()
        for x in *exclude {
            if have_exclude[x.mod] {
                kill[x.syntax] = true
                continue
            }
            have_exclude[x.mod] = true
        }
        let mutable excl: [&Exclude] = nil
        for x_1 in *exclude {
            if not kill[x_1.syntax] {
                excl = excl.appending(x_1)
            }
        }
        *exclude = excl
    }
    let mutable have_replace = ({module_val::Version: boolean})::new()
    for (_, x_2) in slices::backward(*replace) {
        if have_replace[x_2.old] {
            kill[x_2.syntax] = true
            continue
        }
        have_replace[x_2.old] = true
    }
    let mutable repl: [&Replace] = nil
    for x_3 in *replace {
        if not kill[x_3.syntax] {
            repl = repl.appending(x_3)
        }
    }
    *replace = repl
    if tool != nil {
        let mutable have_tool = ({string: boolean})::new()
        for t in *tool {
            if have_tool[t.path] {
                kill[t.syntax] = true
                continue
            }
            have_tool[t.path] = true
        }
        let mutable new_tool: [&Tool] = nil
        for t_1 in *tool {
            if not kill[t_1.syntax] {
                new_tool = new_tool.appending(t_1)
            }
        }
        *tool = new_tool
    }
    if ignore != nil {
        let mutable have_ignore = ({string: boolean})::new()
        for i in *ignore {
            if have_ignore[i.path] {
                kill[i.syntax] = true
                continue
            }
            have_ignore[i.path] = true
        }
        let mutable new_ignore: [&Ignore] = nil
        for i_1 in *ignore {
            if not kill[i_1.syntax] {
                new_ignore = new_ignore.appending(i_1)
            }
        }
        *ignore = new_ignore
    }
    let mutable stmts: [Expr] = nil
    for stmt in syntax.stmt {
        when stmt is {
            &Line as stmt_1 => {
                if kill[stmt_1] {
                    continue
                }
            }
            &LineBlock as stmt_1 => {
                let mutable lines: [&Line] = nil
                for line in stmt_1.line {
                    if not kill[line] {
                        lines = lines.appending(line)
                    }
                }
                stmt_1.line = lines
                if lines.length() == 0 {
                    continue
                }
            }
        }
        stmts = stmts.appending(stmt)
    }
    syntax.stmt = stmts
}

// compareLine compares li and lj. It sorts lexicographically without assigning
// any special meaning to tokens.
function compare_line(li: &Line, lj: &Line) -> integer {
    {
        let mutable k = 0
        while (k < li.token.length()) and (k < lj.token.length()) {
            if li.token[k] != lj.token[k] {
                return cmp::compare(li.token[k], lj.token[k])
            }
            k += 1
        }
    }
    return cmp::compare(li.token.length(), lj.token.length())
}

// compareLineExclude compares li and lj for lines in an "exclude" block.
function compare_line_exclude(li: &Line, lj: &Line) -> integer {
    if (li.token.length() != 2) or (lj.token.length() != 2) {
        return compare_line(li, lj)
    }
    {
        let (pi, pj) = (li.token[0], lj.token[0])
        if pi != pj {
            return cmp::compare(pi, pj)
        }
    }
    return semver::compare(li.token[1], lj.token[1])
}

// compareLineRetract compares li and lj for lines in a "retract" block.
// It treats each line as a version interval. Single versions are compared as
// if they were intervals with the same low and high version.
// Intervals are sorted in descending order, first by low version, then by
// high version, using [semver.Compare].
function compare_line_retract(li: &Line, lj: &Line) -> integer {
    let interval = function(l: &Line) -> VersionInterval {
        if l.token.length() == 1 {
            return VersionInterval { low: l.token[0], high: l.token[0] }
        } else if (l.token.length() == 5) and (l.token[0] == "[") and (l.token[2] == ",") and (l.token[4] == "]") {
            return VersionInterval { low: l.token[1], high: l.token[3] }
        } else {
            return VersionInterval {}
        }
    }
    let vii = interval(li)
    let vij = interval(lj)
    {
        let cmp_1 = semver::compare(vii.low, vij.low)
        if cmp_1 != 0 {
            return -cmp_1
        }
    }
    return -semver::compare(vii.high, vij.high)
}

// checkCanonicalVersion returns a non-nil error if vers is not a canonical
// version string or does not match the major version of path.
//
// If path is non-empty, the error text suggests a format with a major version
// corresponding to the path.
function check_canonical_version(path: string, vers: string) -> Error {
    let (_, path_major, path_major_ok) = module_val::split_path_version(path)
    if (vers == "") or (vers != module_val::canonical_version(vers)) {
        if path_major == "" {
            return &module_val::InvalidVersionError { version: vers, err: fmt::errorf("must be of the form v1.2.3") }
        }
        return &module_val::InvalidVersionError { version: vers, err: fmt::errorf("must be of the form %s.2.3", module_val::path_major_prefix(path_major)) }
    }
    if path_major_ok {
        {
            let err = module_val::check_path_major(vers, path_major)
            if err != nil {
                if path_major == "" {
                    return &module_val::InvalidVersionError { version: vers, err: fmt::errorf("should be %s+incompatible (or module %s/%v)", vers, path, semver::major(vers)) }
                }
                return err
            }
        }
    }
    return nil
}
