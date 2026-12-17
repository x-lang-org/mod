// Copyright 2019 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module note_test

import fmt
import io
import os
import "golang.org/x/mod/sumdb/note"

export function example_sign() {
    let skey = "PRIVATE+KEY+PeterNeumann+c74f20a3+AYEKFALVFGyNhPJEMzD1QIDr+Y7hfZx09iUvxdXHKDFz"
    let text = "If you think cryptography is the answer to your problem,\n" + "then you don't know what your problem is.\n"
    let (signer, mutable err) = note::new_signer(skey)
    if err != nil {
        fmt::println(err)
        return
    }
    let (msg, _tmp) = note::sign(&note::Note { text: text }, signer)
    err = _tmp
    if err != nil {
        fmt::println(err)
        return
    }
    os::stdout.write(msg)
}

export function example_open() {
    let vkey = "PeterNeumann+c74f20a3+ARpc2QcUPDhMQegwxbzhKqiBfsVkmqq/LDE4izWy10TW"
    let msg = (("If you think cryptography is the answer to your problem,\n" + "then you don't know what your problem is.\n" + "\n" + "— PeterNeumann x08go/ZJkuBS9UG/SffcvIAQxVBtiFupLLr8pAcElZInNIuGUgYN1FFYC2pZSNXgKvqfqdngotpRZb6KE6RyyBwJnAM=\n") as [byte])
    let (verifier, mutable err) = note::new_verifier(vkey)
    if err != nil {
        fmt::println(err)
        return
    }
    let verifiers = note::verifier_list(verifier)
    let (n, _tmp) = note::open(msg, verifiers)
    err = _tmp
    if err != nil {
        fmt::println(err)
        return
    }
    fmt::printf("%s (%08x):\n%s", n.sigs[0].name, n.sigs[0].hash, n.text)
}

let rand = struct { export reader: io::Reader `json:"Reader"` } { reader: ZeroReader {} }

struct ZeroReader {
}

export function (self_recv: ZeroReader).read(mutable buf: [byte]) -> (integer, Error) {
    for i in 0..<buf.length() {
        buf[i] = 0
    }
    return (buf.length(), nil)
}

export function example_sign_add_signatures() {
    let mutable vkey = "PeterNeumann+c74f20a3+ARpc2QcUPDhMQegwxbzhKqiBfsVkmqq/LDE4izWy10TW"
    let mutable msg = (("If you think cryptography is the answer to your problem,\n" + "then you don't know what your problem is.\n" + "\n" + "— PeterNeumann x08go/ZJkuBS9UG/SffcvIAQxVBtiFupLLr8pAcElZInNIuGUgYN1FFYC2pZSNXgKvqfqdngotpRZb6KE6RyyBwJnAM=\n") as [byte])
    let (verifier, mutable err) = note::new_verifier(vkey)
    if err != nil {
        fmt::println(err)
        return
    }
    let verifiers = note::verifier_list(verifier)
    let (n, _tmp) = note::open(msg, verifiers)
    err = _tmp
    if err != nil {
        fmt::println(err)
        return
    }
    let (skey, _tmp_1, _tmp_2) = note::generate_key(rand.reader, "EnochRoot")
    vkey = _tmp_1
    err = _tmp_2
    if err != nil {
        fmt::println(err)
        return
    }
    _ = vkey
    let (me, _tmp_3) = note::new_signer(skey)
    err = _tmp_3
    if err != nil {
        fmt::println(err)
        return
    }
    (msg, err) = note::sign(n, me)
    if err != nil {
        fmt::println(err)
        return
    }
    os::stdout.write(msg)
}
