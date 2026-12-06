#include <stdio.h>
// `__builtin_constant_p` calls one macro expansion spells that clang answers apart, each answered
// by its own instance, and a static's shift over a call the evaluator leaves unfolded outside the
// static's constant context: clang folds each as the -O0 native build gives
static int a[] = { 5, 6 };
#define X(x) __builtin_constant_p(x) << 40,
#define L X(a[0]) X(3)
static int split[] = { L };
static int plain = __builtin_constant_p(a[0]) << 40;
static int each[] = { X(a[0]) X(3) };
#define P(x) __builtin_constant_p(x)
#define TWO(x, y) (P(x) * 10 + P(y))
enum { EA = TWO(a[0], 3), EB = TWO(3, a[1]) };
static int pick(int v) {
  switch (v) {
  case TWO(a[0], 2): return 1;
  case TWO(2, a[0]) + 20: return 2;
  default: return 0;
  }
}
static inline int inl(int p) { return P(p) ? 100 : 200; }
int main(void) {
  int i = 1;
  int loc = TWO(i, 4) + 100 * TWO(4, i);
  int auto_list[] = { TWO(a[0], 1), TWO(1, a[0]) };
  int se = TWO(i++, 1);
  if (TWO(7, i)) loc += 1000;
  if (P(i)) loc += 10000;
  printf("%d %d %d %d %d %d\n", split[0], split[1], plain, each[0], each[1], EA);
  printf("%d %d %d %d %d %d\n", EB, pick(1), pick(30), pick(0), loc, auto_list[0]);
  printf("%d %d %d %d\n", auto_list[1], se, i, inl(5));
  return 0;
}
