// Copyright 2019 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module note

import crypto.ed25519
import crypto.rand
import errors
import strings
import testing
import testing.iotest

export function test_new_verifier(t: &testing::T) {
    let vkey = "PeterNeumann+c74f20a3+ARpc2QcUPDhMQegwxbzhKqiBfsVkmqq/LDE4izWy10TW"
    let (_, err) = new_verifier(vkey)
    if err != nil {
        t.fatal(err)
    }
    let bad_key = function(k: string) {
        let (_, err_1) = new_verifier(k)
        if err_1 == nil {
            t.errorf("NewVerifier(%q) succeeded, should have failed", k)
        }
    }
    let mutable b = (vkey as [byte])
    {
        let mutable i = 0
        while i <= b.length() {
            {
                let mutable j = i + 1
                while j <= b.length() {
                    if (i != 0) or (j != b.length()) {
                        bad_key((b[i..<j] as string))
                    }
                    j += 1
                }
            }
            i += 1
        }
    }
    for i_1 in 0..<b.length() {
        b[i_1] += 1
        bad_key((b as string))
        b[i_1] -= 1
    }
    bad_key("PeterNeumann+cc469956+ARpc2QcUPDhMQegwxbzhKqiBfsVkmqq/LDE4izWy10TWBADKEY==")
    bad_key("PeterNeumann+173116ae+ZRpc2QcUPDhMQegwxbzhKqiBfsVkmqq/LDE4izWy10TW")
}

export function test_new_signer(t: &testing::T) {
    let skey = "PRIVATE+KEY+PeterNeumann+c74f20a3+AYEKFALVFGyNhPJEMzD1QIDr+Y7hfZx09iUvxdXHKDFz"
    let (_, err) = new_signer(skey)
    if err != nil {
        t.fatal(err)
    }
    let mutable b = (skey as [byte])
    {
        let mutable i = 0
        while i <= b.length() {
            {
                let mutable j = i + 1
                while j <= b.length() {
                    if (i == 0) and (j == b.length()) {
                        j += 1
                        continue
                    }
                    let (_, err_1) = new_signer((b[i..<j] as string))
                    if err_1 == nil {
                        t.errorf("NewSigner(%q) succeeded, should have failed", b[i..<j])
                    }
                    j += 1
                }
            }
            i += 1
        }
    }
    for i_1 in 0..<b.length() {
        b[i_1] += 1
        let (_, err_2) = new_signer((b as string))
        if err_2 == nil {
            t.errorf("NewSigner(%q) succeeded, should have failed", b)
        }
        b[i_1] -= 1
    }
}

function test_signer_and_verifier(t: &testing::T, name: string, signer: Signer, verifier: Verifier) {
    {
        let name_1 = signer.name()
        if name_1 != name {
            t.errorf("signer.Name() = %q, want %q", name_1, name)
        }
    }
    {
        let name_2 = verifier.name()
        if name_2 != name {
            t.errorf("verifier.Name() = %q, want %q", name_2, name)
        }
    }
    let shash = signer.key_hash()
    let vhash = verifier.key_hash()
    if shash != vhash {
        t.errorf("signer.KeyHash() = %#08x != verifier.KeyHash() = %#08x", shash, vhash)
    }
    let mutable msg = ("hi" as [byte])
    let (mutable sig, err) = signer.sign(msg)
    if err != nil {
        t.fatalf("signer.Sign: %v", err)
    }
    if not verifier.verify(msg, sig) {
        t.fatalf("verifier.Verify failed on signature returned by signer.Sign")
    }
    sig[0] += 1
    if verifier.verify(msg, sig) {
        t.fatalf("verifier.Verify succeeded on corrupt signature")
    }
    sig[0] -= 1
    msg[0] += 1
    if verifier.verify(msg, sig) {
        t.fatalf("verifier.Verify succeeded on corrupt message")
    }
}

export function test_generate_key(t: &testing::T) {
    const NAME = "EnochRoot"
    let (skey, vkey, mutable err) = generate_key(rand::reader, NAME)
    if err != nil {
        t.fatalf("GenerateKey: %v", err)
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
    test_signer_and_verifier(t, NAME, signer, verifier)
    (_, _, err) = generate_key(iotest::timeout_reader(iotest::one_byte_reader(rand::reader)), NAME)
    if err == nil {
        t.fatalf("GenerateKey succeeded with error-returning rand reader")
    }
}

export function test_from_ed25519(t: &testing::T) {
    const NAME = "EnochRoot"
    let (pub, priv, mutable err) = ed25519::generate_key(rand::reader)
    if err != nil {
        t.fatalf("GenerateKey: %v", err)
    }
    let (signer, _tmp) = new_signer_from_ed25519_seed(NAME, priv.seed())
    err = _tmp
    if err != nil {
        t.fatalf("newSignerFromEd25519Seed: %v", err)
    }
    let (vkey, _tmp_1) = new_ed25519_verifier_key(NAME, pub)
    err = _tmp_1
    if err != nil {
        t.fatalf("NewEd25519VerifierKey: %v", err)
    }
    let (verifier, _tmp_2) = new_verifier(vkey)
    err = _tmp_2
    if err != nil {
        t.fatalf("NewVerifier: %v", err)
    }
    test_signer_and_verifier(t, NAME, signer, verifier)
    (_, err) = new_ed25519_verifier_key(NAME, pub[..<pub.length() - 1])
    if err == nil {
        t.errorf("NewEd25519VerifierKey succeeded with a seed of the wrong size")
    }
}

// newSignerFromEd25519Seed constructs a new signer from a verifier name and a
// crypto/ed25519 private key seed.
function new_signer_from_ed25519_seed(name: string, seed: [byte]) -> (Signer, Error) {
    if seed.length() != ed25519::SEED_SIZE {
        return (nil, errors::new("invalid seed size"))
    }
    let priv = ed25519::new_key_from_seed(seed)
    let pub = priv[32..]
    let pubkey = ([byte]) { ALG_ED25519 }.extend(pub)
    let hash = key_hash(name, pubkey)
    let s = &Signer_1 { name_field: name, hash: hash, sign_field: function(msg: [byte]) -> ([byte], Error) {
        return (ed25519::sign(priv, msg), nil)
    } }
    return (s, nil)
}

export function test_sign(t: &testing::T) {
    let skey = "PRIVATE+KEY+PeterNeumann+c74f20a3+AYEKFALVFGyNhPJEMzD1QIDr+Y7hfZx09iUvxdXHKDFz"
    let text = "If you think cryptography is the answer to your problem,\n" + "then you don't know what your problem is.\n"
    let (signer, mutable err) = new_signer(skey)
    if err != nil {
        t.fatal(err)
    }
    let (mutable msg, _tmp) = sign(&Note { text: text }, signer)
    err = _tmp
    if err != nil {
        t.fatal(err)
    }
    let want = "If you think cryptography is the answer to your problem,\nthen you don't know what your problem is.\n\n— PeterNeumann x08go/ZJkuBS9UG/SffcvIAQxVBtiFupLLr8pAcElZInNIuGUgYN1FFYC2pZSNXgKvqfqdngotpRZb6KE6RyyBwJnAM=\n"
    if (msg as string) != want {
        t.errorf("Sign: wrong output\nhave:\n%s\nwant:\n%s", msg, want)
    }
    (msg, err) = sign(&Note { text: text, sigs: ([Signature]) { Signature { name: "PeterNeumann", hash: 0xc74f20a3, base64: "BADSIGN=" } } }, signer)
    if err != nil {
        t.fatal(err)
    }
    if (msg as string) != want {
        t.errorf("Sign replacing signature: wrong output\nhave:\n%s\nwant:\n%s", msg, want)
    }
    (_, err) = sign(&Note { text: "abc" }, signer)
    if (err == nil) or (err.error() != "malformed note") {
        t.fatalf("Sign with short text: %v, want malformed note error", err)
    }
    (_, err) = sign(&Note { text: text, sigs: ([Signature]) { Signature { name: "a+b", base64: "ABCD" } } })
    if (err == nil) or (err.error() != "malformed note") {
        t.fatalf("Sign with bad name: %v, want malformed note error", err)
    }
    (_, err) = sign(&Note { text: text, sigs: ([Signature]) { Signature { name: "PeterNeumann", hash: 0xc74f20a3, base64: "BADHASH=" } } })
    if (err == nil) or (err.error() != "malformed note") {
        t.fatalf("Sign with bad pre-filled signature: %v, want malformed note error", err)
    }
    (_, err) = sign(&Note { text: text }, &BadSigner { Signer: signer })
    if (err == nil) or (err.error() != "invalid signer") {
        t.fatalf("Sign with bad signer: %v, want invalid signer error", err)
    }
    (_, err) = sign(&Note { text: text }, &ErrSigner { Signer: signer })
    if err != err_surprise {
        t.fatalf("Sign with failing signer: %v, want errSurprise", err)
    }
}

export function test_verifier_list(t: &testing::T) {
    let peter_key = "PeterNeumann+c74f20a3+ARpc2QcUPDhMQegwxbzhKqiBfsVkmqq/LDE4izWy10TW"
    let (peter_verifier, mutable err) = new_verifier(peter_key)
    if err != nil {
        t.fatal(err)
    }
    let enoch_key = "EnochRoot+af0cfe78+ATtqJ7zOtqQtYqOo0CpvDXNlMhV3HeJDpjrASKGLWdop"
    let (enoch_verifier, _tmp) = new_verifier(enoch_key)
    err = _tmp
    if err != nil {
        t.fatal(err)
    }
    let list = verifier_list(peter_verifier, enoch_verifier, enoch_verifier)
    let (mutable v, _tmp_1) = list.verifier("PeterNeumann", 0xc74f20a3)
    err = _tmp_1
    if (v != peter_verifier) or (err != nil) {
        t.fatalf("list.Verifier(peter) = %v, %v, want %v, nil", v, err, peter_verifier)
    }
    (v, err) = list.verifier("PeterNeumann", 0xc74f20a4)
    if (v != nil) or (err == nil) or (err.error() != "unknown key PeterNeumann+c74f20a4") {
        t.fatalf("list.Verifier(peter bad hash) = %v, %v, want nil, unknown key error", v, err)
    }
    (v, err) = list.verifier("PeterNeuman", 0xc74f20a3)
    if (v != nil) or (err == nil) or (err.error() != "unknown key PeterNeuman+c74f20a3") {
        t.fatalf("list.Verifier(peter bad name) = %v, %v, want nil, unknown key error", v, err)
    }
    (v, err) = list.verifier("EnochRoot", 0xaf0cfe78)
    if (v != nil) or (err == nil) or (err.error() != "ambiguous key EnochRoot+af0cfe78") {
        t.fatalf("list.Verifier(enoch) = %v, %v, want nil, ambiguous key error", v, err)
    }
}

struct BadSigner {
    export Signer,
}

export function (b: &BadSigner).name() -> string {
    return "bad name"
}

let err_surprise = errors::new("surprise!")

struct ErrSigner {
    export Signer,
}

export function (e: &ErrSigner).sign(_: [byte]) -> ([byte], Error) {
    return (nil, err_surprise)
}

struct FixedVerifier {
    v: Verifier,
}

export function (v: FixedVerifier).verifier(name: string, hash: uint32) -> (Verifier, Error) {
    return (v.v, nil)
}

export function test_open(t: &testing::T) {
    let peter_key = "PeterNeumann+c74f20a3+ARpc2QcUPDhMQegwxbzhKqiBfsVkmqq/LDE4izWy10TW"
    let (peter_verifier, mutable err) = new_verifier(peter_key)
    if err != nil {
        t.fatal(err)
    }
    let enoch_key = "EnochRoot+af0cfe78+ATtqJ7zOtqQtYqOo0CpvDXNlMhV3HeJDpjrASKGLWdop"
    let (enoch_verifier, _tmp) = new_verifier(enoch_key)
    err = _tmp
    if err != nil {
        t.fatal(err)
    }
    let text = "If you think cryptography is the answer to your problem,\nthen you don't know what your problem is.\n"
    let peter_sig = "— PeterNeumann x08go/ZJkuBS9UG/SffcvIAQxVBtiFupLLr8pAcElZInNIuGUgYN1FFYC2pZSNXgKvqfqdngotpRZb6KE6RyyBwJnAM=\n"
    let enoch_sig = "— EnochRoot rwz+eBzmZa0SO3NbfRGzPCpDckykFXSdeX+MNtCOXm2/5n2tiOHp+vAF1aGrQ5ovTG01oOTGwnWLox33WWd1RvMc+QQ=\n"
    let peter = Signature { name: "PeterNeumann", hash: 0xc74f20a3, base64: "x08go/ZJkuBS9UG/SffcvIAQxVBtiFupLLr8pAcElZInNIuGUgYN1FFYC2pZSNXgKvqfqdngotpRZb6KE6RyyBwJnAM=" }
    let enoch = Signature { name: "EnochRoot", hash: 0xaf0cfe78, base64: "rwz+eBzmZa0SO3NbfRGzPCpDckykFXSdeX+MNtCOXm2/5n2tiOHp+vAF1aGrQ5ovTG01oOTGwnWLox33WWd1RvMc+QQ=" }
    let (mutable n, _tmp_1) = open(((text + "\n" + peter_sig + enoch_sig) as [byte]), verifier_list(peter_verifier))
    err = _tmp_1
    if err != nil {
        t.fatal(err)
    }
    if n.text != text {
        t.errorf("n.Text = %q, want %q", n.text, text)
    }
    if (n.sigs.length() != 1) or (n.sigs[0] != peter) {
        t.errorf("n.Sigs:\nhave %v\nwant %v", n.sigs, ([Signature]) { peter })
    }
    if (n.unverified_sigs.length() != 1) or (n.unverified_sigs[0] != enoch) {
        t.errorf("n.UnverifiedSigs:\nhave %v\nwant %v", n.sigs, ([Signature]) { peter })
    }
    (n, err) = open(((text + "\n" + peter_sig + enoch_sig) as [byte]), verifier_list(peter_verifier, enoch_verifier))
    if err != nil {
        t.fatal(err)
    }
    if (n.sigs.length() != 2) or (n.sigs[0] != peter) or (n.sigs[1] != enoch) {
        t.errorf("n.Sigs:\nhave %v\nwant %v", n.sigs, ([Signature]) { peter, enoch })
    }
    if n.unverified_sigs.length() != 0 {
        t.errorf("n.UnverifiedSigs:\nhave %v\nwant %v", n.sigs, ([Signature])::with_length(0))
    }
    (n, err) = open(((text + "\n" + peter_sig + enoch_sig) as [byte]), verifier_list())
    if (n != nil) or (err == nil) {
        t.fatalf("Open unverified = %v, %v, want nil, error", n, err)
    }
    let (e, ok) = try_as<&UnverifiedNoteError>(err)
    if not ok {
        t.fatalf("Open unverified: err is %T, want *UnverifiedNoteError", err)
    }
    if err.error() != "note has no verifiable signatures" {
        t.fatalf("Open unverified: err.Error() = %q, want %q", err.error(), "note has no verifiable signatures")
    }
    n = e.note
    if n == nil {
        t.fatalf("Open unverified: missing note in UnverifiedNoteError")
    }
    if n.sigs.length() != 0 {
        t.errorf("n.Sigs:\nhave %v\nwant %v", n.sigs, ([Signature])::with_length(0))
    }
    if (n.unverified_sigs.length() != 2) or (n.unverified_sigs[0] != peter) or (n.unverified_sigs[1] != enoch) {
        t.errorf("n.UnverifiedSigs:\nhave %v\nwant %v", n.sigs, ([Signature]) { peter, enoch })
    }
    (_, err) = open(((text + "\n" + enoch_sig) as [byte]), verifier_list(enoch_verifier, peter_verifier, enoch_verifier))
    if (err == nil) or (err.error() != "ambiguous key EnochRoot+af0cfe78") {
        t.fatalf("Open with duplicated verifier: err=%v, want ambiguous key", err)
    }
    (_, err) = open(((text + "\n" + peter_sig) as [byte]), verifier_list(enoch_verifier, peter_verifier, enoch_verifier))
    if err != nil {
        t.fatal(err)
    }
    (n, err) = open(((text + "\n" + strings::repeat(peter_sig, 101)) as [byte]), verifier_list(peter_verifier))
    if (n != nil) or (err == nil) or (err.error() != "malformed note") {
        t.fatalf("Open too many verified signatures = %v, %v, want nil, malformed note error", n, err)
    }
    (n, err) = open(((text + "\n" + strings::repeat(peter_sig, 101)) as [byte]), verifier_list())
    if (n != nil) or (err == nil) or (err.error() != "malformed note") {
        t.fatalf("Open too many verified signatures = %v, %v, want nil, malformed note error", n, err)
    }
    (n, err) = open(((text + "\n" + peter_sig[..<60] + "ABCD" + peter_sig[60..]) as [byte]), verifier_list(peter_verifier))
    if (n != nil) or (err == nil) or (err.error() != "invalid signature for key PeterNeumann+c74f20a3") {
        t.fatalf("Open too many verified signatures = %v, %v, want nil, invalid signature error", n, err)
    }
    let enoch_abcd = Signature { name: "EnochRoot", hash: 0xaf0cfe78, base64: "rwz+eBzmZa0SO3NbfRGzPCpDckykFXSdeX+MNtCOXm2/5n" + "ABCD" + "2tiOHp+vAF1aGrQ5ovTG01oOTGwnWLox33WWd1RvMc+QQ=" }
    (n, err) = open(((text + "\n" + peter_sig + peter_sig + enoch_sig + enoch_sig + enoch_sig[..<60] + "ABCD" + enoch_sig[60..]) as [byte]), verifier_list(peter_verifier))
    if err != nil {
        t.fatal(err)
    }
    if (n.sigs.length() != 1) or (n.sigs[0] != peter) {
        t.errorf("n.Sigs:\nhave %v\nwant %v", n.sigs, ([Signature]) { peter })
    }
    if (n.unverified_sigs.length() != 2) or (n.unverified_sigs[0] != enoch) or (n.unverified_sigs[1] != enoch_abcd) {
        t.errorf("n.UnverifiedSigs:\nhave %v\nwant %v", n.unverified_sigs, ([Signature]) { enoch, enoch_abcd })
    }
    let bad_msgs = ([string]) { text, text + "\n", text + "\n" + peter_sig[..<peter_sig.length() - 1], "\x01" + text + "\n" + peter_sig, "\xff" + text + "\n" + peter_sig, text + "\n" + "— Bad Name x08go/ZJkuBS9UG/SffcvIAQxVBtiFupLLr8pAcElZInNIuGUgYN1FFYC2pZSNXgKvqfqdngotpRZb6KE6RyyBwJnAM=", text + "\n" + peter_sig + "Unexpected line.\n" }
    for msg in bad_msgs {
        let (mutable n_1, mutable err_1) = open((msg as [byte]), verifier_list(peter_verifier))
        if (n_1 != nil) or (err_1 == nil) or (err_1.error() != "malformed note") {
            t.fatalf("Open bad msg = %v, %v, want nil, malformed note error\nmsg:\n%s", n_1, err_1, msg)
        }
    }
    let misnamed_sig = strings::replace(peter_sig, "PeterNeumann", "CarmenSandiego", -1)
    (_, err) = open(((text + "\n" + misnamed_sig) as [byte]), FixedVerifier { v: peter_verifier })
    if err != err_mismatched_verifier {
        t.fatalf("Open with wrong Verifier, err=%v, want errMismatchedVerifier", err)
    }
    let wrong_hash = strings::replace(peter_sig, "x08g", "xxxx", -1)
    (_, err) = open(((text + "\n" + wrong_hash) as [byte]), FixedVerifier { v: peter_verifier })
    if err != err_mismatched_verifier {
        t.fatalf("Open with wrong Verifier, err=%v, want errMismatchedVerifier", err)
    }
}

export function benchmark_open(b: &testing::B) {
    let vkey = "PeterNeumann+c74f20a3+ARpc2QcUPDhMQegwxbzhKqiBfsVkmqq/LDE4izWy10TW"
    let msg = (("If you think cryptography is the answer to your problem,\n" + "then you don't know what your problem is.\n" + "\n" + "— PeterNeumann x08go/ZJkuBS9UG/SffcvIAQxVBtiFupLLr8pAcElZInNIuGUgYN1FFYC2pZSNXgKvqfqdngotpRZb6KE6RyyBwJnAM=\n") as [byte])
    let (verifier, err) = new_verifier(vkey)
    if err != nil {
        b.fatal(err)
    }
    let verifiers = verifier_list(verifier)
    let verifiers0 = verifier_list()
    b.run("Sig0", function(b_1: &testing::B) {
        {
            let mutable i = 0
            while i < b_1.n {
                let (_, err_1) = open(msg, verifiers0)
                let (e, ok) = try_as<&UnverifiedNoteError>(err_1)
                if not ok {
                    b_1.fatal("expected UnverifiedNoteError")
                }
                let n = e.note
                if (n.sigs.length() != 0) or (n.unverified_sigs.length() != 1) {
                    b_1.fatal("wrong signature count")
                }
                i += 1
            }
        }
    })
    b.run("Sig1", function(b_2: &testing::B) {
        {
            let mutable i_1 = 0
            while i_1 < b_2.n {
                let (n_1, err_2) = open(msg, verifiers)
                if err_2 != nil {
                    b_2.fatal(err_2)
                }
                if (n_1.sigs.length() != 1) or (n_1.unverified_sigs.length() != 0) {
                    b_2.fatal("wrong signature count")
                }
                i_1 += 1
            }
        }
    })
}
