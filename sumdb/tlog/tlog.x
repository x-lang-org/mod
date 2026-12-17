// Copyright 2019 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

// Package tlog implements a tamper-evident log
// used in the Go module go.sum database server.
//
// This package follows the design of Certificate Transparency (RFC 6962)
// and its proofs are compatible with that system.
// See TestCertificateTransparency.

module tlog

import crypto.sha256
import encoding.base64
import errors
import fmt
import math.bits

// A Hash is a hash identifying a log record or tree root.
export type Hash = [byte; HASH_SIZE]

// HashSize is the size of a Hash in bytes.
export const HASH_SIZE = 32

// String returns a base64 representation of the hash for printing.
export function (h: Hash).string() -> string {
    return base64::std_encoding.encode_to_string(h[..])
}

// MarshalJSON marshals the hash as a JSON string containing the base64-encoded hash.
export function (h: Hash).marshal_json() -> ([byte], Error) {
    return ((("\"" + h.string() + "\"") as [byte]), nil)
}

// UnmarshalJSON unmarshals a hash from a JSON string containing a base64-encoded hash.
export function (h: &Hash).unmarshal_json(data: [byte]) -> Error {
    if (data.length() != (1 + 44 + 1)) or (data[0] != '"') or (data[data.length() - 2] != '=') or (data[data.length() - 1] != '"') {
        return errors::new("cannot decode hash")
    }
    let tmp: Hash = ([byte; HASH_SIZE])::zero()
    let (n, err) = base64::raw_std_encoding.decode(tmp[..], data[1..<data.length() - 2])
    if (err != nil) or (n != HASH_SIZE) {
        return errors::new("cannot decode hash")
    }
    *h = tmp
    return nil
}

// ParseHash parses the base64-encoded string form of a hash.
export function parse_hash(s: string) -> (Hash, Error) {
    let (data, err) = base64::std_encoding.decode_string(s)
    if (err != nil) or (data.length() != HASH_SIZE) {
        return (Hash {}, fmt::errorf("malformed hash"))
    }
    let h: Hash = ([byte; HASH_SIZE])::zero()
    h[..].copy_from(data)
    return (h, nil)
}

// maxpow2 returns k, the maximum power of 2 smaller than n,
// as well as l = log₂ k (so k = 1<<l).
function maxpow2(n: int64) -> (int64, integer) {
    let mutable l: integer = 0
    _ = l
    l = 0
    while (1 << ((l + 1) as uint)) < n {
        l += 1
    }
    return (1 << (l as uint), l)
}

let zero_prefix = ([byte]) { 0x00 }

// RecordHash returns the content hash for the given record data.
export function record_hash(data: [byte]) -> Hash {
    let h = sha256::new()
    h.write(zero_prefix)
    h.write(data)
    let h1: Hash = ([byte; HASH_SIZE])::zero()
    h.sum(h1[..<0])
    return h1
}

// NodeHash returns the hash for an interior tree node with the given left and right hashes.
export function node_hash(left: Hash, right: Hash) -> Hash {
    let mutable buf: [byte; 1 + HASH_SIZE + HASH_SIZE] = ([byte; 1 + HASH_SIZE + HASH_SIZE])::zero()
    buf[0] = 0x01
    buf[1..].copy_from(left[..])
    buf[1 + HASH_SIZE..].copy_from(right[..])
    return sha256::sum256(buf[..])
}

// StoredHashIndex maps the tree coordinates (level, n)
// to a dense linear ordering that can be used for hash storage.
// Hash storage implementations that store hashes in sequential
// storage can use this function to compute where to read or write
// a given hash.
export function stored_hash_index(level: integer, mutable n: int64) -> int64 {
    {
        let mutable l = level
        while l > 0 {
            n = (2 * n) + 1
            l -= 1
        }
    }
    let mutable i = (0 as int64)
    while n > 0 {
        i += n
        n >>= 1
    }
    return i + (level as int64)
}

// SplitStoredHashIndex is the inverse of [StoredHashIndex].
// That is, SplitStoredHashIndex(StoredHashIndex(level, n)) == level, n.
export function split_stored_hash_index(index: int64) -> (integer, int64) {
    let mutable level: integer = 0
    _ = level
    let mutable n: int64 = 0
    _ = n
    n = index / 2
    let mutable index_n = stored_hash_index(0, n)
    if index_n > index {
        panic("bad math")
    }
    loop {
        let x = index_n + 1 + (bits::trailing_zeros64(((n + 1) as uint64)) as int64)
        if x > index {
            break
        }
        n += 1
        index_n = x
    }
    level = ((index - index_n) as integer)
    return (level, n >> (level as uint))
}

// StoredHashCount returns the number of stored hashes
// that are expected for a tree with n records.
export function stored_hash_count(n: int64) -> int64 {
    if n == 0 {
        return 0
    }
    let mutable num_hash = stored_hash_index(0, n - 1) + 1
    {
        let mutable i = ((n - 1) as uint64)
        while (i & 1) != 0 {
            num_hash += 1
            i >>= 1
        }
    }
    return num_hash
}

// StoredHashes returns the hashes that must be stored when writing
// record n with the given data. The hashes should be stored starting
// at StoredHashIndex(0, n). The result will have at most 1 + log₂ n hashes,
// but it will average just under two per call for a sequence of calls for n=1..k.
//
// StoredHashes may read up to log n earlier hashes from r
// in order to compute hashes for completed subtrees.
export function stored_hashes(n: int64, data: [byte], r: HashReader) -> ([Hash], Error) {
    return stored_hashes_for_record_hash(n, record_hash(data), r)
}

// StoredHashesForRecordHash is like [StoredHashes] but takes
// as its second argument RecordHash(data) instead of data itself.
export function stored_hashes_for_record_hash(n: int64, mutable h: Hash, r: HashReader) -> ([Hash], Error) {
    let mutable hashes = ([Hash]) { h }
    let m = (bits::trailing_zeros64(((n + 1) as uint64)) as integer)
    let mutable indexes = ([int64])::with_length(m)
    for i in 0..<m {
        indexes[m - 1 - i] = stored_hash_index(i, (n >> (i as uint)) - 1)
    }
    let (old, err) = r.read_hashes(indexes)
    if err != nil {
        return (nil, err)
    }
    if old.length() != indexes.length() {
        return (nil, fmt::errorf("tlog: ReadHashes(%d indexes) = %d hashes", indexes.length(), old.length()))
    }
    for i_1 in 0..<m {
        h = node_hash(old[m - 1 - i_1], h)
        hashes = hashes.appending(h)
    }
    return (hashes, nil)
}

// A HashReader can read hashes for nodes in the log's tree structure.
export interface HashReader {
    function read_hashes(indexes: [int64]) -> ([Hash], Error)
}

// A HashReaderFunc is a function implementing [HashReader].
export type HashReaderFunc = ([int64]) -> ([Hash], Error)

export function (f: HashReaderFunc).read_hashes(indexes: [int64]) -> ([Hash], Error) {
    return f(indexes)
}

// emptyHash is the hash of the empty tree, per RFC 6962, Section 2.1.
// It is the hash of the empty string.
let empty_hash = Hash { 0xe3, 0xb0, 0xc4, 0x42, 0x98, 0xfc, 0x1c, 0x14, 0x9a, 0xfb, 0xf4, 0xc8, 0x99, 0x6f, 0xb9, 0x24, 0x27, 0xae, 0x41, 0xe4, 0x64, 0x9b, 0x93, 0x4c, 0xa4, 0x95, 0x99, 0x1b, 0x78, 0x52, 0xb8, 0x55 }

// TreeHash computes the hash for the root of the tree with n records,
// using the HashReader to obtain previously stored hashes
// (those returned by StoredHashes during the writes of those n records).
// TreeHash makes a single call to ReadHashes requesting at most 1 + log₂ n hashes.
export function tree_hash(n: int64, r: HashReader) -> (Hash, Error) {
    if n == 0 {
        return (empty_hash, nil)
    }
    let indexes = sub_tree_index(0, n, nil)
    let (mutable hashes, err) = r.read_hashes(indexes)
    if err != nil {
        return (Hash {}, err)
    }
    if hashes.length() != indexes.length() {
        return (Hash {}, fmt::errorf("tlog: ReadHashes(%d indexes) = %d hashes", indexes.length(), hashes.length()))
    }
    let (hash, _tmp) = sub_tree_hash(0, n, hashes)
    hashes = _tmp
    if hashes.length() != 0 {
        panic("tlog: bad index math in TreeHash")
    }
    return (hash, nil)
}

// subTreeIndex returns the storage indexes needed to compute
// the hash for the subtree containing records [lo, hi),
// appending them to need and returning the result.
// See https://tools.ietf.org/html/rfc6962#section-2.1
function sub_tree_index(mutable lo: int64, hi: int64, mutable need: [int64]) -> [int64] {
    while lo < hi {
        let (k, level) = maxpow2((hi - lo) + 1)
        if (lo & (k - 1)) != 0 {
            panic("tlog: bad math in subTreeIndex")
        }
        need = need.appending(stored_hash_index(level, lo >> (level as uint)))
        lo += k
    }
    return need
}

// subTreeHash computes the hash for the subtree containing records [lo, hi),
// assuming that hashes are the hashes corresponding to the indexes
// returned by subTreeIndex(lo, hi).
// It returns any leftover hashes.
function sub_tree_hash(mutable lo: int64, hi: int64, hashes: [Hash]) -> (Hash, [Hash]) {
    let mutable num_tree = 0
    while lo < hi {
        let (k, _) = maxpow2((hi - lo) + 1)
        if ((lo & (k - 1)) != 0) or (lo >= hi) {
            panic("tlog: bad math in subTreeHash")
        }
        num_tree += 1
        lo += k
    }
    if hashes.length() < num_tree {
        panic("tlog: bad index math in subTreeHash")
    }
    let mutable h = hashes[num_tree - 1]
    {
        let mutable i = num_tree - 2
        while i >= 0 {
            h = node_hash(hashes[i], h)
            i -= 1
        }
    }
    return (h, hashes[num_tree..])
}

// A RecordProof is a verifiable proof that a particular log root contains a particular record.
// RFC 6962 calls this a “Merkle audit path.”
export type RecordProof = [Hash]

// ProveRecord returns the proof that the tree of size t contains the record with index n.
export function prove_record(t: int64, n: int64, r: HashReader) -> (RecordProof, Error) {
    if (t < 0) or (n < 0) or (n >= t) {
        return (nil, fmt::errorf("tlog: invalid inputs in ProveRecord"))
    }
    let indexes = leaf_proof_index(0, t, n, nil)
    if indexes.length() == 0 {
        return (RecordProof::with_length(0), nil)
    }
    let (mutable hashes, err) = r.read_hashes(indexes)
    if err != nil {
        return (nil, err)
    }
    if hashes.length() != indexes.length() {
        return (nil, fmt::errorf("tlog: ReadHashes(%d indexes) = %d hashes", indexes.length(), hashes.length()))
    }
    let (p, _tmp) = leaf_proof(0, t, n, hashes)
    hashes = _tmp
    if hashes.length() != 0 {
        panic("tlog: bad index math in ProveRecord")
    }
    return (p, nil)
}

// leafProofIndex builds the list of indexes needed to construct the proof
// that leaf n is contained in the subtree with leaves [lo, hi).
// It appends those indexes to need and returns the result.
// See https://tools.ietf.org/html/rfc6962#section-2.1.1
function leaf_proof_index(lo: int64, hi: int64, n: int64, mutable need: [int64]) -> [int64] {
    if not ((lo <= n) and (n < hi)) {
        panic("tlog: bad math in leafProofIndex")
    }
    if (lo + 1) == hi {
        return need
    }
    {
        let (k, _) = maxpow2(hi - lo)
        if n < (lo + k) {
            need = leaf_proof_index(lo, lo + k, n, need)
            need = sub_tree_index(lo + k, hi, need)
        } else {
            need = sub_tree_index(lo, lo + k, need)
            need = leaf_proof_index(lo + k, hi, n, need)
        }
    }
    return need
}

// leafProof constructs the proof that leaf n is contained in the subtree with leaves [lo, hi).
// It returns any leftover hashes as well.
// See https://tools.ietf.org/html/rfc6962#section-2.1.1
function leaf_proof(lo: int64, hi: int64, n: int64, mutable hashes: [Hash]) -> (RecordProof, [Hash]) {
    if not ((lo <= n) and (n < hi)) {
        panic("tlog: bad math in leafProof")
    }
    if (lo + 1) == hi {
        return (RecordProof::with_length(0), hashes)
    }
    let mutable p: RecordProof = nil
    let mutable th: Hash = ([byte; HASH_SIZE])::zero()
    {
        let (k, _) = maxpow2(hi - lo)
        if n < (lo + k) {
            (p, hashes) = leaf_proof(lo, lo + k, n, hashes)
            (th, hashes) = sub_tree_hash(lo + k, hi, hashes)
        } else {
            (th, hashes) = sub_tree_hash(lo, lo + k, hashes)
            (p, hashes) = leaf_proof(lo + k, hi, n, hashes)
        }
    }
    return (p.appending(th), hashes)
}

let err_proof_failed = errors::new("invalid transparency proof")

// CheckRecord verifies that p is a valid proof that the tree of size t
// with hash th has an n'th record with hash h.
export function check_record(p: RecordProof, t: int64, th: Hash, n: int64, h: Hash) -> Error {
    if (t < 0) or (n < 0) or (n >= t) {
        return fmt::errorf("tlog: invalid inputs in CheckRecord")
    }
    let (th2, err) = run_record_proof(p, 0, t, n, h)
    if err != nil {
        return err
    }
    if th2 == th {
        return nil
    }
    return err_proof_failed
}

// runRecordProof runs the proof p that leaf n is contained in the subtree with leaves [lo, hi).
// Running the proof means constructing and returning the implied hash of that
// subtree.
function run_record_proof(p: RecordProof, lo: int64, hi: int64, n: int64, leaf_hash: Hash) -> (Hash, Error) {
    if not ((lo <= n) and (n < hi)) {
        panic("tlog: bad math in runRecordProof")
    }
    if (lo + 1) == hi {
        if p.length() != 0 {
            return (Hash {}, err_proof_failed)
        }
        return (leaf_hash, nil)
    }
    if p.length() == 0 {
        return (Hash {}, err_proof_failed)
    }
    let (k, _) = maxpow2(hi - lo)
    if n < (lo + k) {
        let (th, err) = run_record_proof(p[..<p.length() - 1], lo, lo + k, n, leaf_hash)
        if err != nil {
            return (Hash {}, err)
        }
        return (node_hash(th, p[p.length() - 1]), nil)
    } else {
        let (th_1, err_1) = run_record_proof(p[..<p.length() - 1], lo + k, hi, n, leaf_hash)
        if err_1 != nil {
            return (Hash {}, err_1)
        }
        return (node_hash(p[p.length() - 1], th_1), nil)
    }
}

// A TreeProof is a verifiable proof that a particular log tree contains
// as a prefix all records present in an earlier tree.
// RFC 6962 calls this a “Merkle consistency proof.”
export type TreeProof = [Hash]

// ProveTree returns the proof that the tree of size t contains
// as a prefix all the records from the tree of smaller size n.
export function prove_tree(t: int64, n: int64, h: HashReader) -> (TreeProof, Error) {
    if (t < 1) or (n < 1) or (n > t) {
        return (nil, fmt::errorf("tlog: invalid inputs in ProveTree"))
    }
    let indexes = tree_proof_index(0, t, n, nil)
    if indexes.length() == 0 {
        return (TreeProof::with_length(0), nil)
    }
    let (mutable hashes, err) = h.read_hashes(indexes)
    if err != nil {
        return (nil, err)
    }
    if hashes.length() != indexes.length() {
        return (nil, fmt::errorf("tlog: ReadHashes(%d indexes) = %d hashes", indexes.length(), hashes.length()))
    }
    let (p, _tmp) = tree_proof(0, t, n, hashes)
    hashes = _tmp
    if hashes.length() != 0 {
        panic("tlog: bad index math in ProveTree")
    }
    return (p, nil)
}

// treeProofIndex builds the list of indexes needed to construct
// the sub-proof related to the subtree containing records [lo, hi).
// See https://tools.ietf.org/html/rfc6962#section-2.1.2.
function tree_proof_index(lo: int64, hi: int64, n: int64, mutable need: [int64]) -> [int64] {
    if not ((lo < n) and (n <= hi)) {
        panic("tlog: bad math in treeProofIndex")
    }
    if n == hi {
        if lo == 0 {
            return need
        }
        return sub_tree_index(lo, hi, need)
    }
    {
        let (k, _) = maxpow2(hi - lo)
        if n <= (lo + k) {
            need = tree_proof_index(lo, lo + k, n, need)
            need = sub_tree_index(lo + k, hi, need)
        } else {
            need = sub_tree_index(lo, lo + k, need)
            need = tree_proof_index(lo + k, hi, n, need)
        }
    }
    return need
}

// treeProof constructs the sub-proof related to the subtree containing records [lo, hi).
// It returns any leftover hashes as well.
// See https://tools.ietf.org/html/rfc6962#section-2.1.2.
function tree_proof(lo: int64, hi: int64, n: int64, mutable hashes: [Hash]) -> (TreeProof, [Hash]) {
    if not ((lo < n) and (n <= hi)) {
        panic("tlog: bad math in treeProof")
    }
    if n == hi {
        if lo == 0 {
            return (TreeProof::with_length(0), hashes)
        }
        let (mutable th, mutable hashes_1) = sub_tree_hash(lo, hi, hashes)
        return (TreeProof { th }, hashes_1)
    }
    let mutable p: TreeProof = nil
    let mutable th_1: Hash = ([byte; HASH_SIZE])::zero()
    {
        let (k, _) = maxpow2(hi - lo)
        if n <= (lo + k) {
            (p, hashes) = tree_proof(lo, lo + k, n, hashes)
            (th_1, hashes) = sub_tree_hash(lo + k, hi, hashes)
        } else {
            (th_1, hashes) = sub_tree_hash(lo, lo + k, hashes)
            (p, hashes) = tree_proof(lo + k, hi, n, hashes)
        }
    }
    return (p.appending(th_1), hashes)
}

// CheckTree verifies that p is a valid proof that the tree of size t with hash th
// contains as a prefix the tree of size n with hash h.
export function check_tree(p: TreeProof, t: int64, th: Hash, n: int64, h: Hash) -> Error {
    if (t < 1) or (n < 1) or (n > t) {
        return fmt::errorf("tlog: invalid inputs in CheckTree")
    }
    let (h2, th2, err) = run_tree_proof(p, 0, t, n, h)
    if err != nil {
        return err
    }
    if (th2 == th) and (h2 == h) {
        return nil
    }
    return err_proof_failed
}

// runTreeProof runs the sub-proof p related to the subtree containing records [lo, hi),
// where old is the hash of the old tree with n records.
// Running the proof means constructing and returning the implied hashes of that
// subtree in both the old and new tree.
function run_tree_proof(p: TreeProof, lo: int64, hi: int64, n: int64, old: Hash) -> (Hash, Hash, Error) {
    if not ((lo < n) and (n <= hi)) {
        panic("tlog: bad math in runTreeProof")
    }
    if n == hi {
        if lo == 0 {
            if p.length() != 0 {
                return (Hash {}, Hash {}, err_proof_failed)
            }
            return (old, old, nil)
        }
        if p.length() != 1 {
            return (Hash {}, Hash {}, err_proof_failed)
        }
        return (p[0], p[0], nil)
    }
    if p.length() == 0 {
        return (Hash {}, Hash {}, err_proof_failed)
    }
    let (k, _) = maxpow2(hi - lo)
    if n <= (lo + k) {
        let (oh, th, err) = run_tree_proof(p[..<p.length() - 1], lo, lo + k, n, old)
        if err != nil {
            return (Hash {}, Hash {}, err)
        }
        return (oh, node_hash(th, p[p.length() - 1]), nil)
    } else {
        let (oh_1, th_1, err_1) = run_tree_proof(p[..<p.length() - 1], lo + k, hi, n, old)
        if err_1 != nil {
            return (Hash {}, Hash {}, err_1)
        }
        return (node_hash(p[p.length() - 1], oh_1), node_hash(p[p.length() - 1], th_1), nil)
    }
}
