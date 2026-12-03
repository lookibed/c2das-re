/* a null pointer constant of a known pointee type as the operand of a pointer sum, difference,
   relation and index: each takes the constant's own C type, as native does */
#include <stdio.h>
#include <stddef.h>

struct S {
    int a;
    double b;
    char c[3];
    long f;
};

static int n = 3;

int main(void) {
    long a = (long) ((int *) 0 + 1);
    printf("%ld\n", a);
    printf("%ld\n", (long) ((char *) ((double *) 0 + 1) - (char *) 0));
    printf("%ld\n", (long) ((char *) ((struct S *) 0 + 1) - (char *) 0));
    printf("%zu\n", (size_t) &((struct S *) 0)->f);
    printf("%zu\n", (size_t) &((struct S *) 0)->c[2]);
    printf("%ld\n", (long) ((int *) 0 + n));
    printf("%ld\n", (long) (n + (short *) 0));
    printf("%ld\n", (long) ((int *) 0 - -n));
    int arr[4];
    int *p = arr + 2;
    printf("%d\n", (int) (p - (int *) 0 == (long) p / (long) sizeof(int)));
    printf("%d %d\n", (int *) 0 + 1 > (int *) 0, (int *) 0 < p);
    printf("%d\n", (int *) 0 + 1 == (int *) 0);
    printf("%ld\n", (long) &((short *) 0)[5]);
    printf("%ld\n", (long) &((struct S *) 0)[2]);
    printf("%ld\n", (long) ((struct S *) 0 + 2));
    printf("%ld\n", (long) ((char *) 0 + 5));
    printf("%ld\n", (long) &*((int *) 0 + 2));
    return 0;
}
