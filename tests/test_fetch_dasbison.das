options gen2
require dastest/testing_boost public
require strings
require daslib/fio
require daslib/strings_boost
require bison/bison_macro

//! dasBison at its pin: the `VERSIONS.md` line and the fetched checkout's commit, the branches of
//! `scripts/fetch_dasbison.sh` in a stand-in root whose origin is a local repository, the module
//! folder `das` of `scripts/env.sh` passes only once the fetch exists, and a `[bison]` grammar built
//! with the annotation arguments the C parser relies on, over the one dasFlex `das` loads.

// the commit the `dasBison:` line of `versions` pins, "" without the line
def private dasbison_pin(versions : string) : string {
    for (line in split(versions, "\n")) {
        if (starts_with(line, "dasBison: ")) {
            return split(slice(line, 10), " ")[0]
        }
    }
    return ""
}

// `script` run by `sh -c` with its stdout and stderr in `out`
def private shell(script : string; var out : string&) : int => run_and_capture(["sh", "-c", "{script} 2>&1"], out, 120.0)

// `git` with a fixed author, for the stand-in repositories
let private GIT = "git -c user.name=t -c user.email=t@t"

[test(description = "VERSIONS.md pins dasBison to a full commit, and the fetched checkout is at it")]
def test_pin(t : T?) {
    let pin = dasbison_pin(fread("VERSIONS.md"))
    t |> equal(length(pin), 40, pin)
    if (!fexist("fetch/dasBison/.git")) {
        t |> skip("no fetch/dasBison: scripts/fetch_dasbison.sh")
        return
    }
    var head : string
    let rc = run_and_capture(["git", "-C", "fetch/dasBison", "rev-parse", "HEAD"], head, 30.0)
    t |> equal(rc, 0, head)
    t |> equal(strip(head), pin)
}

// a stand-in root at `dir` holding the fetch script and its helper, an origin repository `dir/up`
// with two commits on its default branch and a third on the branch `side` alone, and
// `dir/fetch/dasBison` cloned from it before `side` existed; the three commits, the second checked out
def private stand_in(t : T?; dir : string) : array<string> {
    mkdir_rec(path_join(dir, "scripts"))
    mkdir_rec(path_join(dir, "suites"))
    mkdir_rec(path_join(dir, "up"))
    var out : string
    var rc = run_and_capture(["cp", "scripts/fetch_dasbison.sh", path_join(dir, "scripts")], out, 30.0)
    t |> equal(rc, 0, out)
    rc = run_and_capture(["cp", "suites/fetch_common.sh", path_join(dir, "suites")], out, 30.0)
    t |> equal(rc, 0, out)
    let up = path_join(dir, "up")
    fwrite(path_join(up, "f.txt"), "1\n")
    rc = shell("cd '{up}' && git init -q && {GIT} add f.txt && {GIT} commit -q -m one && git rev-parse HEAD", out)
    t |> equal(rc, 0, out)
    let first = strip(out)
    fwrite(path_join(up, "f.txt"), "2\n")
    rc = shell("cd '{up}' && {GIT} commit -q -am two && git rev-parse HEAD", out)
    t |> equal(rc, 0, out)
    let second = strip(out)
    rc = shell("git clone -q '{up}' '{dir}/fetch/dasBison'", out)
    t |> equal(rc, 0, out)
    fwrite(path_join(up, "f.txt"), "side\n")
    rc = shell("cd '{up}' && git checkout -q -b side && {GIT} commit -q -am side && git rev-parse HEAD && git checkout -q -", out)
    t |> equal(rc, 0, out)
    let side = strip(split(strip(out), "\n")[0])
    return <- [first, second, side]
}

// fetch_dasbison.sh in the stand-in root under a VERSIONS.md naming `pin` ("" for no line): its exit
// code, its output in `out` and the checkout's commit after it in `head`
def private fetch(dir, pin : string; var out, head : string&) : int {
    fwrite(path_join(dir, "VERSIONS.md"), empty(pin) ? "daScript commit: 0 (a stand-in)\n" : "dasBison: {pin} (a stand-in)\n")
    let rc = shell("bash '{dir}/scripts/fetch_dasbison.sh'", out)
    var at : string
    shell("git -C '{dir}/fetch/dasBison' rev-parse HEAD", at)
    head = strip(at)
    return rc
}

[test(description = "fetch_dasbison.sh leaves a clean checkout at the pin alone, moves a clean one to the pin, fetching a commit it lacks from a branch other than the default one, and refuses a checkout with local changes, a commit nowhere and a VERSIONS.md with no pin", timeout = 300)]
def test_fetch_script(t : T?) {
    let dir = path_join(test_temp_dir(), "fetch_dasbison")
    let commits <- stand_in(t, dir)
    let first = commits[0]
    let second = commits[1]
    let side = commits[2]
    t |> run("no pin: refused") @(t : T?) {
        var out, head : string
        let rc = fetch(dir, "", out, head)
        t |> equal(rc, 1, out)
        t |> success(find(out, "names no dasBison pin") >= 0, out)
    }
    t |> run("clean at the pin: left alone, silently") @(t : T?) {
        var out, head : string
        let rc = fetch(dir, second, out, head)
        t |> equal(rc, 0, out)
        t |> equal(out, "")
        t |> equal(head, second)
    }
    t |> run("clean at another commit: moved to the pin") @(t : T?) {
        var out, head : string
        let rc = fetch(dir, first, out, head)
        t |> equal(rc, 0, out)
        t |> equal(strip(out), "fetch: dasBison at {first}")
        t |> equal(head, first)
    }
    t |> run("a pin only an unmerged branch holds, which the checkout lacks: fetched from its origin") @(t : T?) {
        var out, head : string
        let rc = fetch(dir, side, out, head)
        t |> equal(rc, 0, out)
        t |> equal(strip(out), "fetch: dasBison at {side}")
        t |> equal(head, side)
    }
    t |> run("local changes: refused, the checkout untouched") @(t : T?) {
        var out, head, before : string
        shell("git -C '{dir}/fetch/dasBison' rev-parse HEAD", before)
        fwrite(path_join(dir, "fetch/dasBison/f.txt"), "edited\n")
        let rc = fetch(dir, first, out, head)
        t |> equal(rc, 1, out)
        t |> success(find(out, "has local changes") >= 0, out)
        t |> equal(head, strip(before))
        t |> equal(fread(path_join(dir, "fetch/dasBison/f.txt")), "edited\n")
    }
    t |> run("a pin no repository holds: refused") @(t : T?) {
        var out, head : string
        var rc = shell("git -C '{dir}/fetch/dasBison' checkout -q -- f.txt", out)
        t |> equal(rc, 0, out)
        rc = fetch(dir, "0000000000000000000000000000000000000000", out, head)
        t |> success(rc != 0, out)
    }
}

[test(description = "`das` of env.sh loads fetch/dasBison as a module folder only once it exists, after fetch/dasFlex", timeout = 120)]
def test_das_module_folders(t : T?) {
    let dir = path_join(test_temp_dir(), "env_das_bison")
    mkdir_rec(path_join(dir, "scripts"))
    var out : string
    var rc = run_and_capture(["cp", "scripts/env.sh", path_join(dir, "scripts")], out, 30.0)
    t |> equal(rc, 0, out)
    let call = "DASLANG=echo bash -c \". '{dir}/scripts/env.sh' && das x.das\""
    let base = "-load_module {dir}/dasCRuntime -load_module {dir}/c_runtime"
    rc = shell(call, out)
    t |> equal(rc, 0, out)
    t |> equal(strip(out), "{base} x.das")
    mkdir_rec(path_join(dir, "fetch/dasBison"))
    rc = shell(call, out)
    t |> equal(rc, 0, out)
    t |> equal(strip(out), "{base} -load_module {dir}/fetch/dasBison x.das")
    mkdir_rec(path_join(dir, "fetch/dasFlex"))
    rc = shell(call, out)
    t |> equal(rc, 0, out)
    t |> equal(strip(out), "{base} -load_module {dir}/fetch/dasFlex -load_module {dir}/fetch/dasBison x.das")
}

enum SumTok {
    NUM = 256
}

//! a token of the hand-made array: the fields the generated driver reads, and the number's value
struct SumToken {
    kind : int
    line : int
    col : int
    value : int
}

//! a lexer over a ready token array: the fields the generated driver reads, by name
struct SumLexer {
    toks : array<SumToken>
    pos : int
    line : int
    col : int
    tok : SumToken
    failed : bool
    err : string
    file : string
}

struct SumParser : ParserStatus {
    lexer : SumLexer
}

def private sum_scan(var lx : SumLexer) : bool {
    return false if (lx.pos >= length(lx.toks))
    lx.tok = lx.toks[lx.pos]
    lx.col = lx.tok.col + 1
    lx.pos++
    return true
}

[bison(tokens = SumTok, lexer = sum_scan, default_reduction = "consistent", expected = 0, expected_rr = 0)]
def sum_parse(var p : SumParser) : int {
    rule("e", "e '+' t") <| $(a, b : int) => a + b
    rule("e", "t")
    rule("t", "NUM") <| $(n : SumToken) => n.value
}

// a parser over `toks`: a number token per int, a '+' per -1, each at its own column
def private sum_open(var p : SumParser; toks : array<int>) {
    var lexed <- [for (v, col in toks, count(1)); v < 0 ? SumToken(kind = '+', line = 1, col = col) : SumToken(kind = int(SumTok.NUM), line = 1, col = col, value = v)]
    p.lexer <- SumLexer(toks <- lexed, line = 1, col = 1, file = "sum")
    p.failed = false
}

[test(description = "a [bison] grammar over a hand-made token array, built with default_reduction, expected and expected_rr, parses a sum and refuses a sum missing its last operand")]
def test_bison_grammar(t : T?) {
    var p : SumParser
    sum_open(p, [2, -1, 3, -1, 40])
    t |> equal(sum_parse(p), 45)
    t |> success(!p.failed, p.err)
    sum_open(p, [2, -1])
    sum_parse(p)
    t |> success(p.failed)
    t |> success(find(p.err, "unexpected end of input, expected one of: NUM") >= 0, p.err)
}
