// Copyright 2019 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module tlog

import bytes
import crypto.sha256
import fmt
import testing

type TestHashStorage = [Hash]

export function (t: TestHashStorage).read_hash(level: integer, n: int64) -> (Hash, Error) {
    return (t[stored_hash_index(level, n)], nil)
}

export function (t: TestHashStorage).read_hashes(index: [int64]) -> ([Hash], Error) {
    {
        let mutable i = 1
        while i < index.length() {
            if index[i - 1] >= index[i] {
                panic("indexes out of order")
            }
            i += 1
        }
    }
    let mutable out = ([Hash])::with_length(index.length())
    for (i_1, x) in index {
        out[i_1] = t[x]
    }
    return (out, nil)
}

struct TestTilesStorage {
    unsaved: integer,
    m: {Tile: [byte]},
}

export function (t: TestTilesStorage).height() -> integer {
    return 2
}

export function (mutable t: &TestTilesStorage).save_tiles(tiles: [Tile], data: [[byte]]) {
    t.unsaved -= tiles.length()
}

export function (mutable t: &TestTilesStorage).read_tiles(tiles: [Tile]) -> ([[byte]], Error) {
    let mutable out = ([[byte]])::with_length(tiles.length())
    for (i, tile) in tiles {
        out[i] = t.m[tile]
    }
    t.unsaved += tiles.length()
    return (out, nil)
}

export function test_tree(t: &testing::T) {
    let mutable trees: [Hash] = nil
    let mutable leafhashes: [Hash] = nil
    let mutable storage: TestHashStorage = nil
    let mutable tiles = ({Tile: [byte]})::new()
    const TEST_H = 2
    for i in 0..<(100 as int64) {
        let data = fmt::appendf(nil, "leaf %d", i)
        let (hashes, mutable err) = stored_hashes(i, data, storage)
        if err != nil {
            t.fatal(err)
        }
        leafhashes = leafhashes.appending(record_hash(data))
        let old_storage = storage.length()
        storage = storage.extend(hashes)
        {
            let count = stored_hash_count(i + 1)
            if count != (storage.length() as int64) {
                t.errorf("StoredHashCount(%d) = %d, have %d StoredHashes", i + 1, count, storage.length())
            }
        }
        let (th, _tmp) = tree_hash(i + 1, storage)
        err = _tmp
        if err != nil {
            t.fatal(err)
        }
        for tile in new_tiles(TEST_H, i, i + 1) {
            let (data_1, mutable err_1) = read_tile_data(tile, storage)
            if err_1 != nil {
                t.fatal(err_1)
            }
            let old = Tile { h: tile.h, l: tile.l, n: tile.n, w: tile.w - 1 }
            let old_data = tiles[old]
            if (old_data.length() != (data_1.length() - HASH_SIZE)) or not bytes::equal(old_data, data_1[..<old_data.length()]) {
                t.fatalf("tile %v not extending earlier tile %v", tile.path(), old.path())
            }
            tiles[tile] = data_1
        }
        for tile_1 in new_tiles(TEST_H, 0, i + 1) {
            let (data_2, mutable err_2) = read_tile_data(tile_1, storage)
            if err_2 != nil {
                t.fatal(err_2)
            }
            if not bytes::equal(tiles[tile_1], data_2) {
                t.fatalf("mismatch at %+v", tile_1)
            }
        }
        for tile_2 in new_tiles(TEST_H, i / 2, i + 1) {
            let (data_3, mutable err_3) = read_tile_data(tile_2, storage)
            if err_3 != nil {
                t.fatal(err_3)
            }
            if not bytes::equal(tiles[tile_2], data_3) {
                t.fatalf("mismatch at %+v", tile_2)
            }
        }
        {
            let mutable j = old_storage
            while j < storage.length() {
                let tile_3 = tile_for_index(TEST_H, (j as int64))
                let (data_4, ok) = tiles[tile_3]
                if not ok {
                    t.log(new_tiles(TEST_H, 0, i + 1))
                    t.fatalf("TileForIndex(%d, %d) = %v, not yet stored (i=%d, stored %d)", TEST_H, j, tile_3.path(), i, storage.length())
                    j += 1
                    continue
                }
                let (h, mutable err_4) = hash_from_tile(tile_3, data_4, (j as int64))
                if err_4 != nil {
                    t.fatal(err_4)
                }
                if h != storage[j] {
                    t.errorf("HashFromTile(%v, %d) = %v, want %v", tile_3.path(), (j as int64), h, storage[j])
                }
                j += 1
            }
        }
        trees = trees.appending(th)
        {
            let mutable j_1 = (0 as int64)
            while j_1 <= i {
                let (mutable p, mutable err_5) = prove_record(i + 1, j_1, storage)
                if err_5 != nil {
                    t.fatalf("ProveRecord(%d, %d): %v", i + 1, j_1, err_5)
                }
                {
                    let mutable err_6 = check_record(p, i + 1, th, j_1, leafhashes[j_1])
                    if err_6 != nil {
                        t.fatalf("CheckRecord(%d, %d): %v", i + 1, j_1, err_6)
                    }
                }
                for k in 0..<p.length() {
                    p[k][0] ^= 1
                    {
                        let mutable err_7 = check_record(p, i + 1, th, j_1, leafhashes[j_1])
                        if err_7 == nil {
                            t.fatalf("CheckRecord(%d, %d) succeeded with corrupt proof hash #%d!", i + 1, j_1, k)
                        }
                    }
                    p[k][0] ^= 1
                }
                j_1 += 1
            }
        }
        let mutable storage_1 = &TestTilesStorage { m: tiles }
        let thr = tile_hash_reader(Tree { n: i + 1, hash: th }, storage_1)
        {
            let mutable j_2 = (0 as int64)
            while j_2 <= i {
                let (h_1, mutable err_8) = thr.read_hashes(([int64]) { stored_hash_index(0, j_2) })
                if err_8 != nil {
                    t.fatalf("TileHashReader(%d).ReadHashes(%d): %v", i + 1, j_2, err_8)
                }
                if h_1[0] != leafhashes[j_2] {
                    t.fatalf("TileHashReader(%d).ReadHashes(%d) returned wrong hash", i + 1, j_2)
                }
                let (mutable p_1, _tmp_1) = prove_record(i + 1, j_2, thr)
                err_8 = _tmp_1
                if err_8 != nil {
                    t.fatalf("ProveRecord(%d, %d, TileHashReader(%d)): %v", i + 1, j_2, i + 1, err_8)
                }
                {
                    let mutable err_9 = check_record(p_1, i + 1, th, j_2, leafhashes[j_2])
                    if err_9 != nil {
                        t.fatalf("CheckRecord(%d, %d, TileHashReader(%d)): %v", i + 1, j_2, i + 1, err_9)
                    }
                }
                j_2 += 1
            }
        }
        if storage_1.unsaved != 0 {
            t.fatalf("TileHashReader(%d) did not save %d tiles", i + 1, storage_1.unsaved)
        }
        {
            let (_, mutable err_10) = thr.read_hashes(([int64]) { (i + 1) * 2 })
            if err_10 == nil {
                t.fatalf("TileHashReader(%d).ReadHashes(%d) for index not in tree <nil>, want err", i, i + 1)
            }
        }
        if storage_1.unsaved != 0 {
            t.fatalf("TileHashReader(%d) did not save %d tiles", i + 1, storage_1.unsaved)
        }
        {
            let mutable j_3 = (0 as int64)
            while j_3 <= i {
                let (h_2, mutable err_11) = tree_hash(j_3 + 1, thr)
                if err_11 != nil {
                    t.fatalf("TreeHash(%d, TileHashReader(%d)): %v", j_3, i + 1, err_11)
                }
                if h_2 != trees[j_3] {
                    t.fatalf("TreeHash(%d, TileHashReader(%d)) = %x, want %x (%v)", j_3, i + 1, h_2[..], trees[j_3][..], trees[j_3])
                }
                let (mutable p_2, _tmp_2) = prove_tree(i + 1, j_3 + 1, thr)
                err_11 = _tmp_2
                if err_11 != nil {
                    t.fatalf("ProveTree(%d, %d): %v", i + 1, j_3 + 1, err_11)
                }
                {
                    let mutable err_12 = check_tree(p_2, i + 1, th, j_3 + 1, trees[j_3])
                    if err_12 != nil {
                        t.fatalf("CheckTree(%d, %d): %v [%v]", i + 1, j_3 + 1, err_12, p_2)
                    }
                }
                for k_1 in 0..<p_2.length() {
                    p_2[k_1][0] ^= 1
                    {
                        let mutable err_13 = check_tree(p_2, i + 1, th, j_3 + 1, trees[j_3])
                        if err_13 == nil {
                            t.fatalf("CheckTree(%d, %d) succeeded with corrupt proof hash #%d!", i + 1, j_3 + 1, k_1)
                        }
                    }
                    p_2[k_1][0] ^= 1
                }
                j_3 += 1
            }
        }
        if storage_1.unsaved != 0 {
            t.fatalf("TileHashReader(%d) did not save %d tiles", i + 1, storage_1.unsaved)
        }
    }
}

export function test_split_stored_hash_index(t: &testing::T) {
    for l in 0..<10 {
        for n in 0..<(100 as int64) {
            let x = stored_hash_index(l, n)
            let (l1, n1) = split_stored_hash_index(x)
            if (l1 != l) or (n1 != n) {
                t.fatalf("StoredHashIndex(%d, %d) = %d, but SplitStoredHashIndex(%d) = %d, %d", l, n, x, x, l1, n1)
            }
        }
    }
}

// TODO(rsc): Test invalid paths too, like "tile/3/5/123/456/078".
let tile_paths = ([struct { path: string, tile: Tile }]) { struct { path: string, tile: Tile } { path: "tile/4/0/001", tile: Tile { h: 4, l: 0, n: 1, w: 16 } }, struct { path: string, tile: Tile } { path: "tile/4/0/001.p/5", tile: Tile { h: 4, l: 0, n: 1, w: 5 } }, struct { path: string, tile: Tile } { path: "tile/3/5/x123/x456/078", tile: Tile { h: 3, l: 5, n: 123456078, w: 8 } }, struct { path: string, tile: Tile } { path: "tile/3/5/x123/x456/078.p/2", tile: Tile { h: 3, l: 5, n: 123456078, w: 2 } }, struct { path: string, tile: Tile } { path: "tile/1/0/x003/x057/500", tile: Tile { h: 1, l: 0, n: 3057500, w: 2 } }, struct { path: string, tile: Tile } { path: "tile/3/5/123/456/078", tile: Tile {} }, struct { path: string, tile: Tile } { path: "tile/3/-1/123/456/078", tile: Tile {} }, struct { path: string, tile: Tile } { path: "tile/1/data/x003/x057/500", tile: Tile { h: 1, l: -1, n: 3057500, w: 2 } } }

export function test_tile_path(t: &testing::T) {
    for tt in tile_paths {
        if tt.tile.h > 0 {
            let p = tt.tile.path()
            if p != tt.path {
                t.errorf("%+v.Path() = %q, want %q", tt.tile, p, tt.path)
            }
        }
        let (tile, err) = parse_tile_path(tt.path)
        if err != nil {
            if tt.tile.h == 0 {
                continue
            }
            t.errorf("ParseTilePath(%q): %v", tt.path, err)
        } else if tile != tt.tile {
            if tt.tile.h == 0 {
                t.errorf("ParseTilePath(%q): expected error, got %+v", tt.path, tt.tile)
                continue
            }
            t.errorf("ParseTilePath(%q) = %+v, want %+v", tt.path, tile, tt.tile)
        }
    }
}

export function test_empty_tree(t: &testing::T) {
    let (h, err) = tree_hash(0, nil)
    if err != nil {
        t.fatal(err)
    }
    if h != sha256::sum256(nil) {
        t.fatalf("TreeHash(0) = %x, want SHA-256('')", h)
    }
}
