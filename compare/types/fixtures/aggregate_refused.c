/* a record whose initializer holds a wide string literal: Dumper A types it, the builder refuses it */
struct point {
    int x, y;
};

int main(void)
{
    struct point p = {1, (int)sizeof(L"ab")};
    return p.x - 1;
}
