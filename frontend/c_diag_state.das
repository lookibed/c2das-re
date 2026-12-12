options gen2
options indenting = 4

module c_diag_state public

require strings
require daslib/strings_boost
require c_types public

//! What clang makes of a diagnostic of a warning group at a place.
enum CDiagState {
    ignored     //!< not shown
    warning     //!< a warning, which the project's `-w` does not show
    error       //!< an error: the unit has no C-IR
}

//! Per warning group the frontend asks about, each group that holds it, transitively, in the group tree
//! `diagtool tree` of the pinned clang 22.1.8 prints (`everything`, which holds every group, aside).
//! Generated: every group listed above the group on its paths through that tree. A group a new caller
//! asks about gets its rows the same way, from the same command's output, before its first use.
let private UMBRELLAS = fixed_array(("parentheses", "CL4"),
    ("parentheses", "all"),
    ("implicit-function-declaration", "CL4"),
    ("implicit-function-declaration", "all"),
    ("implicit-function-declaration", "implicit"),
    ("implicit-function-declaration", "most"),
    ("int-conversion", "conversion"),
    ("int-conversion", "int-conversions"),
    ("int-conversion", "non-gcc"))

// whether a diagnostic pragma's option `option` (`-W<group>`) names warning group `group` or a group
// holding it
def private names_group(option : string; group : string) : bool {
    return false if (!starts_with(option, "-W"))
    let named = slice(option, 2)
    return true if (named == group || named == "everything")
    for (u in UMBRELLAS) {
        return true if (u._0 == group && u._1 == named)
    }
    return false
}

// the state a severity action of a diagnostic pragma sets: `fatal` and `error` an error
def private action_state(action : string) : CDiagState {
    return CDiagState.ignored if (action == "ignored")
    return action == "warning" ? CDiagState.warning : CDiagState.error
}

//! Clang's state of warning group `group` (`parentheses` for `-Wparentheses`) at token `tok`, the
//! group's state `initial` where no pragma set it: ignored at a system header's line, every group's
//! there; else what the last diagnostic pragma before the token in the translation unit's order set
//! for the group, for a group holding it or for `everything`, a `pop` restoring the state its `push`
//! saw.
[arch(at="ARCHITECTURE_CLANG_ERRORS.md#c-diag-state")]
def c_warning_state(unit : CUnit; group : string; tok : int; initial : CDiagState) : CDiagState {
    return CDiagState.ignored if (unit.toks[tok].system_header)
    var state = initial
    var pushed : array<CDiagState>
    for (e in unit.pp.pragmas) {
        break if (c_token_index(unit, e.emitted) > tok)
        let rest = (e.ident ? "" : starts_with(e.text, "clang diagnostic ") ? slice(e.text, 17)
                    : starts_with(e.text, "GCC diagnostic ") ? slice(e.text, 15) : "")
        if (rest == "push") {
            pushed |> push(state)
        } elif (rest == "pop") {
            // the ledger holds only a `pop` that takes a `push`
            state = pushed[length(pushed) - 1]
            pushed |> pop()
        } elif (!empty(rest)) {
            // a severity: the action, then the option in quotes
            let space = find(rest, " ")
            if (names_group(slice(rest, space + 2, length(rest) - 1), group)) {
                state = action_state(slice(rest, 0, space))
            }
        }
    }
    delete pushed
    return state
}

//! Clang's error `what` at token `tok`, a diagnostic of warning group `group` that clang maps to an
//! error by default (`c_clang_error`), raised only where the group's state there is error; true when
//! raised.
[arch(at="ARCHITECTURE_CLANG_ERRORS.md#c-diag-state")]
def c_clang_warning_error(var b : CTypes; unit : CUnit; group : string; tok : int; what : string) : bool {
    return false if (c_warning_state(unit, group, tok, CDiagState.error) != CDiagState.error)
    c_clang_error(b, c_where(unit, tok), what)
    return true
}
