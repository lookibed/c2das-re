#include <stdio.h>

/* Under `--first-member reinterpret` the address of a subscripted record's first member is the
   pointer sum reinterpreted: its operands run in C's order, the index first when the source
   writes it first */
struct T { int first; int second; };
static struct T ts[3] = { { 1, 2 }, { 3, 4 }, { 5, 6 } };
static int i1(void) { printf("i1 "); return 1; }
static struct T *tp(void) { printf("tp "); return ts; }

int main(void) {
    int *f = &i1()[tp()].first;
    printf("| rev-first %d\n", *f);
    f = &tp()[i1()].first;
    printf("| first %d\n", *f);
    return 0;
}
