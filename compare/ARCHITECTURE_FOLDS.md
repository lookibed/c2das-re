# compare/folds Architecture

Read `ARCHITECTURE_COMMON.md` (repo root) first - its contract binds this document. The folder
`folds/` holds the probe generator of the class "constant folding vs clang": C probes built along
the class's axes, each answered by the pinned clang built and run natively and by Dumper A and
Dumper C converted and run on the interpreter, one table line per probe. It starts clang, so it
lives outside `frontend/` (`ARCHITECTURE.md` section 1).

## 1. File charters

- `folds/fold_probes.das` - the module: the axis tables as data (`INT_TYPES`, `FLOAT_TYPES`,
  `A1_CASES`, `A3_CASES`, `SITES`, `LINKAGES`, `FORMS`, `MODES`, `NESTS`,
  `ARM_FORMS`, `CONDITION_SITES`), the probes without a
  native reference (`undefined_edge`, `no_reference`, `reference_ids`,
  `no_reference_lines`, `refusals`), a probe's id and C
  (`probe_id`, `probe_c`, `unit_c`), the slice (`slice`, `select_probes`), the runs of a unit
  (`native_unit`, `dumper_unit`, `unit_line`, `probe_at_line`, `answer_group`, `group_units`), the
  verdict (`side_verdict`, `verdict`), the table (`table_line`, `table_header`) and the comparison
  of two tables (`moved_lines`).
- `folds/run.das` - the command line, run from the repository root with both module folders
  loaded: `--family a1|a3` (repeatable, both by default), `--filter <text>` (the ids holding it),
  `--group <n>` (the most probes in a unit, 100 by default), `--tree <checkout>` (the checkout
  whose dumpers convert, the repository root by default; that checkout is built), `--out <file>`
  (the table, `work/folds/table.txt` by default; its units go under `work/folds/<its stem>/`), and `--compare <head table> <main table>`.
  Exit 0 when the table is written and passes the gate (section 4), and under `--compare` when no
  line is a REGRESSION; 1 otherwise.

## 2. What the tool covers {#slice}

A probe is one kernel at one value of every axis that applies to it. Its function prints
`@fold <id> <value>` once at run time, and main calls each probe's function in order.

| axis | values |
|---|---|
| A1 kernels | `+ - *` in range and at signed overflow, unary minus in range and of the minimum, `MIN / -1`, `MIN % -1`, `/ 0`, `% 0`, `<<` by a negative count, by the width, past the width, `>>` by the width, `<<` of a negative value and into the sign bit, `~`, `!` |
| A3 kernels | float to integer: the largest value inside the bound, the bound, one rounding below it, -0.5, -1.0, -1.5, the low end and one below it, NaN (`0.0 / 0.0`, `__builtin_nan`), plus and minus infinity; `long long` 2^53 + 1 to `double`, `int` 2^24 + 1 to `float`, `double` 0.1 to `float` |
| M type | `int`, `unsigned`, `long`, `unsigned long`, `long long`, `unsigned long long`, `short`, `unsigned short`, `signed char`, `unsigned char`, `char` (unsigned), `_Bool` |
| S source (A3) | `double`, `float`, `long double` (64 bits) |
| B site | `if`, `if` over the kernel plus the witness, a value, an automatic initializer (plain, list, designated), a compound literal, `while`, `do`, `for`, `?:`, each operand of `&&` and `\|\|`, `!`, `switch`; the constant contexts: a case label, an enumerator, an array bound, a block-scope and a file-scope static initializer, `_Static_assert` |
| C linkage | external, static, static inline, extern inline, C99 inline with a later extern declaration, `__attribute__((used))`, `[[gnu::used]]`, `used` on an earlier declaration |
| I leaf form | a literal, a macro, an enumerator, a const object defined before and after the function, a const local with a run-time initializer, parentheses, a comma, `?:`; the leaf plus a `?:` whose dead arm holds `(int)1e100` or `2147483647 + 1` or a const object defined after the function, plus that object under `sizeof`, plus `0 && (1 / 0)`, plus a live arm holding `(int)1e100` or `2147483647 + 1` masked by `& 0` |
| H mode | no pragma, FE_UPWARD at file scope, FE_DOWNWARD, FE_TOWARDZERO, FE_DYNAMIC, FENV_ACCESS ON, FE_UPWARD at the body's start, FE_UPWARD after the probe functions, FE_UPWARD at file scope spelled across a line splice (`FENV_<backslash><newline>ROUND`) |
| N nesting | none, one `__builtin_constant_p`, two; an inner call (A3 only): the edge leaf `L` as `(L + __builtin_constant_p(fold_v))`, alone (`inner`) and under one outer call (`constant_p_inner`) |

An A1 kernel's edge leaf holds a witness `W`: the literal 1 under no pragma, else
`(int)(1.0 / 3 * 3 != 1)`, which is 1 when clang folds it under a directed mode and 0 when it runs
to nearest. At `W` = 1 the kernel's operation is undefined. A branch site tests `(K) > 0`, and the
site `if_plus_witness` tests `(K) + W > 0`, so that a fold and a run of an A3 kernel differ. An
integer constant context takes the kernel masked (`& 3` in a case label, `& 0xffff` in an
enumerator, `& 7` in an array bound), and a floating kernel is not taken there.

A family's slice takes each kernel case at the defaults (the first value of each axis, M `int`, S
`double`, H no pragma) and every axis through all its values one at a time. It adds the pairs B x C and B x H for
two undefined cases of each family (`add_ovf` and `neg_min`, `nan_div` and `neg_one_half`), and the
pair N x M at the case label for every case (N `none` included). The two values with an inner call
also go to every constant context (the site classes `constant` and `bound`: case label, enumerator,
array bound, both static initializers, `_Static_assert`) at M `int` for every A3 case and at every M
for `nan_div` and `neg_one_half`, the NaN and the unsigned (-2, -1] value. The inner call is on
`fold_v`, a plain `int` that is no constant (Dumper A reads the volatile `fold_zero` by another
path), declared on the line of `fold_zero` so that a diagnostic names the same unit line as
without it. The call is 0 and a folded argument still folds: clang answers 1 for
`constant_p_inner` at every site, kernel and type, and an `inner` kernel at a constant context has the
plain conversion's value; at a run-time site, and as an array bound (a VLA), an `inner` kernel runs
at run time.

Each added form of axis I keeps the leaf's value (`(L + (0 ? ... : 0))`, a live arm `& 0`), so a
kernel's edge stays where the literal puts it. To clang a dead arm, a later object in a dead arm or
under `sizeof` and the short circuit are the literal leaf: it folds the condition where it folds the
literal's; a live arm stops the fold. A fold is visible only where the folded witness (1) and the
run (0) answer apart: at every condition site for `a1.log_not`, at `if_plus_witness` for
`a3.neg_half` (an A3 kernel holds no witness, the site adds it). These two witness cases take the
forms `ARM_FORMS` (the literal, the later object read and the added forms) at every condition site
(`CONDITION_SITES`: `if`, `if_plus_witness`, `while`, `do`, `for`, `?:`, the left operand of `&&`
and `||`) under FE_UPWARD at file scope and at every mode at their witness site, and the literal
at every condition site under the spliced pragma. A unit holds one mode, so the units of the
spliced pragma hold no contiguous `FENV_ROUND`: no probe id names it. The table header names the slice, every axis's values, the probe count, the count of
lines without a native reference and each dumper's refusals among them (`refused A: <n>, C: <n>`),
the dumpers' commit, the clang version and the machine minutes.

## 3. The answers {#answers}

The native answer comes from the pinned clang with Dumper A's flags (`DUMPER_FLAGS`,
`LINUX_LONG_DOUBLE`), `-O0` and `-std=gnu17`. It is the printed value (`v <value>`), `rejects:` with
the first error line when the unit does not compile or link, or `exit <rc>` when the run stops
before the probe prints. A dumper's answer comes from the checkout's `converter/main.das` with
`--target linux --dumper a|c --run interp`, run as a child process so that a dumper crash ends one
unit only. It is the printed value, `refuses:` with the converter's first error line, or the run's
`exit <rc>`. A diagnostic names the unit `<unit>`, so one probe answers alike in any unit. The
units lie under `work/folds/<table stem>/` of the current directory, named by absolute paths: the
child runs in the checkout it converts with, so a relative path would name a file there. Each
child's whole output is kept beside its unit as `<unit>.a.log` or `<unit>.c.log`.

The probes go in units of one mode each (a file-scope pragma binds the whole unit). The first
native pass groups them by size. Each probe's block in a unit starts with a `/* probe <i> */` line. A unit that builds
to nothing runs the probe its diagnostic's line falls in alone and the others again in a unit of
their own; a unit whose diagnostic names no line, or whose run prints no probe, is halved until
each probe stands alone. When a run stops, its first silent probe is run alone and the probes after it run again in
a unit of their own. Each probe without a native value then stands alone, and the dumpers convert
the units this second grouping makes, by the same halving and rerunning.

## 4. The verdict {#verdict}

A dumper agrees with native when both give the same value, when native rejects and the dumper
refuses, and when both runs stop before the probe prints. Otherwise its verdict is
`<side>-ACCEPTS-WHERE-CLANG-REJECTS` when native rejects, `<side>-REFUSES` when it refuses,
`<side>-EXITS` when native prints a value and the converted program stops before it (a difference,
not a missing reference), and `<side>-DIFFERS` else. A line's verdict is `same`, or the two
dumpers' verdicts joined by `+`; a probe without a native reference (below) that native does
not reject has the verdict `NO-REFERENCE-AGREE` when the two dumpers' cells are equal and
`NO-REFERENCE-SPLIT` else, whatever native prints, and keeps its three cells. The table header
counts those lines.

### No native reference {#no-reference}

A probe has no native reference when its kernel's edge is undefined C (the case's `undefined`, its
C11 clause: 6.5.5p5 a zero divisor, 6.5.5p6 `MIN / -1` and `MIN % -1`, 6.5.7p3 a shift count
negative or at least the promoted width, 6.3.1.4p1 a float whose integral part the target cannot
hold) at the probe's types (`undefined_at`; a word the rule does not name is a panic) and clang leaves it to run time, where the -O0 code is
LLVM's: an operation folded to `poison`, or an instruction executed on the hardware. Clang
evaluates the kernel itself, which is a reference, at a site of the class `constant` (case label,
enumerator, static initializers, `_Static_assert`) and at the classes the case's `folds` names
(an initializer list item, an array bound, the argument of an outer `__builtin_constant_p`; an inner
call alone folds nothing). A form holding an undefined operation clang leaves to run time (the
form's `undefined`: the live arm's `(int)1e100`, a conversion executed on the hardware or folded to
`poison`) has no reference at a site that is no constant context, whatever the kernel. An A1 edge
holds the witness, which is 0 at run time under every pragma, so it is reached at run time under
no pragma only; near_bound's leaf folds into range under the downward and toward-zero modes
(`defined_modes`). Signed overflow and a left shift of a negative value or into the sign bit are
undefined in C11 too, but the converter's dialect defines them (wrap, the hardware's shift) and
native computes that, so they keep a reference.

### The gate {#gate}

A table in which more than half of the probes with a native reference (`reference_ids`) and a
native value are refused by both dumpers measured nothing: the run prints `measured nothing: <n> of <m> probes refused by both dumpers` after
writing the table and exits 1.

## 5. The comparison {#compare-mode}

`--compare` reads two tables by id, head then main, and prints each line that moved as its head
and main lines, and each id only one table holds. A moved line whose head verdict is not `same`
while its main verdict is `same` is marked `REGRESSION`, unless the head verdict is a
`NO-REFERENCE` one; a moved line whose verdicts on both tables are `NO-REFERENCE` ones is marked
`UB-MOVED`, and is not printed when only its native cell moved (the value of an undefined
operation, such as the size of an array bound folded to `poison`, changes from run to run). Any REGRESSION makes the exit 1.
