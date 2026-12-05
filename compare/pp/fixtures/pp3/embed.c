/* #embed and __has_embed, laid out as clang's -E prints them */
#define NAME "embed/small.bin"
#define P 5
int a[] = {
#embed "embed/small.bin"
};
int b[] = {
#embed "embed/empty.bin" if_empty(42)
};
int c[] = {
#embed "embed/small.bin" limit(0) if_empty(7)
};
int d[] = {
#embed "embed/small.bin" limit(2)
};
int e[] = {
#embed "embed/small.bin" prefix(1, ) suffix(, 2)
};
int f[] = {
#embed "embed/small.bin" clang::offset(1) limit(P - 4)
};
int g[] = {
#embed "embed/high.bin"
};
#if 0
#embed "embed/nothere.bin"
#endif
#if __has_embed("embed/small.bin") == 1 && __has_embed("embed/empty.bin") == 2 && __has_embed("embed/no.bin") == 0
int h = 1;
#endif
#if __has_embed("embed/small.bin" limit(0)) == 2 && __has_embed("embed/small.bin" gnu::x) == 0
int k = 2;
#endif
int i[] = {
#embed NAME prefix(P,) suffix(,P)
};
int j[] = { 0,
#embed "embed/small.bin"
, 9 };
#embed "embed/small.bin"

#embed "embed/empty.bin"
x
#pragma foo
#embed "embed/small.bin" __limit__(1)
y
#define F(x) [x]
#define G 1
F
#embed "embed/small.bin"
G
