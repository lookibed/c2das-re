/* designated and positional list items whose shapes, first tokens and ends are alike and whose folds
   differ (X-macros over `sizeof(char[n])`): each is placed where C places it - by its index, its
   member, a union's one member, a later designation over an earlier one; items under elided braces
   by their first tokens, a `sizeof` of a type with an array bound alike on both sides */
#include <stdio.h>
#define LIST X(1) X(2)
#define X(n) [n - 1] = (int)sizeof(char[n]) << 40,
static int t[] = { LIST };
#define RLIST R(1) R(2) R(3)
#define R(n) [3 - n] = (int)sizeof(char[n]) << 40,
static int r[] = { RLIST };
static int r2[3] = { R(3) R(1) };
#define FLIST F(1) F(2)
#define F(n) .f##n = (int)sizeof(char[n]) << 40,
static struct { int f1, f2; } fs = { FLIST };
#define U(n) { .i = (int)sizeof(char[n]) << 40 },
static union { char c; int i; } us[2] = { U(1) U(2) };
static int el[2][2] = { 1 << 40, 1, 2 << 40, 1 };
static int ms[2][2] = { (int)sizeof(char[1]) << 40, 1, (int)sizeof(char[2]) << 40, 1 };
static struct { int a[1]; int b; } se = { 1 << 40, 2 << 40 };
static int rep[3] = { [0] = 1 << 40, [0] = 2 << 40, [1] = 3, [1] = 1 << 40 };
int main(void) {
  printf("%d %d\n", t[0], t[1]);
  printf("%d %d %d %d %d %d\n", r[0], r[1], r[2], r2[0], r2[1], r2[2]);
  printf("%d %d %d %d\n", fs.f1, fs.f2, us[0].i, us[1].i);
  printf("%d %d %d\n", rep[0], rep[1], rep[2]);
  printf("%d %d\n", se.a[0], se.b);
  printf("%d %d %d %d %d %d\n", el[0][0], el[0][1], el[1][0], ms[0][0], ms[1][0], ms[1][1]);
  return 0;
}
