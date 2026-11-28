// Dumper A refuses a generic selection; Dumper C refuses it at its place
int x = _Generic(1, int: 2, default: 3);
int main(void) { return x - 2; }
