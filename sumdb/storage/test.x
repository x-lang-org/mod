// Copyright 2019 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

module storage

import context
import fmt
import io
import testing

// TestStorage tests a Storage implementation.
export function test_storage(t: &testing::T, ctx: context::Context, storage: Storage) {
    let s = storage
    let mutable err_1 = s.read_write(ctx, function(ctx_1: context::Context, tx: Transaction) -> Error {
        for i in 0..<10 {
            let err = tx.buffer_writes(([Write]) { Write { key: fmt::sprint(i), value: fmt::sprint(-i) }, Write { key: fmt::sprint(1000 + i), value: fmt::sprint(-1000 - i) } })
            if err != nil {
                t.fatal(err)
            }
        }
        return nil
    })
    if err_1 != nil {
        t.fatal(err_1)
    }
    let test_read = function() {
        let err_3 = s.read_only(ctx, function(ctx_2: context::Context, tx_1: Transaction) -> Error {
            {
                let mutable i_1 = (0 as int64)
                while i_1 < 1010 {
                    if i_1 == 10 {
                        i_1 = 1000
                    }
                    let (val, err_2) = tx_1.read_value(ctx_2, fmt::sprint(i_1))
                    if err_2 != nil {
                        t.fatalf("reading %v: %v", i_1, err_2)
                    }
                    {
                        let want = fmt::sprint(-i_1)
                        if val != want {
                            t.fatalf("ReadValue %v = %q, want %v", i_1, val, want)
                        }
                    }
                    i_1 += 1
                }
            }
            return nil
        })
        if err_3 != nil {
            t.fatal(err_3)
        }
    }
    test_read()
    err_1 = s.read_write(ctx, function(ctx_3: context::Context, tx_2: Transaction) -> Error {
        tx_2.buffer_writes(([Write]) { Write { key: fmt::sprint(0), value: "" }, Write { key: fmt::sprint(1), value: "overwrite" } })
        if err_1 != nil {
            t.fatal(err_1)
        }
        return io::err_unexpected_eof
    })
    if err_1 != io::err_unexpected_eof {
        t.fatalf("ReadWrite returned %v, want ErrUnexpectedEOF", err_1)
    }
    test_read()
}
