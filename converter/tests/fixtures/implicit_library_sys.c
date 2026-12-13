/* C library functions called with no declaration at a system header's line, and under a pushed and
   popped ignored -Wimplicit-function-declaration: clang's implicit declaration of a library function
   holds for the rest of the unit, so the later call in main needs none (clang 22.1.8) */
# 1 "sys.h" 3
static int show(int a, unsigned long b) { return printf("%d %lu\n", a, b); }
static unsigned long length_of(const char *s) { return strlen(s); }
# 8 "implicit_library_sys.c"
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wimplicit-function-declaration"
static int magnitude(int v) { return abs(v); }
#pragma clang diagnostic pop
int main(void) {
    show(magnitude(-5), length_of("abc"));
    return abs(-2) - 2;
}
