#include <stdio.h>
#include "inc/check.h"
void check_fail(const char *file, int line, const char *what) {
    printf("%s:%d: %s\n", file, line, what);
}
struct pair { struct { int a; int b; } in; union { int i; float f; } u; };
typedef struct { int x; struct { short s; } inner; } point;
int main(void) {
    struct pair p = {{1, 2}, {3}};
    point q = {4, {5}};
    CHECK(p.in.a == 1);
    printf("%s %s %d %d\n", __FILE__, FORCED_FILE, header_name_len(), p.in.b + p.u.i + q.x + q.inner.s);
    return 0;
}
