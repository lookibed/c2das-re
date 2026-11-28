options gen2
options indenting = 4

require daslib/json_boost
require pp_count
require ../converter/sidecar.das

//! The browser capture's tables (`ARCHITECTURE_PP_SPEED.md`): `das perf/pp_speed_loads.das -- <loads.json>`,
//! the file `pp_speed_browser.js --out` wrote.

[export]
def main : int {
    let args <- get_command_line_arguments()
    let at = find_index(args, "--")
    if (at < 0 || length(args) != at + 2) {
        to_log(LOG_ERROR, "usage: pp_speed_loads.das -- <loads.json>\n")
        return 2
    }
    var error : string
    let js = read_json_file(args[at + 1], error)
    if (!empty(error)) {
        to_log(LOG_ERROR, "pp_speed_loads: {error}\n")
        return 1
    }
    print(pp_load_tables(js))
    return 0
}
