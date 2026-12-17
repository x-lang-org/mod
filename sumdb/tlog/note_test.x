// Copyright 2019 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module tlog

import strings
import testing

export function test_format_tree(t: &testing::T) {
    let n = (123456789012 as int64)
    let h = record_hash(("hello world" as [byte]))
    let golden = "go.sum database tree\n123456789012\nTszzRgjTG6xce+z2AG31kAXYKBgQVtCSCE40HmuwBb0=\n"
    let b = format_tree(Tree { n: n, hash: h })
    if (b as string) != golden {
        t.errorf("FormatTree(...) = %q, want %q", b, golden)
    }
}

export function test_parse_tree(t: &testing::T) {
    let in = "go.sum database tree\n123456789012\nTszzRgjTG6xce+z2AG31kAXYKBgQVtCSCE40HmuwBb0=\n"
    let gold_h = record_hash(("hello world" as [byte]))
    let gold_n = (123456789012 as int64)
    let (tree, err) = parse_tree((in as [byte]))
    if (tree.n != gold_n) or (tree.hash != gold_h) or (err != nil) {
        t.fatalf("ParseTree(...) = Tree{%d, %v}, %v, want Tree{%d, %v}, nil", tree.n, tree.hash, err, gold_n, gold_h)
    }
    let bad_trees = ([string]) { "not-" + in, "go.sum database tree\n0xabcdef\nTszzRgjTG6xce+z2AG31kAXYKBgQVtCSCE40HmuwBb0=\n", "go.sum database tree\n123456789012\nTszzRgjTG6xce+z2AG31kAXYKBgQVtCSCE40HmuwBTOOBIG=\n" }
    for bad in bad_trees {
        let (_, err_1) = parse_tree((bad as [byte]))
        if err_1 == nil {
            t.fatalf("ParseTree(%q) succeeded, want failure", in)
        }
    }
    let good_trees = ([string]) { in + "JOE", in + "JOE\n", in + strings::repeat("JOE\n", 1000) }
    for good in good_trees {
        let (_, err_2) = parse_tree((good as [byte]))
        if (tree.n != gold_n) or (tree.hash != gold_h) or (err_2 != nil) {
            t.fatalf("ParseTree(...+%q) = Tree{%d, %v}, %v, want Tree{%d, %v}, nil", good[in.length()..], tree.n, tree.hash, err_2, gold_n, gold_h)
        }
    }
}

export function test_format_record(t: &testing::T) {
    let id = (123456789012 as int64)
    let text = "hello, world\n"
    let golden = "123456789012\nhello, world\n\n"
    let (msg, err) = format_record(id, (text as [byte]))
    if err != nil {
        t.fatalf("FormatRecord: %v", err)
    }
    if (msg as string) != golden {
        t.fatalf("FormatRecord(...) = %q, want %q", msg, golden)
    }
    let bad_texts = ([string]) { "", "hello\nworld", "hello\n\nworld\n", "hello\x01world\n" }
    for bad in bad_texts {
        let (msg_1, err_1) = format_record(id, (bad as [byte]))
        if err_1 == nil {
            t.errorf("FormatRecord(id, %q) = %q, want error", bad, msg_1)
        }
    }
}

export function test_parse_record(t: &testing::T) {
    let mutable in = "123456789012\nhello, world\n\njunk on end\x01\xff"
    let gold_id = (123456789012 as int64)
    let gold_text = "hello, world\n"
    let gold_rest = "junk on end\x01\xff"
    let (mutable id, mutable text, mutable rest, mutable err) = parse_record((in as [byte]))
    if (id != gold_id) or ((text as string) != gold_text) or ((rest as string) != gold_rest) or (err != nil) {
        t.fatalf("ParseRecord(%q) = %d, %q, %q, %v, want %d, %q, %q, nil", in, id, text, rest, err, gold_id, gold_text, gold_rest)
    }
    in = "123456789012\nhello, world\n\n"
    (id, text, rest, err) = parse_record((in as [byte]))
    if (id != gold_id) or ((text as string) != gold_text) or (rest.length() != 0) or (err != nil) {
        t.fatalf("ParseRecord(%q) = %d, %q, %q, %v, want %d, %q, %q, nil", in, id, text, rest, err, gold_id, gold_text, "")
    }
    if rest == nil {
        t.fatalf("ParseRecord(%q): rest = []byte(nil), want []byte{}", in)
    }
    let bad_records = ([string]) { "not-" + in, "123\nhello\x01world\n\n", "123\nhello\xffworld\n\n", "123\nhello world\n", "0x123\nhello world\n\n" }
    for bad in bad_records {
        let (mutable id_1, mutable text_1, mutable rest_1, mutable err_1) = parse_record((bad as [byte]))
        if err_1 == nil {
            t.fatalf("ParseRecord(%q) = %d, %q, %q, nil, want error", in, id_1, text_1, rest_1)
        }
    }
}

// FuzzParseTree tests that ParseTree never crashes
export function fuzz_parse_tree(f: &testing::F) {
    f.add(("go.sum database tree\n123456789012\nTszzRgjTG6xce+z2AG31kAXYKBgQVtCSCE40HmuwBb0=\n" as [byte]))
    f.fuzz(function(t: &testing::T, text: [byte]) {
        parse_tree(text)
    })
}

// FuzzParseRecord tests that ParseRecord never crashes
export function fuzz_parse_record(f: &testing::F) {
    f.add(("12345\nhello\n\n" as [byte]))
    f.fuzz(function(t: &testing::T, msg: [byte]) {
        parse_record(msg)
    })
}
