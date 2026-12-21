/* A file-scope array bound reading a volatile member of a const struct: clang refuses it, the read is no constant */
#include <stdio.h>
static const struct { volatile double d; int i; } vs = { 2.5, 1 };
static char b[(int)vs.d];
int main(void) {
    printf("b %d\n", (int)sizeof b);
    return 0;
}
