/* a raw string is read in the file's own bytes: a line splice in its body stays in its spelling */
const char *a = R"+*(x)+*" ")+*" ;
const char *b = R"abc(q)ab")abc";
const char *c = R"(line1
line2 \
#pragma not
)";
#define ID(x) x
const char *d = ID(R"z(,)z");
const char *e = u8R"--(a)--" R"_(b)_";
const char *f = R"=:(\n)=:";
#define STR(x) #x
const char *g = STR(R"q(")q");
const char *h = R"(a\
b)";
const char *i = R"(a\  
b)" R"(\
)";
const char *j = R"q(1)q\
")q";
const char *k = u8R"x(p\
q)x" LR"(w\
v)";
#define RS R"(m\
n)" RS
const char *l = RS;
const char *m = ID(R"y(s\
t)y");
const char *n = STR(R"y(s\
t)y");
const char *o = STR(ID(R"(u\
v)"));
int after = __LINE__;
