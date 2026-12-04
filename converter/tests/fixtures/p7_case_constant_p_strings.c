/* `__builtin_constant_p` of an address into a string literal is 1 at the literal's first character
   alone (ExprConstant's `EvaluateBuiltinConstantPForLValue`): through pointer arithmetic, casts,
   `&s[i]`, `?:` and commas, wide and UTF-8 literals, in a label `context_value` folds, one under a
   builtin Sema folds, and ordinary code; `__func__`, an array and a compound literal answer 0 */
#include <stdio.h>
#define CP(x) __builtin_constant_p(x)
static const char s[] = "abc";
int f(int sel) {
    switch (sel) {
    case CP("abc") + 10: return 1;
    case CP("abc" + 0) + 20: return 2;
    case CP(&"abc"[0]) + 30: return 3;
    case CP(&"abc"[1]) + 40: return 4;
    case CP("abc" + 2 - 2) + 50: return 5;
    case CP("abc" + 1) + 60: return 6;
    case CP(1 + "abc") + 70: return 7;
    case CP((const char *)"abc" + 1) + 80: return 8;
    case CP("abc" + 3) + 90: return 9;
    case CP(L"abc" + 1) + 100: return 10;
    case CP(L"abc") + 110: return 11;
    case CP(u8"abc" + 1) + 120: return 12;
    case CP(__func__) + 130: return 13;
    case CP(s) + 140: return 14;
    case CP((char[]){"abc"}) + 150: return 15;
    case CP(&"abc") + 160: return 16;
    case CP(*"abc") + 170: return 17;
    case CP(sel ? "abc" : "abc" + 1) + 180: return 18;
    case CP(1 ? "abc" + 1 : "abc") + 190: return 19;
    case CP(0 ? "abc" + 1 : "abc") + 200: return 20;
    case CP((0, "abc" + 1)) + 210: return 21;
    case CP((const void *)"abc") + 220: return 22;
    case CP((long)"abc") + 230: return 23;
    case CP((long)("abc" + 1)) + 240: return 24;
    case CP("abc" - 0) + 250: return 25;
    case CP(&*"abc") + 260: return 26;
    case CP(&1["abc"]) + 270: return 27;
    case CP(&0["abc"]) + 280: return 28;
    case __builtin_popcount(CP("abc" + 1) + 6) + 290: return 29;
    case __builtin_popcount(CP(&"abc"[0]) + 6) + 300: return 30;
    case __builtin_popcount(CP(L"abc" + 0) + 6) + 310: return 31;
    case __builtin_popcount(CP(sel) + CP(")") * 2 + CP(")" + 1) * 4) + 320: return 32;
    default: return -1;
    }
}
int g(int sel) {
    int r = 0;
    r = r * 2 + CP("abc");
    r = r * 2 + CP("abc" + 1);
    r = r * 2 + CP(&"abc"[1]);
    r = r * 2 + CP(L"abc" + 1);
    r = r * 2 + CP(__func__);
    r = r * 2 + CP(s);
    r = r * 2 + CP(&"abc");
    r = r * 2 + CP(1 ? "abc" + 1 : "abc");
    r = r * 2 + CP((0, "abc"));
    return r + sel * 0;
}
int main(void) {
    for (int i = 0; i < 330; i++) { int r = f(i); if (r >= 0) printf("%d:%d ", i, r); }
    printf("\n%d\n", g(0));
    return 0;
}
