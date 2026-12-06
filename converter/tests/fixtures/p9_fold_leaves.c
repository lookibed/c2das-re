/* list items whose folds differ, placed by a range, two designators, a member path, an anonymous
   member, elided braces, overlapping ranges, an enumerator index (a designation's index is the syntactic form's alone: its enumerator references are not counted), a cast's type or an `offsetof`'s
   member: each semantic leaf is the syntactic leaf of its shape, type and token places */
#include <stdio.h>
#include <stddef.h>
#define SZ(n) (int)sizeof(char[n]) << 40
#define RANGE(n) [n - 1 ... n - 1] = SZ(n),
static int range[2] = { RANGE(1) RANGE(2) };
#define TWO(n) [0][n - 1] = SZ(n),
static int two[1][2] = { TWO(1) TWO(2) };
#define PATH(n) [n - 1].v = SZ(n),
static struct P { int v; } path[2] = { PATH(1) PATH(2) };
#define ANON(n) .f##n = SZ(n),
static struct { int a; struct { int f1, f2; }; } anon = { ANON(1) ANON(2) };
#define ELIDED(n) SZ(n), 1,
static int elided[2][2] = { ELIDED(1) ELIDED(2) };
#define AT(n) [n] = (n + 1) << 40,
static int overlap[6] = { AT(0) AT(1) AT(2) AT(3) [1 ... 3] = 9 << 40, AT(2) [5 ... 5] = 2 << 31 };
#define CAST(T) (int)(T)300 << 20,
static int cast[2] = { [1] = CAST(signed char) [0] = CAST(short) };
enum { A = 1, B = 2, C = 3 };
#define ENUM(e, T) [e - 1] = (int)sizeof(T) << (e * 20),
static int enums[3] = { ENUM(C, char) ENUM(A, short) ENUM(B, int) };
#define TWICE(n) [n - 1] = (n + 0) << 40,
static int twice[] = { TWICE(A) TWICE(B) };
#define PLAIN(n) [n - 1] = n + 0,
static int plain[] = { PLAIN(B) PLAIN(A) };
struct S { char a; char b; int c; };
#define OFF(m) (int)offsetof(struct S, m) << 40,
static int off[] = { OFF(a) OFF(b) OFF(c) };
static struct P lits[2] = { [1] = (struct P){ .v = 1 << 40 }, [0] = (struct P){ .v = 3 << 33 } };
static struct Q { int a; int b; } qs[2] = { [1] = (struct Q){ .b = 1 << 40, .a = 2 }, [0] = (struct Q){ .b = 3 << 40, .a = 4 } };
static void block(void) {
  static int range_b[2] = { RANGE(1) RANGE(2) };
  printf("%d %d\n", range_b[0], range_b[1]);
}
int main(void) {
  printf("%d %d %d %d %d %d %d %d %d\n", range[0], range[1], two[0][0], two[0][1], path[0].v, path[1].v, anon.a, anon.f1, anon.f2);
  printf("%d %d %d %d\n", elided[0][0], elided[0][1], elided[1][0], elided[1][1]);
  for (int i = 0; i < 6; i++) printf("%d ", overlap[i]);
  printf("%d %d %d %d %d\n", cast[0], cast[1], off[0], off[1], off[2]);
  printf("%d %d %d %d %d %d %d\n", enums[0], enums[1], enums[2], twice[0], twice[1], plain[0], plain[1]);
  int local[] = { PLAIN(B) PLAIN(A) };
  printf("%d %d\n", local[0], local[1]);
  printf("%d %d %d %d %d %d\n", lits[0].v, lits[1].v, qs[0].a, qs[0].b, qs[1].a, qs[1].b);
  block();
  return 0;
}
