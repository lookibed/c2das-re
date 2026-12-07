/* the value of a C library function the unit redeclares with another integer result: Dumper A's
   static wrapper, one per function, taken as an initializer, by assignment, as an argument, with &,
   in a comparison, twice, for two functions and beside a direct call */
int printf(const char *, ...);
int strlen(char *);
long abs(int);
int (*first)(char *) = strlen;
int (*again)(char *) = strlen;
long (*magnitude)(int) = abs;

static int call(int (*f)(char *), char *s) { return f(s); }

int main(void) {
    int (*p)(char *);
    p = strlen;
    int (*q)(char *) = &strlen;
    printf("%d %d %d %d\n", first("abc"), again("ab"), p("abcd"), q("abcde"));
    printf("%d %d %d\n", call(strlen, "xyz"), first == strlen, p == again);
    printf("%ld %d\n", magnitude(-7), strlen("direct"));
    return 0;
}
