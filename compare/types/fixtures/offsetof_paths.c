/* offsetof member paths: a member's member, an element, two indices, a member an anonymous member
   holds, an index an enumerator, a macro sum or a sizeof makes, in an array size, a static
   initializer (converted to a narrower type too), a case label and a return; Dumper A writes clang's offset as a size_t literal and
   the builder the same, under both dialects */
#include <stddef.h>
struct In { int x; int y; struct { char c; double z; } d; };
struct Cell { short s; int x; };
enum { E3 = 3 };
#define N 4
struct T {
  char c;
  struct In a;
  int arr[N];
  int grid[3][5];
  struct { int pad; struct Cell cells[6]; } b;
  struct { int an; union { char u1; long u2; }; };
};
int size1[offsetof(struct T, a.y)];
static const unsigned long sinit = offsetof(struct T, b.cells[E3].x);
unsigned int narrowed = offsetof(struct T, arr[2]);
unsigned short summed = offsetof(struct T, a.y) + 1;
unsigned long paths = offsetof(struct T, a.d.z) + offsetof(struct T, grid[1][2]) + offsetof(struct T, arr[N - 1]);
int pick(int k) {
  switch (k) {
  case offsetof(struct T, a.d.z): return 1;
  default: return (int)(offsetof(struct T, arr[E3]) + offsetof(struct T, arr[sizeof(char)]) + offsetof(struct T, u2) + offsetof(struct T, an));
  }
}
int main(void) {
  static unsigned int local = offsetof(struct T, arr[1]);
  return pick(0) + (int)sinit + (int)sizeof size1 + (int)(local + narrowed + summed);
}
