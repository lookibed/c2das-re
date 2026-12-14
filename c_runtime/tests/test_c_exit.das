options gen2
require dastest/testing_boost public
require strings
require daslib/fio
require ../../probes/_daslang_child.das

def program(tail : string) : string =>
    "options gen2\nrequire c_runtime/c_exit\ndef first \{\n    print(\"first\\n\")\n\}\ndef second \{\n    print(\"second\\n\")\n\}\n[export]\ndef main : int \{\n    c_atexit(@@first)\n    c_atexit(@@second)\n    print(\"main\\n\")\n" + tail + "\}\n"

// `program(tail)` with c_runtime/c_args required too
def program_with_args(tail : string) : string => "options gen2\nrequire c_runtime/c_args\n" + slice(program(tail), length("options gen2\n"))

[test]
def test_c_exit(t : T?) {
    t |> run("c_exit runs the handlers LIFO and the process exits with the code") @(t : T?) {
        let r = runtime_child("exit", program("    c_exit(42)\n    return 0\n"), false)
        t |> equal(r.rc, 42)
        t |> equal(r.out, "main\nsecond\nfirst\n")
    }
    t |> run("a normal return from main runs the handlers once through [finalize]") @(t : T?) {
        let r = runtime_child("return", program("    return 7\n"), false)
        t |> equal(r.rc, 7)
        t |> equal(r.out, "main\nsecond\nfirst\n")
    }
    t |> run("a normal return from main flushes every C stream while the context lives, a buffer setvbuf took from das memory included") @(t : T?) {
        let body = "options gen2\nrequire crt\nrequire c_runtime/c_exit\nvar buf : uint8[4096]\n[export]\ndef main : int \{\n    unsafe \{\n        crt::setvbuf(crt::c_stdout(), addr(buf[0]), 0, 4096ul)\n        crt::fputs(reinterpret<uint8?>(\"buffered line\\n\"), crt::c_stdout())\n    \}\n    return 0\n\}\n"
        let r = runtime_child("setvbuf_flush", body, false)
        t |> equal(r.rc, 0)
        t |> equal(r.out, "buffered line\n")
    }
    t |> run("c_assert_fail writes glibc's message to stderr, then exits 3 as c_abort does, running no handler") @(t : T?) {
        let r = runtime_child("assert_fail", program("    unsafe \{\n        c_assert_fail(reinterpret<uint8?>(\"x == 3\"), reinterpret<uint8?>(\"f.c\"), uint(12), reinterpret<uint8?>(\"int main(void)\"))\n    \}\n    return 0\n"), false)
        t |> equal(r.rc, 3)
        t |> equal(r.out, "main\nf.c:12: int main(void): Assertion `x == 3' failed.\n")
    }
    t |> run("c_assert_fail names the program by argv[0]'s base name, as glibc's __progname, and by nothing when argv[0] is empty") @(t : T?) {
        let call = "    unsafe \{\n        c_assert_fail(reinterpret<uint8?>(\"x == 3\"), reinterpret<uint8?>(\"f.c\"), uint(12), reinterpret<uint8?>(\"int main(void)\"))\n    \}\n    return 0\n"
        let named = runtime_child("assert_named", program_with_args("    c_runtime_init(\"/some/dir/prog\")\n" + call), false)
        t |> equal(named.rc, 3)
        t |> equal(named.out, "main\nprog: f.c:12: int main(void): Assertion `x == 3' failed.\n")
        let unnamed = runtime_child("assert_unnamed", program_with_args("    c_runtime_init(\"\")\n" + call), false)
        t |> equal(unnamed.rc, 3)
        t |> equal(unnamed.out, "main\nf.c:12: int main(void): Assertion `x == 3' failed.\n")
    }
    t |> run("c_exit runs the handlers, then flushes every C stream, so a handler's write to the program's own file lands too") @(t : T?) {
        let file = path_join(test_temp_dir(), "exit_flush.txt")
        let body = "options gen2\nrequire crt\nrequire c_runtime/c_exit\nvar f : void?\ndef late \{\n    unsafe \{\n        crt::fputs(reinterpret<uint8?>(\"late\\n\"), f)\n    \}\n\}\n[export]\ndef main : int \{\n    unsafe \{\n        f = crt::fopen(reinterpret<uint8?>(\"{file}\"), reinterpret<uint8?>(\"w\"))\n        crt::fputs(reinterpret<uint8?>(\"early\\n\"), f)\n    \}\n    c_atexit(@@late)\n    c_exit(5)\n    return 0\n\}\n"
        let r = runtime_child("exit_file", body, false)
        t |> equal(r.rc, 5, r.out)
        t |> equal(fread(file), "early\nlate\n")
    }
    t |> run("c_abort leaves what a C stream holds unwritten, as glibc's abort does") @(t : T?) {
        let body = "options gen2\nrequire crt\nrequire c_runtime/c_exit\n[export]\ndef main : int \{\n    unsafe \{\n        crt::fputs(reinterpret<uint8?>(\"before abort\"), crt::c_stdout())\n    \}\n    c_abort()\n    return 0\n\}\n"
        let r = runtime_child("abort_unflushed", body, false)
        t |> equal(r.rc, 3, r.out)
        t |> equal(r.out, "")
    }
    t |> run("c_abort exits 3 and runs no handler") @(t : T?) {
        let r = runtime_child("abort", program("    c_abort()\n    return 0\n"), false)
        t |> equal(r.rc, 3)
        t |> equal(r.out, "main\n")
    }
}
