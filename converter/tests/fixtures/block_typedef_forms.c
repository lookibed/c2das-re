/* one typedef name naming untagged records in many scopes: a file-scope one, sibling and nested
   blocks (the inner shadowing the outer, the outer visible again), a tag of the same spelling
   between them, a user `struct Q1` the numbering steps over, an identical layout twice, unions, a
   pointer typedef, a macro's typedef expanded in two functions and enums */
#include <stdio.h>
#define DEF(T) typedef struct { T a; char b; } M; r = (int)sizeof(M) * 10 + (int)__alignof__(M);
typedef struct { int x; } R;
R gr = { 9 };
struct Q1 { int z; };
int file_shadow(void) { typedef struct { double d; int y; } R; R r = { 1.5, 2 }; return (int)sizeof(R) + r.y; }
int blocks(void) {
    int s = 0;
    { typedef struct { short a; char b; } Q; Q q = { 1, 2 }; s += (int)sizeof(Q) + q.a; }
    { typedef struct { long a; char b; } Q; Q q = { 3, 4 }; s = s * 100 + (int)sizeof(Q) + (int)q.a; }
    return s;
}
int nested(void) {
    typedef struct { short a; char b; } Q;
    Q o = { 5, 6 };
    int s = (int)sizeof(Q);
    { typedef struct { long a; char b; } Q; Q i = { 7, 8 }; s = s * 100 + (int)sizeof(Q) + (int)i.a; }
    Q p = o;
    return s * 1000 + (int)sizeof(Q) * 100 + p.a + p.b;
}
int tagged(void) { struct Q { char c[3]; }; return (int)sizeof(struct Q); }
int same_a(void) { typedef struct { int a; char b; } S; S r = { 1, 2 }; return r.a + r.b; }
int same_b(void) { typedef struct { int a; char b; } S; S r = { 3, 4 }; return r.a + r.b; }
int union_a(void) { typedef union { short a; char b[3]; } U; U u; u.a = 1; return (int)sizeof(U) + u.a; }
int union_b(void) { typedef union { long a; char b; } U; U u; u.a = 2; return (int)sizeof(U) + (int)u.a; }
int pointer_a(void) { typedef struct { short a; char b; } *P; return (int)sizeof(*(P)0); }
int pointer_b(void) { typedef struct { long a; char b; } *P; return (int)sizeof(*(P)0); }
int macro_a(void) { int r; DEF(short) return r; }
int macro_b(void) { int r; DEF(long) return r; }
int enum_a(void) { typedef enum { A, B } E; E e = B; return (int)e + (int)sizeof(E); }
int enum_b(void) { typedef enum { C = 5, D } E; E e = D; return (int)e; }
int enum_c(void) { typedef enum { A = 7, B } E; E e = B; return (int)e; }
int main(void) {
    struct Q1 q1 = { 3 };
    printf("%d %d %d %d %d %d\n", (int)sizeof(R), gr.x, file_shadow(), blocks(), nested(), tagged());
    printf("%d %d %d %d %d %d\n", same_a(), same_b(), union_a(), union_b(), pointer_a(), pointer_b());
    printf("%d %d %d %d %d %d\n", macro_a(), macro_b(), q1.z, enum_a(), enum_b(), enum_c());
    return 0;
}
