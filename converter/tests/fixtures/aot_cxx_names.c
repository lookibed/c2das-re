/* C names daslang's AOT context code spells unqualified in the namespace of the program's records and
   enums (converter/ARCHITECTURE_EMITTER.md): a record, a typedef'd record and an enum of such a name, beside
   a function, a global and an enumerator of the same names and an ordinary record that keep theirs */
#include <stdio.h>

struct pair { int a; int b; };
struct vector { struct pair items[2]; int n; };
typedef struct { int depth; } Context;
enum TArray { T_ONE = 1, T_TWO };
enum side { make_shared, vec4f };
struct ordinary { int v; };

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
    return 0;
}
