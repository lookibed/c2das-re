/* offsetof member paths in every reader of an int_lit's value text: a negation, a truth value, an
   index twice, a narrow equality, a union store, a do-while and a macro's, a loop step and start,
   shift counts of int and long long, a setjmp comparison, a large and a wrapped offset (row 269) */
#include <stdio.h>
#include <setjmp.h>
struct Z { struct { char c; } s; char d[4]; };
struct P { char c; int arr[16]; };
union V { unsigned long u; char c; };
struct W { union V v; };
#define ONCE(st) do { st; } while (__builtin_offsetof(struct Z, s.c))
static int calls;
jmp_buf jb;
void g(void) { calls++; }
int r5(int x) { return !(x != __builtin_offsetof(struct Z, s.c)); }
int r6(int x) { if ((x < 3) != __builtin_offsetof(struct Z, s.c)) return 1; return 0; }
void r13(int *a) { a[__builtin_offsetof(struct Z, d[0])] = a[1] + 1; }
int r14(int x) { return x << __builtin_offsetof(struct Z, d[1]); }
long long r14l(long long x) { return x << __builtin_offsetof(struct Z, d[1]); }
int r16(unsigned char c) { return c == __builtin_offsetof(struct Z, d[0]); }
int r17(int *a) { return a[__builtin_offsetof(struct Z, d[0])]; }
unsigned long r18(void) { struct W w = { { __builtin_offsetof(struct Z, s.c) } }; return w.v.u; }
int r19(void) { if (setjmp(jb) == __builtin_offsetof(struct Z, s.c)) return 1; return 0; }
void r20(void) { do { g(); } while (__builtin_offsetof(struct Z, s.c)); }
int r21(int n) { int s = 0; for (int i = 0; i < n; i += __builtin_offsetof(struct Z, d[0])) s += i; return s; }
int r22(unsigned long n) { int s = 0; for (unsigned long i = __builtin_offsetof(struct Z, s.c); i < n; i++) s++; return s; }
void r24(void) { ONCE(g()); }
unsigned long big = __builtin_offsetof(struct P, arr[10]);
unsigned long wrapped = __builtin_offsetof(struct P, arr[(unsigned char)200]);
int main(void) {
    int a[4] = { 5, 6, 7, 8 };
    r13(a);
    r20();
    r24();
    printf("r5 %d %d r6 %d %d a %d r16 %d %d r17 %d r18 %lu calls %d r21 %d r22 %d\n",
           r5(0), r5(1), r6(1), r6(5), a[1], r16(1), r16(2), r17(a), r18(), calls, r21(5), r22(4));
    printf("r14 %d %lld r19 %d big %lu wrapped %lu\n", r14(3), r14l(3), r19(), big, wrapped);
    return 0;
}
