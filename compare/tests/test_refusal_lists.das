options gen2
require dastest/testing_boost public
require daslib/fio
require ../types/refusal_lists.das

//! `compare/types/refusal_lists.das`: whether Dumper C's refusal names its place, Dumper A's refusal
//! as the list keeps it, the refusal list's entries and text, and the verdict on a unit Dumper A
//! refuses.

[test(description = "a refusal names its place when a step's message starts with a file, a line and a column; a message with no place, a place missing its column and a bare text do not")]
def test_refusal_located(t : T?) {
    t |> success(refusal_located("builder: /a/b.c:4:12: a prefixed string literal is not typed yet"))
    t |> success(refusal_located("parser: x.h:1:1: #error boom"))
    t |> success(refusal_located("/a/b.c:3:9: an enum with no definition"))
    t |> success(!refusal_located("parser: cannot read /a/b.c"))
    t |> success(!refusal_located("builder: /a/b.c:4: no column"))
    t |> success(!refusal_located("builder: a prefixed string literal: x"))
    t |> success(!refusal_located("builder: :4:12: no file"))
    t |> success(!refusal_located("builder: b.c:x:12: no line"))
    t |> success(!refusal_located(""))
}

[test(description = "Dumper A's refusal as the list keeps it: its first line, the unit's folder out of every path, tabs as spaces")]
def test_refusal_reason(t : T?) {
    t |> equal(refusal_reason("/s/x/00209.c", "/s/x/00209.c:3:5: an enum\twith no definition\nmore"), "00209.c:3:5: an enum with no definition")
    t |> equal(refusal_reason("/s/x/a.c", "libclang: /s/x/a.c:1:2: error: boom; see /s/x/b.h"), "libclang: a.c:1:2: error: boom; see b.h")
    t |> equal(refusal_reason("/s/x/a.c", "clang exited 1:\n/s/x/a.c:1:1: error"), "clang exited 1:")
    // a unit named by a relative path: clang names it by its full path, which comes out too
    let full = get_full_file_name("compare/types/fixtures")
    t |> equal(refusal_reason("compare/types/fixtures/generic.c", "{full}/generic.c:2:9: x; compare/types/fixtures/b.h"), "generic.c:2:9: x; b.h")
}

[test(description = "a refusal list's entries: a key and its reason a line, comments and blank lines aside; a line with no tab keeps an empty reason")]
def test_refusal_entries(t : T?) {
    let listed <- refusal_entries("# a list\nlinux 00209\ta.c:1:1: x\n\nmsvc 00210\nmsvc 00213\tb: c\td\n")
    t |> equal(length(listed), 3)
    t |> equal(listed?["linux 00209"] ?? "?", "a.c:1:1: x")
    t |> equal(listed?["msvc 00210"] ?? "?", "")
    t |> equal(listed?["msvc 00213"] ?? "?", "b: c\td")
}

[test(description = "a refusal list's text: the listed entries but the dropped ones, a run's entries over the listed ones' reasons, sorted by key, under its comment")]
def test_refusal_list_text(t : T?) {
    let listed <- {"linux 00213" => "old", "linux 00001" => "gone", "msvc 00209" => "kept"}
    let run <- {"linux 00213" => "new", "linux 00002" => "added"}
    t |> equal(refusal_list_text(listed, run, ["linux 00001"]), "{REFUSAL_LIST_HEADER}linux 00002\tadded\nlinux 00213\tnew\nmsvc 00209\tkept\n")
    t |> equal(refusal_entries(refusal_list_text(listed, run, ["linux 00001"]))?["msvc 00209"] ?? "?", "kept")
}

[test(description = "the verdict on a unit Dumper A refuses: Dumper C refusing at a place, refusing with none, accepting")]
def test_c_verdict(t : T?) {
    t |> equal(c_verdict("builder: a.c:1:2: x"), RefusalVerdict.refuses)
    t |> equal(c_verdict("parser: cannot read a.c"), RefusalVerdict.unplaced)
    t |> equal(c_verdict(""), RefusalVerdict.accepts)
}
