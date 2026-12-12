options gen2
// the pipeline parses clang's JSON dump below the test's own frames: a deep expression tree
// overflows the default 16 KB context stack
options stack = 1048576
require dastest/testing_boost public
require strings
require daslib/fio
require daslib/strings_boost
require daslib/sha_256
require math
require ../pipeline.das
require ../layout.das
require ../tiers.das
require ../dumper_a.das
require ../emit.das

//! The source module layout (`converter/layout.das`, `ARCHITECTURE_LAYOUT.md`): a program of four
//! files in two folders converted into a module per file, a cluster of two fragments, a header's
//! types module and the module of the types no file defines, run against the native build of the
//! same files under the interpreter and the JIT; the same program in the single layout, byte for
//! byte the module the link gives (the link's text before the layout plus the carried C comments);
//! a type cycle across two headers; the refusals.

let TREE = "converter/tests/fixtures/p5_layout_tree"
let TYPES = "converter/tests/fixtures/p5_layout_types"
let CUT = "converter/tests/fixtures/p5_layout_cut"
let TYPE_FIELD = "converter/tests/fixtures/p7_type_edge"

// the single layout's module of each fixture: the multi-TU link's text before the source layout
// (P5.1b1), which the single layout keeps byte for byte, plus the C comments it carries (P7.0j) and
// `options solid_context` (P7.0m)
let TREE_SINGLE_SHA = "25559c72b89815fdf0a5511944193ad78ba8d3e10c53beaf77a40df4be5a7b6a"
let TYPES_SINGLE_SHA = "f50f3351e6ef0c00bf696211a3e1a88e9ed96de4a42b067b4ceeed686521a587"

var work_root : string

// the tree fixture's paths and its conversion in the source layout, which the runs of
// `test_source_tree` read
var tree_files : array<string>
var tree : ConvertResult

// the C files of the tree fixture, in its manifest's link order
def private tree_paths : array<string> {
    var error : string
    let input <- read_program_input("{TREE}/program.json", "linux", error)
    return <- clone_to_move(input.c_paths)
}

// the program of `paths` converted in `layout` under the work root's `dir`
def private converted(paths : array<string>; dir, layout : string) : ConvertResult => <- convert_program(paths, path_join(work_root, dir), "linux", "", "", "", "", "main", layout)

// the program of `paths` converted in the source-cut layout under the work root's `dir`, with a sidecar
// of text `sidecar` written beside it ("" for none)
def private converted_with(paths : array<string>; dir, sidecar : string) : ConvertResult {
    let at = path_join(work_root, dir)
    mkdir_rec(at)
    let side = empty(sidecar) ? "" : path_join(at, "cut.c2das")
    if (!empty(side)) {
        fwrite(side, sidecar)
    }
    return <- convert_program(paths, path_join(at, "out"), "linux", "", side, "", "", "main", "source-cut")
}

// the text of the file at `rel` under the work root's `dir`
def private text_of(dir, rel : string) : string => fread(path_join(path_join(work_root, dir), rel))

// the text occurs `n` times in `text`
def private occurs(t : T?; text, needle : string; n : int) {
    t |> equal(length(split(text, needle)) - 1, n, "`{needle}` {n} times in:\n{text}")
}

// the native build of `paths` and the converted program at `das_path` under `tier`, both with no
// argument: the same exit code and output
def private agrees(t : T?; paths : array<string>; das_path, tier, name : string) {
    let native = native_run(default_clang(), ["-w", "-funsigned-char"], paths, path_join(work_root, "{name}_native"), 60.0, array<string>())
    t |> equal(native.built, true, native.output)
    var out : string
    let rc = run_tier(das_path, tier, path_join(work_root, "{name}_{tier}"), out, CONVERTED_MODULES)
    // the JIT reports its compilation on `info` lines among the program's output, and the aot tier's
    // host link its linker's warnings (`/usr/bin/ld: ...`, `<object>:(<section>): warning: ...`)
    out = join([for (ln in split(out, "\n")); ln; where !(ln |> starts_with("[I] ") || ln |> starts_with("/usr/bin/ld:") || ln |> contains("): warning: "))], "\n")
    t |> equal(rc, native.rc, out)
    t |> equal(out, native.output)
}

// the tree's modules in the source layout each carry `options solid_context` once in the header,
// its fragments no options
def private solid_headers(t : T?) {
    for (rel in ["sub/shapes_h.das", "c_types.das", "ring_a_cluster.das", "sub/solo.das", "main.das"]) {
        let text = text_of("tree", rel)
        t |> success(text |> starts_with("{GENERATED_BANNER}\noptions gen2\noptions indenting = 4\noptions solid_context\noptions stack = "), "{rel}:\n{text}")
        occurs(t, text, "options solid_context", 1)
    }
    for (rel in ["ring_a.das.inc", "sub/ring_b.das.inc"]) {
        occurs(t, text_of("tree", rel), "options ", 0)
    }
}

// the tree's layout files: the module including the check, the check alone in the file, still
// compiled with the module
def private layout_file_checks(t : T?) {
    t |> run("a module's layout check is a file of its own beside it, `<module>.layout.das.inc`, which the module includes where the check stood; the module and its fragments spell no static_assert, and a wrong layout in the file fails the module's compile") @(t : T?) {
        let text = text_of("tree", "sub/shapes_h.das")
        occurs(t, text, "static_assert", 0)
        occurs(t, text, "\ninclude shapes_h.layout.das.inc\n", 1)
        t |> success(text_of("tree", "sub/shapes_h.layout.das.inc") |> starts_with("{GENERATED_BANNER}\n[init]\ndef private c2das_layout_check \{\n    static_assert(typeinfo sizeof(type<"))
        // a module without a checked record has no layout file
        for (rel in ["c_types.das", "ring_a.das.inc", "sub/ring_b.das.inc", "ring_a_cluster.das", "sub/solo.das", "main.das"]) {
            occurs(t, text_of("tree", rel), "static_assert", 0)
            occurs(t, text_of("tree", rel), ".layout.das.inc", 0)
        }
        let shapes = path_join(path_join(work_root, "tree"), "sub/shapes_h.layout.das.inc")
        let good = fread(shapes)
        let at = find(good, ") == ")
        fwrite(shapes, slice(good, 0, at) + ") == 9999" + slice(good, find(good, " ", at + 5)))
        var compiled = true
        var said = ""
        compile_checked(path_join(path_join(work_root, "tree"), "sub/shapes_h.das")) $(ok, _program, output) {
            compiled = ok
            said = output
        }
        fwrite(shapes, good)
        t |> equal(compiled, false, said)
        t |> success(said |> contains("clang lays it out as size"), said)
    }
}

[test]
def test_source_tree(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_layout", dir_error)
    t |> equal(dir_error, "")
    delete tree_files
    tree_files <- tree_paths()
    delete tree
    tree <- converted(tree_files, "tree", "source")
    if (!tree.ok) {
        t |> failure(tree.error)
        return
    }
    t |> run("in the source layout, the default, four files in two folders are a module per file, a cluster of the two that call each other, a header's types and the types no file defines, mirroring the folders") @(t : T?) {
        t |> equal(join(tree.files, " "), "sub/shapes_h.das sub/shapes_h.layout.das.inc c_types.das ring_a.das.inc sub/ring_b.das.inc ring_a_cluster.das sub/solo.das main.das")
        t |> equal(tree.das_path, path_join(path_join(work_root, "tree"), "main.das"))
        t |> equal(join(tree.partition, "\n"), "c_types\nmain\nring_a_cluster: cluster of 2: ring_a ring_b\nshapes_h\nsolo\nring_a_cluster: ring_a -> ring_b: ring_b\nring_a_cluster: ring_b -> ring_a: a_value, ring_a")
    }
    for (tier in ["interp", "jit", "exe", "aot"]) {
        t |> run("the modules print what the native build of the files prints under {tier}, a global of one module written and read in another") @(t : T?) {
            agrees(t, tree_files, tree.das_path, tier, "tree")
        }
    }
    t |> run("every module carries `options solid_context` once, after the lint options and before `options stack`; a fragment carries no options") @(t : T?) {
        solid_headers(t)
    }
    t |> run("a module requires another by name in its folder and by its relative path elsewhere; a cluster includes its fragments, the one holding a global another's initializer takes the address of first, and carries nothing of their text (the module cache sees a fragment change, F72)") @(t : T?) {
        let main = text_of("tree", "main.das")
        t |> success(main |> contains("require ./sub/shapes_h.das\nrequire ./sub/solo.das\nrequire c_runtime/c_args\nrequire c_runtime/c_function\nrequire c_runtime/cstr\nrequire c_runtime/int_of\nrequire c_runtime/printf\nrequire c_runtime/variadic\nrequire c_types\nrequire crt\nrequire ring_a_cluster\n"), main)
        let solo = text_of("tree", "sub/solo.das")
        t |> success(solo |> contains("require c_runtime/cstr\nrequire c_runtime/variadic\n\nvar solo_count : int = 5\n"), solo)
        let cluster = text_of("tree", "ring_a_cluster.das")
        // ring_b.c comes first in the link order, but its `b_ptr` takes ring_a.c's `a_value`
        t |> success(cluster |> contains("require ./sub/shapes_h.das\nrequire c_runtime/c_function\nrequire c_runtime/cstr\nrequire c_types\nrequire crt\n\nvar private c2das_empty : uint8[1] = fixed_array(uint8(0))\n\ninclude ring_a.das.inc\ninclude sub/ring_b.das.inc\n\n"), cluster)
        t |> success(!(cluster |> contains("digest")), cluster)
        t |> success(text_of("tree", "sub/ring_b.das.inc") |> starts_with("// generated by c2das - regenerate, never edit\nvar b_ptr : int? = unsafe(addr(a_value))\n"))
    }
    layout_file_checks(t)
    t |> run("a global another module's initializer takes the address of is taken inline: the required module's globals are set first") @(t : T?) {
        let main = text_of("tree", "main.das")
        t |> success(main |> contains("var main_count : int? = unsafe(addr(solo_count))\n"), main)
        t |> success(!(main |> contains("c2das_init_globals")), main)
    }
    t |> run("a static is renamed where its module holds another of its name, kept where it is alone in its module") @(t : T?) {
        t |> equal(join(tree.renamed, "\n"), "ring_b.c: helper -> ring_b_helper\nring_a.c: helper -> ring_a_helper")
        occurs(t, text_of("tree", "ring_a.das.inc"), "def private ring_a_helper(v : int) : int", 1)
        occurs(t, text_of("tree", "sub/ring_b.das.inc"), "def private ring_b_helper(v : int) : int", 1)
        occurs(t, text_of("tree", "main.das"), "def private helper(v : int) : int", 1)
        occurs(t, text_of("tree", "sub/solo.das"), "def private helper(v : int) : int", 1)
    }
    t |> run("a header's function is kept once in a cluster and once in each other module that calls it") @(t : T?) {
        t |> equal(join(tree.deduplicated, "\n"), "twice: ring_b.c, ring_a.c")
        occurs(t, text_of("tree", "sub/ring_b.das.inc") + text_of("tree", "ring_a.das.inc"), "def private twice(v : int) : int", 1)
        occurs(t, text_of("tree", "main.das"), "def private twice(v : int) : int", 1)
        occurs(t, text_of("tree", "sub/solo.das"), "def private twice(v : int) : int", 1)
    }
    t |> run("two fragments' compound literal objects take two names, and the empty literal is the cluster's one byte") @(t : T?) {
        let a = text_of("tree", "ring_a.das.inc")
        let b = text_of("tree", "sub/ring_b.das.inc")
        t |> success(a |> contains("var private _cl0 : point = point(x = 3, y = 4)\nvar a_corner : point? = unsafe(addr(_cl0))\n"), a)
        t |> success(b |> contains("var private _cl1 : int[3] = fixed_array(4, 5, 6)\nvar b_list : int? = unsafe(addr(_cl1[0]))\n"), b)
        occurs(t, a + b, "addr(c2das_empty[0])", 2)
        occurs(t, a + b, "var private c2das_empty", 0)
    }
    t |> run("the header's records, enum and union are its module's, the opaque FILE the shared types module's") @(t : T?) {
        let shapes = text_of("tree", "sub/shapes_h.das")
        t |> success(shapes |> contains("require c_runtime/c_union\n\nenum mode \{\n    MODE_ADD = 1\n    MODE_MUL\n\}\n\nstruct point \{\n    x, y : int\n\}\n\n[c_union]\nstruct number \{\n"), shapes)
        t |> success(shapes |> contains("\ninclude shapes_h.layout.das.inc\n"), shapes)
        t |> success(text_of("tree", "c_types.das") |> ends_with("options stack = 8388608\n\nstruct _IO_FILE \{\}\n\n"))
    }
    t |> run("a function value, a variadic call and a [c_union] value cross modules as they are spelled in one") @(t : T?) {
        let main = text_of("tree", "main.das")
        for (needle in ["solo_apply(@@add, p.x, p.y)", "solo_apply(@@ring_mul, p.x, p.y)", "solo_sum`va(3, (1, 2, 3))", "    var u : number\n"]) {
            t |> success(main |> contains(needle), "`{needle}` in:\n{main}")
        }
    }
    rmdir_rec(work_root)
}

[test]
def test_single_layout(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_layout_single", dir_error)
    t |> equal(dir_error, "")
    t |> run("the single layout is one module, the multi-TU link's text byte for byte, which prints what the native build prints") @(t : T?) {
        let paths <- tree_paths()
        let res <- converted(paths, "single", "single")
        if (!res.ok) {
            t |> failure(res.error)
            return
        }
        t |> equal(length(res.files), 0)
        t |> equal(res.das_path, path_join(path_join(work_root, "single"), "main.das"))
        t |> equal(sha256_hex(res.das_text), TREE_SINGLE_SHA, res.das_text)
        occurs(t, res.das_text, "\noptions solid_context\n", 1)
        agrees(t, paths, res.das_path, "interp", "single")
        let types <- converted(["{TYPES}/main.c", "{TYPES}/weigh.c"], "types_single", "single")
        t |> equal(sha256_hex(types.das_text), TYPES_SINGLE_SHA, types.das_text)
    }
    t |> run("one file is one module in every layout") @(t : T?) {
        let single <- converted(["converter/tests/fixtures/ret42.c"], "one_single", "single")
        t |> equal(single.ok, true, single.error)
        for (layout in ["source", "source-cut"]) {
            let res <- converted(["converter/tests/fixtures/ret42.c"], "one_{layout}", layout)
            t |> equal(res.ok, true, "{layout}: {res.error}")
            t |> equal(length(res.files), 0, layout)
            t |> equal(res.das_text, single.das_text, layout)
        }
    }
    rmdir_rec(work_root)
}

let HEADERS = "converter/tests/fixtures/p9_fn_headers"

// the C files of the header macros fixture, in link order
def private header_paths : array<string> => <- ["{HEADERS}/main.c", "{HEADERS}/area.c"]

// P9.22: a header macro's one public def in the header's module, or private defs per using module
[test]
def test_header_macros(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_layout_header_macros", dir_error)
    t |> equal(dir_error, "")
    t |> run("a header macro naming only its header's record and constants is one public def there, after the constants it names; one calling a unit's function is private to each using module") @(t : T?) {
        let paths <- header_paths()
        let res <- converted(paths, "headers", "source")
        if (!res.ok) {
            t |> failure(res.error)
            return
        }
        let header = text_of("headers", "shape_h.das")
        t |> success(header |> contains("let private FACTOR = 3\n\n// shape.h:16: #define SETX(p, v) ((p)->x = (v))\n[c_macro]\ndef SETX(var p; v) \{\n"), header)
        t |> success(header |> contains("[c_macro]\ndef PX(p) => p.x\n"), header)
        t |> success(header |> contains("[c_macro]\ndef SCALE(v) => v * FACTOR\n"), header)
        t |> success(header |> contains("[c_macro]\ndef SUM2(p) => PX(p) + p.y\n"), header)
        t |> success(!(header |> contains("NOTED")) && !(header |> contains("BUMP")), header)
        for (rel in ["main.das", "area.das"]) {
            let unit = text_of("headers", rel)
            occurs(t, unit, "def private NOTED(v) => note(v) + 1\n", 1)
            t |> success(!(unit |> contains("def private PX")) && !(unit |> contains("def private SCALE")) && !(unit |> contains("def private SETX")), unit)
            // `[c_macro]` spells SCALE's body at the call: the module calling it holds FACTOR too
            occurs(t, unit, "let private FACTOR = 3\n", 1)
        }
        // BUMP passes its `p` to the header def's `var p` (`hosted_var`): `var` too
        let area_text = text_of("headers", "area.das")
        t |> success(area_text |> contains("[c_macro]\ndef private BUMP(var p) \{\n    SETX(p, count + 4)\n\}\n"), area_text)
        let main_text = text_of("headers", "main.das")
        t |> success(main_text |> contains("SUM2(addr(q)), SCALE(q.y), NOTED(q.x))"), main_text)
        agrees(t, paths, res.das_path, "interp", "headers")
        agrees(t, paths, res.das_path, "jit", "headers")
    }
    t |> run("in the single layout every def is private to its one module") @(t : T?) {
        let paths <- header_paths()
        let res <- converted(paths, "headers_single", "single")
        t |> equal(res.ok, true, res.error)
        for (name in ["PX", "SCALE", "SUM2", "SETX", "BUMP", "NOTED"]) {
            t |> success(res.das_text |> contains("def private {name}("), res.das_text)
        }
        agrees(t, paths, res.das_path, "interp", "headers_single")
    }
    rmdir_rec(work_root)
}

[test]
def test_type_cluster(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_layout_types", dir_error)
    t |> equal(dir_error, "")
    t |> run("two headers whose records point at each other are one module of two fragments, the one whose record the other holds by value included first") @(t : T?) {
        let paths <- ["{TYPES}/main.c", "{TYPES}/weigh.c"]
        let res <- converted(paths, "types", "source-cut")
        if (!res.ok) {
            t |> failure(res.error)
            return
        }
        t |> equal(join(res.partition, "\n"), "a_h_cluster: cluster of 2: a_h b_h\nmain\nweigh\na_h_cluster: a_h -> b_h: union B\na_h_cluster: b_h -> a_h: struct A")
        let cluster = text_of("types", "a_h_cluster.das")
        // the cluster's layout check, a file of its own, is included after its fragments
        t |> success(cluster |> contains("include a_h.das.inc\ninclude b_h.das.inc\n\ninclude a_h_cluster.layout.das.inc\n"), cluster)
        t |> success(text_of("types", "a_h_cluster.layout.das.inc") |> contains("static_assert(typeinfo sizeof(type<B>)"))
        t |> success(!(cluster |> contains("static_assert")) && !(text_of("types", "a_h.das.inc") |> contains("static_assert")), cluster)
        t |> success(text_of("types", "b_h.das.inc") |> contains("[c_union]\nstruct B \{\n    a : A\n"))
        agrees(t, paths, res.das_path, "interp", "types")
    }
    rmdir_rec(work_root)
}

[test]
def test_layout_refusals(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_layout_refusals", dir_error)
    t |> equal(dir_error, "")
    t |> run("two modules of one name are refused, naming both files") @(t : T?) {
        let dir = path_join(work_root, "clash")
        mkdir_rec(dir)
        fwrite(path_join(dir, "shape.h"), "struct shape \{ int w; \};\n")
        fwrite(path_join(dir, "shape_h.c"), "#include \"shape.h\"\nint area(struct shape *s) \{ return s->w; \}\n")
        fwrite(path_join(dir, "main.c"), "#include \"shape.h\"\nint area(struct shape *s);\nint main(void) \{ struct shape s = \{ 3 \}; return area(&s); \}\n")
        let res <- converted([path_join(dir, "main.c"), path_join(dir, "shape_h.c")], "clash/out", "source-cut")
        t |> success(res.error |> contains("link: the modules of ") && res.error |> contains("would both be `shape_h.das`; rename a file"), res.error)
        t |> success(res.error |> contains("shape.h") && res.error |> contains("shape_h.c"), res.error)
    }
    t |> run("a layout other than source, source-cut or single is refused before any conversion, the old name scc too") @(t : T?) {
        let res <- converted(["{TYPES}/main.c", "{TYPES}/weigh.c"], "flat", "flat")
        t |> equal(res.error, "--layout is source, source-cut or single, not `flat`")
        let one <- converted(["converter/tests/fixtures/ret42.c"], "flat_one", "flat")
        t |> equal(one.error, "--layout is source, source-cut or single, not `flat`")
        let old <- converted(cut_paths(), "old_scc", "scc")
        t |> equal(old.error, "--layout is source, source-cut or single, not `scc`")
    }
    rmdir_rec(work_root)
}

// the cut fixture's files, in link order
def private cut_paths : array<string> => <- ["{CUT}/main.c", "{CUT}/a.c", "{CUT}/b.c"]

// the cut lines of a conversion's partition report
def private cut_lines(res : ConvertResult) : string => join([for (ln in res.partition); ln; where ln |> starts_with("cut ") || ln |> starts_with("kept together")], "\n")

[test]
def test_cut_tree(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_layout_cut_tree", dir_error)
    t |> equal(dir_error, "")
    t |> run("the source-cut layout cuts the cycle of two files: the lighter edge late-binds through the link module, each file its own module, which print what the native build prints") @(t : T?) {
        let paths <- tree_paths()
        let res <- converted(paths, "tree", "source-cut")
        if (!res.ok) {
            t |> failure(res.error)
            return
        }
        // ring_b.c's edge carries the object `a_value`, which no cut late-binds
        t |> equal(cut_lines(res), "cut ring_b: ring_a -> ring_b, 1 call sites of the edge's 1")
        t |> equal(join(res.files, " "), "sub/shapes_h.das sub/shapes_h.layout.das.inc c_types.das ring_a.das sub/ring_b.das sub/solo.das main.das main_link.das")
        let link = text_of("tree", "main_link.das")
        t |> success(link |> contains("var ring_b_slot : function<(a0 : int) : int>\n\ndef ring_b(a0 : int) : int \{\n    if (ring_b_slot == null) \{\n        panic(\"ring_b is late-bound and no module has bound it\")\n    \}\n    return invoke(ring_b_slot, a0)\n\}\n"), link)
        let ring_a = text_of("tree", "ring_a.das")
        t |> success(ring_a |> contains("require main_link\n") && !(ring_a |> contains("require ./sub/ring_b.das")), ring_a)
        // the defining module binds the slot and names its own function, which the wrapper shadows
        let ring_b = text_of("tree", "sub/ring_b.das")
        t |> success(ring_b |> contains("require ../main_link.das\nrequire ../ring_a.das\n"), ring_b)
        t |> success(ring_b |> contains("[init]\ndef private c2das_late_bind \{\n    ring_b_slot = @@__::ring_b\n\}\n"), ring_b)
        // the entry module requires the defining module, so it loads and binds before main runs
        t |> success(text_of("tree", "main.das") |> contains("require ./sub/ring_b.das\n"))
        // the link module is a module like the others: its slots are globals the defining module's
        // [init] writes and its wrappers read
        t |> success(link |> starts_with("{GENERATED_BANNER}\noptions gen2\noptions indenting = 4\noptions solid_context\noptions stack = "), link)
        for (tier in ["interp", "jit", "exe", "aot"]) {
            agrees(t, paths, res.das_path, tier, "cut_tree")
        }
        t |> equal(fread(path_join(path_join(work_root, "tree"), "program.layout.txt")), join(res.partition, "\n") + "\n")
    }
    rmdir_rec(work_root)
}

[test]
def test_solid_context_opt_out(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_layout_no_solid", dir_error)
    t |> equal(dir_error, "")
    t |> run("with the opt-out, the option's or the sidecar's `solid_context: false`, no module of the cut program carries `options solid_context`, and it prints what the native build prints") @(t : T?) {
        let paths <- tree_paths()
        let flagged <- convert_program(paths, path_join(work_root, "flag"), "linux", "", "", "", "", "main", "source-cut", false, "", "", true)
        t |> equal(flagged.error, "")
        let sided <- converted_with(paths, "side", "\{\"solid_context\": false\}\n")
        t |> equal(sided.error, "")
        for (dir in ["flag", "side/out"]) {
            for (rel in ["sub/shapes_h.das", "c_types.das", "ring_a.das", "sub/ring_b.das", "sub/solo.das", "main.das", "main_link.das"]) {
                let text = text_of(dir, rel)
                t |> success(text |> starts_with("{GENERATED_BANNER}\noptions gen2\noptions indenting = 4\noptions stack = "), "{dir}/{rel}:\n{text}")
                occurs(t, text, "solid_context", 0)
            }
        }
        agrees(t, paths, flagged.das_path, "jit", "no_solid")
    }
    rmdir_rec(work_root)
}

[test]
def test_jit_whole_program(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_layout_jit_pin", dir_error)
    t |> equal(dir_error, "")
    t |> run("under the sidecar's `jit_whole_program` the module holding `main`, and no other, pins the JIT's one-unit build and requires its piece, and the program prints what the native build prints") @(t : T?) {
        let paths <- tree_paths()
        let res <- converted_with(paths, "pin", "\{\"jit_whole_program\": true\}\n")
        t |> equal(res.error, "")
        for (rel in ["sub/shapes_h.das", "c_types.das", "ring_a.das", "sub/ring_b.das", "sub/solo.das", "main.das", "main_link.das"]) {
            let text = text_of("pin/out", rel)
            let entry = rel == "main.das"
            occurs(t, text, "\noptions jit_split_modules = 0\n", entry ? 1 : 0)
            occurs(t, text, "\nrequire c_runtime/c_jit_build\n", entry ? 1 : 0)
        }
        for (tier in ["interp", "jit"]) {
            agrees(t, paths, res.das_path, tier, "jit_pin")
        }
        let plain <- converted_with(paths, "plain", "")
        t |> equal(plain.error, "")
        occurs(t, text_of("plain/out", "main.das"), "jit_split_modules", 0)
    }
    rmdir_rec(work_root)
}

[test]
def test_strict_aliasing_entry(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_layout_strict_aliasing", dir_error)
    t |> equal(dir_error, "")
    t |> run("by default the module holding `main`, and no other, turns the JIT's typed aliasing off, the root being where daslang reads it; the sidecar's `strict_aliasing: true` leaves every module without it, and the program prints what the native build prints") @(t : T?) {
        let paths <- tree_paths()
        let plain <- converted_with(paths, "plain", "")
        t |> equal(plain.error, "")
        let kept <- converted_with(paths, "kept", "\{\"strict_aliasing\": true\}\n")
        t |> equal(kept.error, "")
        for (rel in ["sub/shapes_h.das", "c_types.das", "ring_a.das", "sub/ring_b.das", "sub/solo.das", "main.das", "main_link.das"]) {
            occurs(t, text_of("plain/out", rel), "\noptions strict_aliasing = false\n", rel == "main.das" ? 1 : 0)
            occurs(t, text_of("kept/out", rel), "strict_aliasing", 0)
        }
        agrees(t, paths, kept.das_path, "jit", "alias_kept")
    }
    rmdir_rec(work_root)
}

[test]
def test_cut_choices(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_layout_cut", dir_error)
    t |> equal(dir_error, "")
    t |> run("by the static count the edge of two call sites is cut, the edge of three kept; a variadic function late-binds with its list; the header owns the record a unit defines") @(t : T?) {
        let paths <- cut_paths()
        let res <- converted_with(paths, "count", "")
        if (!res.ok) {
            t |> failure(res.error)
            return
        }
        t |> equal(cut_lines(res), "cut b_note: a -> b, 1 call sites of the edge's 2\ncut b_step: a -> b, 1 call sites of the edge's 2")
        let link = text_of("count/out", "main_link.das")
        t |> success(link |> contains("var b_note_slot : function<(a0 : int; a1 : CVaList) : int>\n\n[variadic]\ndef b_note(a0 : int; va : va_args) : int \{"), link)
        let b = text_of("count/out", "b.das")
        t |> success(b |> contains("def private b_note_slot_bind(a0 : int; a1 : CVaList) : int \{\n    return __::b_note`va(a0, a1)\n\}\n"), b)
        t |> success(text_of("count/out", "cut_h.das") |> contains("struct hidden \{\n    secret : int\n\}\n"))
        t |> success(!(b |> contains("struct hidden \{")), b)
        agrees(t, paths, res.das_path, "interp", "count")
    }
    t |> run("a profile weighs the edges by calls: the edge it makes hot is kept and the other cut") @(t : T?) {
        let paths <- cut_paths()
        fwrite(path_join(work_root, "cut.profile.json"), "\{\"b_step\": \{\"a\": 1000\}, \"a_back\": \{\"b\": 10\}\}\n")
        let res <- converted_with(paths, "profile", "\{\"layout\": \{\"profile\": \"../cut.profile.json\"\}\}\n")
        t |> equal(res.error, "")
        t |> equal(cut_lines(res), "cut a_back: b -> a, 10 calls profiled of the edge's 10")
        agrees(t, paths, res.das_path, "interp", "profile")
    }
    t |> run("layout.keep_together keeps two files in one module, by their stems or by a symbol of the cycle, layout.cut cuts a symbol, layout.threshold keeps every heavier edge") @(t : T?) {
        let paths <- cut_paths()
        for (sidecar in ["\{\"layout\": \{\"keep_together\": [[\"a\", \"b\"]]\}\}\n", "\{\"layout\": \{\"keep_together\": [\"b_step\", \"a_back\"]\}\}\n", "\{\"layout\": \{\"threshold\": 1\}\}\n"]) {
            let res <- converted_with(paths, "kept", sidecar)
            t |> equal(cut_lines(res), "kept together: a b", sidecar)
            t |> success(fexist(path_join(work_root, "kept/out/a_cluster.das")), sidecar)
            agrees(t, paths, res.das_path, "interp", "kept")
        }
        let forced <- converted_with(paths, "forced", "\{\"layout\": \{\"cut\": [\"a_back\"]\}\}\n")
        t |> equal(cut_lines(forced), "cut a_back: b -> a, 3 call sites of the edge's 0, layout.cut")
        agrees(t, paths, forced.das_path, "interp", "forced")
        let light <- converted_with(paths, "threshold", "\{\"layout\": \{\"threshold\": 2\}\}\n")
        t |> equal(cut_lines(light), "cut b_note: a -> b, 1 call sites of the edge's 2\ncut b_step: a -> b, 1 call sites of the edge's 2")
    }
    t |> run("a file the program reaches only through cut edges is required by the entry module, so it loads and binds its slots before main runs") @(t : T?) {
        let dir = path_join(work_root, "unreached")
        mkdir_rec(dir)
        for (name in ["cut.h", "a.c", "b.c"]) {
            fwrite(path_join(dir, name), fread("{CUT}/{name}"))
        }
        fwrite(path_join(dir, "main.c"), "#include <stdio.h>\n#include \"cut.h\"\n\nint main(int argc, char **argv) \{\n    printf(\"%d %d\\n\", a_run(3), argv[argc] == 0);\n    return 0;\n\}\n")
        var inscope files <- [for (name in ["main.c", "a.c", "b.c"]); path_join(dir, name)]
        let res <- convert_program(files, path_join(dir, "out"), "linux", "", "", "", "", "main", "source-cut")
        t |> equal(res.error, "")
        t |> success(fread(path_join(dir, "out/main.das")) |> contains("require b\n"), res.das_text)
        agrees(t, files, res.das_path, "interp", "unreached")
    }
    t |> run("layout.cut naming a symbol on no cycle is refused; the source layout keeps the cycle a cluster; single is one module; each prints what the native build prints") @(t : T?) {
        let paths <- cut_paths()
        let refused <- converted_with(paths, "object", "\{\"layout\": \{\"cut\": [\"b_count\"]\}\}\n")
        t |> equal(refused.error, "link: layout.cut names `b_count`, which no edge of a cycle carries")
        let clustered <- convert_program(paths, path_join(work_root, "source"), "linux", "", "", "", "", "main", "source")
        t |> success(fexist(path_join(work_root, "source/a_cluster.das")) && !fexist(path_join(work_root, "source/main_link.das")), clustered.error)
        agrees(t, paths, clustered.das_path, "interp", "source")
        let single <- convert_program(paths, path_join(work_root, "single"), "linux", "", "", "", "", "main", "single")
        t |> equal(length(single.files), 0)
        agrees(t, paths, single.das_path, "interp", "single")
    }
    rmdir_rec(work_root)
}

// the C files `files` (name, text) written under the work root's `dir`, their paths in that order
def private written(dir : string; files : array<tuple<name : string; text : string>>) : array<string> {
    let at = path_join(work_root, dir)
    mkdir_rec(at)
    var paths : array<string>
    for (f in files) {
        fwrite(path_join(at, f.name), f.text)
        if (f.name |> ends_with(".c")) {
            paths |> push(path_join(at, f.name))
        }
    }
    return <- paths
}

// the program of `paths` converted in `layout` into the work root's `dir`/out, with the sidecar
// of text `sidecar` ("" for none)
def private converted_in(paths : array<string>; dir, sidecar, layout : string) : ConvertResult {
    let side = empty(sidecar) ? "" : path_join(path_join(work_root, dir), "main.c2das")
    if (!empty(side)) {
        mkdir_rec(path_join(work_root, dir))
        fwrite(side, sidecar)
    }
    return <- convert_program(paths, path_join(path_join(work_root, dir), "out"), "linux", "", side, "", "", "main", layout)
}

let TYPE_EDGE_A = "static struct S *keep;\nint a_back(void) \{ return keep == 0 ? 7 : 8; \}\n"
let TYPE_EDGE_B = "struct S \{ int x; \};\nint a_back(void);\nint b_g(void) \{ return a_back() + a_back(); \}\n"
let MIXED_EDGE_A = "static struct S *keep;\nint b_two(void);\nint a_back(void) \{ return keep == 0 ? b_two() : 8; \}\n"
let MIXED_EDGE_B = "struct S \{ int x; \};\nint a_back(void);\nint b_two(void) \{ return 2; \}\nint b_g(void) \{ return a_back() + a_back() + a_back(); \}\n"
let CALL_MAIN = "#include <stdio.h>\nint b_g(void);\nint main(void) \{ printf(\"%d\\n\", b_g()); return 0; \}\n"
let OBJ_A = "extern int b_obj;\nint b_g(int);\nint a_f(int n) \{ return n <= 0 ? b_obj : b_g(n - 1) + 1; \}\n"
let OBJ_B = "int b_obj = 5;\nint a_f(int);\nint b_g(int n) \{ return a_f(n) + a_f(n) * 0; \}\n"
let ADDR_A = "typedef int (*fn)(int);\nfn b_get(void);\nint b_h(int);\nint b_g(int);\nint a_f(int n) \{ fn p = b_h; return n <= 0 ? (p == b_get()) : b_g(n - 1) + 1; \}\n"
let ADDR_B = "typedef int (*fn)(int);\nint a_f(int);\nint b_h(int x) \{ return x; \}\nfn b_get(void) \{ return b_h; \}\nint b_g(int n) \{ return a_f(n) + a_f(n) * 0; \}\n"
let AF_MAIN = "#include <stdio.h>\nint a_f(int);\nint main(void) \{ printf(\"%d\\n\", a_f(3)); return 0; \}\n"
let FATAL_MAIN = "#include <stdio.h>\n#include <stdlib.h>\nint parse(const char *s);\nvoid fatal(const char *msg) \{ printf(\"fatal: %s\\n\", msg); exit(1); \}\nint main(void) \{ printf(\"%d\\n\", parse(\"12\")); return 0; \}\n"
let FATAL_UTIL = "void fatal(const char *msg);\nint parse(const char *s) \{\n    if (!s) fatal(\"null\");\n    if (!*s) fatal(\"empty\");\n    return (s[0] - '0') * 10 + (s[1] - '0');\n\}\n"

let KEYWORD_MAIN = "#include <stdio.h>\n#include \"class.h\"\nint a_f(int);\nint c_f(struct Box *b);\nint main(void) \{ struct Box box = \{ 5 \}; printf(\"%d %d\\n\", a_f(3), c_f(&box)); return 0; \}\n"

[test]
def test_taken_names(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_layout_taken", dir_error)
    t |> equal(dir_error, "")
    t |> run("a file whose module would take the name of a daslang module is refused, naming the file") @(t : T?) {
        let paths <- written("taken", [(name = "main.c", text = "#include <stdio.h>\nint twice(int);\nint main(void) \{ printf(\"%d\\n\", twice(4)); return 0; \}\n"), (name = "math.c", text = "int twice(int x) \{ return 2 * x; \}\n")])
        let res <- converted_in(paths, "taken", "", "source-cut")
        t |> equal(res.error, "link: the module of math.c would be `math.das`, which a module daslang or c2das-re loads by that name takes; rename the file")
    }
    t |> run("a C file named like a das keyword is the module `_c_<stem>` in every layout, its fragment and its header keep the stem") @(t : T?) {
        let paths <- written("keyword", [(name = "main.c", text = KEYWORD_MAIN), (name = "table.c", text = OBJ_A), (name = "for.c", text = OBJ_B), (name = "class.c", text = "#include \"class.h\"\nint c_f(struct Box *b) \{ return b->v * 3; \}\n"), (name = "class.h", text = "struct Box \{ int v; \};\n")])
        let partitions <- {"source" => "_c_class\nclass_h\nfor_cluster: cluster of 2: table for\nmain\nfor_cluster: table -> for: b_obj, b_g\nfor_cluster: for -> table: a_f", "source-cut" => "_c_class\n_c_for\n_c_table\nclass_h\nmain\nmain_link\ncut a_f: for -> table, 2 call sites of the edge's 2", "single" => ""}
        for (layout, want in keys(partitions), values(partitions)) {
            let res <- converted_in(paths, "keyword_{layout}", "", layout)
            t |> equal(res.error, "", layout)
            t |> equal(join(res.partition, "\n"), want, layout)
            agrees(t, paths, res.das_path, "interp", "keyword_{layout}")
        }
    }
    t |> run("a module the source-cut layout writes that does not compile fails the conversion: a native module's name the refusal does not list (`ast_core`) reaches the compile check") @(t : T?) {
        let paths <- written("native_name", [(name = "main.c", text = "#include <stdio.h>\nint twice(int);\nint main(void) \{ printf(\"%d\\n\", twice(4)); return 0; \}\n"), (name = "ast_core.c", text = "int twice(int x) \{ return 2 * x; \}\n")])
        let res <- converted_in(paths, "native_name", "", "source-cut")
        t |> equal(res.ok, false)
        t |> success(res.error |> starts_with("compile check: ") && res.error |> contains("twice"), res.error)
    }
    rmdir_rec(work_root)
}

[test]
def test_owned_folder(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_layout_owned", dir_error)
    t |> equal(dir_error, "")
    t |> run("a conversion removes the modules the earlier one listed, keeps every file no list names, and lists the ones it writes") @(t : T?) {
        let paths <- cut_paths()
        let out = path_join(work_root, "stale/out")
        mkdir_rec(out)
        fwrite(path_join(out, "keep.das"), "// hand-written\n")
        fwrite(path_join(out, "notes.txt"), "kept\n")
        let clustered <- convert_program(paths, out, "linux", "", "", "", "", "main", "source")
        t |> equal(clustered.error, "")
        t |> success(has_value(clustered.files, "a_cluster.das"), join(clustered.files, " "))
        let res <- convert_program(paths, out, "linux", "", "", "", "", "main", "source-cut")
        t |> equal(res.error, "")
        for (name in clustered.files) {
            t |> equal(fexist(path_join(out, name)), has_value(res.files, name), name)
        }
        for (name in ["keep.das", "notes.txt"]) {
            t |> success(fexist(path_join(out, name)), name)
        }
        t |> equal(fread(path_join(out, "program.modules.txt")), join(res.files, "\n") + "\n")
    }
    t |> run("a listed path leaving the folder is not followed") @(t : T?) {
        let paths <- cut_paths()
        let out = path_join(work_root, "escape/out")
        mkdir_rec(out)
        fwrite(path_join(work_root, "escape/outside.das"), "// not the conversion's\n")
        fwrite(path_join(out, "program.modules.txt"), "../outside.das\n{work_root}/escape/outside.das\n")
        let res <- convert_program(paths, out, "linux", "", "", "", "", "main", "source-cut")
        t |> equal(res.error, "")
        t |> success(fexist(path_join(work_root, "escape/outside.das")))
    }
    rmdir_rec(work_root)
}

[test]
def test_cluster_digest(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_layout_digest", dir_error)
    t |> equal(dir_error, "")
    t |> run("a cluster whose fragment alone changes runs the new fragment through daslang's module cache, the cluster's file unchanged") @(t : T?) {
        let main_c = "#include <stdio.h>\nint fa(int);\nint main(void) \{ printf(\"%d\\n\", fa(3)); return 0; \}\n"
        let a_c = "int fb(int);\nint fa(int n) \{ return n <= 0 ? 0 : fb(n - 1) + 1; \}\n"
        for (step, bias in count(), ["10", "20"]) {
            var inscope paths <- written("digest", [(name = "main.c", text = main_c), (name = "a.c", text = a_c), (name = "b.c", text = "int fa(int);\nint fb(int n) \{ return fa(n) + {bias}; \}\n")])
            let res <- converted_in(paths, "digest", "", "source")
            t |> equal(res.error, "")
            t |> success(has_value(res.files, "a_cluster.das"), join(res.files, " "))
            agrees(t, paths, res.das_path, "interp", "digest{step}")
        }
    }
    rmdir_rec(work_root)
}

[test]
def test_cut_limits(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_layout_limits", dir_error)
    t |> equal(dir_error, "")
    t |> run("an edge carrying a type the other file defines is never cut, alone or beside calls: the calls of the edge back are cut") @(t : T?) {
        for (dir, a, b in ["type", "mixed"], [TYPE_EDGE_A, MIXED_EDGE_A], [TYPE_EDGE_B, MIXED_EDGE_B]) {
            var inscope paths <- written(dir, [(name = "main.c", text = CALL_MAIN), (name = "a.c", text = a), (name = "b.c", text = b)])
            let res <- converted_in(paths, dir, "", "source-cut")
            t |> equal(res.error, "")
            t |> success(cut_lines(res) |> starts_with("cut a_back: b -> a"), cut_lines(res))
            agrees(t, paths, res.das_path, "interp", dir)
        }
    }
    t |> run("an edge carrying a type a field of the calling file's record spells is never cut: the call back is cut; the source layout keeps the cycle a cluster") @(t : T?) {
        let paths <- [for (f in ["main.c", "x.c", "y.c"]); "{TYPE_FIELD}/{f}"]
        let res <- converted_in(paths, "field", "", "source-cut")
        t |> equal(res.error, "")
        t |> equal(cut_lines(res), "cut x_g: y -> x, 1 call sites of the edge's 1")
        agrees(t, paths, res.das_path, "interp", "field")
        let forced <- converted_in(paths, "field_forced", "\{\"layout\": \{\"cut\": [\"y_f\"]\}\}\n", "source-cut")
        t |> success(forced.error |> contains("layout.cut forces the edge x -> y, which carries a type y.c defines"), forced.error)
        let source <- converted_in(paths, "field_source", "", "source")
        t |> equal(source.error, "")
        t |> equal(join(source.partition, "\n"), "main\nx_cluster: cluster of 2: x y\nx_cluster: x -> y: y_f, struct S\nx_cluster: y -> x: x_g")
        agrees(t, paths, source.das_path, "interp", "field_source")
    }
    t |> run("an edge out of the entry module is not cut: the edge back to it is, and the program runs") @(t : T?) {
        let paths <- written("entry", [(name = "main.c", text = FATAL_MAIN), (name = "util.c", text = FATAL_UTIL)])
        let res <- converted_in(paths, "entry", "", "source-cut")
        t |> equal(res.error, "")
        t |> equal(cut_lines(res), "cut fatal: util -> main, 2 call sites of the edge's 2")
        agrees(t, paths, res.das_path, "interp", "entry")
    }
    t |> run("layout.cut forcing an edge that also carries an object or a function whose address is taken is refused, naming it") @(t : T?) {
        let obj <- written("obj", [(name = "main.c", text = AF_MAIN), (name = "a.c", text = OBJ_A), (name = "b.c", text = OBJ_B)])
        let refused <- converted_in(obj, "obj", "\{\"layout\": \{\"cut\": [\"b_g\"]\}\}\n", "source-cut")
        t |> equal(refused.error, "link: layout.cut forces the edge a -> b, which carries `b_obj`, which no cut can late-bind: an object")
        let taken_paths <- written("addr", [(name = "main.c", text = AF_MAIN), (name = "a.c", text = ADDR_A), (name = "b.c", text = ADDR_B)])
        let taken <- converted_in(taken_paths, "addr", "\{\"layout\": \{\"cut\": [\"b_g\"]\}\}\n", "source-cut")
        t |> equal(taken.error, "link: layout.cut forces the edge a -> b, which carries `b_h`, which no cut can late-bind: its address is taken")
    }
    t |> run("each layout option naming what the program does not hold, or a profile count that is no count, is refused") @(t : T?) {
        let paths <- cut_paths()
        for (sidecar, error in [
                "\{\"layout\": \{\"keep_together\": [[\"a\", \"nofile\"]]\}\}\n",
                "\{\"layout\": \{\"keep_together\": [\"b_step\", \"nosym\"]\}\}\n",
                "\{\"layout\": \{\"keep_together\": [\"b_step\", \"a_back\"], \"cut\": [\"a_back\"]\}\}\n",
                "\{\"layout\": \{\"cut\": [\"nosym\"]\}\}\n",
                "\{\"layout\": \{\"cut\": [\"a_run\"]\}\}\n",
                "\{\"layout\": \{\"keep_together\": [[\"a\", \"b\"]], \"cut\": [\"a_back\"]\}\}\n"
            ], [
                "link: layout.keep_together names `nofile`, which is no file of the program",
                "link: layout.keep_together names `nosym`, which no file calls from another",
                "link: layout.keep_together and layout.cut both name `a_back`",
                "link: layout.cut names `nosym`, which no edge of a cycle carries",
                "link: layout.cut names `a_run`, which no edge of a cycle carries",
                "link: layout.cut forces the edge b -> a, which layout.keep_together keeps"
            ]) {
            let res <- converted_with(paths, "options", sidecar)
            t |> equal(res.error, error, sidecar)
        }
        for (count in ["-5", "1.5", "\"7\""]) {
            fwrite(path_join(work_root, "bad.profile.json"), "\{\"b_step\": \{\"a\": {count}\}\}\n")
            let res <- converted_with(paths, "counts", "\{\"layout\": \{\"profile\": \"../bad.profile.json\"\}\}\n")
            t |> success(res.error |> contains("layout.profile: `b_step`'s count from `a` in ") && res.error |> contains("is no count of 0 or more"), res.error)
        }
    }
    rmdir_rec(work_root)
}

[test]
def test_forced_and_profile(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_layout_forced", dir_error)
    t |> equal(dir_error, "")
    t |> run("layout.cut naming a symbol of each edge of the cycle cuts both, the one the order keeps among them") @(t : T?) {
        let paths <- cut_paths()
        let res <- converted_with(paths, "both", "\{\"layout\": \{\"cut\": [\"b_step\", \"a_back\"]\}\}\n")
        t |> equal(res.error, "")
        let lines = cut_lines(res)
        for (needle in ["cut a_back: b -> a", "cut b_step: a -> b"]) {
            t |> success(lines |> contains(needle), lines)
        }
        agrees(t, paths, res.das_path, "interp", "both")
    }
    t |> run("a profile that is missing, not an object of symbols, or holding a symbol without an object of calling files is refused") @(t : T?) {
        let paths <- cut_paths()
        fwrite(path_join(work_root, "list.profile.json"), "[1, 2]\n")
        fwrite(path_join(work_root, "flat.profile.json"), "\{\"b_step\": 3\}\n")
        for (name, needle in ["none", "list", "flat"], ["layout.profile: ", "is no object of symbols", "holds no object of calling files"]) {
            let res <- converted_with(paths, "profile_{name}", "\{\"layout\": \{\"profile\": \"../{name}.profile.json\"\}\}\n")
            t |> success(res.error |> contains("layout.profile: ") && res.error |> contains(needle), res.error)
        }
    }
    rmdir_rec(work_root)
}

[test]
def test_plan_refusals(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_layout_plan_refusals", dir_error)
    t |> equal(dir_error, "")
    t |> run("a file whose module takes the link module's name is refused when the program has a cut") @(t : T?) {
        let paths <- written("link_name", [(name = "main.c", text = FATAL_MAIN), (name = "util.c", text = FATAL_UTIL), (name = "main_link.c", text = "int spare(void) \{ return 1; \}\n")])
        let res <- converted_in(paths, "link_name", "", "source-cut")
        t |> equal(res.error, "link: the link module would be `main_link.das`, the module of main_link's file too; rename a file")
    }
    rmdir_rec(work_root)
}

[test]
def test_entry_highest(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_layout_entry", dir_error)
    t |> equal(dir_error, "")
    t |> run("the entry module is highest in every cycle's order: the edges into it are cut, a file only it must stay below shares its module, a file nothing requires after the cut is required by it, and a file only calling into the entry stays unrequired") @(t : T?) {
        var inscope programs : array<tuple<dir : string; files : array<tuple<name : string; text : string>>>>
        programs |> emplace((dir = "two", files = [
            (name = "a.c", text = "#include <stdio.h>\nint fb(int);\nint fa(int n) \{ return n * 2; \}\nint main(void) \{ printf(\"%d\\n\", fb(4)); return 0; \}\n"),
            (name = "b.c", text = "int fa(int);\nint fb(int n) \{ return fa(n) + fa(n + 1); \}\n")]))
        programs |> emplace((dir = "tri", files = [
            (name = "a.c", text = "#include <stdio.h>\nint fb(int);\nint fa(int n) \{ return n <= 0 ? 0 : n + fb(n - 1) + fb(n - 2) * 0 + fb(n - 3) * 0 + fb(n - 4) * 0 + fb(n - 5) * 0; \}\nint main(void) \{ printf(\"%d\\n\", fa(9)); return 0; \}\n"),
            (name = "b.c", text = "int fa(int); int fc(int);\nint fb(int n) \{ return n <= 0 ? 1 : fa(n - 1) + fc(n - 1); \}\n"),
            (name = "c.c", text = "int fa(int);\nint fc(int n) \{ return n <= 0 ? 2 : 2 * fa(n - 1); \}\n")]))
        programs |> emplace((dir = "globals", files = [
            (name = "a.c", text = "#include <stdio.h>\nextern int bv; int av = 3; int fb(int);\nint main(void) \{ printf(\"%d %d\\n\", fb(6) + fb(1) + fb(2), bv); return 0; \}\n"),
            (name = "b.c", text = "extern int av; int bv = 7; int fc(int);\nint fb(int n) \{ return n <= 0 ? av : fc(n - 1) + bv; \}\n"),
            (name = "c.c", text = "int fb(int);\nint fc(int n) \{ return 2 * fb(n - 1); \}\n")]))
        programs |> emplace((dir = "address", files = [
            (name = "a.c", text = "#include <stdio.h>\ntypedef int (*fn)(int);\nint twice(int n) \{ return n * 2; \}\nfn get_b(void);\nint callb(int);\nint main(void) \{\n    fn f = get_b();\n    printf(\"%d %d %d\\n\", f == twice, f(5), callb(3) + callb(4) + callb(5));\n    return 0;\n\}\n"),
            (name = "b.c", text = "typedef int (*fn)(int);\nint twice(int n);\nfn get_b(void) \{ return twice; \}\nint callb(int n) \{ return twice(n) + 1; \}\n")]))
        programs |> emplace((dir = "dead", files = [
            (name = "a.c", text = "#include <stdio.h>\nint helper(int n) \{ return n + 1; \}\nint main(void) \{ printf(\"%d\\n\", helper(4)); return 0; \}\n"),
            (name = "d.c", text = "int helper(int);\nint unused(int n) \{ return helper(n) * 2; \}\n")]))
        var inscope ring : array<tuple<name : string; text : string>>
        ring |> reserve(18)
        ring |> push((name = "a.c", text = "#include <stdio.h>\nint r1(int);\nint r0(int n) \{ return n <= 0 ? 0 : r1(n - 1); \}\nint main(void) \{ printf(\"%d\\n\", r0(40)); return 0; \}\n"))
        for (i in range(1, 18)) {
            let next = i == 17 ? 0 : i + 1
            ring |> push((name = "r{i}.c", text = "int r{next}(int);\nint r{i}(int n) \{ return n <= 0 ? {i} : r{next}(n - 1) + {i}; \}\n"))
        }
        programs |> emplace((dir = "ring", files <- ring))
        // a file reading the entry's object joins the entry's module, and its slot is bound there
        programs |> emplace((dir = "joined", files = [
            (name = "m.c", text = "#include <stdio.h>\nint gm = 1; int y_f(void);\nint main(void) \{ printf(\"%d\\n\", y_f()); return 0; \}\n"),
            (name = "x.c", text = "extern int gm;\nint x_f(void) \{ return gm + 1; \}\n"),
            (name = "y.c", text = "int x_f(void);\nint y_f(void) \{ return x_f() * 10; \}\n")]))
        // the same past 16 groups, the greedy order's
        var inscope joined_ring : array<tuple<name : string; text : string>>
        joined_ring |> reserve(19)
        joined_ring |> push((name = "a.c", text = "#include <stdio.h>\nint gm = 3; int r1(int);\nint r0(int n) \{ return n <= 0 ? 0 : r1(n - 1); \}\nint main(void) \{ printf(\"%d\\n\", r0(40)); return 0; \}\n"))
        joined_ring |> push((name = "x.c", text = "extern int gm;\nint x_f(int n) \{ return gm + n; \}\n"))
        for (i in range(1, 18)) {
            let next = i == 17 ? 0 : i + 1
            let extra = i == 5 ? " + x_f(n)" : ""
            joined_ring |> push((name = "r{i}.c", text = "int r{next}(int); int x_f(int);\nint r{i}(int n) \{ return n <= 0 ? {i} : r{next}(n - 1) + {i}{extra}; \}\n"))
        }
        programs |> emplace((dir = "joined_ring", files <- joined_ring))
        for (program in programs) {
            var inscope paths <- written(program.dir, program.files)
            let res <- converted_in(paths, program.dir, "", "source-cut")
            t |> equal(res.error, "", program.dir)
            agrees(t, paths, res.das_path, "interp", program.dir)
            if (program.dir == "joined") {
                let lines = join(res.partition, "\n")
                t |> success(lines |> contains("m: cluster of 2: m x") && lines |> contains("m: m -> x: kept with the entry") && lines |> contains("cut x_f: y -> x"), lines)
            }
        }
        let paths <- written("pinned", [(name = "a.c", text = "#include <stdio.h>\nint fb(int);\nint fa(int n) \{ return n * 2; \}\nint main(void) \{ printf(\"%d\\n\", fb(4)); return 0; \}\n"), (name = "b.c", text = "int fa(int);\nint fb(int n) \{ return fa(n) + fa(n + 1); \}\n")])
        let res <- converted_in(paths, "pinned", "\{\"layout\": \{\"cut\": [\"fb\"]\}\}\n", "source-cut")
        t |> equal(res.error, "link: layout.cut forces the edge a -> b out of the entry module, which every cycle's cut keeps")
        // a and b both read the entry's object, so both join the entry's module: no cut parts a from b
        let grouped <- written("grouped", [
            (name = "m.c", text = "#include <stdio.h>\nint gm = 2; int a_f(void);\nint main(void) \{ printf(\"%d\\n\", a_f()); return 0; \}\n"),
            (name = "a.c", text = "extern int gm; int b_g(void);\nint a_f(void) \{ return gm + b_g(); \}\n"),
            (name = "b.c", text = "extern int gm;\nint b_g(void) \{ return gm * 10; \}\n")])
        let in_group <- converted_in(grouped, "grouped", "\{\"layout\": \{\"cut\": [\"b_g\"]\}\}\n", "source-cut")
        t |> equal(in_group.error, "link: layout.cut forces the edge a -> b, which the module of a b m holds, no cut parting it")
    }
    rmdir_rec(work_root)
}

[test]
def test_unbound_module(t : T?) {
    t |> run("a module defining a late-bound function main can call that the entry module does not reach is refused as a defect of the layout; one main never reaches is not") @(t : T?) {
        var plan <- LayoutPlan(entry = 0, entry_node = 0, modules <- [LayoutModule(name = "m"), LayoutModule(name = "x")], node_module <- [0, 1])
        plan.edges |> resize(2)
        plan.late["x_f"] = 1
        t |> equal(unbound_module(plan), "")
        plan.symbols["0>1"] |> push(EdgeSymbol(name = "x_f"))
        t |> equal(unbound_module(plan), "layout: the module x binds the slot of `x_f`, but the entry module m never loads it; a defect of the layout, not of the program")
        plan.modules[0].requires |> push(1)
        t |> equal(unbound_module(plan), "")
    }
}

// the weight of the edges going up `order` (lowest first), `w` as `cut_order` takes it
def private order_cost(n : int; w : array<int64>; order : array<int>) : int64 {
    var place : array<int>
    place |> resize(n)
    for (at, v in count(), order) {
        place[v] = at
    }
    var cost = 0l
    for (a in range(n)) {
        for (b in range(n)) {
            if (place[a] < place[b]) {
                cost += w[a * n + b]
            }
        }
    }
    return cost
}

// the least `order_cost` of any order of `n` nodes, over every permutation
def private brute_cost(n : int; w : array<int64>; var prefix : array<int>; var used : array<bool>) : int64 {
    if (length(prefix) == n) {
        return order_cost(n, w, prefix)
    }
    var best = NO_CUT
    for (v in range(n)) {
        if (!used[v]) {
            used[v] = true
            prefix |> push(v)
            best = min(best, brute_cost(n, w, prefix, used))
            prefix |> pop()
            used[v] = false
        }
    }
    return best
}

[test]
def test_cut_order(t : T?) {
    t |> run("up to 16 nodes the order is a minimum weight feedback arc set, the least weight any order gives") @(t : T?) {
        var seed = 12345
        for (_ in range(20)) {
            let n = 6
            var inscope w : array<int64>
            w |> resize(n * n)
            for (a in range(n)) {
                for (b in range(n)) {
                    seed = (seed * 1103515245 + 12345) & 0x7fffffff
                    w[a * n + b] = a == b || (seed & 3) == 0 ? 0l : int64(seed % 97)
                }
            }
            var inscope prefix : array<int>
            var inscope used : array<bool>
            used |> resize(n)
            t |> equal(order_cost(n, w, cut_order(n, w)), brute_cost(n, w, prefix, used))
        }
    }
    t |> run("a pinned node is highest, the others in the least weight order; among orders of least weight the one leaving fewer nodes without a caller above them") @(t : T?) {
        var seed = 7
        for (n in range(2, 7)) {
            var inscope w, others : array<int64>
            w |> resize(n * n)
            for (a in range(n)) {
                for (b in range(n)) {
                    seed = (seed * 1103515245 + 12345) & 0x7fffffff
                    w[a * n + b] = a == b || (seed & 3) == 0 ? 0l : int64(seed % 97)
                }
            }
            let top = n / 2
            others := w
            var into = 0l
            for (u in range(n)) {
                into += w[u * n + top]
                others[u * n + top] = 0l
                others[top * n + u] = 0l
            }
            var inscope order <- cut_order(n, w, top)
            t |> equal(order[n - 1], top)
            var inscope prefix : array<int>
            var inscope used : array<bool>
            used |> resize(n)
            t |> equal(order_cost(n, w, order), brute_cost(n, others, prefix, used) + into)
        }
        var tie : array<int64>
        tie |> resize(9)
        tie[0 * 3 + 1] = 5l
        tie[1 * 3 + 2] = 1l
        tie[2 * 3 + 1] = 1l
        t |> equal(cut_order(3, tie, 0), [2, 1, 0])
        var long : array<int64>
        long |> resize(18 * 18)
        for (a in range(18)) {
            long[a * 18 + (a + 1) % 18] = 1l
        }
        t |> equal(cut_order(18, long, 5)[17], 5)
    }
    t |> run("past 16 nodes the greedy order places every node once and cuts nothing of an acyclic graph") @(t : T?) {
        let n = 18
        var w : array<int64>
        w |> resize(n * n)
        for (a in range(1, n)) {
            w[a * n + (a - 1)] = 5l
            w[a * n + 0] = 1l
        }
        let order <- cut_order(n, w)
        var seen : table<int>
        for (v in order) {
            seen |> insert(v)
        }
        t |> equal(length(seen), n)
        t |> equal(order_cost(n, w, order), 0l)
    }
}

// chibicc's shape (P10.0): a call with no argument reaches das's `count(start = 0, step = 1)`,
// `terminate()`, `ucount(...)` and `stackwalk(...)`, so a linked program's own function of no
// parameter named like one is renamed, static or not; its object and its function with a
// parameter keep the name
[test]
def test_no_argument_names(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_layout_no_argument", dir_error)
    if (!empty(dir_error)) {
        t |> failure(dir_error)
        return
    }
    t |> run("a linked program's `count()` and `terminate()` are renamed and run; a static `ucount` object and `stackwalk(int)` keep their names") @(t : T?) {
        let dir = path_join(work_root, "src")
        mkdir_rec(dir)
        fwrite(path_join(dir, "main.c"), "int next(void);\nint twice(int x) \{ return x * 2; \}\nint main(void) \{ return next() + next() - 6; \}\n")
        fwrite(path_join(dir, "gen.c"), "int twice(int x);\nstatic int count(void) \{ static int i = 1; return i++; \}\nint terminate(void) \{ return 1; \}\nstatic int ucount = 4;\nstatic int stackwalk(int x) \{ return x + 1; \}\nint next(void) \{ return twice(count()) + terminate() + ucount + stackwalk(0) - 6; \}\n")
        let res <- converted([path_join(dir, "main.c"), path_join(dir, "gen.c")], "no_argument", "source")
        t |> equal(res.error, "")
        let gen = text_of("no_argument", "gen.das.inc")
        for (needle in ["def private count1 : int \{", "def terminate1 : int \{", "var private ucount : int = 4\n", "def private stackwalk(x : int) : int \{"]) {
            t |> success(gen |> contains(needle), "{needle}: {gen}")
        }
        var out : string
        let rc = run_tier(res.das_path, "interp", path_join(work_root, "run"), out, CONVERTED_MODULES)
        t |> equal(rc, 0, out)
    }
    rmdir_rec(work_root)
}
