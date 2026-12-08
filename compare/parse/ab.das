options gen2
options stack = 8388608

require parser_ab

//! The parser A/B comparison's command line, run from the repository root with dasBison loaded:
//! `das compare/parse/ab.das -- --corpus fixtures --corpus c-testsuite [--quiet] [unit.c ...]`.
//! Exit 0 when the RD parser and the LR grammar read every unit alike.

[export]
def main : int {
    var args = AbArgs()
    let rc = parse_args_with_help(args, "parser_ab")
    return rc if (rc >= 0)
    return run_parser_ab(args)
}
