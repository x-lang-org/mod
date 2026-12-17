// Copyright 2026 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

//x:build go1.27 && !fips140v1.0

// The implementation is adapted from filippo.io/torchwood v0.10.0.

module note

import crypto.mldsa
import crypto.sha256
import encoding.base64
import encoding.binary
import errors
import fmt
import io
import math
import strconv
import strings
import time
import "golang.org/x/mod/sumdb/tlog"

function mldsa44_verify(name: string, key: [byte]) -> ((msg: [byte], sig: [byte]) -> boolean, Error) {
    let (pub, err) = mldsa::new_public_key(mldsa::mldsa44(), key)
    if err != nil {
        return (nil, err_verifier_id)
    }
    return (function(msg: [byte], mutable sig: [byte]) -> boolean {
        if sig.length() != (8 + mldsa::MLDSA44_SIGNATURE_SIZE) {
            return false
        }
        let t = binary::big_endian.uint64(sig)
        if t > math::MAX_INT64 {
            return false
        }
        sig = sig[8..]
        let (m, err_1) = format_subtree_v1(name, t, msg)
        if err_1 != nil {
            return false
        }
        return mldsa::verify(pub, m, sig, nil) == nil
    }, nil)
}

function mldsa44_sign(name: string, key: [byte]) -> ([byte], (msg: [byte]) -> ([byte], Error), Error) {
    let (priv, mutable err) = mldsa::new_private_key(mldsa::mldsa44(), key)
    if err != nil {
        return (nil, nil, err_signer_id)
    }
    let pubkey = ([byte]) { ALG_MLDSA44 }.extend(priv.public_key().bytes())
    let sign_1 = function(msg: [byte]) -> ([byte], Error) {
        let t = (time::now().unix() as uint64)
        let (m, mutable err_1) = format_subtree_v1(name, t, msg)
        if err_1 != nil {
            return (nil, err_1)
        }
        let (s, _tmp) = priv.sign(nil, m, nil)
        err_1 = _tmp
        if err_1 != nil {
            return (nil, err_1)
        }
        let mutable sig = ([byte])::with_capacity(8 + mldsa::MLDSA44_SIGNATURE_SIZE)
        sig = binary::big_endian.append_uint64(sig, t)
        sig = sig.extend(s)
        return (sig, nil)
    }
    return (pubkey, sign_1, nil)
}

function format_subtree_v1(name: string, t: uint64, msg: [byte]) -> ([byte], Error) {
    let (c, err) = parse_checkpoint((msg as string))
    if err != nil {
        return (nil, fmt::errorf("message being signed is not a valid checkpoint: %w", err))
    }
    if c.extension != "" {
        return (nil, errors::new("ML-DSA cosignatures do not support checkpoints with extension lines"))
    }
    if (msg as string) != c.string() {
        return (nil, errors::new("message being signed does not match parsed checkpoint"))
    }
    return subtree_cosigned_message(name, t, c.origin, 0, c.n, c.hash)
}

// emptyHash is the hash of the empty tree and of empty subtrees, per
// RFC 6962, Section 2.1. It is the hash of the empty string.
let empty_hash = (sha256::sum256(nil) as tlog::Hash)

function subtree_cosigned_message(name: string, t: uint64, origin: string, start: int64, end: int64, hash: tlog::Hash) -> ([byte], Error) {
    if (name.length() == 0) or (name.length() > 255) {
        return (nil, errors::new("cosigner name must be 1-255 bytes"))
    }
    if t > math::MAX_INT64 {
        return (nil, errors::new("timestamp is too large"))
    }
    if (t != 0) and (start != 0) {
        return (nil, errors::new("timestamp must be zero for non-root subtrees"))
    }
    if (origin.length() == 0) or (origin.length() > 255) {
        return (nil, errors::new("log origin must be 1-255 bytes"))
    }
    if (start == end) and (hash != empty_hash) {
        return (nil, errors::new("the hash of an empty subtree must be the hash of the empty string"))
    }
    let mutable b = ([byte])::with_capacity(12 + 1 + name.length() + 8 + 1 + origin.length() + 8 + 8 + tlog::HASH_SIZE)
    b = b.extend("subtree/v1\n\x00")
    b = b.appending((name.length() as byte))
    b = b.extend(name)
    b = binary::big_endian.append_uint64(b, t)
    b = b.appending((origin.length() as byte))
    b = b.extend(origin)
    b = binary::big_endian.append_uint64(b, (start as uint64))
    b = binary::big_endian.append_uint64(b, (end as uint64))
    b = b.extend(hash[..])
    return (b, nil)
}

const MAX_CHECKPOINT_SIZE = 1e6

// A checkpoint is a tree head to be formatted according to c2sp.org/tlog-checkpoint.
//
// A checkpoint looks like this:
//
//	example.com/origin
//	923748
//	nND/nri/U0xuHUrYSy0HtMeal2vzD9V4k/BO79C+QeI=
//
// It can be followed by extra extension lines.
struct Checkpoint {
    origin: string,
    export tlog::Tree,
    extension: string,
}

// parseCheckpoint parses a c2sp.org/tlog-checkpoint payload without signatures.
function parse_checkpoint(text: string) -> (Checkpoint, Error) {
    if (strings::count(text, "\n") < 3) or (text.length() > MAX_CHECKPOINT_SIZE) {
        return (Checkpoint {}, errors::new("malformed checkpoint"))
    }
    if not strings::has_suffix(text, "\n") {
        return (Checkpoint {}, errors::new("malformed checkpoint"))
    }
    let lines = strings::split_n(text, "\n", 4)
    let (n, mutable err) = strconv::parse_int(lines[1], 10, 64)
    if (err != nil) or (n < 0) or (lines[1] != strconv::format_int(n, 10)) {
        return (Checkpoint {}, errors::new("malformed checkpoint"))
    }
    let (h, _tmp) = base64::std_encoding.decode_string(lines[2])
    err = _tmp
    if (err != nil) or (h.length() != tlog::HASH_SIZE) {
        return (Checkpoint {}, errors::new("malformed checkpoint"))
    }
    let mutable rest = lines[3]
    while rest != "" {
        let (before, after, found) = strings::cut(rest, "\n")
        if (before == "") or not found {
            return (Checkpoint {}, errors::new("malformed checkpoint"))
        }
        rest = after
    }
    let hash: tlog::Hash = tlog::Hash::zero()
    hash[..].copy_from(h)
    return (Checkpoint { origin: lines[0], Tree: tlog::Tree { n: n, hash: hash }, extension: lines[3] }, nil)
}

export function (c: Checkpoint).string() -> string {
    return fmt::sprintf("%s\n%d\n%s\n%s", c.origin, c.n, base64::std_encoding.encode_to_string(c.hash[..]), c.extension)
}

// generateMLDSA44Key generates an ML-DSA-44 signer and verifier key pair for a named server.
function generate_mldsa44_key(rand: io::Reader, name: string) -> (string, string, Error) {
    let mutable skey: string = ""
    _ = skey
    let mutable vkey: string = ""
    _ = vkey
    let mutable err: Error = nil
    _ = err
    let seed = ([byte])::with_length(mldsa::PRIVATE_KEY_SIZE)
    {
        let (_, mutable err_1) = io::read_full(rand, seed)
        if err_1 != nil {
            return ("", "", err_1)
        }
    }
    let (priv, _tmp) = mldsa::new_private_key(mldsa::mldsa44(), seed)
    err = _tmp
    if err != nil {
        return ("", "", err)
    }
    let pubkey = ([byte]) { ALG_MLDSA44 }.extend(priv.public_key().bytes())
    let privkey = ([byte]) { ALG_MLDSA44 }.extend(seed)
    let h = key_hash(name, pubkey)
    skey = fmt::sprintf("PRIVATE+KEY+%s+%08x+%s", name, h, base64::std_encoding.encode_to_string(privkey))
    vkey = fmt::sprintf("%s+%08x+%s", name, h, base64::std_encoding.encode_to_string(pubkey))
    return (skey, vkey, nil)
}

// newMLDSA44VerifierKey returns an encoded verifier key using the given name
// and ML-DSA-44 public key.
function new_mldsa44_verifier_key(name: string, key: &mldsa::PublicKey) -> (string, Error) {
    if (key == nil) or (key.parameters() != mldsa::mldsa44()) {
        return ("", fmt::errorf("invalid ML-DSA-44 public key"))
    }
    let pubkey = ([byte]) { ALG_MLDSA44 }.extend(key.bytes())
    let hash = key_hash(name, pubkey)
    let b64_key = base64::std_encoding.encode_to_string(pubkey)
    return (fmt::sprintf("%s+%08x+%s", name, hash, b64_key), nil)
}
