/* a unit named like its main record, and a record named like the entry's AOT context (`ctx_main`): under the
   source layouts the unit is the das module `lexer`, whose C++ namespace a record `lexer` would take over */
struct token { int kind; int len; };
struct ctx_main { int depth; };
struct lexer { struct token cur; struct ctx_main ctx; int pos; };

int lex_sum(int n) {
    struct lexer l = {{n, 2}, {4}, 3};
    return l.cur.kind + l.cur.len + l.ctx.depth + l.pos;
}
