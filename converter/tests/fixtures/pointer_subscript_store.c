#include <stdio.h>

/* A store or a compound store with effects on both sides: clang evaluates the right side first,
   then the left side's operands in the order the source writes them (`i[p]` the index first).
   Each reversed row has its control in the ordinary order; a struct row and a compound store whose
   left side has no effect but reads what the right side changes close the table. The address of an
   array's element or of the place one past its end runs its operands in C's order too. A target whose
   only operand is a step of a local, or a local itself, cannot see the order: nothing is held */
struct S { int x; int y; };
static int a[8] = { 1, 2, 3, 4, 5, 6, 7, 8 };
static int b[8] = { 10, 20, 30, 40, 50, 60, 70, 80 };
static struct S ss[3] = { { 1, 2 }, { 3, 4 }, { 5, 6 } };
static int k = 1;
static int i1(void) { printf("i1 "); return 1; }
static int i2(void) { printf("i2 "); return 2; }
static int *pa(void) { printf("pa "); return a; }
static int *pb(void) { printf("pb "); return b; }
static struct S *sp(void) { printf("sp "); return ss; }
static struct S sv(void) { printf("sv "); struct S s = { 7, 8 }; return s; }
static int setk(void) { printf("setk "); k = 3; return 9; }
static int ln(void) { printf("ln "); return 5; }
struct H { int arr[4]; };
static struct H h = { { 1, 2, 3, 4 } };
static int n4(void) { printf("n4 "); return 4; }
static struct H *hp(void) { printf("hp "); return &h; }

int main(void) {
    i1()[pa()] = i2();
    printf("| rev-store %d\n", a[1]);
    pa()[i1()] = i2();
    printf("| store %d\n", a[1]);
    i1()[pa()] += i2();
    printf("| rev-add %d\n", a[1]);
    pa()[i1()] += i2();
    printf("| add %d\n", a[1]);
    i1()[pa()] = pb()[i2()];
    printf("| rev-store-index %d\n", a[1]);
    pa()[i1()] = pb()[i2()];
    printf("| store-index %d\n", a[1]);
    i1()[pa()] -= i2()[pb()];
    printf("| rev-sub-rev %d\n", a[1]);
    pa()[i1()] -= pb()[i2()];
    printf("| sub-index %d\n", a[1]);
    i1()[pa()] <<= i2();
    printf("| rev-shl %d\n", a[1]);
    *pa() = i2();
    printf("| deref-store %d\n", a[0]);
    *pa() *= i2();
    printf("| deref-mul %d\n", a[0]);
    int v = (i1()[pa()] = i2());
    printf("| rev-value %d\n", v);
    v = (i1()[pa()] += i2());
    printf("| rev-add-value %d\n", v);
    i1()[sp()] = sv();
    printf("| rev-struct %d\n", ss[1].x);
    sp()[i1()] = sv();
    printf("| struct %d\n", ss[1].y);
    k = 1;
    a[k] += setk();
    printf("| pure-left-add %d %d\n", a[1], a[3]);
    k = 1;
    k[a] += setk();
    printf("| rev-pure-left-add %d %d\n", a[1], a[3]);
    int *e = &n4()[hp()->arr];
    printf("| rev-one-past %d\n", (int) (e - h.arr));
    e = &hp()->arr[n4()];
    printf("| one-past %d\n", (int) (e - h.arr));
    e = &i1()[hp()->arr];
    printf("| rev-in-array %d\n", *e);
    e = &hp()->arr[i1()];
    printf("| in-array %d\n", *e);
    int lb[4] = { 0, 0, 0, 0 };
    int len = 1;
    lb[len++] = ln();
    int na = 1;
    na += ln();
    printf("| local %d %d %d\n", lb[1], len, na);
    return 0;
}
