/* A case label converted to the controlling type from a type of its own: an `__int128` one is
   clang's converted value (truncated past the type, as clang warns), and a signed one under an
   unsigned controlling type keeps its own value where that type's width holds it, wider sources
   included (`case -2L:` is `-2u`). */
#include <stdio.h>
int i128(int v) {
    switch (v) {
    case (__int128)5: return 2;
    case (unsigned __int128)6: return 3;
    case (__int128)0x100000007: return 4;
    case -(__int128)1: return 5;
    case ((__int128)1 << 64) + 9: return 6;
    default: return 0;
    }
}
int i128u(unsigned v) {
    switch (v) {
    case (__int128)-2: return 1;
    case (unsigned __int128)9: return 2;
    default: return 0;
    }
}
int wide(unsigned v) {
    switch (v) {
    case -2L: return 1;
    case -3LL: return 2;
    case -5000000000LL: return 3;
    case 4294967290L: return 4;
    default: return 0;
    }
}
int promoted(unsigned char v) {
    switch (v) {
    case -2L: return 1;
    case 254: return 2;
    default: return 0;
    }
}
int wide64(unsigned long v) {
    switch (v) {
    case -2LL: return 1;
    case -3L: return 2;
    default: return 0;
    }
}
int main(void) {
    printf("%d %d %d %d %d %d %d\n", i128(5), i128(6), i128(7), i128(-1), i128(9), i128(8), i128(0));
    printf("%d %d %d\n", i128u(4294967294u), i128u(9), i128u(3));
    printf("%d %d %d %d %d\n", wide(4294967294u), wide(4294967293u), wide(3589934592u), wide(4294967290u), wide(0));
    printf("%d %d %d\n", promoted(254), promoted(0), promoted(1));
    printf("%d %d %d\n", wide64(-2UL), wide64(-3UL), wide64(0));
    return 0;
}
