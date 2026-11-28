options gen2
options indenting = 4

require perf_lanes

//! The start of the probe's native and node lanes in `perf/pp_speed_exclusive.sh`, `perf_lanes.das`'s
//! `timed` (`ARCHITECTURE_SAMPLES.md` sections 1 and 4): `das perf/pp_speed_pin.das` prints
//! `PIN_MARK`, the core `$C2DAS_TIMING_CORE` pins to (-1 for none), then `timed`'s words before the
//! lane's command, one a line.

//! The line the printed start follows, so a log line printed before it is never read as a word.
let PIN_MARK = "pp_speed_pin:"

[export]
def main : int {
    print("{PIN_MARK}\n{pinned_core()}\n")
    for (word in timed(array<string>(), 0l)) {
        print("{word}\n")
    }
    return 0
}
