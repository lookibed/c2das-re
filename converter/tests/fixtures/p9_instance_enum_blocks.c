/* enums a `.def` included in two or more blocks of one function defines at one location, each
   its own instance from its definition to the end of its block: unnamed and named, sibling
   blocks and nested ones, three deep with the outer enum visible again after the inner block,
   case labels, a typedef, sizes, array bounds and `static` initializers, casts, compound literals
   and pointers, the same `.def` in two functions and twice in one, values per inclusion through a
   macro, and a macro's block defining an enum expanded twice and nested in itself */
#include <stdio.h>
#define BLK(v, body) { enum { K = v, K2 = K + 1 } kv = K2; r = r * 10 + kv + K; body }
#define PART 1
long unnamed_two(void) {
    long r = 0;
    {
#define V 1
#include "p9_instance_enum_blocks.def"
        r += v;
    }
    {
#include "p9_instance_enum_blocks.def"
        r += v * 10;
    }
    return r;
}
long unnamed_three(void) {
    long r = 0;
    {
#undef V
#define V 1
#include "p9_instance_enum_blocks.def"
    }
    {
#undef V
#define V 2
#include "p9_instance_enum_blocks.def"
    }
    {
#undef V
#define V 3
#include "p9_instance_enum_blocks.def"
    }
    return r;
}
#undef PART
#define PART 2
long named_nested(void) {
    long r = 0;
    {
#define T short
#include "p9_instance_enum_blocks.def"
        {
#undef T
#define T long long
#include "p9_instance_enum_blocks.def"
            printf("inner %ld %d %d\n", r, g, (int)E1);
        }
        printf("mid %ld %d %d\n", r, g, (int)E1);
        enum EN late = E1;
        r += late;
    }
    {
#undef T
#define T char
#include "p9_instance_enum_blocks.def"
        printf("sib %ld %d\n", r, g);
    }
    return r;
}
#undef PART
#define PART 3
long case_labels(void) {
    long r = 0;
    {
#undef V
#define V 1
#include "p9_instance_enum_blocks.def"
        {
#undef V
#define V 5
#include "p9_instance_enum_blocks.def"
            {
#undef V
#define V 9
#include "p9_instance_enum_blocks.def"
                r = r * 10 + S0;
            }
            r = r * 10 + S0;
        }
        r = r * 10 + S1 + sv;
    }
    {
#undef V
#define V 7
#include "p9_instance_enum_blocks.def"
    }
    return r;
}
#undef PART
#define PART 4
long bounds(void) {
    long r = 0;
    {
#undef V
#define V 1
#include "p9_instance_enum_blocks.def"
        {
#undef V
#define V 4
#include "p9_instance_enum_blocks.def"
        }
    }
    {
#undef V
#define V 2
#include "p9_instance_enum_blocks.def"
    }
    return r;
}
#undef PART
#define PART 5
long typedefs(void) {
    long r = 0;
    {
#undef V
#define V 1
#include "p9_instance_enum_blocks.def"
    }
    {
#undef V
#define V 2
#include "p9_instance_enum_blocks.def"
        {
#undef V
#define V 4
#include "p9_instance_enum_blocks.def"
        }
        r = r * 10 + TA + te;
    }
    return r;
}
#undef PART
#define PART 6
long once_here(void) {
    long r = 0;
#undef V
#define V 3
#include "p9_instance_enum_blocks.def"
    return r;
}
long operands(void) {
    long r = 0;
    {
#undef V
#define V 1
#include "p9_instance_enum_blocks.def"
        {
#undef V
#define V 2
#include "p9_instance_enum_blocks.def"
        }
        r = r * 10 + A + ev;
    }
    {
#undef V
#define V 5
#include "p9_instance_enum_blocks.def"
    }
    return r;
}
long macro_blocks(void) {
    long r = 0;
    BLK(1, ;)
    BLK(2, BLK(3, r += K;) r += K;)
    return r;
}
int main(void) {
    printf("%ld %ld\n", unnamed_two(), unnamed_three());
    printf("%ld\n", named_nested());
    printf("%ld %ld %ld\n", case_labels(), bounds(), typedefs());
    printf("%ld %ld %ld\n", once_here(), operands(), macro_blocks());
    return 0;
}
