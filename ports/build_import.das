options gen2

require strings
require daslib/strings_boost
require daslib/fio
require puredoom
require ../chibicc/sources.das

//! The folders of the ports repository no program publish writes, `puredoom-readable/` and
//! `chibicc/`, each built whole into a folder of the caller's for the publisher's `--import`
//! (`ARCHITECTURE_IMPORT.md`): every file either a tool's output (a conversion, the vendored runtime,
//! the commit stamps) or a source this repository or its fetch holds, copied. Run from the
//! repository root: `daslang ports/build_import.das -- --folder puredoom-readable --to <dir>
//! --ugly <dir>`, `... -- --folder chibicc --to <dir>`, or `... -- --verify-ugly <dir>`.

//! the import folders this command builds
let IMPORT_FOLDERS <- ["puredoom-readable", "chibicc"]

//! the sha256 list of the files of `ugly/doom/`, as `sha256sum` writes it
let UGLY_LIST = "ports/puredoom-readable/ugly/doom.sha256"

//! the file of each built part naming the commit it was produced at
let COMMIT_STAMP = "c2das-re.commit"

// the folder the chibicc conversion is written to, the harness's own work folder
let private CHIBICC_WORK = "chibicc/work/import"

//! a file copied into the import folder: its path under the repository root, its path under the folder
struct Copy {
    src : string
    dst : string
}

//! Every file of `dir` whose name ends with `suffix`, each as `<into>/<name>`, sorted; none found is
//! one entry of `missing` naming the glob, `<dir>/*<suffix>`.
def private copies_of(dir, suffix, into : string; var missing : array<string>) : array<Copy> {
    var names : array<string>
    if (stat(dir).is_dir) {
        dir(dir) $(name) {
            if (name |> ends_with(suffix)) {
                names |> push(name)
            }
        }
    }
    sort(names)
    if (empty(names)) {
        missing |> push("{dir}/*{suffix}")
    }
    return <- [for (name in names); Copy(src = path_join(dir, name), dst = path_join(into, name))]
}

//! The repository sources `folder` copies, checked before any tool runs: each one absent is an
//! entry of `missing`.
def source_copies(folder : string; var missing : array<string>) : array<Copy> {
    var copies : array<Copy>
    if (folder == "puredoom-readable") {
        let own = "ports/puredoom-readable"
        copies |> push(Copy(src = "{own}/README.md.src", dst = "README.md"))
        copies |> push(Copy(src = "{own}/TASKS.md.src", dst = "TASKS.md"))
        copies |> push(Copy(src = "{own}/fetch_wad.sh", dst = "fetch_wad.sh"))
        copies |> push(Copy(src = "{own}/gitignore", dst = ".gitignore"))
        copies |> push(Copy(src = "{own}/check.sh", dst = "check.sh"))
        copies |> push(Copy(src = "{own}/ugly/{COMMIT_STAMP}", dst = "ugly/{COMMIT_STAMP}"))
        copies |> push(Copy(src = "doom/doom.c2das", dst = "doom.c2das"))
    } else {
        copies |> push(Copy(src = "ports/chibicc/README.md.src", dst = "README.md"))
        copies |> push(Copy(src = "chibicc/fetch.sh", dst = "port/fetch.sh"))
        copies |> push(Copy(src = SIDECAR, dst = "readable/chibicc.c2das"))
    }
    for (c in copies) {
        if (!stat(c.src).is_reg) {
            missing |> push(c.src)
        }
    }
    if (folder == "puredoom-readable" && !stat(UGLY_LIST).is_reg) {
        missing |> push(UGLY_LIST)
    }
    if (folder == "puredoom-readable") {
        let patches <- copies_of("doom/patches", ".patch", "patches", missing)
        let refs <- copies_of("doom/ref", ".log", "ref", missing)
        copies |> push_from(patches, refs)
    } else {
        copies |> push_from(copies_of("chibicc/patches", ".patch", "port", missing))
    }
    return <- copies
}

//! The files under `dir`, relative to it, sorted.
def private files_under(dir : string) : array<string> {
    var files : array<string>
    dir_rec(dir) $(rel, is_dir) {
        if (!is_dir) {
            files |> push(rel)
        }
    }
    sort(files)
    return <- files
}

//! The errors of the folder `dir` against `UGLY_LIST`: a listed file missing, a file the list does
//! not name, a file whose sha256 is not the listed one; none when it holds exactly the listed files.
def ugly_errors(dir : string) : array<string> {
    var errors : array<string>
    var want : table<string; string>
    for (line in split(fread(UGLY_LIST), "\n")) {
        let at = find(line, "  ")
        if (at > 0) {
            want.insert(slice(line, at + 2), slice(line, 0, at))
        }
    }
    if (empty(want)) {
        errors |> push("{UGLY_LIST}: no checksum")
        return <- errors
    }
    let files <- files_under(dir)
    var have : table<string; string>
    if (!empty(files)) {
        var out : string
        var argv <- ["sha256sum", "--"]
        argv |> push_from(files)
        if (run_and_capture(argv, dir, array<string>(), out, 600.0) != 0) {
            errors |> push("{dir}: sha256sum failed: {out}")
            return <- errors
        }
        for (line in split(out, "\n")) {
            let at = find(line, "  ")
            if (at > 0) {
                have.insert(slice(line, at + 2), slice(line, 0, at))
            }
        }
    }
    var names <- [for (name in keys(want)); name]
    sort(names)
    for (name in names) {
        let got = have?[name] ?? ""
        let listed = want?[name] ?? ""
        if (empty(got)) {
            errors |> push("{dir}/{name}: missing; {UGLY_LIST} lists it")
        } elif (got != listed) {
            errors |> push("{dir}/{name}: sha256 {got}, {UGLY_LIST} holds {listed}")
        }
    }
    for (name in files) {
        if (!key_exists(want, name)) {
            errors |> push("{dir}/{name}: not in {UGLY_LIST}")
        }
    }
    return <- errors
}

// the daslang invocation with this repository's runtime modules, then `script` and `args`
def private daslang_run(script : string; args : array<string>) : array<string> {
    var argv <- [get_das_root() + "/bin/daslang", "-load_module", get_full_file_name("dasCRuntime"), "-load_module", get_full_file_name("c_runtime"), script, "--"]
    argv |> push_from(args)
    return <- argv
}

// the last non-empty line of a tool's output
def private last_line(text : string) : string {
    var last = ""
    for (line in split(text, "\n")) {
        if (!empty(strip(line))) {
            last = strip(line)
        }
    }
    return last
}

// `argv` run in the repository root, its output kept in `out`; false, logged as `what` failing,
// on a non-zero exit
def private tool(what : string; argv : array<string>; timeout : float; var out : string&) : bool {
    to_log(LOG_INFO, "build_import: " + join(argv, " ") + "\n")
    let rc = run_and_capture(argv, out, timeout)
    if (rc != 0) {
        to_log(LOG_ERROR, "build_import: {what} failed (exit {rc}): {last_line(out)}\n")
        return false
    }
    return true
}

//! The commit of the repository as `<full sha> <git describe --tags --always --dirty>`, "" when
//! git names none.
def commit_stamp : string {
    var sha, describe : string
    if (run_and_capture(["git", "rev-parse", "HEAD"], sha, 60.0) != 0) {
        return ""
    }
    return run_and_capture(["git", "describe", "--tags", "--always", "--dirty"], describe, 60.0) == 0 ? "{strip(sha)} {strip(describe)}" : ""
}

// `src` copied to `<to>/<dst>`, its mode kept, so an executable script stays executable
def private copy_in(src, to, dst : string) : bool {
    let target = path_join(to, dst)
    mkdir_rec(dir_name(target))
    var out : string
    if (run_and_capture(["cp", src, target], out, 60.0) != 0) {
        to_log(LOG_ERROR, "build_import: cannot copy {src} to {target}: {out}\n")
        return false
    }
    return true
}

// the files a conversion's `program.modules.txt` in `tree` lists, with `extra`, as copies into `into`
def private listed_copies(tree, into : string; extra : array<string>; var missing : array<string>) : array<Copy> {
    var names <- [for (line in split(fread(path_join(tree, "program.modules.txt")), "\n")); strip(line); where !empty(strip(line))]
    if (empty(names)) {
        missing |> push(path_join(tree, "program.modules.txt"))
    }
    names |> push_from(extra)
    var copies : array<Copy>
    copies |> reserve(length(names))
    for (name in names) {
        let src = path_join(tree, name)
        if (!stat(src).is_reg) {
            missing |> push(src)
        }
        copies |> push(Copy(src = src, dst = path_join(into, name)))
    }
    return <- copies
}

// the tool steps of `puredoom-readable/`: the fetch, the conversion, the runtime; the copies of
// their output, the fetch's license among them, in `copies`
def private puredoom_tools(to : string; var copies : array<Copy>) : bool {
    var out : string
    if (!tool("doom/fetch.sh", ["bash", "doom/fetch.sh"], 3600.0, out)) {
        return false
    }
    let rc = run_and_capture(daslang_run("doom/run.das", ["--convert", "--layout", "source"]), out, 7200.0)
    // the run also exits 1 when units converted alone do not link; the program's line is the verdict
    if (!program_converted(out)) {
        to_log(LOG_ERROR, "build_import: doom/run.das --convert --layout source did not convert the program (exit {rc}): {last_line(out)}\n")
        return false
    }
    var missing : array<string>
    copies |> push_from(listed_copies("doom/work/source", "processed/doom", ["program.layout.txt"], missing))
    copies |> push(Copy(src = "doom/fetch/PureDOOM/LICENSE", dst = "LICENSE"))
    if (!stat("doom/fetch/PureDOOM/LICENSE").is_reg) {
        missing |> push("doom/fetch/PureDOOM/LICENSE")
    }
    if (!empty(missing)) {
        to_log(LOG_ERROR, "build_import: the tools wrote no {join(missing, ", ")}\n")
        return false
    }
    return tool("ports/vendor_runtime.das", daslang_run("ports/vendor_runtime.das", [path_join(to, "runtime")]), 600.0, out)
}

// the tool steps of `chibicc/`: the fetch and the conversion; the copies of their output in `copies`
def private chibicc_tools(var copies : array<Copy>) : bool {
    var out : string
    if (!tool("chibicc/fetch.sh", ["bash", "chibicc/fetch.sh"], 3600.0, out)) {
        return false
    }
    rmdir_rec(CHIBICC_WORK)
    mkdir_rec(CHIBICC_WORK)
    let manifest = path_join(CHIBICC_WORK, "chibicc.program.json")
    if (!fwrite(manifest, program_manifest())) {
        to_log(LOG_ERROR, "build_import: cannot write {manifest}\n")
        return false
    }
    let tree = path_join(CHIBICC_WORK, "readable")
    if (!tool("the chibicc conversion", daslang_run("converter/main.das", ["--program", manifest, "--out", tree, "--target", "linux", "--sidecar", SIDECAR]), 1800.0, out)) {
        return false
    }
    var missing : array<string>
    copies |> push_from(listed_copies(tree, "readable", array<string>(), missing))
    let license = path_join(SOURCES, "LICENSE")
    copies |> push(Copy(src = license, dst = "LICENSE"))
    if (!stat(license).is_reg) {
        missing |> push(license)
    }
    if (!empty(missing)) {
        to_log(LOG_ERROR, "build_import: the tools wrote no {join(missing, ", ")}\n")
        return false
    }
    return true
}

//! `folder` built into `to`: 0 when the folder is whole, 1 on a refusal or a failed step, each logged.
//! The inputs are checked before the first tool runs: `to` absent or empty, every repository
//! source present, `ugly` (`puredoom-readable/` only) holding exactly the files `UGLY_LIST` names
//! with their sha256.
[arch(at="ARCHITECTURE_IMPORT.md#build-import")]
def build_import(folder, to, ugly : string) : int {
    if (!has_value(IMPORT_FOLDERS, folder)) {
        to_log(LOG_ERROR, "build_import: --folder takes {join(IMPORT_FOLDERS, " or ")}, not `{folder}`\n")
        return 1
    }
    if ((folder == "puredoom-readable") == empty(ugly)) {
        to_log(LOG_ERROR, "build_import: --ugly <dir> is given for puredoom-readable and only for it\n")
        return 1
    }
    if (stat(to).is_valid && !empty(files_under(to))) {
        to_log(LOG_ERROR, "build_import: {to} holds files; the folder is built into an empty or new one\n")
        return 1
    }
    var missing : array<string>
    var copies <- source_copies(folder, missing)
    for (m in missing) {
        to_log(LOG_ERROR, "build_import: {m}: a source of {folder}/ the repository does not hold\n")
    }
    if (!empty(missing)) {
        return 1
    }
    if (!empty(ugly)) {
        let errors <- ugly_errors(ugly)
        for (e in errors) {
            to_log(LOG_ERROR, "build_import: {e}\n")
        }
        if (!empty(errors)) {
            return 1
        }
        let inputs <- files_under(ugly)
        copies |> reserve(length(copies) + length(inputs))
        for (name in inputs) {
            copies |> push(Copy(src = path_join(ugly, name), dst = path_join("ugly/doom", name)))
        }
    }
    let stamp = commit_stamp()
    if (empty(stamp)) {
        to_log(LOG_ERROR, "build_import: run it from the root of a c2das-re checkout (git names no commit here)\n")
        return 1
    }
    mkdir_rec(to)
    if (!(folder == "puredoom-readable" ? puredoom_tools(to, copies) : chibicc_tools(copies))) {
        return 1
    }
    for (c in copies) {
        if (!copy_in(c.src, to, c.dst)) {
            return 1
        }
    }
    let stamp_path = path_join(to, folder == "puredoom-readable" ? "processed/{COMMIT_STAMP}" : "readable/{COMMIT_STAMP}")
    if (!fwrite(stamp_path, "{stamp}\n")) {
        to_log(LOG_ERROR, "build_import: cannot write {stamp_path}\n")
        return 1
    }
    print("build_import: {folder} into {to}, {stamp}\n")
    return 0
}

//! `main` over the arguments after `--`: 2 on a command line it does not read.
def build_import_main(args : array<string>) : int {
    let at = find_index(args, "--")
    var folder, to, ugly, verify : string
    var i = at + 1
    var bad = at < 0
    while (!bad && i < length(args)) {
        let flag = args[i]
        if (i + 1 >= length(args)) {
            bad = true
        } elif (flag == "--folder") {
            folder = args[i + 1]
        } elif (flag == "--to") {
            to = args[i + 1]
        } elif (flag == "--ugly") {
            ugly = args[i + 1]
        } elif (flag == "--verify-ugly") {
            verify = args[i + 1]
        } else {
            bad = true
        }
        i += 2
    }
    if (!bad && !empty(verify) && empty(folder) && empty(to) && empty(ugly)) {
        let errors <- ugly_errors(verify)
        for (e in errors) {
            to_log(LOG_ERROR, "build_import: {e}\n")
        }
        if (empty(errors)) {
            print("build_import: {verify} holds the files of {UGLY_LIST}\n")
        }
        return empty(errors) ? 0 : 1
    }
    if (bad || empty(folder) || empty(to) || !empty(verify)) {
        to_log(LOG_ERROR, "usage: daslang ports/build_import.das -- --folder puredoom-readable --to <dir> --ugly <dir> | --folder chibicc --to <dir> | --verify-ugly <dir>\n")
        return 2
    }
    return build_import(folder, to, ugly)
}

[export]
def main : int {
    let args <- get_command_line_arguments()
    return build_import_main(args)
}
