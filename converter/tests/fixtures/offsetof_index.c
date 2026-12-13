/* offsetof member paths whose constant index is held in a narrow or unsigned type: clang's evaluator
   sign-extends the index from its own width before the product (ExprConstant's VisitOffsetOfExpr),
   so an unsigned index with its top bit set gives a negative offset, wrapped in size_t */
#include <stdio.h>
#include <stddef.h>
struct Cell { short s; int x; };
struct T { char c; struct Cell cells[5]; };
enum E { E0, E1 };
#define P(i, m) printf("%zu\n", offsetof(struct T, cells[i].m));
/* indices clang's evaluator folds and no integer constant expression gives: a `const` object with a
   constant initializer, at file scope, a local one, a comma whose discarded operand is a run-time read */
static const int k = 2;
unsigned long g = offsetof(struct T, cells[k].x);
int main(int argc, char **argv) {
  const int lk = 3;
  printf("%lu\n", g); P(k, x) P(lk, x) P((argc, 2), x)
  P((unsigned char)200, x) P((unsigned char)127, x) P((unsigned char)128, s) P((unsigned char)-1, s)
  P((unsigned short)65535, s) P((unsigned short)32767, s) P((unsigned short)32768, s)
  P(0x80000000u, s) P(0x7fffffffu, s) P(-1u, x) P(-1ul, x) P(200u, s) P(0xffffffffffffffffull, x)
  P(-1, x) P(-3, s) P((signed char)-128, s) P((short)-2, x) P(-1ll, x) P(5000000000ll, s) P(-5000000000ll, s)
  P((char)200, x) P((char)1, x) P((enum E)1, x) P((enum E)0xffffffffu, x) P(E1, s) P((_Bool)1, x) P((_Bool)0, x)
  return 0;
}
