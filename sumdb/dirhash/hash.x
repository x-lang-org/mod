// Copyright 2018 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

// Package dirhash defines hashes over directory trees.
// These hashes are recorded in go.sum files and in the Go checksum database,
// to allow verifying that a newly-downloaded module has the expected content.

module dirhash

import archive.zip
import crypto.sha256
import encoding.base64
import errors
import fmt
import io
import os
import path.filepath
import slices
import strings

// DefaultHash is the default hash function used in new go.sum entries.
export let default_hash: Hash = hash1

// A Hash is a directory hash function.
// It accepts a list of files along with a function that opens the content of each file.
// It opens, reads, hashes, and closes each file and returns the overall directory hash.
export type Hash = (files: [string], open: (string) -> (io::ReadCloser, Error)) -> (string, Error)

// Hash1 is the "h1:" directory hash function, using SHA-256.
//
// Hash1 is "h1:" followed by the base64-encoded SHA-256 hash of a summary
// prepared as if by the Unix command:
//
//	sha256sum $(find . -type f | sort) | sha256sum
//
// More precisely, the hashed summary contains a single line for each file in the list,
// ordered by [slices.Sort] applied to the file names, where each line consists of
// the hexadecimal SHA-256 hash of the file content,
// two spaces (U+0020), the file name, and a newline (U+000A).
//
// File names with newlines (U+000A) are disallowed.
export function hash1(mutable files: [string], open: (string) -> (io::ReadCloser, Error)) -> (string, Error) {
    let h_1 = sha256::new()
    files = (nil as [string]).extend(files)
    slices::sort(files)
    for file in files {
        if strings::contains(file, "\n") {
            return ("", errors::new("dirhash: filenames with newlines are not supported"))
        }
        let (r, mutable err) = open(file)
        if err != nil {
            return ("", err)
        }
        let hf = sha256::new()
        (_, err) = io::copy(hf, r)
        r.close()
        if err != nil {
            return ("", err)
        }
        fmt::fprintf(h_1, "%x  %s\n", hf.sum(nil), file)
    }
    return ("h1:" + base64::std_encoding.encode_to_string(h_1.sum(nil)), nil)
}

// HashDir returns the hash of the local file system directory dir,
// replacing the directory name itself with prefix in the file names
// used in the hash function.
export function hash_dir(dir: string, prefix: string, hash: Hash) -> (string, Error) {
    let (files, err) = dir_files(dir, prefix)
    if err != nil {
        return ("", err)
    }
    let os_open = function(name: string) -> (io::ReadCloser, Error) {
        return os::open(filepath::join(dir, strings::trim_prefix(name, prefix)))
    }
    return hash(files, os_open)
}

// DirFiles returns the list of files in the tree rooted at dir,
// replacing the directory name dir with prefix in each name.
// The resulting names always use forward slashes.
export function dir_files(mutable dir: string, prefix: string) -> ([string], Error) {
    let mutable files: [string] = nil
    dir = filepath::clean(dir)
    let err_1 = filepath::walk(dir, function(file: string, info: os::FileInfo, err: Error) -> Error {
        if err != nil {
            return err
        }
        if info.is_dir() {
            return nil
        } else if file == dir {
            return fmt::errorf("%s is not a directory", dir)
        }
        let mutable rel = file
        if dir != "." {
            rel = file[dir.length() + 1..]
        }
        let f = filepath::join(prefix, rel)
        files = files.appending(filepath::to_slash(f))
        return nil
    })
    if err_1 != nil {
        return (nil, err_1)
    }
    return (files, nil)
}

// HashZip returns the hash of the file content in the named zip file.
// Only the file names and their contents are included in the hash:
// the exact zip file format encoding, compression method,
// per-file modification times, and other metadata are ignored.
export function hash_zip(zipfile: string, hash: Hash) -> (string, Error) {
    let (z, err) = zip::open_reader(zipfile)
    if err != nil {
        return ("", err)
    }
    defer z.close()
    let mutable files: [string] = nil
    let mutable zfiles = ({string: &zip::File})::new()
    for file in z.reader.file {
        files = files.appending(file.file_header.name)
        zfiles[file.file_header.name] = file
    }
    let zip_open = function(name: string) -> (io::ReadCloser, Error) {
        let f = zfiles[name]
        if f == nil {
            return (nil, fmt::errorf("file %q not found in zip", name))
        }
        return f.open()
    }
    return hash(files, zip_open)
}
