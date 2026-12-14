/* offsetof member paths: a member's member, three deep, an element, two indices, a member an anonymous
   member holds, an index an enumerator, a macro sum or a sizeof makes, in an array size, a static
   initializer, a _Static_assert, a case label and an argument; clang 22.1.8 native prints
   12 40 8 / 24 76 140 / 44 44 36 / 160 168 88 / 48 140 1 0 */
#include <stdio.h>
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
_Static_assert(offsetof(struct T, arr[2]) == 40, "arr2");
int pick(int k) {
  switch (k) {
  case offsetof(struct T, a.d.z): return 1;
  default: return 0;
  }
}
int main(void) {
  printf("%zu %zu %zu\n", offsetof(struct T, a.y), offsetof(struct T, arr[2]), (size_t)__alignof__(double));
  printf("%zu %zu %zu\n", offsetof(struct T, a.d.z), offsetof(struct T, grid[1][2]), offsetof(struct T, b.cells[3].x));
  printf("%zu %zu %zu\n", offsetof(struct T, arr[N - 1]), offsetof(struct T, arr[E3]), offsetof(struct T, arr[sizeof(char)]));
  printf("%zu %zu %zu\n", offsetof(struct T, an), offsetof(struct T, u2), offsetof(struct T, grid[2]));
  printf("%zu %lu %d %d\n", sizeof size1, sinit, pick(24), pick(0));
  return 0;
}
