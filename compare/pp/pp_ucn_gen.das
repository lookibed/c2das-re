options gen2

module pp_ucn_gen public

require strings
require math
require daslib/strings_boost
require daslib/fio
require daslib/cmp

//! The named-UCN table of `frontend/pp_ucn_names.das` generated from the Unicode Character Database
//! at the `VERSIONS.md` `unicode:` pin (`frontend/ARCHITECTURE_UCN.md#pp-ucn-table`): the explicit
//! names of `UnicodeData.txt` and the correction, control and alternate aliases of `NameAliases.txt`,
//! sorted and front-coded in blocks; and the ranges of the names derived from a code point.

//! The output's path, from the repository root.
let UCN_NAMES_PATH = "frontend/pp_ucn_names.das"

//! The names a block holds.
let private UCN_BLOCK = 16

//! A block entry's shared-prefix length is the byte `UCN_PREFIX_BASE + n`, `n` at most `UCN_PREFIX_MAX`:
//! printable ASCII with no `"`, `\`, `{` or `}`, so a das string literal holds it as it is.
let private UCN_PREFIX_BASE = 35
let private UCN_PREFIX_MAX = 56

// the alias kinds clang's table holds; an abbreviation or a figment is no name to it
let private KEPT_ALIASES <- ["correction", "control", "alternate"]

// the UnicodeData range labels that name no character
let private UNNAMED_RANGES <- ["Non Private Use High Surrogate", "Private Use High Surrogate", "Low Surrogate", "Private Use", "Plane 15 Private Use",
                               "Plane 16 Private Use"]

// the UnicodeData range labels whose names Hangul's own rule derives (`frontend/pp_lexer.das`)
let private HANGUL_RANGE = "Hangul Syllable"

// a range range_label's name prefix by the Unicode name derivation rule NR2, "" for one it does not cover
def private nr2_prefix(range_label : string) : string {
    return "CJK UNIFIED IDEOGRAPH" if (starts_with(range_label, "CJK Ideograph"))
    return "TANGUT IDEOGRAPH" if (starts_with(range_label, "Tangut Ideograph"))
    return ""
}

//! A derived-name range: names `<prefix>-<hex>` for the code points `first` to `last`.
struct UcnRange {
    prefix : string
    first : uint
    last : uint
}

//! What the generator reads from the two files.
struct UcnData {
    names : array<tuple<name : string; cp : uint>>
    ranges : array<UcnRange>
    escaped : array<uint2>
}

// `s` in upper-case hex, four digits at least, as UnicodeData spells a code point
def private cp_hex(cp : uint) : string => fmt(":04X", cp)

// the code point a UnicodeData or NameAliases field spells, false when it is no hex number
def private parse_cp(s : string; var cp : uint&) : bool {
    return false if (empty(s) || length(s) > 6)
    cp = 0u
    for (c in s) {
        let d = is_number(c) ? c - '0' : (c >= 'A' && c <= 'F') ? c - 'A' + 10 : -1
        return false if (d < 0)
        cp = cp * 16u + uint(d)
    }
    return true
}

// the range `prefix` covers `cp` appended to, or extending, the last one of `ranges`
def private extend_range(var ranges : array<UcnRange>; prefix : string; cp : uint) {
    let n = length(ranges)
    if (n > 0 && ranges[n - 1].prefix == prefix && ranges[n - 1].last + 1u == cp) {
        ranges[n - 1].last = cp
    } else {
        ranges |> push(UcnRange(prefix = prefix, first = cp, last = cp))
    }
}

// the range a `<range_label, First>` / `<range_label, Last>` pair of UnicodeData opens or closes; false with
// `error` set for a range_label the generator knows no rule for, or a Last with no First
def private range_row(var data : UcnData; var open_first : uint&; range_label : string; cp : uint; var error : string&) : bool {
    let comma = find(range_label, ", ")
    let kind = comma >= 0 ? slice(range_label, comma + 2, length(range_label) - 1) : ""
    let what = comma >= 0 ? slice(range_label, 1, comma) : ""
    if (kind == "First") {
        open_first = cp
        return true
    }
    if (kind != "Last" || open_first == 0xFFFFFFFFu) {
        error = "UnicodeData.txt: range row {cp_hex(cp)} {range_label} has no First before it"
        return false
    }
    let prefix = nr2_prefix(what)
    if (!empty(prefix)) {
        data.ranges |> push(UcnRange(prefix = prefix, first = open_first, last = cp))
    } elif (what != HANGUL_RANGE && !has_value(UNNAMED_RANGES, what)) {
        error = "UnicodeData.txt: no name rule for the range {range_label}"
        return false
    }
    open_first = 0xFFFFFFFFu
    return true
}

// the rows of UnicodeData.txt into `data`: an explicit name a name, one spelled `<prefix>-<its own
// code point in hex>` a derived range's code point, a range pair a range or nothing
def private read_unicode_data(text : string; var data : UcnData; var error : string&) : bool {
    var open_first = 0xFFFFFFFFu
    for (line in split(text, "\n")) {
        continue if (empty(line))
        var inscope fields <- split(line, ";")
        var cp = 0u
        if (length(fields) < 2 || !parse_cp(fields[0], cp)) {
            error = "UnicodeData.txt: `{line}` is no `<code point>;<name>;...` row"
            return false
        }
        let name = fields[1]
        if (starts_with(name, "<")) {
            return false if (name != "<control>" && !range_row(data, open_first, name, cp, error))
            continue
        }
        let dash = rfind(name, "-")
        if (dash > 0 && slice(name, dash + 1) == cp_hex(cp)) {
            extend_range(data.ranges, slice(name, 0, dash), cp)
        } else {
            data.names |> push((name = name, cp = cp))
        }
    }
    return true
}

// whether general category `g` is one clang's `isPrintable` or `isFormatting` takes: a letter, a
// mark, a number, a punctuation, a symbol, a space separator or a format character
def private printable_category(g : string) : bool => g == "Zs" || g == "Cf" || (length(g) == 2 && find("LMNPS", slice(g, 0, 1)) >= 0)

// the code points from U+0080 on that UnicodeData.txt `text` gives no category clang prints as
// itself - unassigned ones among them -, merged ranges in order; its rows already checked
def private escaped_ranges(text : string) : array<uint2> {
    var escaped : array<uint2>
    var next = 0x80u
    var first = 0u
    for (line in split(text, "\n")) {
        var inscope fields <- split(line, ";")
        var cp = 0u
        continue if (length(fields) < 3 || !parse_cp(fields[0], cp))
        if (ends_with(fields[1], ", First>")) {
            first = cp
            continue
        }
        let from = ends_with(fields[1], ", Last>") ? first : cp
        continue if (!printable_category(fields[2]) || cp < 0x80u)
        if (from > next) {
            escaped |> push(uint2(next, from - 1u))
        }
        next = max(next, cp + 1u)
    }
    if (next <= 0x10FFFFu) {
        escaped |> push(uint2(next, 0x10FFFFu))
    }
    return <- escaped
}

// the aliases clang's table holds from NameAliases.txt into `data`
def private read_name_aliases(text : string; var data : UcnData; var error : string&) : bool {
    for (line in split(text, "\n")) {
        continue if (empty(line) || starts_with(line, "#"))
        var inscope fields <- split(line, ";")
        var cp = 0u
        if (length(fields) != 3 || !parse_cp(fields[0], cp)) {
            error = "NameAliases.txt: `{line}` is no `<code point>;<alias>;<kind>` row"
            return false
        }
        if (has_value(KEPT_ALIASES, fields[2])) {
            data.names |> push((name = fields[1], cp = cp))
        }
    }
    return true
}

// the number of leading bytes `a` and `b` share
def private shared_prefix(a, b : string) : int {
    var n = 0
    peek_data(a) $(x) {
        peek_data(b) $(y) {
            while (n < length(x) && n < length(y) && x[n] == y[n]) {
                n++
            }
        }
    }
    return n
}

// the block of `data.names[from ..]` as its string literal's text: each name its shared-prefix
// byte, the rest of its name, `:` and its code point in hex, `,` between two
def private block_text(data : UcnData; from : int) : string {
    return build_string() $(var w) {
        for (k in range(from, min(from + UCN_BLOCK, length(data.names)))) {
            let n = k == from ? 0 : min(shared_prefix(data.names[k - 1].name, data.names[k].name), UCN_PREFIX_MAX)
            if (k > from) {
                w |> write_char(',')
            }
            w |> write_char(UCN_PREFIX_BASE + n)
            peek_data(data.names[k].name) $(bytes) {
                for (i in range(n, length(bytes))) {
                    w |> write_char(int(bytes[i]))
                }
            }
            w |> write(":{fmt(":X", data.names[k].cp)}")
        }
    }
}

// the generated module's text
def private module_text(data : UcnData; version : string) : string {
    return build_string() $(var w) {
        w |> write("options gen2\n\n")
        w |> write("module pp_ucn_names public\n\n")
        w |> write("//! Generated by `das compare/pp/run.das -- --ucn-names` from UnicodeData.txt and NameAliases.txt of\n")
        w |> write("//! Unicode {version} (`VERSIONS.md`, `unicode:`); never edited by hand. The named-UCN table\n")
        w |> write("//! (`frontend/ARCHITECTURE_UCN.md#pp-ucn-table`).\n\n")
        w |> write("//! The Unicode version the names are of.\n")
        w |> write("let UCN_NAMES_UNICODE = \"{version}\"\n\n")
        w |> write("//! A name's first byte in a block is this + n, n the bytes it shares with the name before it.\n")
        w |> write("let UCN_PREFIX_BASE = {UCN_PREFIX_BASE}\n\n")
        w |> write("//! The names, sorted by their bytes, {UCN_BLOCK} a block: each a byte `{to_char(UCN_PREFIX_BASE)}` + n, n the bytes it shares\n")
        w |> write("//! with the name before it in the block (0 for the first), the rest of the name, `:` and the code point\n")
        w |> write("//! in hex; a `,` between two.\n")
        w |> write("let UCN_NAME_BLOCKS = fixed_array<string>(\n")
        let count = length(data.names)
        for (b in range((count + UCN_BLOCK - 1) / UCN_BLOCK)) {
            let from = b * UCN_BLOCK
            w |> write("    \"{block_text(data, from)}\"{from + UCN_BLOCK < count ? "," : ""}\n")
        }
        w |> write(")\n\n")
        w |> write("//! The names derived from a code point: `<prefix>-<hex>` for each code point of a range.\n")
        w |> write("let UCN_DERIVED_PREFIXES = fixed_array<string>(\n")
        for (r, i in data.ranges, count(0)) {
            w |> write("    \"{r.prefix}-\"{i + 1 < length(data.ranges) ? "," : ""}\n")
        }
        w |> write(")\n\n")
        w |> write("//! Each derived prefix's first and last code point.\n")
        w |> write("let UCN_DERIVED_RANGES = fixed_array<uint2>(\n")
        for (r, i in data.ranges, count(0)) {
            w |> write("    uint2(0x{cp_hex(r.first)}u, 0x{cp_hex(r.last)}u){i + 1 < length(data.ranges) ? "," : ""}\n")
        }
        w |> write(")\n\n")
        w |> write("//! The code points from U+0080 on that clang's diagnostics print as `<U+XXXX>`: those of no letter,\n")
        w |> write("//! mark, number, punctuation, symbol, space separator or format category, unassigned ones among them;\n")
        w |> write("//! ordered first and last code points.\n")
        w |> write("let UCN_ESCAPED_RANGES = fixed_array<uint2>(\n")
        for (r, i in data.escaped, count(0)) {
            w |> write("    uint2(0x{cp_hex(r.x)}u, 0x{cp_hex(r.y)}u){i + 1 < length(data.escaped) ? "," : ""}\n")
        }
        w |> write(")\n")
    }
}

//! The text of `frontend/pp_ucn_names.das` from the texts of UnicodeData.txt and NameAliases.txt of
//! Unicode `version`; "" with `error` set when a row is malformed, a range has no name rule, or a
//! name repeats.
def generate_ucn_names(unicode_data, name_aliases, version : string; var error : string&) : string {
    var data : UcnData
    return "" if (!read_unicode_data(unicode_data, data, error) || !read_name_aliases(name_aliases, data, error))
    sort(data.names) <| cmp_by(_.name)
    for (k in range(1, length(data.names))) {
        if (data.names[k].name == data.names[k - 1].name) {
            error = "the name {data.names[k].name} is given twice"
            return ""
        }
    }
    sort(data.ranges) <| cmp_by(_.first)
    data.escaped <- escaped_ranges(unicode_data)
    return module_text(data, version)
}

//! The Unicode version the `unicode:` line of `VERSIONS.md` text `versions` pins, "" without it.
def ucn_unicode_pin(versions : string) : string {
    for (line in split(versions, "\n")) {
        if (starts_with(line, "unicode: ")) {
            return split(slice(line, 9), " ")[0]
        }
    }
    return ""
}

//! The folder `scripts/fetch_unicode.sh` puts the pinned files in, from the repository root.
def ucn_fetch_folder(version : string) : string => "fetch/unicode/{version}"

//! `frontend/pp_ucn_names.das` of the repository at `root` regenerated from the pinned, fetched
//! files there; 0 when it was written.
def write_ucn_names(root : string = ".") : int {
    let version = ucn_unicode_pin(fread(path_join(root, "VERSIONS.md")))
    let folder = path_join(root, ucn_fetch_folder(version))
    if (empty(version) || !fexist(path_join(folder, "UnicodeData.txt")) || !fexist(path_join(folder, "NameAliases.txt"))) {
        to_log(LOG_ERROR, "no Unicode data at {folder}: run scripts/fetch_unicode.sh\n")
        return 1
    }
    var error = ""
    let text = generate_ucn_names(fread(path_join(folder, "UnicodeData.txt")), fread(path_join(folder, "NameAliases.txt")), version, error)
    if (!empty(error)) {
        to_log(LOG_ERROR, "{error}\n")
        return 1
    }
    fwrite(path_join(root, UCN_NAMES_PATH), text)
    to_log(LOG_INFO, "{UCN_NAMES_PATH}: written\n")
    return 0
}
