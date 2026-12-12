#if __has_include("present.h")
#define P 1
#endif
#if __has_include("absent.h")
#define Q 1
#endif
#if __has_embed("blob.bin")
#define E 1
#endif
#if __has_embed("absent.bin")
#define F 1
#endif
#include "present.h"
int value(void) { return P + E + PRESENT; }
