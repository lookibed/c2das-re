/* A label in a type a declaration, a cast, a compound literal, a `sizeof` or a `va_arg` spells (a
   `typeof`'s operand) is walked by libclang and left out of the JSON: the same label text there and
   in the body (an included file, a macro) keeps the body's labels their values. */
#include <stdio.h>
#include <stdarg.h>
#define K 1
#define L case K: r = K; break;
int f(int v, ...) {
    va_list ap;
    va_start(ap, v);
    typeof(({ int r = 0; switch (v) {
#include "p7_case_type_operands.def"
    } r; })) x = 0;
    long c = (typeof(({ int r = 0; switch (v) {
#include "p7_case_type_operands.def"
    } r; })))3;
    int s = sizeof(typeof(({ int r = 0; switch (v) {
#include "p7_case_type_operands.def"
    } r; })));
    int lit = (typeof(({ int r = 0; switch (v) {
#include "p7_case_type_operands.def"
    } r; }))){ 4 };
    int q = __builtin_va_arg(ap, typeof(({ int r = 0; switch (v) {
#include "p7_case_type_operands.def"
    } r; })));
    int m = va_arg(ap, typeof(({ int r = 0; switch (v) { L } r; })));
    va_end(ap);
    typedef typeof(({ int r = 0; switch (v) {
#include "p7_case_type_operands.def"
    } r; })) T;
    T tv = 5;
#undef K
#define K 2
    ({ int r = 0; switch (v) {
#include "p7_case_type_operands.def"
    } x = r; });
    ({ int r = 0; switch (v) { L } x += r; });
    return x * 1000 + (int)c + s + lit + q + m + tv;
}
int main(void) { printf("%d %d %d\n", f(2, 5, 6), f(1, 7, 8), f(0, 9, 10)); return 0; }
