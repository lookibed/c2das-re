# perf Architecture - the exception ledger

Companion to `ARCHITECTURE.md` in this folder: the cells of the perf table whose values a reader
would take for a defect, and the timed paths that depart from `REVIEW.md`'s timed-sample duty,
each with its reason (`ARCHITECTURE_COMMON.md`, the exception ledger).

## 1. The ledger

- `sieve`, `str_copy`, `switch_local` and `matmul` / `aot`: 1.62, 1.41, 1.01 and 1.04 times native on
  the pin `b7d8f6f52f` (exclusive, machine quiet, 2026-11-17), 8.1, 3.6, 1.7 and 1.6 before it. The
  generated C++ found a module global through the context's mangled-name lookup at every access
  (`das_global<T, mnh>`, a perfect-hash probe), and a C file-scope array is a module global. In
  `sieve` every iteration stores a byte into the array; a `uint8_t` store may alias anything, so clang
  keeps the probe inside the loop (an `int` array built with strict aliasing is as slow, so
  `-fno-strict-aliasing` is not the cause). `matmul`'s inner loop stores nothing, yet the probes stay
  in it too: hoisting the three lookups by hand in the generated C++ with the bounds checks kept takes
  the cell from 0.864 to 0.599 ms (native 0.600), while keeping the lookups and indexing raw without
  the bounds check leaves it at 0.84 ms; the lookup is the cost, the bounds check is not
  (`docs/probe-findings.md` F49, lookibed/daScript#5). The lookup is a daslang emitter gap, not its
  contract: without `options solid_context`, `daslib/aot_cpp.das` `visitExprVar` spells every global
  access in a function body as the probe; under it, since daScript `960cae138a` (upstream #4652, in the
  pin `b7d8f6f52f`), the `-ctx` body reads `das_global_solid<T, offset>`
  (`probes/test_globals.das` `test_aot_globals`). The standalone `-ctx` context the AOT tier
  builds fixes every global's offset at generation time (its constructor asserts each one, and under
  `solid_context` its initializers already address them as `das_global_solid<T, offset>`). The same
  generated C++ with the reads rewritten to `das_global_solid` runs `sieve` 1.63, `str_copy` 1.40,
  `switch_local` 1.00 and `matmul` 1.01 times native, PureDOOM demo1 1.14 against 5.56, and
  doomgeneric 1.13 against 3.66 with `aot_cpp.das` patched to emit those reads (exclusive;
  the A/B, the das-only repro and the generated C++ are in lookibed/daScript#48). No option, flag or
  annotation reached that emitter path before #4652. On the pin the converted programs' AOT bodies
  hold no `das_global<` (PureDOOM 7779 `das_global_solid<`, doomgeneric 7577), and the exclusive
  check gave `sieve` 1.62, `str_copy` 1.41, `switch_local` 1.01, `matmul` 1.04, PureDOOM demo1
  (readable) 1.15 and doomgeneric (readable) 1.13 times native, each within its A/B value, so no
  cell carries a (#48) mark (`ports/ARCHITECTURE_UPSTREAM.md`). What stays above native in `sieve`
  and `str_copy` is not the lookup.

## 2. Departures from the timed-sample duty

- The preprocessor probe's browser loads (`pp_speed_browser.js`, `ARCHITECTURE_PP_SPEED.md`
  section 5) run unpinned and outside `timed`, since playwright launches the browser, and record
  `pinned_core` -1. A load is a Chromium of several processes
  (browser, renderer, network, GPU) running the interpreter's thread pool and V8's wasm compile
  threads; one core would serialise what a user's browser runs in parallel and time a load no user
  waits for. The probe's native and node lanes take the pin; the load tables keep the spread rule
  and the outlier.
