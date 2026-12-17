// Copyright 2019 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module tlog

import bytes
import fmt
import testing

struct TestTree {
    t: &testing::T,
    h: integer,
    n: int64,
    hashes: TestHashStorage,
}

function new_test_tree(t: &testing::T, height: integer) -> &TestTree {
    return &TestTree { t: t, h: height }
}

// Add appends a record with the given data to the tree.
export function (mutable tt: &TestTree).add(data: [byte]) {
    tt.t.helper()
    let (hashes, err) = stored_hashes(tt.n, data, tt.hashes)
    if err != nil {
        tt.t.fatal(err)
    }
    tt.hashes = tt.hashes.extend(hashes)
    tt.n += 1
}

export function (tt: &TestTree).tree() -> Tree {
    tt.t.helper()
    let (th, err) = tree_hash(tt.n, tt.hashes)
    if err != nil {
        tt.t.fatal(err)
    }
    return Tree { n: tt.n, hash: th }
}

export function (tt: &TestTree).height() -> integer {
    return tt.h
}

export function (tt: &TestTree).read_tiles(tiles: [Tile]) -> ([[byte]], Error) {
    let mutable out = ([[byte]])::with_length(tiles.length())
    for (i, tile) in tiles {
        let (data, err) = read_tile_data(tile, tt.hashes)
        if err != nil {
            return (nil, err)
        }
        out[i] = data
    }
    return (out, nil)
}

export function (tt: &TestTree).save_tiles(tiles: [Tile], data: [[byte]]) {
    tt.t.helper()
    if data.length() != tiles.length() {
        tt.t.errorf("SaveTiles: got %d data for %d tiles", data.length(), tiles.length())
        return
    }
    for (i, tile) in tiles {
        let (want, err) = read_tile_data(tile, tt.hashes)
        if err != nil {
            tt.t.errorf("SaveTiles(%v): %v", tile.path(), err)
            continue
        }
        if not bytes::equal(data[i], want) {
            tt.t.errorf("SaveTiles(%v): saved data does not match tree", tile.path())
        }
    }
}

// zeroIndex returns a TileReader that serves the same tiles as tr,
// except that the hash at the given stored index is replaced with an
// all-zeroes hash. If the index is not in the bottom row of its tile,
// the bottom-row hashes it is computed from are zeroed instead.
function zero_index(tr: TileReader, index: int64) -> TileReader {
    return &ZeroIndexReader { TileReader: tr, index: index }
}

struct ZeroIndexReader {
    export TileReader,
    index: int64,
}

export function (r: &ZeroIndexReader).read_tiles(tiles: [Tile]) -> ([[byte]], Error) {
    let (mutable data, err) = r.TileReader.read_tiles(tiles)
    if err != nil {
        return (nil, err)
    }
    let (t, start, end) = tile_for_index_1(r.height(), r.index)
    for (i, tile) in tiles {
        if (tile.h == t.h) and (tile.l == t.l) and (tile.n == t.n) and (end <= data[i].length()) {
            data[i] = bytes::clone(data[i])
            clear(data[i][start..<end])
        }
    }
    return (data, nil)
}

export function test_tile_hash_reader(t: &testing::T) {
    let tt = new_test_tree(t, 2)
    for _ in 0..<(100 as int64) {
        tt.add(fmt::appendf(nil, "leaf %d", tt.n))
        t.run(fmt::sprintf("N=%d", tt.n), function(t_1: &testing::T) {
            let th = tile_hash_reader(tt.tree(), tt)
            for i in 0..<stored_hash_index(0, tt.n) {
                let (hashes, mutable err) = th.read_hashes(([int64]) { i })
                if err != nil {
                    t_1.fatal(err)
                }
                if hashes.length() != 1 {
                    t_1.fatalf("ReadHashes(%d) = %d hashes, want 1", i, hashes.length())
                }
                if hashes[0] != tt.hashes[i] {
                    t_1.errorf("ReadHashes(%d) = %x, want %x", i, hashes[0], tt.hashes[i])
                }
            }
            let mutable indexes: [int64] = nil
            for j in 0..<stored_hash_index(0, tt.n) {
                indexes = indexes.appending(j)
            }
            let (all, mutable err_1) = th.read_hashes(indexes)
            if err_1 != nil {
                t_1.fatal(err_1)
            }
            if all.length() != tt.hashes.length() {
                t_1.fatalf("ReadHashes(%d) = %d hashes, want %d", tt.n, all.length(), tt.hashes.length())
            }
            for (j_1, h) in all {
                if h != tt.hashes[j_1] {
                    t_1.errorf("ReadHashes(%d)[%d] = %v, want %v", tt.n, j_1, h, tt.hashes[j_1])
                }
            }
            for i_1 in 0..<stored_hash_index(0, tt.n) {
                t_1.run(fmt::sprintf("tampered=%d", i_1), function(t_2: &testing::T) {
                    let thz = tile_hash_reader(tt.tree(), zero_index(tt, i_1))
                    let (hashes_1, mutable err_2) = thz.read_hashes(([int64]) { i_1 })
                    if err_2 == nil {
                        t_2.errorf("ReadHashes(%d) = %v, want error", i_1, hashes_1[0])
                    }
                    let (all_1, _tmp) = thz.read_hashes(indexes)
                    err_2 = _tmp
                    if err_2 == nil {
                        t_2.errorf("ReadHashes(%d) = %d hashes, want error", tt.n, all_1.length())
                    }
                })
            }
        })
    }
}

// FuzzParseTilePath tests that ParseTilePath never crashes
export function fuzz_parse_tile_path(f: &testing::F) {
    f.add("tile/4/0/001")
    f.add("tile/4/0/001.p/5")
    f.add("tile/3/5/x123/x456/078")
    f.add("tile/3/5/x123/x456/078.p/2")
    f.add("tile/1/0/x003/x057/500")
    f.add("tile/3/5/123/456/078")
    f.add("tile/3/-1/123/456/078")
    f.add("tile/1/data/x003/x057/500")
    f.fuzz(function(t: &testing::T, path: string) {
        parse_tile_path(path)
    })
}

export function test_new_tiles_for_size(t: &testing::T) {
    for tt in ([struct { old: int64, new: int64, want: integer }]) { struct { old: int64, new: int64, want: integer } { old: 1, new: 1, want: 0 }, struct { old: int64, new: int64, want: integer } { old: 100, new: 101, want: 1 }, struct { old: int64, new: int64, want: integer } { old: 1023, new: 1025, want: 3 }, struct { old: int64, new: int64, want: integer } { old: 1024, new: 1030, want: 1 }, struct { old: int64, new: int64, want: integer } { old: 1030, new: 2000, want: 1 }, struct { old: int64, new: int64, want: integer } { old: 1030, new: 10000, want: 10 }, struct { old: int64, new: int64, want: integer } { old: 49516517, new: 49516586, want: 3 } } {
        t.run(fmt::sprintf("%d-%d", tt.old, tt.new), function(t_1: &testing::T) {
            let tiles = new_tiles(10, tt.old, tt.new)
            {
                let got = tiles.length()
                if got != tt.want {
                    t_1.errorf("got %d, want %d", got, tt.want)
                    for tile in tiles {
                        t_1.logf("%+v", tile)
                    }
                }
            }
        })
    }
}
