# suites Architecture - what a run's log states about the run

Companion to `ARCHITECTURE.md` in this folder, continuing section 1's charter of `suite_runner.das`.

## Dumper A's clang arguments {#dumper-args}

A run under Dumper A logs, once and before its first unit, the argument vector Dumper A hands
libclang for the run's dialect, at `info`:

    [I] dumper A clang args (linux): -target <triple> -funsigned-char -w -undef <n> -D entries of frontend/predefined/linux.defs -nostdinc -isystem frontend/include

`dumper_args_line` builds it by calling `dumper_frontend_flags` (`converter/dumper_a.das`), the
function every Dumper A dump builds its vector with, so the line is what each unit's clang was
given, never a second spelling of it. The `-D` entries of the predefined-macro table are summed as
their count and the table's file, since the table runs to hundreds of entries. A path under the
repository root prints relative to it (`repo_relative`): the line is quoted from logs and holds no
machine path; the vector handed to clang keeps its absolute include folder. A vector that cannot
be built (a set `CPATH`, a missing table or include folder) logs its error in place of the flags;
each unit's dump then refuses for the same error. A run under Dumper C logs no such line.
