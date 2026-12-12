options gen2

module import_defines public

require ../c_import.das

// `scaled.c` imported with `SCALE` defined for its preprocessor.
%c_import~ scaled.c | SCALE=3 %%
