// Copyright 2018 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

// Package txtar implements a trivial text-based file archive format.
//
// The goals for the format are:
//
//   - be trivial enough to create and edit by hand.
//   - be able to store trees of text files describing go command test cases.
//   - diff nicely in git history and code reviews.
//
// Non-goals include being a completely general archive format,
// storing binary data, storing file modes, storing special files like
// symbolic links, and so on.
//
// # Txtar format
//
// A txtar archive is zero or more comment lines and then a sequence of file entries.
// Each file entry begins with a file marker line of the form "-- FILENAME --"
// and is followed by zero or more file content lines making up the file data.
// The comment or file content ends at the next file marker line.
// The file marker line must begin with the three-byte sequence "-- "
// and end with the three-byte sequence " --", but the enclosed
// file name can be surrounding by additional white space,
// all of which is stripped.
//
// If the txtar file is missing a trailing newline on the final line,
// parsers should consider a final newline to be present anyway.
//
// There are no possible syntax errors in a txtar archive.

module txtar

import bytes
import fmt
import os
import strings

// An Archive is a collection of files.
export struct Archive {
    export comment: [byte] `json:"Comment"`,
    export files: [File] `json:"Files"`,
}

// A File is a single file in an archive.
export struct File {
    export name: string `json:"Name"`,
    export data: [byte] `json:"Data"`,
}

// Format returns the serialized form of an Archive.
// It is assumed that the Archive data structure is well-formed:
// a.Comment and all a.File[i].Data contain no file marker lines,
// and all a.File[i].Name is non-empty.
export function format(a: &Archive) -> [byte] {
    let buf: bytes::Buffer = bytes::Buffer {}
    buf.write(fix_nl(a.comment))
    for f in a.files {
        fmt::fprintf(&buf, "-- %s --\n", f.name)
        buf.write(fix_nl(f.data))
    }
    return buf.bytes()
}

// ParseFile parses the named file as an archive.
export function parse_file(file: string) -> (&Archive, Error) {
    let (data, err) = os::read_file(file)
    if err != nil {
        return (nil, err)
    }
    return (parse(data), nil)
}

// Parse parses the serialized form of an Archive.
// The returned Archive holds slices of data.
export function parse(mutable data: [byte]) -> &Archive {
    let mutable a = &Archive {}
    let mutable name: string = ""
    (a.comment, name, data) = find_file_marker(data)
    while name != "" {
        let mutable f = File { name: name, data: nil }
        (f.data, name, data) = find_file_marker(data)
        a.files = a.files.appending(f)
    }
    return a
}

let newline_marker = ("\n-- " as [byte])
let marker = ("-- " as [byte])
let marker_end = (" --" as [byte])

// findFileMarker finds the next file marker in data,
// extracts the file name, and returns the data before the marker,
// the file name, and the data after the marker.
// If there is no next marker, findFileMarker returns before = fixNL(data), name = "", after = nil.
function find_file_marker(data: [byte]) -> ([byte], string, [byte]) {
    let mutable name: string = ""
    _ = name
    let mutable after: [byte] = nil
    _ = after
    let mutable i: integer = 0
    loop {
        {
            (name, after) = is_marker(data[i..])
            if name != "" {
                return (data[..<i], name, after)
            }
        }
        let j = bytes::index(data[i..], newline_marker)
        if j < 0 {
            return (fix_nl(data), "", nil)
        }
        i += j + 1
    }
}

// isMarker checks whether data begins with a file marker line.
// If so, it returns the name from the line and the data after the line.
// Otherwise it returns name == "" with an unspecified after.
function is_marker(mutable data: [byte]) -> (string, [byte]) {
    let mutable after: [byte] = nil
    _ = after
    if not bytes::has_prefix(data, marker) {
        return ("", nil)
    }
    {
        let i = bytes::index_byte(data, '\n')
        if i >= 0 {
            (data, after) = (data[..<i], data[i + 1..])
            if data[i - 1] == '\r' {
                data = data[..<i - 1]
            }
        }
    }
    if not (bytes::has_suffix(data, marker_end) and (data.length() >= (marker.length() + marker_end.length()))) {
        return ("", nil)
    }
    return (strings::trim_space((data[marker.length()..<data.length() - marker_end.length()] as string)), after)
}

// If data is empty or ends in \n, fixNL returns data.
// Otherwise fixNL returns a new slice consisting of data with a final \n added.
function fix_nl(data: [byte]) -> [byte] {
    if (data.length() == 0) or (data[data.length() - 1] == '\n') {
        return data
    }
    let mutable d = ([byte])::with_length(data.length() + 1)
    d.copy_from(data)
    d[data.length()] = '\n'
    return d
}
