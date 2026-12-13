options gen2

module int_lit_gate public

require strings
require daslib/fio
require daslib/strings_boost
require dastest/review_gate

//! The `int_lit` writers' check, which `converter/REVIEW.das` and `frontend/REVIEW.das` run over
//! their folders: an `int_lit`'s value is decimal text (docs/c-ir-spec.md:137), `int_lit_text`'s,
//! and das writes a `uint64` interpolation `0x` hexadecimal.

//! What a line that builds an `int_lit` node holds.
let INT_LIT_NODE = "e = \"int_lit\""

//! What a line that interpolates a `uint64` conversion holds.
let UINT64_TEXT = "\{uint64("

//! Findings of the file `path`: each line that builds an `int_lit` node and interpolates a
//! `uint64` conversion.
def check_int_lit_file(path : string) {
    for (line, line_no in split(fread(path), "\n"), count(1)) {
        if (find(line, INT_LIT_NODE) >= 0 && find(line, UINT64_TEXT) >= 0) {
            gate_finding(path, line_no, "builds an `int_lit` whose value interpolates a `uint64`, which das writes `0x` hexadecimal: write `int_lit_text`'s decimal text (docs/c-ir-spec.md:137)")
        }
    }
}

//! Findings of every `.das` file under the folder `root` (`check_int_lit_file`), its fixtures and
//! work folders among them.
def check_int_lit_writers(root : string) {
    var files : array<string>
    dir_rec(root) $(name, is_dir) {
        if (!is_dir && ends_with(name, ".das")) {
            files |> push(path_join(root, clone_string(name)))
        }
    }
    sort(files)
    for (path in files) {
        check_int_lit_file(path)
    }
}
