// Copyright 2021 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module modfile

import fmt
import slices
import strings

// A WorkFile is the parsed, interpreted form of a go.work file.
export struct WorkFile {
    export go: &Go `json:"Go"`,
    export toolchain: &Toolchain `json:"Toolchain"`,
    export godebug: [&Godebug] `json:"Godebug"`,
    export use: [&Use] `json:"Use"`,
    export replace: [&Replace] `json:"Replace"`,
    export syntax: &FileSyntax `json:"Syntax"`,
}

// A Use is a single directory statement.
export struct Use {
    export path: string `json:"Path"`,
    export module_path: string `json:"ModulePath"`,
    export syntax: &Line `json:"Syntax"`,
}

// ParseWork parses and returns a go.work file.
//
// file is the name of the file, used in positions and errors.
//
// data is the content of the file.
//
// fix is an optional function that canonicalizes module versions.
// If fix is nil, all module versions must be canonical ([module.CanonicalVersion]
// must return the same string).
export function parse_work(file: string, data: [byte], fix: VersionFixer) -> (&WorkFile, Error) {
    let (fs, err) = parse_1(file, data)
    if err != nil {
        return (nil, err)
    }
    let f = &WorkFile { syntax: fs }
    let mutable errs: ErrorList = nil
    for x in fs.stmt {
        when x is {
            &Line as x_1 => {
                f.add(&errs, x_1, x_1.token[0], x_1.token[1..], fix)
            }
            &LineBlock as x_1 => {
                if x_1.token.length() > 1 {
                    errs = errs.appending(ErrorValue { filename: file, pos: x_1.start, err: fmt::errorf("unknown block type: %s", strings::join(x_1.token, " ")) })
                    continue
                }
                when x_1.token[0] is {
                    _ => {
                        errs = errs.appending(ErrorValue { filename: file, pos: x_1.start, err: fmt::errorf("unknown block type: %s", strings::join(x_1.token, " ")) })
                        continue
                    }
                    "godebug" | "use" | "replace" => {
                        for l in x_1.line {
                            f.add(&errs, l, x_1.token[0], l.token, fix)
                        }
                    }
                }
            }
        }
    }
    if errs.length() > 0 {
        return (nil, errs)
    }
    return (f, nil)
}

// Cleanup cleans up the file f after any edit operations.
// To avoid quadratic behavior, modifications like [WorkFile.DropUse]
// clear the entry but do not remove it from the slice.
// Cleanup cleans out all the cleared entries.
export function (mutable f: &WorkFile).cleanup() {
    let mutable w = 0
    for r in f.use {
        if r.path != "" {
            f.use[w] = r
            w += 1
        }
    }
    f.use = f.use[..<w]
    w = 0
    for r_1 in f.replace {
        if r_1.old.path != "" {
            f.replace[w] = r_1
            w += 1
        }
    }
    f.replace = f.replace[..<w]
    f.syntax.cleanup()
}

export function (mutable f: &WorkFile).add_go_stmt(version: string) -> Error {
    if not go_version_re.match_string(version) {
        return fmt::errorf("invalid language version %q", version)
    }
    if f.go == nil {
        let stmt = &Line { token: ([string]) { "go", version } }
        f.go = &Go { version: version, syntax: stmt }
        let mutable i = 0
        {
            i = 0
            while i < f.syntax.stmt.length() {
                {
                    let (_, ok) = try_as<&CommentBlock>(f.syntax.stmt[i])
                    if not ok {
                        break
                    }
                }
                i += 1
            }
        }
        f.syntax.stmt = f.syntax.stmt[..<i].with_max_capacity(i).appending(stmt).extend(f.syntax.stmt[i..])
    } else {
        f.go.version = version
        f.syntax.update_line(f.go.syntax, "go", version)
    }
    return nil
}

export function (mutable f: &WorkFile).add_toolchain_stmt(name: string) -> Error {
    if not toolchain_re.match_string(name) {
        return fmt::errorf("invalid toolchain name %q", name)
    }
    if f.toolchain == nil {
        let stmt = &Line { token: ([string]) { "toolchain", name } }
        f.toolchain = &Toolchain { name: name, syntax: stmt }
        let mutable i = 0
        {
            i = 0
            while i < f.syntax.stmt.length() {
                {
                    let (line, ok) = try_as<&Line>(f.syntax.stmt[i])
                    if ok and (line.token.length() > 0) and (line.token[0] == "go") {
                        i += 1
                        jump 'found
                    }
                }
                i += 1
            }
        }
        {
            i = 0
            while i < f.syntax.stmt.length() {
                {
                    let (_, ok_1) = try_as<&CommentBlock>(f.syntax.stmt[i])
                    if not ok_1 {
                        break
                    }
                }
                i += 1
            }
        }
        label 'found:
        f.syntax.stmt = f.syntax.stmt[..<i].with_max_capacity(i).appending(stmt).extend(f.syntax.stmt[i..])
    } else {
        f.toolchain.name = name
        f.syntax.update_line(f.toolchain.syntax, "toolchain", name)
    }
    return nil
}

// DropGoStmt deletes the go statement from the file.
export function (mutable f: &WorkFile).drop_go_stmt() {
    if f.go != nil {
        f.go.syntax.mark_removed()
        f.go = nil
    }
}

// DropToolchainStmt deletes the toolchain statement from the file.
export function (mutable f: &WorkFile).drop_toolchain_stmt() {
    if f.toolchain != nil {
        f.toolchain.syntax.mark_removed()
        f.toolchain = nil
    }
}

// AddGodebug sets the first godebug line for key to value,
// preserving any existing comments for that line and removing all
// other godebug lines for key.
//
// If no line currently exists for key, AddGodebug adds a new line
// at the end of the last godebug block.
export function (f: &WorkFile).add_godebug(key: string, value: string) -> Error {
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
function (mutable f: &WorkFile).add_new_godebug(key: string, value: string) {
    let line = f.syntax.add_line(nil, "godebug", key + "=" + value)
    let g = &Godebug { key: key, value: value, syntax: line }
    f.godebug = f.godebug.appending(g)
}

export function (f: &WorkFile).drop_godebug(key: string) -> Error {
    for g in f.godebug {
        if g.key == key {
            g.syntax.mark_removed()
            *g = Godebug {}
        }
    }
    return nil
}

export function (f: &WorkFile).add_use(disk_path: string, module_path_1: string) -> Error {
    let mutable need = true
    for d in f.use {
        if d.path == disk_path {
            if need {
                d.module_path = module_path_1
                f.syntax.update_line(d.syntax, "use", auto_quote(disk_path))
                need = false
            } else {
                d.syntax.mark_removed()
                *d = Use {}
            }
        }
    }
    if need {
        f.add_new_use(disk_path, module_path_1)
    }
    return nil
}

export function (mutable f: &WorkFile).add_new_use(disk_path: string, module_path_1: string) {
    let line = f.syntax.add_line(nil, "use", auto_quote(disk_path))
    f.use = f.use.appending(&Use { path: disk_path, module_path: module_path_1, syntax: line })
}

export function (f: &WorkFile).set_use(dirs: [&Use]) {
    let mutable need = ({string: string})::new()
    for d in dirs {
        need[d.path] = d.module_path
    }
    for d_1 in f.use {
        {
            let (module_path_1, ok) = need[d_1.path]
            if ok {
                d_1.module_path = module_path_1
            } else {
                d_1.syntax.mark_removed()
                *d_1 = Use {}
            }
        }
    }
    for (disk_path, module_path_2) in need {
        f.add_new_use(disk_path, module_path_2)
    }
    f.sort_blocks()
}

export function (f: &WorkFile).drop_use(path: string) -> Error {
    for d in f.use {
        if d.path == path {
            d.syntax.mark_removed()
            *d = Use {}
        }
    }
    return nil
}

export function (f: &WorkFile).add_replace(old_path: string, old_vers: string, new_path: string, new_vers: string) -> Error {
    return add_replace(f.syntax, &f.replace, old_path, old_vers, new_path, new_vers)
}

export function (f: &WorkFile).drop_replace(old_path: string, old_vers: string) -> Error {
    for r in f.replace {
        if (r.old.path == old_path) and (r.old.version == old_vers) {
            r.syntax.mark_removed()
            *r = Replace {}
        }
    }
    return nil
}

export function (f: &WorkFile).sort_blocks() {
    f.remove_dups()
    for stmt in f.syntax.stmt {
        let (block, ok) = try_as<&LineBlock>(stmt)
        if not ok {
            continue
        }
        slices::sort_stable_func(block.line, compare_line)
    }
}

// removeDups removes duplicate replace directives.
//
// Later replace directives take priority.
//
// require directives are not de-duplicated. That's left up to higher-level
// logic (MVS).
//
// retract directives are not de-duplicated since comments are
// meaningful, and versions may be retracted multiple times.
function (f: &WorkFile).remove_dups() {
    remove_dups(f.syntax, nil, &f.replace, nil, nil)
}
