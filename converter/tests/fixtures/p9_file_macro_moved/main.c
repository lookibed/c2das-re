#include <stdio.h>
#include "inc/check.h"
int util_step(int k);
int util_sum(void);
int main_counter(int k) { CHECK(k < 100); return util_step(k); }
struct pair { struct { int a; int b; } in; union { int i; float f; } u; };
typedef struct { int x; struct { short s; } inner; } point;
int main(void) {
    struct pair p = {{1, 2}, {3}};
    point q = {4, {5}};
    CHECK(p.in.a == 1);
    printf("%s %s %d %d %d %d\n", __FILE__, FORCED_FILE, header_name_len(), main_counter(0), util_sum(), p.in.b + p.u.i + q.x + q.inner.s);
    return 0;
}
