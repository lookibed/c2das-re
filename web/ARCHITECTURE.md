# web Architecture

Read `ARCHITECTURE_COMMON.md` (repo root) first - its contract binds this document. The folder
holds the browser demos of the ports repository (`lookibed/c2das-ports`): a converted program
compiled ahead of time to wasm64 by daslang and served as a static site from that repository's
GitHub Pages. The converted code is never edited here; the folder holds only the host each
program runs under in a browser and the page around it.

## 1. File charters

- `puredoom/main_web.das` - PureDOOM's browser host (section 3). It requires the processed
  variant's modules by bare name, so it compiles only beside them, in the project
  `scripts/build_web.sh` stages.
- `puredoom/tic_digest.das` - the fold of Doom's per-tic checksum lines (section 3), a module of its
  own so `tests/test_web_tic_digest.das` runs it on the pin and checks the page's JS fold against it.
- `puredoom/doom_synth.das` - the music synthesizer (section 5); it needs only math, so
  `tests/test_web_doom_synth.das` runs it on the pin.
- `puredoom/doom_midi.das` - the MIDI file player (section 5), tested by `tests/test_web_doom_midi.das`.
- `puredoom/shell.html` - the page emscripten fills with its loader (`daspkg`'s
  `release_web_shell`): the WAD (section 4), the play and timedemo buttons, the program's output,
  the timedemo's fps and the check of its checksums against the native build's log.
- `puredoom/.das_package` - the release of the staged project: the wasm entry, the shell, one link
  flag (`-sMAXIMUM_MEMORY=2GB`).
- `puredoom_c/main_web.c` - the C twin of `puredoom/main_web.das` for the C baseline (section 6);
  `puredoom_c/tic_digest.h` its checksum fold, the twin of `tic_digest.das`.
- `quake/main_web.das` - quakegeneric's browser host (section 7), staged beside the generated
  `quake_entry.das`; `quake/shell.html` its page; `quake/.das_package` its release;
  `quake/expected_frames.das` writes the reference frames out of the Rust repository's cases;
  `quake/frame_digest.das` folds the frame hashes (`tests/test_web_quake.das` tests both).
- `translator/main_web.das` - the translator page's program (section 8): Dumper C and
  `converter/cir_emit.das` behind a request in the in-memory file system; `translator/lua_web.das` the Lua console's program;
  `translator/precompute.das` converts the examples at build time; `translator/examples/` the
  examples' C and their manifest; `translator/site/` the page (`requests.js` its requests to the program,
  `run-frame.html` the frame of one Run, section 9); `translator/*.das_package` the two releases; `translator/pages.yml` c2das-re's deploy
  workflow; `translator/bundle.das` packs `c_runtime` for Run; `translator/interp/` builds Run's
  interpreter (`build_interp.sh`, and `crt_module.cmake`, the crt's in-tree wrapper) and runs the
  examples in it under node (`run_examples.js`); `translator/run_*.js` check the built program and `requests.js`.
- `scripts/build_translator_site.sh` (repository root) - the translator page's build;
  `scripts/web_common.sh` the checks both builds share (emscripten, the host on the pin, a gh-pages
  checkout of the build's own repository, the commit). `tests/test_web_translator.das` runs
  `main_web.das` as a desktop program over requests, `precompute.das` over a small manifest, and the
  script's refusals.
- `site/index.html` - the site's landing page, a list of the demos.
- `site/coi-serviceworker.js` - cross-origin isolation (section 2).
- `site/pages.yml` - the deploy workflow the ports repository's `gh-pages` branch carries (section 4).
- `scripts/build_web.sh` (repository root) - the build: checks, staging, release, the site, and with
  `--pages` the `gh-pages` checkout (`--from <site>` fills it from a site built before, without a
  build). `tests/test_build_web.das` holds its refusals and the `--pages` path.
- `scripts/build_wasm_host.sh` (repository root) - builds the wasm host both builds take (section 2).

## 2. The build

The wasm is cross-compiled by daslang's libc++ + C++-exceptions host (`VERSIONS.md`, the
emscripten line), a daScript checkout at the pin's own commit; the build refuses a host at another
commit, one that does not link libc++, and an emscripten other than 5.0.7. The pin itself has no
dasGlfw, so `scripts/preflight.sh` does not list this folder: the build runs the host's das-fmt
`--verify` and lint over `main_web.das` before it releases.

`scripts/build_wasm_host.sh <folder>` builds that host: it clones daScript from GitHub at the pin,
builds the host daslang with daScript's `web/build_wasm_host.sh` (clang-18 and libc++, the flags
daScript's pages workflow uses), configures `web/build64` as daScript's
`web/build_site_wasm.cmake` does (memory64, pthreads, this host as the cross-compiler) for the
wasm64 archives of `daspkg build --wasm`, and adds the `libDaScript` and `libUriParser` targets,
whose archives the translator page links and `build --wasm` does not build. daScript's CMake
configure downloads the LLVM prebuilt from daScript's releases, glfw, meshoptimizer, libhv and
miniaudio. Every file it writes, emscripten's cache and its temporary files included, stays in
`<folder>`; it refuses, before any write, a folder inside this repository or a daScript checkout,
one holding another commit or other files, free disk under 9 GB (`WASM_HOST_MIN_FREE_GB`), and a
missing emsdk or one without emscripten 5.0.7. `tests/test_build_web.das` holds its refusals.

The staged project (`<out>/stage/puredoom`) holds copies, never links: `src/` is
`puredoom-readable/processed/doom` of the ports checkout with `main_web.das` beside it,
`modules/c_runtime` the ports checkout's vendored runtime (the one its modules were converted
against), and `modules/dasCRuntime` this tree's host-side `crt` (`scripts/build_crt.sh
--libcxx-host`) with its package pointed at this tree's `dasCRuntime/`. The cross-compile writes a
`.das_module.emscripten.manifest` beside every module it loads, so a link would leave that file in
the ports checkout. The build deletes the host's staged `crt` archive first, since `daspkg` never
refreshes one, so the archive is always this tree's.

`daspkg release wasm` links with its own defaults: wasm64 objects lowered to a 32-bit memory
(`-sMEMORY64=2`), WebGL2, wasm exceptions and `-pthread`. A threaded module instantiates only on a
cross-origin-isolated page, and GitHub Pages sets no response headers, so the site carries a
service worker that adds COOP and COEP to every same-origin response; the first visit reloads
once, after the worker controls the page.

The site's `puredoom/build.json` names the c2das-re commit (its `crt` and host), the ports commit,
the commit that converted the processed modules, the daScript commit and the emscripten version;
the page prints them. A tree with uncommitted changes is named `<sha>-dirty`.

## 3. The PureDOOM host

The browser drives a cross-compiled program through daslang's web lifecycle: `init` once, then
`update` on every animation frame until it returns false, then `shutdown`; `main` is never called
there. `main_web.das` keeps a `main` that runs the same three in a loop, for a desktop run.

- Drawing: `doom_get_framebuffer(4)` expands the 320x200 palettized screen to RGBA; the host
  uploads it into one texture and draws a quad letterboxed to 4:3 through GLFW and OpenGL, which
  the wasm build maps to the canvas and WebGL2.
- Input: the keys Doom's defaults and menus read (arrows, Ctrl, Space, Shift, Alt, Enter, Escape,
  Tab, letters, digits, F1-F12 and a few punctuation keys) and the left mouse button are polled
  through GLFW each frame into one state per Doom key (left and right Ctrl are one key, down while
  either is) and posted as Doom key and button events on a change. Emscripten's GLFW releases every
  key when the page loses focus, so a held key does not stay down.
- Time: PureDOOM's default clock reads 0, so the host always sets one. Play mode keeps a game clock
  that each frame advances by the real time since the last, at most 100 ms (daslang's own clock, not
  `crt`'s `clock()`, which emscripten under `-pthread` can return negative), and calls `doom_update`,
  which runs the tics due. A hidden tab gets no animation frames; the cap keeps its return from
  running every tic it missed in one frame. The clock starts at 1 s: `I_GetTime` takes its base from
  the first nonzero second it reads.
- Timedemo (`-timedemo demoN`): the clock is virtual and advances one tic per
  `doom_force_update`, as the native host `doom_main.das` does, so the checksums are the native
  ones. Each frame runs updates for 12 ms, then draws once. The fps the page reports is the tics
  over the seconds spent inside those updates; drawing and the wait for the next frame are outside
  it, as the native host's timed line has no drawing.
- Checksums: Doom prints a `tic=` line per tic (game-state and frame hash) in pieces, the first
  exactly `tic=`; the host folds every such line, newline included, into an FNV-1a 32 digest and a
  count (`tic_digest.das`) instead of printing it, and prints both when Doom exits. The page folds the `tic=` lines of the native build's log
  (`puredoom-readable/ref/freedoom2_demo1.log`, shipped as `demo1_ref.log`) the same way and
  compares.
- Frame rate: once a second the host prints `host: stats <frames> <tics> <renders> <seconds>`: the
  animation frames it presented, the tics Doom ran and the frames Doom rendered; the page shows them
  over the picture. Doom renders one frame per tic, so 35 a second, whatever the display rate.
- Uncapped (`-uncapped`, the page's checkbox or `?uncapped=1`): tics stay at 35 a second and each
  animation frame spends 10 ms (at most 60% of the last frame interval) rendering Doom's view again between tics (`D_Display`, skipped during
  a wipe); in a timedemo, one more render after every tic. PureDOOM has no render interpolation, so
  such a frame shows the state the last tic left: the rate is the renderer's throughput, and motion
  stays at 35 steps a second. Rendering touches no game state: a timedemo with a render after every
  tic keeps every checksum.
- Exit: Doom's exit callback (the end of a timedemo, the quit menu) prints `host: Doom exited`
  and longjmps out of the update through `c_runtime/setjmp`; that `update` returns false and the page
  says to reload. A das panic that is no longjmp is rethrown with its own message (`c_jmp_rethrow`).

## 4. The WAD

No WAD is in any repository or branch. The page loads `puredoom/freedoom2.wad` from its own
origin; the deploy workflow (`site/pages.yml`, run by the `gh-pages` branch with Pages' source set
to GitHub Actions and the `github-pages` environment allowing that branch) downloads Freedoom 0.13.0 from its official release, checks the zip's and the
WAD's sha256 (the sums `fetch_wad.sh` of the ports repository checks) and adds the WAD to the Pages
artifact only. The page checks the sha256 again in the browser and names the release. A page
cannot fetch the release itself: the release host sends no CORS headers. A file picker takes the
user's own `freedoom2.wad` or release zip, held to the same sha256. Only Freedoom (BSD) is
served, never a commercial id Software WAD. `scripts/build_web.sh --pages` refuses a site holding a
`.wad`, `.zip` or `.pak` and checks the checkout again before it commits.

## 5. Sound

The host streams one stereo PCM stream to dasAudio (`play_sound_from_pcm_stream`, `append_to_pcm`),
which mixes it into the browser's audio through its AudioWorklet backend. Each 512-frame block at
11025 frames a second is Doom's own sfx mix (`doom_get_sound_buffer`, int16) with the music
synthesizer added, clamped to the float range. The host feeds by the stream's own queue, which
dasAudio publishes into a status box (`set_status_update`): every frame it adds blocks until about
2048 frames are queued. So the sound never lags further than that; a stall or a hidden tab leaves a
gap, not a backlog; and a suspended page, whose audio pulls nothing, queues nothing. A timedemo
streams no sound.

Music: PureDOOM's own player (`doom_tick_midi`, ticked 140 times a second, each tick before the
frames it covers: `music_block` in `doom_midi.das`) reads only Doom's MUS format, and every music
lump of Freedoom is a MIDI file, so the host also plays those: it follows the song Doom plays (the
`S_music` entry holding data, which `S_ChangeMusic` sets and `S_StopMusic` clears), passes the
engine's messages for the change first, parses a MIDI lump with `doom_midi.das` into messages timed
by the file's tempo map, and hands them to the synthesizer as they fall due, every channel reset at a
song's start; a song loops at its last track's end (Doom's loop flag is private to its sound
module), and the game's pause holds it with its notes released. Both players feed `doom_synth.das`,
a small General MIDI synthesizer: one waveform and envelope per instrument family, shaped noise and
pitch sweeps for the percussion channel, whose note-offs it ignores (a drum sounds out its decay), 24
voices, a full set stealing a released voice first and never one still rising. Doom's music volume
reaches a MUS song as the engine's own volume messages and a MIDI song as the synthesizer's gain;
while a MIDI song plays the engine's volume messages are dropped, so the file keeps its own mix.

The page starts the browser's audio on the first click or key (browsers start audio only from a
gesture), and its button suspends and resumes it, remembered in the browser's storage: a muted
page's audio context ignores every other request to resume, the program's own included. The C
baseline (section 6) has no sound: it exists for the timedemo comparison.

## 6. The C baseline

`puredoom/doom_c.html` is the same game built from PureDOOM's own C at the pinned commit with this
repository's patches (`doom/fetch.sh`), under `puredoom_c/main_web.c`, the C twin of
`puredoom/main_web.das`: the same clocks, frame budgets, key table, checksum fold, uncapped mode and
output lines, so the same page (`puredoom/shell.html`), the same WAD and the same reference log serve both. The build passes the sidecar's defines
(`doom/doom.c2das`, the per-tic checksums included, as the converted code has them) and the link
flags `daspkg release wasm` gives the daslang build: wasm64 lowered by `-sMEMORY64=2`, SIMD, wasm
exceptions, `-pthread` with the same worker pool of 16, WebGL2 through GLFW, the same memory limits.
The differences, each in the C build's favour or neutral: `-O3` where daspkg links at `-O2` (the
daslang objects are optimized by daslang's own LLVM pipeline before the link); no
`-sGL_ENABLE_GET_PROC_ADDRESS`, `-sAUDIO_WORKLET`, `-sWASM_WORKERS` or
`-Wl,--wrap=emscripten_futex_wait`, which serve daslang's GL binding and audio; and
`-sSUPPORT_LONGJMP=wasm` for C's `setjmp`. The build writes which build a page is into its
`doom-build` meta. The page keeps the last timedemo of each build in the browser's storage (rate,
tics, sync, mode) and prints the daslang build's time over the C build's only for two runs in sync
over the same tics in the same mode.

## 7. quakegeneric

`quake/quake.html` is c2das-ports' `quakegeneric/readable` under `quake/main_web.das`. The generated
tree is staged whole (`game/`) and the host sits beside its entry `quake_entry.das`, requiring the
same modules; it keeps the generated platform layer (`qg_platform.das.inc`, part of the engine's
cluster: the frame hashes and the palette, no input) and drives the engine from outside it: each
frame `QG_Tick` with the real time since the last (at most 0.1 s), the 320x240 8-bit screen
(`vid.buffer`) drawn through `qg_palette`, and keys posted through the engine's own `Key_Event`
(Quake's key codes, polled through GLFW as the PureDOOM host does). The base directory is `/q`, with
the shareware `pak0.pak` under `id1/`.

The engine ends through `c_exit` (the menu's Quit, `Sys_Error`); the host registers a `c_atexit`
handler that prints `host: Quake exited` and unwinds to the frame, whose calls into the engine run
guarded, so the lifecycle stops and the page says to reload.

The timedemo (`-timedemo`) passes `+timedemo demo1` and ticks 1/64 s, as the native entry does, as
many ticks a frame as fit in 12 ms, and gives up after 20000 ticks. The host prints the frames the
demo took (the engine's own count: from `cls.td_startframe` to `cls.timedemo` falling, the first
frame not counted) over the seconds spent in the ticks after the start frame, as the engine times
it, and once the platform layer has hashed 100 frames without the
console, the FNV-1a 32 digest of the `frame[i]=v` lines the native entry prints for them. The page
folds the same lines of the reference, which `quake/expected_frames.das` writes out of the Rust
repository's case `quakegeneric-demo1-std` (`--rust`), and compares. The engine draws random numbers
through `crt`'s `rand`, so the frames match only with glibc's sequence (`dasCRuntime/ARCHITECTURE.md`
section 8).

The data: the deploy workflow downloads Quake 1.06's shareware zip from id Software's release (the
mirror lookibed/c2das's `get_pak.sh` uses), checks its sha1 and sha256, extracts `pak0.pak` with lhasa,
checks it the same way and adds it to the Pages artifact only; the page checks its sha256 again and
offers a picker for the user's own copy; a failing mirror leaves the page to its picker and the rest
of the site deployed. The port's sound layer is null, so the page is silent. The build checks the
host's formatting but runs no lint over it: lint compiles the engine under its own stricter policies,
which the generated code does not meet, so it never reaches the host.

## 8. The translator page

c2das-re's own GitHub Pages site runs the translator in the browser through Dumper C, the project's
own pure-das frontend (clang and `cbind` cannot run there): `translator/main_web.das` requires
`dumper_c`, `cir_emit` and `sidecar`, never `pipeline.das`, which pulls in Dumper A. Compiled to
wasm64 as `translator.wasm`, it has no window; each animation frame it looks for `/io/go`. A request
is the C unit at `/io/<file>`, its name in `/io/name` (the example's own: the stem prefixes static
functions) and `/io/sidecar.c2das`. It runs Dumper C (RD: `C2DAS_PARSER` is unset) for linux and
emits from the tree with `tu_to_das`, the CLI's path, no C-IR text between; it answers `/io/out.das`
or `/io/out.err` (the converter's text, or `request: ...` for a name that is no plain `.c` name or a
missing unit), then `/io/done`, with `/io/want_cir` also `/io/out.cir.json`; the emitter reads comments from `/io/<file>`.

The frontend finds its headers (`frontend/include`, `.h` only) and macro tables (`frontend/predefined`) beside its
compile-time file name, so they are embedded at the stage's absolute `src/frontend`, which `--out` spells into the
wasm: the build refuses an `--out` under a user's home. daspkg applies `release_embed_file` to a module's package
only, so the app's package passes `--embed-file`, its `FRONTEND` set by the build. The pthread pool is one worker
(`=1` follows daspkg's 16 and wins). dasFlex and dasBison from `fetch/` are stage modules whose macros generate the
lexer and LR tables at the cross-compile. The release links from `<out>/wasmlib` and runs in `<out>`, where
daslang's module cache lands (the working directory's): the host is only read.

The examples (`translator/precompute.das` over `translator/examples/examples.json`, each a whole program whose run
must exit 0) are converted at build time with `--dumper c`: their C, the module at the default knobs and the
program's output. `--only translator` builds the wasm and the examples alone and refuses `--pages`. The C pane is
editable: an edit keeps the example's name and converts after 300 ms of quiet; a newer request replaces a waiting
one, whose answer is dropped. The diff baseline is the precomputed module, for an edited text a cached conversion at
the defaults; the C-IR tab sends `want_cir`; a refusal is shown verbatim, its `/io/<file>:line` marked in the C pane.

The Lua console is `lua.wasm`: c2das-ports' `lua/readable` with `translator/lua_web.das` beside it,
which runs `/io/script.lua` in a fresh Lua state on `/io/lua.go` and answers `/io/lua.done`, loaded on the first
run. Both programs are `-sMODULARIZE` (`createTranslator`, `createLua`). The converter reads `daslib/ast` at run time, so the
translator's link takes the whole compiler archive (`liblibDaScript.a`) and uriparser beside
daspkg's runtime archive. The page's editor is daScript's CodeMirror bundle and daslang mode,
copied from the wasm host's tree at build time, with small C and Lua modes of its own; the palette is
daslang.io's. Only the translator's host is linted: the Lua console's lint would compile the
converted Lua under lint's stricter policies, which generated code does not meet.

The examples are c2das-re's own (MIT), so the site carries no third-party C. Their converted modules and recorded
output reach only the generated `gh-pages` branch, never `main` (root `REVIEW.md`: no converted output is
committed). The page reports a request unanswered within 20 s of visible time (a hidden tab runs no frames) and
takes the next one; a program that aborts stops the page. Lua's `os.exit` raises a Lua error, since an exit would
end the console's program with no answer. `--pages` refuses a checkout whose origin is not c2das-re, as
`scripts/build_web.sh` refuses one that is not c2das-ports, so neither build can wipe the other's site.

## 9. Run: the converted module in daslang's interpreter

The page's Run button runs the module it shows, under any knobs, in daScript's playground interpreter,
`daslang_static`, as wasm in the page (owner, addendum 37: the interpreter for any code, no
per-example build). `translator/interp/build_interp.sh` builds it once, from the network or from
local copies (`--emsdk`, `--daScript-from`, `--deps`): daScript at `VERSIONS.md`'s pin, configured as daScript's own
`web/build_site_wasm.cmake` configures `web/build64` (memory64, threads; the converted code's layout
checks need 8-byte pointers), with this tree's `dasCRuntime/src` copied in as the in-tree module
`modules/dasCRuntime` (`crt_module.cmake`), so `require crt` resolves to the linked module. Its
`interp.json` names the pin and the c2das-re commit of the crt; the site build refuses an interpreter
of another daScript commit (`--interp`).

`c_runtime` is pure das: `translator/bundle.das` packs its `.das_module` and `c_runtime/*.das` into
`c_runtime.json`, and each run writes them under `/lib/c_runtime` and calls
`daslang_static -load_module /lib/c_runtime /run/main.das`, so the `.das_module` registers the
`c_runtime/<name>` paths as the desktop `-load_module` does (a `require` inside `c_runtime` resolves
by that registration, not by the file's folder). A run is one fresh frame (`run-frame.html`), dropped
when the program exits, as daScript's playground does: a second `callMain` in one runtime can leave
modules registered. The page compiles the wasm once and hands each frame the compiled module. The
program runs synchronously in the frame, which shares the page's main thread: Stop drops a run still
loading, a running one ends on its own and its output arrives at its end. The output tab shows the
run's stdout, stderr, exit code and time, above the output recorded at build time. The site build
refuses an interpreter whose crt commit is not one of this repository or whose `dasCRuntime/src`
differs from this tree's, since `c_runtime.json` is bundled from this tree.

Under node, `translator/interp/run_examples.js` runs examples in the interpreter as Run does,
`translator/run_translator.js` checks a built site's `translator.wasm` in one instance (examples, refusals, C-IR)
and `translator/run_page_requests.js` drives the page's `requests.js` against it; `tests/test_web_translator.das`
runs each when `C2DAS_INTERP` / `C2DAS_TRANSLATOR` names its folder, else skips. The page's frame protocol, layout
and editor are checked by hand in a browser, not by a test.

