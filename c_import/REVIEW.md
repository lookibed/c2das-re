# c_import Code Review Checklist

**Read `REVIEW_COMMON.md` (repo root) first - its contract binds this checklist.** Architecture
doc: `ARCHITECTURE.md`. Planned work: `docs/implementation_order.md`.

**A diff that changes `c_import.das` or `c_import_engine.das`, or adds a `require` to either, keeps every
file of their require closures inside `converter/REVIEW.md`'s import closure rule: the macro runs in the compiler's
process, clang-free.** `REVIEW.das` reads the closure from `converter/import_closure_gate.das`'s `IMPORT_ENTRIES`.
