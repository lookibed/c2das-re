#include <stdio.h>

/* A function-like macro whose body stores a call through its parameters: `[c_macro]` pastes each
   site's argument as written, so a site whose argument the call can change (a global pointer, a
   parameter, a pointer loaded from memory, a global index) runs the call first, as clang does; a
   def all of whose sites pass never-addressed locals, and a def with one local and one global site */
int a[4], g;
int *ga = a;
struct GS { int arr[4]; } gs;
struct GP { int *p; } gpp = { a };
static int setg(void) { g = 3; return 5; }
static void clr(void) { for (int j = 0; j < 4; j++) a[j] = gs.arr[j] = 0; g = 0; ga = a; }
#define PUT2(arr, i) ((arr)[i] = setg())
#define PUT3(arr, i) ((arr)[i] += setg())
#define PUTL(arr, i) ((arr)[i] = setg())
#define PUTM(arr, i) ((arr)[i] = setg())
static void f1(void) { PUT2(ga, g); }
static void f2(void) { PUT2(gs.arr, g); }
static void f3(int *p) { PUT2(p, g); }
static void f4(void) { PUT2(gpp.p, g); }
static void f5(void) { PUT3(ga, g); }
static void f6(void) { int *lp = a; PUT2(lp, g); }
static void l1(void) { int *lp = a; int l = 1; PUTL(lp, l); }
static void l2(void) { int *lq = a; int m = 2; PUTL(lq, m); }
static void m1(void) { int *lp = a; int l = 1; PUTM(lp, l); }
static void m2(void) { PUTM(ga, g); }

int main(void) {
    clr(); f1(); printf("f1 %d %d\n", a[0], a[3]);
    clr(); f2(); printf("f2 %d %d\n", gs.arr[0], gs.arr[3]);
    clr(); f3(a); printf("f3 %d %d\n", a[0], a[3]);
    clr(); f4(); printf("f4 %d %d\n", a[0], a[3]);
    clr(); f5(); printf("f5 %d %d\n", a[0], a[3]);
    clr(); f6(); printf("f6 %d %d\n", a[0], a[3]);
    clr(); l1(); l2(); printf("locals %d %d\n", a[1], a[2]);
    clr(); m1(); printf("mixed-local %d %d\n", a[1], a[3]);
    clr(); m2(); printf("mixed-global %d %d\n", a[0], a[3]);
    return 0;
}
