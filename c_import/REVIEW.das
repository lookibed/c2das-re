options gen2

require dastest/review_gate
require ../converter/import_closure_gate.das

// The mechanical half of c_import/REVIEW.md (contract: REVIEW_COMMON.md at the repo root).
// Run from the repo root: daslang c_import/REVIEW.das - exit 0 clean, 1 with findings.

[export]
def main : int {
    check_import_closures()
    return gate_verdict("c_import")
}
