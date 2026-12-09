#include <stdio.h>
#include <stddef.h>
/* the offset idiom by difference: `(char *)&((T *)0)->f - (char *)0`, in a static initializer
   (clang folds it) and in a function, of a member array's element and a nested member, between two
   members, and between two elements in elements of the pointee */
struct in { int x; double y; };
struct S { int a; char b; double f; int arr[4]; struct in nest; };
static long by_null = (char *)&((struct S *)0)->f - (char *)0;
static long by_member = (char *)&((struct S *)0)->f - (char *)&((struct S *)0)->a;
int main(void) {
    long f = (char *)&((struct S *)0)->f - (char *)0;
    long e = (char *)&((struct S *)0)->arr[2] - (char *)0;
    long n = (char *)&((struct S *)0)->nest.y - (char *)0;
    long g = (char *)&((struct S *)0)->arr[3] - (char *)&((struct S *)0)->b;
    long k = &((struct S *)0)->arr[3] - &((struct S *)0)->arr[1];
    printf("%ld %ld %ld %ld %ld %ld %ld %d\n", by_null, by_member, f, e, n, g, k, (int)offsetof(struct S, nest));
    return 0;
}
