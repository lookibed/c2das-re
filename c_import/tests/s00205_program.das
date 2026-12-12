options gen2
options stack = 8388608
options strict_aliasing = false

require import_s00205

//! The program around the imported 00205: its root writes the options a converted program needs.
[export]
def main : int => c_main()
