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
include(joinpath(@__DIR__, "check_receipt.jl"))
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

    for k in ("lib", "header", "fixtures-dir", "fault-lib", "lib-sha256", "fault-sha256", "core-source-root")
        !haskey(opts, k) && error("missing required --$k")
    end

    mktempdir() do tmp
      mktempdir(@__DIR__) do inside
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
        inside_lib = joinpath(inside, bare_name)
        cp(lib, inside_lib)
        notalib = joinpath(tmp, "notalib.dat")
        open(notalib, "w") do io
            write(io, "this is not a shared library\n")
        end

        base = copy(opts)
        pop!(base, "out", nothing)
        pop!(base, "properties-out", nothing)

        # (name, options, expected rejected case, prerequisites that must pass,
        #  working directory for the run, expected manifest reason)
        controls = [
            ("missing-library", merge(base, Dict{String,Any}("lib" => "/nonexistent/libfhcore.dylib")),
             ["library-load"], String[], nothing, nothing),
            ("non-library-file", merge(base, Dict{String,Any}("lib" => notalib)),
             ["library-load"], String[], nothing, nothing),
            ("bare-name-refused", merge(base, Dict{String,Any}("lib" => bare_name)),
             ["library-load"], String[], tmp, nothing),
            ("header-drift", merge(base, Dict{String,Any}("header" => drifted)),
             ["header-pin"], ["library-load"], nothing, nothing),
            ("wrong-abi", merge(base, Dict{String,Any}("lib" => abi_stub, "lib-sha256" => FhcoreCabiProbe.sha256_file(abi_stub))),
             ["abi-identity"], ["library-load", "symbol-presence", "engine-version"], nothing, nothing),
            ("wrong-engine", merge(base, Dict{String,Any}("lib" => ver_stub, "lib-sha256" => FhcoreCabiProbe.sha256_file(ver_stub))),
             ["engine-version"], ["library-load", "symbol-presence", "abi-identity"], nothing, nothing),
            ("missing-fixture", merge(base, Dict{String,Any}("fixtures-dir" => "/nonexistent")),
             ["validate-metadata-valid"],
             ["library-load", "symbol-presence", "abi-identity", "engine-version"], nothing, nothing),
            ("missing-fault-lib", merge(base, Dict{String,Any}("fault-lib" => "")),
             ["panic-boundary"], ["library-load", "symbol-presence", "abi-identity", "engine-version"], nothing, nothing),
            ("wrong-fault-build", merge(base, Dict{String,Any}("fault-lib" => lib)),
             ["panic-boundary"], ["library-load", "symbol-presence", "abi-identity", "engine-version"], nothing, nothing),
            ("dropped-required-case", merge(base, Dict{String,Any}("drop-case" => ["panic-boundary"])),
             ["manifest-fail-closed"], String[], nothing,
             Dict("absent" => "panic-boundary", "failing" => "", "duplicated" => "")),
            ("duplicated-required-case", merge(base, Dict{String,Any}("duplicate-case" => ["panic-boundary"])),
             ["manifest-fail-closed"], String[], nothing,
             Dict("absent" => "", "failing" => "", "duplicated" => "panic-boundary")),
            ("wrong-library-digest", merge(base, Dict{String,Any}("lib-sha256" => "0"^64)),
             ["library-digest"], ["header-pin", "source-pin"], nothing, nothing),
            ("missing-library-pin", merge(base, Dict{String,Any}("lib-sha256" => "")),
             ["library-digest"], ["header-pin", "source-pin"], nothing, nothing),
            ("wrong-fault-digest", merge(base, Dict{String,Any}("fault-sha256" => "0"^64)),
             ["panic-boundary"], ["library-load", "abi-identity", "engine-version", "bundle-identity"], nothing, nothing),
            ("missing-source", merge(base, Dict{String,Any}("core-source-root" => "/nonexistent")),
             ["source-pin"], ["header-pin", "abi-identity"], nothing, nothing),
            ("wrong-bundle", merge(base, Dict{String,Any}("expected-bundle-id" => "fhb-wrong")),
             ["bundle-identity"], ["library-load", "abi-identity", "engine-version", "validate-metadata-valid"], nothing, nothing),
            ("wrong-bundle-manifest", merge(base, Dict{String,Any}("expected-bundle-sha256" => "0"^64)),
             ["bundle-identity"], ["library-load", "abi-identity", "engine-version", "validate-metadata-valid"], nothing, nothing),
            ("zero-recorded-cases", merge(base, Dict{String,Any}("drop-case" => collect(REQUIRED_CASES))),
             ["manifest-fail-closed"], String[], nothing,
             Dict("absent" => join(REQUIRED_CASES, ","), "failing" => "", "duplicated" => "")),
            ("inside-source-library", merge(base, Dict{String,Any}("lib" => inside_lib)),
             ["installed-discovery-outside-source"], ["library-load", "abi-identity", "engine-version", "bundle-identity"], nothing, nothing),
        ]

        failures = String[]
        completed = String[]
        for (name, copts, expected, prereqs, rundir, manifest_expect) in controls
            res = rundir === nothing ? run_cases(copts) : cd(() -> run_cases(copts), rundir)
            cases = res.receipt["cases"]
            # A case that failed only because a dependency was skipped is not the
            # targeted rejection; count it separately.
            rejected = sort([k for (k, v) in cases
                             if v["ok"] == false && !startswith(v["detail"], "skipped")])
            skipped = sort([k for (k, v) in cases
                            if v["ok"] == false && startswith(v["detail"], "skipped")])
            prereq_failures = sort([k for k in prereqs if cases[k]["ok"] != true])
            isolated = any(e -> e in rejected, expected)
            # A manifest control must fail for exactly its declared reason, not
            # because unrelated cases also failed.
            reason_ok = true
            if manifest_expect !== nothing
                detail = cases["manifest-fail-closed"]["detail"]
                for key in ("absent", "failing", "duplicated")
                    m = match(Regex("$key=([^ ]*)"), detail)
                    got = m === nothing ? "" : m.captures[1]
                    got == manifest_expect[key] || (reason_ok = false)
                end
            end
            if res.ok
                println(stderr, "CONTROL FAILED $name: the probe passed a deliberately bad input")
                push!(failures, name)
            elseif !isempty(prereq_failures)
                println(stderr, "CONTROL WEAK $name: prerequisite case(s) did not pass: $prereq_failures")
                push!(failures, name)
            elseif !isolated
                println(stderr, "CONTROL WEAK $name: expected $expected among the rejected cases, " *
                                 "rejected=$rejected skipped=$skipped")
                push!(failures, name)
            elseif !reason_ok
                println(stderr, "CONTROL WEAK $name: the manifest failed for the wrong reason: " *
                                 cases["manifest-fail-closed"]["detail"])
                push!(failures, name)
            else
                push!(completed, name)
                println(stderr, "CONTROL OK $name: failed on $expected")
            end
        end

        # These forged receipt outcomes must fail independently of FFI behavior.
        passed = Dict(n => Dict{String,Any}("ok"=>true, "status"=>"pass", "detail"=>"executed") for n in REQUIRED_CASES)
        manifest_verdict(passed).ok || error("manifest positive control failed")
        for (label, rows) in (
            ("absent-required", Dict(k=>v for (k,v) in passed if k!="panic-boundary")),
            ("zero-required", Dict{String,Any}()),
            ("skipped-required", merge(passed, Dict("panic-boundary"=>Dict{String,Any}("ok"=>true, "status"=>"pass", "detail"=>"skipped: not executed")))),
            ("not-run-required", merge(passed, Dict("panic-boundary"=>Dict{String,Any}("ok"=>true, "detail"=>"not executed", "status"=>"not-run")))),
            ("nonboolean-pass", merge(passed, Dict("panic-boundary"=>Dict{String,Any}("ok"=>1, "status"=>"pass", "detail"=>"executed"))))
        )
            if manifest_verdict(rows).ok
                push!(failures, label)
                println(stderr, "CONTROL FAILED $label")
            else
                push!(completed, label)
                println(stderr, "CONTROL OK $label: native manifest refuses forged outcome")
            end
        end
        for byte in 0x00:0x1f
            FhcoreCabiProbe.json_escape(string(Char(byte))) == "\\u" * string(byte; base=16, pad=4) ||
                error("receipt JSON escape control failed for byte $byte")
        end
        println(stderr, "CONTROL OK receipt-json-c0: 32 control characters escaped")
        push!(completed, "receipt-json-c0")

        properties = joinpath(tmp, "positive.properties")
        positive = run_cases(merge(base, Dict{String,Any}("properties-out"=>properties)))
        positive.ok && check_receipt(properties) || error("positive native receipt check failed")
        original = read(properties, String)
        for (label, text) in (
            ("empty-receipt", ""),
            ("zero-receipt-cases", replace(original, "casesRecorded=18"=>"casesRecorded=0")),
            ("duplicate-receipt-field", original * "probe=ok\n"),
            ("missing-receipt-bundle", join(filter(l->!startswith(l,"bundleId="),split(original,'\n')),'\n')),
            ("wrong-receipt-digest", replace(original, "expectedLibrarySha256=" * base["lib-sha256"]=>"expectedLibrarySha256=" * "0"^64)))
            text != original || error("vacuous receipt mutation: $label")
            bad = joinpath(tmp, label)
            write(bad, text)
            refused = false
            try
                check_receipt(bad)
            catch
                refused = true
            end
            refused || error("receipt guard accepted $label")
            push!(completed, label)
            println(stderr, "CONTROL OK $label: Julia receipt guard refused")
        end

        length(completed)==30 && length(unique(completed))==30 ||
            error("required controls missing, duplicated or not executed: $(length(completed))/30")
        if haskey(opts, "out")
            open(opts["out"], "w") do io
                FhcoreCabiProbe.json_emit(io, Dict("probe"=>"fhcore-cabi-probe controls v2",
                    "required"=>30, "passed"=>completed, "failures"=>failures,
                    "artifact"=>positive.receipt["artifact"], "host"=>positive.receipt["host"]))
                println(io)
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
end

exit(main(ARGS))
