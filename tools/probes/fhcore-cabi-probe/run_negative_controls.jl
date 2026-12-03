#!/usr/bin/env julia
# Negative controls for the disposable C-ABI qualification probe.
#
# Each control runs the *same* case runner with one deliberately bad input and
# requires it to fail closed. A control that unexpectedly passes is itself a
# failure. Run after run_qualification.jl:
#
#   julia --project=. run_negative_controls.jl \
#       --lib /abs/libfhcore.dylib --header /abs/fhcore.h \
#       --fixtures-dir /abs/fixtures --fault-lib /abs/libfhcore-fault.dylib
#
# Exit 0 only when every control failed for the expected reason.

include(joinpath(@__DIR__, "qualify.jl"))
using .FhcoreCabiProbe

function build_stub(dir, name, defs)
    src = joinpath(@__DIR__, "controls", "stub_fhcore.c")
    out = joinpath(dir, name)
    flags = Sys.isapple() ? ["-dynamiclib"] : ["-shared", "-fPIC"]
    cmd = `cc $flags -o $out $src $defs`
    run(cmd)
    return out
end

function main(args)
    opts = parse_cli_args(args)
    lib = get(opts, "lib", "")
    header = get(opts, "header", "")
    fixtures = get(opts, "fixtures-dir", "")
    faultlib = get(opts, "fault-lib", "")

    for k in ("lib", "header", "fixtures-dir", "fault-lib")
        !haskey(opts, k) && error("missing required --$k")
    end

    mktempdir() do tmp
        abi_stub = build_stub(tmp, Sys.isapple() ? "libfhcore-abi03.dylib" : "libfhcore-abi03.so",
                              ["-DSTUB_ABI_MINOR=3"])
        ver_stub = build_stub(tmp, Sys.isapple() ? "libfhcore-ver999.dylib" : "libfhcore-ver999.so",
                              ["-DSTUB_ENGINE=\"9.9.9\""])
        drifted = joinpath(tmp, "drifted-fhcore.h")
        open(drifted, "w") do io
            write(io, read(header, String))
            write(io, "\n/* one byte of drift */\n")
        end
        if read(drifted, String) == read(header, String)
            error("the drifted header control is a vacuous no-op: zero bytes changed")
        end

        # Put a real, loadable library in the working directory under the bare
        # platform name. Before the absolute-path check moved in front of
        # `abspath`, `dlopen` resolved exactly this name against the cwd; the
        # control now proves the refusal happens even when the file is there.
        bare_name = Sys.isapple() ? "libfhcore.dylib" : "libfhcore.so"
        cp(lib, joinpath(tmp, bare_name))

        base = Dict{String,Any}("lib" => lib, "header" => header,
                                "fixtures-dir" => fixtures, "fault-lib" => faultlib)

        # (name, options, expected failing case, working directory for the run)
        controls = [
            ("missing-library", merge(base, Dict{String,Any}("lib" => "/nonexistent/libfhcore.dylib")),
             ["library-load"], nothing),
            ("bare-name-refused", merge(base, Dict{String,Any}("lib" => bare_name)),
             ["library-load"], tmp),
            ("header-drift", merge(base, Dict{String,Any}("header" => drifted)),
             ["header-pin"], nothing),
            ("wrong-abi", merge(base, Dict{String,Any}("lib" => abi_stub)),
             ["abi-identity"], nothing),
            ("wrong-engine", merge(base, Dict{String,Any}("lib" => ver_stub)),
             ["engine-version"], nothing),
            ("missing-fixture", merge(base, Dict{String,Any}("fixtures-dir" => "/nonexistent")),
             ["validate-metadata-valid"], nothing),
            ("missing-fault-lib", merge(base, Dict{String,Any}("fault-lib" => "")),
             ["panic-boundary"], nothing),
            ("dropped-required-case", merge(base, Dict{String,Any}("drop-case" => ["panic-boundary"])),
             ["manifest-fail-closed"], nothing),
            ("duplicated-required-case", merge(base, Dict{String,Any}("duplicate-case" => ["panic-boundary"])),
             ["manifest-fail-closed"], nothing),
        ]

        failures = String[]
        for (name, copts, expected, rundir) in controls
            res = rundir === nothing ? run_cases(copts) : cd(() -> run_cases(copts), rundir)
            failed_cases = sort([k for (k, v) in res.receipt["cases"] if v["ok"] == false])
            isolated = any(e -> e in failed_cases, expected)
            if res.ok
                println(stderr, "CONTROL FAILED $name: the probe passed a deliberately bad input")
                push!(failures, name)
            elseif !isolated
                println(stderr, "CONTROL WEAK $name: failed, but not on the expected case $expected (failed: $failed_cases)")
                push!(failures, name)
            else
                println(stderr, "CONTROL OK $name: failed on $expected")
            end
        end

        if isempty(failures)
            println(stderr, "ALL CONTROLS BEHAVED")
            return 0
        end
        println(stderr, "CONTROL FAILURES: " * join(failures, ","))
        return 1
    end
end

exit(main(ARGS))
