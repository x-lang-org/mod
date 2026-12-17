// Copyright 2019 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module tlog

import fmt
import strconv
import strings

// A Tile is a description of a transparency log tile.
// A tile of height H at level L offset N lists W consecutive hashes
// at level H*L of the tree starting at offset N*(2**H).
// A complete tile lists 2**H hashes; a partial tile lists fewer.
// Note that a tile represents the entire subtree of height H
// with those hashes as the leaves. The levels above H*L
// can be reconstructed by hashing the leaves.
//
// Each Tile can be encoded as a “tile coordinate path”
// of the form tile/H/L/NNN[.p/W].
// The .p/W suffix is present only for partial tiles, meaning W < 2**H.
// The NNN element is an encoding of N into 3-digit path elements.
// All but the last path element begin with an "x".
// For example,
// Tile{H: 3, L: 4, N: 1234067, W: 1}'s path
// is tile/3/4/x001/x234/067.p/1, and
// Tile{H: 3, L: 4, N: 1234067, W: 8}'s path
// is tile/3/4/x001/x234/067.
// See the [Tile.Path] method and the [ParseTilePath] function.
//
// The special level L=-1 holds raw record data instead of hashes.
// In this case, the level encodes into a tile path as the path element
// "data" instead of "-1".
//
// See also https://golang.org/design/25530-sumdb#checksum-database
// and https://research.swtch.com/tlog#tiling_a_log.
export struct Tile {
    export h: integer `json:"H"`,
    export l: integer `json:"L"`,
    export n: int64 `json:"N"`,
    export w: integer `json:"W"`,
}

// TileForIndex returns the tile of fixed height h ≥ 1
// and least width storing the given hash storage index.
//
// If h ≤ 0, [TileForIndex] panics.
export function tile_for_index(h: integer, index: int64) -> Tile {
    if h <= 0 {
        panic(fmt::sprintf("TileForIndex: invalid height %d", h))
    }
    let (t, _, _) = tile_for_index_1(h, index)
    return t
}

// tileForIndex returns the tile of height h ≥ 1
// storing the given hash index, which can be
// reconstructed using tileHash(data[start:end]).
function tile_for_index_1(h: integer, index: int64) -> (Tile, integer, integer) {
    let mutable t: Tile = Tile {}
    _ = t
    let (mutable level, mutable n) = split_stored_hash_index(index)
    t.h = h
    t.l = level / h
    level -= t.l * h
    t.n = (n << (level as uint)) >> (t.h as uint)
    n -= (t.n << (t.h as uint)) >> (level as uint)
    t.w = (((n + 1) << (level as uint)) as integer)
    return (t, ((n << (level as uint)) as integer) * HASH_SIZE, (((n + 1) << (level as uint)) as integer) * HASH_SIZE)
}

// HashFromTile returns the hash at the given storage index,
// provided that t == TileForIndex(t.H, index) or a wider version,
// and data is t's tile data (of length at least t.W*HashSize).
export function hash_from_tile(t: Tile, data: [byte], index: int64) -> (Hash, Error) {
    if (t.h < 1) or (t.h > 30) or (t.l < 0) or (t.l >= 64) or (t.w < 1) or (t.w > (1 << (t.h as uint))) {
        return (Hash {}, fmt::errorf("invalid tile %v", t.path()))
    }
    if data.length() < (t.w * HASH_SIZE) {
        return (Hash {}, fmt::errorf("data len %d too short for tile %v", data.length(), t.path()))
    }
    let (t1, start, end) = tile_for_index_1(t.h, index)
    if (t.l != t1.l) or (t.n != t1.n) or (t.w < t1.w) {
        return (Hash {}, fmt::errorf("index %v is in %v not %v", index, t1.path(), t.path()))
    }
    return (tile_hash(data[start..<end]), nil)
}

// tileHash computes the subtree hash corresponding to the (2^K)-1 hashes in data.
function tile_hash(data: [byte]) -> Hash {
    if data.length() == 0 {
        panic("bad math in tileHash")
    }
    if data.length() == HASH_SIZE {
        let h: Hash = ([byte; HASH_SIZE])::zero()
        h[..].copy_from(data)
        return h
    }
    let n = data.length() / 2
    return node_hash(tile_hash(data[..<n]), tile_hash(data[n..]))
}

// NewTiles returns the coordinates of the tiles of height h ≥ 1
// that must be published when publishing from a tree of
// size newTreeSize to replace a tree of size oldTreeSize.
// (No tiles need to be published for a tree of size zero.)
//
// If h ≤ 0, NewTiles panics.
export function new_tiles(h: integer, old_tree_size: int64, new_tree_size: int64) -> [Tile] {
    if h <= 0 {
        panic(fmt::sprintf("NewTiles: invalid height %d", h))
    }
    let h_1 = (h as uint)
    let mutable tiles: [Tile] = nil
    {
        let mutable level = (0 as uint)
        while (new_tree_size >> (h_1 * level)) > 0 {
            let old_n = old_tree_size >> (h_1 * level)
            let new_n = new_tree_size >> (h_1 * level)
            if old_n == new_n {
                level += 1
                continue
            }
            {
                let mutable n = old_n >> h_1
                while n < (new_n >> h_1) {
                    tiles = tiles.appending(Tile { h: h, l: (level as integer), n: n, w: 1 << h_1 })
                    n += 1
                }
            }
            let mutable n_1 = new_n >> h_1
            {
                let w = ((new_n - (n_1 << h_1)) as integer)
                if w > 0 {
                    tiles = tiles.appending(Tile { h: h, l: (level as integer), n: n_1, w: w })
                }
            }
            level += 1
        }
    }
    return tiles
}

// ReadTileData reads the hashes for tile t from r
// and returns the corresponding tile data.
export function read_tile_data(t: Tile, r: HashReader) -> ([byte], Error) {
    let mutable size = t.w
    if size == 0 {
        size = 1 << (t.h as uint)
    }
    let start = t.n << (t.h as uint)
    let mutable indexes = ([int64])::with_length(size)
    {
        let mutable i = 0
        while i < size {
            indexes[i] = stored_hash_index(t.h * t.l, start + (i as int64))
            i += 1
        }
    }
    let (hashes, err) = r.read_hashes(indexes)
    if err != nil {
        return (nil, err)
    }
    if hashes.length() != indexes.length() {
        return (nil, fmt::errorf("tlog: ReadHashes(%d indexes) = %d hashes", indexes.length(), hashes.length()))
    }
    let tile = ([byte])::with_length(size * HASH_SIZE)
    {
        let mutable i_1 = 0
        while i_1 < size {
            tile[i_1 * HASH_SIZE..].copy_from(hashes[i_1][..])
            i_1 += 1
        }
    }
    return (tile, nil)
}

// To limit the size of any particular directory listing,
// we encode the (possibly very large) number N
// by encoding three digits at a time.
// For example, 123456789 encodes as x123/x456/789.
// Each directory has at most 1000 each xNNN, NNN, and NNN.p children,
// so there are at most 3000 entries in any one directory.
const PATH_BASE = 1000

// Path returns a tile coordinate path describing t.
export function (t: Tile).path() -> string {
    let mutable n = t.n
    let mutable n_str = fmt::sprintf("%03d", n % PATH_BASE)
    while n >= PATH_BASE {
        n /= PATH_BASE
        n_str = fmt::sprintf("x%03d/%s", n % PATH_BASE, n_str)
    }
    let mutable p_str = ""
    if t.w != (1 << (t.h as uint)) {
        p_str = fmt::sprintf(".p/%d", t.w)
    }
    let mutable l: string = ""
    if t.l == -1 {
        l = "data"
    } else {
        l = fmt::sprintf("%d", t.l)
    }
    return fmt::sprintf("tile/%d/%s/%s%s", t.h, l, n_str, p_str)
}

// ParseTilePath parses a tile coordinate path.
export function parse_tile_path(path: string) -> (Tile, Error) {
    let mutable f = strings::split(path, "/")
    if (f.length() < 4) or (f[0] != "tile") {
        return (Tile {}, &BadPathError { path: path })
    }
    let (h, err1) = strconv::atoi(f[1])
    let mutable is_data = false
    if f[2] == "data" {
        is_data = true
        f[2] = "0"
    }
    let (mutable l, err2) = strconv::atoi(f[2])
    if (err1 != nil) or (err2 != nil) or (h < 1) or (l < 0) or (h > 30) {
        return (Tile {}, &BadPathError { path: path })
    }
    let mutable w = 1 << (h as uint)
    {
        let dot_p = f[f.length() - 2]
        if strings::has_suffix(dot_p, ".p") {
            let (ww, err) = strconv::atoi(f[f.length() - 1])
            if (err != nil) or (ww <= 0) or (ww >= w) {
                return (Tile {}, &BadPathError { path: path })
            }
            w = ww
            f[f.length() - 2] = dot_p[..<dot_p.length() - ".p".length()]
            f = f[..<f.length() - 1]
        }
    }
    f = f[3..]
    let mutable n = (0 as int64)
    for s in f {
        let (nn, err_1) = strconv::atoi(strings::trim_prefix(s, "x"))
        if (err_1 != nil) or (nn < 0) or (nn >= PATH_BASE) {
            return (Tile {}, &BadPathError { path: path })
        }
        n = (n * PATH_BASE) + (nn as int64)
    }
    if is_data {
        l = -1
    }
    let t = Tile { h: h, l: l, n: n, w: w }
    if path != t.path() {
        return (Tile {}, &BadPathError { path: path })
    }
    return (t, nil)
}

struct BadPathError {
    path: string,
}

export function (e: &BadPathError).error() -> string {
    return fmt::sprintf("malformed tile path %q", e.path)
}

// A TileReader reads tiles from a go.sum database log.
export interface TileReader {
    function height() -> integer
    function read_tiles(tiles: [Tile]) -> ([[byte]], Error)
    function save_tiles(tiles: [Tile], data: [[byte]])
}

// TileHashReader returns a HashReader that satisfies requests
// by loading tiles of the given tree.
//
// The returned [HashReader] checks that loaded tiles are
// valid for the given tree. Therefore, any hashes returned
// by the HashReader are already proven to be in the tree.
export function tile_hash_reader(tree: Tree, tr: TileReader) -> HashReader {
    return &TileHashReader { tree: tree, tr: tr }
}

struct TileHashReader {
    tree: Tree,
    tr: TileReader,
}

// tileParent returns t's k'th tile parent in the tiles for a tree of size n.
// If there is no such parent, tileParent returns Tile{}.
function tile_parent(mutable t: Tile, k: integer, n: int64) -> Tile {
    t.l += k
    t.n >>= ((k * t.h) as uint)
    t.w = 1 << (t.h as uint)
    {
        let max_1 = n >> ((t.l * t.h) as uint)
        if ((t.n << (t.h as uint)) + (t.w as int64)) >= max_1 {
            if (t.n << (t.h as uint)) >= max_1 {
                return Tile {}
            }
            t.w = ((max_1 - (t.n << (t.h as uint))) as integer)
        }
    }
    return t
}

export function (r: &TileHashReader).read_hashes(indexes: [int64]) -> ([Hash], Error) {
    let h = r.tr.height()
    let mutable tile_order = ({Tile: integer})::new()
    let mutable tiles: [Tile] = nil
    let stx = sub_tree_index(0, r.tree.n, nil)
    let mutable stx_tile_order = ([integer])::with_length(stx.length())
    for (i, x) in stx {
        let (mutable tile, _, _) = tile_for_index_1(h, x)
        tile = tile_parent(tile, 0, r.tree.n)
        {
            let (j, ok) = tile_order[tile]
            if ok {
                stx_tile_order[i] = j
                continue
            }
        }
        stx_tile_order[i] = tiles.length()
        tile_order[tile] = tiles.length()
        tiles = tiles.appending(tile)
    }
    let mutable index_tile_order = ([integer])::with_length(indexes.length())
    for (i_1, x_1) in indexes {
        if x_1 >= stored_hash_index(0, r.tree.n) {
            return (nil, fmt::errorf("indexes not in tree"))
        }
        let (mutable tile_1, _, _) = tile_for_index_1(h, x_1)
        let mutable k = 0
        while true {
            let p = tile_parent(tile_1, k, r.tree.n)
            {
                let (j_1, ok_1) = tile_order[p]
                if ok_1 {
                    if k == 0 {
                        index_tile_order[i_1] = j_1
                    }
                    break
                }
            }
            k += 1
        }
        {
            k -= 1
            while k >= 0 {
                let p_1 = tile_parent(tile_1, k, r.tree.n)
                if p_1.w != (1 << (p_1.h as uint)) {
                    return (nil, fmt::errorf("bad math in tileHashReader: %d %d %v", r.tree.n, x_1, p_1))
                }
                tile_order[p_1] = tiles.length()
                if k == 0 {
                    index_tile_order[i_1] = tiles.length()
                }
                tiles = tiles.appending(p_1)
                k -= 1
            }
        }
    }
    let (data, err) = r.tr.read_tiles(tiles)
    if err != nil {
        return (nil, err)
    }
    if data.length() != tiles.length() {
        return (nil, fmt::errorf("TileReader returned bad result slice (len=%d, want %d)", data.length(), tiles.length()))
    }
    for (i_2, tile_2) in tiles {
        if data[i_2].length() != (tile_2.w * HASH_SIZE) {
            return (nil, fmt::errorf("TileReader returned bad result slice (%v len=%d, want %d)", tile_2.path(), data[i_2].length(), tile_2.w * HASH_SIZE))
        }
    }
    let mutable th: Hash = ([byte; HASH_SIZE])::zero()
    {
        let mutable i_3 = stx.length() - 1
        while i_3 >= 0 {
            let (h_1, err_1) = hash_from_tile(tiles[stx_tile_order[i_3]], data[stx_tile_order[i_3]], stx[i_3])
            if err_1 != nil {
                return (nil, err_1)
            }
            if i_3 == (stx.length() - 1) {
                th = h_1
            } else {
                th = node_hash(h_1, th)
            }
            i_3 -= 1
        }
    }
    if th != r.tree.hash {
        return (nil, fmt::errorf("downloaded inconsistent tile"))
    }
    {
        let mutable i_4 = stx_tile_order[stx.length() - 1] + 1
        while i_4 < tiles.length() {
            let mutable tile_3 = tiles[i_4]
            let p_2 = tile_parent(tile_3, 1, r.tree.n)
            let (j_2, ok_2) = tile_order[p_2]
            if not ok_2 {
                return (nil, fmt::errorf("bad math in tileHashReader %d %v: lost parent of %v", r.tree.n, indexes, tile_3))
            }
            let (h_2, err_2) = hash_from_tile(p_2, data[j_2], stored_hash_index(p_2.l * p_2.h, tile_3.n))
            if err_2 != nil {
                return (nil, fmt::errorf("bad math in tileHashReader %d %v: lost hash of %v: %v", r.tree.n, indexes, tile_3, err_2))
            }
            if h_2 != tile_hash(data[i_4]) {
                return (nil, fmt::errorf("downloaded inconsistent tile"))
            }
            i_4 += 1
        }
    }
    r.tr.save_tiles(tiles, data)
    let mutable hashes = ([Hash])::with_length(indexes.length())
    for (i_5, x_2) in indexes {
        let j_3 = index_tile_order[i_5]
        let (h_3, err_3) = hash_from_tile(tiles[j_3], data[j_3], x_2)
        if err_3 != nil {
            return (nil, fmt::errorf("bad math in tileHashReader %d %v: lost hash %v: %v", r.tree.n, indexes, x_2, err_3))
        }
        hashes[i_5] = h_3
    }
    return (hashes, nil)
}
