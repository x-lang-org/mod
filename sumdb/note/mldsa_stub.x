// Copyright 2026 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

//x:build !go1.27 || fips140v1.0

module note

function mldsa44_verify(name: string, key: [byte]) -> ((msg: [byte], sig: [byte]) -> boolean, Error) {
    return (nil, err_verifier_alg)
}

function mldsa44_sign(name: string, key: [byte]) -> ([byte], (msg: [byte]) -> ([byte], Error), Error) {
    return (nil, nil, err_signer_alg)
}
