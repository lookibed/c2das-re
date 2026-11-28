# compare/types Architecture

Read `ARCHITECTURE_COMMON.md` (repo root) first - its contract binds this document. The folder
holds the oracle of Dumper C's C-IR builder, `frontend/c_ir.das` with its type table and
expressions (`frontend/ARCHITECTURE_TYPES.md`, `frontend/ARCHITECTURE_EXPRS.md`): one unit dumped by
Dumper A and built by Dumper C under one dialect, the two type tables, the two units' declarations,
statements and expressions, their conversion censuses and their C-IR texts byte for byte compared. It starts clang, so it lives
outside `frontend/`, whose code starts no process (`frontend/ARCHITECTURE.md` section 2).

## 1. File charters

- `types_compare.das` - the module: the structural name of a table entry (`type_name`,
  `table_names`, `has_aggregate`), the first difference of two tables (`first_difference`), of two
  units' C-IR (`cir_difference`, `stmt_difference`, `expr_difference`) and of their conversion
  censuses (`census_difference`, over `metrics/conversion_census_count.das`), the builder's C-IR
  (`builder_tu`, through `converter/dumper_c.das`), one unit compared (`compare_types`, the byte
  diff `frontend/diff.das`'s), a run's counts (`TypesTotals`, `count_types`,
  `describe_types_totals`), the corpora (`c_testsuite_units`, `gcc_torture_units`), the ratchet
  (`ratchet_key`, `ratchet_keys`, `ratchet_text`), the run's suite lists (`SuiteLists`,
  `note_suite_unit`, `finish_lists`, sections 3 and 5) and the command line's run (`TypesArgs`,
  `run_types`). The clang it runs and
  its flags are Dumper A's (`default_clang`, `dumper_frontend_flags`).
- `refusal_lists.das` - the refusal half (section 5): whether Dumper C's refusal names its place
  (`refusal_located`, `c_verdict`), Dumper A's refusal as a refusal list keeps it
  (`refusal_reason`), and a refusal list's entries and text (`refusal_entries`,
  `refusal_list_text`).
- `macro_fields.das` - the macro fields of two units held node by node (section 4,
  `compare_macro_fields`), a run's counts (`MacroCounts`, `macro_missing`, `describe_macro_counts`).
- `run.das` - the command line's entry; from the repository root with `das`: `--c-testsuite` (the
  fetched single-exec suite), `--gcc-torture` (the fetched execute units, every top-level `.c`
  file as the suite runner sees them; a suite not fetched is an error and exit 1), units named
  after the flags, `--dialect linux|msvc` (repeatable, both by default), `--ratchet <file>`,
  `--refused-ratchet <file>` and `--refusals <file>` with `--update-ratchet` (sections 3 and 5),
  `--macros` with `--show-extra` (section 4). It prints each unit that is not an agreement, a
  line per dialect and the total; with a list named exit 0 when every listed unit still holds,
  else exit 0 when no unit differs or is refused and Dumper A failed on none; 1 otherwise and
  when no unit is named.
- `fixtures/` - `conversions.c`, every conversion group of the scalar world (all three comparisons
  agree); `redeclared.c`, types a declaration interns that no other declaration names (a block
  typedef's type under a name with an entry, a redeclaration's array; all three agree);
  `walk_bodies.c`, declarations in branches, a loop body and an old-style parameter list whose types
  no expression names; `expr_only.c`, a type only an expression names; `header.c`, an own header's
  typedef; `decl_order.c`, declarations whose expressions bring no type first; `expr_first.c`, an
  expression's type used before a declaration uses it; `differs.c`, a C library function redeclared with
  another integer result, whose calls convert the library's `size_t` result (all four agree); `aggregate_refused.c`, a record whose initializer holds a wide string
  literal the builder refuses; `generic.c`, a generic selection Dumper A refuses and Dumper C
  refuses at its place (section 5); `aggregate.c`, a record whose initializer holds an `offsetof` (all
  four agree); `constants.c`, the constant forms of `frontend/ARCHITECTURE_CONSTS.md` with the
  pinned clang's `__builtin_constant_p` answers (all four agree); `aligned_record.c`, an aligned record byte for byte; `refused.c`, a scalar-only unit the builder refuses (a wide string literal); `macros.c`,
  object-like names and function-like expansions whose macro fields agree, and a statement macro
  only Dumper C marks (section 4).
- The tests are `compare/tests/test_types_compare.das` and, for `refusal_lists.das`,
  `compare/tests/test_refusal_lists.das`.

## 2. What is compared {#compared}

A unit is dumped by Dumper A (`dump_tu`, with no sidecar input) under the dialect, and built by
Dumper C (`dumper_c_tu` of `converter/dumper_c.das`: clang's preprocessing, the frontend's parser
and builder, which place every node by their own tokens) with no sidecar input either.

A unit is classed per dialect: Dumper A failed (nothing compared; Dumper C builds it all the
same, for the refusal half of section 5); with aggregates, when Dumper A's
table holds a record, a union or an enum; else scalar-only, and core when its table holds no array
either. Every unit Dumper A dumps is built by Dumper C: the builder's refusal or the parser's is
printed and counted, and four comparisons are made, each printing its first difference:

- the type tables, entry by entry by structural name (`type_name`): an integer by its spelling,
  width and sign, a float by its spelling and width, a pointer, an array, a function and a typedef
  through the names of their parts, a record or an enum by its kind and name;
- the C-IR, declaration by declaration in order: each declaration's kind, C name, type, linkage,
  hoisting function and parameter types, its initializer and its body; each statement's kind, type,
  value, label and expressions and the statements under it; each expression's every field the spec
  lists, a cast's kind and explicitness among them, every name (a declaration's, a parameter's, a
  local's, a reference's), types by structural name. Set aside: the places, and what the
  preprocessor alone knows - the macro fields and whether parentheses are the
  source's own or a macro body's (both keep a macro body's only around a shift or a bitwise
  operator, and the byte comparison checks them);
- the conversion census of `metrics/conversion_census_count.das` (`census_tu`) over both units,
  key by key: every count of every dimension (castKind, pair, context, rule, clause, chain,
  anomaly) equal, the plan's C.3 acceptance;
- the C-IR texts, `write_cir` of each, byte for byte after `cir_diff`'s normalization (the macro
  fields and the producer set aside, `frontend/ARCHITECTURE_DIFF.md`): places and parentheses
  included, the plan's C.6.

A unit agrees when all four are equal; one that differs in its bytes alone differs in places or
parentheses (`frontend/ARCHITECTURE_NAMES.md` section 88). Its printed line names its dialect and
class (`aggregate`, `core`), and the totals count the byte-identical units per class: with
aggregates, scalar-only, and core, the set the Core phase's acceptance names (a scalar-only unit
whose table holds no array type).

## 3. The ratchet

`--ratchet <file>` names a suite's list of byte-identical units (`suites/<suite>/dumper_c_identical.txt`),
one `<dialect> <id>` line each, `id` the file stem; a file that does not exist is an error. Only
the suite's units are keyed: a unit named on the command line is no suite's, its stem may be any
file's, so it is never checked against the list nor written to it. A run fails when a listed unit
it compares is not byte-identical, and reports a byte-identical one the list lacks; a run over a
whole suite (no unit named besides) also reports each listed unit the suite no longer holds.
`--update-ratchet` adds every byte-identical suite unit of the run to the list, sorted, keeps the
lines of units the run did not compare and, over a whole suite, drops those the suite no longer
holds. A list only grows otherwise: a run where a listed unit of any list it holds (this one or
section 5's) no longer holds writes no list and fails. The lists are written by this run alone, never by hand. Nothing runs the suite
ratchets on its own: the byte acceptance of a change that can move them runs them; the mechanism's
test is `compare/tests/test_types_compare.das`.

## 4. The macro fields {#macro-fields}

The byte comparison sets the macro fields aside, so `--macros` holds them apart
(`compare_macro_fields`): for each unit whose C-IR is byte-identical, the two units' nodes are
walked in pairs, and every mark of Dumper A must be Dumper C's with equal content - `macro` the same
name; each `fn_macro` entry one of the node's entries in Dumper C by its macro's name, file and
line and its arguments' text; each `macro_args` entry one of the node's by its expansion's entry
and its parameter (a site id is each dumper's own); each `macros` entry the entry of the same name,
file and line with the same parameters, text and uses. Dumper C knows every expansion
(`frontend/ARCHITECTURE_MACROS.md`), so a mark it alone writes is counted, and listed with
`--show-extra`, never a failure, and so is a use Dumper A gives as -1 and Dumper C counts; the
entries one node lists in another order are counted too. Each mark of Dumper A that Dumper C lacks
is printed and fails the run (exit 1); a unit that is not byte-identical is not paired, and the
line per dialect counts the units paired.

## 5. The refusal half

The suite acceptance has two halves: every suite unit Dumper A accepts is byte-identical under
Dumper C (section 3's ratchet, the plan's F3), and every unit Dumper A refuses Dumper C refuses
too, its refusal naming the file, the line and the column (F5). The first half's exceptions are
the printed lines of the units that differ or that Dumper C refuses; the second half is held by
two lists per suite, both keyed `<dialect> <id>` like the ratchet and kept to the suite's units.

- `--refusals <file>` names the suite's refusal list (`suites/<suite>/dumper_a_refused.txt`):
  each unit Dumper A refuses, a tab, and Dumper A's refusal (`refusal_reason`: its first line, the
  unit's folder taken out of every path, so the list reads the same from any checkout). A refused
  unit the list lacks, and a listed one whose refusal changed, is reported; a listed unit Dumper A
  accepts fails the run, since a refusal list loses a line only through a ledger entry.
  `--update-ratchet` writes the run's refusals into it, listed refusals replaced.
- `--refused-ratchet <file>` names the refused ratchet (`suites/<suite>/dumper_c_refused.txt`):
  the units Dumper A refuses that Dumper C refuses at a place (`refusal_located`: its message,
  past the step's `parser: ` or `builder: `, starts with `<file>:<line>:<col>: `). A listed unit
  that is no longer so fails the run; `--update-ratchet` adds the run's, as section 3's ratchet
  does.

For each unit Dumper A refuses, the printed line gives both refusals, or says that Dumper C
accepts the unit or refuses it at no place, and the totals count the three cases: a unit on the
refusal list that is not on the refused ratchet is a fail-open of Dumper C, or a construct
outside Dumper A's subset that Dumper C builds. The lists are written by this run alone, never by
hand, and the stale lines of a whole-suite run are dropped as section 3's are.
