// Copyright 2018 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

// Pseudo-versions
//
// Code authors are expected to tag the revisions they want users to use,
// including prereleases. However, not all authors tag versions at all,
// and not all commits a user might want to try will have tags.
// A pseudo-version is a version with a special form that allows us to
// address an untagged commit and order that version with respect to
// other versions we might encounter.
//
// A pseudo-version takes one of the general forms:
//
//	(1) vX.0.0-yyyymmddhhmmss-abcdef123456
//	(2) vX.Y.(Z+1)-0.yyyymmddhhmmss-abcdef123456
//	(3) vX.Y.(Z+1)-0.yyyymmddhhmmss-abcdef123456+incompatible
//	(4) vX.Y.Z-pre.0.yyyymmddhhmmss-abcdef123456
//	(5) vX.Y.Z-pre.0.yyyymmddhhmmss-abcdef123456+incompatible
//
// If there is no recently tagged version with the right major version vX,
// then form (1) is used, creating a space of pseudo-versions at the bottom
// of the vX version range, less than any tagged version, including the unlikely v0.0.0.
//
// If the most recent tagged version before the target commit is vX.Y.Z or vX.Y.Z+incompatible,
// then the pseudo-version uses form (2) or (3), making it a prerelease for the next
// possible semantic version after vX.Y.Z. The leading 0 segment in the prerelease string
// ensures that the pseudo-version compares less than possible future explicit prereleases
// like vX.Y.(Z+1)-rc1 or vX.Y.(Z+1)-1.
//
// If the most recent tagged version before the target commit is vX.Y.Z-pre or vX.Y.Z-pre+incompatible,
// then the pseudo-version uses form (4) or (5), making it a slightly later prerelease.

module module

import errors
import fmt
import strings
import time
import "golang.org/x/mod/internal/lazyregexp"
import "golang.org/x/mod/semver"

let pseudo_version_re = lazyregexp::new("^v[0-9]+\\.(0\\.0-|\\d+\\.\\d+-([^+]*\\.)?0\\.)\\d{14}-[A-Za-z0-9]+(\\+[0-9A-Za-z-]+(\\.[0-9A-Za-z-]+)*)?$")

export const PSEUDO_VERSION_TIMESTAMP_FORMAT = "20060102150405"

// PseudoVersion returns a pseudo-version for the given major version ("v1")
// preexisting older tagged version ("" or "v1.2.3" or "v1.2.3-pre"), revision time,
// and revision identifier (usually a 12-byte commit hash prefix).
export function pseudo_version(mutable major: string, mutable older: string, t: time::Time, rev: string) -> string {
    if major == "" {
        major = "v0"
    }
    let segment = fmt::sprintf("%s-%s", t.utc().format(PSEUDO_VERSION_TIMESTAMP_FORMAT), rev)
    let build = semver::build(older)
    older = semver::canonical(older)
    if older == "" {
        return major + ".0.0-" + segment
    }
    if semver::prerelease(older) != "" {
        return older + ".0." + segment + build
    }
    let i = strings::last_index(older, ".") + 1
    let (v, patch) = (older[..<i], older[i..])
    return v + inc_decimal(patch) + "-0." + segment + build
}

// ZeroPseudoVersion returns a pseudo-version with a zero timestamp and
// revision, which may be used as a placeholder.
export function zero_pseudo_version(major: string) -> string {
    return pseudo_version(major, "", time::Time {}, "000000000000")
}

// incDecimal returns the decimal string incremented by 1.
function inc_decimal(decimal: string) -> string {
    let mutable digits = (decimal as [byte])
    let mutable i = digits.length() - 1
    while (i >= 0) and (digits[i] == '9') {
        digits[i] = '0'
        i -= 1
    }
    if i >= 0 {
        digits[i] += 1
    } else {
        digits[0] = '1'
        digits = digits.appending('0')
    }
    return (digits as string)
}

// decDecimal returns the decimal string decremented by 1, or the empty string
// if the decimal is all zeroes.
function dec_decimal(decimal: string) -> string {
    let mutable digits = (decimal as [byte])
    let mutable i = digits.length() - 1
    while (i >= 0) and (digits[i] == '0') {
        digits[i] = '9'
        i -= 1
    }
    if i < 0 {
        return ""
    }
    if (i == 0) and (digits[i] == '1') and (digits.length() > 1) {
        digits = digits[1..]
    } else {
        digits[i] -= 1
    }
    return (digits as string)
}

// IsPseudoVersion reports whether v is a pseudo-version.
export function is_pseudo_version(v: string) -> boolean {
    return (strings::count(v, "-") >= 2) and semver::is_valid(v) and pseudo_version_re.match_string(v)
}

// IsZeroPseudoVersion returns whether v is a pseudo-version with a zero base,
// timestamp, and revision, as returned by [ZeroPseudoVersion].
export function is_zero_pseudo_version(v: string) -> boolean {
    return v == zero_pseudo_version(semver::major(v))
}

// PseudoVersionTime returns the time stamp of the pseudo-version v.
// It returns an error if v is not a pseudo-version or if the time stamp
// embedded in the pseudo-version is not a valid time.
export function pseudo_version_time(v: string) -> (time::Time, Error) {
    let (_, timestamp, _, _, mutable err) = parse_pseudo_version(v)
    if err != nil {
        return (time::Time {}, err)
    }
    let (t, _tmp) = time::parse("20060102150405", timestamp)
    err = _tmp
    if err != nil {
        return (time::Time {}, &InvalidVersionError { version: v, pseudo: true, err: fmt::errorf("malformed time %q", timestamp) })
    }
    return (t, nil)
}

// PseudoVersionRev returns the revision identifier of the pseudo-version v.
// It returns an error if v is not a pseudo-version.
export function pseudo_version_rev(v: string) -> (string, Error) {
    let mutable rev: string = ""
    _ = rev
    let mutable err: Error = nil
    _ = err
    (_, _, rev, _, err) = parse_pseudo_version(v)
    return (rev, err)
}

// PseudoVersionBase returns the canonical parent version, if any, upon which
// the pseudo-version v is based.
//
// If v has no parent version (that is, if it is "vX.0.0-[…]"),
// PseudoVersionBase returns the empty string and a nil error.
export function pseudo_version_base(v: string) -> (string, Error) {
    let (mutable base, _, _, build, err) = parse_pseudo_version(v)
    if err != nil {
        return ("", err)
    }
    {
        let pre = semver::prerelease(base)
        when pre is {
            "" => {
                if build != "" {
                    return ("", &InvalidVersionError { version: v, pseudo: true, err: fmt::errorf("lacks base version, but has build metadata %q", build) })
                }
                return ("", nil)
            }
            "-0" => {
                base = strings::trim_suffix(base, pre)
                let i = strings::last_index_byte(base, '.')
                if i < 0 {
                    panic("base from parsePseudoVersion missing patch number: " + base)
                }
                let patch = dec_decimal(base[i + 1..])
                if patch == "" {
                    return ("", &InvalidVersionError { version: v, pseudo: true, err: fmt::errorf("version before %s would have negative patch number", base) })
                }
                return (base[..<i + 1] + patch + build, nil)
            }
            _ => {
                if not strings::has_suffix(base, ".0") {
                    panic("base from parsePseudoVersion missing \".0\" before date: " + base)
                }
                return (strings::trim_suffix(base, ".0") + build, nil)
            }
        }
    }
}

let err_pseudo_syntax = errors::new("syntax error")

function parse_pseudo_version(mutable v: string) -> (string, string, string, string, Error) {
    let mutable base: string = ""
    _ = base
    let mutable timestamp: string = ""
    _ = timestamp
    let mutable rev: string = ""
    _ = rev
    let mutable build: string = ""
    _ = build
    if not is_pseudo_version(v) {
        return ("", "", "", "", &InvalidVersionError { version: v, pseudo: true, err: err_pseudo_syntax })
    }
    build = semver::build(v)
    v = strings::trim_suffix(v, build)
    let j = strings::last_index(v, "-")
    (v, rev) = (v[..<j], v[j + 1..])
    let i = strings::last_index(v, "-")
    {
        let j_1 = strings::last_index(v, ".")
        if j_1 > i {
            base = v[..<j_1]
            timestamp = v[j_1 + 1..]
        } else {
            base = v[..<i]
            timestamp = v[i + 1..]
        }
    }
    return (base, timestamp, rev, build, nil)
}
