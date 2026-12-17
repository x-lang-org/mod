// Copyright 2019 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

// Package note defines the notes signed by the Go module database server.
//
// A note is text signed by one or more server keys.
// The text should be ignored unless the note is signed by
// a trusted server key and the signature has been verified
// using the server's public key.
//
// A server's public key is identified by a name, typically the "host[/path]"
// giving the base URL of the server's transparency log.
// The syntactic restrictions on a name are that it be non-empty,
// well-formed UTF-8 containing neither Unicode spaces nor plus (U+002B).
//
// A Go module database server signs texts using public key cryptography.
// A given server may have multiple public keys, each
// identified by a 32-bit hash of the public key.
//
// # Verifying Notes
//
// A [Verifier] allows verification of signatures by one server public key.
// It can report the name of the server and the uint32 hash of the key,
// and it can verify a purported signature by that key.
//
// The standard implementation of a Verifier is constructed
// by [NewVerifier] starting from a verifier key, which is a
// plain text string of the form "<name>+<hash>+<keydata>".
//
// A [Verifiers] allows looking up a Verifier by the combination
// of server name and key hash.
//
// The standard implementation of a Verifiers is constructed
// by VerifierList from a list of known verifiers.
//
// A [Note] represents a text with one or more signatures.
// An implementation can reject a note with too many signatures
// (for example, more than 100 signatures).
//
// A [Signature] represents a signature on a note, verified or not.
//
// The [Open] function takes as input a signed message
// and a set of known verifiers. It decodes and verifies
// the message signatures and returns a [Note] structure
// containing the message text and (verified or unverified) signatures.
//
// # Signing Notes
//
// A [Signer] allows signing a text with a given key.
// It can report the name of the server and the hash of the key
// and can sign a raw text using that key.
//
// The standard implementation of a Signer is constructed
// by [NewSigner] starting from an encoded signer key, which is a
// plain text string of the form "PRIVATE+KEY+<name>+<hash>+<keydata>".
// Anyone with an encoded signer key can sign messages using that key,
// so it must be kept secret. The encoding begins with the literal text
// "PRIVATE+KEY" to avoid confusion with the public server key.
//
// The [Sign] function takes as input a Note and a list of Signers
// and returns an encoded, signed message.
//
// # Signed Note Format
//
// A signed note consists of a text ending in newline (U+000A),
// followed by a blank line (only a newline),
// followed by one or more signature lines of this form:
// em dash (U+2014), space (U+0020),
// server name, space, base64-encoded signature, newline.
//
// Signed notes must be valid UTF-8 and must not contain any
// ASCII control characters (those below U+0020) other than newline.
//
// A signature is a base64 encoding of 4+n bytes.
//
// The first four bytes in the signature are the uint32 key hash
// stored in big-endian order.
//
// The remaining n bytes are the result of using the specified key
// to sign the note text (including the final newline but not the
// separating blank line).
//
// # Generating Keys
//
// There is only one key type, Ed25519 with algorithm identifier 1.
// New key types may be introduced in the future as needed,
// although doing so will require deploying the new algorithms to all clients
// before starting to depend on them for signatures.
//
// The [GenerateKey] function generates and returns a new signer
// and corresponding verifier.
//
// # Example
//
// Here is a well-formed signed note:
//
//	If you think cryptography is the answer to your problem,
//	then you don't know what your problem is.
//
//	— PeterNeumann x08go/ZJkuBS9UG/SffcvIAQxVBtiFupLLr8pAcElZInNIuGUgYN1FFYC2pZSNXgKvqfqdngotpRZb6KE6RyyBwJnAM=
//
// It can be constructed and displayed using:
//
//	skey := "PRIVATE+KEY+PeterNeumann+c74f20a3+AYEKFALVFGyNhPJEMzD1QIDr+Y7hfZx09iUvxdXHKDFz"
//	text := "If you think cryptography is the answer to your problem,\n" +
//		"then you don't know what your problem is.\n"
//
//	signer, err := note.NewSigner(skey)
//	if err != nil {
//		log.Fatal(err)
//	}
//
//	msg, err := note.Sign(&note.Note{Text: text}, signer)
//	if err != nil {
//		log.Fatal(err)
//	}
//	os.Stdout.Write(msg)
//
// The note's text is two lines, including the final newline,
// and the text is purportedly signed by a server named
// "PeterNeumann". (Although server names are canonically
// base URLs, the only syntactic requirement is that they
// not contain spaces or newlines).
//
// If [Open] is given access to a [Verifiers] including the
// [Verifier] for this key, then it will succeed at verifying
// the encoded message and returning the parsed [Note]:
//
//	vkey := "PeterNeumann+c74f20a3+ARpc2QcUPDhMQegwxbzhKqiBfsVkmqq/LDE4izWy10TW"
//	msg := []byte("If you think cryptography is the answer to your problem,\n" +
//		"then you don't know what your problem is.\n" +
//		"\n" +
//		"— PeterNeumann x08go/ZJkuBS9UG/SffcvIAQxVBtiFupLLr8pAcElZInNIuGUgYN1FFYC2pZSNXgKvqfqdngotpRZb6KE6RyyBwJnAM=\n")
//
//	verifier, err := note.NewVerifier(vkey)
//	if err != nil {
//		log.Fatal(err)
//	}
//	verifiers := note.VerifierList(verifier)
//
//	n, err := note.Open([]byte(msg), verifiers)
//	if err != nil {
//		log.Fatal(err)
//	}
//	fmt.Printf("%s (%08x):\n%s", n.Sigs[0].Name, n.Sigs[0].Hash, n.Text)
//
// You can add your own signature to this message by re-signing the note:
//
//	skey, vkey, err := note.GenerateKey(rand.Reader, "EnochRoot")
//	if err != nil {
//		log.Fatal(err)
//	}
//	_ = vkey // give to verifiers
//
//	me, err := note.NewSigner(skey)
//	if err != nil {
//		log.Fatal(err)
//	}
//
//	msg, err := note.Sign(n, me)
//	if err != nil {
//		log.Fatal(err)
//	}
//	os.Stdout.Write(msg)
//
// This will print a doubly-signed message, like:
//
//	If you think cryptography is the answer to your problem,
//	then you don't know what your problem is.
//
//	— PeterNeumann x08go/ZJkuBS9UG/SffcvIAQxVBtiFupLLr8pAcElZInNIuGUgYN1FFYC2pZSNXgKvqfqdngotpRZb6KE6RyyBwJnAM=
//	— EnochRoot rwz+eBzmZa0SO3NbfRGzPCpDckykFXSdeX+MNtCOXm2/5n2tiOHp+vAF1aGrQ5ovTG01oOTGwnWLox33WWd1RvMc+QQ=

module note

import bytes
import crypto.ed25519
import crypto.sha256
import encoding.base64
import encoding.binary
import errors
import fmt
import io
import strconv
import strings
import unicode
import unicode.utf8

// A Verifier verifies messages signed with a specific key.
export interface Verifier {
    function name() -> string
    function key_hash() -> uint32
    function verify(msg: [byte], sig: [byte]) -> boolean
}

// A Signer signs messages using a specific key.
export interface Signer {
    function name() -> string
    function key_hash() -> uint32
    function sign(msg: [byte]) -> ([byte], Error)
}

// keyHash computes the key hash for the given server name and encoded public key.
function key_hash(name: string, key: [byte]) -> uint32 {
    let h = sha256::new()
    h.write((name as [byte]))
    h.write(("\n" as [byte]))
    h.write(key)
    let sum = h.sum(nil)
    return binary::big_endian.uint32(sum)
}

let err_verifier_id = errors::new("malformed verifier id")
let err_verifier_alg = errors::new("unknown verifier algorithm")
let err_verifier_hash = errors::new("invalid verifier hash")

const ALG_ED25519 = 1
const ALG_MLDSA44 = 6

// isValidName reports whether name is valid.
// It must be non-empty and not have any Unicode spaces or pluses.
function is_valid_name(name: string) -> boolean {
    return (name != "") and utf8::valid_string(name) and (strings::index_func(name, unicode::is_space) < 0) and not strings::contains(name, "+")
}

// NewVerifier constructs a new [Verifier] from an encoded verifier key.
export function new_verifier(mutable vkey: string) -> (Verifier, Error) {
    let (name, _tmp, _) = strings::cut(vkey, "+")
    vkey = _tmp
    let (hash16, key64, _) = strings::cut(vkey, "+")
    let (hash, err1) = strconv::parse_uint(hash16, 16, 32)
    let (mutable key, err2) = base64::std_encoding.decode_string(key64)
    if (hash16.length() != 8) or (err1 != nil) or (err2 != nil) or not is_valid_name(name) or (key.length() == 0) {
        return (nil, err_verifier_id)
    }
    if (hash as uint32) != key_hash(name, key) {
        return (nil, err_verifier_hash)
    }
    let mutable v = &Verifier_1 { name_field: name, hash: (hash as uint32) }
    let (alg, _tmp_1) = (key[0], key[1..])
    key = _tmp_1
    when alg is {
        _ => {
            return (nil, err_verifier_alg)
        }
        ALG_ED25519 => {
            if key.length() != 32 {
                return (nil, err_verifier_id)
            }
            v.verify_field = function(msg: [byte], sig: [byte]) -> boolean {
                return ed25519::verify(key, msg, sig)
            }
        }
        ALG_MLDSA44 => {
            let (verify, err) = mldsa44_verify(name, key)
            if err != nil {
                return (nil, err)
            }
            v.verify_field = verify
        }
    }
    return (v, nil)
}

// verifier is a trivial Verifier implementation.
struct Verifier_1 {
    name_field: string,
    hash: uint32,
    verify_field: ([byte], [byte]) -> boolean,
}

export function (v: &Verifier_1).name() -> string {
    return v.name_field
}

export function (v: &Verifier_1).key_hash() -> uint32 {
    return v.hash
}

export function (v: &Verifier_1).verify(msg: [byte], sig: [byte]) -> boolean {
    return v.verify_field(msg, sig)
}

// NewSigner constructs a new [Signer] from an encoded signer key.
export function new_signer(mutable skey: string) -> (Signer, Error) {
    let (priv1, _tmp, _) = strings::cut(skey, "+")
    skey = _tmp
    let (priv2, _tmp_1, _) = strings::cut(skey, "+")
    skey = _tmp_1
    let (name, _tmp_2, _) = strings::cut(skey, "+")
    skey = _tmp_2
    let (hash16, key64, _) = strings::cut(skey, "+")
    let (hash, err1) = strconv::parse_uint(hash16, 16, 32)
    let (mutable key, err2) = base64::std_encoding.decode_string(key64)
    if (priv1 != "PRIVATE") or (priv2 != "KEY") or (hash16.length() != 8) or (err1 != nil) or (err2 != nil) or not is_valid_name(name) or (key.length() == 0) {
        return (nil, err_signer_id)
    }
    let mutable s = &Signer_1 { name_field: name, hash: (hash as uint32) }
    let mutable pubkey: [byte] = nil
    let (alg, _tmp_3) = (key[0], key[1..])
    key = _tmp_3
    when alg is {
        _ => {
            return (nil, err_signer_alg)
        }
        ALG_ED25519 => {
            if key.length() != 32 {
                return (nil, err_signer_id)
            }
            key = ed25519::new_key_from_seed(key)
            pubkey = ([byte]) { ALG_ED25519 }.extend(key[32..])
            s.sign_field = function(msg: [byte]) -> ([byte], Error) {
                return (ed25519::sign(key, msg), nil)
            }
        }
        ALG_MLDSA44 => {
            let mutable err: Error = nil
            (pubkey, s.sign_field, err) = mldsa44_sign(name, key)
            if err != nil {
                return (nil, err)
            }
        }
    }
    if (hash as uint32) != key_hash(name, pubkey) {
        return (nil, err_signer_hash)
    }
    return (s, nil)
}

let err_signer_id = errors::new("malformed verifier id")
let err_signer_alg = errors::new("unknown verifier algorithm")
let err_signer_hash = errors::new("invalid verifier hash")

// signer is a trivial Signer implementation.
struct Signer_1 {
    name_field: string,
    hash: uint32,
    sign_field: ([byte]) -> ([byte], Error),
}

export function (s: &Signer_1).name() -> string {
    return s.name_field
}

export function (s: &Signer_1).key_hash() -> uint32 {
    return s.hash
}

export function (s: &Signer_1).sign(msg: [byte]) -> ([byte], Error) {
    return s.sign_field(msg)
}

// GenerateKey generates a signer and verifier key pair for a named server.
// The signer key skey is private and must be kept secret.
export function generate_key(rand: io::Reader, name: string) -> (string, string, Error) {
    let mutable skey: string = ""
    _ = skey
    let mutable vkey: string = ""
    _ = vkey
    let mutable err: Error = nil
    _ = err
    let (pub, priv, _tmp) = ed25519::generate_key(rand)
    err = _tmp
    if err != nil {
        return ("", "", err)
    }
    let pubkey = ([byte]) { ALG_ED25519 }.extend(pub)
    let privkey = ([byte]) { ALG_ED25519 }.extend(priv.seed())
    let h = key_hash(name, pubkey)
    skey = fmt::sprintf("PRIVATE+KEY+%s+%08x+%s", name, h, base64::std_encoding.encode_to_string(privkey))
    vkey = fmt::sprintf("%s+%08x+%s", name, h, base64::std_encoding.encode_to_string(pubkey))
    return (skey, vkey, nil)
}

// NewEd25519VerifierKey returns an encoded verifier key using the given name
// and Ed25519 public key.
export function new_ed25519_verifier_key(name: string, key: ed25519::PublicKey) -> (string, Error) {
    if key.length() != ed25519::PUBLIC_KEY_SIZE {
        return ("", fmt::errorf("invalid public key size %d, expected %d", key.length(), ed25519::PUBLIC_KEY_SIZE))
    }
    let pubkey = ([byte]) { ALG_ED25519 }.extend(key)
    let hash = key_hash(name, pubkey)
    let b64_key = base64::std_encoding.encode_to_string(pubkey)
    return (fmt::sprintf("%s+%08x+%s", name, hash, b64_key), nil)
}

// A Verifiers is a collection of known verifier keys.
export interface Verifiers {
    function verifier(name: string, hash: uint32) -> (Verifier, Error)
}

// An UnknownVerifierError indicates that the given key is not known.
// The Open function records signatures without associated verifiers as
// unverified signatures.
export struct UnknownVerifierError {
    export name: string `json:"Name"`,
    export key_hash: uint32 `json:"KeyHash"`,
}

export function (e: &UnknownVerifierError).error() -> string {
    return fmt::sprintf("unknown key %s+%08x", e.name, e.key_hash)
}

// An ambiguousVerifierError indicates that the given name and hash
// match multiple keys passed to [VerifierList].
// (If this happens, some malicious actor has taken control of the
// verifier list, at which point we may as well give up entirely,
// but we diagnose the problem instead.)
struct AmbiguousVerifierError {
    name: string,
    hash: uint32,
}

export function (e: &AmbiguousVerifierError).error() -> string {
    return fmt::sprintf("ambiguous key %s+%08x", e.name, e.hash)
}

// VerifierList returns a [Verifiers] implementation that uses the given list of verifiers.
export function verifier_list(list: [Verifier]...) -> Verifiers {
    let mutable m = make(VerifierMap)
    for v in list {
        let k = NameHash { name: v.name(), hash: v.key_hash() }
        m[k] = m[k].appending(v)
    }
    return m
}

struct NameHash {
    name: string,
    hash: uint32,
}

type VerifierMap = {NameHash: [Verifier]}

export function (m: VerifierMap).verifier(name: string, hash: uint32) -> (Verifier, Error) {
    let (v, ok) = m[NameHash { name: name, hash: hash }]
    if not ok {
        return (nil, &UnknownVerifierError { name: name, key_hash: hash })
    }
    if v.length() > 1 {
        return (nil, &AmbiguousVerifierError { name: name, hash: hash })
    }
    return (v[0], nil)
}

// A Note is a text and signatures.
export struct Note {
    export text: string `json:"Text"`,
    export sigs: [Signature] `json:"Sigs"`,
    export unverified_sigs: [Signature] `json:"UnverifiedSigs"`,
}

// A Signature is a single signature found in a note.
export struct Signature {
    export name: string `json:"Name"`,
    export hash: uint32 `json:"Hash"`,
    export base64: string `json:"Base64"`,
}

// An UnverifiedNoteError indicates that the note
// successfully parsed but had no verifiable signatures.
export struct UnverifiedNoteError {
    export note: &Note `json:"Note"`,
}

export function (e: &UnverifiedNoteError).error() -> string {
    return "note has no verifiable signatures"
}

// An InvalidSignatureError indicates that the given key was known
// and the associated Verifier rejected the signature.
export struct InvalidSignatureError {
    export name: string `json:"Name"`,
    export hash: uint32 `json:"Hash"`,
}

export function (e: &InvalidSignatureError).error() -> string {
    return fmt::sprintf("invalid signature for key %s+%08x", e.name, e.hash)
}

let err_malformed_note = errors::new("malformed note")
let err_invalid_signer = errors::new("invalid signer")
let err_mismatched_verifier = errors::new("verifier name or hash doesn't match signature")
let sig_split = ("\n\n" as [byte])
let sig_prefix = ("— " as [byte])

// Open opens and parses the message msg, checking signatures from the known verifiers.
//
// For each signature in the message, Open calls known.Verifier to find a verifier.
// If known.Verifier returns a verifier and the verifier accepts the signature,
// Open records the signature in the returned note's Sigs field.
// If known.Verifier returns a verifier but the verifier rejects the signature,
// Open returns an InvalidSignatureError.
// If known.Verifier returns an UnknownVerifierError,
// Open records the signature in the returned note's UnverifiedSigs field.
// If known.Verifier returns any other error, Open returns that error.
//
// If no known verifier has signed an otherwise valid note,
// Open returns an [UnverifiedNoteError].
// In this case, the unverified note can be fetched from inside the error.
export function open(msg: [byte], mutable known: Verifiers) -> (&Note, Error) {
    if known == nil {
        known = verifier_list()
    }
    {
        let mutable i = 0
        while i < msg.length() {
            let (r, size) = utf8::decode_rune(msg[i..])
            if ((r < 0x20) and (r != '\n')) or ((r == utf8::RUNE_ERROR) and (size == 1)) {
                return (nil, err_malformed_note)
            }
            i += size
        }
    }
    let split = bytes::last_index(msg, sig_split)
    if split < 0 {
        return (nil, err_malformed_note)
    }
    let (text, mutable sigs) = (msg[..<split + 1], msg[split + 2..])
    if (sigs.length() == 0) or (sigs[sigs.length() - 1] != '\n') {
        return (nil, err_malformed_note)
    }
    let mutable n = &Note { text: (text as string) }
    let mutable seen = ({NameHash: boolean})::new()
    let mutable seen_unverified = ({string: boolean})::new()
    let mutable num_sig = 0
    while sigs.length() > 0 {
        let mutable i_1 = bytes::index_byte(sigs, '\n')
        let mutable line = sigs[..<i_1]
        sigs = sigs[i_1 + 1..]
        if not bytes::has_prefix(line, sig_prefix) {
            return (nil, err_malformed_note)
        }
        line = line[sig_prefix.length()..]
        let (name, b64, _) = strings::cut((line as string), " ")
        let (mutable sig, mutable err) = base64::std_encoding.decode_string(b64)
        if (err != nil) or not is_valid_name(name) or (b64 == "") or (sig.length() < 5) {
            return (nil, err_malformed_note)
        }
        let hash = binary::big_endian.uint32(sig[0..<4])
        sig = sig[4..]
        {
            num_sig += 1
            if num_sig > 100 {
                return (nil, err_malformed_note)
            }
        }
        let (v, _tmp) = known.verifier(name, hash)
        err = _tmp
        {
            let (_, ok) = try_as<&UnknownVerifierError>(err)
            if ok {
                if seen_unverified[(line as string)] {
                    continue
                }
                seen_unverified[(line as string)] = true
                n.unverified_sigs = n.unverified_sigs.appending(Signature { name: name, hash: hash, base64: b64 })
                continue
            }
        }
        if err != nil {
            return (nil, err)
        }
        if (v.name() != name) or (v.key_hash() != hash) {
            return (nil, err_mismatched_verifier)
        }
        if seen[NameHash { name: name, hash: hash }] {
            continue
        }
        seen[NameHash { name: name, hash: hash }] = true
        let ok_1 = v.verify(text, sig)
        if not ok_1 {
            return (nil, &InvalidSignatureError { name: name, hash: hash })
        }
        n.sigs = n.sigs.appending(Signature { name: name, hash: hash, base64: b64 })
    }
    if n.sigs.length() == 0 {
        return (nil, &UnverifiedNoteError { note: n })
    }
    return (n, nil)
}

// Sign signs the note with the given signers and returns the encoded message.
// The new signatures from signers are listed in the encoded message after
// the existing signatures already present in n.Sigs.
// If any signer uses the same key as an existing signature,
// the existing signature is elided from the output.
export function sign(n: &Note, signers: [Signer]...) -> ([byte], Error) {
    let buf: bytes::Buffer = bytes::Buffer {}
    if not strings::has_suffix(n.text, "\n") {
        return (nil, err_malformed_note)
    }
    buf.write_string(n.text)
    let sigs: bytes::Buffer = bytes::Buffer {}
    let mutable have = ({NameHash: boolean})::new()
    for s in signers {
        let name = s.name()
        let hash = s.key_hash()
        have[NameHash { name: name, hash: hash }] = true
        if not is_valid_name(name) {
            return (nil, err_invalid_signer)
        }
        let (sig, err) = s.sign(buf.bytes())
        if err != nil {
            return (nil, err)
        }
        let hbuf: [byte; 4] = ([byte; 4])::zero()
        binary::big_endian.put_uint32(hbuf[..], hash)
        let b64 = base64::std_encoding.encode_to_string(hbuf[..].extend(sig))
        sigs.write_string("— ")
        sigs.write_string(name)
        sigs.write_string(" ")
        sigs.write_string(b64)
        sigs.write_string("\n")
    }
    buf.write_string("\n")
    for list in ([[Signature]]) { n.sigs, n.unverified_sigs } {
        for sig_1 in list {
            let (name_1, hash_1) = (sig_1.name, sig_1.hash)
            if not is_valid_name(name_1) {
                return (nil, err_malformed_note)
            }
            if have[NameHash { name: name_1, hash: hash_1 }] {
                continue
            }
            let (raw, err_1) = base64::std_encoding.decode_string(sig_1.base64)
            if (err_1 != nil) or (raw.length() < 4) or (binary::big_endian.uint32(raw) != hash_1) {
                return (nil, err_malformed_note)
            }
            buf.write_string("— ")
            buf.write_string(sig_1.name)
            buf.write_string(" ")
            buf.write_string(sig_1.base64)
            buf.write_string("\n")
        }
    }
    buf.write(sigs.bytes())
    return (buf.bytes(), nil)
}
