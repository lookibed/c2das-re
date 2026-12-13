/* redeclared fscanf (unsigned char result) value through a pointer; a call through it whose library
   result does not fit (EOF) reads the wrapper's narrowed result where native reads the library's
   int: queue row 243, outside this fixture */
struct _IO_FILE;
int printf(const char *, ...);
struct _IO_FILE *tmpfile(void);
int fputs(const char *, struct _IO_FILE *);
void rewind(struct _IO_FILE *);
unsigned char fscanf(struct _IO_FILE *, const char *, ...);
int main(void) {
    struct _IO_FILE *t = tmpfile();
    fputs("42", t); rewind(t);
    int n = 0;
    int (*f)(struct _IO_FILE *, const char *, ...) = (int (*)(struct _IO_FILE *, const char *, ...))fscanf;
    int a = f(t, "%d", &n);
    printf("%d %d\n", a, n);
    return 0;
}
