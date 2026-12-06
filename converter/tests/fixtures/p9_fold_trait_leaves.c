#include <stdio.h>
// list leaves told apart by their traits' values, overridden initializers in a compound literal's
// list, and enumerators inside a type operand of a designated item: clang folds each as natively
struct P { int a; int b; };
struct Q { struct P p; int c; };
enum { A = 1, B = 2 };
#define LIST X(char) X(int) X(char)
#define X(T) (int)__alignof__(T) << 40,
static int galign[] = { LIST };
#undef X
#define X(T) __builtin_types_compatible_p(T, char) * 2147483647 * 2,
static int compat[] = { LIST };
#undef X
#define X(T) __builtin_classify_type((T)0) << 40,
static int classes[] = { LIST };
static int plain[] = { __builtin_types_compatible_p(int, int) << 40, __builtin_types_compatible_p(long, int) << 40 };
#define OVER(n) [n] = (struct P){ .a = (n + 1) << 40, .a = (n + 2) << 31, .b = n },
static struct P over[2] = { OVER(1) OVER(0) };
static struct Q nested[2] = { [0] = (struct Q){ .p = (struct P){ .a = 1 << 40, .a = 2 << 40, .b = 3 }, .c = 1 << 33, .c = 4 },
                              [1] = { .p = { .a = 7, .a = 1 << 33 }, .c = 2, .c = 3 << 40 } };
static struct P implicit[2] = { [0] = (struct P){ .b = 3 << 40 }, [1] = (struct P){ .a = 5, .a = 3 << 33 } };
#define Z(n) [n] = sizeof(char[n]) + n,
#define C(n) [n] = sizeof(*(char (*)[n])0) + n,
#define K(n) [n] = sizeof((int[n]){0}) + n,
static int types[] = { Z(A) Z(B) };
static int casts[] = { C(A) C(B) };
static int lits[] = { K(A) K(B) };
int main(void) {
  int local[] = { [A] = sizeof(char[A]) + A, [B] = _Alignof(char[B]) + B };
  printf("%d %d %d %d %d %d %d %d %d %d %d\n", galign[0], galign[1], galign[2], compat[0], compat[1], compat[2], classes[0], classes[1], classes[2], plain[0], plain[1]);
  printf("%d %d %d %d\n", over[0].a, over[0].b, over[1].a, over[1].b);
  printf("%d %d %d %d %d %d\n", nested[0].p.a, nested[0].p.b, nested[0].c, nested[1].p.a, nested[1].p.b, nested[1].c);
  printf("%d %d %d %d\n", implicit[0].a, implicit[0].b, implicit[1].a, implicit[1].b);
  printf("%d %d %d %d %d %d %d %d %d %d %d %d\n", types[0], types[1], types[2], casts[0], casts[1], casts[2], lits[0], lits[1], lits[2], local[0], local[1], local[2]);
  return 0;
}
