options gen2
options indenting = 4

module refusal_lists public

require strings
require daslib/strings_boost
require daslib/fio

//! The refusal half of the suite acceptance (`compare/types/ARCHITECTURE.md` section 5): Dumper
//! A's refusal of a unit as the suite's refusal list keeps it, whether Dumper C's refusal names its
//! place, and the list's entries and text.

//! The comment heading a refusal list.
let REFUSAL_LIST_HEADER = "# units Dumper A refuses, each with its refusal (compare/types/run.das --refusals); kept sorted, written by the run alone\n"

//! What Dumper C does with a unit Dumper A refuses.
enum RefusalVerdict {
    refuses     //!< refuses it at a file, a line and a column
    unplaced    //!< refuses it naming no place
    accepts     //!< builds its C-IR
}

// whether `s` is a decimal number with no sign
def private is_decimal(s : string) : bool => !empty(s) && "{to_int(s)}" == s

//! Whether Dumper C's refusal `error` names its place: the message, past its step's `parser: ` or
//! `builder: `, starts with `<file>:<line>:<col>: `.
def refusal_located(error : string) : bool {
    var rest = error
    for (step in ["parser: ", "builder: "]) {
        if (starts_with(rest, step)) {
            rest = slice(rest, length(step))
            break
        }
    }
    let head = find(rest, ": ")
    return false if (head <= 0)
    let parts <- split(slice(rest, 0, head), ":")
    let n = length(parts)
    return n >= 3 && is_decimal(parts[n - 1]) && is_decimal(parts[n - 2]) && !empty(parts[0])
}

//! What Dumper C does with a unit Dumper A refuses, by its refusal `error` ("" when it builds one).
def c_verdict(error : string) : RefusalVerdict {
    return RefusalVerdict.accepts if (empty(error))
    return refusal_located(error) ? RefusalVerdict.refuses : RefusalVerdict.unplaced
}

//! Dumper A's refusal `error` of `unit` as the list keeps it: its first line, the unit's folder
//! (as named and as resolved) taken out of every path, tabs as spaces.
def refusal_reason(unit, error : string) : string {
    var line = split(error, "\n")[0]
    let folder = dir_name(unit)
    let resolved = get_full_file_name(folder)
    if (!empty(resolved) && resolved != folder) {
        line = replace(line, resolved + "/", "")
    }
    line = replace(line, folder + "/", "")
    return replace(line, "\t", " ")
}

//! The entries of a refusal list's text: `<dialect> <id>\t<reason>` a line, `#` lines and blank
//! ones aside; a line with no tab is a key with an empty reason.
def refusal_entries(text : string) : table<string; string> {
    var listed : table<string; string>
    for (line in split(text, "\n")) {
        continue if (empty(line) || starts_with(line, "#"))
        let tab = find(line, "\t")
        listed[tab < 0 ? line : slice(line, 0, tab)] = tab < 0 ? "" : slice(line, tab + 1)
    }
    return <- listed
}

//! The text of a refusal list holding `listed` but `dropped`, and `run`'s entries, whose reasons
//! replace the listed ones: sorted by key under `REFUSAL_LIST_HEADER`.
def refusal_list_text(listed, run : table<string; string>; dropped : array<string>) : string {
    var all <- {for (key, reason in keys(listed), values(listed)); key => reason; where !has_value(dropped, key)}
    for (key, reason in keys(run), values(run)) {
        all[key] = reason
    }
    var sorted <- [for (key in keys(all)); key]
    sort(sorted)
    return REFUSAL_LIST_HEADER + join([for (key in sorted); "{key}\t{all?[key] ?? ""}\n"], "")
}
