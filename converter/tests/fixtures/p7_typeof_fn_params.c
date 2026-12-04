/* a `typeof` in the parameters or the result of a function type no declaration's parameter list
   spells (a member's, a typedef's, a variable's pointer to function), and one of an array or a
   function under a declarator, and an expression's type holding one (`&pr`) */
#include <stdio.h>

static struct { int a; } gx;
struct R { int a; double d; } r;
static int arr[3];
static int gi = 3;
static int one(void) { return 1; }

static void bump(__typeof__(gx) *p) { p->a += 1; }
static void add7(int *p) { *p += 7; }
static void touch(struct R *p) { p->a += 3; p->d = 1.5; }
static void fill(int (*p)[3]) { (*p)[1] = 9; }
static int dbl(int *p) { return *p * 2; }
static void twice(void (*g)(__typeof__(gx) *)) { g(&gx); g(&gx); }
static __typeof__(gx) *get_p(void) { return &gx; }
static __typeof__(gx) get_v(void) { return gx; }

struct by_type { void (*call)(__typeof__(int) *); };
struct by_record { void (*call)(__typeof__(r) *); int n; };
struct by_array { void (*call)(__typeof__(arr) *); };
struct by_expr { int (*call)(__typeof__(gi + 1) *); };
struct by_nested { void (*call)(void (*)(__typeof__(gx) *)); };
struct by_result { __typeof__(gx) *(*fp)(void); __typeof__(gx) (*fv)(void); };
typedef void (*fn_t)(__typeof__(gx) *);

int main(void) {
    struct by_type t;
    struct by_record rec;
    struct by_array a;
    struct by_expr e;
    struct by_nested n;
    struct by_result res;
    fn_t f = bump;
    int x = 1;
    int rows[3] = { 1, 2, 3 };
    __typeof__(rows) *pr = &rows;
    int (*fp)(void) = one;
    __typeof__(fp) *pp = &fp;
    __typeof__(*"(unnamed ") ch = 'k';
    __typeof__(*"(unnamed ") *pc = &ch;
    t.call = add7;
    t.call(&x);
    rec.call = touch;
    rec.call(&r);
    a.call = fill;
    a.call(&arr);
    e.call = dbl;
    n.call = twice;
    n.call(bump);
    f(&gx);
    res.fp = get_p;
    res.fv = get_v;
    printf("%d %d %.1f %zu %d %zu %d\n", x, r.a, r.d, sizeof(struct by_record), arr[1], sizeof(__typeof__(arr)), e.call(&gi));
    printf("%d %d %d %d\n", res.fp()->a, res.fv().a, (*pr)[2], (*pp)());
    printf("%d %d %c %d\n", (*&pr)[0][1], (int) sizeof(&pr), **&pc, (int) sizeof(&pc));
    return 0;
}
