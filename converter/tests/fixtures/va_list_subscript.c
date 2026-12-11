#include <stdarg.h>

/* msvc's `va_list` is a `char *`: `ap[0]` and `0[ap]` read the list's next byte alike, `ap` the
   base of both */
static int f(int n, ...) {
    va_list ap;
    va_start(ap, n);
    char c = ap[0];
    char d = 0[ap];
    va_end(ap);
    return c + d;
}

int main(void) { return f(1, 2); }
