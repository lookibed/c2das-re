options gen2
options _nolint = "STYLE042" // the converted C the import splices, not house code (`../ARCHITECTURE.md` section 7)
options solid_context

module import_math public

require ../c_import.das public

// `mathc.c` imported: its `<math.h>` calls lower to das's `math` module.
%c_import~ mathc.c %%
