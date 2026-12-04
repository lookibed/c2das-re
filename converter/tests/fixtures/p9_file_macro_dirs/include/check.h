#define CHECK(e) printf("check %s at %s:%d\n", #e, __FILE__, __LINE__)
static const char *check_file(void) { return __FILE__; }
