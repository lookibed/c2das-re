/* a static initializer built by macros holds clang's fold of each of its own nodes: X-macro
   tables, a macro body taking an argument, shifts through a macro argument, token pasting,
   designators out of order, elided braces, `.def` inclusions, block statics expanded twice */
#include <stdio.h>
#define LIST X(1) X(2) X(3)
#define X(n) 10 * n + 1,
static int t[] = { LIST };
#undef X
#define X(n) 1.5 * n,
static double u[] = { LIST };
#undef X
#define X(n) (1 << (n + 37)),
static int ts[] = { LIST };
#undef X
#define SCALE(n) 4 * n
static int w = SCALE(2);
static int w2 = SCALE(2) + 1;
#define DOUBLE_IT(v) v * 2
#define K 3
static int w3 = DOUBLE_IT(K);
#define MK(n) static int mk = 1 + n;
#define MKF(n) static double mkf = 1.0 + n;
#define MKS(n) static struct { int a, b; } mks = { 2 * n, n - 1 };
MK(3)
MKF(3.0)
MKS(5)
#define ID(x) x
#define ID2(x) ID(x)
#define ID3(x) ID2(x)
static int a1 = ID(1 << 40);
static int a2 = 1 << ID(40);
static int a3 = ID3(1) << ID3(40);
static int arr[] = { 1 << 3, ID(2 << 33), 4 };
#define N 40
static int a4 = 1 << N;
#define PASTE(a, b) a##b
static int a5 = 1 << PASTE(4, 0);
#define STR(x) #x
static const char *names[] = { STR(1 << 40), STR(x) };
static int a6 = ID(1 << 36) + sizeof STR(1 << 40);
#define TWO static int b1 = 1 << 40, b2 = 1 << 3;
TWO
#define ITEMS(n) n << 36, n,
static int items[] = { ITEMS(1) ITEMS(2) };
struct In { int p, q; };
struct Out { int h; struct In in[2]; int z; };
static struct Out o = { .z = 1 << 33, .in = { [1] = { .q = 1 << 34, .p = 5 }, { 1 << 35 } }, .h = ID(1 << 36) };
static struct Out oe = { 1, 1 << 33, 2, 1 << 34, 3 };
static int *cl = (int[]){ ID(1 << 40), 1 << 3 };
static int cond = 1 ? 2 : 1 / 0;
static int cond2 = 0 ? 1 / 0 : ID(1 << 33);
static char text[] = "a<<b";
static int after = 1 << 37;
struct Bits { unsigned a : 3; int b : 5; };
static struct Bits bits = { 7 + 1, ID(3) - 20 };
enum Color { RED, GREEN = 1 << 2 };
struct Col { enum Color c; int k; };
static struct Col col = { GREEN, GREEN << 30 };
static int cells[8];
static int *ptr = &cells[0] + (1 << 33);
static int def_a[] = { ID(1 << 39),
#include "p9_fold_macros.def"
static int f(void) { static int s = ID(ID(1) << ID(36)); return s; }
#define BODY(n) static int v##n = 1 << (n + 32); r += v##n;
static int g(void) { int r = 0; { BODY(1) } { BODY(2) } return r; }
static int h(void) {
  int r = 0;
#define SEED 1
#include "p9_fold_macros_block.def"
#undef SEED
#define SEED 2
#include "p9_fold_macros_block.def"
  return r;
}
int main(void) {
  printf("%d %d %d %g %g %g %d %d %d\n", t[0], t[1], t[2], u[0], u[1], u[2], ts[0], ts[1], ts[2]);
  printf("%d %d %d %d %g %d %d\n", w, w2, w3, mk, mkf, mks.a, mks.b);
  printf("%d %d %d %d %d %d %d %d %d\n", a1, a2, a3, arr[0], arr[1], arr[2], a4, a5, a6);
  printf("%s %s %d %d %d %d %d %d\n", names[0], names[1], b1, b2, items[0], items[1], items[2], items[3]);
  printf("%d %d %d %d %d %d\n", o.h, o.in[0].p, o.in[0].q, o.in[1].p, o.in[1].q, o.z);
  printf("%d %d %d %d %d %d\n", oe.h, oe.in[0].p, oe.in[0].q, oe.in[1].p, oe.in[1].q, oe.z);
  printf("%d %d %d %d %s %d %u %d %d %d %d\n", cl[0], cl[1], cond, cond2, text, after, bits.a, bits.b, col.c, col.k, (int)(ptr - cells == (1 << 1) ? 1 : 0));
  printf("%d %d %d %d %d\n", def_a[0], def_a[1], f(), g(), h());
  return 0;
}
