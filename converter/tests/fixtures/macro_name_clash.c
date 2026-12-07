/* an object-like macro defined inside a function body under the name of a parameter, a local, a global,
   an enumerator or a function, used there, #undef-ed and the name used again; C macros have no scope */
#include <stdio.h>
int g = 10;
enum { EN = 20 };
static int fn(void) { return 30; }
static int f_param(int n) {
#define n 5
  return n; }
#undef n
static int f_local(void) { int m = 1;
#define m 6
  return m; }
#undef m
static int f_global(void) {
#define g 7
  return g; }
#undef g
static int f_enum(void) {
#define EN 8
  return EN; }
#undef EN
static int f_fn(void) {
#define fn 9
  return fn; }
#undef fn
static int f_undef(int k) {
#define k 11
  int a = k;
#undef k
  return a + k; }
static int f_one(void) {
#define LATER 12
  return LATER; }
#undef LATER
static int f_three(int LATER) { return LATER; }
int main(void) {
  printf("%d %d %d %d %d %d %d %d %d %d %d\n", f_param(3), f_local(), f_global(), f_enum(), f_fn(), f_undef(100), f_one(), 0, f_three(13), g, EN + fn());
  return 0;
}
