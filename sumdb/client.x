// Copyright 2019 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module sumdb

import bytes
import errors
import fmt
import strings
import sync
import sync.atomic
import "golang.org/x/mod/module" as module_val
import "golang.org/x/mod/sumdb/note"
import "golang.org/x/mod/sumdb/tlog"

// A ClientOps provides the external operations
// (file caching, HTTP fetches, and so on) needed by the [Client].
// The methods must be safe for concurrent use by multiple goroutines.
export interface ClientOps {
    function read_remote(path: string) -> ([byte], Error)
    function read_config(file: string) -> ([byte], Error)
    function write_config(file: string, old: [byte], new: [byte]) -> Error
    function read_cache(file: string) -> ([byte], Error)
    function write_cache(file: string, data: [byte])
    function log(msg: string)
    function security_error(msg: string)
}

// ErrWriteConflict signals a write conflict during Client.WriteConfig.
export let err_write_conflict = errors::new("write conflict")

// ErrSecurity is returned by [Client] operations that invoke Client.SecurityError.
export let err_security = errors::new("security error: misbehaving server")

// A Client is a client connection to a checksum database.
// All the methods are safe for simultaneous use by multiple goroutines.
export struct Client {
    ops: ClientOps,
    did_lookup: uint32,
    init_once: sync::Once,
    init_err: Error,
    name: string,
    verifiers: note::Verifiers,
    tile_reader: TileReader,
    tile_height: integer,
    nosumdb: string,
    record: ParCache,
    tile_cache: ParCache,
    latest_mu: sync::Mutex,
    latest: tlog::Tree,
    latest_msg: [byte],
    tile_saved_mu: sync::Mutex,
    tile_saved: {tlog::Tile: boolean},
}

// NewClient returns a new [Client] using the given [ClientOps].
export function new_client(ops: ClientOps) -> &Client {
    return &Client { ops: ops }
}

// init initializes the client (if not already initialized)
// and returns any initialization error.
function (c: &Client).init() -> Error {
    c.init_once.do(c.init_work)
    return c.init_err
}

// initWork does the actual initialization work.
function (mutable c: &Client).init_work() {
    defer function() {
        if c.init_err != nil {
            c.init_err = fmt::errorf("initializing sumdb.Client: %v", c.init_err)
        }
    }()
    c.tile_reader.c = c
    if c.tile_height == 0 {
        c.tile_height = 8
    }
    c.tile_saved = ({tlog::Tile: boolean})::new()
    let (vkey, mutable err) = c.ops.read_config("key")
    if err != nil {
        c.init_err = err
        return
    }
    let (verifier, _tmp) = note::new_verifier(strings::trim_space((vkey as string)))
    err = _tmp
    if err != nil {
        c.init_err = err
        return
    }
    c.verifiers = note::verifier_list(verifier)
    c.name = verifier.name()
    if c.latest.n == 0 {
        (c.latest.hash, err) = tlog::tree_hash(0, nil)
        if err != nil {
            c.init_err = err
            return
        }
    }
    let (data, _tmp_1) = c.ops.read_config(c.name + "/latest")
    err = _tmp_1
    if err != nil {
        c.init_err = err
        return
    }
    {
        let mutable err_1 = c.merge_latest(data)
        if err_1 != nil {
            c.init_err = err_1
            return
        }
    }
}

// SetTileHeight sets the tile height for the Client.
// Any call to SetTileHeight must happen before the first call to [Client.Lookup].
// If SetTileHeight is not called, the Client defaults to tile height 8.
// SetTileHeight can be called at most once,
// and if so it must be called before the first call to Lookup.
export function (mutable c: &Client).set_tile_height(height: integer) {
    if atomic::load_uint32(&c.did_lookup) != 0 {
        panic("SetTileHeight used after Lookup")
    }
    if height <= 0 {
        panic("invalid call to SetTileHeight")
    }
    if c.tile_height != 0 {
        panic("multiple calls to SetTileHeight")
    }
    c.tile_height = height
}

// SetGONOSUMDB sets the list of comma-separated GONOSUMDB patterns for the Client.
// For any module path matching one of the patterns,
// [Client.Lookup] will return ErrGONOSUMDB.
// SetGONOSUMDB can be called at most once,
// and if so it must be called before the first call to Lookup.
export function (mutable c: &Client).set_gonosumdb(list: string) {
    if atomic::load_uint32(&c.did_lookup) != 0 {
        panic("SetGONOSUMDB used after Lookup")
    }
    if c.nosumdb != "" {
        panic("multiple calls to SetGONOSUMDB")
    }
    c.nosumdb = list
}

// ErrGONOSUMDB is returned by [Client.Lookup] for paths that match
// a pattern listed in the GONOSUMDB list (set by [Client.SetGONOSUMDB],
// usually from the environment variable).
export let err_gonosumdb = errors::new("skipped (listed in GONOSUMDB)")

function (c: &Client).skip(target: string) -> boolean {
    return module_val::match_prefix_patterns(c.nosumdb, target)
}

// Lookup returns the go.sum lines for the given module path and version.
// The version may end in a /go.mod suffix, in which case Lookup returns
// the go.sum lines for the module's go.mod-only hash.
export function (c: &Client).lookup(path: string, vers: string) -> ([string], Error) {
    let mutable lines: [string] = nil
    let mutable err: Error = nil
    function() {
        atomic::store_uint32(&c.did_lookup, 1)
        if c.skip(path) {
            (lines, err) = (nil, err_gonosumdb)
            return
        }
        defer function() {
            if err != nil {
                err = fmt::errorf("%s@%s: %v", path, vers, err)
            }
        }()
        {
            let mutable err_1 = c.init()
            if err_1 != nil {
                (lines, err) = (nil, err_1)
                return
            }
        }
        let mod_vers = strings::trim_suffix(vers, "/go.mod")
        let (epath, _tmp) = module_val::escape_path(path)
        err = _tmp
        if err != nil {
            (lines, err) = (nil, err)
            return
        }
        let (evers, _tmp_1) = module_val::escape_version(mod_vers)
        err = _tmp_1
        if err != nil {
            (lines, err) = (nil, err)
            return
        }
        let remote_path = "/lookup/" + epath + "@" + evers
        let file = c.name + remote_path
        struct Cached {
            data: [byte],
            err: Error,
        }
        let result = assert_as<Cached>(c.record.do(file, function() -> any {
            let mutable write_cache = false
            let (mutable data, mutable err_2) = c.ops.read_cache(file)
            if err_2 != nil {
                (data, err_2) = c.ops.read_remote(remote_path)
                if err_2 != nil {
                    return Cached { data: nil, err: err_2 }
                }
                write_cache = true
            }
            let (id, text, tree_msg, _tmp_2) = tlog::parse_record(data)
            err_2 = _tmp_2
            if err_2 != nil {
                return Cached { data: nil, err: err_2 }
            }
            {
                let mutable err_3 = c.merge_latest(tree_msg)
                if err_3 != nil {
                    return Cached { data: nil, err: err_3 }
                }
            }
            {
                let mutable err_4 = c.check_record(id, text)
                if err_4 != nil {
                    return Cached { data: nil, err: err_4 }
                }
            }
            {
                let mutable err_5 = check_record_lines(path, mod_vers, text)
                if err_5 != nil {
                    let buf: bytes::Buffer = bytes::Buffer {}
                    fmt::fprintf(&buf, "SECURITY ERROR\n")
                    fmt::fprintf(&buf, "go.sum database record does not match lookup!\n\n")
                    fmt::fprintf(&buf, "lookup %s@%s returned record %d:\n", path, mod_vers, id)
                    fmt::fprintf(&buf, "\t%s\n", bytes::replace_all(bytes::trim_suffix(text, ("\n" as [byte])), ("\n" as [byte]), ("\n\t" as [byte])))
                    fmt::fprintf(&buf, "%v\n", err_5)
                    c.ops.security_error(buf.string())
                    return Cached { data: nil, err: err_security }
                }
            }
            if write_cache {
                c.ops.write_cache(file, data)
            }
            return Cached { data: text, err: nil }
        }))
        if result.err != nil {
            (lines, err) = (nil, result.err)
            return
        }
        let prefix = path + " " + vers + " "
        let mutable hashes: [string] = nil
        for line in strings::split_seq((result.data as string), "\n") {
            if strings::has_prefix(line, prefix) {
                hashes = hashes.appending(line)
            }
        }
        (lines, err) = (hashes, nil)
        return
    }()
    return (lines, err)
}

// mergeLatest merges the tree head in msg
// with the Client's current latest tree head,
// ensuring the result is a consistent timeline.
// If the result is inconsistent, mergeLatest calls c.ops.SecurityError
// with a detailed security error message and then
// (only if c.ops.SecurityError does not exit the program) returns ErrSecurity.
// If the Client's current latest tree head moves forward,
// mergeLatest updates the underlying configuration file as well,
// taking care to merge any independent updates to that configuration.
function (c: &Client).merge_latest(msg: [byte]) -> Error {
    let (when_, mutable err) = c.merge_latest_mem(msg)
    if err != nil {
        return err
    }
    if when_ != MSG_FUTURE {
        return nil
    }
    loop {
        let (msg_1, mutable err_1) = c.ops.read_config(c.name + "/latest")
        if err_1 != nil {
            return err_1
        }
        let (when__1, _tmp) = c.merge_latest_mem(msg_1)
        err_1 = _tmp
        if err_1 != nil {
            return err_1
        }
        if when__1 != MSG_PAST {
            return nil
        }
        c.latest_mu.lock()
        let latest_msg = c.latest_msg
        c.latest_mu.unlock()
        {
            let mutable err_2 = c.ops.write_config(c.name + "/latest", msg_1, latest_msg)
            if err_2 != err_write_conflict {
                return err_2
            }
        }
    }
}

const MSG_PAST = 1 + 0
const MSG_NOW = 1 + 1
const MSG_FUTURE = 1 + 2

// mergeLatestMem is like mergeLatest but is only concerned with
// updating the in-memory copy of the latest tree head (c.latest)
// not the configuration file.
// The when result explains when msg happened relative to our
// previous idea of c.latest:
// msgPast means msg was from before c.latest,
// msgNow means msg was exactly c.latest, and
// msgFuture means msg was from after c.latest, which has now been updated.
function (mutable c: &Client).merge_latest_mem(msg: [byte]) -> (integer, Error) {
    let mutable err: Error = nil
    _ = err
    if msg.length() == 0 {
        c.latest_mu.lock()
        let mutable latest = c.latest
        c.latest_mu.unlock()
        if latest.n == 0 {
            return (MSG_NOW, nil)
        }
        return (MSG_PAST, nil)
    }
    let (note_1, _tmp) = note::open(msg, c.verifiers)
    err = _tmp
    if err != nil {
        return (0, fmt::errorf("reading tree note: %v\nnote:\n%s", err, msg))
    }
    let (tree, _tmp_1) = tlog::parse_tree((note_1.text as [byte]))
    err = _tmp_1
    if err != nil {
        return (0, fmt::errorf("reading tree: %v\ntree:\n%s", err, note_1.text))
    }
    c.latest_mu.lock()
    let mutable latest_1 = c.latest
    let mutable latest_msg = c.latest_msg
    c.latest_mu.unlock()
    loop {
        if tree.n <= latest_1.n {
            {
                let mutable err_1 = c.check_trees(tree, msg, latest_1, latest_msg)
                if err_1 != nil {
                    return (0, err_1)
                }
            }
            if tree.n < latest_1.n {
                return (MSG_PAST, nil)
            }
            return (MSG_NOW, nil)
        }
        {
            let mutable err_2 = c.check_trees(latest_1, latest_msg, tree, msg)
            if err_2 != nil {
                return (0, err_2)
            }
        }
        c.latest_mu.lock()
        let mutable installed = false
        if c.latest == latest_1 {
            installed = true
            c.latest = tree
            c.latest_msg = msg
        } else {
            latest_1 = c.latest
            latest_msg = c.latest_msg
        }
        c.latest_mu.unlock()
        if installed {
            return (MSG_FUTURE, nil)
        }
    }
}

// checkTrees checks that older (from olderNote) is contained in newer (from newerNote).
// If an error occurs, such as malformed data or a network problem, checkTrees returns that error.
// If on the other hand checkTrees finds evidence of misbehavior, it prepares a detailed
// message and calls log.Fatal.
function (c: &Client).check_trees(older: tlog::Tree, older_note: [byte], newer: tlog::Tree, newer_note: [byte]) -> Error {
    let thr = tlog::tile_hash_reader(newer, &c.tile_reader)
    let (h, err) = tlog::tree_hash(older.n, thr)
    if err != nil {
        if older.n == newer.n {
            return fmt::errorf("checking tree#%d: %v", older.n, err)
        }
        return fmt::errorf("checking tree#%d against tree#%d: %v", older.n, newer.n, err)
    }
    if h == older.hash {
        return nil
    }
    let buf: bytes::Buffer = bytes::Buffer {}
    fmt::fprintf(&buf, "SECURITY ERROR\n")
    fmt::fprintf(&buf, "go.sum database server misbehavior detected!\n\n")
    let indent = function(b: [byte]) -> [byte] {
        return bytes::replace(b, ("\n" as [byte]), ("\n\t" as [byte]), -1)
    }
    fmt::fprintf(&buf, "old database:\n\t%s\n", indent(older_note))
    fmt::fprintf(&buf, "new database:\n\t%s\n", indent(newer_note))
    fmt::fprintf(&buf, "proof of misbehavior:\n\t%v", h)
    {
        let (p, err_1) = tlog::prove_tree(newer.n, older.n, thr)
        if err_1 != nil {
            fmt::fprintf(&buf, "\tinternal error: %v\n", err_1)
        } else {
            {
                let err_2 = tlog::check_tree(p, newer.n, newer.hash, older.n, h)
                if err_2 != nil {
                    fmt::fprintf(&buf, "\tinternal error: generated inconsistent proof\n")
                } else {
                    for h_1 in p {
                        fmt::fprintf(&buf, "\n\t%v", h_1)
                    }
                }
            }
        }
    }
    c.ops.security_error(buf.string())
    return err_security
}

// checkRecord checks that record #id's hash matches data.
function (c: &Client).check_record(id: int64, data: [byte]) -> Error {
    c.latest_mu.lock()
    let latest = c.latest
    c.latest_mu.unlock()
    if id >= latest.n {
        return fmt::errorf("cannot validate record %d in tree of size %d", id, latest.n)
    }
    let (hashes, err) = tlog::tile_hash_reader(latest, &c.tile_reader).read_hashes(([int64]) { tlog::stored_hash_index(0, id) })
    if err != nil {
        return err
    }
    if hashes[0] == tlog::record_hash(data) {
        return nil
    }
    return fmt::errorf("cannot authenticate record data in server response")
}

// checkRecordLines checks that every line in the record text
// for the module version path@vers has the form
//
//	<path> <vers>[/<file>] <hash>
//
// path and vers are verbatim, not escaped with [module.EscapePath]
// or [module.EscapeVersion], because that is how they appear in records.
//
// Today <file> is only "go.mod", but any file name and any hash format
// are allowed so that the checksum database can add more lines later.
// A record must not hold lines for any other module version.
// Otherwise a server could answer a lookup for one module version
// with a logged record that was filed under another one.
function check_record_lines(path: string, vers: string, text: [byte]) -> Error {
    let prefix = path + " " + vers
    for line in strings::split_seq(strings::trim_suffix((text as string), "\n"), "\n") {
        let (rest, ok) = strings::cut_prefix(line, prefix)
        let (file, hash, _) = strings::cut(rest, " ")
        if not ok or not valid_record_file(file) or (hash == "") or strings::contains(hash, " ") {
            return fmt::errorf("unexpected line in record for %s@%s: %q", path, vers, line)
        }
    }
    return nil
}

// validRecordFile reports whether file, the text between the version
// and the hash in a record line, is empty or a "/" followed by a name.
function valid_record_file(file: string) -> boolean {
    return (file == "") or ((file.length() > 1) and (file[0] == '/'))
}

// tileReader is a *Client wrapper that implements tlog.TileReader.
// The separate type avoids exposing the ReadTiles and SaveTiles
// methods on Client itself.
struct TileReader {
    c: &Client,
}

export function (r: &TileReader).height() -> integer {
    return r.c.tile_height
}

// ReadTiles reads and returns the requested tiles,
// either from the on-disk cache or the server.
export function (r: &TileReader).read_tiles(tiles: [tlog::Tile]) -> ([[byte]], Error) {
    let mutable data = ([[byte]])::with_length(tiles.length())
    let mutable errs = ([Error])::with_length(tiles.length())
    let wg: sync::WaitGroup = sync::WaitGroup {}
    for (i, tile) in tiles {
        wg.add(1)
        concurrently { function(i_1: integer, tile_1: tlog::Tile) {
                defer wg.done()
                defer function() {
                    {
                        let e = recover()
                        if e != nil {
                            errs[i_1] = fmt::errorf("panic: %v", e)
                        }
                    }
                }()
                (data[i_1], errs[i_1]) = r.c.read_tile(tile_1)
            }(i, tile) }
    }
    wg.wait()
    for err in errs {
        if err != nil {
            return (nil, err)
        }
    }
    return (data, nil)
}

// tileCacheKey returns the cache key for the tile.
function (c: &Client).tile_cache_key(tile: tlog::Tile) -> string {
    return c.name + "/" + tile.path()
}

// tileRemotePath returns the remote path for the tile.
function (c: &Client).tile_remote_path(tile: tlog::Tile) -> string {
    return "/" + tile.path()
}

// readTile reads a single tile, either from the on-disk cache or the server.
function (c: &Client).read_tile(tile: tlog::Tile) -> ([byte], Error) {
    struct Cached {
        data: [byte],
        err: Error,
    }
    let result = assert_as<Cached>(c.tile_cache.do(tile, function() -> any {
        let (mutable data, mutable err) = c.ops.read_cache(c.tile_cache_key(tile))
        if err == nil {
            c.mark_tile_saved(tile)
            return Cached { data: data, err: nil }
        }
        let mutable full = tile
        full.w = 1 << (tile.h as uint)
        if tile != full {
            let (mutable data_1, mutable err_1) = c.ops.read_cache(c.tile_cache_key(full))
            if err_1 == nil {
                c.mark_tile_saved(tile)
                return Cached { data: data_1[..<(data_1.length() / full.w) * tile.w], err: nil }
            }
        }
        (data, err) = c.ops.read_remote(c.tile_remote_path(tile))
        if err == nil {
            return Cached { data: data, err: nil }
        }
        if tile != full {
            let (mutable data_2, mutable err_2) = c.ops.read_remote(c.tile_remote_path(full))
            if err_2 == nil {
                return Cached { data: data_2[..<(data_2.length() / full.w) * tile.w], err: nil }
            }
        }
        return Cached { data: nil, err: err }
    }))
    return (result.data, result.err)
}

// markTileSaved records that tile is already present in the on-disk cache,
// so that a future SaveTiles for that tile can be ignored.
function (mutable c: &Client).mark_tile_saved(tile: tlog::Tile) {
    c.tile_saved_mu.lock()
    c.tile_saved[tile] = true
    c.tile_saved_mu.unlock()
}

// SaveTiles saves the now validated tiles.
export function (r: &TileReader).save_tiles(tiles: [tlog::Tile], data: [[byte]]) {
    let mutable c = r.c
    let mutable save = ([boolean])::with_length(tiles.length())
    c.tile_saved_mu.lock()
    for (i, tile) in tiles {
        if not c.tile_saved[tile] {
            save[i] = true
            c.tile_saved[tile] = true
        }
    }
    c.tile_saved_mu.unlock()
    for (i_1, tile_1) in tiles {
        if save[i_1] {
            c.ops.write_cache(c.name + "/" + tile_1.path(), data[i_1])
        }
    }
}
