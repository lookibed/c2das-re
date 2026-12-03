/* character constants as clang values and types them: a wide one past `int` held in `int`,
   multi-character ones, the escapes, in an initializer, operands, a case label, an array bound,
   an enumerator, a static, `sizeof`, a variadic argument and `#if` */
#include <stdio.h>

enum E { A = L'\x80000000', B = '\xff', C = 'ab', D = L'\xffffffff', G = '\377\377' };

static int g1 = L'\x80000000';
static int g3 = 'abcd';
static unsigned g4 = L'\xffffffff';

static int label(long long x) {
    switch (x) {
    case L'\x80000000':
        return 1;
    case L'\xffffffff':
        return 3;
    case 'ab':
        return 4;
    case 'a':
        return 5;
    default:
        return 0;
    }
}

int main(void) {
    int w = L'\x80000000';
    int c = -2147483647 - 1;
    char bound['ab' & 0xff];
    printf("%d %d %d\n", w, c == L'\x80000000', L'\x80000000' < 0);
    printf("%d %d %d\n", L'\x80000000' / 2, -u'\xffff', '\377' >> 1);
    printf("%d %d %d\n", L'\xffffffff' + 1, U'\xffffffff' > 0, L'\x7fffffff' + 0);
    printf("%d %d %d %d\n", (int)sizeof('a'), (int)sizeof(L'a'), (int)sizeof(u'a'), (int)sizeof(U'a'));
    printf("%d %u %lld %lld\n", L'\x80000000', U'\xffffffff', (long long)L'\xffffffff', (long long)u'\xffff');
    printf("%d %d %d %d %d %d\n", 'ab', 'abcd', '\0a', '\377\377', '\377\377\377\377', 'abcde');
    printf("%d %d %d %d %d %d %d %d\n", '\'', '\\', '\n', '\0', '\a', '\e', '\?', '"');
    printf("%d %d %u %d\n", L'é', u'€', U'\U0001F600', L'é');
    printf("%d %d %d %d %d\n", (int)A, (int)B, (int)C, (int)D, (int)G);
    printf("%d %d %u\n", g1, g3, g4);
    printf("%d %d %d %d %d %d\n", label(-2147483647 - 1), label(-1), label(24930), label(97), label(0), (int)sizeof bound);
#if L'\x80000000' < 0 && '\377' > 0 && 'ab' == 24930
    printf("if ok\n");
#endif
    return 0;
}
