// Copyright 2018 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

// Package lazyregexp is a thin wrapper over regexp, allowing the use of global
// regexp variables without forcing them to be compiled at init.

module lazyregexp

import os
import regexp
import strings
import sync

// Regexp is a wrapper around [regexp.Regexp], where the underlying regexp will be
// compiled the first time it is needed.
export struct Regexp {
    str: string,
    once: sync::Once,
    rx: &regexp::Regexp,
}

function (r: &Regexp).re() -> &regexp::Regexp {
    r.once.do(r.build)
    return r.rx
}

function (mutable r: &Regexp).build() {
    r.rx = regexp::must_compile(r.str)
    r.str = ""
}

export function (r: &Regexp).find_submatch(s: [byte]) -> [[byte]] {
    return r.re().find_submatch(s)
}

export function (r: &Regexp).find_string_submatch(s: string) -> [string] {
    return r.re().find_string_submatch(s)
}

export function (r: &Regexp).find_string_submatch_index(s: string) -> [integer] {
    return r.re().find_string_submatch_index(s)
}

export function (r: &Regexp).replace_all_string(src: string, repl: string) -> string {
    return r.re().replace_all_string(src, repl)
}

export function (r: &Regexp).find_string(s: string) -> string {
    return r.re().find_string(s)
}

export function (r: &Regexp).find_all_string(s: string, n: integer) -> [string] {
    return r.re().find_all_string(s, n)
}

export function (r: &Regexp).match_string(s: string) -> boolean {
    return r.re().match_string(s)
}

export function (r: &Regexp).subexp_names() -> [string] {
    return r.re().subexp_names()
}

let in_test = (os::args.length() > 0) and strings::has_suffix(strings::trim_suffix(os::args[0], ".exe"), ".test")

// New creates a new lazy regexp, delaying the compiling work until it is first
// needed. If the code is being run as part of tests, the regexp compiling will
// happen immediately.
export function new(str: string) -> &Regexp {
    let lr = &Regexp { str: str }
    if in_test {
        lr.re()
    }
    return lr
}
