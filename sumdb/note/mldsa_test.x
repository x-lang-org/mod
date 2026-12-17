// Copyright 2026 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

//x:build go1.27 && !fips140v1.0

module note

import bytes
import crypto.mldsa
import crypto.rand
import encoding.base64
import testing
import testing.iotest
import "golang.org/x/mod/sumdb/tlog"

const TEST_CHECKPOINT = "go.sum database tree\n123\nf+7CoKgXKE/tNys9TTXcr/ad6U/K3xvznmzew9y6SP0=\n"

export function test_generate_mldsa44_key(t: &testing::T) {
    const NAME = "EnochRoot"
    let (skey, vkey, mutable err) = generate_mldsa44_key(rand::reader, NAME)
    if err != nil {
        t.fatalf("generateMLDSA44Key: %v", err)
    }
    let (signer, _tmp) = new_signer(skey)
    err = _tmp
    if err != nil {
        t.fatalf("NewSigner: %v", err)
    }
    let (verifier, _tmp_1) = new_verifier(vkey)
    err = _tmp_1
    if err != nil {
        t.fatalf("NewVerifier: %v", err)
    }
    {
        let name = signer.name()
        if name != NAME {
            t.errorf("signer.Name() = %q, want %q", name, NAME)
        }
    }
    {
        let name_1 = verifier.name()
        if name_1 != NAME {
            t.errorf("verifier.Name() = %q, want %q", name_1, NAME)
        }
    }
    let shash = signer.key_hash()
    let vhash = verifier.key_hash()
    if shash != vhash {
        t.errorf("signer.KeyHash() = %#08x != verifier.KeyHash() = %#08x", shash, vhash)
    }
    let mutable msg = (TEST_CHECKPOINT as [byte])
    let (mutable sig, _tmp_2) = signer.sign(msg)
    err = _tmp_2
    if err != nil {
        t.fatalf("signer.Sign: %v", err)
    }
    if not verifier.verify(msg, sig) {
        t.fatalf("verifier.Verify failed on signature returned by signer.Sign")
    }
    sig[0] += 1
    if verifier.verify(msg, sig) {
        t.fatalf("verifier.Verify succeeded on corrupt timestamp")
    }
    sig[0] -= 1
    sig[sig.length() - 1] += 1
    if verifier.verify(msg, sig) {
        t.fatalf("verifier.Verify succeeded on corrupt signature")
    }
    sig[sig.length() - 1] -= 1
    msg[0] += 1
    if verifier.verify(msg, sig) {
        t.fatalf("verifier.Verify succeeded on corrupt message")
    }
    {
        let (_, mutable err_1) = signer.sign(("hi\n" as [byte]))
        if err_1 == nil {
            t.fatalf("signer.Sign succeeded on non-checkpoint message")
        }
    }
    if verifier.verify(("hi\n" as [byte]), sig) {
        t.fatalf("verifier.Verify succeeded on non-checkpoint message")
    }
    (_, _, err) = generate_mldsa44_key(iotest::timeout_reader(iotest::one_byte_reader(rand::reader)), NAME)
    if err == nil {
        t.fatalf("generateMLDSA44Key succeeded with error-returning rand reader")
    }
}

export function test_from_mldsa44(t: &testing::T) {
    const NAME = "EnochRoot"
    let (priv, mutable err) = mldsa::generate_key(mldsa::mldsa44())
    if err != nil {
        t.fatalf("mldsa.GenerateKey: %v", err)
    }
    let (vkey, _tmp) = new_mldsa44_verifier_key(NAME, priv.public_key())
    err = _tmp
    if err != nil {
        t.fatalf("newMLDSA44VerifierKey: %v", err)
    }
    let (verifier, _tmp_1) = new_verifier(vkey)
    err = _tmp_1
    if err != nil {
        t.fatalf("NewVerifier: %v", err)
    }
    if verifier.name() != NAME {
        t.errorf("verifier.Name() = %q, want %q", verifier.name(), NAME)
    }
    (_, err) = new_mldsa44_verifier_key(NAME, nil)
    if err == nil {
        t.errorf("newMLDSA44VerifierKey succeeded with nil key")
    }
    let (priv65, _tmp_2) = mldsa::generate_key(mldsa::mldsa65())
    err = _tmp_2
    if err != nil {
        t.fatalf("mldsa.GenerateKey(MLDSA65): %v", err)
    }
    (_, err) = new_mldsa44_verifier_key(NAME, priv65.public_key())
    if err == nil {
        t.errorf("newMLDSA44VerifierKey succeeded with MLDSA65 key")
    }
}

export function test_sign_and_open_mldsa44(t: &testing::T) {
    const NAME = "MLDSA44Server"
    let (skey, vkey, mutable err) = generate_mldsa44_key(rand::reader, NAME)
    if err != nil {
        t.fatalf("generateMLDSA44Key: %v", err)
    }
    let (signer, _tmp) = new_signer(skey)
    err = _tmp
    if err != nil {
        t.fatalf("NewSigner: %v", err)
    }
    let (verifier, _tmp_1) = new_verifier(vkey)
    err = _tmp_1
    if err != nil {
        t.fatalf("NewVerifier: %v", err)
    }
    let n = &Note { text: TEST_CHECKPOINT }
    let (msg, _tmp_2) = sign(n, signer)
    err = _tmp_2
    if err != nil {
        t.fatalf("Sign: %v", err)
    }
    let (opened, _tmp_3) = open(msg, verifier_list(verifier))
    err = _tmp_3
    if err != nil {
        t.fatalf("Open: %v", err)
    }
    if opened.text != TEST_CHECKPOINT {
        t.errorf("opened.Text = %q, want %q", opened.text, TEST_CHECKPOINT)
    }
    if (opened.sigs.length() != 1) or (opened.sigs[0].name != NAME) {
        t.fatalf("unexpected signatures: %+v", opened.sigs)
    }
    {
        let (_, mutable err_1) = sign(&Note { text: TEST_CHECKPOINT + "extension 1\n" }, signer)
        if err_1 == nil {
            t.errorf("Sign succeeded on checkpoint with extension line")
        }
    }
    let with_ext = bytes::replace(msg, ("\n\n" as [byte]), ("\nextension 1\n\n" as [byte]), 1)
    {
        let (_, mutable err_2) = open(with_ext, verifier_list(verifier))
        if err_2 == nil {
            t.errorf("Open succeeded on checkpoint with extension line")
        }
    }
    let appended_ext = (nil as [byte]).extend(msg).extend(("extension 1\n" as [byte]))
    {
        let (_, mutable err_3) = open(appended_ext, verifier_list(verifier))
        if err_3 == nil {
            t.errorf("Open succeeded on note with extra trailing line")
        }
    }
    let modified_origin = bytes::replace(msg, ("go.sum database tree" as [byte]), ("example.com/other" as [byte]), 1)
    {
        let (_, mutable err_4) = open(modified_origin, verifier_list(verifier))
        if err_4 == nil {
            t.errorf("Open succeeded on modified checkpoint origin")
        }
    }
    let modified_size = bytes::replace(msg, ("123" as [byte]), ("124" as [byte]), 1)
    {
        let (_, mutable err_5) = open(modified_size, verifier_list(verifier))
        if err_5 == nil {
            t.errorf("Open succeeded on modified checkpoint size")
        }
    }
    let th2 = tlog::record_hash(("test2" as [byte]))
    let modified_hash = bytes::replace(msg, ("f+7CoKgXKE/tNys9TTXcr/ad6U/K3xvznmzew9y6SP0=" as [byte]), (base64::std_encoding.encode_to_string(th2[..]) as [byte]), 1)
    {
        let (_, mutable err_6) = open(modified_hash, verifier_list(verifier))
        if err_6 == nil {
            t.errorf("Open succeeded on modified checkpoint hash")
        }
    }
    let mutable corrupted = (nil as [byte]).extend(msg)
    corrupted[corrupted.length() - 10] ^= 0x01
    {
        let (_, mutable err_7) = open(corrupted, verifier_list(verifier))
        if err_7 == nil {
            t.errorf("Open succeeded on corrupted note signature")
        }
    }
    let (skey2, _, _tmp_4) = generate_mldsa44_key(rand::reader, "witness.example/w2")
    err = _tmp_4
    if err != nil {
        t.fatalf("generateMLDSA44Key: %v", err)
    }
    let (signer2, _tmp_5) = new_signer(skey2)
    err = _tmp_5
    if err != nil {
        t.fatalf("NewSigner: %v", err)
    }
    let (msg2, _tmp_6) = sign(n, signer2)
    err = _tmp_6
    if err != nil {
        t.fatalf("Sign: %v", err)
    }
    {
        let (_, mutable err_8) = open(msg2, verifier_list(verifier))
        if err_8 == nil {
            t.errorf("Open succeeded verifying another witness's signature")
        }
    }
    let (empty, _tmp_7) = tlog::tree_hash(0, nil)
    err = _tmp_7
    if err != nil {
        t.fatal(err)
    }
    let empty_checkpoint = "go.sum database tree\n0\n" + base64::std_encoding.encode_to_string(empty[..]) + "\n"
    let (empty_msg, _tmp_8) = sign(&Note { text: empty_checkpoint }, signer)
    err = _tmp_8
    if err != nil {
        t.fatalf("Sign empty tree checkpoint: %v", err)
    }
    {
        let (_, mutable err_9) = open(empty_msg, verifier_list(verifier))
        if err_9 != nil {
            t.fatalf("Open empty tree checkpoint: %v", err_9)
        }
    }
    let bad_empty_checkpoint = "go.sum database tree\n0\nf+7CoKgXKE/tNys9TTXcr/ad6U/K3xvznmzew9y6SP0=\n"
    {
        let (_, mutable err_10) = sign(&Note { text: bad_empty_checkpoint }, signer)
        if err_10 == nil {
            t.errorf("Sign succeeded on empty-tree checkpoint with non-empty hash")
        }
    }
}

export function test_sign_and_open_hybrid(t: &testing::T) {
    let (ed_skey, ed_vkey, mutable err) = generate_key(rand::reader, "Ed25519Server")
    if err != nil {
        t.fatalf("GenerateKey: %v", err)
    }
    let (ed_signer, _tmp) = new_signer(ed_skey)
    err = _tmp
    if err != nil {
        t.fatalf("NewSigner: %v", err)
    }
    let (ed_verifier, _tmp_1) = new_verifier(ed_vkey)
    err = _tmp_1
    if err != nil {
        t.fatalf("NewVerifier: %v", err)
    }
    let (ml_skey, ml_vkey, _tmp_2) = generate_mldsa44_key(rand::reader, "MLDSA44Server")
    err = _tmp_2
    if err != nil {
        t.fatalf("generateMLDSA44Key: %v", err)
    }
    let (ml_signer, _tmp_3) = new_signer(ml_skey)
    err = _tmp_3
    if err != nil {
        t.fatalf("NewSigner: %v", err)
    }
    let (ml_verifier, _tmp_4) = new_verifier(ml_vkey)
    err = _tmp_4
    if err != nil {
        t.fatalf("NewVerifier: %v", err)
    }
    let n = &Note { text: TEST_CHECKPOINT }
    let (msg, _tmp_5) = sign(n, ed_signer, ml_signer)
    err = _tmp_5
    if err != nil {
        t.fatalf("Sign: %v", err)
    }
    let (opened, _tmp_6) = open(msg, verifier_list(ed_verifier, ml_verifier))
    err = _tmp_6
    if err != nil {
        t.fatalf("Open: %v", err)
    }
    if opened.text != TEST_CHECKPOINT {
        t.fatalf("opened.Text = %q, want %q", opened.text, TEST_CHECKPOINT)
    }
    if opened.sigs.length() != 2 {
        t.fatalf("len(opened.Sigs) = %d, want 2", opened.sigs.length())
    }
    if (opened.sigs[0].name != "Ed25519Server") or (opened.sigs[1].name != "MLDSA44Server") {
        t.fatalf("unexpected signature order/names: %+v", opened.sigs)
    }
    if opened.unverified_sigs.length() != 0 {
        t.fatalf("len(opened.UnverifiedSigs) = %d, want 0", opened.unverified_sigs.length())
    }
    let (opened_ed_only, _tmp_7) = open(msg, verifier_list(ed_verifier))
    err = _tmp_7
    if err != nil {
        t.fatalf("Open with Ed25519 only: %v", err)
    }
    if (opened_ed_only.sigs.length() != 1) or (opened_ed_only.sigs[0].name != "Ed25519Server") {
        t.fatalf("unexpected verified signatures: %+v", opened_ed_only.sigs)
    }
    if (opened_ed_only.unverified_sigs.length() != 1) or (opened_ed_only.unverified_sigs[0].name != "MLDSA44Server") {
        t.fatalf("unexpected unverified signatures: %+v", opened_ed_only.unverified_sigs)
    }
    let (opened_ml_only, _tmp_8) = open(msg, verifier_list(ml_verifier))
    err = _tmp_8
    if err != nil {
        t.fatalf("Open with ML-DSA-44 only: %v", err)
    }
    if (opened_ml_only.sigs.length() != 1) or (opened_ml_only.sigs[0].name != "MLDSA44Server") {
        t.fatalf("unexpected verified signatures: %+v", opened_ml_only.sigs)
    }
    if (opened_ml_only.unverified_sigs.length() != 1) or (opened_ml_only.unverified_sigs[0].name != "Ed25519Server") {
        t.fatalf("unexpected unverified signatures: %+v", opened_ml_only.unverified_sigs)
    }
}
