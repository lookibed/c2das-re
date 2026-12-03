/* a #pragma pack clang's compile ignores is still a line its -E prints, at its place: an operand a
   macro turns into no action, a malformed _Pragma mid-line, two on one line, one in an argument,
   one after a call spanning lines, malformed directive forms, and one between two that act; an
   operand that expands to another _Pragma prints no line of that one, nor does a STDC FENV_ROUND
   operand, a pack's operand's FENV_ROUND either; a push_macro operand's _Pragma prints its line */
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
#define fr _Pragma("pack(2)")
#pragma STDC FENV_ROUND fr
int k;
#define fr2 FE_UPWARD _Pragma("whatever 1")
#pragma STDC FENV_ROUND fr2
int l;
#define fr3 _Pragma("STDC FENV_ROUND fr2")
#pragma pack(fr3)
int m;
#define fx "X" _Pragma("pack(4)")
#pragma push_macro(fx)
int n;
