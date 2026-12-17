// Copyright 2019 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module storage

import context
import errors
import math.rand
import sync

// Mem is an in-memory implementation of [Storage].
// It is meant for tests and does not store any data to persistent storage.
//
// The zero value is an empty Mem ready for use.
export struct Mem {
    mu: sync::RWMutex,
    table: {string: string},
}

// A memTx is a transaction in a Mem.
struct MemTx {
    m: &Mem,
    writes: [Write],
}

// errRetry is an internal sentinel indicating that the transaction should be retried.
// It is never returned to the caller.
let err_retry = errors::new("retry")

// ReadOnly runs f in a read-only transaction.
export function (m: &Mem).read_only(ctx: context::Context, f: (context::Context, Transaction) -> Error) -> Error {
    let tx = &MemTx { m: m }
    loop {
        let err_1 = function() -> Error {
            m.mu.lock()
            defer m.mu.unlock()
            {
                let err = f(ctx, tx)
                if err != nil {
                    return err
                }
            }
            if rand::intn(10) == 0 {
                return err_retry
            }
            return nil
        }()
        if err_1 != err_retry {
            return err_1
        }
    }
}

// ReadWrite runs f in a read-write transaction.
export function (mutable m: &Mem).read_write(ctx: context::Context, f: (context::Context, Transaction) -> Error) -> Error {
    let mutable tx = &MemTx { m: m }
    loop {
        let err_1 = function() -> Error {
            m.mu.lock()
            defer m.mu.unlock()
            tx.writes = ([Write])::with_length(0)
            {
                let err = f(ctx, tx)
                if err != nil {
                    return err
                }
            }
            if rand::intn(10) == 0 {
                return err_retry
            }
            if m.table == nil {
                m.table = ({string: string})::new()
            }
            for w in tx.writes {
                if w.value == "" {
                    m.table.remove(w.key)
                } else {
                    m.table[w.key] = w.value
                }
            }
            return nil
        }()
        if err_1 != err_retry {
            return err_1
        }
    }
}

// ReadValues returns the values associated with the given keys.
export function (tx: &MemTx).read_values(ctx: context::Context, keys: [string]) -> ([string], Error) {
    let mutable vals = ([string])::with_length(keys.length())
    for (i, key) in keys {
        vals[i] = tx.m.table[key]
    }
    return (vals, nil)
}

// ReadValue returns the value associated with the single key.
export function (tx: &MemTx).read_value(ctx: context::Context, key: string) -> (string, Error) {
    return (tx.m.table[key], nil)
}

// BufferWrites buffers a list of writes to be applied
// to the table when the transaction commits.
// The changes are not visible to reads within the transaction.
// The map argument is not used after the call returns.
export function (mutable tx: &MemTx).buffer_writes(list: [Write]) -> Error {
    if tx.writes == nil {
        panic("BufferWrite on read-only transaction")
    }
    tx.writes = tx.writes.extend(list)
    return nil
}
