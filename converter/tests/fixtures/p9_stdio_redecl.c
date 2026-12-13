/* the stdio functions the crt module binds, declared by the program with a `signed char` result
   (C99 6.2.7 leaves the call undefined; clang calls the library and converts its `int`): the value
   each call gives is the library's result converted, as natively (fix queue 193 review) */
struct _IO_FILE;
int printf(const char *, ...);
signed char puts(const char *);
signed char putchar(int);
signed char putc(int, struct _IO_FILE *);
extern struct _IO_FILE *stdout;

int main(void) {
    signed char r = puts("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa");
    signed char c = putchar(200);
    signed char d = putc(201, stdout);
    printf("\n%d %d %d\n", r, c, d);
    return 0;
}
