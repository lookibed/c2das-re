/* the `typeof`s in the type operand of `sizeof` and `_Alignof` that a `.def` included under
   three meanings of `T` in one function and once in another, and one macro argument expanded
   under two, spell at one location: each its own instance's type */
#include <stdio.h>
long x, y, z, c, u, w;
#define TWICE(op) { typedef unsigned char T; x = x * 100 + (op); } { typedef double T; x = x * 100 + (op); }
#define TYPED(e) (long) sizeof(typeof((T) (e))) + (long) _Alignof(typeof((T) (e) + 1))
#define S(T) { typedef T U; x = x * 10 + (long) sizeof(typeof((U) -1)); }
static void other(void) {
    typedef short T;
#include "p9_instance_typeof_operands.def"
}
int main(void) {
    {
        typedef unsigned char T;
#include "p9_instance_typeof_operands.def"
    }
    {
        typedef short T;
#include "p9_instance_typeof_operands.def"
    }
    {
        typedef double T;
#include "p9_instance_typeof_operands.def"
    }
    other();
    printf("%ld %ld %ld %ld %ld %ld\n", x, y, z, c, u, w);
    x = 0;
    TWICE((long) sizeof(typeof((T) 1)))
    TWICE(TYPED(2))
    S(unsigned char) S(short) S(double)
    printf("%ld\n", x);
    return 0;
}
