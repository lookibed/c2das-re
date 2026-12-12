options gen2
options _nolint = "LINT003,STYLE042" // the converted C the import splices, not house code (`../ARCHITECTURE.md` section 7)
options solid_context

module import_sample public

require ../c_import.das public

// `sample.c` imported: its struct, union, static counter and functions spliced here, and a das
// function of this module that uses them.
%c_import~ sample.c %%

def wrapped_sum(a, b : int) : int {
    var p = point(x = a, y = 0)
    return add_points(unsafe(addr(p)), point(x = b, y = 0))
}
