// Copyright 2018 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module module

import testing
import time

let pseudo_tests = ([struct { major: string, older: string, version: string }]) { struct { major: string, older: string, version: string } { major: "", older: "", version: "v0.0.0-20060102150405-hash" }, struct { major: string, older: string, version: string } { major: "v0", older: "", version: "v0.0.0-20060102150405-hash" }, struct { major: string, older: string, version: string } { major: "v1", older: "", version: "v1.0.0-20060102150405-hash" }, struct { major: string, older: string, version: string } { major: "v2", older: "", version: "v2.0.0-20060102150405-hash" }, struct { major: string, older: string, version: string } { major: "unused", older: "v0.0.0", version: "v0.0.1-0.20060102150405-hash" }, struct { major: string, older: string, version: string } { major: "unused", older: "v1.2.3", version: "v1.2.4-0.20060102150405-hash" }, struct { major: string, older: string, version: string } { major: "unused", older: "v1.2.99999999999999999", version: "v1.2.100000000000000000-0.20060102150405-hash" }, struct { major: string, older: string, version: string } { major: "unused", older: "v1.2.3-pre", version: "v1.2.3-pre.0.20060102150405-hash" }, struct { major: string, older: string, version: string } { major: "unused", older: "v1.3.0-pre", version: "v1.3.0-pre.0.20060102150405-hash" }, struct { major: string, older: string, version: string } { major: "unused", older: "v0.0.0--", version: "v0.0.0--.0.20060102150405-hash" }, struct { major: string, older: string, version: string } { major: "unused", older: "v1.0.0+metadata", version: "v1.0.1-0.20060102150405-hash+metadata" }, struct { major: string, older: string, version: string } { major: "unused", older: "v2.0.0+incompatible", version: "v2.0.1-0.20060102150405-hash+incompatible" }, struct { major: string, older: string, version: string } { major: "unused", older: "v2.3.0-pre+incompatible", version: "v2.3.0-pre.0.20060102150405-hash+incompatible" } }

let pseudo_time = time::date(2006, 1, 2, 15, 4, 5, 0, time::utc)

export function test_pseudo_version(t: &testing::T) {
    for tt in pseudo_tests {
        let v = pseudo_version(tt.major, tt.older, pseudo_time, "hash")
        if v != tt.version {
            t.errorf("PseudoVersion(%q, %q, ...) = %v, want %v", tt.major, tt.older, v, tt.version)
        }
    }
}

export function test_is_pseudo_version(t: &testing::T) {
    for tt in pseudo_tests {
        if not is_pseudo_version(tt.version) {
            t.errorf("IsPseudoVersion(%q) = false, want true", tt.version)
        }
        if is_pseudo_version(tt.older) {
            t.errorf("IsPseudoVersion(%q) = true, want false", tt.older)
        }
    }
}

export function test_pseudo_version_time(t: &testing::T) {
    for tt in pseudo_tests {
        let (mutable tm, mutable err) = pseudo_version_time(tt.version)
        if (tm != pseudo_time) or (err != nil) {
            t.errorf("PseudoVersionTime(%q) = %v, %v, want %v, nil", tt.version, tm.format(time::RFC3339), err, pseudo_time.format(time::RFC3339))
        }
        (tm, err) = pseudo_version_time(tt.older)
        if (tm != (time::Time {})) or (err == nil) {
            t.errorf("PseudoVersionTime(%q) = %v, %v, want %v, error", tt.older, tm.format(time::RFC3339), err, time::Time {}.format(time::RFC3339))
        }
    }
}

export function test_invalid_pseudo_version_time(t: &testing::T) {
    const V = "---"
    {
        let (_, err) = pseudo_version_time(V)
        if err == nil {
            t.error("expected error, got nil instead")
        }
    }
}

export function test_pseudo_version_rev(t: &testing::T) {
    for tt in pseudo_tests {
        let (mutable rev, mutable err) = pseudo_version_rev(tt.version)
        if (rev != "hash") or (err != nil) {
            t.errorf("PseudoVersionRev(%q) = %q, %v, want %q, nil", tt.older, rev, err, "hash")
        }
        (rev, err) = pseudo_version_rev(tt.older)
        if (rev != "") or (err == nil) {
            t.errorf("PseudoVersionRev(%q) = %q, %v, want %q, error", tt.older, rev, err, "")
        }
    }
}

export function test_pseudo_version_base(t: &testing::T) {
    for tt in pseudo_tests {
        let (base, err) = pseudo_version_base(tt.version)
        if err != nil {
            t.errorf("PseudoVersionBase(%q): %v", tt.version, err)
        } else if base != tt.older {
            t.errorf("PseudoVersionBase(%q) = %q; want %q", tt.version, base, tt.older)
        }
    }
}

export function test_invalid_pseudo_version_base(t: &testing::T) {
    for in in ([string]) { "v0.0.0", "v0.0.0-", "v0.0.0-0.20060102150405-hash", "v0.1.0-0.20060102150405-hash", "v1.0.0-0.20060102150405-hash", "v0.0.0-20060102150405-hash+incompatible", "v0.0.0-20060102150405-hash+metadata" } {
        let (base, err) = pseudo_version_base(in)
        if (err == nil) or (base != "") {
            t.errorf("PseudoVersionBase(%q) = %q, %v; want \"\", error", in, base, err)
        }
    }
}

export function test_inc_decimal(t: &testing::T) {
    let cases = ([struct { in: string, want: string }]) { struct { in: string, want: string } { in: "0", want: "1" }, struct { in: string, want: string } { in: "1", want: "2" }, struct { in: string, want: string } { in: "99", want: "100" }, struct { in: string, want: string } { in: "100", want: "101" }, struct { in: string, want: string } { in: "101", want: "102" } }
    for tc in cases {
        let got = inc_decimal(tc.in)
        if got != tc.want {
            t.fatalf("incDecimal(%q) = %q; want %q", tc.in, tc.want, got)
        }
    }
}

export function test_dec_decimal(t: &testing::T) {
    let cases = ([struct { in: string, want: string }]) { struct { in: string, want: string } { in: "", want: "" }, struct { in: string, want: string } { in: "0", want: "" }, struct { in: string, want: string } { in: "00", want: "" }, struct { in: string, want: string } { in: "1", want: "0" }, struct { in: string, want: string } { in: "2", want: "1" }, struct { in: string, want: string } { in: "99", want: "98" }, struct { in: string, want: string } { in: "100", want: "99" }, struct { in: string, want: string } { in: "101", want: "100" } }
    for tc in cases {
        let got = dec_decimal(tc.in)
        if got != tc.want {
            t.fatalf("decDecimal(%q) = %q; want %q", tc.in, tc.want, got)
        }
    }
}
