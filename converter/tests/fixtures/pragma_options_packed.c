#define P packed
#pragma options align=P
struct S { char a; int b; };
#pragma options align=reset
int main(void) { return (int)sizeof(struct S); }
