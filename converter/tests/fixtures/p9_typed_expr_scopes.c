/* One expression text an included file spells in several functions and blocks, under a typedef
   `T` each scope gives its own meaning (a macro's argument spelled twice too), is typed by its own scope: libclang's walk and the dump
   number it apart by the statements and declarations enclosing it. clang's semantic form holds
   a range designator's one node twice and leaves an overridden initializer out, where libclang's
   syntactic walk numbers each once. Converted output must match the native build of this file. */
#include <stdio.h>
typedef int T;
static char buf[64];
struct P { long x, y; };
struct Q { struct P s; long z; };
long h(void) {
    long r = 0;
    { typedef T *T; r += (long)
#include "p9_typed_expr_scopes.def"
    ; }
    { typedef char T; r = r * 100 + (long)
#include "p9_typed_expr_scopes.def"
    ; }
    return r;
}
void k(void) {
    typedef short T;
    struct P v = { 1, 2 };
    struct Q q = { .s = v, .z =
#include "p9_typed_expr_scopes.def"
    };
    long c = __builtin_choose_expr(1,
#include "p9_typed_expr_scopes.def"
    , 0L);
    long c0 = __builtin_choose_expr(0, 0L,
#include "p9_typed_expr_scopes.def"
    );
    long z = sizeof(
#include "p9_typed_expr_scopes.def"
    );
    long a[3] = { [0 ... 2] =
#include "p9_typed_expr_scopes.def"
    , [1] = 7 };
    long b[4] = { [1] =
#include "p9_typed_expr_scopes.def"
    };
    __typeof__(({ long u =
#include "p9_typed_expr_scopes.def"
    ; u; })) t =
#include "p9_typed_expr_scopes.def"
    ;
    long cc = 5;
    cc += (long)
#include "p9_typed_expr_scopes.def"
    ;
    printf("%ld %ld %ld %ld %ld %ld %ld %ld %ld %ld %ld %ld\n", q.z, q.s.y, c, c0, z, a[0], a[1], a[2], b[0], b[1], t, cc);
}
long m(void) {
    typedef long T;
    struct Q q2 = { .s.x = 3, .s =
#include "p9_typed_expr_scopes.def"
    ? (struct P){ 4, 5 } : (struct P){ 6, 7 } };
    return q2.s.x * 10 + q2.s.y;
}
long f3(void) {
    long a[2] = { [0 ... 1] =
#include "p9_typed_expr_scopes.def"
    };
    return a[0] * 100 + a[1];
}
long g3(void) {
    typedef T *T;
    long b[2] = { [0] =
#include "p9_typed_expr_scopes.def"
    , [0] = 9, [1] =
#include "p9_typed_expr_scopes.def"
    };
    return b[0] * 1000 + b[1] * 100 + (long)
#include "p9_typed_expr_scopes.def"
    ;
}
long h2(void) {
    long r = 0;
    { typedef T *T; long b[1] = { [0] =
#include "p9_typed_expr_scopes.def"
    , [0] = 9 }; r = b[0] + (long)
#include "p9_typed_expr_scopes.def"
    ; }
    { typedef char T; r = r * 100 + (long)
#include "p9_typed_expr_scopes.def"
    ; }
    return r;
}
#define W ((char *) ((T *) buf + 1) - buf)
#define TWICE(s) { s typedef char T; s }
long tw(void) {
    long r = 0;
    TWICE(r = r * 1000 + (long[2]){ [0 ... 1] = W }[1] * 10 + (long) W;)
    return r;
}
int main(void) {
    printf("%ld %ld %ld\n", f3(), g3(), h());
    printf("%ld %ld\n", h2(), tw());
    k();
    printf("%ld\n", m());
    return 0;
}
