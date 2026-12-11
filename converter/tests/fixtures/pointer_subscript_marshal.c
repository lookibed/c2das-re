#include <stdio.h>
#include <stdlib.h>

/* A subscript of a byte pointer to a marshal-only record (`hdr_t`, 7 bytes where das would make it
   8) written `i[p]`, and the address of an element of its array field: clang evaluates the index
   first, as the source writes it; each row has its control in the ordinary order `p[i]` */
typedef struct {
    char tag;
    unsigned short width;
    unsigned char data[4];
} __attribute__((packed)) hdr_t;

static hdr_t *hs;
static int idx(void) { printf("idx "); return 1; }
static hdr_t *recs(void) { printf("recs "); return hs; }

int main(void) {
    hs = calloc(4, sizeof(hdr_t));
    for (int k = 0; k < 4; k++) {
        hs[k].width = (unsigned short) (10 * (k + 1));
    }
    int w = idx()[recs()].width;
    printf("| rev-read %d\n", w);
    w = recs()[idx()].width;
    printf("| read %d\n", w);
    idx()[recs()].width = 21;
    printf("| rev-store %d\n", hs[1].width);
    recs()[idx()].width = 22;
    printf("| store %d\n", hs[1].width);
    hdr_t h = idx()[recs()];
    printf("| rev-copy %d\n", h.width);
    hdr_t *a = &idx()[recs()];
    printf("| rev-addr %d\n", a->width);
    unsigned char *q = &idx()[recs()->data];
    printf("| rev-field-addr %d\n", (int) (q - (unsigned char *) hs));
    q = &recs()->data[idx()];
    printf("| field-addr %d\n", (int) (q - (unsigned char *) hs));
    free(hs);
    return 0;
}
