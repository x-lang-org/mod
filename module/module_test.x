// Copyright 2018 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module module

import testing

let check_tests = ([struct { path: string, version: string, ok: boolean }]) { struct { path: string, version: string, ok: boolean } { path: "rsc.io/quote", version: "0.1.0", ok: false }, struct { path: string, version: string, ok: boolean } { path: "rsc io/quote", version: "v1.0.0", ok: false }, struct { path: string, version: string, ok: boolean } { path: "github.com/go-yaml/yaml", version: "v0.8.0", ok: true }, struct { path: string, version: string, ok: boolean } { path: "github.com/go-yaml/yaml", version: "v1.0.0", ok: true }, struct { path: string, version: string, ok: boolean } { path: "github.com/go-yaml/yaml", version: "v2.0.0", ok: false }, struct { path: string, version: string, ok: boolean } { path: "github.com/go-yaml/yaml", version: "v2.1.5", ok: false }, struct { path: string, version: string, ok: boolean } { path: "github.com/go-yaml/yaml", version: "v3.0.0", ok: false }, struct { path: string, version: string, ok: boolean } { path: "github.com/go-yaml/yaml/v2", version: "v1.0.0", ok: false }, struct { path: string, version: string, ok: boolean } { path: "github.com/go-yaml/yaml/v2", version: "v2.0.0", ok: true }, struct { path: string, version: string, ok: boolean } { path: "github.com/go-yaml/yaml/v2", version: "v2.1.5", ok: true }, struct { path: string, version: string, ok: boolean } { path: "github.com/go-yaml/yaml/v2", version: "v3.0.0", ok: false }, struct { path: string, version: string, ok: boolean } { path: "gopkg.in/yaml.v0", version: "v0.8.0", ok: true }, struct { path: string, version: string, ok: boolean } { path: "gopkg.in/yaml.v0", version: "v1.0.0", ok: false }, struct { path: string, version: string, ok: boolean } { path: "gopkg.in/yaml.v0", version: "v2.0.0", ok: false }, struct { path: string, version: string, ok: boolean } { path: "gopkg.in/yaml.v0", version: "v2.1.5", ok: false }, struct { path: string, version: string, ok: boolean } { path: "gopkg.in/yaml.v0", version: "v3.0.0", ok: false }, struct { path: string, version: string, ok: boolean } { path: "gopkg.in/yaml.v1", version: "v0.8.0", ok: false }, struct { path: string, version: string, ok: boolean } { path: "gopkg.in/yaml.v1", version: "v1.0.0", ok: true }, struct { path: string, version: string, ok: boolean } { path: "gopkg.in/yaml.v1", version: "v2.0.0", ok: false }, struct { path: string, version: string, ok: boolean } { path: "gopkg.in/yaml.v1", version: "v2.1.5", ok: false }, struct { path: string, version: string, ok: boolean } { path: "gopkg.in/yaml.v1", version: "v3.0.0", ok: false }, struct { path: string, version: string, ok: boolean } { path: "gopkg.in/check.v1", version: "v0.0.0", ok: false }, struct { path: string, version: string, ok: boolean } { path: "gopkg.in/check.v1", version: "v0.0.0-20160102150405-abcdef123456", ok: true }, struct { path: string, version: string, ok: boolean } { path: "gopkg.in/yaml.v2", version: "v1.0.0", ok: false }, struct { path: string, version: string, ok: boolean } { path: "gopkg.in/yaml.v2", version: "v2.0.0", ok: true }, struct { path: string, version: string, ok: boolean } { path: "gopkg.in/yaml.v2", version: "v2.1.5", ok: true }, struct { path: string, version: string, ok: boolean } { path: "gopkg.in/yaml.v2", version: "v3.0.0", ok: false }, struct { path: string, version: string, ok: boolean } { path: "rsc.io/quote", version: "v17.0.0", ok: false }, struct { path: string, version: string, ok: boolean } { path: "rsc.io/quote", version: "v17.0.0+incompatible", ok: true } }

export function test_check(t: &testing::T) {
    for tt in check_tests {
        let err = check(tt.path, tt.version)
        if tt.ok and (err != nil) {
            t.errorf("Check(%q, %q) = %v, wanted nil error", tt.path, tt.version, err)
        } else if not tt.ok and (err == nil) {
            t.errorf("Check(%q, %q) succeeded, wanted error", tt.path, tt.version)
        }
    }
}

let check_path_tests = ([struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean }]) { struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z", ok: true, import_ok: true, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y", ok: true, import_ok: true, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "", ok: false, import_ok: false, file_ok: false }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/\xFFz", ok: false, import_ok: false, file_ok: false }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "/x.y/z", ok: false, import_ok: false, file_ok: false }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x./z", ok: false, import_ok: false, file_ok: false }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: ".x/z", ok: false, import_ok: true, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "-x/z", ok: false, import_ok: false, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x..y/z", ok: true, import_ok: true, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z/../../w", ok: false, import_ok: false, file_ok: false }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y//z", ok: false, import_ok: false, file_ok: false }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z//w", ok: false, import_ok: false, file_ok: false }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z/", ok: false, import_ok: false, file_ok: false }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z/v0", ok: false, import_ok: true, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z/v1", ok: false, import_ok: true, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z/v2", ok: true, import_ok: true, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z/v2.0", ok: false, import_ok: true, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "X.y/z", ok: false, import_ok: true, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "!x.y/z", ok: false, import_ok: false, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "_x.y/z", ok: false, import_ok: true, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y!/z", ok: false, import_ok: false, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y\"/z", ok: false, import_ok: false, file_ok: false }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y#/z", ok: false, import_ok: false, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y$/z", ok: false, import_ok: false, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y%/z", ok: false, import_ok: false, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y&/z", ok: false, import_ok: false, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y'/z", ok: false, import_ok: false, file_ok: false }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y(/z", ok: false, import_ok: false, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y)/z", ok: false, import_ok: false, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y*/z", ok: false, import_ok: false, file_ok: false }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y+/z", ok: false, import_ok: true, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y,/z", ok: false, import_ok: false, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y-/z", ok: true, import_ok: true, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y./zt", ok: false, import_ok: false, file_ok: false }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y:/z", ok: false, import_ok: false, file_ok: false }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y;/z", ok: false, import_ok: false, file_ok: false }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y</z", ok: false, import_ok: false, file_ok: false }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y=/z", ok: false, import_ok: false, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y>/z", ok: false, import_ok: false, file_ok: false }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y?/z", ok: false, import_ok: false, file_ok: false }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y@/z", ok: false, import_ok: false, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y[/z", ok: false, import_ok: false, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y\\/z", ok: false, import_ok: false, file_ok: false }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y]/z", ok: false, import_ok: false, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y^/z", ok: false, import_ok: false, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y_/z", ok: false, import_ok: true, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y`/z", ok: false, import_ok: false, file_ok: false }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y{/z", ok: false, import_ok: false, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y}/z", ok: false, import_ok: false, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y~/z", ok: false, import_ok: true, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z!", ok: false, import_ok: false, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z\"", ok: false, import_ok: false, file_ok: false }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z#", ok: false, import_ok: false, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z$", ok: false, import_ok: false, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z%", ok: false, import_ok: false, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z&", ok: false, import_ok: false, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z'", ok: false, import_ok: false, file_ok: false }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z(", ok: false, import_ok: false, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z)", ok: false, import_ok: false, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z*", ok: false, import_ok: false, file_ok: false }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z++", ok: false, import_ok: true, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z,", ok: false, import_ok: false, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z-", ok: true, import_ok: true, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z.t", ok: true, import_ok: true, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z/t", ok: true, import_ok: true, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z:", ok: false, import_ok: false, file_ok: false }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z;", ok: false, import_ok: false, file_ok: false }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z<", ok: false, import_ok: false, file_ok: false }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z=", ok: false, import_ok: false, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z>", ok: false, import_ok: false, file_ok: false }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z?", ok: false, import_ok: false, file_ok: false }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z@", ok: false, import_ok: false, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z[", ok: false, import_ok: false, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z\\", ok: false, import_ok: false, file_ok: false }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z]", ok: false, import_ok: false, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z^", ok: false, import_ok: false, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z_", ok: true, import_ok: true, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z`", ok: false, import_ok: false, file_ok: false }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z{", ok: false, import_ok: false, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z}", ok: false, import_ok: false, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z~", ok: true, import_ok: true, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/x.foo", ok: true, import_ok: true, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/aux.foo", ok: false, import_ok: false, file_ok: false }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/prn", ok: false, import_ok: false, file_ok: false }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/prn2", ok: true, import_ok: true, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/com", ok: true, import_ok: true, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/com1", ok: false, import_ok: false, file_ok: false }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/com1.txt", ok: false, import_ok: false, file_ok: false }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/calm1", ok: true, import_ok: true, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z~", ok: true, import_ok: true, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z~0", ok: false, import_ok: false, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z~09", ok: false, import_ok: false, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z09", ok: true, import_ok: true, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z09~", ok: true, import_ok: true, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z09~09z", ok: true, import_ok: true, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x.y/z09~09z~09", ok: false, import_ok: false, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "github.com/!123/logrus", ok: false, import_ok: false, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "github.com/user/unicode/испытание", ok: false, import_ok: false, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "../x", ok: false, import_ok: false, file_ok: false }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "./y", ok: false, import_ok: false, file_ok: false }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x:y", ok: false, import_ok: false, file_ok: false }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "\\temp\\foo", ok: false, import_ok: false, file_ok: false }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: ".gitignore", ok: false, import_ok: true, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: ".github/ISSUE_TEMPLATE", ok: false, import_ok: true, file_ok: true }, struct { path: string, ok: boolean, import_ok: boolean, file_ok: boolean } { path: "x☺y", ok: false, import_ok: false, file_ok: false } }

export function test_check_path(t: &testing::T) {
    for tt in check_path_tests {
        let mutable err = check_path(tt.path)
        if tt.ok and (err != nil) {
            t.errorf("CheckPath(%q) = %v, wanted nil error", tt.path, err)
        } else if not tt.ok and (err == nil) {
            t.errorf("CheckPath(%q) succeeded, wanted error", tt.path)
        }
        err = check_import_path(tt.path)
        if tt.import_ok and (err != nil) {
            t.errorf("CheckImportPath(%q) = %v, wanted nil error", tt.path, err)
        } else if not tt.import_ok and (err == nil) {
            t.errorf("CheckImportPath(%q) succeeded, wanted error", tt.path)
        }
        err = check_file_path(tt.path)
        if tt.file_ok and (err != nil) {
            t.errorf("CheckFilePath(%q) = %v, wanted nil error", tt.path, err)
        } else if not tt.file_ok and (err == nil) {
            t.errorf("CheckFilePath(%q) succeeded, wanted error", tt.path)
        }
    }
}

let split_path_version_tests = ([struct { path_prefix: string, version: string }]) { struct { path_prefix: string, version: string } { path_prefix: "x.y/z", version: "" }, struct { path_prefix: string, version: string } { path_prefix: "x.y/z", version: "/v2" }, struct { path_prefix: string, version: string } { path_prefix: "x.y/z", version: "/v3" }, struct { path_prefix: string, version: string } { path_prefix: "x.y/v", version: "" }, struct { path_prefix: string, version: string } { path_prefix: "gopkg.in/yaml", version: ".v0" }, struct { path_prefix: string, version: string } { path_prefix: "gopkg.in/yaml", version: ".v1" }, struct { path_prefix: string, version: string } { path_prefix: "gopkg.in/yaml", version: ".v2" }, struct { path_prefix: string, version: string } { path_prefix: "gopkg.in/yaml", version: ".v3" } }

export function test_split_path_version(t: &testing::T) {
    for tt in split_path_version_tests {
        let (path_prefix, version, ok) = split_path_version(tt.path_prefix + tt.version)
        if (path_prefix != tt.path_prefix) or (version != tt.version) or not ok {
            t.errorf("SplitPathVersion(%q) = %q, %q, %v, want %q, %q, true", tt.path_prefix + tt.version, path_prefix, version, ok, tt.path_prefix, tt.version)
        }
    }
    for tt_1 in check_path_tests {
        let (path_prefix_1, version_1, ok_1) = split_path_version(tt_1.path)
        if (path_prefix_1 + version_1) != tt_1.path {
            t.errorf("SplitPathVersion(%q) = %q, %q, %v, doesn't add to input", tt_1.path, path_prefix_1, version_1, ok_1)
        }
    }
}

let escape_tests = ([struct { path: string, esc: string }]) { struct { path: string, esc: string } { path: "ascii.com/abcdefghijklmnopqrstuvwxyz.-/~_0123456789" }, struct { path: string, esc: string } { path: "github.com/GoogleCloudPlatform/omega", esc: "github.com/!google!cloud!platform/omega" } }

export function test_escape_path(t: &testing::T) {
    for tt in check_path_tests {
        if not tt.ok {
            let (_, err) = escape_path(tt.path)
            if err == nil {
                t.errorf("EscapePath(%q): succeeded, want error (invalid path)", tt.path)
            }
        }
    }
    for tt_1 in escape_tests {
        let (esc, err_1) = escape_path(tt_1.path)
        if err_1 != nil {
            t.errorf("EscapePath(%q): unexpected error: %v", tt_1.path, err_1)
            continue
        }
        let mutable want = tt_1.esc
        if want == "" {
            want = tt_1.path
        }
        if esc != want {
            t.errorf("EscapePath(%q) = %q, want %q", tt_1.path, esc, want)
        }
    }
}

let bad_unescape = ([string]) { "github.com/GoogleCloudPlatform/omega", "github.com/!google!cloud!platform!/omega", "github.com/!0google!cloud!platform/omega", "github.com/!_google!cloud!platform/omega", "github.com/!!google!cloud!platform/omega", "" }

export function test_unescape_path(t: &testing::T) {
    for bad in bad_unescape {
        let (_, err) = unescape_path(bad)
        if err == nil {
            t.errorf("UnescapePath(%q): succeeded, want error (invalid decoding)", bad)
        }
    }
    for tt in check_path_tests {
        if not tt.ok {
            let (path, err_1) = unescape_path(tt.path)
            if err_1 == nil {
                t.errorf("UnescapePath(%q) = %q, want error (invalid path)", tt.path, path)
            }
        }
    }
    for tt_1 in escape_tests {
        let mutable esc = tt_1.esc
        if esc == "" {
            esc = tt_1.path
        }
        let (path_1, err_2) = unescape_path(esc)
        if err_2 != nil {
            t.errorf("UnescapePath(%q): unexpected error: %v", esc, err_2)
            continue
        }
        if path_1 != tt_1.path {
            t.errorf("UnescapePath(%q) = %q, want %q", esc, path_1, tt_1.path)
        }
    }
}

export function test_match_path_major(t: &testing::T) {
    for test in ([struct { v: string, path_major: string, want: boolean }]) { struct { v: string, path_major: string, want: boolean } { v: "v0.0.0", path_major: "", want: true }, struct { v: string, path_major: string, want: boolean } { v: "v0.0.0", path_major: "/v2", want: false }, struct { v: string, path_major: string, want: boolean } { v: "v0.0.0", path_major: ".v0", want: true }, struct { v: string, path_major: string, want: boolean } { v: "v0.0.0-20190510104115-cbcb75029529", path_major: ".v1", want: true }, struct { v: string, path_major: string, want: boolean } { v: "v1.0.0", path_major: "/v2", want: false }, struct { v: string, path_major: string, want: boolean } { v: "v1.0.0", path_major: ".v1", want: true }, struct { v: string, path_major: string, want: boolean } { v: "v1.0.0", path_major: ".v1-unstable", want: true }, struct { v: string, path_major: string, want: boolean } { v: "v2.0.0+incompatible", path_major: "", want: true }, struct { v: string, path_major: string, want: boolean } { v: "v2.0.0", path_major: "", want: false }, struct { v: string, path_major: string, want: boolean } { v: "v2.0.0", path_major: "/v2", want: true }, struct { v: string, path_major: string, want: boolean } { v: "v2.0.0", path_major: ".v2", want: true } } {
        {
            let got = match_path_major(test.v, test.path_major)
            if got != test.want {
                t.errorf("MatchPathMajor(%q, %q) = %v, want %v", test.v, test.path_major, got, test.want)
            }
        }
    }
}

export function test_match_prefix_patterns(t: &testing::T) {
    for test in ([struct { globs: string, target: string, want: boolean }]) { struct { globs: string, target: string, want: boolean } { globs: "", target: "rsc.io/quote", want: false }, struct { globs: string, target: string, want: boolean } { globs: "/", target: "rsc.io/quote", want: false }, struct { globs: string, target: string, want: boolean } { globs: "*/quote", target: "rsc.io/quote", want: true }, struct { globs: string, target: string, want: boolean } { globs: "*/quo", target: "rsc.io/quote", want: false }, struct { globs: string, target: string, want: boolean } { globs: "*/quo??", target: "rsc.io/quote", want: true }, struct { globs: string, target: string, want: boolean } { globs: "*/quo*", target: "rsc.io/quote", want: true }, struct { globs: string, target: string, want: boolean } { globs: "*quo*", target: "rsc.io/quote", want: false }, struct { globs: string, target: string, want: boolean } { globs: "rsc.io", target: "rsc.io/quote", want: true }, struct { globs: string, target: string, want: boolean } { globs: "*.io", target: "rsc.io/quote", want: true }, struct { globs: string, target: string, want: boolean } { globs: "rsc.io/", target: "rsc.io/quote", want: true }, struct { globs: string, target: string, want: boolean } { globs: "rsc", target: "rsc.io/quote", want: false }, struct { globs: string, target: string, want: boolean } { globs: "rsc*", target: "rsc.io/quote", want: true }, struct { globs: string, target: string, want: boolean } { globs: "rsc.io", target: "rsc.io/quote/v3", want: true }, struct { globs: string, target: string, want: boolean } { globs: "*/quote", target: "rsc.io/quote/v3", want: true }, struct { globs: string, target: string, want: boolean } { globs: "*/quote/", target: "rsc.io/quote/v3", want: true }, struct { globs: string, target: string, want: boolean } { globs: "*/quote/*", target: "rsc.io/quote/v3", want: true }, struct { globs: string, target: string, want: boolean } { globs: "*/quote/*/", target: "rsc.io/quote/v3", want: true }, struct { globs: string, target: string, want: boolean } { globs: "*/v3", target: "rsc.io/quote/v3", want: false }, struct { globs: string, target: string, want: boolean } { globs: "*/*/v3", target: "rsc.io/quote/v3", want: true }, struct { globs: string, target: string, want: boolean } { globs: "*/*/*", target: "rsc.io/quote/v3", want: true }, struct { globs: string, target: string, want: boolean } { globs: "*/*/*/", target: "rsc.io/quote/v3", want: true }, struct { globs: string, target: string, want: boolean } { globs: "*/*/*", target: "rsc.io/quote", want: false }, struct { globs: string, target: string, want: boolean } { globs: "*/*/*/", target: "rsc.io/quote", want: false }, struct { globs: string, target: string, want: boolean } { globs: "*/*/*,,", target: "rsc.io/quote", want: false }, struct { globs: string, target: string, want: boolean } { globs: "*/*/*,,*/quote", target: "rsc.io/quote", want: true }, struct { globs: string, target: string, want: boolean } { globs: ",,*/quote", target: "rsc.io/quote", want: true } } {
        {
            let got = match_prefix_patterns(test.globs, test.target)
            if got != test.want {
                t.errorf("MatchPrefixPatterns(%q, %q) = %t, want %t", test.globs, test.target, got, test.want)
            }
        }
    }
}
