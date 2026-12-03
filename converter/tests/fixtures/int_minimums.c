#include <stdio.h>
#include <limits.h>

/* every integer type's minimum as a literal, a cast, an enumerator, an initializer and a case label */
enum edge { E_MIN = INT_MIN, E_NEXT, E_MAX = INT_MAX };
static int g = L'\x80000000';
static long long gl = LLONG_MIN;
static const int table[] = { INT_MIN, -2147483647 - 1, (int)0x80000000 };

static int kind(int v) {
    switch (v) {
    case INT_MIN: return 1;
    case L'\x80000001': return 2;
    case -1: return 3;
    default: return 0;
    }
}

static int kind_ll(long long v) {
    switch (v) {
    case LLONG_MIN: return 1;
    case -9223372036854775807LL: return 2;
    default: return 0;
    }
}

int main(void) {
    int w = L'\x80000000';
    int v = -2147483647 - 1;
    int c = (int)0x80000000;
    int u = (int)2147483648u;
    long long a = LLONG_MIN;
    long long b = -9223372036854775807LL - 1;
    long long d = (long long)0x8000000000000000ull;
    enum edge e = E_MIN;
    printf("%d %d %d %d %d\n", w, v, c, u, g);
    printf("%lld %lld %lld %lld\n", a, b, d, gl);
    printf("%d %d %d %d\n", (int)e, (int)E_NEXT, table[0] == table[1], table[2]);
    printf("%d %d %d %d\n", kind(w), kind(w + 1), kind(-1), kind(5));
    printf("%d %d %d\n", kind_ll(a), kind_ll(a + 1), kind_ll(0));
    return w == INT_MIN && e == E_MIN ? 0 : 1;
}
