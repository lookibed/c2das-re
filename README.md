# c2das-re in the browser

The GitHub Pages site of [c2das-re](https://github.com/lookibed/c2das-re): its translator (Dumper C and
the emitter) and c2das-ports' Lua, compiled to WebAssembly. Generated, never hand-edited: c2das-re's
`scripts/build_translator_site.sh --ports <c2das-ports> --interp <dir> --pages <this checkout>` writes every
file here (sources: c2das-re's `web/translator/`), from c2das-re 9eb5aebaa6 and c2das-ports 77aa09d59c, by daScript
d1a56bff29's libc++ wasm host with emscripten 5.0.7. `daslang_static.*` is daScript d1a56bff29's playground
interpreter with c2das-re 9eb5aebaa6's crt, built by `web/translator/interp/build_interp.sh`. `cm/` is
daScript's CodeMirror bundle (MIT) and daslang mode (BSD-3).
