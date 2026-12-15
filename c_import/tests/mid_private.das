options gen2

module mid_private public

require import_plain

//! A module between a program's root and an importing module that requires the importing module
//! without `public`: the root does not see `import_plain` or the modules it requires.

def public mid_depth(n : int) : int => plain_depth(n)
