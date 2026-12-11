# converter Architecture - the emitter's member addresses and one past an array's end

Companion to `ARCHITECTURE.md` in this folder, continuing section 4 of `ARCHITECTURE_EMITTER.md`
beside `ARCHITECTURE_EMITTER_AGGREGATES.md`: how the address of a parameter, of a member at offset 0,
of a pointer's element and one past an array's end are spelled.

### The address of a parameter {#parameter-address}

A scalar, pointer or function-value parameter whose address the body takes (`&a`, under casts) is
copied on entry in both parameter write modes, as a record is: `a_in` the parameter, `var a = a_in`
the body's first statement, under the free-name rule of section 4 of `ARCHITECTURE_EMITTER.md`.
The parameter's `var`, when it has one, moves to the copy; the rest of the function's text,
`[c_function]` included, is the same. Compiled, the same text differs in one way: a
`reinterpret<T?>(addr(a))` whose type is exactly the address of the local `a` is an identity cast,
which daslang's type inference replaces by its operand, where the same cast of a parameter's address
stays (the readability record's `reinterpret` count reads the compiled program).
C's parameter is a local object, so the copy changes nothing C can observe. It is a TEMPORARY
workaround for lookibed/daScript#99 (GaijinEntertainment/daScript#4971), removed when that issue is fixed: daslang d1a56bff29's
interpreter reads `int64(intptr(addr(a)))` of an argument as the argument's value, not its
address (`SimNode_GetArgumentRef` answers the cast's typed read with the slot's contents), while
`addr` of a local reads right; gcc-torture pr38051 dies by SIGSEGV through that value. The JIT, `-exe` and AOT read the address either way. Queue row 188 drops the copy once
daslang#99 is fixed and repinned (`converter/tests/test_param_address.das`).

### The address of a member at offset 0 {#first-member-address}

The address of a member, `&p->f`, is `addr(p.f)`, and an array member's decay `addr(p.a[0])`. Under
the `first_member` option `reinterpret` (`--first-member reinterpret` or the sidecar's
`"first_member": "reinterpret"`; `addr`, the default, is the idiomatic form) a member at clang's
offset 0 is its record's pointer reinterpreted to the result's type, which the interpreter runs
without the field access and the `addr`: `reinterpret<TValue?>(base + a)` for `&(base + a)->val`,
`reinterpret<int?>(p)` for `&p->a.b` when `a` and `b` both sit at offset 0, for `&(*p).a.b` and
for the decay of `p->cells`, and `reinterpret<Inner?>(p + i)` for `&p[i].a`. Every union member sits
at offset 0. A pointer `BitCast` under the record's pointer falls away, `reinterpret<Table?>(o)`
for `&((union GCUnion *) o)->h`, and a pointer that already has the result's das type is itself
(`ip` for `&((union Cell *) ip)->i` of an `int *ip`). A `const` or volatile member takes the pointer
type das spells for it, the qualifier dropped as everywhere. The option keeps `addr(...)` for a
member at another offset, for a chain that ends at a record held by value (`&s.a`, `&arr[i].a`),
for a member of a marshal-only record and for one of a marshal-only type; C takes no bitfield's
address. The readability criteria count each such `reinterpret` as noise, which is why it is
opt-in (`converter/tests/fixtures/p7_first_member.c`).

### The address of a pointer's element {#pointer-element-address}

`&p[i]` of a data pointer is the sum `p + i` (`pointer_index_address`), not `addr(p[i])`. C
evaluates neither the `*` that `p[i]` implies nor the `&` (C11 6.5.3.2p3): the address reads no
element, so `&p[0]` of a null `p` is null, as clang's build computes it. das's pointer index under
`addr` is an access the JIT and `-exe` null-check (`docs/probe-findings.md` F100), where the
interpreter and AOT do not, so `addr(p[i])` of a null `p` panics on two tiers where the C program
runs (gcc-torture pr15296). `&*E` is `E` itself for any operand: a pointer, a call (evaluated
once), a cast, a stepped pointer (`&*p++` steps once), `*pp` of `&**pp`, a function pointer (the
function's value), an array's decay (`&*a` is `addr(a[0])`) and a pointer sum, so `&*p` of a null `p`
is null where `addr(*p)` panics on every tier (`converter/tests/fixtures/address_of_deref.c`). The
base of `&p[i]` is any pointer rvalue: a pointer to a scalar, a record, a
pointer or a function value, a row of a pointer table (`pp[1] + 2` for `&pp[1][2]`) and an `int a[]`
parameter, which C makes a pointer; the index any integer, negative included, spelled as
`index_value` spells a subscript. An array's element (the base an `ArrayToPointerDecay`, a string
literal's included) keeps `addr(a[i])`, whose range check stands for C's undefined behaviour past
the end, and one past it takes the next section's forms; an element of a marshal-only record's byte
pointer is its scaled bytes (`marshal_element_address`), which run first
(`converter/tests/test_pointer_index_address.das`). An array a pointer points at, `*p` or `p[j]` of
`int (*p)[4]`, is not an array object: its element's address and its decay are arithmetic on the
pointer, `reinterpret<int?>(p) + i` for `&(*p)[i]`, `reinterpret<int?>(p + j) + i` for `&p[j][i]`,
`reinterpret<int?>(p)` for `int *q = *p` (`pointed_array_decay`), so a null `p` gives the offset as
clang's build does, where `addr((*p)[0])` panics (`converter/tests/fixtures/pointed_array_address.c`);
reading an element keeps das's index. The interpreter evaluates the operands of a das pointer sum or
difference right first, the JIT, `-exe` and AOT left first, and C's `n + p` is das's `p + n`, so
neither tier keeps C's order by itself: when one of C's operands has an effect (a call, `va_arg`,
an assignment, a step, a comma, a volatile read) and the other is not a constant, an array's or a
function's address, or a local or parameter whose address the function never takes and the first
does not assign, C's left operand is held in a temporary ahead (`left_first`). `&p[step()]`,
`base() + k`, `k + base()` and `&base()[idx()]` run left first on every tier, as clang runs them,
and `lp + step()` of such a local `lp` keeps its spelling (`converter/tests/fixtures/pointer_operand_order.c`).
A held operand, like any statement a later operand hoists (a step, an assignment, a call the
emitter spells as a statement), runs ahead of the whole statement, so an earlier operand whose
order against it shows is held too, in a temporary placed where that operand finished, in C's
order (`held_before`), at these sites: a call's arguments and the callee of a call through a
pointer (`fp(...)`, `(*fp)(...)`, `s.fp(...)`, `tab[i](...)`), a binary operator's operands, a
pointer subscript's base against its index (`p[i]` read, stored, compound-stored), and the left
operand of a dereferenced sum `*(p + i)` or `*(i + p)`, spelled in C's order. An array object's
subscript keeps its spelling: its address does not change. The order shows by the same test,
except that an operand whose every effect assigns or steps such an unaddressed local or calls a pure helper
shows only against an operand naming one of those locals (`hoist_ordered`): `show2(step(), &p[step()])`
is `let _t1 = step()`, `var _t0 = p`, `show2(_t1, _t0 + step())`, `sum2(g(), k++)` of a global `k`
runs `g()` before the step, and `__builtin_add_overflow(a, ++n, &a)` of a local `n` keeps `a` in
place, as an inlined `clamp(k) + clamp(k + 20)` keeps `clamp(k)`. Only under the sidecar's
`strict_aliasing: true`, at the subscript and sum sites, an operand with no effect also stays in
place when every effect of the other assigns or steps an object outside a union whose alias class
no object the operand loads shares (C11 6.5p7, `typed_apart`, the classes of
`ARCHITECTURE_EMITTER_LOOPS.md`, the option of `ARCHITECTURE_TIERS.md` section 9): `B->b[B->n++] = c`
keeps `B->b` there and holds it by default. A string literal, `offsetof`, an object's address and a record value
stay in place, and nothing is held where no later operand hoists
(`converter/tests/fixtures/pointer_operand_contexts.c`).
A reversed subscript `i[p]` reaches the emitter as `p[i]` with the index node's `i_first` set
(`ARCHITECTURE.md` section 2), and the index is C's left operand: it is spelled ahead of the base and
held in a temporary when the order shows (`index_first`), read, stored, its address or its row's decay
taken, and pinned ahead of the base for a compound store or a step (`pin_first`), so `&idx()[base()]`,
`idx()[base()] = 9` and `step()[p] += 100` run as clang runs them (`converter/tests/fixtures/pointer_subscript_order.c`).
A subscript of a marshal-only record's byte pointer is the byte sum `p + i * size`, whose operands
the tiers order as any pointer sum's: C's left operand, the base or the index written first, is held
ahead when the order shows (`marshal_site`, `converter/tests/fixtures/pointer_subscript_marshal.c`),
and so are the sums of an array's place one past its end (`one_past_end_address`), of a marshal
record's array field element (`marshal_element_address`) and of a first member under `first_member`
`reinterpret` (`first_member_address`). A scalar store or compound store runs its right side first, as clang does,
and a record store its target's operands first (`hold_right`). The operands are what the target reads
or steps to find its object (a pointer, an index, an array object's own operands), never the target
variable itself, which das reads after the right side. When the right side acts and an operand's order
against it shows (`store_order_shows`: the right side's effects may change the operand, or the
operand's effects what the right side reads; a never-addressed local's read, step or assignment and two
loads of one volatile object do not show; in a `[c_macro]` def an argument's copy is the site's argument
as written, judged per site), a scalar store holds its right side in a temporary ahead of
the target's pins and hoists, through a bit-field setter, a volatile store and a marshal field writer
alike, and a record store pins that operand ahead of the right side's hoists, the stored record read
back through the pin (`converter/tests/fixtures/pointer_subscript_store.c`,
`converter/tests/fixtures/store_target_order.c`, `store_record_cond.c`). A subscript of msvc's
`va_list`, the variadic cursor here, is refused by name.
A `return` of a pointer sum (`p + n`, `&p[i]`, the decay of
`p[j]` of a pointer to an array) returns a variable holding it: a TEMPORARY workaround for
lookibed/daScript#64, removed when that issue is fixed: daslang's interpreter runs a body that is one
`return` as a fast call whose caller reads the returned expression's node directly, and the pointer
sum's extern throws "typed eval on wrong extern return kind, i_das_ptr_add" when the caller reads the
pointer as an integer (`(uintptr_t)f(a)`); a variable gives the body a frame
(`converter/tests/fixtures/pointer_sum_order.c`).

### One past an array's end

C may form `&a[N]`, the address one past the end of `T a[N]`, and das range-checks
`addr(a[N])` (`docs/probe-findings.md` F45), so `&a[k]` of an array takes one of three forms. A
constant index is folded: at the length it is `addr(a[0]) + N` (an enumerator keeps its name,
`addr(a[0]) + int(E.X)`), below or past it `addr(a[k])`, whose range check stands for C's
undefined behaviour past the end. A constant is a decimal literal within `int64` or an
enumerator, under integer casts that each hold its value; a `_Bool` cast holds none, since it
makes any nonzero value 1. A plain load (a variable or a field under casts, read without a
volatile access, never a bitfield or a union member, which read through an accessor call) into
an array without effects is, under the `past_end` option `inline` (`--past-end inline` or the
sidecar's `"past_end": "inline"`), `k == N ? addr(a[0]) + N : addr(a[k])`: das's own range
check on every index but the length, with no call per access (`end_index` was 12.6% of binjgb's
interpreter profile), the length typed as the index (`4u`, `4l`, `4ul`). By default (`call`), and
for any other index, which that form would spell or evaluate twice, it is `addr(a[0]) +
end_index(k, N)` (`c_runtime/c_bounds`, an unsigned compare against `N` that panics in das's
range-check wording): the conditional spells the index, the array and the length twice, and the
readability capture counts the repeated length (`literal_named` +59 over its inputs).
