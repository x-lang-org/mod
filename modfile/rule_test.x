// Copyright 2018 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module modfile

import bytes
import fmt
import strings
import testing
import "golang.org/x/mod/module" as module_val

let add_require_tests = ([struct { desc: string, in: string, path: string, vers: string, out: string }]) { struct { desc: string, in: string, path: string, vers: string, out: string } { desc: "existing", in: "\n\t\tmodule m\n\t\trequire x.y/z v1.2.3\n\t\t", path: "x.y/z", vers: "v1.5.6", out: "\n\t\tmodule m\n\t\trequire x.y/z v1.5.6\n\t\t" }, struct { desc: string, in: string, path: string, vers: string, out: string } { desc: "existing2", in: "\n\t\tmodule m\n\t\trequire (\n\t\t\tx.y/z v1.2.3 // first\n\t\t\tx.z/a v0.1.0 // first-a\n\t\t)\n\t\trequire x.y/z v1.4.5 // second\n\t\trequire (\n\t\t\tx.y/z v1.6.7 // third\n\t\t\tx.z/a v0.2.0 // third-a\n\t\t)\n\t\t", path: "x.y/z", vers: "v1.8.9", out: "\n\t\tmodule m\n\n\t\trequire (\n\t\t\tx.y/z v1.8.9 // first\n\t\t\tx.z/a v0.1.0 // first-a\n\t\t)\n\n\t\trequire x.z/a v0.2.0 // third-a\n\t\t" }, struct { desc: string, in: string, path: string, vers: string, out: string } { desc: "new", in: "\n\t\tmodule m\n\t\trequire x.y/z v1.2.3\n\t\t", path: "x.y/w", vers: "v1.5.6", out: "\n\t\tmodule m\n\t\trequire (\n\t\t\tx.y/z v1.2.3\n\t\t\tx.y/w v1.5.6\n\t\t)\n\t\t" }, struct { desc: string, in: string, path: string, vers: string, out: string } { desc: "new2", in: "\n\t\tmodule m\n\t\trequire x.y/z v1.2.3\n\t\trequire x.y/q/v2 v2.3.4\n\t\t", path: "x.y/w", vers: "v1.5.6", out: "\n\t\tmodule m\n\t\trequire x.y/z v1.2.3\n\t\trequire (\n\t\t\tx.y/q/v2 v2.3.4\n\t\t\tx.y/w v1.5.6\n\t\t)\n\t\t" }, struct { desc: string, in: string, path: string, vers: string, out: string } { desc: "unattached_comments", in: "\n\t\tmodule m\n\t\trequire (\n\t\t\tfoo v0.0.0-00010101000000-000000000000\n\t\t\t// bar v0.0.0-00010101000000-000000000000\n\t\t)\n\t\t", path: "foo", vers: "v0.0.0-00010101000000-000000000000", out: "\n\t\tmodule m\n\t\trequire (\n\t\t\tfoo v0.0.0-00010101000000-000000000000\n\t\t\t// bar v0.0.0-00010101000000-000000000000\n\t\t)\n\t\t" } }

struct Require_1 {
    path: string,
    vers: string,
    indirect: boolean,
}

let set_require_tests = ([struct { desc: string, in: string, mods: [Require_1], out: string }]) { struct { desc: string, in: string, mods: [Require_1], out: string } { desc: "https://golang.org/issue/45932", in: "module m\n\t\trequire (\n\t\t\tx.y/a v1.2.3 //indirect\n\t\t\tx.y/b v1.2.3\n\t\t\tx.y/c v1.2.3\n\t\t)\n\t\t", mods: ([Require_1]) { Require_1 { path: "x.y/a", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/b", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/c", vers: "v1.2.3", indirect: false } }, out: "module m\n\t\trequire (\n\t\t\tx.y/a v1.2.3\n\t\t\tx.y/b v1.2.3\n\t\t\tx.y/c v1.2.3\n\t\t)\n\t\t" }, struct { desc: string, in: string, mods: [Require_1], out: string } { desc: "existing", in: "module m\n\t\trequire (\n\t\t\tx.y/b v1.2.3\n\n\t\t\tx.y/a v1.2.3\n\t\t\tx.y/d v1.2.3\n\t\t)\n\t\t", mods: ([Require_1]) { Require_1 { path: "x.y/a", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/b", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/c", vers: "v1.2.3", indirect: false } }, out: "module m\n\t\trequire (\n\t\t\tx.y/a v1.2.3\n\t\t\tx.y/b v1.2.3\n\t\t\tx.y/c v1.2.3\n\t\t)\n\t\t" }, struct { desc: string, in: string, mods: [Require_1], out: string } { desc: "existing_indirect", in: "module m\n\t\trequire (\n\t\t\tx.y/a v1.2.3\n\t\t\tx.y/b v1.2.3 //\n\t\t\tx.y/c v1.2.3 //c\n\t\t\tx.y/d v1.2.3 //   c\n\t\t\tx.y/e v1.2.3 // indirect\n\t\t\tx.y/f v1.2.3 //indirect\n\t\t\tx.y/g v1.2.3 //\tindirect\n\t\t)\n\t\t", mods: ([Require_1]) { Require_1 { path: "x.y/a", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/b", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/c", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/d", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/e", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/f", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/g", vers: "v1.2.3", indirect: true } }, out: "module m\n\t\trequire (\n\t\t\tx.y/a v1.2.3 // indirect\n\t\t\tx.y/b v1.2.3 // indirect\n\t\t\tx.y/c v1.2.3 // indirect; c\n\t\t\tx.y/d v1.2.3 // indirect; c\n\t\t\tx.y/e v1.2.3 // indirect\n\t\t\tx.y/f v1.2.3 //indirect\n\t\t\tx.y/g v1.2.3 //\tindirect\n\t\t)\n\t\t" }, struct { desc: string, in: string, mods: [Require_1], out: string } { desc: "existing_multi", in: "module m\n\t\trequire x.y/a v1.2.3\n\t\trequire x.y/b v1.2.3\n\t\trequire x.y/c v1.0.0 // not v1.2.3!\n\t\trequire x.y/d v1.2.3 // comment kept\n\t\trequire x.y/e v1.2.3 // comment kept\n\t\trequire x.y/f v1.2.3 // indirect\n\t\trequire x.y/g v1.2.3 // indirect\n\t\t", mods: ([Require_1]) { Require_1 { path: "x.y/h", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/a", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/b", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/c", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/d", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/e", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/f", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/g", vers: "v1.2.3", indirect: false } }, out: "module m\n\t\trequire x.y/a v1.2.3\n\n\t\trequire x.y/b v1.2.3\n\n\t\trequire x.y/c v1.2.3 // not v1.2.3!\n\n\t\trequire x.y/d v1.2.3 // comment kept\n\n\t\trequire x.y/e v1.2.3 // indirect; comment kept\n\n\t\trequire x.y/f v1.2.3\n\n\t\trequire (\n\t\t\tx.y/g v1.2.3\n\t\t\tx.y/h v1.2.3\n\t\t)\n\t\t" }, struct { desc: string, in: string, mods: [Require_1], out: string } { desc: "existing_duplicate", in: "module m\n\t\trequire (\n\t\t\tx.y/a v1.0.0 // zero\n\t\t\tx.y/a v1.1.0 // one\n\t\t\tx.y/a v1.2.3 // two\n\t\t)\n\t\t", mods: ([Require_1]) { Require_1 { path: "x.y/a", vers: "v1.2.3", indirect: true } }, out: "module m\n\t\trequire x.y/a v1.2.3 // indirect; zero\n\t\t" }, struct { desc: string, in: string, mods: [Require_1], out: string } { desc: "existing_duplicate_multi", in: "module m\n\t\trequire x.y/a v1.0.0 // zero\n\t\trequire x.y/a v1.1.0 // one\n\t\trequire x.y/a v1.2.3 // two\n\t\t", mods: ([Require_1]) { Require_1 { path: "x.y/a", vers: "v1.2.3", indirect: true } }, out: "module m\n\t\trequire x.y/a v1.2.3 // indirect; zero\n\t\t" } }

let set_require_separate_indirect_tests = ([struct { desc: string, in: string, mods: [Require_1], out: string }]) { struct { desc: string, in: string, mods: [Require_1], out: string } { desc: "https://golang.org/issue/45932", in: "module m\n\t\trequire (\n\t\t\tx.y/a v1.2.3 //indirect\n\t\t\tx.y/b v1.2.3\n\t\t\tx.y/c v1.2.3\n\t\t)\n\t\t", mods: ([Require_1]) { Require_1 { path: "x.y/a", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/b", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/c", vers: "v1.2.3", indirect: false } }, out: "module m\n\t\trequire (\n\t\t\tx.y/a v1.2.3\n\t\t\tx.y/b v1.2.3\n\t\t\tx.y/c v1.2.3\n\t\t)\n\t\t" }, struct { desc: string, in: string, mods: [Require_1], out: string } { desc: "existing", in: "module m\n\t\trequire (\n\t\t\tx.y/b v1.2.3\n\n\t\t\tx.y/a v1.2.3\n\t\t\tx.y/d v1.2.3\n\t\t)\n\t\t", mods: ([Require_1]) { Require_1 { path: "x.y/a", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/b", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/c", vers: "v1.2.3", indirect: false } }, out: "module m\n\t\trequire (\n\t\t\tx.y/a v1.2.3\n\t\t\tx.y/b v1.2.3\n\t\t\tx.y/c v1.2.3\n\t\t)\n\t\t" }, struct { desc: string, in: string, mods: [Require_1], out: string } { desc: "existing_indirect", in: "module m\n\t\trequire (\n\t\t\tx.y/a v1.2.3\n\t\t\tx.y/b v1.2.3 //\n\t\t\tx.y/c v1.2.3 //c\n\t\t\tx.y/d v1.2.3 //   c\n\t\t\tx.y/e v1.2.3 // indirect\n\t\t\tx.y/f v1.2.3 //indirect\n\t\t\tx.y/g v1.2.3 //\tindirect\n\t\t)\n\t\t", mods: ([Require_1]) { Require_1 { path: "x.y/a", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/b", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/c", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/d", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/e", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/f", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/g", vers: "v1.2.3", indirect: true } }, out: "module m\n\t\trequire (\n\t\t\tx.y/a v1.2.3 // indirect\n\t\t\tx.y/b v1.2.3 // indirect\n\t\t\tx.y/c v1.2.3 // indirect; c\n\t\t\tx.y/d v1.2.3 // indirect; c\n\t\t\tx.y/e v1.2.3 // indirect\n\t\t\tx.y/f v1.2.3 //indirect\n\t\t\tx.y/g v1.2.3 //\tindirect\n\t\t)\n\t\t" }, struct { desc: string, in: string, mods: [Require_1], out: string } { desc: "existing_line", in: "module m\n\t\trequire x.y/a v1.0.0\n\t\trequire x.y/c v1.0.0 // indirect\n\t\t", mods: ([Require_1]) { Require_1 { path: "x.y/a", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/b", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/c", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/d", vers: "v1.2.3", indirect: true } }, out: "module m\n\t\trequire (\n\t\t\tx.y/a v1.2.3\n\t\t\tx.y/b v1.2.3\n\t\t)\n\t\trequire (\n\t\t\tx.y/c v1.2.3 // indirect\n\t\t\tx.y/d v1.2.3 // indirect\n\t\t)" }, struct { desc: string, in: string, mods: [Require_1], out: string } { desc: "existing_multi", in: "module m\n\t\trequire x.y/a v1.2.3\n\t\trequire x.y/b v1.2.3 // demoted to indirect\n\t\trequire x.y/c v1.0.0 // not v1.2.3!\n\t\trequire x.y/d v1.2.3 // comment kept\n\t\trequire x.y/e v1.2.3 // comment kept\n\t\trequire x.y/f v1.2.3 // indirect; promoted to direct\n\t\t// promoted to direct\n\t\trequire x.y/g v1.2.3 // indirect\n\t\trequire x.y/i v1.2.3 // indirect\n\t\trequire x.y/j v1.2.3 // indirect\n\t\t", mods: ([Require_1]) { Require_1 { path: "x.y/h", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/i", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/j", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/a", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/b", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/c", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/d", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/e", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/f", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/g", vers: "v1.2.3", indirect: false } }, out: "module m\n\t\trequire (\n\t\t\tx.y/a v1.2.3\n\t\t\tx.y/h v1.2.3\n\t\t)\n\t\trequire x.y/b v1.2.3 // indirect; demoted to indirect\n\t\trequire x.y/c v1.2.3 // not v1.2.3!\n\t\trequire x.y/d v1.2.3 // comment kept\n\t\trequire x.y/e v1.2.3 // indirect; comment kept\n\t\trequire x.y/f v1.2.3 // promoted to direct\n\t\t// promoted to direct\n\t\trequire x.y/g v1.2.3\n\t\trequire x.y/i v1.2.3 // indirect\n\t\trequire x.y/j v1.2.3 // indirect\n\t\t" }, struct { desc: string, in: string, mods: [Require_1], out: string } { desc: "existing_duplicate", in: "module m\n\t\trequire (\n\t\t\tx.y/a v1.0.0 // zero\n\t\t\tx.y/a v1.1.0 // one\n\t\t\tx.y/a v1.2.3 // two\n\t\t)\n\t\t", mods: ([Require_1]) { Require_1 { path: "x.y/a", vers: "v1.2.3", indirect: true } }, out: "module m\n\t\trequire x.y/a v1.2.3 // indirect; zero\n\t\t" }, struct { desc: string, in: string, mods: [Require_1], out: string } { desc: "existing_duplicate_multi", in: "module m\n\t\trequire x.y/a v1.0.0 // zero\n\t\trequire x.y/a v1.1.0 // one\n\t\trequire x.y/a v1.2.3 // two\n\t\t", mods: ([Require_1]) { Require_1 { path: "x.y/a", vers: "v1.2.3", indirect: true } }, out: "module m\n\t\trequire x.y/a v1.2.3 // indirect; zero\n\t\t" }, struct { desc: string, in: string, mods: [Require_1], out: string } { desc: "existing_duplicate_mix_indirect", in: "module m\n\t\trequire (\n\t\t\tx.y/a v1.0.0 // zero\n\t\t\tx.y/a v1.1.0 // indirect; one\n\t\t\tx.y/a v1.2.3 // indirect; two\n\t\t)\n\t\t", mods: ([Require_1]) { Require_1 { path: "x.y/a", vers: "v1.2.3", indirect: true } }, out: "module m\n\t\trequire x.y/a v1.2.3 // indirect; zero\n\t\t" }, struct { desc: string, in: string, mods: [Require_1], out: string } { desc: "existing_duplicate_mix_direct", in: "module m\n\t\trequire (\n\t\t\tx.y/a v1.0.0 // indirect; zero\n\t\t\tx.y/a v1.1.0 // one\n\t\t\tx.y/a v1.2.3 // two\n\t\t)\n\t\t", mods: ([Require_1]) { Require_1 { path: "x.y/a", vers: "v1.2.3", indirect: false } }, out: "module m\n\t\trequire x.y/a v1.2.3 // zero\n\t\t" }, struct { desc: string, in: string, mods: [Require_1], out: string } { desc: "add_indirect_after_last_direct", in: "module m\n\t\trequire (\n\t\t\tx.y/a v1.0.0 // comment a preserved\n\t\t\tx.y/d v1.0.0 // comment d preserved\n\t\t)\n\t\trequire (\n\t\t\tx.y/b v1.0.0 // comment b preserved\n\t\t\tx.y/e v1.0.0 // comment e preserved\n\t\t)\n\t\tgo 1.17\n\t\t", mods: ([Require_1]) { Require_1 { path: "x.y/a", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/b", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/c", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/d", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/e", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/f", vers: "v1.2.3", indirect: true } }, out: "module m\n\t\trequire (\n\t\t\tx.y/a v1.2.3 // comment a preserved\n\t\t\tx.y/d v1.2.3 // comment d preserved\n\t\t)\n\t\trequire (\n\t\t\tx.y/b v1.2.3 // comment b preserved\n\t\t\tx.y/e v1.2.3 // comment e preserved\n\t\t)\n\t\trequire (\n\t\t\tx.y/c v1.2.3 // indirect\n\t\t\tx.y/f v1.2.3 // indirect\n\t\t)\n\t\tgo 1.17\n\t\t" }, struct { desc: string, in: string, mods: [Require_1], out: string } { desc: "add_direct_before_first_indirect", in: "module m\n\t\trequire (\n\t\t\tx.y/b v1.0.0 // indirect; comment b preserved\n\t\t\tx.y/e v1.0.0 // indirect; comment d preserved\n\t\t)\n\t\trequire (\n\t\t\tx.y/c v1.0.0 // indirect; comment c preserved\n\t\t\tx.y/f v1.0.0 // indirect; comment e preserved\n\t\t)\n\t\t", mods: ([Require_1]) { Require_1 { path: "x.y/a", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/b", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/c", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/d", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/e", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/f", vers: "v1.2.3", indirect: true } }, out: "module m\n\t\trequire (\n\t\t\tx.y/b v1.2.3 // indirect; comment b preserved\n\t\t\tx.y/e v1.2.3 // indirect; comment d preserved\n\t\t)\n\t\trequire (\n\t\t\tx.y/c v1.2.3 // indirect; comment c preserved\n\t\t\tx.y/f v1.2.3 // indirect; comment e preserved\n\t\t)\n\t\trequire (\n\t\t\tx.y/a v1.2.3\n\t\t\tx.y/d v1.2.3\n\t\t)\n\t\t" }, struct { desc: string, in: string, mods: [Require_1], out: string } { desc: "add_indirect_after_mixed", in: "module m\n\t\trequire (\n\t\t\tx.y/a v1.0.0\n\t\t\tx.y/b v1.0.0 // indirect\n\t\t)\n\t\t", mods: ([Require_1]) { Require_1 { path: "x.y/a", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/b", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/c", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/d", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/e", vers: "v1.2.3", indirect: true } }, out: "module m\n\t\trequire (\n\t\t\tx.y/a v1.2.3\n\t\t\tx.y/d v1.2.3\n\t\t)\n\t\trequire (\n\t\t\tx.y/b v1.2.3 // indirect\n\t\t\tx.y/c v1.2.3 // indirect\n\t\t\tx.y/e v1.2.3 // indirect\n\t\t)\n\t\t" }, struct { desc: string, in: string, mods: [Require_1], out: string } { desc: "preserve_block_comment_indirect_to_direct", in: "module m\n\t\t// save\n\t\trequire (\n\t\t\tx.y/a v1.2.3 // indirect\n\t\t)\n\t\t", mods: ([Require_1]) { Require_1 { path: "x.y/a", vers: "v1.2.3", indirect: false } }, out: "module m\n\n\t\t// save\n\t\trequire x.y/a v1.2.3\n\t\t" }, struct { desc: string, in: string, mods: [Require_1], out: string } { desc: "preserve_block_comment_direct_to_indirect", in: "module m\n\t\t// save\n\t\trequire (\n\t\t\tx.y/a v1.2.3\n\t\t)\n\t\t", mods: ([Require_1]) { Require_1 { path: "x.y/a", vers: "v1.2.3", indirect: true } }, out: "module m\n\n\t\t// save\n\t\trequire x.y/a v1.2.3 // indirect\n\t\t" }, struct { desc: string, in: string, mods: [Require_1], out: string } { desc: "regroup_flat_uncommented_block", in: "module m\n\t\trequire (\n\t\t\tx.y/a v1.0.0 // a\n\t\t\tx.y/b v1.0.0 // indirect; b\n\t\t\tx.y/c v1.0.0 // indirect\n\t\t)", mods: ([Require_1]) { Require_1 { path: "x.y/a", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/b", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/c", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/d", vers: "v1.2.3", indirect: false } }, out: "module m\n\t\trequire (\n\t\t\tx.y/a v1.2.3 // a\n\t\t\tx.y/d v1.2.3\n\t\t)\n\t\trequire (\n\t\t\tx.y/b v1.2.3 // indirect; b\n\t\t\tx.y/c v1.2.3 // indirect\n\t\t)" }, struct { desc: string, in: string, mods: [Require_1], out: string } { desc: "dont_regroup_flat_commented_block", in: "module m\n\t\t// dont regroup\n\t\trequire (\n\t\t\tx.y/a v1.0.0\n\t\t\tx.y/b v1.0.0 // indirect\n\t\t\tx.y/c v1.0.0 // indirect\n\t\t)", mods: ([Require_1]) { Require_1 { path: "x.y/a", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/b", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/c", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/d", vers: "v1.2.3", indirect: false } }, out: "module m\n\t\t// dont regroup\n\t\trequire (\n\t\t\tx.y/a v1.2.3\n\t\t\tx.y/b v1.2.3 // indirect\n\t\t\tx.y/c v1.2.3 // indirect\n\t\t)\n\t\trequire x.y/d v1.2.3" } }

let set_require_simplify_tests = ([struct { desc: string, in: string, mods: [Require_1], out: string }]) { struct { desc: string, in: string, mods: [Require_1], out: string } { desc: "https://golang.org/issue/45932", in: "module m\n\t\trequire (\n\t\t\tx.y/a v1.2.3 //indirect\n\t\t\tx.y/b v1.2.3\n\t\t\tx.y/c v1.2.3\n\t\t)\n\t\t", mods: ([Require_1]) { Require_1 { path: "x.y/a", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/b", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/c", vers: "v1.2.3", indirect: false } }, out: "module m\n\t\trequire (\n\t\t\tx.y/a v1.2.3\n\t\t\tx.y/b v1.2.3\n\t\t\tx.y/c v1.2.3\n\t\t)\n\t\t" }, struct { desc: string, in: string, mods: [Require_1], out: string } { desc: "existing", in: "module m\n\t\trequire (\n\t\t\tx.y/b v1.2.3\n\n\t\t\tx.y/a v1.2.3\n\t\t\tx.y/d v1.2.3\n\t\t)\n\t\t", mods: ([Require_1]) { Require_1 { path: "x.y/a", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/b", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/c", vers: "v1.2.3", indirect: false } }, out: "module m\n\t\trequire (\n\t\t\tx.y/a v1.2.3\n\t\t\tx.y/b v1.2.3\n\t\t\tx.y/c v1.2.3\n\t\t)\n\t\t" }, struct { desc: string, in: string, mods: [Require_1], out: string } { desc: "existing_indirect", in: "module m\n\t\trequire (\n\t\t\tx.y/a v1.2.3\n\t\t\tx.y/b v1.2.3 //\n\t\t\tx.y/c v1.2.3 //c\n\t\t)\n\t\trequire (\n\t\t\tx.y/d v1.2.3 //   c\n\t\t\tx.y/e v1.2.3 // indirect\n\t\t)\n\t\trequire (\n\t\t\tx.y/f v1.2.3 //indirect\n\t\t\tx.y/g v1.2.3 //\tindirect\n\t\t)\n\t\t", mods: ([Require_1]) { Require_1 { path: "x.y/a", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/b", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/c", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/d", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/e", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/f", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/g", vers: "v1.2.3", indirect: true } }, out: "module m\n\t\trequire (\n\t\t\tx.y/a v1.2.3 // indirect\n\t\t\tx.y/b v1.2.3 // indirect\n\t\t\tx.y/c v1.2.3 // indirect; c\n\t\t\tx.y/d v1.2.3 // indirect; c\n\t\t\tx.y/e v1.2.3 // indirect\n\t\t\tx.y/f v1.2.3 //indirect\n\t\t\tx.y/g v1.2.3 //\tindirect\n\t\t)\n\t\t" }, struct { desc: string, in: string, mods: [Require_1], out: string } { desc: "existing_line", in: "module m\n\t\trequire x.y/a v1.0.0\n\t\trequire x.y/c v1.0.0 // indirect\n\t\t", mods: ([Require_1]) { Require_1 { path: "x.y/a", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/b", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/c", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/d", vers: "v1.2.3", indirect: true } }, out: "module m\n\t\trequire (\n\t\t\tx.y/a v1.2.3\n\t\t\tx.y/b v1.2.3\n\t\t)\n\t\trequire (\n\t\t\tx.y/c v1.2.3 // indirect\n\t\t\tx.y/d v1.2.3 // indirect\n\t\t)" }, struct { desc: string, in: string, mods: [Require_1], out: string } { desc: "existing_multi", in: "module m\n\t\trequire x.y/a v1.2.3\n\t\trequire x.y/b v1.2.3 // demoted to indirect\n\t\trequire x.y/c v1.0.0 // not v1.2.3!\n\t\trequire x.y/d v1.2.3 // comment kept\n\t\trequire x.y/e v1.2.3 // comment kept\n\t\trequire x.y/f v1.2.3 // indirect; promoted to direct\n\t\t// promoted to direct\n\t\trequire x.y/g v1.2.3 // indirect\n\t\trequire x.y/i v1.2.3 // indirect\n\t\trequire x.y/j v1.2.3 // indirect\n\t\t", mods: ([Require_1]) { Require_1 { path: "x.y/h", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/i", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/j", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/a", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/b", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/c", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/d", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/e", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/f", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/g", vers: "v1.2.3", indirect: false } }, out: "module m\n\t\trequire (\n\t\t\tx.y/a v1.2.3\n\t\t\tx.y/c v1.2.3 // not v1.2.3!\n\t\t\tx.y/d v1.2.3 // comment kept\n\t\t\tx.y/f v1.2.3 // promoted to direct\n\t\t\t// promoted to direct\n\t\t\tx.y/g v1.2.3\n\t\t\tx.y/h v1.2.3\n\t\t)\n\t\trequire (\n\t\t\tx.y/b v1.2.3 // indirect; demoted to indirect\n\t\t\tx.y/e v1.2.3 // indirect; comment kept\n\t\t\tx.y/i v1.2.3 // indirect\n\t\t\tx.y/j v1.2.3 // indirect\n\t\t)\n\t\t" }, struct { desc: string, in: string, mods: [Require_1], out: string } { desc: "existing_duplicate", in: "module m\n\t\trequire (\n\t\t\tx.y/a v1.0.0 // zero\n\t\t\tx.y/a v1.1.0 // one\n\t\t\tx.y/a v1.2.3 // two\n\t\t)\n\t\t", mods: ([Require_1]) { Require_1 { path: "x.y/a", vers: "v1.2.3", indirect: true } }, out: "module m\n\t\trequire x.y/a v1.2.3 // indirect; zero\n\t\t" }, struct { desc: string, in: string, mods: [Require_1], out: string } { desc: "existing_duplicate_multi", in: "module m\n\t\trequire x.y/a v1.0.0 // zero\n\t\trequire x.y/a v1.1.0 // one\n\t\trequire x.y/a v1.2.3 // two\n\t\t", mods: ([Require_1]) { Require_1 { path: "x.y/a", vers: "v1.2.3", indirect: true } }, out: "module m\n\t\trequire x.y/a v1.2.3 // indirect; zero\n\t\t" }, struct { desc: string, in: string, mods: [Require_1], out: string } { desc: "existing_duplicate_mix_indirect", in: "module m\n\t\trequire (\n\t\t\tx.y/a v1.0.0 // zero\n\t\t\tx.y/a v1.1.0 // indirect; one\n\t\t\tx.y/a v1.2.3 // indirect; two\n\t\t)\n\t\t", mods: ([Require_1]) { Require_1 { path: "x.y/a", vers: "v1.2.3", indirect: true } }, out: "module m\n\t\trequire x.y/a v1.2.3 // indirect; zero\n\t\t" }, struct { desc: string, in: string, mods: [Require_1], out: string } { desc: "existing_duplicate_mix_direct", in: "module m\n\t\trequire (\n\t\t\tx.y/a v1.0.0 // indirect; zero\n\t\t\tx.y/a v1.1.0 // one\n\t\t\tx.y/a v1.2.3 // two\n\t\t)\n\t\t", mods: ([Require_1]) { Require_1 { path: "x.y/a", vers: "v1.2.3", indirect: false } }, out: "module m\n\t\trequire x.y/a v1.2.3 // zero\n\t\t" }, struct { desc: string, in: string, mods: [Require_1], out: string } { desc: "add_indirect_after_last_direct", in: "module m\n\t\trequire (\n\t\t\tx.y/a v1.0.0 // comment a preserved\n\t\t\tx.y/d v1.0.0 // comment d preserved\n\t\t)\n\t\trequire (\n\t\t\tx.y/b v1.0.0 // comment b preserved\n\t\t\tx.y/e v1.0.0 // comment e preserved\n\t\t)\n\t\tgo 1.17\n\t\t", mods: ([Require_1]) { Require_1 { path: "x.y/a", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/b", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/c", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/d", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/e", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/f", vers: "v1.2.3", indirect: true } }, out: "module m\n\t\trequire (\n\t\t\tx.y/a v1.2.3 // comment a preserved\n\t\t\tx.y/b v1.2.3 // comment b preserved\n\t\t\tx.y/d v1.2.3 // comment d preserved\n\t\t\tx.y/e v1.2.3 // comment e preserved\n\t\t)\n\t\trequire (\n\t\t\tx.y/c v1.2.3 // indirect\n\t\t\tx.y/f v1.2.3 // indirect\n\t\t)\n\t\tgo 1.17\n\t\t" }, struct { desc: string, in: string, mods: [Require_1], out: string } { desc: "add_direct_before_first_indirect", in: "module m\n\t\trequire (\n\t\t\tx.y/b v1.0.0 // indirect; comment b preserved\n\t\t\tx.y/e v1.0.0 // indirect; comment d preserved\n\t\t)\n\t\trequire (\n\t\t\tx.y/c v1.0.0 // indirect; comment c preserved\n\t\t\tx.y/f v1.0.0 // indirect; comment e preserved\n\t\t)\n\t\t", mods: ([Require_1]) { Require_1 { path: "x.y/a", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/b", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/c", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/d", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/e", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/f", vers: "v1.2.3", indirect: true } }, out: "module m\n\t\trequire (\n\t\t\tx.y/a v1.2.3\n\t\t\tx.y/d v1.2.3\n\t\t)\n\t\trequire (\n\t\t\tx.y/b v1.2.3 // indirect; comment b preserved\n\t\t\tx.y/c v1.2.3 // indirect; comment c preserved\n\t\t\tx.y/e v1.2.3 // indirect; comment d preserved\n\t\t\tx.y/f v1.2.3 // indirect; comment e preserved\n\t\t)\n\t\t" }, struct { desc: string, in: string, mods: [Require_1], out: string } { desc: "add_indirect_after_mixed", in: "module m\n\t\trequire (\n\t\t\tx.y/a v1.0.0\n\t\t\tx.y/b v1.0.0 // indirect\n\t\t)\n\t\t", mods: ([Require_1]) { Require_1 { path: "x.y/a", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/b", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/c", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/d", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/e", vers: "v1.2.3", indirect: true } }, out: "module m\n\t\trequire (\n\t\t\tx.y/a v1.2.3\n\t\t\tx.y/d v1.2.3\n\t\t)\n\t\trequire (\n\t\t\tx.y/b v1.2.3 // indirect\n\t\t\tx.y/c v1.2.3 // indirect\n\t\t\tx.y/e v1.2.3 // indirect\n\t\t)\n\t\t" }, struct { desc: string, in: string, mods: [Require_1], out: string } { desc: "preserve_block_comment_indirect_to_direct", in: "module m\n\t\t// save\n\t\trequire (\n\t\t\tx.y/a v1.2.3 // indirect\n\t\t)\n\t\t", mods: ([Require_1]) { Require_1 { path: "x.y/a", vers: "v1.2.3", indirect: false } }, out: "module m\n\n\t\t// save\n\t\trequire x.y/a v1.2.3\n\t\t" }, struct { desc: string, in: string, mods: [Require_1], out: string } { desc: "preserve_block_comment_direct_to_indirect", in: "module m\n\t\t// save\n\t\trequire (\n\t\t\tx.y/a v1.2.3\n\t\t)\n\t\t", mods: ([Require_1]) { Require_1 { path: "x.y/a", vers: "v1.2.3", indirect: true } }, out: "module m\n\n\t\t// save\n\t\trequire x.y/a v1.2.3 // indirect\n\t\t" }, struct { desc: string, in: string, mods: [Require_1], out: string } { desc: "regroup_flat_uncommented_block", in: "module m\n\t\trequire (\n\t\t\tx.y/a v1.0.0 // a\n\t\t\tx.y/b v1.0.0 // indirect; b\n\t\t\tx.y/c v1.0.0 // indirect\n\t\t)", mods: ([Require_1]) { Require_1 { path: "x.y/a", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/b", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/c", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/d", vers: "v1.2.3", indirect: false } }, out: "module m\n\t\trequire (\n\t\t\tx.y/a v1.2.3 // a\n\t\t\tx.y/d v1.2.3\n\t\t)\n\t\trequire (\n\t\t\tx.y/b v1.2.3 // indirect; b\n\t\t\tx.y/c v1.2.3 // indirect\n\t\t)" }, struct { desc: string, in: string, mods: [Require_1], out: string } { desc: "dont_regroup_flat_commented_block", in: "module m\n\t\t// dont regroup\n\t\trequire (\n\t\t\tx.y/a v1.0.0\n\t\t\tx.y/b v1.0.0 // indirect\n\t\t\tx.y/c v1.0.0 // indirect\n\t\t)", mods: ([Require_1]) { Require_1 { path: "x.y/a", vers: "v1.2.3", indirect: false }, Require_1 { path: "x.y/b", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/c", vers: "v1.2.3", indirect: true }, Require_1 { path: "x.y/d", vers: "v1.2.3", indirect: false } }, out: "module m\n\t\t// dont regroup\n\t\trequire (\n\t\t\tx.y/a v1.2.3\n\t\t\tx.y/d v1.2.3\n\t\t)\n\t\trequire (\n\t\t\tx.y/b v1.2.3 // indirect\n\t\t\tx.y/c v1.2.3 // indirect\n\t\t)" } }

let add_go_tests = ([struct { desc: string, in: string, version: string, out: string }]) { struct { desc: string, in: string, version: string, out: string } { desc: "module_only", in: "module m\n\t\t", version: "1.14", out: "module m\n\t\tgo 1.14\n\t\t" }, struct { desc: string, in: string, version: string, out: string } { desc: "module_before_require", in: "module m\n\t\trequire x.y/a v1.2.3\n\t\t", version: "1.14", out: "module m\n\t\tgo 1.14\n\t\trequire x.y/a v1.2.3\n\t\t" }, struct { desc: string, in: string, version: string, out: string } { desc: "require_before_module", in: "require x.y/a v1.2.3\n\t\tmodule example.com/inverted\n\t\t", version: "1.14", out: "require x.y/a v1.2.3\n\t\tmodule example.com/inverted\n\t\tgo 1.14\n\t\t" }, struct { desc: string, in: string, version: string, out: string } { desc: "require_only", in: "require x.y/a v1.2.3\n\t\t", version: "1.14", out: "require x.y/a v1.2.3\n\t\tgo 1.14\n\t\t" } }

let drop_go_tests = ([struct { desc: string, in: string, out: string }]) { struct { desc: string, in: string, out: string } { desc: "module_only", in: "module m\n\t\tgo 1.14\n\t\t", out: "module m\n\t\t" }, struct { desc: string, in: string, out: string } { desc: "module_before_require", in: "module m\n\t\tgo 1.14\n\t\trequire x.y/a v1.2.3\n\t\t", out: "module m\n\t\trequire x.y/a v1.2.3\n\t\t" }, struct { desc: string, in: string, out: string } { desc: "require_before_module", in: "require x.y/a v1.2.3\n\t\tmodule example.com/inverted\n\t\tgo 1.14\n\t\t", out: "require x.y/a v1.2.3\n\t\tmodule example.com/inverted\n\t\t" }, struct { desc: string, in: string, out: string } { desc: "require_only", in: "require x.y/a v1.2.3\n\t\tgo 1.14\n\t\t", out: "require x.y/a v1.2.3\n\t\t" } }

let add_toolchain_tests = ([struct { desc: string, in: string, version: string, out: string }]) { struct { desc: string, in: string, version: string, out: string } { desc: "empty", in: "", version: "go1.17", out: "toolchain go1.17\n\t\t" }, struct { desc: string, in: string, version: string, out: string } { desc: "aftergo", in: "// this is a comment\n\t\trequire x v1.0.0\n\n\t\tgo 1.17\n\n\t\trequire y v1.0.0\n\t\t", version: "go1.17", out: "// this is a comment\n\t\trequire x v1.0.0\n\n\t\tgo 1.17\n\n\t\ttoolchain go1.17\n\n\t\trequire y v1.0.0\n\t\t" }, struct { desc: string, in: string, version: string, out: string } { desc: "already_have_toolchain", in: "go 1.17\n\n\t\ttoolchain go1.18\n\t\t", version: "go1.19", out: "go 1.17\n\n\t\ttoolchain go1.19\n\t\t" } }

let drop_toolchain_tests = ([struct { desc: string, in: string, out: string }]) { struct { desc: string, in: string, out: string } { desc: "empty", in: "toolchain go1.17\n\t\t", out: "" }, struct { desc: string, in: string, out: string } { desc: "aftergo", in: "// this is a comment\n\t\trequire x v1.0.0\n\n\t\tgo 1.17\n\n\t\ttoolchain go1.17\n\n\t\trequire y v1.0.0\n\t\t", out: "// this is a comment\n\t\trequire x v1.0.0\n\n\t\tgo 1.17\n\n\t\trequire y v1.0.0\n\t\t" }, struct { desc: string, in: string, out: string } { desc: "already_have_toolchain", in: "go 1.17\n\n\t\ttoolchain go1.18\n\t\t", out: "go 1.17\n\t\t" } }

let add_exclude_tests = ([struct { desc: string, in: string, path: string, version: string, out: string }]) { struct { desc: string, in: string, path: string, version: string, out: string } { desc: "compatible", in: "module m\n\t\t", path: "example.com", version: "v1.2.3", out: "module m\n\t\texclude example.com v1.2.3\n\t\t" }, struct { desc: string, in: string, path: string, version: string, out: string } { desc: "gopkg.in v0", in: "module m\n\t\t", path: "gopkg.in/foo.v0", version: "v0.2.3", out: "module m\n\t\texclude gopkg.in/foo.v0 v0.2.3\n\t\t" }, struct { desc: string, in: string, path: string, version: string, out: string } { desc: "gopkg.in v1", in: "module m\n\t\t", path: "gopkg.in/foo.v1", version: "v1.2.3", out: "module m\n\t\texclude gopkg.in/foo.v1 v1.2.3\n\t\t" } }

let add_retract_tests = ([struct { desc: string, in: string, low: string, high: string, rationale: string, out: string }]) { struct { desc: string, in: string, low: string, high: string, rationale: string, out: string } { desc: "new_singleton", in: "module m\n\t\t", low: "v1.2.3", high: "v1.2.3", rationale: "", out: "module m\n\t\tretract v1.2.3\n\t\t" }, struct { desc: string, in: string, low: string, high: string, rationale: string, out: string } { desc: "new_interval", in: "module m\n\t\t", low: "v1.0.0", high: "v1.1.0", rationale: "", out: "module m\n\t\tretract [v1.0.0, v1.1.0]" }, struct { desc: string, in: string, low: string, high: string, rationale: string, out: string } { desc: "duplicate_with_rationale", in: "module m\n\t\tretract v1.2.3\n\t\t", low: "v1.2.3", high: "v1.2.3", rationale: "bad", out: "module m\n\t\tretract (\n\t\t\tv1.2.3\n\t\t\t// bad\n\t\t\tv1.2.3\n\t\t)\n\t\t" }, struct { desc: string, in: string, low: string, high: string, rationale: string, out: string } { desc: "duplicate_multiline_rationale", in: "module m\n\t\tretract [v1.2.3, v1.2.3]\n\t\t", low: "v1.2.3", high: "v1.2.3", rationale: "multi\nline", out: "module m\n\t\tretract\t(\n\t\t\t[v1.2.3, v1.2.3]\n\t\t\t// multi\n\t\t\t// line\n\t\t\tv1.2.3\n\t\t)\n\t\t" }, struct { desc: string, in: string, low: string, high: string, rationale: string, out: string } { desc: "duplicate_interval", in: "module m\n\t\tretract [v1.0.0, v1.1.0]\n\t\t", low: "v1.0.0", high: "v1.1.0", rationale: "", out: "module m\n\t\tretract (\n\t\t\t[v1.0.0, v1.1.0]\n\t\t\t[v1.0.0, v1.1.0]\n\t\t)\n\t\t" }, struct { desc: string, in: string, low: string, high: string, rationale: string, out: string } { desc: "duplicate_singleton", in: "module m\n\t\tretract v1.2.3\n\t\t", low: "v1.2.3", high: "v1.2.3", rationale: "", out: "module m\n\t\tretract\t(\n\t\t\tv1.2.3\n\t\t\tv1.2.3\n\t\t)\n\t\t" } }

let drop_retract_tests = ([struct { desc: string, in: string, low: string, high: string, out: string }]) { struct { desc: string, in: string, low: string, high: string, out: string } { desc: "singleton_no_match", in: "module m\n\t\tretract v1.2.3\n\t\t", low: "v1.0.0", high: "v1.0.0", out: "module m\n\t\tretract v1.2.3\n\t\t" }, struct { desc: string, in: string, low: string, high: string, out: string } { desc: "singleton_match_one", in: "module m\n\t\tretract v1.2.2\n\t\tretract v1.2.3\n\t\tretract v1.2.4\n\t\t", low: "v1.2.3", high: "v1.2.3", out: "module m\n\t\tretract v1.2.2\n\t\tretract v1.2.4\n\t\t" }, struct { desc: string, in: string, low: string, high: string, out: string } { desc: "singleton_match_all", in: "module m\n\t\tretract v1.2.3 // first\n\t\tretract v1.2.3 // second\n\t\t", low: "v1.2.3", high: "v1.2.3", out: "module m\n\t\t" }, struct { desc: string, in: string, low: string, high: string, out: string } { desc: "interval_match", in: "module m\n\t\tretract [v1.2.3, v1.2.3]\n\t\t", low: "v1.2.3", high: "v1.2.3", out: "module m\n\t\t" }, struct { desc: string, in: string, low: string, high: string, out: string } { desc: "interval_superset_no_match", in: "module m\n\t\tretract [v1.0.0, v1.1.0]\n\t\t", low: "v1.0.0", high: "v1.2.0", out: "module m\n\t\tretract [v1.0.0, v1.1.0]\n\t\t" }, struct { desc: string, in: string, low: string, high: string, out: string } { desc: "singleton_match_middle", in: "module m\n\t\tretract v1.2.3\n\t\t", low: "v1.2.3", high: "v1.2.3", out: "module m\n\t\t" }, struct { desc: string, in: string, low: string, high: string, out: string } { desc: "interval_match_middle_block", in: "module m\n\t\tretract (\n\t\t\tv1.0.0\n\t\t\t[v1.1.0, v1.2.0]\n\t\t\tv1.3.0\n\t\t)\n\t\t", low: "v1.1.0", high: "v1.2.0", out: "module m\n\t\tretract (\n\t\t\tv1.0.0\n\t\t\tv1.3.0\n\t\t)\n\t\t" }, struct { desc: string, in: string, low: string, high: string, out: string } { desc: "interval_match_all", in: "module m\n\t\tretract [v1.0.0, v1.1.0]\n\t\tretract [v1.0.0, v1.1.0]\n\t\t", low: "v1.0.0", high: "v1.1.0", out: "module m\n\t\t" } }

let retract_rationale_tests = ([struct { desc: string, in: string, want: string }]) { struct { desc: string, in: string, want: string } { desc: "no_comment", in: "module m\n\t\tretract v1.0.0", want: "" }, struct { desc: string, in: string, want: string } { desc: "prefix_one", in: "module m\n\t\t//   prefix\n\t\tretract v1.0.0\n\t\t", want: "prefix" }, struct { desc: string, in: string, want: string } { desc: "prefix_multiline", in: "module m\n\t\t//  one\n\t\t//\n\t\t//     two\n\t\t//\n\t\t// three\n\t\tretract v1.0.0", want: "one\n\ntwo\n\nthree" }, struct { desc: string, in: string, want: string } { desc: "suffix", in: "module m\n\t\tretract v1.0.0 // suffix\n\t\t", want: "suffix" }, struct { desc: string, in: string, want: string } { desc: "prefix_suffix_after", in: "module m\n\t\t// prefix\n\t\tretract v1.0.0 // suffix\n\t\t", want: "prefix\nsuffix" }, struct { desc: string, in: string, want: string } { desc: "block_only", in: "// block\n\t\tretract (\n\t\t\tv1.0.0\n\t\t)\n\t\t", want: "block" }, struct { desc: string, in: string, want: string } { desc: "block_and_line", in: "// block\n\t\tretract (\n\t\t\t// line\n\t\t\tv1.0.0\n\t\t)\n\t\t", want: "line" } }

let module_deprecated_tests = ([struct { desc: string, in: string, want: string }]) { struct { desc: string, in: string, want: string } { desc: "no_comment", in: "module m", want: "" }, struct { desc: string, in: string, want: string } { desc: "other_comment", in: "// yo\n\t\tmodule m", want: "" }, struct { desc: string, in: string, want: string } { desc: "deprecated_no_colon", in: "//Deprecated\n\t\tmodule m", want: "" }, struct { desc: string, in: string, want: string } { desc: "deprecated_no_space", in: "//Deprecated:blah\n\t\tmodule m", want: "blah" }, struct { desc: string, in: string, want: string } { desc: "deprecated_simple", in: "// Deprecated: blah\n\t\tmodule m", want: "blah" }, struct { desc: string, in: string, want: string } { desc: "deprecated_lowercase", in: "// deprecated: blah\n\t\tmodule m", want: "" }, struct { desc: string, in: string, want: string } { desc: "deprecated_multiline", in: "// Deprecated: one\n\t\t// two\n\t\tmodule m", want: "one\ntwo" }, struct { desc: string, in: string, want: string } { desc: "deprecated_mixed", in: "// some other comment\n\t\t// Deprecated: blah\n\t\tmodule m", want: "" }, struct { desc: string, in: string, want: string } { desc: "deprecated_middle", in: "// module m is Deprecated: blah\n\t\tmodule m", want: "" }, struct { desc: string, in: string, want: string } { desc: "deprecated_multiple", in: "// Deprecated: a\n\t\t// Deprecated: b\n\t\tmodule m", want: "a\nDeprecated: b" }, struct { desc: string, in: string, want: string } { desc: "deprecated_paragraph", in: "// Deprecated: a\n\t\t// b\n\t\t//\n\t\t// c\n\t\tmodule m", want: "a\nb" }, struct { desc: string, in: string, want: string } { desc: "deprecated_paragraph_space", in: "// Deprecated: the next line has a space\n\t\t//\n\t\t// c\n\t\tmodule m", want: "the next line has a space" }, struct { desc: string, in: string, want: string } { desc: "deprecated_suffix", in: "module m // Deprecated: blah", want: "blah" }, struct { desc: string, in: string, want: string } { desc: "deprecated_mixed_suffix", in: "// some other comment\n\t\tmodule m // Deprecated: blah", want: "" }, struct { desc: string, in: string, want: string } { desc: "deprecated_mixed_suffix_paragraph", in: "// some other comment\n\t\t//\n\t\tmodule m // Deprecated: blah", want: "blah" }, struct { desc: string, in: string, want: string } { desc: "deprecated_block", in: "// Deprecated: blah\n\t\tmodule (\n\t\t\tm\n\t\t)", want: "blah" } }

let sort_blocks_tests = ([struct { desc: string, in: string, out: string, strict: boolean }]) { struct { desc: string, in: string, out: string, strict: boolean } { desc: "exclude_duplicates_removed", in: "module m\n\t\texclude x.y/z v1.0.0 // a\n\t\texclude x.y/z v1.0.0 // b\n\t\texclude (\n\t\t\tx.y/w v1.1.0\n\t\t\tx.y/z v1.0.0 // c\n\t\t)\n\t\t", out: "module m\n\t\texclude x.y/z v1.0.0 // a\n\t\texclude (\n\t\t\tx.y/w v1.1.0\n\t\t)", strict: true }, struct { desc: string, in: string, out: string, strict: boolean } { desc: "replace_duplicates_removed", in: "module m\n\t\treplace x.y/z v1.0.0 => ./a\n\t\treplace x.y/z v1.1.0 => ./b\n\t\treplace (\n\t\t\tx.y/z v1.0.0 => ./c\n\t\t)\n\t\t", out: "module m\n\t\treplace x.y/z v1.1.0 => ./b\n\t\treplace (\n\t\t\tx.y/z v1.0.0 => ./c\n\t\t)\n\t\t", strict: true }, struct { desc: string, in: string, out: string, strict: boolean } { desc: "retract_duplicates_not_removed", in: "module m\n\t\t// block\n\t\tretract (\n\t\t\tv1.0.0 // one\n\t\t\tv1.0.0 // two\n\t\t)", out: "module m\n\t\t// block\n\t\tretract (\n\t\t\tv1.0.0 // one\n\t\t\tv1.0.0 // two\n\t\t)", strict: true }, struct { desc: string, in: string, out: string, strict: boolean } { desc: "sort_lexicographically", in: "module m\n\t\tsort (\n\t\t\taa\n\t\t\tcc\n\t\t\tbb\n\t\t\tzz\n\t\t\tv1.2.0\n\t\t\tv1.11.0\n\t\t)", out: "module m\n\t\tsort (\n\t\t\taa\n\t\t\tbb\n\t\t\tcc\n\t\t\tv1.11.0\n\t\t\tv1.2.0\n\t\t\tzz\n\t\t)\n\t\t", strict: false }, struct { desc: string, in: string, out: string, strict: boolean } { desc: "sort_retract", in: "module m\n\t\tretract (\n\t\t\t[v1.2.0, v1.3.0]\n\t\t\t[v1.1.0, v1.3.0]\n\t\t\t[v1.1.0, v1.2.0]\n\t\t\tv1.0.0\n\t\t\tv1.1.0\n\t\t\tv1.2.0\n\t\t\tv1.3.0\n\t\t\tv1.4.0\n\t\t)\n\t\t", out: "module m\n\t\tretract (\n\t\t\tv1.4.0\n\t\t\tv1.3.0\n\t\t\t[v1.2.0, v1.3.0]\n\t\t\tv1.2.0\n\t\t\t[v1.1.0, v1.3.0]\n\t\t\t[v1.1.0, v1.2.0]\n\t\t\tv1.1.0\n\t\t\tv1.0.0\n\t\t)\n\t\t", strict: false }, struct { desc: string, in: string, out: string, strict: boolean } { desc: "sort_exclude_go121_semver", in: "module m\n\t\tgo 1.21\n\t\texclude (\n\t\t\tb.example/m v0.9.0\n\t\t\ta.example/m v1.0.0\n\t\t\tb.example/m v0.10.0\n\t\t\tc.example/m v1.1.0\n\t\t\tb.example/m v0.11.0\n\t\t)", out: "module m\n\t\tgo 1.21\n\t\texclude (\n\t\t\ta.example/m v1.0.0\n\t\t\tb.example/m v0.9.0\n\t\t\tb.example/m v0.10.0\n\t\t\tb.example/m v0.11.0\n\t\t\tc.example/m v1.1.0\n\t\t)\n\t\t", strict: true }, struct { desc: string, in: string, out: string, strict: boolean } { desc: "sort_exclude_!go121_lexicographically", in: "module m\n\t\texclude (\n\t\t\tb.example/m v0.9.0\n\t\t\ta.example/m v1.0.0\n\t\t\tb.example/m v0.10.0\n\t\t\tc.example/m v1.1.0\n\t\t\tb.example/m v0.11.0\n\t\t)", out: "module m\n\t\texclude (\n\t\t\ta.example/m v1.0.0\n\t\t\tb.example/m v0.10.0\n\t\t\tb.example/m v0.11.0\n\t\t\tb.example/m v0.9.0\n\t\t\tc.example/m v1.1.0\n\t\t)\n\t\t", strict: true } }

let add_retract_validate_version_tests = ([struct { desc: string, path: string, low: string, high: string, want_err: string }]) { struct { desc: string, path: string, low: string, high: string, want_err: string } { desc: "blank_version", path: "example.com/m", low: "", high: "", want_err: "version \"\" invalid: must be of the form v1.2.3" }, struct { desc: string, path: string, low: string, high: string, want_err: string } { desc: "missing prefix", path: "example.com/m", low: "1.0.0", high: "1.0.0", want_err: "version \"1.0.0\" invalid: must be of the form v1.2.3" }, struct { desc: string, path: string, low: string, high: string, want_err: string } { desc: "non-canonical", path: "example.com/m", low: "v1.2", high: "v1.2", want_err: "version \"v1.2\" invalid: must be of the form v1.2.3" }, struct { desc: string, path: string, low: string, high: string, want_err: string } { desc: "invalid range", path: "example.com/m", low: "v1.2.3", high: "v1.3", want_err: "version \"v1.3\" invalid: must be of the form v1.2.3" }, struct { desc: string, path: string, low: string, high: string, want_err: string } { desc: "mismatched major", path: "example.com/m/v2", low: "v1.0.0", high: "v1.0.0", want_err: "version \"v1.0.0\" invalid: should be v2, not v1" }, struct { desc: string, path: string, low: string, high: string, want_err: string } { desc: "missing +incompatible", path: "example.com/m", low: "v2.0.0", high: "v2.0.0", want_err: "version \"v2.0.0\" invalid: should be v2.0.0+incompatible (or module example.com/m/v2)" } }

let add_exclude_validate_version_tests = ([struct { desc: string, path: string, version: string, want_err: string }]) { struct { desc: string, path: string, version: string, want_err: string } { desc: "blank version", path: "example.com/m", version: "", want_err: "version \"\" invalid: must be of the form v1.2.3" }, struct { desc: string, path: string, version: string, want_err: string } { desc: "missing prefix", path: "example.com/m", version: "1.0.0", want_err: "version \"1.0.0\" invalid: must be of the form v1.2.3" }, struct { desc: string, path: string, version: string, want_err: string } { desc: "non-canonical", path: "example.com/m", version: "v1.2", want_err: "version \"v1.2\" invalid: must be of the form v1.2.3" }, struct { desc: string, path: string, version: string, want_err: string } { desc: "mismatched major", path: "example.com/m/v2", version: "v1.2.3", want_err: "version \"v1.2.3\" invalid: should be v2, not v1" }, struct { desc: string, path: string, version: string, want_err: string } { desc: "missing +incompatible", path: "example.com/m", version: "v2.3.4", want_err: "version \"v2.3.4\" invalid: should be v2.3.4+incompatible (or module example.com/m/v2)" } }

let fix_version_tests = ([struct { desc: string, in: string, want: string, want_err: string, fix: VersionFixer }]) { struct { desc: string, in: string, want: string, want_err: string, fix: VersionFixer } { desc: "require", in: "require example.com/m 1.0.0", want: "require example.com/m v1.0.0", fix: fix_v }, struct { desc: string, in: string, want: string, want_err: string, fix: VersionFixer } { desc: "replace", in: "replace example.com/m 1.0.0 => example.com/m 1.1.0", want: "replace example.com/m v1.0.0 => example.com/m v1.1.0", fix: fix_v }, struct { desc: string, in: string, want: string, want_err: string, fix: VersionFixer } { desc: "replace_version_in_path", in: "replace example.com/m@v1.0.0 => example.com/m@v1.1.0", want_err: "replacement module must match format 'path version', not 'path@version'", fix: fix_v }, struct { desc: string, in: string, want: string, want_err: string, fix: VersionFixer } { desc: "replace_version_in_later_path", in: "replace example.com/m => example.com/m@v1.1.0", want_err: "replacement module must match format 'path version', not 'path@version'", fix: fix_v }, struct { desc: string, in: string, want: string, want_err: string, fix: VersionFixer } { desc: "exclude", in: "exclude example.com/m 1.0.0", want: "exclude example.com/m v1.0.0", fix: fix_v }, struct { desc: string, in: string, want: string, want_err: string, fix: VersionFixer } { desc: "retract_single", in: "module example.com/m\n\t\tretract 1.0.0", want: "module example.com/m\n\t\tretract v1.0.0", fix: fix_v }, struct { desc: string, in: string, want: string, want_err: string, fix: VersionFixer } { desc: "retract_interval", in: "module example.com/m\n\t\tretract [1.0.0, 1.1.0]", want: "module example.com/m\n\t\tretract [v1.0.0, v1.1.0]", fix: fix_v }, struct { desc: string, in: string, want: string, want_err: string, fix: VersionFixer } { desc: "retract_nomod", in: "retract 1.0.0", want_err: "in:1: no module directive found, so retract cannot be used", fix: fix_v } }

let modify_empty_files_tests = ([struct { desc: string, operations: (f: &File) -> unit, want: string }]) { struct { desc: string, operations: (f: &File) -> unit, want: string } { desc: "addGoStmt", operations: function(f: &File) {
    f.add_go_stmt("1.20")
}, want: "go 1.20" } }

let add_godebug_tests = ([struct { desc: string, in: string, key: string, value: string, out: string }]) { struct { desc: string, in: string, key: string, value: string, out: string } { desc: "existing", in: "\n\t\tmodule m\n\t\tgodebug key=old\n\t\t", key: "key", value: "new", out: "\n\t\tmodule m\n\t\tgodebug key=new\n\t\t" }, struct { desc: string, in: string, key: string, value: string, out: string } { desc: "existing2", in: "\n\t\tmodule m\n\t\tgodebug (\n\t\t\tkey=first // first\n\t\t\tother=first-a // first-a\n\t\t)\n\t\tgodebug key=second // second\n\t\tgodebug (\n\t\t\tkey=third // third\n\t\t\tother=third-a // third-a\n\t\t)\n\t\t", key: "key", value: "new", out: "\n\t\tmodule m\n\n\t\tgodebug (\n\t\t\tkey=new // first\n\t\t\tother=first-a// first-a\n\t\t)\n\n\t\tgodebug other=third-a // third-a\n\t\t" }, struct { desc: string, in: string, key: string, value: string, out: string } { desc: "new", in: "\n\t\tmodule m\n\t\tgodebug other=foo\n\t\t", key: "key", value: "new", out: "\n\t\tmodule m\n\t\tgodebug (\n\t\t\tother=foo\n\t\t\tkey=new\n\t\t)\n\t\t" }, struct { desc: string, in: string, key: string, value: string, out: string } { desc: "new2", in: "\n\t\tmodule m\n\t\tgodebug first=1\n\t\tgodebug second=2\n\t\t", key: "third", value: "3", out: "\n\t\tmodule m\n\t\tgodebug first=1\n\t\tgodebug (\n\t\t\tsecond=2\n\t\t\tthird=3\n\t\t)\n\t\t" } }

let drop_godebug_tests = ([struct { desc: string, in: string, key: string, out: string }]) { struct { desc: string, in: string, key: string, out: string } { desc: "existing", in: "\n\t\tmodule m\n\t\tgodebug key=old\n\t\t", key: "key", out: "\n\t\tmodule m\n\t\t" }, struct { desc: string, in: string, key: string, out: string } { desc: "existing2", in: "\n\t\tmodule m\n\t\tgodebug (\n\t\t\tkey=first // first\n\t\t\tother=first-a // first-a\n\t\t)\n\t\tgodebug key=second // second\n\t\tgodebug (\n\t\t\tkey=third // third\n\t\t\tother=third-a // third-a\n\t\t)\n\t\t", key: "key", out: "\n\t\tmodule m\n\n\t\tgodebug other=first-a// first-a\n\n\t\tgodebug other=third-a // third-a\n\t\t" }, struct { desc: string, in: string, key: string, out: string } { desc: "new", in: "\n\t\tmodule m\n\t\tgodebug other=foo\n\t\t", key: "key", out: "\n\t\tmodule m\n\t\tgodebug other=foo\n\t\t" } }

let add_tool_tests = ([struct { desc: string, in: string, path: string, want: string }]) { struct { desc: string, in: string, path: string, want: string } { desc: "add_first", in: "module example.com/m", path: "example.com/tool/v1", want: "module example.com/m\n\t\ttool example.com/tool/v1" }, struct { desc: string, in: string, path: string, want: string } { desc: "sorted_correctly", in: "module example.com/m\n\t\ttool example.com/tool2\n\t\t", path: "example.com/tool1", want: "module example.com/m\n\t\ttool (\n\t\t\texample.com/tool1\n\t\t\texample.com/tool2\n\t\t)" }, struct { desc: string, in: string, path: string, want: string } { desc: "duplicates_ignored", in: "module example.com/m\n\t\ttool example.com/tool1\n\t\t", path: "example.com/tool1", want: "module example.com/m\n\t\ttool example.com/tool1" } }

let drop_tool_tests = ([struct { desc: string, in: string, path: string, want: string }]) { struct { desc: string, in: string, path: string, want: string } { desc: "only", in: "module example.com/m\n\t\ttool example.com/tool1", path: "example.com/tool1", want: "module example.com/m" }, struct { desc: string, in: string, path: string, want: string } { desc: "parenthesized", in: "module example.com/m\n\t\ttool (\n\t\t\texample.com/tool1\n\t\t\texample.com/tool2\n\t\t)", path: "example.com/tool1", want: "module example.com/m\n\t\ttool example.com/tool2" }, struct { desc: string, in: string, path: string, want: string } { desc: "missing", in: "module example.com/m\n\t\ttool (\n\t\texample.com/tool2\n\t\t)", path: "example.com/tool1", want: "module example.com/m\n\t\ttool example.com/tool2" } }

let add_ignore_tests = ([struct { desc: string, in: string, path: string, want: string }]) { struct { desc: string, in: string, path: string, want: string } { desc: "add_first", in: "module example.com/m", path: "foo/bar", want: "module example.com/m\n\t\tignore foo/bar" }, struct { desc: string, in: string, path: string, want: string } { desc: "sorted_correctly", in: "module example.com/m\n\t\tignore foo/bar\n\t\t", path: "./foo/bar/path", want: "module example.com/m\n\t\tignore (\n\t\t\t./foo/bar/path\n\t\t\tfoo/bar\n\t\t)" }, struct { desc: string, in: string, path: string, want: string } { desc: "duplicates_ignored", in: "module example.com/m\n\t\tignore foo/bar\n\t\t", path: "foo/bar", want: "module example.com/m\n\t\tignore foo/bar" } }

let drop_ignore_tests = ([struct { desc: string, in: string, path: string, want: string }]) { struct { desc: string, in: string, path: string, want: string } { desc: "only", in: "module example.com/m\n\t\tignore foo/bar", path: "foo/bar", want: "module example.com/m" }, struct { desc: string, in: string, path: string, want: string } { desc: "parenthesized", in: "module example.com/m\n\t\tignore (\n\t\t\t./foo/bar\n\t\t\tfoo/bar\n\t\t)", path: "foo/bar", want: "module example.com/m\n\t\tignore ./foo/bar" }, struct { desc: string, in: string, path: string, want: string } { desc: "missing", in: "module example.com/m\n\t\tignore (\n\t\tfoo/bar\n\t\t)", path: "./foo/bar", want: "module example.com/m\n\t\tignore foo/bar" } }

function fix_v(path: string, version: string) -> (string, Error) {
    if path != "example.com/m" {
        return ("", fmt::errorf("module path must be example.com/m"))
    }
    return ("v" + version, nil)
}

export function test_add_require(t: &testing::T) {
    for tt in add_require_tests {
        t.run(tt.desc, function(t_1: &testing::T) {
            test_edit(t_1, tt.in, tt.out, true, function(f: &File) -> Error {
                let err = f.add_require(tt.path, tt.vers)
                f.cleanup()
                return err
            })
        })
    }
}

export function test_add_godebug(t: &testing::T) {
    for tt in add_godebug_tests {
        t.run(tt.desc, function(t_1: &testing::T) {
            test_edit(t_1, tt.in, tt.out, true, function(f: &File) -> Error {
                let err = f.add_godebug(tt.key, tt.value)
                f.cleanup()
                return err
            })
        })
    }
}

export function test_set_require(t: &testing::T) {
    for tt in set_require_tests {
        t.run(tt.desc, function(t_1: &testing::T) {
            let mutable mods: [&Require] = nil
            for mod in tt.mods {
                mods = mods.appending(&Require { mod: module_val::Version { path: mod.path, version: mod.vers }, indirect: mod.indirect })
            }
            let f_1 = test_edit(t_1, tt.in, tt.out, true, function(f: &File) -> Error {
                f.set_require(mods)
                f.cleanup()
                return nil
            })
            if f_1.require.length() != mods.length() {
                t_1.errorf("after Cleanup, len(Require) = %v; want %v", f_1.require.length(), mods.length())
            }
        })
    }
}

export function test_set_require_separate_indirect(t: &testing::T) {
    for tt in set_require_separate_indirect_tests {
        t.run(tt.desc, function(t_1: &testing::T) {
            let mutable mods: [&Require] = nil
            for mod in tt.mods {
                mods = mods.appending(&Require { mod: module_val::Version { path: mod.path, version: mod.vers }, indirect: mod.indirect })
            }
            let f_1 = test_edit(t_1, tt.in, tt.out, true, function(f: &File) -> Error {
                f.set_require_separate_indirect(mods)
                f.cleanup()
                return nil
            })
            if f_1.require.length() != mods.length() {
                t_1.errorf("after Cleanup, len(Require) = %v; want %v", f_1.require.length(), mods.length())
            }
        })
    }
}

export function test_set_require_at_most_two(t: &testing::T) {
    for tt in set_require_simplify_tests {
        t.run(tt.desc, function(t_1: &testing::T) {
            let mutable mods: [&Require] = nil
            for mod in tt.mods {
                mods = mods.appending(&Require { mod: module_val::Version { path: mod.path, version: mod.vers }, indirect: mod.indirect })
            }
            let f_1 = test_edit(t_1, tt.in, tt.out, true, function(f: &File) -> Error {
                f.set_require_at_most_two(mods)
                f.cleanup()
                return nil
            })
            if f_1.require.length() != mods.length() {
                t_1.errorf("after Cleanup, len(Require) = %v; want %v", f_1.require.length(), mods.length())
            }
        })
    }
}

export function test_add_go(t: &testing::T) {
    for tt in add_go_tests {
        t.run(tt.desc, function(t_1: &testing::T) {
            test_edit(t_1, tt.in, tt.out, true, function(f: &File) -> Error {
                return f.add_go_stmt(tt.version)
            })
        })
    }
}

export function test_drop_go(t: &testing::T) {
    for tt in drop_go_tests {
        t.run(tt.desc, function(t_1: &testing::T) {
            test_edit(t_1, tt.in, tt.out, true, function(f: &File) -> Error {
                f.drop_go_stmt()
                return nil
            })
        })
    }
}

export function test_add_toolchain(t: &testing::T) {
    for tt in add_toolchain_tests {
        t.run(tt.desc, function(t_1: &testing::T) {
            test_edit(t_1, tt.in, tt.out, true, function(f: &File) -> Error {
                return f.add_toolchain_stmt(tt.version)
            })
        })
    }
}

export function test_drop_toolchain(t: &testing::T) {
    for tt in drop_toolchain_tests {
        t.run(tt.desc, function(t_1: &testing::T) {
            test_edit(t_1, tt.in, tt.out, true, function(f: &File) -> Error {
                f.drop_toolchain_stmt()
                return nil
            })
        })
    }
}

export function test_drop_godebug(t: &testing::T) {
    for tt in drop_godebug_tests {
        t.run(tt.desc, function(t_1: &testing::T) {
            test_edit(t_1, tt.in, tt.out, true, function(f: &File) -> Error {
                f.drop_godebug(tt.key)
                f.cleanup()
                return nil
            })
        })
    }
}

export function test_add_exclude(t: &testing::T) {
    for tt in add_exclude_tests {
        t.run(tt.desc, function(t_1: &testing::T) {
            test_edit(t_1, tt.in, tt.out, true, function(f: &File) -> Error {
                return f.add_exclude(tt.path, tt.version)
            })
        })
    }
}

export function test_add_retract(t: &testing::T) {
    for tt in add_retract_tests {
        t.run(tt.desc, function(t_1: &testing::T) {
            test_edit(t_1, tt.in, tt.out, true, function(f: &File) -> Error {
                return f.add_retract(VersionInterval { low: tt.low, high: tt.high }, tt.rationale)
            })
        })
    }
}

export function test_drop_retract(t: &testing::T) {
    for tt in drop_retract_tests {
        t.run(tt.desc, function(t_1: &testing::T) {
            test_edit(t_1, tt.in, tt.out, true, function(f: &File) -> Error {
                {
                    let err = f.drop_retract(VersionInterval { low: tt.low, high: tt.high })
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

export function test_retract_rationale(t: &testing::T) {
    for tt in retract_rationale_tests {
        t.run(tt.desc, function(t_1: &testing::T) {
            let (f, err) = parse("in", (tt.in as [byte]), nil)
            if err != nil {
                t_1.fatal(err)
            }
            if f.retract.length() != 1 {
                t_1.fatalf("got %d retract directives; want 1", f.retract.length())
            }
            {
                let got = f.retract[0].rationale
                if got != tt.want {
                    t_1.errorf("got %q; want %q", got, tt.want)
                }
            }
        })
    }
}

export function test_module_deprecated(t: &testing::T) {
    for tt in module_deprecated_tests {
        t.run(tt.desc, function(t_1: &testing::T) {
            let (f, err) = parse("in", (tt.in as [byte]), nil)
            if err != nil {
                t_1.fatal(err)
            }
            if f.module.deprecated != tt.want {
                t_1.errorf("got %q; want %q", f.module.deprecated, tt.want)
            }
        })
    }
}

export function test_sort_blocks(t: &testing::T) {
    for tt in sort_blocks_tests {
        t.run(tt.desc, function(t_1: &testing::T) {
            test_edit(t_1, tt.in, tt.out, tt.strict, function(f: &File) -> Error {
                f.sort_blocks()
                return nil
            })
        })
    }
}

function test_edit(t: &testing::T, in: string, want: string, strict: boolean, transform: (f: &File) -> Error) -> &File {
    t.helper()
    let mutable parse_2 = parse
    if not strict {
        parse_2 = parse_lax
    }
    let (f, mutable err) = parse_2("in", (in as [byte]), nil)
    if err != nil {
        t.fatal(err)
    }
    let (g, _tmp) = parse_2("out", (want as [byte]), nil)
    err = _tmp
    if err != nil {
        t.fatal(err)
    }
    let (golden, _tmp_1) = g.format()
    err = _tmp_1
    if err != nil {
        t.fatal(err)
    }
    {
        let mutable err_1 = transform(f)
        if err_1 != nil {
            t.fatal(err_1)
        }
    }
    let (out, _tmp_2) = f.format()
    err = _tmp_2
    if err != nil {
        t.fatal(err)
    }
    if not bytes::equal(out, golden) {
        t.errorf("have:\n%s\nwant:\n%s", out, golden)
    }
    return f
}

export function test_add_retract_validate_version(t: &testing::T) {
    for tt in add_retract_validate_version_tests {
        t.run(tt.desc, function(t_1: &testing::T) {
            let f = &File {}
            if tt.path != "" {
                {
                    let err = f.add_module_stmt(tt.path)
                    if err != nil {
                        t_1.fatal(err)
                    }
                }
                t_1.logf("module %s", auto_quote(tt.path))
            }
            let interval = VersionInterval { low: tt.low, high: tt.high }
            {
                let err_1 = f.add_retract(interval, "")
                if (err_1 == nil) or (err_1.error() != tt.want_err) {
                    let mutable err_str = "<nil>"
                    if err_1 != nil {
                        err_str = fmt::sprintf("%#q", err_1)
                    }
                    t_1.fatalf("f.AddRetract(%+v, ``) = %s\nwant %#q", interval, err_str, tt.want_err)
                }
            }
        })
    }
}

export function test_add_exclude_validate_version(t: &testing::T) {
    for tt in add_exclude_validate_version_tests {
        t.run(tt.desc, function(t_1: &testing::T) {
            let (f, mutable err) = parse("in", ("module m" as [byte]), nil)
            if err != nil {
                t_1.fatal(err)
            }
            {
                err = f.add_exclude(tt.path, tt.version)
                if (err == nil) or (err.error() != tt.want_err) {
                    let mutable err_str = "<nil>"
                    if err != nil {
                        err_str = fmt::sprintf("%#q", err)
                    }
                    t_1.fatalf("f.AddExclude(%q, %q) = %s\nwant %#q", tt.path, tt.version, err_str, tt.want_err)
                }
            }
        })
    }
}

export function test_fix_version(t: &testing::T) {
    for tt in fix_version_tests {
        t.run(tt.desc, function(t_1: &testing::T) {
            let (in_file, mutable err) = parse("in", (tt.in as [byte]), tt.fix)
            if err != nil {
                if tt.want_err == "" {
                    t_1.fatalf("unexpected error: %v", err)
                }
                {
                    let err_msg = err.error()
                    if not strings::contains(err_msg, tt.want_err) {
                        t_1.fatalf("got error %q; want error containing %q", err_msg, tt.want_err)
                    }
                }
                return
            }
            let (got, _tmp) = in_file.format()
            err = _tmp
            if err != nil {
                t_1.fatal(err)
            }
            let (out_file, _tmp_1) = parse("out", (tt.want as [byte]), nil)
            err = _tmp_1
            if err != nil {
                t_1.fatal(err)
            }
            let (want, _tmp_2) = out_file.format()
            err = _tmp_2
            if err != nil {
                t_1.fatal(err)
            }
            if not bytes::equal(got, want) {
                t_1.fatalf("got:\n%s\nwant:\n%s", got, want)
            }
        })
    }
}

export function test_add_on_empty_file(t: &testing::T) {
    for tt in modify_empty_files_tests {
        t.run(tt.desc, function(t_1: &testing::T) {
            let f = &File {}
            tt.operations(f)
            let (expect, mutable err) = parse("out", (tt.want as [byte]), nil)
            if err != nil {
                t_1.fatal(err)
            }
            let (golden, _tmp) = expect.format()
            err = _tmp
            if err != nil {
                t_1.fatal(err)
            }
            let (got, _tmp_1) = f.format()
            err = _tmp_1
            if err != nil {
                t_1.fatal(err)
            }
            if not bytes::equal(got, golden) {
                t_1.fatalf("got:\n%s\nwant:\n%s", got, golden)
            }
        })
    }
}

export function test_add_tool(t: &testing::T) {
    for tt in add_tool_tests {
        t.run(tt.desc, function(t_1: &testing::T) {
            let (in_file, mutable err) = parse("in", (tt.in as [byte]), nil)
            if err != nil {
                t_1.fatal(err)
            }
            {
                let mutable err_1 = in_file.add_tool(tt.path)
                if err_1 != nil {
                    t_1.fatal(err_1)
                }
            }
            in_file.cleanup()
            let (got, _tmp) = in_file.format()
            err = _tmp
            if err != nil {
                t_1.fatal(err)
            }
            let (out_file, _tmp_1) = parse("out", (tt.want as [byte]), nil)
            err = _tmp_1
            if err != nil {
                t_1.fatal(err)
            }
            let (want, _tmp_2) = out_file.format()
            err = _tmp_2
            if err != nil {
                t_1.fatal(err)
            }
            if not bytes::equal(got, want) {
                t_1.fatalf("got:\n%s\nwant:\n%s", got, want)
            }
        })
    }
}

export function test_drop_tool(t: &testing::T) {
    for tt in drop_tool_tests {
        t.run(tt.desc, function(t_1: &testing::T) {
            let (in_file, mutable err) = parse("in", (tt.in as [byte]), nil)
            if err != nil {
                t_1.fatal(err)
            }
            {
                let mutable err_1 = in_file.drop_tool(tt.path)
                if err_1 != nil {
                    t_1.fatal(err_1)
                }
            }
            in_file.cleanup()
            let (got, _tmp) = in_file.format()
            err = _tmp
            if err != nil {
                t_1.fatal(err)
            }
            let (out_file, _tmp_1) = parse("out", (tt.want as [byte]), nil)
            err = _tmp_1
            if err != nil {
                t_1.fatal(err)
            }
            let (want, _tmp_2) = out_file.format()
            err = _tmp_2
            if err != nil {
                t_1.fatal(err)
            }
            if not bytes::equal(got, want) {
                t_1.fatalf("got:\n%s\nwant:\n%s", got, want)
            }
        })
    }
}

export function test_add_ignore(t: &testing::T) {
    for tt in add_ignore_tests {
        t.run(tt.desc, function(t_1: &testing::T) {
            let (in_file, mutable err) = parse("in", (tt.in as [byte]), nil)
            if err != nil {
                t_1.fatal(err)
            }
            {
                let mutable err_1 = in_file.add_ignore(tt.path)
                if err_1 != nil {
                    t_1.fatal(err_1)
                }
            }
            in_file.cleanup()
            let (got, _tmp) = in_file.format()
            err = _tmp
            if err != nil {
                t_1.fatal(err)
            }
            let (out_file, _tmp_1) = parse("out", (tt.want as [byte]), nil)
            err = _tmp_1
            if err != nil {
                t_1.fatal(err)
            }
            let (want, _tmp_2) = out_file.format()
            err = _tmp_2
            if err != nil {
                t_1.fatal(err)
            }
            if not bytes::equal(got, want) {
                t_1.fatalf("got:\n%s\nwant:\n%s", got, want)
            }
        })
    }
}

export function test_drop_ignore(t: &testing::T) {
    for tt in drop_ignore_tests {
        t.run(tt.desc, function(t_1: &testing::T) {
            let (in_file, mutable err) = parse("in", (tt.in as [byte]), nil)
            if err != nil {
                t_1.fatal(err)
            }
            {
                let mutable err_1 = in_file.drop_ignore(tt.path)
                if err_1 != nil {
                    t_1.fatal(err_1)
                }
            }
            in_file.cleanup()
            let (got, _tmp) = in_file.format()
            err = _tmp
            if err != nil {
                t_1.fatal(err)
            }
            let (out_file, _tmp_1) = parse("out", (tt.want as [byte]), nil)
            err = _tmp_1
            if err != nil {
                t_1.fatal(err)
            }
            let (want, _tmp_2) = out_file.format()
            err = _tmp_2
            if err != nil {
                t_1.fatal(err)
            }
            if not bytes::equal(got, want) {
                t_1.fatalf("got:\n%s\nwant:\n%s", got, want)
            }
        })
    }
}
