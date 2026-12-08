/* macro fields: object-like names, function-like expansions with their copies, and a statement
   macro whose object-like argument Dumper A has not read when it matches, marked by Dumper C alone */
#define N 5
#define POS_A 3
#define POS_B (POS_A + 1)
#define SQ(x) ((x) * (x))
#define ADD1(x) ((x) + 1)
#define GET(i) ADD1(i)
#define SET(p, v) do { *(p) = (v); } while (0)

int main(void) {
    int a = N;
    int b = SQ(a + 1);
    int c = GET(b) + SQ(SQ(a));
    SET(&a, POS_B);
    return a + b + c - 129;
}
