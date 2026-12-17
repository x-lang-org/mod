// Copyright 2019 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

// Gosumcheck checks a go.sum file against a go.sum database server.
//
// Usage:
//
//	gosumcheck [-h H] [-k key] [-u url] [-v] go.sum
//
// The -h flag changes the tile height (default 8).
//
// The -k flag changes the go.sum database server key.
//
// The -u flag overrides the URL of the server (usually set from the key name).
//
// The -v flag enables verbose output.
// In particular, it causes gosumcheck to report
// the URL and elapsed time for each server request.
//
// WARNING! WARNING! WARNING!
//
// Gosumcheck is meant as a proof of concept demo and should not be
// used in production scripts or continuous integration testing.
// It does not cache any downloaded information from run to run,
// making it expensive and also keeping it from detecting server
// misbehavior or successful HTTPS man-in-the-middle timeline forks.
//
// To discourage misuse in automated settings, gosumcheck does not
// set any exit status to report whether any problems were found.

module main

import flag
import fmt
import io
import log
import net.http
import os
import os.exec
import strings
import sync
import time
import "golang.org/x/mod/sumdb"

function usage() {
    fmt::fprintf(os::stderr, "usage: gosumcheck [-h H] [-k key] [-u url] [-v] go.sum...\n")
    os::exit(2)
}

let height = flag::int_val("h", 8, "tile height")
let vkey = flag::string_val("k", "sum.golang.org+033de0ae+Ac4zctda0e5eza+HJyk9SxEdh+s3Ux18htTTAD8OuAn8", "key")
let url = flag::string_val("u", "", "url to server (overriding name)")
let vflag = flag::bool_val("v", false, "enable verbose output")

function main() {
    log::set_prefix("notecheck: ")
    log::set_flags(0)
    flag::usage = usage
    flag::parse()
    if flag::n_arg() < 1 {
        usage()
    }
    let client = sumdb::new_client(&ClientOps {})
    let mutable env = os::getenv("GONOSUMDB")
    if env == "" {
        let (out, err) = exec::command("go", "env", "GONOSUMDB").combined_output()
        if err != nil {
            log::fatalf("go env GONOSUMDB: %v\n%s", err, out)
        }
        env = strings::trim_space((out as string))
    }
    client.set_gonosumdb(env)
    for arg in flag::args() {
        let (data, err_1) = os::read_file(arg)
        if err_1 != nil {
            log::fatal(err_1)
        }
        check_go_sum(client, arg, data)
    }
}

function check_go_sum(client: &sumdb::Client, name: string, data: [byte]) {
    let mutable lines = strings::split((data as string), "\n")
    if lines[lines.length() - 1] != "" {
        log::printf("error: final line missing newline")
        return
    }
    lines = lines[..<lines.length() - 1]
    let mutable errs = ([string])::with_length(lines.length())
    let wg: sync::WaitGroup = sync::WaitGroup {}
    for (i, line) in lines {
        wg.add(1)
        concurrently { function(i_1: integer, line_1: string) {
                defer wg.done()
                let f = strings::fields(line_1)
                if f.length() != 3 {
                    errs[i_1] = "invalid number of fields"
                    return
                }
                let (db_lines, err) = client.lookup(f[0], f[1])
                if err != nil {
                    if err == sumdb::err_gonosumdb {
                        errs[i_1] = fmt::sprintf("%s@%s: %v", f[0], f[1], err)
                    } else {
                        errs[i_1] = err.error()
                    }
                    return
                }
                let hash_alg_prefix = f[0] + " " + f[1] + " " + f[2][..<strings::index(f[2], ":") + 1]
                for db_line in db_lines {
                    if db_line == line_1 {
                        return
                    }
                    if strings::has_prefix(db_line, hash_alg_prefix) {
                        errs[i_1] = fmt::sprintf("%s@%s hash mismatch: have %s, want %s", f[0], f[1], line_1, db_line)
                        return
                    }
                }
                errs[i_1] = fmt::sprintf("%s@%s hash algorithm mismatch: have %s, want one of:\n\t%s", f[0], f[1], line_1, strings::join(db_lines, "\n\t"))
            }(i, line) }
    }
    wg.wait()
    for (i_2, err_1) in errs {
        if err_1 != "" {
            fmt::printf("%s:%d: %s\n", name, i_2 + 1, err_1)
        }
    }
}

struct ClientOps {
}

export function (self_recv: &ClientOps).read_config(file: string) -> ([byte], Error) {
    if file == "key" {
        return (((*vkey) as [byte]), nil)
    }
    if strings::has_suffix(file, "/latest") {
        return (([byte])::with_length(0), nil)
    }
    return (nil, fmt::errorf("unknown config %s", file))
}

export function (self_recv: &ClientOps).write_config(file: string, old: [byte], new_1: [byte]) -> Error {
    return nil
}

export function (self_recv: &ClientOps).read_cache(file: string) -> ([byte], Error) {
    return (nil, fmt::errorf("no cache"))
}

export function (self_recv: &ClientOps).write_cache(file: string, data: [byte]) {
}

export function (self_recv: &ClientOps).log(msg: string) {
    log::print(msg)
}

export function (self_recv: &ClientOps).security_error(msg: string) {
    log::fatal(msg)
}

function init() {
    http::default_client.timeout = 1 * time::MINUTE
}

export function (self_recv: &ClientOps).read_remote(path: string) -> ([byte], Error) {
    let mutable name = *vkey
    {
        let i = strings::index(name, "+")
        if i >= 0 {
            name = name[..<i]
        }
    }
    let start = time::now()
    let mutable target = "https://" + name + path
    if *url != "" {
        target = *url + path
    }
    let (resp, mutable err) = http::get(target)
    if err != nil {
        return (nil, err)
    }
    defer resp.body.close()
    if resp.status_code != 200 {
        return (nil, fmt::errorf("GET %v: %v", target, resp.status))
    }
    let (data, _tmp) = io::read_all(io::limit_reader(resp.body, 1 << 20))
    err = _tmp
    if err != nil {
        return (nil, err)
    }
    if *vflag {
        fmt::fprintf(os::stderr, "%.3fs %s\n", time::since(start).seconds(), target)
    }
    return (data, nil)
}
