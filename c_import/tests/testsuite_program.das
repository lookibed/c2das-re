options gen2
options stack = 8388608
options strict_aliasing = false

require import_testsuite

//! A program whose entry is its own `main` and runs the imported C `main`, `c_main`: the
//! import's text carries no `main` of its own to clash with this one.
[export]
def main : int => c_main()
