// Copyright 2019 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module sumdb

import bytes
import fmt
import maps
import strings
import sync
import testing
import "golang.org/x/mod/sumdb/note"
import "golang.org/x/mod/sumdb/tlog"

const TEST_NAME = "localhost.localdev/sumdb"
const TEST_VERIFIER_KEY = "localhost.localdev/sumdb+00000c67+AcTrnkbUA+TU4heY3hkjiSES/DSQniBqIeQ/YppAUtK6"
const TEST_SIGNER_KEY = "PRIVATE+KEY+localhost.localdev/sumdb+00000c67+AXu6+oaVaOYuQOFrf1V59JK1owcFlJcHwwXHDfDGxSPk"

export function test_client_lookup(t: &testing::T) {
    let mutable tc = new_test_client(t)
    tc.must_have_latest(1)
    tc.must_lookup("rsc.io/sampler", "v1.3.0", "rsc.io/sampler v1.3.0 h1:7uVkIFmeBqHfdjD+gZwtXXI+RODJ2Wc4O7MPEh/QiW4=")
    tc.must_have_latest(3)
    tc.get_ok = false
    tc.must_lookup("rsc.io/sampler", "v1.3.0", "rsc.io/sampler v1.3.0 h1:7uVkIFmeBqHfdjD+gZwtXXI+RODJ2Wc4O7MPEh/QiW4=")
    tc.must_lookup("rsc.io/sampler", "v1.3.0/go.mod", "rsc.io/sampler v1.3.0/go.mod h1:T1hPZKmBbMNahiBKFy5HrXp6adAjACjK9JXDnKaTXpA=")
    tc.must_have_latest(3)
    tc.get_ok = true
    tc.get_tile_ok = false
    tc.must_lookup("rsc.io/quote", "v1.5.2", "rsc.io/quote v1.5.2 h1:w5fcysjrx7yqtD/aO+QwRjYZOKnaM9Uh2b40tElTs3Y=\nrsc.io/quote v1.5.2 h2:xyzzy")
    tc.must_have_latest(3)
    tc.get_tile_ok = true
    tc.must_lookup("rsc.io/Quote", "v1.5.2", "rsc.io/Quote v1.5.2 h1:uppercase!=")
    tc.must_have_latest(4)
    tc.add_record("rsc.io/quote@v1.5.3-!p!r!e", "rsc.io/quote v1.5.3-PRE h1:uppercase!=\n")
    tc.must_lookup("rsc.io/quote", "v1.5.3-PRE", "rsc.io/quote v1.5.3-PRE h1:uppercase!=")
    tc.must_have_latest(5)
}

export function test_client_bad_tiles(t: &testing::T) {
    let mutable tc = new_test_client(t)
    let flip_bits = function() {
        for (url, data) in tc.remote {
            if strings::contains(url, "/tile/") {
                for i in 0..<data.length() {
                    data[i] ^= 0x80
                }
            }
        }
    }
    tc.must_have_latest(1)
    flip_bits()
    let (_, mutable err) = tc.client.lookup("rsc.io/sampler", "v1.3.0")
    tc.must_error(err, "rsc.io/sampler@v1.3.0: initializing sumdb.Client: checking tree#1: downloaded inconsistent tile")
    flip_bits()
    tc.new_client()
    tc.must_lookup("rsc.io/sampler", "v1.3.0", "rsc.io/sampler v1.3.0 h1:7uVkIFmeBqHfdjD+gZwtXXI+RODJ2Wc4O7MPEh/QiW4=")
    flip_bits()
    (_, err) = tc.client.lookup("rsc.io/Quote", "v1.5.2")
    tc.must_error(err, "rsc.io/Quote@v1.5.2: checking tree#3 against tree#4: downloaded inconsistent tile")
    flip_bits()
    tc.new_client()
    tc.must_lookup("rsc.io/Quote", "v1.5.2", "rsc.io/Quote v1.5.2 h1:uppercase!=")
    tc.new_client()
    let text = tlog::format_tree(tlog::Tree { n: 1, hash: tlog::Hash {} })
    let (mutable data_1, _tmp) = note::sign(&note::Note { text: (text as string) }, tc.signer)
    err = _tmp
    if err != nil {
        tc.t.fatal(err)
    }
    tc.config[TEST_NAME + "/latest"] = data_1
    (_, err) = tc.client.lookup("rsc.io/sampler", "v1.3.0")
    tc.must_error(err, "rsc.io/sampler@v1.3.0: initializing sumdb.Client: checking tree#1: downloaded inconsistent tile")
}

export function test_client_fork(t: &testing::T) {
    let tc = new_test_client(t)
    let mutable tc2 = tc.fork()
    tc.add_record("rsc.io/pkg1@v1.5.2", "rsc.io/pkg1 v1.5.2 h1:hash!=\n")
    tc.add_record("rsc.io/pkg1@v1.5.4", "rsc.io/pkg1 v1.5.4 h1:hash!=\n")
    tc.must_lookup("rsc.io/pkg1", "v1.5.2", "rsc.io/pkg1 v1.5.2 h1:hash!=")
    tc2.add_record("rsc.io/pkg1@v1.5.3", "rsc.io/pkg1 v1.5.3 h1:hash!=\n")
    tc2.add_record("rsc.io/pkg1@v1.5.4", "rsc.io/pkg1 v1.5.4 h1:hash!=\n")
    tc2.must_lookup("rsc.io/pkg1", "v1.5.4", "rsc.io/pkg1 v1.5.4 h1:hash!=")
    let key = "/lookup/rsc.io/pkg1@v1.5.2"
    tc2.remote[key] = tc.remote[key]
    let (_, err) = tc2.client.lookup("rsc.io/pkg1", "v1.5.2")
    tc2.must_error(err, err_security.error())
    let wants = ([string]) { "SECURITY ERROR", "go.sum database server misbehavior detected!", "old database:\n\tgo.sum database tree\n\t5\n", "— localhost.localdev/sumdb AAAMZ5/2FVAd", "new database:\n\tgo.sum database tree\n\t6\n", "— localhost.localdev/sumdb AAAMZ6oRNswl", "proof of misbehavior:\n\tT7i+H/8ER4nXOiw4Bj0k" }
    let text = tc2.security.string()
    for want in wants {
        if not strings::contains(text, want) {
            t.fatalf("cannot find %q in security text:\n%s", want, text)
        }
    }
}

export function test_client_gonosumdb(t: &testing::T) {
    let mutable tc = new_test_client(t)
    tc.client.set_gonosumdb("p,*/q")
    tc.client.lookup("rsc.io/sampler", "v1.3.0")
    tc.get_ok = false
    let ok = ([string]) { "abc", "a/p", "pq", "q", "n/o/p/q" }
    let skip = ([string]) { "p", "p/x", "x/q", "x/q/z" }
    for path in ok {
        let (_, err) = tc.client.lookup(path, "v1.0.0")
        if err == err_gonosumdb {
            t.errorf("Lookup(%q): ErrGONOSUMDB, wanted failed actual lookup", path)
        }
    }
    for path_1 in skip {
        let (_, err_1) = tc.client.lookup(path_1, "v1.0.0")
        if err_1 != err_gonosumdb {
            t.errorf("Lookup(%q): %v, wanted ErrGONOSUMDB", path_1, err_1)
        }
    }
}

export function test_reject_unauthenticated_lines(t: &testing::T) {
    let mutable tc = new_test_client(t)
    let data = "golang.org/x/bad v1.0.0/go.mod h1:7uVkIFmeBqHfdjD+gZwtXXI+RODJ2Wc4O7MPEh/QiW4=\n"
    let id = tc.tree_size
    tc.tree_size += 1
    let (rec, mutable err) = tlog::format_record(id, (data as [byte]))
    if err != nil {
        t.fatal(err)
    }
    let (hashes, _tmp) = tlog::stored_hashes_for_record_hash(id, tlog::record_hash((data as [byte])), tc)
    err = _tmp
    if err != nil {
        t.fatal(err)
    }
    tc.hashes = tc.hashes.extend(hashes)
    let (h, _tmp_1) = tlog::tree_hash(tc.tree_size, tc)
    err = _tmp_1
    if err != nil {
        t.fatal(err)
    }
    let text = tlog::format_tree(tlog::Tree { n: tc.tree_size, hash: h }).extend(("golang.org/x/bad v1.0.0 h1:7uVkIFmeBqHfdjD+gZwtXXI+RODJ2Wc4O7MPEh/QiW4=\n" as [byte]))
    let (signed, _tmp_2) = note::sign(&note::Note { text: (text as string) }, tc.signer)
    err = _tmp_2
    if err != nil {
        t.fatal(err)
    }
    let lookup_res = rec.extend(signed)
    tc.remote["/lookup/golang.org/x/bad@v1.0.0"] = lookup_res
    let tiles = tlog::new_tiles(tc.tile_height, id, tc.tree_size)
    for tile in tiles {
        let (data_1, mutable err_1) = tlog::read_tile_data(tile, tc)
        if err_1 != nil {
            t.fatal(err_1)
        }
        tc.remote["/" + tile.path()] = data_1
    }
    let (lines, _tmp_3) = tc.client.lookup("golang.org/x/bad", "v1.0.0")
    err = _tmp_3
    if err != nil {
        t.fatal(err)
    }
    if lines.length() != 0 {
        t.errorf("Lookup(%q): expected no hashes, got %q", "golang.org/x/bad", strings::join(lines, "\n"))
    }
}

export function test_client_reject_other_module_lines(t: &testing::T) {
    let mutable tc = new_test_client(t)
    const DATA = "golang.org/x/a v1.0.0 h1:7uVkIFmeBqHfdjD+gZwtXXI+RODJ2Wc4O7MPEh/QiW4=\n" + "golang.org/x/b v1.0.0 h1:T1hPZKmBbMNahiBKFy5HrXp6adAjACjK9JXDnKaTXpA=\n"
    tc.add_record("golang.org/x/a@v1.0.0", DATA)
    tc.remote["/lookup/golang.org/x/b@v1.0.0"] = tc.remote["/lookup/golang.org/x/a@v1.0.0"]
    for path in ([string]) { "golang.org/x/a", "golang.org/x/b" } {
        for vers in ([string]) { "v1.0.0", "v1.0.0/go.mod" } {
            let (_, err) = tc.client.lookup(path, vers)
            tc.must_error(err, err_security.error())
        }
    }
    let text = tc.security.string()
    for want in ([string]) { "SECURITY ERROR", "go.sum database record does not match lookup!", "lookup golang.org/x/b@v1.0.0 returned record", "unexpected line in record for golang.org/x/b@v1.0.0: \"golang.org/x/a v1.0.0 h1:" } {
        if not strings::contains(text, want) {
            t.errorf("cannot find %q in security text:\n%s", want, text)
        }
    }
    for file in tc.cache.keys() {
        if strings::contains(file, "/lookup/") {
            t.errorf("bad record cached as %s", file)
        }
    }
}

export function test_check_record_lines(t: &testing::T) {
    const PATH = "rsc.io/quote"
    const H1 = "h1:w5fcysjrx7yqtD/aO+QwRjYZOKnaM9Uh2b40tElTs3Y="
    let tests = ([struct { vers: string, text: string, ok: boolean }]) { struct { vers: string, text: string, ok: boolean } { vers: "v1.5.2", text: "rsc.io/quote v1.5.2 " + H1 + "\n", ok: true }, struct { vers: string, text: string, ok: boolean } { vers: "v1.5.2", text: "rsc.io/quote v1.5.2 " + H1 + "\nrsc.io/quote v1.5.2/go.mod " + H1 + "\nrsc.io/quote v1.5.2 h2:xyzzy\n", ok: true }, struct { vers: string, text: string, ok: boolean } { vers: "v1.5.2", text: "rsc.io/quote v1.5.3 " + H1 + "\n", ok: false }, struct { vers: string, text: string, ok: boolean } { vers: "v1.5.2", text: "rsc.io/quote v1.5.2 " + H1 + "\nrsc.io/sampler v1.3.0 " + H1 + "\n", ok: false }, struct { vers: string, text: string, ok: boolean } { vers: "v1.5.2", text: "rsc.io/quote/v2 v1.5.2 " + H1 + "\n", ok: false }, struct { vers: string, text: string, ok: boolean } { vers: "v1.5.2", text: "rsc.io/quote v1.5.20 " + H1 + "\n", ok: false }, struct { vers: string, text: string, ok: boolean } { vers: "v1.5.2", text: "rsc.io/quote v1.5.2-pre " + H1 + "\n", ok: false }, struct { vers: string, text: string, ok: boolean } { vers: "v1.5.2", text: "rsc.io/quotes v1.5.2 " + H1 + "\n", ok: false }, struct { vers: string, text: string, ok: boolean } { vers: "v1.5.2", text: "rsc.io/quote v1.5.2/LICENSE " + H1 + "\n", ok: true }, struct { vers: string, text: string, ok: boolean } { vers: "v1.5.2", text: "rsc.io/quote v1.5.2/go.mod/go.mod " + H1 + "\n", ok: true }, struct { vers: string, text: string, ok: boolean } { vers: "v1.5.2", text: "rsc.io/quote v1.5.2/ " + H1 + "\n", ok: false }, struct { vers: string, text: string, ok: boolean } { vers: "v1.5.2", text: "rsc.io/quote v1.5.2/LICENSE\n", ok: false }, struct { vers: string, text: string, ok: boolean } { vers: "v1.5.2", text: "rsc.io/quote v1.5.2  " + H1 + "\n", ok: false }, struct { vers: string, text: string, ok: boolean } { vers: "v1.5.2", text: "rsc.io/quote v1.5.2 \n", ok: false }, struct { vers: string, text: string, ok: boolean } { vers: "v1.5.2", text: "rsc.io/quote v1.5.2 " + H1 + " extra\n", ok: false }, struct { vers: string, text: string, ok: boolean } { vers: "v1.5.2", text: "rsc.io/quote v1.5.2\n", ok: false } }
    for tt in tests {
        let err = check_record_lines(PATH, tt.vers, (tt.text as [byte]))
        if (err == nil) != tt.ok {
            t.errorf("checkRecordLines(%q, %q, %q) = %v, want ok=%v", PATH, tt.vers, tt.text, err, tt.ok)
        }
    }
}

// A testClient is a self-contained client-side testing environment.
struct TestClient {
    t: &testing::T,
    client: &Client,
    tile_height: integer,
    get_ok: boolean,
    get_tile_ok: boolean,
    tree_size: int64,
    hashes: [tlog::Hash],
    remote: {string: [byte]},
    signer: note::Signer,
    mu: sync::Mutex,
    config: {string: [byte]},
    cache: {string: [byte]},
    security: bytes::Buffer,
}

// newTestClient returns a new testClient that will call t.Fatal on error
// and has a few records already available on the remote server.
function new_test_client(t: &testing::T) -> &TestClient {
    let mutable tc = &TestClient { t: t, tile_height: 2, get_ok: true, get_tile_ok: true, config: ({string: [byte]})::new(), cache: ({string: [byte]})::new(), remote: ({string: [byte]})::new() }
    tc.config["key"] = ((TEST_VERIFIER_KEY + "\n") as [byte])
    let mutable err: Error = nil
    (tc.signer, err) = note::new_signer(TEST_SIGNER_KEY)
    if err != nil {
        t.fatal(err)
    }
    tc.new_client()
    tc.add_record("rsc.io/quote@v1.5.2", "rsc.io/quote v1.5.2 h1:w5fcysjrx7yqtD/aO+QwRjYZOKnaM9Uh2b40tElTs3Y=\nrsc.io/quote v1.5.2/go.mod h1:LzX7hefJvL54yjefDEDHNONDjII0t9xZLPXsUe+TKr0=\nrsc.io/quote v1.5.2 h2:xyzzy\n")
    tc.add_record("golang.org/x/text@v0.0.0-20170915032832-14c0d48ead0c", "golang.org/x/text v0.0.0-20170915032832-14c0d48ead0c h1:qgOY6WgZOaTkIIMiVjBQcw93ERBE4m30iBm00nkL0i8=\ngolang.org/x/text v0.0.0-20170915032832-14c0d48ead0c/go.mod h1:NqM8EUOU14njkJ3fqMW+pc6Ldnwhi/IjpwHt7yyuwOQ=\n")
    tc.add_record("rsc.io/sampler@v1.3.0", "rsc.io/sampler v1.3.0 h1:7uVkIFmeBqHfdjD+gZwtXXI+RODJ2Wc4O7MPEh/QiW4=\nrsc.io/sampler v1.3.0/go.mod h1:T1hPZKmBbMNahiBKFy5HrXp6adAjACjK9JXDnKaTXpA=\n")
    tc.config[TEST_NAME + "/latest"] = tc.sign_tree(1)
    tc.add_record("rsc.io/!quote@v1.5.2", "rsc.io/Quote v1.5.2 h1:uppercase!=\n")
    return tc
}

// newClient resets the Client associated with tc.
// This clears any in-memory cache from the Client
// but not tc's on-disk cache.
function (mutable tc: &TestClient).new_client() {
    tc.client = new_client(tc)
    tc.client.set_tile_height(tc.tile_height)
}

// mustLookup does a lookup for path@vers and checks that the lines that come back match want.
function (tc: &TestClient).must_lookup(path: string, vers: string, want: string) {
    tc.t.helper()
    let (lines, err) = tc.client.lookup(path, vers)
    if err != nil {
        tc.t.fatal(err)
    }
    if strings::join(lines, "\n") != want {
        tc.t.fatalf("Lookup(%q, %q):\n\t%s\nwant:\n\t%s", path, vers, strings::join(lines, "\n\t"), strings::replace(want, "\n", "\n\t", -1))
    }
}

// mustHaveLatest checks that the on-disk configuration
// for latest is a tree of size n.
function (tc: &TestClient).must_have_latest(n: int64) {
    tc.t.helper()
    let latest = tc.config[TEST_NAME + "/latest"]
    let lines = strings::split((latest as string), "\n")
    if (lines.length() < 2) or (lines[1] != fmt::sprint(n)) {
        tc.t.fatalf("/latest should have tree %d, but has:\n%s", n, latest)
    }
}

// mustError checks that err's error string contains the text.
function (tc: &TestClient).must_error(err: Error, text: string) {
    tc.t.helper()
    if (err == nil) or not strings::contains(err.error(), text) {
        tc.t.fatalf("err = %v, want %q", err, text)
    }
}

// fork returns a copy of tc.
// Changes made to the new copy or to tc are not reflected in the other.
function (tc: &TestClient).fork() -> &TestClient {
    let tc2 = &TestClient { t: tc.t, get_ok: tc.get_ok, get_tile_ok: tc.get_tile_ok, tile_height: tc.tile_height, tree_size: tc.tree_size, hashes: ([tlog::Hash])::with_length(0).extend(tc.hashes), signer: tc.signer, config: maps::clone(tc.config), cache: maps::clone(tc.cache), remote: maps::clone(tc.remote) }
    tc2.new_client()
    return tc2
}

// ReadHashes is tc's implementation of tlog.HashReader, for use with
// tlog.TreeHash and so on.
export function (tc: &TestClient).read_hashes(indexes: [int64]) -> ([tlog::Hash], Error) {
    let mutable list: [tlog::Hash] = nil
    for id in indexes {
        list = list.appending(tc.hashes[id])
    }
    return (list, nil)
}

// addRecord adds a log record using the given (!-encoded) key and data.
function (mutable tc: &TestClient).add_record(key: string, data: string) {
    tc.t.helper()
    let id = tc.tree_size
    tc.tree_size += 1
    let (rec, mutable err) = tlog::format_record(id, (data as [byte]))
    if err != nil {
        tc.t.fatal(err)
    }
    let (hashes, _tmp) = tlog::stored_hashes_for_record_hash(id, tlog::record_hash((data as [byte])), tc)
    err = _tmp
    if err != nil {
        tc.t.fatal(err)
    }
    tc.hashes = tc.hashes.extend(hashes)
    tc.remote["/lookup/" + key] = rec.extend(tc.sign_tree(tc.tree_size))
    let tiles = tlog::new_tiles(tc.tile_height, id, tc.tree_size)
    for tile in tiles {
        let (data_1, mutable err_1) = tlog::read_tile_data(tile, tc)
        if err_1 != nil {
            tc.t.fatal(err_1)
        }
        tc.remote["/" + tile.path()] = data_1
    }
}

// signTree returns the signed head for the tree of the given size.
function (tc: &TestClient).sign_tree(size: int64) -> [byte] {
    let (h, mutable err) = tlog::tree_hash(size, tc)
    if err != nil {
        tc.t.fatal(err)
    }
    let text = tlog::format_tree(tlog::Tree { n: size, hash: h })
    let (data, _tmp) = note::sign(&note::Note { text: (text as string) }, tc.signer)
    err = _tmp
    if err != nil {
        tc.t.fatal(err)
    }
    return data
}

// ReadRemote is for tc's implementation of Client.
export function (tc: &TestClient).read_remote(path: string) -> ([byte], Error) {
    if not tc.get_ok {
        return (nil, fmt::errorf("disallowed remote read %s", path))
    }
    if strings::contains(path, "/tile/") and not tc.get_tile_ok {
        return (nil, fmt::errorf("disallowed remote tile read %s", path))
    }
    let (data, ok) = tc.remote[path]
    if not ok {
        return (nil, fmt::errorf("no remote path %s", path))
    }
    return (data, nil)
}

// ReadConfig is for tc's implementation of Client.
export function (tc: &TestClient).read_config(file: string) -> ([byte], Error) {
    tc.mu.lock()
    defer tc.mu.unlock()
    let (data, ok) = tc.config[file]
    if not ok {
        return (nil, fmt::errorf("no config %s", file))
    }
    return (data, nil)
}

// WriteConfig is for tc's implementation of Client.
export function (mutable tc: &TestClient).write_config(file: string, old: [byte], new_1: [byte]) -> Error {
    tc.mu.lock()
    defer tc.mu.unlock()
    let data = tc.config[file]
    if not bytes::equal(old, data) {
        return err_write_conflict
    }
    tc.config[file] = new_1
    return nil
}

// ReadCache is for tc's implementation of Client.
export function (tc: &TestClient).read_cache(file: string) -> ([byte], Error) {
    tc.mu.lock()
    defer tc.mu.unlock()
    let (data, ok) = tc.cache[file]
    if not ok {
        return (nil, fmt::errorf("no cache %s", file))
    }
    return (data, nil)
}

// WriteCache is for tc's implementation of Client.
export function (mutable tc: &TestClient).write_cache(file: string, data: [byte]) {
    tc.mu.lock()
    defer tc.mu.unlock()
    tc.cache[file] = data
}

// Log is for tc's implementation of Client.
export function (tc: &TestClient).log(msg: string) {
    tc.t.log(msg)
}

// SecurityError is for tc's implementation of Client.
export function (tc: &TestClient).security_error(msg: string) {
    tc.mu.lock()
    defer tc.mu.unlock()
    fmt::fprintf(&tc.security, "%s\n", strings::trim_right(msg, "\n"))
}
