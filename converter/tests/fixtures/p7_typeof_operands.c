/* a `typeof` in a declaration, a typedef and the type operand of `sizeof`, `_Alignof` and `va_arg`, in
   two functions where its operand names two types, under a declarator and in a macro */
#include <stdio.h>
#include <stdarg.h>
typedef short row_t;
#define P(e) (e)
#define SZ(e) ((int) sizeof(typeof(e)[2]))
static int sum(int n, ...) {
    va_list ap; va_start(ap, n);
    double x = 0;
    int t = 0;
    for (int i = 0; i < n; i++) t += (int) va_arg(ap, typeof(x));
    va_end(ap);
    return t;
}
static int f(void) {
    int arr[3] = { 1, 2, 3 };
    typeof(arr) *p = &arr;
    typedef typeof(arr) row;
    row r = { 4, 5, 6 };
    return (*p)[2] + r[1] + (int) sizeof(typeof(arr) *) + (int) sizeof(typeof(arr)[2]) + SZ(arr[0]);
}
static int g(void) {
    char arr[5] = { 7, 8, 9, 10, 11 };
    typeof(arr) *p = &arr;
    typedef typeof(arr) row;
    row r = { 1, 2, 3, 4, 5 };
    return (*p)[4] + r[3] + (int) sizeof(typeof(arr) *) + (int) sizeof(typeof(arr)[2]) + SZ(arr[0]) + (int) _Alignof(typeof(arr));
}
static int fn(int v) { return v + 1; }
static int f2(void) {
    int arr[3] = { 1, 2, 3 };
    return (int) sizeof(typeof(fn) *) + (int) sizeof(typeof(arr) (*)[4]) + arr[0];
}
static int g2(void) {
    double fn = 2.0;
    char arr[2] = { 5, 6 };
    return (int) sizeof(typeof(fn) *) + (int) sizeof(typeof(arr) *[4]) + (int) fn + arr[1];
}
int main(void) {
    printf("%d %d %d\n", f(), g(), sum(2, 1.5, 2.5));
    printf("%d %d %d\n", f2(), g2(), fn(1));
    int x = 3;
    double y = 1;
    printf("%d %d\n", (int) sizeof(typeof P(x)[2]), (int) sizeof(typeof P(y)[2]));
    printf("%d %d %d\n", (int) sizeof(typeof(int)[2]), (int) sizeof(typeof(row_t) *), (int) sizeof(typeof(x)[3]) + (int) _Alignof(typeof(double)));
    return 0;
}
