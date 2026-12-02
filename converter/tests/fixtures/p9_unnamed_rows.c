/* An unnamed record under a declarator clang spells around the record's location: the decay of
   an array of its rows (`struct (unnamed at f:l:c) (*)[2]`), a union's alike, a pointer to a
   pointer to one, and a function whose parameter has the decayed type. Each is the one complete
   record. Converted output must match the native build of this file. */
#include <stdio.h>

struct {
    int a;
} m[3][2];

union {
    int i;
    char c[4];
} u[3][2];

struct {
    int a;
} s, *ps = &s, **pps = &ps;

static int pick(__typeof__(m) p, int k) {
    return p[k][1].a;
}

int main(void) {
    struct {
        int f[3];
        double x[1][2];
    } tp[4][2];
    m[2][1].a = 6;
    u[1][1].i = 5;
    (**pps).a = 3;
    tp[1][1].f[0] = 7;
    printf("%d %d %d %d\n", (int) sizeof(tp + 1), (int) sizeof(*(tp + 1)), (int) sizeof(u + 1), (int) sizeof(*(u + 1)));
    printf("%d %d %d %d\n", pick(m, 2), (*(u + 1))[1].i, (*pps)->a, (*(tp + 1))[1].f[0]);
    return 0;
}
