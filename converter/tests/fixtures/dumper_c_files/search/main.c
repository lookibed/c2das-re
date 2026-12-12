#include "n.h"
#include "a.h"
#include <stddef.h>
int value(void) { return IN1 + NEXT + A + (int)sizeof(size_t); }
