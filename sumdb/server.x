// Copyright 2019 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

// Package sumdb implements the HTTP protocols for serving or accessing a module checksum database.

module sumdb

import bytes
import context
import net.http
import os
import strings
import "golang.org/x/mod/internal/lazyregexp"
import "golang.org/x/mod/module" as module_val
import "golang.org/x/mod/sumdb/tlog"

// A ServerOps provides the external operations
// (underlying database access and so on) needed by the [Server].
export interface ServerOps {
    function signed(ctx: context::Context) -> ([byte], Error)
    function read_records(ctx: context::Context, id: int64, n: int64) -> ([[byte]], Error)
    function lookup(ctx: context::Context, m: module_val::Version) -> (int64, Error)
    function read_tile_data(ctx: context::Context, t: tlog::Tile) -> ([byte], Error)
}

// A Server is the checksum database HTTP server,
// which implements http.Handler and should be invoked
// to serve the paths listed in [ServerPaths].
export struct Server {
    ops: ServerOps,
}

// NewServer returns a new Server using the given operations.
export function new_server(ops: ServerOps) -> &Server {
    return &Server { ops: ops }
}

// ServerPaths are the URL paths the Server can (and should) serve.
//
// Typically a server will do:
//
//	srv := sumdb.NewServer(ops)
//	for _, path := range sumdb.ServerPaths {
//		http.Handle(path, srv)
//	}
export let server_paths = ([string]) { "/lookup/", "/latest", "/tile/" }

let mod_ver_re = lazyregexp::new("^[^@]+@v[0-9]+\\.[0-9]+\\.[0-9]+(-[^@]*)?(\\+incompatible)?$")

export function (s: &Server).serve_http(w: http::ResponseWriter, r: &http::Request) {
    let ctx = r.context()
    when {
        _ => {
            http::not_found(w, r)
        }
        strings::has_prefix(r.url.path, "/lookup/") => {
            let mod = strings::trim_prefix(r.url.path, "/lookup/")
            if not mod_ver_re.match_string(mod) {
                http::error_val(w, "invalid module@version syntax", http::STATUS_BAD_REQUEST)
                return
            }
            let (esc_path, esc_vers, _) = strings::cut(mod, "@")
            let (path, mutable err) = module_val::unescape_path(esc_path)
            if err != nil {
                report_error(w, err)
                return
            }
            let (vers, _tmp) = module_val::unescape_version(esc_vers)
            err = _tmp
            if err != nil {
                report_error(w, err)
                return
            }
            let (id, _tmp_1) = s.ops.lookup(ctx, module_val::Version { path: path, version: vers })
            err = _tmp_1
            if err != nil {
                report_error(w, err)
                return
            }
            let (records, _tmp_2) = s.ops.read_records(ctx, id, 1)
            err = _tmp_2
            if err != nil {
                http::error_val(w, err.error(), http::STATUS_INTERNAL_SERVER_ERROR)
                return
            }
            if records.length() != 1 {
                http::error_val(w, "invalid record count returned by ReadRecords", http::STATUS_INTERNAL_SERVER_ERROR)
                return
            }
            let (mutable msg, _tmp_3) = tlog::format_record(id, records[0])
            err = _tmp_3
            if err != nil {
                http::error_val(w, err.error(), http::STATUS_INTERNAL_SERVER_ERROR)
                return
            }
            let (signed, _tmp_4) = s.ops.signed(ctx)
            err = _tmp_4
            if err != nil {
                http::error_val(w, err.error(), http::STATUS_INTERNAL_SERVER_ERROR)
                return
            }
            w.header().set("Content-Type", "text/plain; charset=UTF-8")
            w.write(msg)
            w.write(signed)
        }
        (r.url.path == "/latest") => {
            let (mutable data, mutable err_1) = s.ops.signed(ctx)
            if err_1 != nil {
                http::error_val(w, err_1.error(), http::STATUS_INTERNAL_SERVER_ERROR)
                return
            }
            w.header().set("Content-Type", "text/plain; charset=UTF-8")
            w.write(data)
        }
        strings::has_prefix(r.url.path, "/tile/") => {
            let (t, mutable err_2) = tlog::parse_tile_path(r.url.path[1..])
            if err_2 != nil {
                http::error_val(w, "invalid tile syntax", http::STATUS_BAD_REQUEST)
                return
            }
            if t.l == -1 {
                let start = t.n << (t.h as uint)
                let (records_1, mutable err_3) = s.ops.read_records(ctx, start, (t.w as int64))
                if err_3 != nil {
                    report_error(w, err_3)
                    return
                }
                if records_1.length() != t.w {
                    http::error_val(w, "invalid record count returned by ReadRecords", http::STATUS_INTERNAL_SERVER_ERROR)
                    return
                }
                let mutable data_1: [byte] = nil
                for (i, text) in records_1 {
                    let (mutable msg_1, mutable err_4) = tlog::format_record(start + (i as int64), text)
                    if err_4 != nil {
                        http::error_val(w, err_4.error(), http::STATUS_INTERNAL_SERVER_ERROR)
                        return
                    }
                    (_, msg_1, _) = bytes::cut(msg_1, ([byte]) { '\n' })
                    data_1 = data_1.extend(msg_1)
                }
                w.header().set("Content-Type", "text/plain; charset=UTF-8")
                w.write(data_1)
                return
            }
            let (mutable data_2, _tmp_5) = s.ops.read_tile_data(ctx, t)
            err_2 = _tmp_5
            if err_2 != nil {
                report_error(w, err_2)
                return
            }
            w.header().set("Content-Type", "application/octet-stream")
            w.write(data_2)
        }
    }
}

// reportError reports err to w.
// If it's a not-found, the reported error is 404.
// Otherwise it is an internal server error.
// The caller must only call reportError in contexts where
// a not-found err should be reported as 404.
function report_error(w: http::ResponseWriter, err: Error) {
    if os::is_not_exist(err) {
        http::error_val(w, err.error(), http::STATUS_NOT_FOUND)
        return
    }
    http::error_val(w, err.error(), http::STATUS_INTERNAL_SERVER_ERROR)
}
