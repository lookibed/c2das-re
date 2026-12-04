#define foo _Pragma("pack(push)")
void g(void) {
#pragma pack(foo)
}
