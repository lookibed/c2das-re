/* A case label is clang's value of its constant expression, converted to the controlling type:
   a cast narrows it, a GNU-folded overflow keeps the value clang folds. */
#include <stdio.h>
int narrow(int c) {
    switch (c) {
    case (signed char)255: return 1;
    case 255: return 2;
    case (unsigned char)-2: return 3;
    case (short)65536: return 4;
    default: return 9;
    }
}
int converted(unsigned x) {
    switch (x) {
    case -1: return 1;
    case 0x100000005LL: return 2;
    default: return 9;
    }
}
int folded(long c) {
    switch (c) {
    case (-9223372036854775807L - 1) / -1: return 1;
    case (-9223372036854775807L - 1) % -1: return 2;
    default: return 9;
    }
}
int main(void) {
    printf("%d %d %d %d %d %d\n", narrow(-1), narrow(255), narrow(254), narrow(0), narrow(65536), narrow(-2));
    printf("%d %d %d %d\n", converted(4294967295u), converted(5), converted(0), converted(1));
    printf("%d %d %d\n", folded(-9223372036854775807L - 1), folded(0), folded(9223372036854775807L));
    return 0;
}
