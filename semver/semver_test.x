// Copyright 2018 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module semver

import math.rand
import slices
import sort as sort_pkg
import strings
import testing

let tests = ([struct { in: string, out: string }]) { struct { in: string, out: string } { in: "bad", out: "" }, struct { in: string, out: string } { in: "v1-alpha.beta.gamma", out: "" }, struct { in: string, out: string } { in: "v1-pre", out: "" }, struct { in: string, out: string } { in: "v1+meta", out: "" }, struct { in: string, out: string } { in: "v1-pre+meta", out: "" }, struct { in: string, out: string } { in: "v1.2-pre", out: "" }, struct { in: string, out: string } { in: "v1.2+meta", out: "" }, struct { in: string, out: string } { in: "v1.2-pre+meta", out: "" }, struct { in: string, out: string } { in: "v1.0.0-alpha", out: "v1.0.0-alpha" }, struct { in: string, out: string } { in: "v1.0.0-alpha.1", out: "v1.0.0-alpha.1" }, struct { in: string, out: string } { in: "v1.0.0-alpha.beta", out: "v1.0.0-alpha.beta" }, struct { in: string, out: string } { in: "v1.0.0-beta", out: "v1.0.0-beta" }, struct { in: string, out: string } { in: "v1.0.0-beta.2", out: "v1.0.0-beta.2" }, struct { in: string, out: string } { in: "v1.0.0-beta.11", out: "v1.0.0-beta.11" }, struct { in: string, out: string } { in: "v1.0.0-rc.1", out: "v1.0.0-rc.1" }, struct { in: string, out: string } { in: "v1", out: "v1.0.0" }, struct { in: string, out: string } { in: "v1.0", out: "v1.0.0" }, struct { in: string, out: string } { in: "v1.0.0", out: "v1.0.0" }, struct { in: string, out: string } { in: "v1.2", out: "v1.2.0" }, struct { in: string, out: string } { in: "v1.2.0", out: "v1.2.0" }, struct { in: string, out: string } { in: "v1.2.3-456", out: "v1.2.3-456" }, struct { in: string, out: string } { in: "v1.2.3-456.789", out: "v1.2.3-456.789" }, struct { in: string, out: string } { in: "v1.2.3-456-789", out: "v1.2.3-456-789" }, struct { in: string, out: string } { in: "v1.2.3-456a", out: "v1.2.3-456a" }, struct { in: string, out: string } { in: "v1.2.3-pre", out: "v1.2.3-pre" }, struct { in: string, out: string } { in: "v1.2.3-pre+meta", out: "v1.2.3-pre" }, struct { in: string, out: string } { in: "v1.2.3-pre.1", out: "v1.2.3-pre.1" }, struct { in: string, out: string } { in: "v1.2.3-zzz", out: "v1.2.3-zzz" }, struct { in: string, out: string } { in: "v1.2.3", out: "v1.2.3" }, struct { in: string, out: string } { in: "v1.2.3+meta", out: "v1.2.3" }, struct { in: string, out: string } { in: "v1.2.3+meta-pre", out: "v1.2.3" }, struct { in: string, out: string } { in: "v1.2.3+meta-pre.sha.256a", out: "v1.2.3" } }

export function test_is_valid(t: &testing::T) {
    for tt in tests {
        let ok = is_valid(tt.in)
        if ok != (tt.out != "") {
            t.errorf("IsValid(%q) = %v, want %v", tt.in, ok, not ok)
        }
    }
}

export function test_canonical(t: &testing::T) {
    for tt in tests {
        let out = canonical(tt.in)
        if out != tt.out {
            t.errorf("Canonical(%q) = %q, want %q", tt.in, out, tt.out)
        }
    }
}

export function test_major(t: &testing::T) {
    for tt in tests {
        let out = major(tt.in)
        let mutable want = ""
        {
            let i = strings::index(tt.out, ".")
            if i >= 0 {
                want = tt.out[..<i]
            }
        }
        if out != want {
            t.errorf("Major(%q) = %q, want %q", tt.in, out, want)
        }
    }
}

export function test_major_minor(t: &testing::T) {
    for tt in tests {
        let out = major_minor(tt.in)
        let mutable want: string = ""
        if tt.out != "" {
            want = tt.in
            {
                let i = strings::index(want, "+")
                if i >= 0 {
                    want = want[..<i]
                }
            }
            {
                let i_1 = strings::index(want, "-")
                if i_1 >= 0 {
                    want = want[..<i_1]
                }
            }
            when strings::count(want, ".") is {
                0 => {
                    want += ".0"
                }
                1 => {
                }
                2 => {
                    want = want[..<strings::last_index(want, ".")]
                }
            }
        }
        if out != want {
            t.errorf("MajorMinor(%q) = %q, want %q", tt.in, out, want)
        }
    }
}

export function test_prerelease(t: &testing::T) {
    for tt in tests {
        let pre = prerelease(tt.in)
        let mutable want: string = ""
        if tt.out != "" {
            {
                let i = strings::index(tt.out, "-")
                if i >= 0 {
                    want = tt.out[i..]
                }
            }
        }
        if pre != want {
            t.errorf("Prerelease(%q) = %q, want %q", tt.in, pre, want)
        }
    }
}

export function test_build(t: &testing::T) {
    for tt in tests {
        let build_1 = build(tt.in)
        let mutable want: string = ""
        if tt.out != "" {
            {
                let i = strings::index(tt.in, "+")
                if i >= 0 {
                    want = tt.in[i..]
                }
            }
        }
        if build_1 != want {
            t.errorf("Build(%q) = %q, want %q", tt.in, build_1, want)
        }
    }
}

export function test_compare(t: &testing::T) {
    for (i, ti) in tests {
        for (j, tj) in tests {
            let cmp = compare(ti.in, tj.in)
            let mutable want: integer = 0
            if ti.out == tj.out {
                want = 0
            } else if i < j {
                want = -1
            } else {
                want = +1
            }
            if cmp != want {
                t.errorf("Compare(%q, %q) = %d, want %d", ti.in, tj.in, cmp, want)
            }
        }
    }
}

export function test_sort(t: &testing::T) {
    let mutable versions = ([string])::with_length(tests.length())
    for (i, test) in tests {
        versions[i] = test.in
    }
    rand::shuffle(versions.length(), function(i_1: integer, j: integer) {
        (versions[i_1], versions[j]) = (versions[j], versions[i_1])
    })
    sort(versions)
    if not sort_pkg::is_sorted((versions as ByVersion)) {
        t.errorf("list is not sorted:\n%s", strings::join(versions, "\n"))
    }
    let golden = ([string]) { "bad", "v1+meta", "v1-alpha.beta.gamma", "v1-pre", "v1-pre+meta", "v1.2+meta", "v1.2-pre", "v1.2-pre+meta", "v1.0.0-alpha", "v1.0.0-alpha.1", "v1.0.0-alpha.beta", "v1.0.0-beta", "v1.0.0-beta.2", "v1.0.0-beta.11", "v1.0.0-rc.1", "v1", "v1.0", "v1.0.0", "v1.2", "v1.2.0", "v1.2.3-456", "v1.2.3-456.789", "v1.2.3-456-789", "v1.2.3-456a", "v1.2.3-pre", "v1.2.3-pre+meta", "v1.2.3-pre.1", "v1.2.3-zzz", "v1.2.3", "v1.2.3+meta", "v1.2.3+meta-pre", "v1.2.3+meta-pre.sha.256a" }
    if not slices::equal(versions, golden) {
        t.errorf("list is not sorted correctly\ngot:\n%v\nwant:\n%v", versions, golden)
    }
}

export function test_max(t: &testing::T) {
    for (i, ti) in tests {
        for (j, tj) in tests {
            let max_1 = max(ti.in, tj.in)
            let mutable want = canonical(ti.in)
            if i < j {
                want = canonical(tj.in)
            }
            if max_1 != want {
                t.errorf("Max(%q, %q) = %q, want %q", ti.in, tj.in, max_1, want)
            }
        }
    }
}

let v1 = "v1.0.0+metadata-dash"
let v2 = "v1.0.0+metadata-dash1"

export function benchmark_compare(b: &testing::B) {
    while b.loop() {
        if compare(v1, v2) != 0 {
            b.fatalf("bad compare")
        }
    }
}
