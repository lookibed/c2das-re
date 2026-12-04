/* records a `.def` included in two or more functions or blocks of one function, or one macro
   expanded twice, defines at one location, each its own instance from its definition to the end
   of its block: unnamed structs and unions, a named record whose field type or size a macro
   defined apart gives, a typedef-named one, nested blocks three deep with the outer record
   visible again after the inner block, an unnamed member record, and a macro's block defining
   an unnamed record expanded three times and nested in itself */
#include <stdio.h>
#define MK(v, body) { struct { int m; int n[v]; } q = { v }; r = r * 10 + (int)sizeof(q) / 4 + q.m; body }
#define PART 1
int unnamed_f(void) {
#include "p9_instance_record_blocks.def"
    return s.a + s.b + u.i + (int)sizeof(u);
}
int unnamed_g(void) {
#include "p9_instance_record_blocks.def"
    {
#include "p9_instance_record_blocks.def"
        return s.a * 10 + u.i + unnamed_f();
    }
}
#undef PART
#define PART 2
int field_int(void) {
    int r = 0;
#define FT int
#include "p9_instance_record_blocks.def"
#undef FT
    return r;
}
int field_unsigned(void) {
    int r = 0;
#define FT unsigned
#include "p9_instance_record_blocks.def"
#undef FT
    return r;
}
#undef PART
#define PART 3
int size_char(void) {
    int r = 0;
#define FT char
#include "p9_instance_record_blocks.def"
#undef FT
    return r;
}
int size_long_long(void) {
    int r = 0;
#define FT long long
#include "p9_instance_record_blocks.def"
#undef FT
    return r;
}
#undef PART
#define PART 4
int typedef_named(void) {
    int r = 0;
    {
#define T short
#include "p9_instance_record_blocks.def"
        {
#undef T
#define T long long
#include "p9_instance_record_blocks.def"
            printf("inner %d %d\n", r, e);
        }
        printf("mid %d %d\n", r, e);
    }
    {
#undef T
#define T char
#include "p9_instance_record_blocks.def"
        printf("sib %d %d\n", r, e);
    }
    return r;
}
#undef PART
#define PART 5
long nested(void) {
    long r = 0;
    {
#undef T
#define T short
#include "p9_instance_record_blocks.def"
        {
#undef T
#define T long long
#include "p9_instance_record_blocks.def"
            {
#undef T
#define T int
#include "p9_instance_record_blocks.def"
                printf("in3 %ld %d\n", r, (int)sizeof(struct S));
            }
            printf("in2 %ld %d %d\n", r, (int)sizeof(struct S), (int)sizeof(s));
        }
        struct S late = s;
        r += late.b + (int)sizeof(late);
        printf("in1 %ld %d\n", r, (int)sizeof(struct S));
    }
    MK(1, ;) MK(2, ;) MK(3, ;)
    MK(4, MK(1, r += q.m;) r += q.m;)
    return r;
}
int main(void) {
    printf("%d %d\n", unnamed_f(), unnamed_g());
    printf("%d %d %d %d\n", field_int(), field_unsigned(), size_char(), size_long_long());
    printf("%d\n", typedef_named());
    printf("%ld\n", nested());
    return 0;
}
