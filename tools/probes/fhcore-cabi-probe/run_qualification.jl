#!/usr/bin/env julia
# Disposable C-ABI qualification driver (Julia #20 / #21 preparation).
#
# Usage:
#   julia --project=. run_qualification.jl \
#       --lib /abs/path/libfhcore.dylib \
#       --header /abs/path/fhcore.h \
#       --fixtures-dir /abs/path/fixtures \
#       [--fault-lib /abs/path/libfhcore-fault.dylib] \
#       [--out /abs/path/receipt.json] \
#       [--expect-fail] [--drop-case NAME] [--duplicate-case NAME]
#
# Exit 0 only when every required case is present exactly once and passes.
# `--expect-fail` inverts the verdict and is used by run_negative_controls.jl.
# `--drop-case` deliberately omits a required case and `--duplicate-case` records
# one twice; both exist so the fail-closed manifest can be shown to fail, and are
# control-only hooks.

include(joinpath(@__DIR__, "qualify.jl"))

function main(args)
    opts = parse_cli_args(args)
    res = run_cases(opts)
    ok = res.ok
    verdict = get(opts, "expect-fail", false) ? !ok : ok
    println(stderr, get(opts, "expect-fail", false) ?
            (verdict ? "CONTROL OK (probe failed as required)" : "CONTROL FAILED (probe passed but was required to fail)") :
            (verdict ? "PROBE OK" : "PROBE FAILED"))
    if !verdict
        for (name, r) in sort(collect(res.receipt["cases"]); by = first)
            r["ok"] == false && println(stderr, "  FAIL $name: $(r["detail"])")
        end
    end
    return verdict ? 0 : 1
end

exit(main(ARGS))
