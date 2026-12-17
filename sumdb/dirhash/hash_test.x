// Copyright 2018 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module dirhash

import archive.zip
import crypto.sha256
import encoding.base64
import fmt
import io
import os
import path.filepath
import strings
import testing

function h(s: string) -> string {
    return fmt::sprintf("%x", sha256::sum256((s as [byte])))
}

function htop(k: string, s: string) -> string {
    let sum = sha256::sum256((s as [byte]))
    return k + ":" + base64::std_encoding.encode_to_string(sum[..])
}

export function test_hash1(t: &testing::T) {
    let files = ([string]) { "xyz", "abc" }
    let open = function(name: string) -> (io::ReadCloser, Error) {
        return (io::nop_closer(strings::new_reader("data for " + name)), nil)
    }
    let want = htop("h1", fmt::sprintf("%s  %s\n%s  %s\n", h("data for abc"), "abc", h("data for xyz"), "xyz"))
    let (out, mutable err) = hash1(files, open)
    if err != nil {
        t.fatal(err)
    }
    if out != want {
        t.errorf("Hash1(...) = %s, want %s", out, want)
    }
    (_, err) = hash1(([string]) { "xyz", "a\nbc" }, open)
    if err == nil {
        t.error("Hash1: expected error on newline in filenames")
    }
}

export function test_hash_dir(t: &testing::T) {
    let dir = t.temp_dir()
    {
        let err = os::write_file(filepath::join(dir, "xyz"), ("data for xyz" as [byte]), 0666)
        if err != nil {
            t.fatal(err)
        }
    }
    {
        let err_1 = os::write_file(filepath::join(dir, "abc"), ("data for abc" as [byte]), 0666)
        if err_1 != nil {
            t.fatal(err_1)
        }
    }
    let want = htop("h1", fmt::sprintf("%s  %s\n%s  %s\n", h("data for abc"), "prefix/abc", h("data for xyz"), "prefix/xyz"))
    let (out, err_2) = hash_dir(dir, "prefix", hash1)
    if err_2 != nil {
        t.fatalf("HashDir: %v", err_2)
    }
    if out != want {
        t.errorf("HashDir(...) = %s, want %s", out, want)
    }
}

export function test_hash_zip(t: &testing::T) {
    let (f, mutable err) = os::create_temp(t.temp_dir(), "dirhash-test-")
    if err != nil {
        t.fatal(err)
    }
    defer f.close()
    let z = zip::new_writer(f)
    let (mutable w, _tmp) = z.create("prefix/xyz")
    err = _tmp
    if err != nil {
        t.fatal(err)
    }
    w.write(("data for xyz" as [byte]))
    (w, err) = z.create("prefix/abc")
    if err != nil {
        t.fatal(err)
    }
    w.write(("data for abc" as [byte]))
    {
        let mutable err_1 = z.close()
        if err_1 != nil {
            t.fatal(err_1)
        }
    }
    {
        let mutable err_2 = f.close()
        if err_2 != nil {
            t.fatal(err_2)
        }
    }
    let want = htop("h1", fmt::sprintf("%s  %s\n%s  %s\n", h("data for abc"), "prefix/abc", h("data for xyz"), "prefix/xyz"))
    let (out, _tmp_1) = hash_zip(f.name(), hash1)
    err = _tmp_1
    if err != nil {
        t.fatalf("HashDir: %v", err)
    }
    if out != want {
        t.errorf("HashDir(...) = %s, want %s", out, want)
    }
}

export function test_dir_files(t: &testing::T) {
    t.run("valid directory with files", function(t_1: &testing::T) {
        let dir = t_1.temp_dir()
        {
            let err = os::write_file(filepath::join(dir, "xyz"), ("data for xyz" as [byte]), 0666)
            if err != nil {
                t_1.fatal(err)
            }
        }
        {
            let err_1 = os::write_file(filepath::join(dir, "abc"), ("data for abc" as [byte]), 0666)
            if err_1 != nil {
                t_1.fatal(err_1)
            }
        }
        {
            let err_2 = os::mkdir(filepath::join(dir, "subdir"), 0777)
            if err_2 != nil {
                t_1.fatal(err_2)
            }
        }
        {
            let err_3 = os::write_file(filepath::join(dir, "subdir", "xyz"), ("data for subdir xyz" as [byte]), 0666)
            if err_3 != nil {
                t_1.fatal(err_3)
            }
        }
        let prefix = "foo/bar@v2.3.4"
        let (out, err_4) = dir_files(dir, prefix)
        if err_4 != nil {
            t_1.fatalf("DirFiles: %v", err_4)
        }
        for file in out {
            if not strings::has_prefix(file, prefix) {
                t_1.errorf("Dir file = %s, want prefix %s", file, prefix)
            }
        }
    })
    t.run("invalid directory", function(t_2: &testing::T) {
        let path = filepath::join(t_2.temp_dir(), "not-a-directory.txt")
        {
            let err_5 = os::write_file(path, ("This is a file." as [byte]), 0644)
            if err_5 != nil {
                t_2.fatal(err_5)
            }
        }
        defer os::remove_all(path)
        let (out_1, err_6) = dir_files(path, "")
        if err_6 == nil {
            t_2.errorf("DirFiles(...) = %v, expected an error", err_6)
        }
        if out_1.length() > 0 {
            t_2.errorf("DirFiles(...) = unexpected files %s", out_1)
        }
    })
}
