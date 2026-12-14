options gen2

require dastest/review_gate
require import_closure_gate

// The mechanical half of converter/REVIEW.md (contract: REVIEW_COMMON.md at the repo root).
// Run from the repo root: daslang converter/REVIEW.das - exit 0 clean, 1 with findings.

let private ROOT = "converter"

[export]
def main : int {
    check_import_closures()
    return gate_verdict(ROOT)
}
