/* the error numbers of <errno.h> beyond C99's three (queue row 233): the calls that fail print
   errno against the name, and the names print their values and their strerror text */
#include <errno.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>

int main(void) {
    errno = 0;
    FILE *f = fopen("c2das_no_such_folder/no_such_file", "r");
    int missing = errno;
    errno = 0;
    int removed = remove("c2das_no_such_folder/no_such_file");
    int not_removed = errno;
    errno = 0;
    int made = mkdir(".", 0755);
    int exists = errno;
    printf("%d %d %d %d %d %d\n", f == NULL, missing == ENOENT, removed, not_removed == ENOENT, made, exists == EEXIST);
    printf("%d %d %d %d %d\n", missing, not_removed, exists, EACCES, ENOMEM);
    printf("%d %d %d %d\n", EAGAIN, EWOULDBLOCK == EAGAIN, ENOTSUP == EOPNOTSUPP, EHWPOISON);
    printf("%s|%s|%s|%s|%s\n", strerror(ENOENT), strerror(EEXIST), strerror(EACCES), strerror(ENOMEM), strerror(EAGAIN));
    return 0;
}
