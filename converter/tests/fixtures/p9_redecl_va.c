/* variadic library functions the program redeclares with another result (fix queue 193 audit B1,
   B2): the value through a pointer passes the trailing arguments on, and a parenthesized callee
   calls the library as a plain call does; scanf reads stdin reopened on a file the program writes */
struct _IO_FILE;
extern struct _IO_FILE *stdin;
int printf(const char *, ...);
char *tmpnam(char *);
struct _IO_FILE *fopen(const char *, const char *);
struct _IO_FILE *freopen(const char *, const char *, struct _IO_FILE *);
int fputs(const char *, struct _IO_FILE *);
int fclose(struct _IO_FILE *);
int remove(const char *);
unsigned char sscanf(const char *, const char *, ...);
unsigned char scanf(const char *, ...);

int main(void) {
    int n = 4, m = 4, k = 4, j = 4;
    int (*sfp)(const char *, const char *, ...) = (int (*)(const char *, const char *, ...))sscanf;
    int a = sfp("5", "%d", &n);
    int b = (sscanf)("6", "%d", &m);
    char name[20];
    tmpnam(name);
    struct _IO_FILE *w = fopen(name, "w");
    fputs("7 8", w);
    fclose(w);
    freopen(name, "r", stdin);
    int (*fp)(const char *, ...) = (int (*)(const char *, ...))scanf;
    int c = fp("%d", &k);
    int d = (scanf)("%d", &j);
    int e = (scanf)("%d", &j);
    remove(name);
    printf("%d %d %d %d %d %d %d %d %d\n", a, n, b, m, c, k, d, j, e);
    return 0;
}
