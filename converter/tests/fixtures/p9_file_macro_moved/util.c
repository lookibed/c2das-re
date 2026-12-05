#include <stdio.h>
#include "inc/check.h"
int main_counter(int k);
void check_fail(const char *file, int line, const char *what) {
    printf("%s:%d: %s\n", file, line, what);
}
int util_step(int k) {
    CHECK(k >= 0);
    return k > 3 ? k : main_counter(k + 1);
}
struct util_rec { struct { int lo; int hi; } span; union { int i; unsigned u; } v; };
int util_sum(void) {
    struct util_rec r = {{1, 2}, {3}};
    return r.span.lo + r.span.hi + r.v.i;
}
