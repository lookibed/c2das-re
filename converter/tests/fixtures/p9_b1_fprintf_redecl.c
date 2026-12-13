/* redeclared fprintf (signed char result) value through a pointer */
struct _IO_FILE;
extern struct _IO_FILE *stdout;
int printf(const char *, ...);
signed char fprintf(struct _IO_FILE *, const char *, ...);
int main(void) {
    int (*f)(struct _IO_FILE *, const char *, ...) = (int (*)(struct _IO_FILE *, const char *, ...))fprintf;
    int d = f(stdout, "%u %x %e\n", 4000000000u, 255, 3.5);
    printf("%d\n", d);
    return 0;
}
