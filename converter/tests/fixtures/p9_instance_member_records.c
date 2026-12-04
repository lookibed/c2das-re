/* unnamed records one record's members spell from one macro expansion, which clang names by the
   expansion's one location, each the record its member declares: structs and unions, three
   members, a member record inside a member record, the macro used in two records, arrays of and
   pointers to them, anonymous members, bit-fields, a macro argument giving a member's type, a
   `.def` included in two records, designated initializers, `sizeof` and `offsetof` of the
   members, copies and `typeof`, at file scope and in blocks, and a record with anonymous members a
   `.def` included in two blocks of one function defines */
#include <stdio.h>
#include <stddef.h>
#define THREE struct { int a; char c; } x; struct { short b; } y; struct { long long d; } z
union U3 { THREE; };
struct S3 { THREE; };
#define NEST struct { struct { int a; } in1; struct { short b; } in2; } o1; struct { struct { char c; } in3; } o2
struct SN { NEST; };
#define PAIR union { int a; } u1; union { short b; char z[6]; } u2
struct SP { PAIR; };
struct TP { char lead; PAIR; };
#define AP struct { int a; } arr[3], *pa; struct { short b; long long w; } one, *pb
struct SA { AP; };
#define ANON struct { int a; short b; }; struct { char c; long long d; }; union { int e; float f; }
struct SC { int lead; ANON; };
#define BF struct { unsigned a : 3; unsigned b : 5; } x; struct { int c : 7; unsigned d : 9; } y
struct SB { BF; };
#define TWO(T) struct { T a; } p; struct { T b; char c; } q
struct ST { TWO(char); };
struct SL { TWO(long long); };
#define PART 1
#define MEMBERS struct { int a; } m1; struct { short b; } m2;
struct SD {
#include "p9_instance_member_records.def"
};
struct TD {
    char t;
#include "p9_instance_member_records.def"
};
#define INIT struct { int a; char ch[4]; } u1; struct { short b; int c; } u2
struct SI { INIT; };
static struct SI gi = { .u2.c = 9, .u1.a = 3, .u2 = { .b = 4 } };
#define SZ struct { char a; } u1; struct { long long b; } u2; union { short h; char k[3]; } u3
struct SZS { SZ; };
#define TWOU union { int a; } u1; union { short b; } u2
static int blocks(int v) {
    struct S { TWOU; } s;
    s.u1.a = v;
    s.u2.b = v + 1;
    return s.u1.a * 10 + s.u2.b;
}
static int sum_copy(struct S3 *p) { return p->x.a + p->y.b; }
int main(void) {
    union U3 u;
    struct S3 s3, r3;
    u.z.d = 0;
    u.x.a = 7;
    s3.x.a = 1;
    s3.x.c = 'q';
    s3.y.b = 300;
    s3.z.d = 1LL << 40;
    printf("%d %d %d %lld %d %d %d\n", s3.x.a, s3.x.c, s3.y.b, s3.z.d, (int)sizeof(s3), (int)sizeof(u), u.x.a);
    struct SN sn;
    sn.o1.in1.a = 11;
    sn.o1.in2.b = 22;
    sn.o2.in3.c = 33;
    printf("%d %d %d %d %d\n", sn.o1.in1.a, sn.o1.in2.b, sn.o2.in3.c, (int)sizeof(sn.o1), (int)sizeof(sn));
    struct SP sp;
    struct TP tp;
    sp.u1.a = 1;
    sp.u2.b = 2;
    tp.lead = 3;
    tp.u1.a = 4;
    tp.u2.b = 5;
    printf("%d %d %d %d %d %d %d\n", sp.u1.a, sp.u2.b, tp.lead, tp.u1.a, tp.u2.b, (int)sizeof(sp), (int)sizeof(tp));
    struct SA sa;
    for (int i = 0; i < 3; i++)
        sa.arr[i].a = i * 10;
    sa.pa = &sa.arr[2];
    sa.one.b = 9;
    sa.one.w = 5;
    sa.pb = &sa.one;
    printf("%d %d %d %lld %d\n", sa.arr[1].a, sa.pa->a, sa.pb->b, sa.pb->w, (int)sizeof(sa));
    struct SC sc;
    sc.lead = 1;
    sc.a = 2;
    sc.b = 3;
    sc.c = 4;
    sc.d = 5;
    sc.e = 6;
    printf("%d %d %d %d %lld %d %d\n", sc.lead, sc.a, sc.b, sc.c, sc.d, sc.e, (int)sizeof(sc));
    struct SB sb;
    sb.x.a = 5;
    sb.x.b = 31;
    sb.y.c = -20;
    sb.y.d = 300;
    printf("%u %u %d %u %d\n", sb.x.a, sb.x.b, sb.y.c, sb.y.d, (int)sizeof(sb));
    struct ST st;
    struct SL sl;
    st.p.a = 100;
    st.q.b = 7;
    st.q.c = 8;
    sl.p.a = 1LL << 50;
    sl.q.b = 3;
    sl.q.c = 9;
    printf("%d %d %d %lld %lld %d %d %d\n", st.p.a, st.q.b, st.q.c, sl.p.a, sl.q.b, sl.q.c, (int)sizeof(st), (int)sizeof(sl));
    struct SD sd;
    struct TD td;
    sd.m1.a = 1;
    sd.m2.b = 2;
    td.t = 3;
    td.m1.a = 4;
    td.m2.b = 5;
    printf("%d %d %d %d %d %d %d\n", sd.m1.a, sd.m2.b, td.t, td.m1.a, td.m2.b, (int)sizeof(sd), (int)sizeof(td));
    struct SI si = { .u1 = { .a = 7 }, .u2 = { .b = 8, .c = 6 } };
    struct SI ti = { { 1 }, { 2, 3 } };
    printf("%d %d %d %d %d %d %d %d %d\n", si.u1.a, si.u2.b, si.u2.c, gi.u1.a, gi.u2.b, gi.u2.c, ti.u1.a, ti.u2.b, ti.u2.c);
    struct SZS sz;
    printf("%d %d %d %d %d %d\n", (int)sizeof(sz.u1), (int)sizeof(sz.u2), (int)sizeof(sz.u3), (int)offsetof(struct SZS, u2), (int)offsetof(struct SZS, u3), (int)sizeof(struct SZS));
    struct S { char lead; TWOU; } s;
    s.lead = 1;
    s.u1.a = 2;
    s.u2.b = 3;
    {
        struct S { TWOU; } t;
        t.u1.a = 4;
        t.u2.b = 5;
        printf("%d %d %d %d %d %d %d\n", s.lead, s.u1.a, s.u2.b, t.u1.a, t.u2.b, blocks(6), (int)sizeof(s));
    }
    r3 = s3;
    __typeof__(s3.x) c = s3.x;
    __typeof__(s3.y) *py = &r3.y;
    printf("%d %d %d %d\n", sum_copy(&r3), c.a + c.c, py->b, (int)sizeof(c));
    int total = 0;
#undef PART
#define PART 2
#define BASE 4
#include "p9_instance_member_records.def"
    {
        struct S { char z; } q;
        q.z = 5;
        total += q.z;
    }
#undef BASE
#define BASE 40
#include "p9_instance_member_records.def"
    printf("%d\n", total);
    return 0;
}
