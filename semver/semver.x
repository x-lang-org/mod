// Copyright 2018 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

// Package semver implements comparison of semantic version strings.
// In this package, semantic version strings must begin with a leading "v",
// as in "v1.0.0".
//
// The general form of a semantic version string accepted by this package is
//
//	vMAJOR[.MINOR[.PATCH[-PRERELEASE][+BUILD]]]
//
// where square brackets indicate optional parts of the syntax;
// MAJOR, MINOR, and PATCH are decimal integers without extra leading zeros;
// PRERELEASE and BUILD are each a series of non-empty dot-separated identifiers
// using only alphanumeric characters and hyphens; and
// all-numeric PRERELEASE identifiers must not have leading zeros.
//
// This package follows Semantic Versioning 2.0.0 (see semver.org)
// with two exceptions. First, it requires the "v" prefix. Second, it recognizes
// vMAJOR and vMAJOR.MINOR (with no prerelease or build suffixes)
// as shorthands for vMAJOR.0.0 and vMAJOR.MINOR.0.

module semver

import slices
import strings

// parsed returns the parsed form of a semantic version string.
struct Parsed {
    major: string,
    minor: string,
    patch: string,
    short: string,
    prerelease: string,
    build: string,
}

// IsValid reports whether v is a valid semantic version string.
export function is_valid(v: string) -> boolean {
    let (_, ok) = parse(v)
    return ok
}

// Canonical returns the canonical formatting of the semantic version v.
// It fills in any missing .MINOR or .PATCH and discards build metadata.
// Two semantic versions compare equal only if their canonical formatting
// is an identical string.
// The canonical invalid semantic version is the empty string.
export function canonical(v: string) -> string {
    let (p, ok) = parse(v)
    if not ok {
        return ""
    }
    if p.build != "" {
        return v[..<v.length() - p.build.length()]
    }
    if p.short != "" {
        return v + p.short
    }
    return v
}

// Major returns the major version prefix of the semantic version v.
// For example, Major("v2.1.0") == "v2".
// If v is an invalid semantic version string, Major returns the empty string.
export function major(v: string) -> string {
    let (pv, ok) = parse(v)
    if not ok {
        return ""
    }
    return v[..<1 + pv.major.length()]
}

// MajorMinor returns the major.minor version prefix of the semantic version v.
// For example, MajorMinor("v2.1.0") == "v2.1".
// If v is an invalid semantic version string, MajorMinor returns the empty string.
export function major_minor(v: string) -> string {
    let (pv, ok) = parse(v)
    if not ok {
        return ""
    }
    let i = 1 + pv.major.length()
    {
        let j = i + 1 + pv.minor.length()
        if (j <= v.length()) and (v[i] == '.') and (v[i + 1..<j] == pv.minor) {
            return v[..<j]
        }
    }
    return v[..<i] + "." + pv.minor
}

// Prerelease returns the prerelease suffix of the semantic version v.
// For example, Prerelease("v2.1.0-pre+meta") == "-pre".
// If v is an invalid semantic version string, Prerelease returns the empty string.
export function prerelease(v: string) -> string {
    let (pv, ok) = parse(v)
    if not ok {
        return ""
    }
    return pv.prerelease
}

// Build returns the build suffix of the semantic version v.
// For example, Build("v2.1.0+meta") == "+meta".
// If v is an invalid semantic version string, Build returns the empty string.
export function build(v: string) -> string {
    let (pv, ok) = parse(v)
    if not ok {
        return ""
    }
    return pv.build
}

// Compare returns an integer comparing two versions according to
// semantic version precedence.
// The result will be 0 if v == w, -1 if v < w, or +1 if v > w.
//
// An invalid semantic version string is considered less than a valid one.
// All invalid semantic version strings compare equal to each other.
export function compare(v: string, w: string) -> integer {
    let (pv, ok1) = parse(v)
    let (pw, ok2) = parse(w)
    if not ok1 and not ok2 {
        return 0
    }
    if not ok1 {
        return -1
    }
    if not ok2 {
        return +1
    }
    {
        let c = compare_int(pv.major, pw.major)
        if c != 0 {
            return c
        }
    }
    {
        let c_1 = compare_int(pv.minor, pw.minor)
        if c_1 != 0 {
            return c_1
        }
    }
    {
        let c_2 = compare_int(pv.patch, pw.patch)
        if c_2 != 0 {
            return c_2
        }
    }
    return compare_prerelease(pv.prerelease, pw.prerelease)
}

// Max canonicalizes its arguments and then returns the version string
// that compares greater.
//
// Deprecated: use [Compare] instead. In most cases, returning a canonicalized
// version is not expected or desired.
export function max(mutable v: string, mutable w: string) -> string {
    v = canonical(v)
    w = canonical(w)
    if compare(v, w) > 0 {
        return v
    }
    return w
}

// ByVersion implements [sort.Interface] for sorting semantic version strings.
export type ByVersion = [string]

export function (vs: ByVersion).len() -> integer {
    return vs.length()
}

export function (mutable vs: ByVersion).swap(i: integer, j: integer) {
    (vs[i], vs[j]) = (vs[j], vs[i])
}

export function (vs: ByVersion).less(i: integer, j: integer) -> boolean {
    return compare_version(vs[i], vs[j]) < 0
}

// Sort sorts a list of semantic version strings using [Compare] and falls back
// to use [strings.Compare] if both versions are considered equal.
export function sort(list: [string]) {
    slices::sort_func(list, compare_version)
}

function compare_version(a: string, b: string) -> integer {
    let cmp = compare(a, b)
    if cmp != 0 {
        return cmp
    }
    return strings::compare(a, b)
}

function parse(mutable v: string) -> (Parsed, boolean) {
    let mutable p: Parsed = Parsed {}
    _ = p
    let mutable ok: boolean = false
    _ = ok
    if (v == "") or (v[0] != 'v') {
        return (p, ok)
    }
    (p.major, v, ok) = parse_int(v[1..])
    if not ok {
        return (p, ok)
    }
    if v == "" {
        p.minor = "0"
        p.patch = "0"
        p.short = ".0.0"
        return (p, ok)
    }
    if v[0] != '.' {
        ok = false
        return (p, ok)
    }
    (p.minor, v, ok) = parse_int(v[1..])
    if not ok {
        return (p, ok)
    }
    if v == "" {
        p.patch = "0"
        p.short = ".0"
        return (p, ok)
    }
    if v[0] != '.' {
        ok = false
        return (p, ok)
    }
    (p.patch, v, ok) = parse_int(v[1..])
    if not ok {
        return (p, ok)
    }
    if (v.length() > 0) and (v[0] == '-') {
        (p.prerelease, v, ok) = parse_prerelease(v)
        if not ok {
            return (p, ok)
        }
    }
    if (v.length() > 0) and (v[0] == '+') {
        (p.build, v, ok) = parse_build(v)
        if not ok {
            return (p, ok)
        }
    }
    if v != "" {
        ok = false
        return (p, ok)
    }
    ok = true
    return (p, ok)
}

function parse_int(v: string) -> (string, string, boolean) {
    if v == "" {
        return ("", "", false)
    }
    if (v[0] < '0') or ('9' < v[0]) {
        return ("", "", false)
    }
    let mutable i = 1
    while (i < v.length()) and ('0' <= v[i]) and (v[i] <= '9') {
        i += 1
    }
    if (v[0] == '0') and (i != 1) {
        return ("", "", false)
    }
    return (v[..<i], v[i..], true)
}

function parse_prerelease(v: string) -> (string, string, boolean) {
    if (v == "") or (v[0] != '-') {
        return ("", "", false)
    }
    let mutable i = 1
    let mutable start = 1
    while (i < v.length()) and (v[i] != '+') {
        if not is_ident_char(v[i]) and (v[i] != '.') {
            return ("", "", false)
        }
        if v[i] == '.' {
            if (start == i) or is_bad_num(v[start..<i]) {
                return ("", "", false)
            }
            start = i + 1
        }
        i += 1
    }
    if (start == i) or is_bad_num(v[start..<i]) {
        return ("", "", false)
    }
    return (v[..<i], v[i..], true)
}

function parse_build(v: string) -> (string, string, boolean) {
    if (v == "") or (v[0] != '+') {
        return ("", "", false)
    }
    let mutable i = 1
    let mutable start = 1
    while i < v.length() {
        if not is_ident_char(v[i]) and (v[i] != '.') {
            return ("", "", false)
        }
        if v[i] == '.' {
            if start == i {
                return ("", "", false)
            }
            start = i + 1
        }
        i += 1
    }
    if start == i {
        return ("", "", false)
    }
    return (v[..<i], v[i..], true)
}

function is_ident_char(c: byte) -> boolean {
    return (('A' <= c) and (c <= 'Z')) or (('a' <= c) and (c <= 'z')) or (('0' <= c) and (c <= '9')) or (c == '-')
}

function is_bad_num(v: string) -> boolean {
    let mutable i = 0
    while (i < v.length()) and ('0' <= v[i]) and (v[i] <= '9') {
        i += 1
    }
    return (i == v.length()) and (i > 1) and (v[0] == '0')
}

function is_num(v: string) -> boolean {
    let mutable i = 0
    while (i < v.length()) and ('0' <= v[i]) and (v[i] <= '9') {
        i += 1
    }
    return i == v.length()
}

function compare_int(x: string, y: string) -> integer {
    if x == y {
        return 0
    }
    if x.length() < y.length() {
        return -1
    }
    if x.length() > y.length() {
        return +1
    }
    if x < y {
        return -1
    } else {
        return +1
    }
}

function compare_prerelease(mutable x: string, mutable y: string) -> integer {
    if x == y {
        return 0
    }
    if x == "" {
        return +1
    }
    if y == "" {
        return -1
    }
    while (x != "") and (y != "") {
        x = x[1..]
        y = y[1..]
        let mutable dx: string = ""
        let mutable dy: string = ""
        (dx, x) = next_ident(x)
        (dy, y) = next_ident(y)
        if dx != dy {
            let ix = is_num(dx)
            let iy = is_num(dy)
            if ix != iy {
                if ix {
                    return -1
                } else {
                    return +1
                }
            }
            if ix {
                if dx.length() < dy.length() {
                    return -1
                }
                if dx.length() > dy.length() {
                    return +1
                }
            }
            if dx < dy {
                return -1
            } else {
                return +1
            }
        }
    }
    if x == "" {
        return -1
    } else {
        return +1
    }
}

function next_ident(x: string) -> (string, string) {
    let mutable i = 0
    while (i < x.length()) and (x[i] != '.') {
        i += 1
    }
    return (x[..<i], x[i..])
}
