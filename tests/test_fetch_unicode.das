options gen2
require dastest/testing_boost public
require strings
require daslib/fio
require daslib/strings_boost

//! `scripts/fetch_unicode.sh` in a stand-in root: its refusals of a malformed `unicode:` line, a
//! download kept only at its pinned hash, and a present file checked, not fetched again. Its `curl`
//! is a stand-in that copies the file from a local folder, so no test reaches the network.

// `script` run by `sh -c` with its stdout and stderr in `out`
def private shell(script : string; var out : string&) : int => run_and_capture(["sh", "-c", "{script} 2>&1"], out, 120.0)

// the sha256 of the file at `path`
def private sha256_of(t : T?; path : string) : string {
    var out : string
    let rc = shell("sha256sum '{path}' | cut -d' ' -f1", out)
    t |> equal(rc, 0, out)
    return strip(out)
}

// a stand-in root at `dir`: the fetch script, a `curl` in `dir/bin` copying `<url's file name>` from
// `dir/src`, and the two files there
def private stand_in(t : T?; dir : string) {
    mkdir_rec(path_join(dir, "scripts"))
    mkdir_rec(path_join(dir, "bin"))
    mkdir_rec(path_join(dir, "src"))
    var out : string
    var rc = run_and_capture(["cp", "scripts/fetch_unicode.sh", path_join(dir, "scripts")], out, 30.0)
    t |> equal(rc, 0, out)
    fwrite(path_join(dir, "bin/curl"), ("#!/bin/sh\nwhile [ $# -gt 0 ]; do case \"$1\" in -o) out=\"$2\"; shift 2 ;; -*) shift ;; *) url=\"$1\"; shift ;; esac; done\n" +
                                        "cp \"{dir}/src/$(basename \"$url\")\" \"$out\"\n"))
    rc = run_and_capture(["chmod", "+x", path_join(dir, "bin/curl")], out, 30.0)
    t |> equal(rc, 0, out)
    fwrite(path_join(dir, "src/UnicodeData.txt"), "0041;LATIN CAPITAL LETTER A;Lu;;\n")
    fwrite(path_join(dir, "src/NameAliases.txt"), "0000;NULL;control\n")
}

// the `unicode:` line pinning the two files of version 9.9.9 at `data` and `aliases`
def private pin_line(data, aliases : string) : string {
    let base = "https://www.unicode.org/Public/9.9.9/ucd"
    return "unicode: 9.9.9 (a stand-in: {base}/UnicodeData.txt (sha256 {data}) and {base}/NameAliases.txt (sha256 {aliases}))\n"
}

// fetch_unicode.sh in the stand-in root under a VERSIONS.md holding `versions`: its exit code, its
// output in `out`
def private fetch(dir, versions : string; var out : string&) : int {
    fwrite(path_join(dir, "VERSIONS.md"), versions)
    return shell("PATH='{dir}/bin':\"$PATH\" bash '{dir}/scripts/fetch_unicode.sh'", out)
}

[test(description = "fetch_unicode.sh refuses a VERSIONS.md with no unicode pin and one naming one file; downloads both files at their pinned hashes, then leaves them alone; refuses a download of another hash, keeping nothing of it, and a present file of another hash", timeout = 120)]
def test_fetch_script(t : T?) {
    let dir = path_join(test_temp_dir(), "fetch_unicode")
    stand_in(t, dir)
    let data = sha256_of(t, path_join(dir, "src/UnicodeData.txt"))
    let aliases = sha256_of(t, path_join(dir, "src/NameAliases.txt"))
    let fetched = path_join(dir, "fetch/unicode/9.9.9")
    t |> run("no pin: refused") @(t : T?) {
        var out : string
        t |> equal(fetch(dir, "lua: 5.4.8\n", out), 1, out)
        t |> success(find(out, "names no unicode pin") >= 0, out)
    }
    t |> run("one file named: refused") @(t : T?) {
        var out : string
        t |> equal(fetch(dir, "unicode: 9.9.9 (https://www.unicode.org/Public/9.9.9/ucd/UnicodeData.txt (sha256 {data}))\n", out), 1, out)
        t |> success(find(out, "names two files") >= 0, out)
    }
    t |> run("a download of another hash: refused, nothing of it kept") @(t : T?) {
        var out : string
        t |> equal(fetch(dir, pin_line(aliases, aliases), out), 1, out)
        t |> success(find(out, "VERSIONS.md pins {aliases}") >= 0, out)
        t |> success(!fexist(path_join(fetched, "UnicodeData.txt")), out)
        t |> success(!fexist(path_join(fetched, "UnicodeData.txt.part")), out)
    }
    t |> run("both at their pins: downloaded, then left alone") @(t : T?) {
        var out : string
        t |> equal(fetch(dir, pin_line(data, aliases), out), 0, out)
        t |> equal(out, "fetch: UnicodeData.txt of Unicode 9.9.9\nfetch: NameAliases.txt of Unicode 9.9.9\n")
        t |> equal(fread(path_join(fetched, "NameAliases.txt")), "0000;NULL;control\n")
        var rc = run_and_capture(["rm", "-f", "--", path_join(dir, "src/UnicodeData.txt")], out, 30.0)
        t |> equal(rc, 0, out)
        rc = fetch(dir, pin_line(data, aliases), out)
        t |> equal(rc, 0, out)
        t |> equal(out, "")
    }
    t |> run("a present file of another hash: refused") @(t : T?) {
        var out : string
        fwrite(path_join(fetched, "NameAliases.txt"), "edited\n")
        t |> equal(fetch(dir, pin_line(data, aliases), out), 1, out)
        t |> success(find(out, "has sha256") >= 0, out)
    }
}
