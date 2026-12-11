/* C names daslang's AOT context code spells unqualified in the namespace of the program's records and
   enums (converter/ARCHITECTURE_EMITTER.md): a record, a typedef'd record and an enum of such a name, beside
   a function, a global and an enumerator of the same names and an ordinary record that keep theirs;
   a record named like a das type's C++ spelling beside its feature (`TDim` with an array field, `Func`
   with a function-pointer field), like a module (`printf`, `llvm_env` beside a volatile, which requires c_volatile and through it
   daslib's tune and dasLLVM's llvm_env), like the file's own AOT context (`ctx_aot_cxx_names`) or like a das annotation (`init`, `hint`,
   `variadic`) */
#include <stdio.h>

struct pair { int a; int b; };
struct vector { struct pair items[2]; int n; };
typedef struct { int depth; } Context;
enum TArray { T_ONE = 1, T_TWO };
enum side { make_shared, vec4f };
struct ordinary { int v; };
struct TDim { int cells[3]; };
struct Func { int (*apply)(int); };
struct printf { int width; };
struct init { int v; };
struct hint { int v; };
struct variadic { int v; };
struct llvm_env { int a; int b; };
struct ctx_aot_cxx_names { int a; };
struct holder { struct ordinary o; struct ctx_aot_cxx_names c; };

static int triple(int x) { return 3 * x; }

int SimFunction = 40;

int NameLookup(struct vector *v) {
    int sum = 0;
    for (int i = 0; i < v->n; i++)
        sum += v->items[i].a * v->items[i].b;
    return sum;
}

int main(void) {
    struct vector v = {{{1, 2}, {3, 4}}, 2};
    Context c = {5};
    enum TArray t = T_TWO;
    enum side s = vec4f;
    struct ordinary o = {9};
    SimFunction += c.depth;
    printf("%d %d %d\n", v.items[1].a, v.n, NameLookup(&v));
    printf("%d %d %d %d %d\n", c.depth, (int)t, (int)s, o.v, SimFunction);
    struct TDim d = {{4, 5, 6}};
    struct Func f = {triple};
    struct printf w = {7};
    struct init i = {8};
    struct hint h = {9};
    struct variadic va = {10};
    printf("%d %d %d %d %d %d\n", d.cells[2], f.apply(4), w.width, i.v, h.v, va.v);
    volatile int vol = 11;
    struct llvm_env le = {vol, 12};
    struct holder ho = {{13}, {14}};
    printf("%d %d %d %d\n", le.a, le.b, ho.o.v, ho.c.a);
    return 0;
}
