/* redeclared fprintf (signed char result): direct and parenthesized call result */
struct _IO_FILE;
extern struct _IO_FILE *stdout;
int printf(const char *, ...);
signed char fprintf(struct _IO_FILE *, const char *, ...);
int main(void) {
    int r = fprintf(stdout, "x%299s\n", "");
    int s = (fprintf)(stdout, "y%199s\n", "");
    printf("%d %d\n", r, s);
    return 0;
}
