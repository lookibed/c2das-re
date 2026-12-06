#include <stdio.h>
#include <stddef.h>
// `offsetof`s of different records one macro expansion spells, in an initializer list and out of
// one: each node pairs with its own cursor; member paths are clang's offsets: as natively
struct S { char a; int c; };
struct T { char a; long b; short c; };
struct U { char a, b, c; };
#define Y(R) offsetof(R, c) + (sizeof(R) << 8),
static int two[] = { Y(struct S) Y(struct T) };
#define LIST3 Y(struct S) Y(struct T) Y(struct U)
static int three[] = { LIST3 };
#define SAME Y(struct T) Y(struct T)
static int same[] = { SAME };
#define PAIR(A, B) (offsetof(A, c) * 100 + offsetof(B, c))
enum { E1 = PAIR(struct S, struct T), E2 = PAIR(struct T, struct S) };
static int bound[PAIR(struct S, struct T) - 400 + 1];
static int dims[] = { PAIR(struct T, struct S), (int)sizeof(char[PAIR(struct S, struct T)]) };
#define X(R) offsetof(R, c) + 10,
static int def1[] = {
#include "p9_offsetof_twins.def"
};
#undef X
#define X(R) offsetof(R, c) * 2,
static int def2[] = {
#include "p9_offsetof_twins.def"
};
struct In { char p; short q[4]; };
struct V { char a; struct In b; long z[3]; };
struct W { int a; struct In b; };
#define PATH(R, i) offsetof(R, b.q[i]),
#define PATHS PATH(struct V, 2) PATH(struct V, 1) PATH(struct W, 3)
static int paths[] = { PATHS };
enum { EP = offsetof(struct V, z[2]) };
static int pick(int x) {
  switch (x) {
  case PAIR(struct S, struct T): return 1;
  case PAIR(struct T, struct S): return 2;
  default: return 0;
  }
}
int main(void) {
  int loc = PAIR(struct T, struct S);
  int auto_list[] = { LIST3 };
  struct { int x, y; } st = { PAIR(struct S, struct T), PAIR(struct T, struct S) };
  printf("%d %d %d %d %d %d %d\n", two[0], two[1], three[0], three[1], three[2], same[0], same[1]);
  printf("%d %d %d %d %d\n", E1, E2, (int)(sizeof bound / sizeof bound[0]), dims[0], dims[1]);
  printf("%d %d %d %d\n", def1[0], def1[1], def2[0], def2[1]);
  printf("%d %d %d %d\n", pick(416), pick(1604), pick(3), loc);
  printf("%d %d %d %d %d\n", auto_list[0], auto_list[1], auto_list[2], st.x, st.y);
  int auto_paths[] = { PATHS };
  printf("%d %d %d %d %d %d %d\n", paths[0], paths[1], paths[2], auto_paths[0], auto_paths[1], auto_paths[2], EP);
  return 0;
}
