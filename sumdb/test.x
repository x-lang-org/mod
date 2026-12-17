// Copyright 2019 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module sumdb

import context
import fmt
import sync
import "golang.org/x/mod/module" as module_val
import "golang.org/x/mod/sumdb/note"
import "golang.org/x/mod/sumdb/tlog"

// NewTestServer constructs a new [TestServer]
// that will sign its tree with the given signer key
// (see [golang.org/x/mod/sumdb/note])
// and fetch new records as needed by calling gosum.
export function new_test_server(signer: string, gosum: (path: string, vers: string) -> ([byte], Error)) -> &TestServer {
    return &TestServer { signer: signer, gosum: gosum }
}

// A TestServer is an in-memory implementation of [ServerOps] for testing.
export struct TestServer {
    signer: string,
    gosum: (path: string, vers: string) -> ([byte], Error),
    mu: sync::Mutex,
    hashes: TestHashes,
    records: [[byte]],
    lookup_field: {string: int64},
}

// testHashes implements tlog.HashReader, reading from a slice.
type TestHashes = [tlog::Hash]

export function (h: TestHashes).read_hashes(indexes: [int64]) -> ([tlog::Hash], Error) {
    let mutable list: [tlog::Hash] = nil
    for id in indexes {
        list = list.appending(h[id])
    }
    return (list, nil)
}

export function (s: &TestServer).signed(ctx: context::Context) -> ([byte], Error) {
    s.mu.lock()
    defer s.mu.unlock()
    let size = (s.records.length() as int64)
    let (h, mutable err) = tlog::tree_hash(size, s.hashes)
    if err != nil {
        return (nil, err)
    }
    let text = tlog::format_tree(tlog::Tree { n: size, hash: h })
    let (signer, _tmp) = note::new_signer(s.signer)
    err = _tmp
    if err != nil {
        return (nil, err)
    }
    return note::sign(&note::Note { text: (text as string) }, signer)
}

export function (s: &TestServer).read_records(ctx: context::Context, id: int64, n: int64) -> ([[byte]], Error) {
    s.mu.lock()
    defer s.mu.unlock()
    let mutable list: [[byte]] = nil
    for i in 0..<n {
        if (id + i) >= (s.records.length() as int64) {
            return (nil, fmt::errorf("missing records"))
        }
        list = list.appending(s.records[id + i])
    }
    return (list, nil)
}

export function (mutable s: &TestServer).lookup(ctx: context::Context, m: module_val::Version) -> (int64, Error) {
    let key = m.string()
    s.mu.lock()
    let (mutable id, mutable ok) = s.lookup_field[key]
    s.mu.unlock()
    if ok {
        return (id, nil)
    }
    let (data, mutable err) = s.gosum(m.path, m.version)
    if err != nil {
        return (0, err)
    }
    s.mu.lock()
    defer s.mu.unlock()
    (id, ok) = s.lookup_field[key]
    if ok {
        return (id, nil)
    }
    id = (s.records.length() as int64)
    s.records = s.records.appending(data)
    if s.lookup_field == nil {
        s.lookup_field = ({string: int64})::new()
    }
    s.lookup_field[key] = id
    let (hashes, _tmp) = tlog::stored_hashes_for_record_hash(id, tlog::record_hash(data), s.hashes)
    err = _tmp
    if err != nil {
        panic(err)
    }
    s.hashes = s.hashes.extend(hashes)
    return (id, nil)
}

export function (s: &TestServer).read_tile_data(ctx: context::Context, t: tlog::Tile) -> ([byte], Error) {
    s.mu.lock()
    defer s.mu.unlock()
    return tlog::read_tile_data(t, s.hashes)
}
