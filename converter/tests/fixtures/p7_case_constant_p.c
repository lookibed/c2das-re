/* A case label clang's evaluator alone gives no value of: a `__builtin_constant_p` of a variable,
   which the constant context a label is folded in answers 0 (1 when its argument folds there),
   under every operator, cast and conversion above it. */
#include <stdio.h>
#define CP(x) __builtin_constant_p(x)
int g;
int plain(int v) {
    switch (v) {
    case CP(v) + 40: return 1;
    case CP((v, 3)) + 10: return 2;
    case CP(CP(v)) + 20: return 3;
    case CP(3) + 30: return 4;
    case CP(v) ? 7 : 8: return 5;
    case CP((1, 2)) + 120: return 6;
    default: return 0;
    }
}
int ops(int v) {
    switch (v) {
    case -CP(v) - 7: return 1;
    case (CP(v) << 4) | 3: return 2;
    case (unsigned char)(CP(v) - 1): return 3;
    case (CP(v) < 1) * 100 + (CP(v) >= 0u): return 4;
    case !CP(v) && 1 ? 50 : 60: return 5;
    case (CP(v) || 0) + 70: return 6;
    case ~CP(v) * 3: return 7;
    case (CP(v) - 1u) / 4294967295u + 80: return 8;
    case (long)(CP(v) - 1) % 7 + 90: return 9;
    case (signed char)(CP(v) + 200): return 10;
    default: return 0;
    }
}
int other(int v) {
    switch (v) {
    case CP(CP(v) + 0.5) + 10: return 1;
    case (int)(CP(v) + 21.5): return 2;
    case CP((char *)0 + CP(v)) + 30: return 3;
    case CP("ab" + CP(v)) + 40: return 4;
    case CP(&g + CP(v)) + 50: return 5;
    case (int)((float)CP(v) / 3.0f * 9.0f) + 60: return 6;
    case CP(1 / CP(v)) + 70: return 7;
    case (long)((int *)0 + CP(v) + 3) + 80: return 8;
    case sizeof(int[CP(v) + 2]) + 100: return 9;
    case __builtin_choose_expr(CP(v), 1, 2) + 110: return 10;
    case _Generic(CP(v), int: 120, default: 121): return 11;
    case __builtin_expect(CP(v), 0) + 130: return 12;
    default: return 0;
    }
}
unsigned long wide(unsigned long v) {
    switch (v) {
    case CP(v) - 1: return 1;
    case (CP(v) - 2UL) >> 1: return 2;
    default: return 0;
    }
}
int main(void) {
    for (int i = -300; i < 300; i++) {
        if (plain(i) || ops(i) || other(i)) {
            printf("%d:%d,%d,%d ", i, plain(i), ops(i), other(i));
        }
    }
    printf("\n%lu %lu %lu\n", wide(-1UL), wide(-2UL / 2), wide(0));
    return 0;
}
