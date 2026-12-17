// Copyright 2019 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module tlog

import encoding.json
import os
import testing

export function test_certificate_transparency(t: &testing::T) {
    let root: CtTree = CtTree {}
    read_json(t, "testdata/argon2020/sth.json", &root)
    let leaf: CtEntries = CtEntries {}
    read_json(t, "testdata/argon2020/entries.json", &leaf)
    let hash = record_hash(leaf.entries[0].data)
    let rp: CtRecordProof = CtRecordProof {}
    read_json(t, "testdata/argon2020/proof.json", &rp)
    let mutable err = check_record(rp.proof, root.size, root.hash, 10000, hash)
    if err != nil {
        t.fatal(err)
    }
    let tp: CtTreeProof = CtTreeProof {}
    read_json(t, "testdata/argon2020/consistency.json", &tp)
    let (oh, _) = parse_hash("AuIZ5V6sDUj1vn3Y1K85oOaQ7y+FJJKtyRTl1edIKBQ=")
    err = check_tree(tp.proof, root.size, root.hash, 3654490, oh)
    if err != nil {
        t.fatal(err)
    }
}

struct CtTree {
    export size: int64 `json:"tree_size"`,
    export hash: Hash `json:"sha256_root_hash"`,
}

struct CtEntries {
    export entries: [&CtEntry] `json:"Entries"`,
}

struct CtEntry {
    export data: [byte] `json:"leaf_input"`,
}

struct CtRecordProof {
    export index: int64 `json:"leaf_index"`,
    export proof: RecordProof `json:"audit_path"`,
}

struct CtTreeProof {
    export proof: TreeProof `json:"consistency"`,
}

function read_json(t: &testing::T, name: string, targ: any) {
    let (data, err) = os::read_file(name)
    if err != nil {
        t.fatal(err)
    }
    {
        let err_1 = json::unmarshal(data, targ)
        if err_1 != nil {
            t.fatalf("%s: %v", name, err_1)
        }
    }
}
