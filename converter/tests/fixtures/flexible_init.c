/* initializers of flexible array members (a GNU extension): clang types each member's list as
   the array its items complete, c-testsuite 00216's `gw` among them */
typedef unsigned char u8;
struct S { u8 a, b; u8 c[2]; };
struct W { struct S s0; struct S s[]; };
struct W gw = {{1, 2, 3, 4}, {1, 2, 3, 4, 5}};
struct R { int n; int rows[][2]; };
struct R gr = {3, {{1, 2}, {3, 4}, {5}}};
struct I { int n; int v[]; };
static struct I gi = {2, {7, 8}};
struct I ge = {0, {}};
int main(void) { return gw.s0.a + gr.n + gi.n + ge.n - 6; }
