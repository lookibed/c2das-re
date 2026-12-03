/* A case label's `__builtin_constant_p` under the operators the constant context folds a label in (`!`, `&&`,
   a `?:` whose condition is a string literal, `__builtin_expect`), and in a macro's body that macros the unit
   expands inside the labels alone name: two macros naming it, both named by a third, and a macro whose name
   holds it as a part of a longer word, which names it not. */
#include <stdio.h>
#define NOTCP(x) (!__builtin_constant_p(x))
#define AND(x) (__builtin_constant_p(x) && x)
#define E(x) __builtin_expect(__builtin_constant_p(x), 0)
#define CPH(x) __builtin_constant_p(x)
#define A(x) (CPH(x) + 1)
#define B(x) (CPH(x) + 2)
#define C(x) __builtin_popcount(A(x) + B(x))
#define POPH(x) __builtin_popcount(CPH(x) + 6)
#define XCPH(x) (x + 1)
int arms(int v) {
    switch (v) {
    case NOTCP(v) + 20: return 1;
    case AND(v) + 30: return 2;
    case ("abc" ? __builtin_constant_p(v) : 5) + 40: return 3;
    }
    return 0;
}
int expect(int v) { switch (v) { case E(v) + 130: return 1; case E(3) + 140: return 2; } return 0; }
int diamond(int v) { switch (v) { case C(v) + 130: return 1; case C(3) + 140: return 2; } return 0; }
int word(int v) { return XCPH(v); }
int popcount(int v) { switch (v) { case POPH(v) + 230: return 1; case POPH(3) + 240: return 2; } return 0; }
int main(void) {
    int v = 7;
    printf("%d %d %d %d %d %d\n", arms(21), arms(30), arms(40), arms(45), NOTCP(v), AND(v));
    printf("%d %d %d %d\n", expect(130), expect(141), (int) E(v), (int) E(3));
    printf("%d %d %d %d\n", diamond(132), diamond(142), popcount(232), popcount(243));
    printf("%d\n", word(4));
    return 0;
}
