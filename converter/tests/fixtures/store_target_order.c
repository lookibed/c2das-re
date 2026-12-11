#include <stdio.h>
#include <stdlib.h>

/* A store whose target reads a global the right side changes: clang evaluates a scalar store's right
   side first (`a[g] = setg()` stores to a[3]), through a bit-field setter, a volatile store and a
   marshal-only record's field writer alike, and a record store's target first (`sa[g] = (setg(), s9)`
   stores to sa[0]), reading the stored record back through that target. A store whose target reads a
   local the call cannot change holds nothing */
int g, a[4];
struct B { unsigned bf : 5; unsigned c : 3; } bb[4];
volatile int va[4];
typedef struct { char c; int x; } __attribute__((packed)) pk_t;
pk_t *pk;
struct S { int x, y; } sa[4], s9 = { 9, 9 };
static int setg(void) { g = 3; return 5; }
static struct S setgs(void) { g = 3; struct S s = { 8, 8 }; return s; }
static struct S *setgp(void) { g = 3; return &s9; }
static void clr(void) {
    for (int j = 0; j < 4; j++) {
        a[j] = 0;
        va[j] = 0;
        bb[j].c = 0;
        pk[j].x = 0;
        sa[j].x = 0;
        sa[j].y = 0;
    }
    g = 0;
}

int main(void) {
    pk = calloc(4, sizeof(pk_t));
    int v;
    clr(); a[g] = setg(); printf("stmt %d %d\n", a[0], a[3]);
    clr(); v = (a[g] = setg()); printf("val %d %d %d\n", a[0], a[3], v);
    clr(); v = (a[g] += setg()); printf("op %d %d %d\n", a[0], a[3], v);
    clr(); bb[g].c = setg(); printf("bf %u %u\n", bb[0].c, bb[3].c);
    clr(); v = (bb[g].c = setg()); printf("bf-val %u %u %d\n", bb[0].c, bb[3].c, v);
    clr(); bb[g].c += setg(); printf("bf-op %u %u\n", bb[0].c, bb[3].c);
    clr(); va[g] = setg(); printf("vol %d %d\n", va[0], va[3]);
    clr(); v = (va[g] = setg()); printf("vol-val %d %d %d\n", va[0], va[3], v);
    clr(); va[g] += setg(); printf("vol-op %d %d\n", va[0], va[3]);
    clr(); pk[g].x = setg(); printf("packed %d %d\n", pk[0].x, pk[3].x);
    clr(); sa[g] = setgs(); printf("rec %d %d\n", sa[0].x, sa[3].x);
    clr(); sa[g] = (setg(), s9); printf("rec-comma %d %d\n", sa[0].x, sa[3].x);
    clr(); sa[g] = *setgp(); printf("rec-deref %d %d\n", sa[0].x, sa[3].x);
    clr(); struct S t = sa[g] = setgs(); printf("rec-chain %d %d %d\n", sa[0].x, sa[3].x, t.x);
    clr(); int *la = a; int k = 1; la[k] = setg(); printf("local %d %d\n", a[1], a[3]);
    free(pk);
    return 0;
}
