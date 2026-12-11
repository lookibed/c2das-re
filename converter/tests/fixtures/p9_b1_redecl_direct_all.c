/* the stdio variadic family redeclared with a narrow result: direct calls whose library result
   does not fit (C99 6.2.7 UB; clang calls the library and narrows, as LIBRARY_RESULTS documents);
   each printed line starts with a letter, as the tier runs drop a line that starts with a blank */
struct _IO_FILE;
extern struct _IO_FILE *stdout;
int puts(const char *);
unsigned char printf(const char *, ...);
signed char fprintf(struct _IO_FILE *, const char *, ...);
signed char sprintf(char *, const char *, ...);
signed char snprintf(char *, unsigned long, const char *, ...);
unsigned char sscanf(const char *, const char *, ...);
struct _IO_FILE *tmpfile(void);
unsigned char fscanf(struct _IO_FILE *, const char *, ...);
int main(void) {
    char b[400];
    int a = printf("p%299s\n", "");
    int c = sprintf(b, "%200s", "s");
    int d = snprintf(b, 4, "%200s", "n");
    int e = sscanf("", "%d", &a);
    int f = fscanf(tmpfile(), "%d", &a);
    int g = fprintf(stdout, "f%249s\n", "");
    sprintf(b, "%d %d %d %d %d %d", a, c, d, e, f, g);
    puts(b);
    return 0;
}
