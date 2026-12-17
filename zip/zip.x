// Copyright 2019 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

// Package zip provides functions for creating and extracting module zip files.
//
// Module zip files have several restrictions listed below. These are necessary
// to ensure that module zip files can be extracted consistently on supported
// platforms and file systems.
//
// • All file paths within a zip file must start with "<module>@<version>/",
// where "<module>" is the module path and "<version>" is the version.
// The module path must be valid (see [golang.org/x/mod/module.CheckPath]).
// The version must be valid and canonical (see
// [golang.org/x/mod/module.CanonicalVersion]). The path must have a major
// version suffix consistent with the version (see
// [golang.org/x/mod/module.Check]). The part of the file path after the
// "<module>@<version>/" prefix must be valid (see
// [golang.org/x/mod/module.CheckFilePath]).
//
// • No two file paths may be equal under Unicode case-folding (see
// [strings.EqualFold]).
//
// • A go.mod file may or may not appear in the top-level directory. If present,
// it must be named "go.mod", not any other case. Files named "go.mod"
// are not allowed in any other directory.
//
// • The total size in bytes of a module zip file may be at most [MaxZipFile]
// bytes (500 MiB). The total uncompressed size of the files within the
// zip may also be at most [MaxZipFile] bytes.
//
// • Each file's uncompressed size must match its declared 64-bit uncompressed
// size in the zip file header.
//
// • If the zip contains files named "<module>@<version>/go.mod" or
// "<module>@<version>/LICENSE", their sizes in bytes may be at most
// [MaxGoMod] or [MaxLICENSE], respectively (both are 16 MiB).
//
// • Empty directories are ignored. File permissions and timestamps are also
// ignored.
//
// • Symbolic links and other irregular files are not allowed.
//
// Note that this package does not provide hashing functionality. See
// [golang.org/x/mod/sumdb/dirhash].

module zip

import archive.zip
import bytes
import errors
import fmt
import x.version
import io
import os
import os.exec
import path
import path.filepath
import strings
import time
import unicode
import unicode.utf8
import "golang.org/x/mod/modfile"
import "golang.org/x/mod/module" as module_val

// MaxZipFile is the maximum size in bytes of a module zip file. The
// go command will report an error if either the zip file or its extracted
// content is larger than this.
export const MAX_ZIP_FILE = 500 << 20
// MaxGoMod is the maximum size in bytes of a go.mod file within a
// module zip file.
export const MAX_GO_MOD = 16 << 20
// MaxLICENSE is the maximum size in bytes of a LICENSE file within a
// module zip file.
export const MAX_LICENSE = 16 << 20

// maxFilePathDepth is the maximum number of directory levels in a
// relative file path within a module zip.
const MAX_FILE_PATH_DEPTH = 512

// File provides an abstraction for a file in a directory, zip, or anything
// else that looks like a file.
export interface File {
    function path() -> string
    function lstat() -> (os::FileInfo, Error)
    function open() -> (io::ReadCloser, Error)
}

// CheckedFiles reports whether a set of files satisfy the name and size
// constraints required by module zip files. The constraints are listed in the
// package documentation.
//
// Functions that produce this report may include slightly different sets of
// files. See documentation for CheckFiles, CheckDir, and CheckZip for details.
export struct CheckedFiles {
    export valid: [string] `json:"Valid"`,
    export omitted: [FileError] `json:"Omitted"`,
    export invalid: [FileError] `json:"Invalid"`,
    export size_error: Error `json:"SizeError"`,
}

// Err returns an error if [CheckedFiles] does not describe a valid module zip
// file. [CheckedFiles.SizeError] is returned if that field is set.
// A [FileErrorList] is returned
// if there are one or more invalid files. Other errors may be returned in the
// future.
export function (cf: CheckedFiles).err() -> Error {
    if cf.size_error != nil {
        return cf.size_error
    }
    if cf.invalid.length() > 0 {
        return (cf.invalid as FileErrorList)
    }
    return nil
}

export type FileErrorList = [FileError]

export function (el: FileErrorList).error() -> string {
    let buf = (function() -> &strings::Builder { let mutable v = strings::Builder {}; return &v })()
    let mutable sep = ""
    for e in el {
        buf.write_string(sep)
        buf.write_string(e.error())
        sep = "\n"
    }
    return buf.string()
}

export struct FileError {
    export path: string `json:"Path"`,
    export err: Error `json:"Err"`,
}

export function (e: FileError).error() -> string {
    return fmt::sprintf("%s: %s", e.path, e.err)
}

export function (e: FileError).unwrap() -> Error {
    return e.err
}

// Predefined error messages for invalid files. Not exhaustive.
let err_path_not_clean = errors::new("file path is not clean")
let err_path_not_relative = errors::new("file path is not relative")
let err_path_too_deep = fmt::errorf("file path too deep (max depth is %d)", MAX_FILE_PATH_DEPTH)
let err_go_mod_case = errors::new("go.mod files must have lowercase names")
let err_go_mod_size = fmt::errorf("go.mod file too large (max size is %d bytes)", MAX_GO_MOD)
let err_license_size = fmt::errorf("LICENSE file too large (max size is %d bytes)", MAX_LICENSE)
// Predefined error messages for omitted files. Not exhaustive.
let err_vcs = errors::new("directory is a version control repository")
let err_vendored = errors::new("file is in vendor directory")
let err_submodule_file = errors::new("file is in another module")
let err_submodule_dir = errors::new("directory is in another module")
let err_hg_archival_txt = errors::new("file is inserted by 'hg archive' and is always omitted")
let err_symlink = errors::new("file is a symbolic link")
let err_not_regular = errors::new("not a regular file")

// CheckFiles reports whether a list of files satisfy the name and size
// constraints listed in the package documentation. The returned CheckedFiles
// record contains lists of valid, invalid, and omitted files. Every file in
// the given list will be included in exactly one of those lists.
//
// CheckFiles returns an error if the returned CheckedFiles does not describe
// a valid module zip file (according to CheckedFiles.Err). The returned
// CheckedFiles is still populated when an error is returned.
//
// Note that CheckFiles will not open any files, so Create may still fail when
// CheckFiles is successful due to I/O errors and reported size differences.
export function check_files(files: [File]) -> (CheckedFiles, Error) {
    let (cf, _, _) = check_files_1(files)
    return (cf, cf.err())
}

// parseGoVers extracts the Go version specified in the given go.mod file.
// It returns an empty string if the version is not found or if an error
// occurs during file parsing.
//
// The version string is in Go toolchain name syntax, prefixed with "go".
// Examples: "go1.21", "go1.22rc2", "go1.23.0"
function parse_go_vers(file: string, data: [byte]) -> string {
    let (mfile, err) = modfile::parse_lax(file, data, nil)
    if (err != nil) or (mfile.go == nil) {
        return ""
    }
    return "go" + mfile.go.version
}

// checkFiles implements CheckFiles and also returns lists of valid files and
// their sizes, corresponding to cf.Valid. It omits files in submodules, files
// in vendored packages, symlinked files, and various other unwanted files.
//
// The lists returned are used in Create to avoid repeated calls to File.Lstat.
function check_files_1(files: [File]) -> (CheckedFiles, [File], [int64]) {
    let mutable cf: CheckedFiles = CheckedFiles {}
    _ = cf
    let mutable valid_files: [File] = nil
    _ = valid_files
    let mutable valid_sizes: [int64] = nil
    _ = valid_sizes
    let mutable err_paths = ({string: struct {}})::new()
    let add_error = function(path_1: string, omitted: boolean, err: Error) {
        {
            let (_, ok) = err_paths[path_1]
            if ok {
                return
            }
        }
        err_paths[path_1] = struct {} {}
        let fe = FileError { path: path_1, err: err }
        if omitted {
            cf.omitted = cf.omitted.appending(fe)
        } else {
            cf.invalid = cf.invalid.appending(fe)
        }
    }
    let mutable have_go_mod = ({string: boolean})::new()
    let mutable vers: string = ""
    for f in files {
        let mutable p = f.path()
        let (dir, base) = path::split(p)
        if strings::equal_fold(base, "go.mod") {
            let (info, err_1) = f.lstat()
            if err_1 != nil {
                add_error(p, false, err_1)
                continue
            }
            if not info.mode().is_regular() {
                continue
            }
            have_go_mod[dir] = true
            if (base == "go.mod") and (dir == "") {
                {
                    let (file, err_2) = f.open()
                    if err_2 == nil {
                        {
                            let (data, err_3) = io::read_all(file)
                            if err_3 == nil {
                                vers = version::lang(parse_go_vers("go.mod", data))
                            }
                        }
                        file.close()
                    }
                }
            }
        }
    }
    let in_submodule = function(mutable p_1: string) -> boolean {
        loop {
            let (dir_1, _) = path::split(p_1)
            if dir_1 == "" {
                return false
            }
            if have_go_mod[dir_1] {
                return true
            }
            p_1 = dir_1[..<dir_1.length() - 1]
        }
    }
    let collisions = make(CollisionChecker)
    let mutable max_size = (MAX_ZIP_FILE as int64)
    for f_1 in files {
        let mutable p_2 = f_1.path()
        if p_2 != path::clean(p_2) {
            add_error(p_2, false, err_path_not_clean)
            continue
        }
        if path::is_abs(p_2) {
            add_error(p_2, false, err_path_not_relative)
            continue
        }
        if is_vendored_package(p_2, vers) {
            add_error(p_2, true, err_vendored)
            continue
        }
        if strings::count(p_2, "/") > MAX_FILE_PATH_DEPTH {
            add_error(p_2, false, err_path_too_deep)
            continue
        }
        if in_submodule(p_2) {
            add_error(p_2, true, err_submodule_file)
            continue
        }
        if p_2 == ".hg_archival.txt" {
            add_error(p_2, true, err_hg_archival_txt)
            continue
        }
        {
            let err_4 = module_val::check_file_path(p_2)
            if err_4 != nil {
                add_error(p_2, false, err_4)
                continue
            }
        }
        if (strings::to_lower(p_2) == "go.mod") and (p_2 != "go.mod") {
            add_error(p_2, false, err_go_mod_case)
            continue
        }
        let (info_1, err_5) = f_1.lstat()
        if err_5 != nil {
            add_error(p_2, false, err_5)
            continue
        }
        {
            let err_6 = collisions.check(p_2, info_1.is_dir())
            if err_6 != nil {
                add_error(p_2, false, err_6)
                continue
            }
        }
        if (info_1.mode() & os::MODE_TYPE) == os::MODE_SYMLINK {
            add_error(p_2, true, err_symlink)
            continue
        }
        if not info_1.mode().is_regular() {
            add_error(p_2, true, err_not_regular)
            continue
        }
        let size = info_1.size()
        if (size >= 0) and (size <= max_size) {
            max_size -= size
        } else if cf.size_error == nil {
            cf.size_error = fmt::errorf("module source tree too large (max size is %d bytes)", MAX_ZIP_FILE)
        }
        if (p_2 == "go.mod") and (size > MAX_GO_MOD) {
            add_error(p_2, false, err_go_mod_size)
            continue
        }
        if (p_2 == "LICENSE") and (size > MAX_LICENSE) {
            add_error(p_2, false, err_license_size)
            continue
        }
        cf.valid = cf.valid.appending(p_2)
        valid_files = valid_files.appending(f_1)
        valid_sizes = valid_sizes.appending(info_1.size())
    }
    return (cf, valid_files, valid_sizes)
}

// CheckDir reports whether the files in dir satisfy the name and size
// constraints listed in the package documentation. The returned [CheckedFiles]
// record contains lists of valid, invalid, and omitted files. If a directory is
// omitted (for example, a nested module or vendor directory), it will appear in
// the omitted list, but its files won't be listed.
//
// CheckDir returns an error if it encounters an I/O error or if the returned
// [CheckedFiles] does not describe a valid module zip file (according to
// [CheckedFiles.Err]). The returned [CheckedFiles] is still populated when such
// an error is returned.
//
// Note that CheckDir will not open any files, so [CreateFromDir] may still fail
// when CheckDir is successful due to I/O errors.
export function check_dir(dir: string) -> (CheckedFiles, Error) {
    let (files, omitted, err) = list_files_in_dir(dir)
    if err != nil {
        return (CheckedFiles {}, err)
    }
    let (mutable cf, cf_err) = check_files(files)
    _ = cf_err
    for i in 0..<cf.valid.length() {
        cf.valid[i] = filepath::join(dir, cf.valid[i])
    }
    cf.omitted = cf.omitted.extend(omitted)
    for i_1 in 0..<cf.omitted.length() {
        cf.omitted[i_1].path = filepath::join(dir, cf.omitted[i_1].path)
    }
    for i_2 in 0..<cf.invalid.length() {
        cf.invalid[i_2].path = filepath::join(dir, cf.invalid[i_2].path)
    }
    return (cf, cf.err())
}

// CheckZip reports whether the files contained in a zip file satisfy the name
// and size constraints listed in the package documentation.
//
// CheckZip returns an error if the returned [CheckedFiles] does not describe
// a valid module zip file (according to [CheckedFiles.Err]). The returned
// CheckedFiles is still populated when an error is returned. CheckZip will
// also return an error if the module path or version is malformed or if it
// encounters an error reading the zip file.
//
// Note that CheckZip does not read individual files, so [Unzip] may still fail
// when CheckZip is successful due to I/O errors.
export function check_zip(m: module_val::Version, zip_file: string) -> (CheckedFiles, Error) {
    let (f, mutable err) = os::open(zip_file)
    if err != nil {
        return (CheckedFiles {}, err)
    }
    defer f.close()
    let (_, cf, _tmp) = check_zip_1(m, f)
    err = _tmp
    return (cf, err)
}

// checkZip implements checkZip and also returns the *zip.Reader. This is
// used in Unzip to avoid redundant I/O.
function check_zip_1(m: module_val::Version, f: &os::File) -> (&zip::Reader, CheckedFiles, Error) {
    {
        let vers = module_val::canonical_version(m.version)
        if vers != m.version {
            return (nil, CheckedFiles {}, fmt::errorf("version %q is not canonical (should be %q)", m.version, vers))
        }
    }
    {
        let mutable err = module_val::check(m.path, m.version)
        if err != nil {
            return (nil, CheckedFiles {}, err)
        }
    }
    let (info, mutable err_1) = f.stat()
    if err_1 != nil {
        return (nil, CheckedFiles {}, err_1)
    }
    let zip_size = info.size()
    if zip_size > MAX_ZIP_FILE {
        let mutable cf = CheckedFiles { size_error: fmt::errorf("module zip file is too large (%d bytes; limit is %d bytes)", zip_size, MAX_ZIP_FILE) }
        return (nil, cf, cf.err())
    }
    let mutable cf_1: CheckedFiles = CheckedFiles {}
    let add_error = function(zf: &zip::File, err_2: Error) {
        cf_1.invalid = cf_1.invalid.appending(FileError { path: zf.file_header.name, err: err_2 })
    }
    let (z, _tmp) = zip::new_reader(f, zip_size)
    err_1 = _tmp
    if err_1 != nil {
        return (nil, CheckedFiles {}, err_1)
    }
    let prefix = fmt::sprintf("%s@%s/", m.path, m.version)
    let collisions = make(CollisionChecker)
    let mutable size: int64 = 0
    for zf_1 in z.file {
        if not strings::has_prefix(zf_1.file_header.name, prefix) {
            add_error(zf_1, fmt::errorf("path does not have prefix %q", prefix))
            continue
        }
        let mutable name = zf_1.file_header.name[prefix.length()..]
        if name == "" {
            continue
        }
        let is_dir = strings::has_suffix(name, "/")
        if is_dir {
            name = name[..<name.length() - 1]
        }
        if path::clean(name) != name {
            add_error(zf_1, err_path_not_clean)
            continue
        }
        if strings::count(name, "/") > MAX_FILE_PATH_DEPTH {
            add_error(zf_1, err_path_too_deep)
            continue
        }
        {
            let mutable err_3 = module_val::check_file_path(name)
            if err_3 != nil {
                add_error(zf_1, err_3)
                continue
            }
        }
        {
            let mutable err_4 = collisions.check(name, is_dir)
            if err_4 != nil {
                add_error(zf_1, err_4)
                continue
            }
        }
        if is_dir {
            continue
        }
        {
            let base = path::base(name)
            if strings::equal_fold(base, "go.mod") {
                if base != name {
                    add_error(zf_1, fmt::errorf("go.mod file not in module root directory"))
                    continue
                }
                if name != "go.mod" {
                    add_error(zf_1, err_go_mod_case)
                    continue
                }
            }
        }
        let sz = (zf_1.file_header.uncompressed_size64 as int64)
        if (sz >= 0) and ((MAX_ZIP_FILE - size) >= sz) {
            size += sz
        } else if cf_1.size_error == nil {
            cf_1.size_error = fmt::errorf("total uncompressed size of module contents too large (max size is %d bytes)", MAX_ZIP_FILE)
        }
        if (name == "go.mod") and (sz > MAX_GO_MOD) {
            add_error(zf_1, fmt::errorf("go.mod file too large (max size is %d bytes)", MAX_GO_MOD))
            continue
        }
        if (name == "LICENSE") and (sz > MAX_LICENSE) {
            add_error(zf_1, fmt::errorf("LICENSE file too large (max size is %d bytes)", MAX_LICENSE))
            continue
        }
        cf_1.valid = cf_1.valid.appending(zf_1.file_header.name)
    }
    return (z, cf_1, cf_1.err())
}

// Create builds a zip archive for module m from an abstract list of files
// and writes it to w.
//
// Create verifies the restrictions described in the package documentation
// and should not produce an archive that [Unzip] cannot extract. Create does not
// include files in the output archive if they don't belong in the module zip.
// In particular, Create will not include files in modules found in
// subdirectories, most files in vendor directories, or irregular files (such
// as symbolic links) in the output archive.
export function create(w: io::Writer, m: module_val::Version, files: [File]) -> Error {
    let mutable err: Error = nil
    function() {
        defer function() {
            if err != nil {
                err = &ZipError { verb: "create zip", err: err }
            }
        }()
        {
            let vers = module_val::canonical_version(m.version)
            if vers != m.version {
                err = fmt::errorf("version %q is not canonical (should be %q)", m.version, vers)
                return
            }
        }
        {
            let mutable err_1 = module_val::check(m.path, m.version)
            if err_1 != nil {
                err = err_1
                return
            }
        }
        let (cf, valid_files, valid_sizes) = check_files_1(files)
        {
            let mutable err_2 = cf.err()
            if err_2 != nil {
                err = err_2
                return
            }
        }
        let zw = zip::new_writer(w)
        let prefix = fmt::sprintf("%s@%s/", m.path, m.version)
        let add_file = function(f: File, path_1: string, size: int64) -> Error {
            let (rc, mutable err_3) = f.open()
            if err_3 != nil {
                return err_3
            }
            defer rc.close()
            let (w_1, _tmp) = zw.create(prefix + path_1)
            err_3 = _tmp
            if err_3 != nil {
                return err_3
            }
            let lr = (function() -> &io::LimitedReader { let mutable v = io::LimitedReader { r: rc, n: size + 1 }; return &v })()
            {
                let (_, mutable err_4) = io::copy(w_1, lr)
                if err_4 != nil {
                    return err_4
                }
            }
            if lr.n <= 0 {
                return fmt::errorf("file %q is larger than declared size", path_1)
            }
            return nil
        }
        for (i, f_1) in valid_files {
            let p = f_1.path()
            let size_1 = valid_sizes[i]
            {
                let mutable err_5 = add_file(f_1, p, size_1)
                if err_5 != nil {
                    err = err_5
                    return
                }
            }
        }
        err = zw.close()
        return
    }()
    return err
}

// CreateFromDir creates a module zip file for module m from the contents of
// a directory, dir. The zip content is written to w.
//
// CreateFromDir verifies the restrictions described in the package
// documentation and should not produce an archive that [Unzip] cannot extract.
// CreateFromDir does not include files in the output archive if they don't
// belong in the module zip. In particular, CreateFromDir will not include
// files in modules found in subdirectories, most files in vendor directories,
// or irregular files (such as symbolic links) in the output archive.
// Additionally, unlike [Create], CreateFromDir will not include directories
// named ".bzr", ".git", ".hg", or ".svn".
export function create_from_dir(w: io::Writer, m: module_val::Version, dir: string) -> Error {
    let mutable err: Error = nil
    function() {
        defer function() {
            {
                let (mutable zerr, ok) = try_as<&ZipError>(err)
                if ok {
                    zerr.path = dir
                } else if err != nil {
                    err = &ZipError { verb: "create zip from directory", path: dir, err: err }
                }
            }
        }()
        let (files, _, _tmp) = list_files_in_dir(dir)
        err = _tmp
        if err != nil {
            err = err
            return
        }
        err = create(w, m, files)
        return
    }()
    return err
}

// CreateFromVCS creates a module zip file for module m from the contents of a
// VCS repository stored locally. The zip content is written to w.
//
// repoRoot must be an absolute path to the base of the repository, such as
// "/Users/some-user/some-repo". If the repository is a Git repository,
// this path is expected to point to its worktree: it can't be a bare git
// repo.
//
// revision is the revision of the repository to create the zip from. Examples
// include HEAD or SHA sums for git repositories.
//
// subdir must be the relative path from the base of the repository, such as
// "sub/dir". To create a zip from the base of the repository, pass an empty
// string.
//
// If CreateFromVCS returns [UnrecognizedVCSError], consider falling back to
// [CreateFromDir].
export function create_from_vcs(w: io::Writer, m: module_val::Version, repo_root: string, revision: string, subdir: string) -> Error {
    let mutable err: Error = nil
    function() {
        defer function() {
            {
                let (mutable zerr, ok) = try_as<&ZipError>(err)
                if ok {
                    zerr.path = repo_root
                } else if err != nil {
                    err = &ZipError { verb: "create zip from version control system", path: repo_root, err: err }
                }
            }
        }()
        let mutable files_to_create: [File] = nil
        when {
            is_git_repo(repo_root) => {
                let (files, mutable err_1) = files_in_git_repo(repo_root, revision, subdir)
                if err_1 != nil {
                    err = err_1
                    return
                }
                files_to_create = files
            }
            _ => {
                err = &UnrecognizedVCSError { repo_root: repo_root }
                return
            }
        }
        err = create(w, m, files_to_create)
        return
    }()
    return err
}

// UnrecognizedVCSError indicates that no recognized version control system was
// found in the given directory.
export struct UnrecognizedVCSError {
    export repo_root: string `json:"RepoRoot"`,
}

export function (e: &UnrecognizedVCSError).error() -> string {
    return fmt::sprintf("could not find a recognized version control system at %q", e.repo_root)
}

// filesInGitRepo filters out any files that are git ignored in the directory.
function files_in_git_repo(dir: string, rev: string, subdir: string) -> ([File], Error) {
    let stderr = bytes::Buffer {}
    let stdout = bytes::Buffer {}
    let mutable cmd = exec::command("git", "-c", "core.autocrlf=input", "-c", "core.eol=lf", "archive", "--format=zip", rev)
    if subdir != "" {
        cmd.args = cmd.args.appending(subdir)
    }
    cmd.dir = dir
    cmd.env = os::environ().appending("PWD=" + dir)
    cmd.stdout = &stdout
    cmd.stderr = &stderr
    {
        let err = cmd.run()
        if err != nil {
            return (nil, fmt::errorf("error running `git archive`: %w, %s", err, stderr.string()))
        }
    }
    let raw_reader = bytes::new_reader(stdout.bytes())
    let (zip_reader, err_1) = zip::new_reader(raw_reader, (stdout.len() as int64))
    if err_1 != nil {
        return (nil, err_1)
    }
    let mutable have_license = false
    let mutable fs: [File] = nil
    for zf in zip_reader.file {
        if not strings::has_prefix(zf.file_header.name, subdir) or strings::has_suffix(zf.file_header.name, "/") {
            continue
        }
        let mutable n = strings::trim_prefix(zf.file_header.name, subdir)
        if n == "" {
            continue
        }
        n = strings::trim_prefix(n, "/")
        fs = fs.appending(ZipFile { name: n, f: zf })
        if n == "LICENSE" {
            have_license = true
        }
    }
    if not have_license and (subdir != "") {
        let mutable cmd_1 = exec::command("git", "cat-file", "blob", rev + ":LICENSE")
        cmd_1.dir = dir
        cmd_1.env = os::environ().appending("PWD=" + dir)
        let stdout_1 = bytes::Buffer {}
        cmd_1.stdout = &stdout_1
        {
            let err_2 = cmd_1.run()
            if err_2 == nil {
                fs = fs.appending(DataFile { name: "LICENSE", data: stdout_1.bytes() })
            }
        }
    }
    return (fs, nil)
}

// isGitRepo reports whether the given directory is a git repo.
function is_git_repo(dir: string) -> boolean {
    let stdout = (function() -> &bytes::Buffer { let mutable v = bytes::Buffer {}; return &v })()
    let mutable cmd = exec::command("git", "rev-parse", "--git-dir")
    cmd.dir = dir
    cmd.env = os::environ().appending("PWD=" + dir)
    cmd.stdout = stdout
    {
        let err = cmd.run()
        if err != nil {
            return false
        }
    }
    let mutable git_dir = strings::trim_space(stdout.string())
    if not filepath::is_abs(git_dir) {
        git_dir = filepath::join(dir, git_dir)
    }
    let want_dir = filepath::join(dir, ".git")
    return want_dir == git_dir
}

struct DirFile {
    file_path: string,
    slash_path: string,
    info: os::FileInfo,
}

export function (f: DirFile).path() -> string {
    return f.slash_path
}

export function (f: DirFile).lstat() -> (os::FileInfo, Error) {
    return (f.info, nil)
}

export function (f: DirFile).open() -> (io::ReadCloser, Error) {
    return os::open(f.file_path)
}

struct ZipFile {
    name: string,
    f: &zip::File,
}

export function (f: ZipFile).path() -> string {
    return f.name
}

export function (f: ZipFile).lstat() -> (os::FileInfo, Error) {
    return (f.f.file_info(), nil)
}

export function (f: ZipFile).open() -> (io::ReadCloser, Error) {
    return f.f.open()
}

struct DataFile {
    name: string,
    data: [byte],
}

export function (f: DataFile).path() -> string {
    return f.name
}

export function (f: DataFile).lstat() -> (os::FileInfo, Error) {
    return (DataFileInfo { f: f }, nil)
}

export function (f: DataFile).open() -> (io::ReadCloser, Error) {
    return (io::nop_closer(bytes::new_reader(f.data)), nil)
}

struct DataFileInfo {
    f: DataFile,
}

export function (fi: DataFileInfo).name() -> string {
    return path::base(fi.f.name)
}

export function (fi: DataFileInfo).size() -> int64 {
    return (fi.f.data.length() as int64)
}

export function (fi: DataFileInfo).mode() -> os::FileMode {
    return 0644
}

export function (fi: DataFileInfo).mod_time() -> time::Time {
    return time::Time {}
}

export function (fi: DataFileInfo).is_dir() -> boolean {
    return false
}

export function (fi: DataFileInfo).sys() -> any {
    return nil
}

// isVendoredPackage attempts to report whether the given filename is contained
// in a package whose import path contains (but does not end with) the component
// "vendor".
//
// The 'vers' parameter specifies the Go version declared in the module's
// go.mod file and must be a valid Go version according to the
// go/version.IsValid function.
// Vendoring behavior has evolved across Go versions, so this function adapts
// its logic accordingly.
function is_vendored_package(name: string, vers: string) -> boolean {
    if (version::compare(vers, "go1.24") >= 0) and (name == "vendor/modules.txt") {
        return true
    }
    let mutable i: integer = 0
    if strings::has_prefix(name, "vendor/") {
        i += "vendor/".length()
    } else {
        {
            let j = strings::index(name, "/vendor/")
            if j >= 0 {
                if version::compare(vers, "go1.24") >= 0 {
                    i = j + "/vendor/".length()
                } else {
                    i += "/vendor/".length()
                }
            } else {
                return false
            }
        }
    }
    return strings::contains(name[i..], "/")
}

// Unzip extracts the contents of a module zip file to a directory.
//
// Unzip checks all restrictions listed in the package documentation and returns
// an error if the zip archive is not valid. In some cases, files may be written
// to dir before an error is returned (for example, if a file's uncompressed
// size does not match its declared size).
//
// dir may or may not exist: Unzip will create it and any missing parent
// directories if it doesn't exist. If dir exists, it must be empty.
export function unzip(dir: string, m: module_val::Version, zip_file: string) -> Error {
    let mutable err: Error = nil
    function() {
        defer function() {
            if err != nil {
                err = &ZipError { verb: "unzip", path: zip_file, err: err }
            }
        }()
        {
            let (files, _) = os::read_dir(dir)
            if files.length() > 0 {
                err = fmt::errorf("target directory %v exists and is not empty", dir)
                return
            }
        }
        let (f, _tmp) = os::open(zip_file)
        err = _tmp
        if err != nil {
            err = err
            return
        }
        defer f.close()
        let (z, cf, _tmp_1) = check_zip_1(m, f)
        err = _tmp_1
        if err != nil {
            err = err
            return
        }
        {
            let mutable err_1 = cf.err()
            if err_1 != nil {
                err = err_1
                return
            }
        }
        let prefix = fmt::sprintf("%s@%s/", m.path, m.version)
        {
            let mutable err_2 = os::mkdir_all(dir, 0777)
            if err_2 != nil {
                err = err_2
                return
            }
        }
        for zf in z.file {
            let name = zf.file_header.name[prefix.length()..]
            if (name == "") or strings::has_suffix(name, "/") {
                continue
            }
            let dst = filepath::join(dir, name)
            {
                let mutable err_3 = os::mkdir_all(filepath::dir(dst), 0777)
                if err_3 != nil {
                    err = err_3
                    return
                }
            }
            let (w, mutable err_4) = os::open_file(dst, os::O_WRONLY | os::O_CREATE | os::O_EXCL, 0444)
            if err_4 != nil {
                err = err_4
                return
            }
            let (r, _tmp_2) = zf.open()
            err_4 = _tmp_2
            if err_4 != nil {
                w.close()
                err = err_4
                return
            }
            let lr = (function() -> &io::LimitedReader { let mutable v = io::LimitedReader { r: r, n: (zf.file_header.uncompressed_size64 as int64) + 1 }; return &v })()
            (_, err_4) = io::copy(w, lr)
            r.close()
            if err_4 != nil {
                w.close()
                err = err_4
                return
            }
            {
                let mutable err_5 = w.close()
                if err_5 != nil {
                    err = err_5
                    return
                }
            }
            if lr.n <= 0 {
                err = fmt::errorf("uncompressed size of file %s is larger than declared size (%d bytes)", zf.file_header.name, zf.file_header.uncompressed_size64)
                return
            }
        }
        err = nil
        return
    }()
    return err
}

// collisionChecker finds case-insensitive name collisions and paths that
// are listed as both files and directories.
//
// The keys of this map are processed with strToFold. pathInfo has the original
// path for each folded path.
type CollisionChecker = {string: PathInfo}

struct PathInfo {
    path: string,
    is_dir: boolean,
}

function (cc: CollisionChecker).check(p: string, is_dir: boolean) -> Error {
    return cc.check_fold(p, str_to_fold(p), is_dir)
}

function (mutable cc: CollisionChecker).check_fold(p: string, fold: string, is_dir: boolean) -> Error {
    {
        let (other, ok) = cc[fold]
        if ok {
            if p != other.path {
                return fmt::errorf("case-insensitive file name collision: %q and %q", other.path, p)
            }
            if is_dir != other.is_dir {
                return fmt::errorf("entry %q is both a file and a directory", p)
            }
            if not is_dir {
                return fmt::errorf("multiple entries for file %q", p)
            }
            return nil
        }
    }
    {
        let i = strings::last_index_byte(p, '/')
        if i >= 0 {
            let j = strings::last_index_byte(fold, '/')
            {
                let err = cc.check_fold(p[..<i], fold[..<j], true)
                if err != nil {
                    return err
                }
            }
        }
    }
    cc[fold] = PathInfo { path: p, is_dir: is_dir }
    return nil
}

// listFilesInDir walks the directory tree rooted at dir and returns a list of
// files, as well as a list of directories and files that were skipped (for
// example, nested modules and symbolic links).
function list_files_in_dir(dir: string) -> ([File], [FileError], Error) {
    let mutable files: [File] = nil
    _ = files
    let mutable omitted: [FileError] = nil
    _ = omitted
    let mutable err: Error = nil
    _ = err
    let mutable vers: string = ""
    {
        let (data, mutable err_1) = os::read_file(filepath::join(dir, "go.mod"))
        if err_1 == nil {
            vers = version::lang(parse_go_vers("go.mod", data))
        }
    }
    err = filepath::walk(dir, function(file_path: string, info: os::FileInfo, mutable err_2: Error) -> Error {
        if err_2 != nil {
            return err_2
        }
        let (rel_path, _tmp) = filepath::rel(dir, file_path)
        err_2 = _tmp
        if err_2 != nil {
            return err_2
        }
        let slash_path = filepath::to_slash(rel_path)
        if is_vendored_package(slash_path, vers) {
            omitted = omitted.appending(FileError { path: slash_path, err: err_vendored })
            return nil
        }
        if info.is_dir() {
            if file_path == dir {
                return nil
            }
            when filepath::base(file_path) is {
                ".bzr" | ".git" | ".hg" | ".svn" => {
                    omitted = omitted.appending(FileError { path: slash_path, err: err_vcs })
                    return filepath::skip_dir
                }
            }
            {
                let (go_mod_info, mutable err_3) = os::lstat(filepath::join(file_path, "go.mod"))
                if (err_3 == nil) and not go_mod_info.is_dir() {
                    omitted = omitted.appending(FileError { path: slash_path, err: err_submodule_dir })
                    return filepath::skip_dir
                }
            }
            return nil
        }
        if not info.mode().is_regular() {
            omitted = omitted.appending(FileError { path: slash_path, err: err_not_regular })
            return nil
        }
        files = files.appending(DirFile { file_path: file_path, slash_path: slash_path, info: info })
        return nil
    })
    if err != nil {
        return (nil, nil, err)
    }
    return (files, omitted, nil)
}

struct ZipError {
    verb: string,
    path: string,
    err: Error,
}

export function (e: &ZipError).error() -> string {
    if e.path == "" {
        return fmt::sprintf("%s: %v", e.verb, e.err)
    } else {
        return fmt::sprintf("%s %s: %v", e.verb, e.path, e.err)
    }
}

export function (e: &ZipError).unwrap() -> Error {
    return e.err
}

// strToFold returns a string with the property that
//
//	strings.EqualFold(s, t) iff strToFold(s) == strToFold(t)
//
// This lets us test a large set of strings for fold-equivalent
// duplicates without making a quadratic number of calls
// to EqualFold. Note that strings.ToUpper and strings.ToLower
// do not have the desired property in some corner cases.
function str_to_fold(s: string) -> string {
    {
        let mutable i = 0
        while i < s.length() {
            let c = s[i]
            if (c >= utf8::RUNE_SELF) or (('A' <= c) and (c <= 'Z')) {
                jump 'slow
            }
            i += 1
        }
    }
    return s
    label 'slow:
    let buf: bytes::Buffer = bytes::Buffer {}
    for r in s {
        loop {
            let r0 = r
            r = unicode::simple_fold(r0)
            if r <= r0 {
                break
            }
        }
        if ('A' <= r) and (r <= 'Z') {
            r += 'a' - 'A'
        }
        buf.write_rune(r)
    }
    return buf.string()
}
