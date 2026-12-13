/* C library functions called with no declaration under an ignored -Wimplicit-function-declaration:
   clang declares each with the library's type where the unit first calls it (clang 22.1.8) */
#pragma clang diagnostic ignored "-Wimplicit-function-declaration"
static int twice(int v) { return abs(v) * 2; }
int main(void) {
    int n = (int)strlen("abcd");
    double s = sqrt(16.0);
    printf("%d %d %d\n", abs(-3), twice(-4), n);
    printf("%.1f %lu\n", s, strlen("xy"));
    return abs(-7) - 7;
}
