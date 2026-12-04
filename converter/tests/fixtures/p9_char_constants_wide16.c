/* wide character constants whose values differ between a 32-bit signed and msvc's 16-bit unsigned
   `wchar_t`: the value and the type as clang gives them under each */
#include <stdio.h>

int main(void) {
    printf("%d %d %d %d\n", L'\xffff', L'\x8000', -L'\xffff', L'\xffff' < 0);
    printf("%d %d %d\n", (int)sizeof(L'a'), (int)sizeof(-L'\xffff'), L'\xffff' / 2);
    printf("%d %d\n", L'\377', L'é');
#if L'\xffff' < 0
    printf("neg\n");
#else
    printf("pos\n");
#endif
    return 0;
}
