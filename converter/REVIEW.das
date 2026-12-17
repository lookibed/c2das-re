options gen2

require dastest/review_gate
require import_closure_gate
require int_lit_gate

// The mechanical half of converter/REVIEW.md (contract: REVIEW_COMMON.md at the repo root).
// Run from the repo root: daslang converter/REVIEW.das - exit 0 clean, 1 with findings.

let private ROOT = "converter"

[export]
def main : int {
    check_import_closures()
    check_int_lit_writers(ROOT)
    return gate_verdict(ROOT)
}
