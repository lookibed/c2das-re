#include <stdio.h>
#define N 4
#define SZ t(1)
static int r = 42;
static int x = 1;
static int g2 = 2;
static volatile int vv = 1;
static int t(int k) { r = r * 10 + k; return 1; }
static int h(void) { r += 101; return 1; }
static int g(int n) { r += n; return 1; }
static int cb(int *a) { return a[0]; }
static int show(const char *what) { printf("%s %d\n", what, r); r = 42; return 0; }
static int m01(int a[h()]) { return a[0]; }
static int m02f(int n, int a[n++]) { return n + a[0]; }
static int m02g(int n, int a[n = 7]) { return n + a[0]; }
static int m03f(int a[(t(1), 2)]) { return a[0]; }
static int m03g(int a[x ? t(2) : t(3)]) { return a[0]; }
static int m04(int n, int a[g(n)]) { return a[0]; }
static int m05f(int a[static t(1)]) { return a[0]; }
static int m05g(int a[const t(2)]) { return a[0]; }
static int m05k(int a[volatile restrict t(3)]) { return a[0]; }
static int m08(int a[*]);
static int m08(int a[h()]) { return a[0]; }
static int m10(int a[t(1)]) { return (int)sizeof(a) + (int)sizeof(*a); }
static int m11f(int n, int a[n]) { return a[0] + n; }
static int m11g(int a[N + 1]) { return a[1]; }
static int m11k(int n, int a[n * 2 + r]) { return a[0]; }
static int m12(int a[t(1)], int b[t(2)], int c[t(3)]) { return a[0] + b[0] + c[0]; }
static int m13(int a[t(1)]) { return a[0]; }
int m14f(int a[t(1)]);
int m14g(int a[]);
static int m15(a) int a[t(1)]; { return a[0]; }
static int m17(int (*c)(int a[t(1)]), int *b) { return c(b); }
static int m18f(int n, int a[t(n)]) { typedef int T; T z = a[0]; return z; }
static void (*m18g(int a[t(7)]))(void) { return 0; }
static int p03(int a[t(g2)], int g2) { return a[0] + g2; }
static int p04(int k, int *b, int a[]);
static int p04(int k, int *b, int a[k ? p04(k - 1, b, b) + t(k) : t(9)]) { return a[0] + k; }
static int (*p05(int a[t(1)]))(int b[t(2)]) { return a[0] ? 0 : cb; }
static int p06(int a[t(5)]);
static int p06(int a[t(1) + t(2)]) { return a[0]; }
static int p07(int [t(5)], int);
static int p07(int a[t(1)], int n) { return a[0] + n; }
static int p10(int a[t(1)]) { return a[0]; }
static int p11f(int a[SZ]) { return a[0]; }
static int p11g(int a[SZ]) { return a[0]; }
static int p12(a, b) int b[t(2)]; int a[t(1)]; { return a[0] + b[0]; }
static int p13(n, a) int n; int a[t(n)]; { return a[0] + n; }
static int p14(int a[vv]) { return a[0]; }
static int p15(int n, int a[n += 2]) { return n + a[0]; }
static int p17(int a[sizeof(t(1))]) { return a[0]; }
static int p18(int a[(int)(t(1))], int c[(t(2))]) { return a[0] + c[0]; }
static int p19(int n, int a[n * 2]);
static int p19(int n, int a[n * 2]) { return a[0] + n; }
static int p21(int n, int a[t(n)], int m) { r = r + m; return a[0]; }
static int p22(int n, int a[*]);
static int p22(int n, int a[t(n)]) { return a[0]; }
static int p25(a, b) int a[t(1)], b[t(2)]; { return a[0] + b[0]; }
int main(void) {
    int b[9] = {0};
    int b5[5] = {1, 2, 0, 0, 0};
    int (*fp)(int *) = m13;
    m01(b);
    show("m01");
    printf("m02 %d %d\n", m02f(3, b), m02g(1, b));
    m03f(b);
    m03g(b);
    show("m03");
    m04(5, b);
    m04(7, b);
    show("m04");
    m05f(b);
    m05g(b);
    m05k(b);
    show("m05");
    m08(b);
    show("m08");
    printf("m10 %d ", m10(b));
    show("");
    printf("m11 %d %d %d ", m11f(2, b5), m11g(b5), m11k(1, b5));
    show("");
    m12(b, b, b);
    show("m12");
    m13(b);
    fp(b);
    m13(b);
    show("m13");
    m14f(b);
    m14g(b);
    show("m14");
    m15(b);
    show("m15");
    m17(cb, b);
    show("m17");
    m18f(4, b);
    m18g(b);
    show("m18");
    printf("p03 %d ", p03(b, 5));
    show("");
    printf("p04 %d ", p04(2, b, b));
    show("");
    p05(b)(b);
    show("p05");
    p06(b);
    show("p06");
    p07(b, 0);
    show("p07");
    show("p10");
    p11f(b);
    p11g(b);
    show("p11");
    p12(b, b);
    show("p12");
    p13(3, b);
    show("p13");
    p14(b);
    show("p14");
    printf("p15 %d ", p15(5, b));
    show("");
    p17(b);
    show("p17");
    p18(b, b);
    show("p18");
    printf("p19 %d ", p19(3, b));
    show("");
    p21(2, b, 1000);
    p21(3, b, 0);
    show("p21");
    p22(4, b);
    show("p22");
    p25(b, b);
    show("p25");
    return 0;
}
int m14f(int a[]) { return a[0]; }
int m14g(int a[t(2)]) { return a[0]; }
