/* a #pragma pack clang's compile ignores is still a line its -E prints, at its place: an operand a
   macro turns into no action, a malformed _Pragma mid-line, two on one line, one in an argument,
   one after a call spanning lines, malformed directive forms, and one between two that act; an
   operand that expands to another _Pragma prints no line of that one */
#define push bar
#define foo _Pragma ("pack(push)")
foo
int i;
#pragma pack(pop)
int a; foo int j;
_Pragma("pack(foo)") int b; _Pragma("pack(push,)") int c;
#define ID(x) x
ID(_Pragma("pack(foo)") int d;)
int e;
#define F(x) x
int F(1
);
#pragma pack(foo)
int f;
#pragma pack(push
#pragma pack 4)
int g;
_Pragma("pack(4)") _Pragma("pack(push)") _Pragma("pack()") int h;
