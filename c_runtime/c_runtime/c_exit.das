options gen2

module c_exit public

require daslib/fio
require crt
require c_runtime/c_args

//! The C process-exit protocol: `c_atexit` registers, the handlers run once in LIFO order
//! either on the normal return from `main` (the `[finalize]` walker) or inside `c_exit`,
//! which then flushes every C stream and ends the process with `exit_now` so the code reaches
//! the parent (`exit_now` flushes only stdout and stderr before `_exit`); `c_abort`
//! ends it with code 3 through `_exit`, flushing no stream and running no handler, as glibc's
//! `abort` leaves buffered output unwritten; the code is the MSVC baseline's. The
//! return from `main` also flushes every C stream while the context lives: a buffer the program
//! handed `setvbuf` is das memory, which libc's own flush at process exit would read freed.

var private atexit_list : array<function<() : void>>
var private atexit_ran = false

def c_atexit(f : function<() : void>) : int {
    atexit_list |> push(f)
    return 0
}

def c_run_atexit {
    if (atexit_ran) {
        return
    }
    atexit_ran = true
    var i = length(atexit_list) - 1
    while (i >= 0) {
        invoke(atexit_list[i])
        i--
    }
}

def c_exit(code : int) {
    c_run_atexit()
    unsafe(crt::fflush(null))
    unsafe(exit_now(code))
}

def c_abort {
    crt::c_exit_unflushed(3)
}

//! glibc's `__assert_fail`, which `assert` calls without `NDEBUG` when its expression is zero:
//! glibc's message on stderr (`<program>: <file>:<line>: <function>: Assertion `<expression>'
//! failed.`, `<program>` the base name of `argv[0]` as glibc's `__progname`, and nothing before
//! the file when it is empty), then `c_abort`.
def c_assert_fail(expr, file : uint8?; line : uint; func : uint8?) {
    unsafe {
        let err = crt::c_stderr()
        var program = c_argc() > 0 ? deref(c_argv()) : null
        let slash = program != null ? crt::strrchr(program, '/') : null
        if (slash != null) {
            program = reinterpret<uint8?>(slash) + 1
        }
        if (program != null && deref(program) != 0u8) {
            crt::fputs(program, err)
            crt::fputs(reinterpret<uint8?>(": "), err)
        }
        crt::fputs(file, err)
        crt::fputs(reinterpret<uint8?>(":{int64(line)}: "), err)
        crt::fputs(func, err)
        crt::fputs(reinterpret<uint8?>(": Assertion `"), err)
        crt::fputs(expr, err)
        crt::fputs(reinterpret<uint8?>("' failed.\n"), err)
        crt::fflush(err)
    }
    c_abort()
}

[finalize]
def private c_shutdown {
    c_run_atexit()
    unsafe(crt::fflush(null))
}
