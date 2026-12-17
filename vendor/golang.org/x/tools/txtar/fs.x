// Copyright 2024 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module txtar

import errors
import fmt
import io
import io.fs as fs_pkg
import path
import slices
import time

// FS returns the file system form of an Archive.
// It returns an error if any of the file names in the archive
// are not valid file system names.
// The archive must not be modified while the FS is in use.
//
// If the file system detects that it has been modified, calls to the
// file system return an ErrModified error.
export function fs(a: &Archive) -> (fs_pkg::FS, Error) {
    let root = &Node { Fileinfo: Fileinfo { path: ".", mode_field: READ_ONLY_DIR } }
    let fsys = &Filesystem { ar: a, nodes: ({string: &Node}) { root.path: root } }
    {
        let err = init_files(fsys)
        if err != nil {
            return (nil, fmt::errorf("cannot create fs.FS from txtar.Archive: %s", err))
        }
    }
    return (fsys, nil)
}

const READ_ONLY: fs_pkg::FileMode = 0o444
const READ_ONLY_DIR = READ_ONLY | fs_pkg::MODE_DIR

// ErrModified indicates that file system returned by FS
// noticed that the underlying archive has been modified
// since the call to FS. Detection of modification is best effort,
// to help diagnose misuse of the API, and is not guaranteed.
export let err_modified: Error = errors::new("txtar.Archive has been modified during txtar.FS")

// A filesystem is a simple in-memory file system for txtar archives,
// represented as a map from valid path names to information about the
// files or directories they represent.
//
// File system operations are read only. Modifications to the underlying
// *Archive may race. To help prevent this, the filesystem tries
// to detect modification during Open and return ErrModified if it
// is able to detect a modification.
struct Filesystem {
    ar: &Archive,
    nodes: {string: &Node},
}

// node is a file or directory in the tree of a filesystem.
struct Node {
    private Fileinfo,
    idx: integer,
    entries: [fs_pkg::DirEntry],
}

let _: fs_pkg::FS = (nil as (&Filesystem))

let _: fs_pkg::DirEntry = (nil as (&Node))

// initFiles initializes fsys from fsys.ar.Files. Returns an error if there are any
// invalid file names or collisions between file or directories.
function init_files(fsys: &Filesystem) -> Error {
    for (idx, file) in fsys.ar.files {
        let name = file.name
        if not fs_pkg::valid_path(name) {
            return fmt::errorf("file %q is an invalid path", name)
        }
        let n = &Node { idx: idx, Fileinfo: Fileinfo { path: name, size_field: file.data.length(), mode_field: READ_ONLY } }
        {
            let err = insert(fsys, n)
            if err != nil {
                return err
            }
        }
    }
    return nil
}

// insert adds node n as an entry to its parent directory within the filesystem.
function insert(mutable fsys: &Filesystem, n: &Node) -> Error {
    {
        let m = fsys.nodes[n.path]
        if m != nil {
            return fmt::errorf("duplicate path %q", n.path)
        }
    }
    fsys.nodes[n.path] = n
    let (mutable parent, err) = directory(fsys, path::dir(n.path))
    if err != nil {
        return err
    }
    parent.entries = parent.entries.appending(n)
    return nil
}

// directory returns the directory node with the path dir and lazily-creates it
// if it does not exist.
function directory(fsys: &Filesystem, dir: string) -> (&Node, Error) {
    {
        let m = fsys.nodes[dir]
        if (m != nil) and m.is_dir() {
            return (m, nil)
        }
    }
    let n = &Node { Fileinfo: Fileinfo { path: dir, mode_field: READ_ONLY_DIR } }
    {
        let err = insert(fsys, n)
        if err != nil {
            return (nil, err)
        }
    }
    return (n, nil)
}

// dataOf returns the data associated with the file t.
// May return ErrModified if fsys.ar has been modified.
function data_of(fsys: &Filesystem, n: &Node) -> ([byte], Error) {
    if n.idx >= fsys.ar.files.length() {
        return (nil, err_modified)
    }
    let f = fsys.ar.files[n.idx]
    if (f.name != n.path) or (f.data.length() != n.size_field) {
        return (nil, err_modified)
    }
    return (f.data, nil)
}

export function (fsys: &Filesystem).open(name: string) -> (fs_pkg::File, Error) {
    if not fs_pkg::valid_path(name) {
        return (nil, (function() -> &fs_pkg::PathError { let mutable v = fs_pkg::PathError { op: "open", path: name, err: fs_pkg::err_invalid }; return &v })())
    }
    let n = fsys.nodes[name]
    when {
        (n == nil) => {
            return (nil, (function() -> &fs_pkg::PathError { let mutable v = fs_pkg::PathError { op: "open", path: name, err: fs_pkg::err_not_exist }; return &v })())
        }
        n.is_dir() => {
            return (&OpenDir { Fileinfo: n.Fileinfo, entries: n.entries }, nil)
        }
        _ => {
            let (data, err) = data_of(fsys, n)
            if err != nil {
                return (nil, err)
            }
            return (&OpenFile { Fileinfo: n.Fileinfo, data: data }, nil)
        }
    }
}

export function (fsys: &Filesystem).read_file(name: string) -> ([byte], Error) {
    let (file, err) = fsys.open(name)
    if err != nil {
        return (nil, err)
    }
    {
        let (file_1, ok) = try_as<&OpenFile>(file)
        if ok {
            return (slices::clone(file_1.data), nil)
        }
    }
    return (nil, (function() -> &fs_pkg::PathError { let mutable v = fs_pkg::PathError { op: "read", path: name, err: fs_pkg::err_invalid }; return &v })())
}

// A fileinfo implements fs.FileInfo and fs.DirEntry for a given archive file.
struct Fileinfo {
    path: string,
    size_field: integer,
    mode_field: fs_pkg::FileMode,
}

let _: fs_pkg::FileInfo = (nil as (&Fileinfo))

let _: fs_pkg::DirEntry = (nil as (&Fileinfo))

export function (i: &Fileinfo).name() -> string {
    return path::base(i.path)
}

export function (i: &Fileinfo).size() -> int64 {
    return (i.size_field as int64)
}

export function (i: &Fileinfo).mode() -> fs_pkg::FileMode {
    return i.mode_field
}

export function (i: &Fileinfo).type() -> fs_pkg::FileMode {
    return i.mode_field.type()
}

export function (i: &Fileinfo).mod_time() -> time::Time {
    return time::Time {}
}

export function (i: &Fileinfo).is_dir() -> boolean {
    return (i.mode_field & fs_pkg::MODE_DIR) != 0
}

export function (i: &Fileinfo).sys() -> any {
    return nil
}

export function (i: &Fileinfo).info() -> (fs_pkg::FileInfo, Error) {
    return (i, nil)
}

// An openFile is a regular (non-directory) fs.File open for reading.
struct OpenFile {
    private Fileinfo,
    data: [byte],
    offset: int64,
}

let _: fs_pkg::File = (nil as (&OpenFile))

export function (f: &OpenFile).stat() -> (fs_pkg::FileInfo, Error) {
    return (&f.Fileinfo, nil)
}

export function (f: &OpenFile).close() -> Error {
    return nil
}

export function (mutable f: &OpenFile).read(b: [byte]) -> (integer, Error) {
    if f.offset >= (f.data.length() as int64) {
        return (0, io::eof)
    }
    if f.offset < 0 {
        return (0, (function() -> &fs_pkg::PathError { let mutable v = fs_pkg::PathError { op: "read", path: f.path, err: fs_pkg::err_invalid }; return &v })())
    }
    let n = b.copy_from(f.data[f.offset..])
    f.offset += (n as int64)
    return (n, nil)
}

export function (mutable f: &OpenFile).seek(mutable offset: int64, whence: integer) -> (int64, Error) {
    when whence is {
        0 => {
        }
        1 => {
            offset += f.offset
        }
        2 => {
            offset += (f.data.length() as int64)
        }
    }
    if (offset < 0) or (offset > (f.data.length() as int64)) {
        return (0, (function() -> &fs_pkg::PathError { let mutable v = fs_pkg::PathError { op: "seek", path: f.path, err: fs_pkg::err_invalid }; return &v })())
    }
    f.offset = offset
    return (offset, nil)
}

export function (f: &OpenFile).read_at(b: [byte], offset: int64) -> (integer, Error) {
    if (offset < 0) or (offset > (f.data.length() as int64)) {
        return (0, (function() -> &fs_pkg::PathError { let mutable v = fs_pkg::PathError { op: "read", path: f.path, err: fs_pkg::err_invalid }; return &v })())
    }
    let n = b.copy_from(f.data[offset..])
    if n < b.length() {
        return (n, io::eof)
    }
    return (n, nil)
}

// A openDir is a directory fs.File (so also an fs.ReadDirFile) open for reading.
struct OpenDir {
    private Fileinfo,
    entries: [fs_pkg::DirEntry],
    offset: integer,
}

let _: fs_pkg::ReadDirFile = (nil as (&OpenDir))

export function (d: &OpenDir).stat() -> (fs_pkg::FileInfo, Error) {
    return (&d.Fileinfo, nil)
}

export function (d: &OpenDir).close() -> Error {
    return nil
}

export function (d: &OpenDir).read(b: [byte]) -> (integer, Error) {
    return (0, (function() -> &fs_pkg::PathError { let mutable v = fs_pkg::PathError { op: "read", path: d.path, err: fs_pkg::err_invalid }; return &v })())
}

export function (mutable d: &OpenDir).read_dir(count: integer) -> ([fs_pkg::DirEntry], Error) {
    let mutable n = d.entries.length() - d.offset
    if (n == 0) and (count > 0) {
        return (nil, io::eof)
    }
    if (count > 0) and (n > count) {
        n = count
    }
    let list = ([fs_pkg::DirEntry])::with_length(n)
    list.copy_from(d.entries[d.offset..<d.offset + n])
    d.offset += n
    return (list, nil)
}
