#define foo _Pragma("pack(2)")
#pragma pack(4) foo
struct S { char c; int i; };
int main(void) { return (int)sizeof(struct S); }
