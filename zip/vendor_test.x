// Copyright 2020 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module zip

import testing

let pre124: [string] = ([string]) { "", "go1.14", "go1.21.0", "go1.22.4", "go1.23", "go1.23.1", "go1.2", "go1.7", "go1.9" }

let after124: [string] = ([string]) { "go1.24.0", "go1.24", "go1.99.0" }

let all_vers: [string] = pre124.extend(after124)

export function test_is_vendored_package(t: &testing::T) {
    for tc in ([struct { path: string, want: boolean, versions: [string] }]) { struct { path: string, want: boolean, versions: [string] } { path: "vendor/foo/foo.go", want: true, versions: all_vers }, struct { path: string, want: boolean, versions: [string] } { path: "pkg/vendor/foo/foo.go", want: true, versions: all_vers }, struct { path: string, want: boolean, versions: [string] } { path: "longpackagename/vendor/foo/foo.go", want: true, versions: all_vers }, struct { path: string, want: boolean, versions: [string] } { path: "vendor/vendor.go", want: false, versions: all_vers }, struct { path: string, want: boolean, versions: [string] } { path: "vendor/foo/modules.txt", want: true, versions: all_vers }, struct { path: string, want: boolean, versions: [string] } { path: "modules.txt", want: false, versions: all_vers }, struct { path: string, want: boolean, versions: [string] } { path: "vendor/amodules.txt", want: false, versions: all_vers }, struct { path: string, want: boolean, versions: [string] } { path: "vendor/modules.txt", want: false, versions: pre124 }, struct { path: string, want: boolean, versions: [string] } { path: "vendor/modules.txt", want: true, versions: after124 }, struct { path: string, want: boolean, versions: [string] } { path: "pkg/vendor/vendor.go", want: true, versions: pre124 }, struct { path: string, want: boolean, versions: [string] } { path: "pkg/vendor/vendor.go", want: false, versions: after124 }, struct { path: string, want: boolean, versions: [string] } { path: "longpackagename/vendor/vendor.go", want: true, versions: pre124 }, struct { path: string, want: boolean, versions: [string] } { path: "longpackagename/vendor/vendor.go", want: false, versions: after124 } } {
        for v in tc.versions {
            let got = is_vendored_package(tc.path, v)
            let want = tc.want
            if got != want {
                t.errorf("isVendoredPackage(%q, %s) = %t; want %t", tc.path, v, got, tc.want)
            }
        }
    }
}
