// Copyright 2019 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module tlog

import bytes
import encoding.base64
import errors
import fmt
import strconv
import strings
import unicode.utf8

// A Tree is a tree description, to be signed by a go.sum database server.
export struct Tree {
    export n: int64 `json:"N"`,
    export hash: Hash `json:"Hash"`,
}

// FormatTree formats a tree description for inclusion in a note.
//
// The encoded form is three lines, each ending in a newline (U+000A):
//
//	go.sum database tree
//	N
//	Hash
//
// where N is in decimal and Hash is in base64.
//
// A future backwards-compatible encoding may add additional lines,
// which the parser can ignore.
// A future backwards-incompatible encoding would use a different
// first line (for example, "go.sum database tree v2").
export function format_tree(tree: Tree) -> [byte] {
    return fmt::appendf(nil, "go.sum database tree\n%d\n%s\n", tree.n, tree.hash)
}

let err_malformed_tree = errors::new("malformed tree note")

let tree_prefix = ("go.sum database tree\n" as [byte])

// ParseTree parses a formatted tree root description.
export function parse_tree(text: [byte]) -> (Tree, Error) {
    let mutable err: Error = nil
    _ = err
    if not bytes::has_prefix(text, tree_prefix) or (bytes::count(text, ("\n" as [byte])) < 3) or (text.length() > 1e6) {
        return (Tree {}, err_malformed_tree)
    }
    let lines = strings::split_n((text as string), "\n", 4)
    let (n, _tmp) = strconv::parse_int(lines[1], 10, 64)
    err = _tmp
    if (err != nil) or (n < 0) or (lines[1] != strconv::format_int(n, 10)) {
        return (Tree {}, err_malformed_tree)
    }
    let (h, _tmp_1) = base64::std_encoding.decode_string(lines[2])
    err = _tmp_1
    if (err != nil) or (h.length() != HASH_SIZE) {
        return (Tree {}, err_malformed_tree)
    }
    let hash: Hash = ([byte; HASH_SIZE])::zero()
    hash[..].copy_from(h)
    return (Tree { n: n, hash: hash }, nil)
}

let err_malformed_record = errors::new("malformed record data")

// FormatRecord formats a record for serving to a client
// in a lookup response.
//
// The encoded form is the record ID as a single number,
// then the text of the record, and then a terminating blank line.
// Record text must be valid UTF-8 and must not contain any ASCII control
// characters (those below U+0020) other than newline (U+000A).
// It must end in a terminating newline and not contain any blank lines.
//
// Responses to data tiles consist of concatenated formatted records from each of
// which the first line, with the record ID, is removed.
export function format_record(id: int64, text: [byte]) -> ([byte], Error) {
    let mutable msg: [byte] = nil
    _ = msg
    if not is_valid_record_text(text) {
        return (nil, err_malformed_record)
    }
    msg = fmt::appendf(nil, "%d\n", id)
    msg = msg.extend(text)
    msg = msg.appending('\n')
    return (msg, nil)
}

// isValidRecordText reports whether text is syntactically valid record text.
function is_valid_record_text(text: [byte]) -> boolean {
    let mutable last: character = 0
    {
        let mutable i = 0
        while i < text.length() {
            let (r, size) = utf8::decode_rune(text[i..])
            if ((r < 0x20) and (r != '\n')) or ((r == utf8::RUNE_ERROR) and (size == 1)) or ((last == '\n') and (r == '\n')) {
                return false
            }
            i += size
            last = r
        }
    }
    if last != '\n' {
        return false
    }
    return true
}

// ParseRecord parses a record description at the start of text,
// stopping immediately after the terminating blank line.
// It returns the record id, the record text, and the remainder of text.
export function parse_record(mutable msg: [byte]) -> (int64, [byte], [byte], Error) {
    let mutable id: int64 = 0
    _ = id
    let mutable text: [byte] = nil
    _ = text
    let mutable rest: [byte] = nil
    _ = rest
    let mutable err: Error = nil
    _ = err
    let mutable i = bytes::index_byte(msg, '\n')
    if i < 0 {
        return (0, nil, nil, err_malformed_record)
    }
    (id, err) = strconv::parse_int((msg[..<i] as string), 10, 64)
    if err != nil {
        return (0, nil, nil, err_malformed_record)
    }
    msg = msg[i + 1..]
    i = bytes::index(msg, ("\n\n" as [byte]))
    if i < 0 {
        return (0, nil, nil, err_malformed_record)
    }
    (text, rest) = (msg[..<i + 1], msg[i + 2..])
    if not is_valid_record_text(text) {
        return (0, nil, nil, err_malformed_record)
    }
    return (id, text, rest, nil)
}
