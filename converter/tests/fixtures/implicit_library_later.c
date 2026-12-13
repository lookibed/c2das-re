/* C library functions called before the unit declares or defines them, under an ignored
   -Wimplicit-function-declaration: clang declares each with the library's type at the first call and
   merges the later declaration or definition into it (clang 22.1.8, linux) */
#pragma clang diagnostic ignored "-Wimplicit-function-declaration"
static int twice(int v) { return abs(v) * 2; }
int main(void) {
    printf("%d %d\n", twice(-3), (int)strlen("abcd"));
    return abs(-4) - 4;
}
int abs(int x) { return x < 0 ? -x : x; }
int printf(const char *, ...);
extern unsigned long strlen(const char *);
