options gen2
options stack = 8388608

require strings
require daslib/fio
require daslib/strings_boost
require daslib/debugger
require daslib/rtti
require ../c_grammar.das
require ../c_defines.das
require ../pp_eval.das
require ../../doom/doom_sources.das

//! The work of a parse, per token: the function entries and the statements the optimized interpreter
//! executes, for the RD parser and the LR grammar over PureDOOM and Lua, against `REFERENCE`; exit 1
//! on a rise over `RISE`. Run from the repository root by preflight's `parse-counts` gate. A call
//! the inliner stops splicing, or one more call per node, shows here and in no driver count.

//! The highest rise taken, one percent. The gate treats a raised one as a raised `REFERENCE` number.
let RISE = 1.01lf

//! Per corpus and parser, the entries and the statements per token. The gate prints each number that
//! differs from the merge base's; a raised number, or a key added or removed, fails it unless a commit
//! message of the branch has a line `parse-counts-raise: <reason>`, which the PR body repeats.
let REFERENCE <- {
    "doom rd" => (14.2208lf, 56.3571lf), "doom lr" => (13.2575lf, 270.8667lf),
    "lua rd" => (15.5070lf, 58.2719lf), "lua lr" => (14.1282lf, 265.6896lf)
}

// counts the function entries and the statements between `count_switch(true)` and `count_switch(false)`
class private CountAgent : DapiDebugAgent {
    on : bool = false
    entries : int64 = 0l
    statements : int64 = 0l
    def override onInstrumentFunction(var ctx : Context; var fun : SimFunction?; entering : bool; userData : uint64) : void {
        entries += on && entering ? 1l : 0l
    }
    def override onInstrument(var ctx : Context; at : LineInfo) : void {
        statements += on ? 1l : 0l
    }
    def count_switch(value : bool) : void {
        on = value
    }
    def count_take(var into : int64[2]) : void {
        into[0] = entries
        into[1] = statements
        entries = 0l
        statements = 0l
    }
}

let private AGENT = "parse_counts"

[unused_argument(ctx)]
def private count_agent(ctx : Context) {
    install_new_debug_agent(new CountAgent(), AGENT)
}

struct private Sidecar {
    defines : array<string>
}

// each unit of `corpus` with its `-D` texts
def private corpus_units(corpus : string) : array<tuple<path : string; defines : array<string>>> {
    var units : array<tuple<path : string; defines : array<string>>>
    if (corpus == "doom") {
        var sidecar : Sidecar
        sscan_json(fread(SIDECAR), sidecar)
        units <- [for (path in program_sources()); (path = path, defines := sidecar.defines)]
    } else {
        for (line in split(fread("compare/pp/fixtures/pp5/lua.txt"), "\n")) {
            var inscope words <- split(strip(line), " ")
            continue if (length(words) < 2)
            units |> emplace((path = words[0], defines <- [for (i in range(1, length(words))); slice(words[i], 2)]))
        }
    }
    return <- units
}

// the tokens of `unit`, its parse by the LR grammar or the RD parser counted; 0 when refused
def private parsed(unit : tuple<path : string; defines : array<string>>; lr : bool; predefines : array<string>) : int64 {
    var p = new CParser
    p.unit.pp.file_macro_map <- [(from = unit.path, to = base_name(unit.path)), (from = "{dir_name(unit.path)}/", to = "./")]
    var provider = new PpFioProvider()
    var entries := predefines
    entries |> push_from(unit.defines)
    c_parser_open_source(*p, provider, unit.path, entries, [own_include_dir()], false, -1l, features_path("linux"), 0)
    unsafe(invoke_debug_agent_method(AGENT, "count_switch", true))
    if (lr) {
        c_lr_unit_of(*p)
    } else {
        c_unit(*p)
    }
    unsafe(invoke_debug_agent_method(AGENT, "count_switch", false))
    let tokens = p.failed ? 0l : long_length(p.unit.toks)
    unsafe {
        delete p
    }
    return tokens
}

[export]
def main : int {
    var error = ""
    let predefines <- read_predefined(predefined_path("linux"), error)
    var red = !empty(error)
    fork_debug_agent_context(@@count_agent)
    instrument_node(this_context(), true) $(_) => true
    instrument_all_functions(this_context())
    for (corpus in ["doom", "lua"]) {
        var inscope units <- corpus_units(corpus)
        for (parser in ["rd", "lr"]) {
            var tokens = 0l
            for (unit in units) {
                let read = parsed(unit, parser == "lr", predefines)
                red ||= read == 0l
                tokens += read
            }
            var got : int64[2]
            unsafe(invoke_debug_agent_method(AGENT, "count_take", got))
            let key = "{corpus} {parser}"
            let want = REFERENCE?[key] ?? (0.0lf, 0.0lf)
            let now = (double(got[0]) / double(tokens), double(got[1]) / double(tokens))
            let risen = now._0 > want._0 * RISE || now._1 > want._1 * RISE
            to_log(LOG_INFO, "{key}: {length(units)} units, {tokens} tokens, entries {now._0} (reference {want._0}), statements {now._1} (reference {want._1}){risen ? " RISE over 1 %" : ""}\n")
            red ||= risen || empty(units)
        }
    }
    return red ? 1 : 0
}
