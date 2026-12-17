// Copyright 2019 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

// Package storage defines storage interfaces for and a basic implementation of a checksum database.

module storage

import context

// A Storage is a transaction key-value storage system.
export interface Storage {
    function read_only(ctx: context::Context, f: (context::Context, Transaction) -> Error) -> Error
    function read_write(ctx: context::Context, f: (context::Context, Transaction) -> Error) -> Error
}

// A Transaction provides read and write operations within a transaction,
// as executed by [Storage]'s ReadOnly or ReadWrite methods.
export interface Transaction {
    function read_value(ctx: context::Context, key: string) -> (string, Error)
    function read_values(ctx: context::Context, keys: [string]) -> ([string], Error)
    function buffer_writes(writes: [Write]) -> Error
}

// A Write is a single change to be applied at the end of a read-write transaction.
// A Write with an empty value deletes the value associated with the given key.
export struct Write {
    export key: string `json:"Key"`,
    export value: string `json:"Value"`,
}
