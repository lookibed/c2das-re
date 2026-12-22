options gen2
options stack = 1048576

require fold_probes

//! The probe generator's command line, run from the repository root:
//! `das compare/folds/run.das -- [--family a1|a3] [--filter <text>] [--group <n>] [--tree <checkout>] [--out <table>]`
//! writes the table; `--compare <head table> <main table>` prints the lines that moved, exit 1 on a REGRESSION.

[export]
def main : int {
    var args = FoldArgs()
    let rc = parse_args_with_help(args, "fold_probes")
    return rc if (rc >= 0)
    return run_folds(args)
}
