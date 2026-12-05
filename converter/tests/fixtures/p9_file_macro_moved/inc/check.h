#ifndef CHECK_H
#define CHECK_H
void check_fail(const char *file, int line, const char *what);
#define CHECK(c) ((c) ? (void)0 : check_fail(__FILE__, __LINE__, #c))
#ifndef FORCED_FILE
#define FORCED_FILE __FILE__
#endif
static int header_name_len(void) { return (int)sizeof(__FILE__); }
#endif
