# frontend Architecture - declarations in the LR grammar

Read `ARCHITECTURE_COMMON.md` (repo root) first - its contract binds this document. Companion of
`ARCHITECTURE_GRAMMAR.md` (the lexer adapter, the grammar's expressions and type
names, and the wording of a refused token, `ARCHITECTURE_GRAMMAR.md#c-lr-errors`): this one holds
the declaration side - specifiers, declarators, tags and attributes.

## Declarations in the grammar {#c-lr-decls}

`c_lr_declaration` reads what `c_declaration` reads: `__extension__`s, then a `_Static_assert` or
declaration specifiers and an init-declarator list, and the `;`. The entry pushes a declaration
bracket (`CLrNest.DECL`); while it is on top the lexer adapter maps the tokens itself, in parts:

- specifiers (`spec_token`): each specifier keyword is its own terminal; an identifier the table
  binds as a typedef name is `TYPEDEF_NAME`, which after a type specifier the grammar takes as the declarator's name
  (`ndirect`); a word the RD parser refuses
  wherever it stands is refused by the grammar and worded by `c_lr_on_error` where the expected set takes a type
  keyword but no `=` (specifiers may continue; after a declarator it is the RD parser's `expected ';'`); `typeof`, `_Atomic(` and a tag keyword are checked by grammar actions (`c_lr_typed_spec`, below). The adapter keeps no set of its
  own: it reads the set the grammar's list actions built last (`list_set`, kept by `c_lr_specs_word` /
  `c_lr_specs_node`; each list action runs before the next token is scanned), and a `typed` mark on the bracket for
  a tag, whose specifier's reduce waits for the token after its name or body - the 128-bit typedef
  names are refused by the grammar's `spec_typedef` action (`c_lr_typedef_specifier`); the first other token ends them; with none read, that token is handed on as a kind no
  terminal has and `c_lr_on_error` words the RD parser's error from the bracket (`list_start_words`: `a declaration`,
  `a parameter declaration`, `a member declaration`, `a type name`, clang's texts at a bad byte); with no type specifier a
  list goes on to the grammar (below), a bad byte after it clang's error at it. The keyword checks are the list's: `specs` (a
  declaration's or parameter's) and `type_specs` (a type name's, which takes no storage class) add
  each keyword in an action (`c_lr_spec_word`) that refuses at it with the RD parser's error -
  `with_storage` (C11 6.7.1p2), `with_specifier`, an old-style list's first token `_Noreturn`; an old-style
  declaration's other refused words wait (`old_style_word`, `ARCHITECTURE_GRAMMAR_UNITS.md#c-lr-definitions`). A prototype parameter's refused word clang names first (`c_parameter_word_with`) is kept in its
  bracket (`CLrBracket.word`), written only when such a word is read, and refused at the parameter's reduce (`c_lr_param_word_fail`), at a
  refusal where the parameter could end (`c_lr_on_error`), or right away when a bad byte follows a
  specifier, as the RD parser refuses them after the declarator. Each keyword's reduce and the list's run in consistent
  states, so the action runs before the next token is scanned, where the RD parser checks it. The
  list's value carries the type specifiers' set and the storage classes' (`c_lr_spec_set` adds a
  typedef name, `typeof` or a tag to it). The lists are factored as GNU's C grammar factors them:
  `nots`/`type_nots` hold no type specifier, `specs`/`type_specs` one at least, and a typedef name
  is a type specifier only as the first (`spec_typedef` after `nots` or alone), so in `T T` and
  `unsigned T` the second word is the declarator's name, which `ndirect` and `pdirect` take as
  `IDENTIFIER` or `TYPEDEF_NAME`; a list with no type specifier ends an empty declaration or member
  declaration (`nots ;`, clang's "declares nothing" warning only) or, in a declaration, heads its declarators
  (`untyped_head ::= nots %prec UNTYPED` - below `TYPEDEF_NAME`'s precedence, so a typedef name after `nots`
  stays a type specifier). That declaration's `decl_specs` entry is `DECL_UNTYPED`: `c_lr_init_declarator`
  raises clang's implicit-int error at the first declarator's name (`c_lr_implicit_int`) - not for a file-scope
  function declarator with no identifier list before a token no declarator ends at, a prefix's end among them,
  which the RD parser's `typed_order` reads as a typed one, so a prefix ending at a definition's body re-reads its
  head as a declaration (`untyped_typed_end`) - and when the token
  after a complete declarator is refused, `c_lr_on_error` raises it first, at the name the `ndirect` name action
  recorded (`c_lr_untyped_name`) - except after a file-scope function declarator, which keeps a typed one's
  order (`untyped_typed_order`). An identifier right after the list that no declarator continues
  (`continues_declarator`) is clang's `unknown type name` at it (`specs_end`) - unless `typeof` stands right before it,
  whose missing `(` the grammar refuses there (`expected '(' after 'typeof'`); in a block item whose specifiers are
  attributes alone, a name bound as an ordinary identifier is `expected identifier or '('` at it (`attributed_name`). A member declaration reads the
  same way: `untyped_mhead` (the same precedence), the error in the `mdecl` actions at its first member's name,
  or at the `:` of an unnamed bit-field before any (`c_lr_untyped_member`), and a width's `:` continues a member's name (`continues_member`).
  A parameter's: `untyped_phead` / `untyped_phead_na`, whose `param` rules raise it in `c_lr_untyped_param`
  after binding the name - at the name, or where an abstract declarator would hold one (`c_declarator_place`); with
  attributes alone and no declarator, `expected parameter declarator` at the parameter's first token instead
  (`c_lr_missing_param`; `missing_param_at` for a token refused or a bad byte there). A type name's:
  `untyped_thead ::= type_nots %prec UNTYPED` raises `expected a type` at the held token where clang reads a bare
  type name (`c_type_expected_at`: `_Atomic(`, `_Alignas(`, the builtins' type operands, `c_lr_untyped_thead`),
  and its `type_name` rules the implicit-int error at that place on the `)` or `,` after it
  (`c_lr_untyped_type`). A specifier keyword after a declarator that starts no
  old-style declaration list is handed on as a kind no terminal has, refused as the RD parser
  refuses it there;
- a declarator (`declarator_token`): `*` (its nesting level entered by the grammar's `pointer` action, `c_lr_declarator_level`, refusing at the `*`), its qualifiers, the name - any
  identifier, `TYPEDEF_NAME` when the table binds it as one, as `declarator` takes either - a `(`
  that opens a nested declarator
  (one level, entered by the grammar's `gparen` or `gmark` action; a parameter's or a type name's group on its own
  bracket, `CLrNest.DECL_PAREN`) or a parameter list (`CLrNest.PARAMS`), `[` as in a type name
  (the head's bracket, `CLrNest.ARRAY`, opened by the grammar's `array_head` action, `c_lr_array_open`, in the
  consistent state right after the `[`);
  where a named declarator must start, any other token is handed on as a kind no terminal has and
  `c_lr_on_error` words `expected a declarator` from the expected set (`IDENTIFIER`, `LPAREN`, `STAR`); a bad
  byte there is clang's `expected member name or ';' after declaration specifiers` when the top read state
  waits for `ndecl` or `mdecl` (one right after a member's specifiers never reaches it: `specs_end` refuses it) and the nearest read state naming `mdecl(s)` comes before one naming
  `init_decl(s)` or `decl_head` (`declarator_start_words`, from the grammar's `state_items` table through
  `c_lr_state_kernel`) - inside a member's pointer or group too, as the RD parser's `CDeclarator.MEMBER`;
- after a declarator: `,`, `;`, an asm label (`CLrNest.ASM`, an expression bracket whose `)` the grammar's `asm_label` action closes, `c_lr_asm_label_close`), `=` (the initializer is the
  expression path's, its first token one level as `c_assignment` or `init_list` counts it; under
  `typedef` the `init_head` action - `decl_head =`, reduced in a consistent state before the
  initializer's first token is scanned - refuses with clang's `illegal initializer` at the declarator's name, as the RD
  parser's `take_semi` words it, `ARCHITECTURE_COMPILE_DIAGS.md#c-missing-semi`). In an old-style declaration list an asm label's keyword and `=` are handed on
  as a kind no terminal has (`ARCHITECTURE_GRAMMAR_UNITS.md#c-lr-definitions`).

In a named declarator a `(` at the declarator's start is nested, and the group is the grammar's alone: `gparen`
reduces on it and the adapter scans the group's tokens on the declaration's bracket, opening none of its own. In a
parameter's or a type name's
(`either`) the grammar decides by the token after it (C11 6.7.6.3p11): `eopen ::= LPAREN` reduces in the
consistent state right after the `(` and its action opens the adapter's bracket for it (`CLrNest.PAREN_DUE`,
`c_lr_paren_open`), and `pdirect`, `qdirect` and `direct` read a group (`eopen gmark`) when an identifier, `*`, `(` or `[`
follows - inside a parameter's group the name is an identifier only (`qdecl`), so `(T)` with `T` a
typedef name is an abstract function and `(x)` a nested declarator - and a parameter list (`popen
params_na`) when a specifier, a typedef name or `)` follows; any other token is refused there, and
`c_lr_on_error` words it from the top read state, the one waiting for `gmark` (`expected ')'`, `argument required
after attribute` at a `)` after attributes, and `type-id cannot have a name` at a name in a type name's group, also
past the group's `*`s). Attributes right after the `(` are read
first (`eopen attrs`); the list after them starts with no attribute (`specs_na`), and
`c_lr_params_attributes` puts them before the first parameter's specifiers, where the RD parser
reads them. That bracket (`PAREN_DUE`) is decided by the action that reduces on the first token past its attributes - `gmark`,
`popen` or the empty list's `)` - that token handed on as its word class or itself, the class from the scope table only
(`c_lr_word`, the one place an identifier becomes `TYPEDEF_NAME`). A group's level is the grammar's: `gparen`
(`LPAREN` in `ndirect`, `c_lr_declarator_level`) or `gmark` (empty, after `eopen` in `pdirect`, `qdirect` and
`direct`, `c_lr_group_mark`) enters it at the `(`, refusing there past the bound - `gparen` in the consistent state right after the `(`, `gmark` on
the token after it, which the adapter scans counting no level of its own. When an attribute follows that `(`, the `eopen` action enters its level
before the first attribute is scanned (`attributed_level`), so its arguments are read one level
deeper, as the RD parser reads them; the group keeps that level (`eopen attrs` has no `gmark`) and `popen` enters
none for the list. Before a bad byte no `gmark` reduces, and the adapter enters the group's level itself.
After a direct declarator - its name, a `)` or a `]` - a `(` is a list, its bracket opened by the grammar's
`fopen` (named declarator) or `xopen` (`either`) action, `c_lr_list_open`, in the consistent state right after it, by
the token after it: an old-style identifier list when a named declarator's `(` is followed by an `IDENTIFIER`,
else a parameter list; the adapter brackets the same (`CLrNest.IDLIST` or `CLrNest.PARAMS`). An identifier list is an
expression bracket: its tokens take the expression path, which hands each word by the scope table, its `)` is left open
and the grammar's `ndirect ( idlist )` action closes it (`c_lr_idlist_close`, consistent state after the `)`); a typedef name or any other token where a name is due has no action, and
`on_error` words it as the RD parser does (`a parameter name`, `ARCHITECTURE_GRAMMAR.md#c-lr-errors`). A parameter list's prototype scope and nesting level are the
grammar's `popen` - empty, after the `(`, absent before `)` - run with the list's first token held,
refusing past the bound at that token as the RD parser does. A list that ran it is closed by its function
declarator's action (`c_lr_function`, in the consistent state after the `)`), an empty `()` by its `fopen )`,
`xopen )` or `eopen )` action (`c_lr_list_close`); a parameter's or a type name's group
by its `D_PAREN` action (`c_lr_group`) the same way; a parameter after a `,` is begun by the `pcomma ::= COMMA`
action (`c_lr_param_next`), reduced before that parameter's first token is scanned. These
choices add no conflict.

A name is bound where `declaration` binds it, right after its init-declarator: the `decl_head`
action (`c_lr_init_declarator`) binds it as a typedef name under `typedef` - the flag `dspecs`, a
declaration's specifier list, pushes on `CLrLexer.decl_specs` from the list's storage set and the
declaration's reduce pops - else as an ordinary identifier, and a parameter's action binds its name
in the prototype scope. Each runs before the
next identifier is scanned: the token held when they reduce is a `,`, `;`, `=`, `)` or `{` - or, at an
old-style definition's `decl_head`, the declaration list's first token, which may be a typedef name or a
specifier keyword. That binding is the function's own name, made only when the scope binds the name as no
other kind (`c_old_style_bind`; the redefinition is raised after the list, `c_old_style_redefinition`), so a
typedef name held there keeps its class and no held token needs the `reclassify` hook. The function declarator's action keeps
the prototype scope's bindings in `prototype_bindings` and closes the scope as `parameters` does
(`c_lr_close_params`, `D_FUNCTION`'s `c` and `d`); its state after `)` is consistent, so the
default reduction closes the scope before the token after `)` is scanned. The `decl_head` action
makes `declaration`'s checks: a function declarator followed by `{` as the first declarator is a
nested function definition refused at the `{` (the `{` is the reduction's lookahead) outside an
external declaration, a definition's body inside one (`ARCHITECTURE_GRAMMAR_UNITS.md#c-lr-definitions`),
any other declarator before `{` `expected ';'`; an identifier list is clang's error at its first name; `on_error` gives that error for the
identifier list when a token after the declarator is refused before the reduction - unless a `)` is expected there (the
list or a group around it still open, the end of input too): that is clang's missing `)`. The array
checks are `array_context`'s: a declaration's at its declarator (`dtor`), a parameter's at its
parameter (`c_lr_param_array_context`).

Every error is raised through `c_lr_failure`, the RD parser's `failure`: `failed_at` is the token
the RD cursor stands at - the refused lookahead, the end of input when the scan met it
(`CLrLexer.at_end`), an identifier list's first name for its error (`c_lr_error_token`) - and
`cut` the constructs complete before it, which `c_parse_prefix` reads. On an error the RD parser
still binds the name of the parameter it was reading and keeps each open prototype scope's
bindings as it unwinds - observable in `prototype_bindings`; the name actions of `pdirect` and `qdirect`
(`c_lr_param_named`) hold that name on the parameter list's bracket (`CLrBracket.name`, cleared by the
parameter's action, `c_lr_param_bound`), with whether the parameter's specifiers held a type specifier then
(`name_typed`, read off `list_set` before a type name in the declarator's suffix makes the grammar's list its own),
which decides the implicit-int error at a token refused after the declarator; and the entry closes the
open scopes innermost first the same way (`c_lr_close_scopes`) - a statement expression's block and statements inside
a parameter list before the list's own scope, unkept.

`typeof` and `_Alignas` among the specifiers are their own terminals; the adapter hands the `(` after
one on as itself, on the keyword before it alone: past the specifiers the declarator path hands the same `(` on. The unit productions `tof_kw ::= TYPEOF`, `record_kw ::= STRUCT | UNION` and
`enum_kw ::= ENUM` (each reduced in the consistent state right after the keyword) and `atomic_open` (after its `(`)
run `c_lr_typed_spec` with every specifier before the keyword reduced: the RD parser's `with_specifier` check at the
keyword against the grammar's set (`list_set`), then the bracket's `typed` mark, and for a tag the tag state
`tag_token` reads. The grammar's `tof_open` / `alignas_open` / `atomic_open` (`KEYWORD LPAREN`,
reduced in the consistent state after the `(`, `c_lr_spec_paren`) open a type name's bracket (`CLrNest.SIZE_TYPE`, the type name read as in
`sizeof`) when one starts after it, else an expression's - `expr` in an assignment slot for
`typeof`, `cond` in a constant slot for `_Alignas`, as `typeof_or_alignas` reads `c_expression` and
`c_constant_expression` - and its `)` closes it back into the specifiers. `_Atomic(` is the type
specifier `_Atomic ( type-name )` (C11 6.7.2.4, `SPEC_ATOMIC_TYPE`): its `(` always opens a type
name's bracket, and two precedence lines put `LPAREN` above `ATOMIC`, so `_Atomic` before `(` is
never the qualifier, as clang reads it. A `pack` pragma annotation where a specifier may stand is
passed by (`pass_packs`, the RD parser's `pass_pragmas` in `specifiers`): the declaration or
parameter then starts at it (`c_lr_pack_start`), and no `__extension__`, `_Static_assert` or empty
parameter list follows it. Any other annotation is a bad byte. A bad byte where the `;` is expected
is `take_semi`'s error at the missing token's place (`c_lr_semi_error`). An `#embed` byte list that
starts an initializer item is one `EMBED` terminal holding its items, read as `embed_items` reads it
(`embed_token`), in no nesting level.

## Tag specifiers {#c-lr-tags}

A tag specifier's keyword among the specifiers marks the bracket (`CLrBracket.tag`); its next
tokens are read by `tag_token` as `tag_specifier` reads them: attributes right after the keyword and
after the body are `TAG_ATTRIBUTE` (their own terminal, so the grammar never weighs them against a
specifier's `ATTRIBUTE`), any identifier after the keyword is the tag (`IDENTIFIER` or `TYPEDEF_NAME`
by the scope table, `record_named` / `enum_named` taking either), a `{` is the body's - its level and its bracket opened by the grammar's `record_open` / `enum_open`
action (`c_lr_body_open`) in the consistent state right after the `{`, before the body's first token is scanned - and
its errors - neither tag nor body, an anonymous
record before a bad byte, a bad byte after the body - stand at the RD parser's places. Any other
token ends the specifier and is read as the next specifier. An enum body (`CLrNest.ENUM_BODY`) is an
expression bracket: its tokens take the expression path, which hands an identifier where an enumerator is due
(`item_due`) as `IDENTIFIER` whatever the table binds it as, and reads an attribute whole (`enum_attribute`);
the `=` opens the value's slot as any assignment operator does (its first token's level is a constant
expression's too), and the `enum_body` actions pop the bracket (`c_lr_enum_close`) after the `}`,
which the closer leaves open so a refused `}` is still the body's; `c_lr_on_error` words the RD parser's
enumerator errors from the expected set under that bracket (`an enumerator`, and clang's texts at a bad byte
after a name or a value); the end of a prefix where an enumerator is due is that error, not a closer. The
enumerator's action binds the name
after its value is read (`c_lr_enumerator`), before the token after `,` is scanned, so the name is
ordinary from the next enumerator on and not inside its own value. A record body
(`CLrNest.MEMBERS`, `members_token`) takes `}`, a `;` alone, passes `pack` and `align=`
annotations, refuses the other pragmas at the token, and opens a declaration bracket marked
`member` for each member declaration: specifiers as a type name's (no storage class), named
declarators with no initializer or asm label, a `:` width in a constant slot (alone for an unnamed
bit-field), attributes, and the RD parser's member wording at each error. Member declarators bind
nothing; the body saves and restores the outer declaration's `decl_index` and `idlist_at`. A `}`
right after a member's declarators ends the member and the body (`declaration_ended`), and the
grammar's `last_member` reads that member, as clang takes the last member's missing `;` with a
warning; the forms add no conflict.

## Attributes in a declaration {#c-lr-attributes}

An `__attribute__((...))` is one token to the grammar: the lexer adapter reads it whole where a
declaration's bracket is on top (`attribute_token`), as the RD parser's `attribute` reads it - the
tokens to the `)` that balances its first `(` in one `ATTRIBUTE` node, the argument of each
`aligned` and `vector_size` read into `attribute_values` as `c_assignment` reads them, and an
attribute that holds a bad byte or is not closed read by `attribute_list` to clang's first error.
Where it stands
decides its terminal, so the grammar has no conflict for it: among the specifiers it is `ATTRIBUTE`
and a `spec`; right after a declarator's `*` or a pointer qualifier, or after such an attribute,
`PTR_ATTRIBUTE`, one of the pointer's qualifiers; elsewhere `ATTRIBUTE` in an `attrs` run - after a
declarator and its asm label (`decl_head`, the init-declarator's `d`), before a declarator after
the first (`init_decls`, ahead of those after it, as `init_declarator`'s `before`), after a
nested declarator's `(` (`D_PAREN`'s `b`) and after a parameter's declarator (`PARAM`'s `c`).
A parameter's name binds after the attributes after its declarator, as clang binds it: their
arguments are read where the lexer reads the attribute, and the parameter's action binds the name,
so an argument naming the parameter reads the outer binding.
A token no family after a parameter's `(` takes is handed on as `due_refused` gives it, the bracket left undecided
for `c_lr_on_error` to read. A
declaration of attributes alone ends at its `;`, as any list with no type specifier does. An attribute's assignment-expression arguments are read by the LR grammar itself,
through `c_lr_assignment_at`: `c_grammar.das` sets it at module init to a second LR parser that
takes the RD parser's state over by move for the argument and hands it back, so the argument sees
the bindings the declaration made so far, as `c_assignment` does. A type-argument attribute's
argument goes the same way through `c_lr_type_name_at` to `c_lr_type_name`
(`ARCHITECTURE_GRAMMAR.md#c-lr-types`).
