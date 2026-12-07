# ports Architecture: the import folders

Read `ARCHITECTURE.md` (this folder) first. This companion holds how the folders of the ports
repository that no program publish writes, `puredoom-readable/` and `chibicc/`, are built for the
publisher's `--import` (`ARCHITECTURE_RUN.md` section 3.1).

## 1. File charters

- `build_import.das` - the command that builds one import folder whole into a folder the caller
  names (section 2), and `--verify-ugly <dir>`, the check of an `ugly/doom/` folder against its
  sha256 list (`ARCHITECTURE_PUREDOOM.md` section 3.2). Run from the repository root.
- `chibicc/README.md.src` - the README of the ports repository's `chibicc/`, copied by it as
  `README.md`.
- `tests/test_publish.das` (`test_build_import`) - both folders built over a stand-in repository
  whose fetches and tools are stand-ins, imported into a stand-in clone, and the refusals.

## 2. One command per folder {#build-import}

`daslang ports/build_import.das -- --folder puredoom-readable --to <dir> --ugly <dir>` and
`... -- --folder chibicc --to <dir>` write every file of the folder into `<dir>`; the publisher's
`--import <folder> --from <dir>` then puts it into the clone. Every file of the folder is either
written by a tool step the command runs, or a file this repository or its fetch holds, copied (a
copy keeps the file's mode, so a script stays executable); nothing is taken from the clone. The
commit each converted part was produced at is a stamp file the command writes, `<full sha> <git
describe --tags --always --dirty>`, named in no prose.

Before the first tool runs, the command checks its own inputs and refuses, naming each fault:
`<dir>` holding a file (the folder is built into a new or empty one, so no stale file is
imported); a repository source missing, by its path (a group of files by its glob, such as
`doom/patches/*.patch`); for `puredoom-readable`, an `--ugly` folder that does not hold exactly the
files `puredoom-readable/ugly/doom.sha256` lists, each with its sha256 (a file missing, one more,
one changed). `--ugly` is given for `puredoom-readable` alone. A tool step that fails ends the
command with exit 1 and its last line; `<dir>` is then incomplete and is built again into a new
folder.

`puredoom-readable/` (`ARCHITECTURE_PUREDOOM.md` section 3):

| file | from |
|---|---|
| `processed/doom/` | `doom/run.das --convert --layout source`: the files `doom/work/source/program.modules.txt` lists, `program.layout.txt` |
| `processed/c2das-re.commit` | written: the commit of the run |
| `runtime/` with its `c2das-re.commit` | `ports/vendor_runtime.das -- <dir>/runtime` |
| `ugly/doom/` | the `--ugly` folder, checked against `ports/puredoom-readable/ugly/doom.sha256` |
| `ugly/c2das-re.commit` | `ports/puredoom-readable/ugly/c2das-re.commit`, the commit of the recipe |
| `LICENSE` | `doom/fetch/PureDOOM/LICENSE`, written by `doom/fetch.sh`, which the command runs first |
| `patches/`, `ref/`, `doom.c2das` | `doom/patches/*.patch`, `doom/ref/*.log`, `doom/doom.c2das` |
| `README.md`, `TASKS.md`, `fetch_wad.sh`, `check.sh`, `.gitignore` | `ports/puredoom-readable/`: `README.md.src`, `TASKS.md.src`, `fetch_wad.sh`, `check.sh`, `gitignore` |

`chibicc/`:

| file | from |
|---|---|
| `readable/` | the converter over `chibicc/sources.das`'s program manifest under `chibicc/chibicc.c2das`, into `chibicc/work/import/readable/`: the files its `program.modules.txt` lists |
| `readable/c2das-re.commit` | written: the commit of the conversion |
| `readable/chibicc.c2das` | `chibicc/chibicc.c2das` |
| `LICENSE` | `chibicc/fetch/chibicc/LICENSE` (MIT), written by `chibicc/fetch.sh`, which the command runs first |
| `port/fetch.sh`, `port/*.patch` | `chibicc/fetch.sh`, `chibicc/patches/*.patch` |
| `README.md` | `ports/chibicc/README.md.src` |

The command converts PureDOOM and chibicc with today's converter on every run; `ugly/doom/` it
takes as input, since producing it needs the converter of an old commit
(`ARCHITECTURE_PUREDOOM.md` section 3.2), whose regeneration runs only when its recipe changes.
