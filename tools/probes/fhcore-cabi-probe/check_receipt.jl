#!/usr/bin/env julia
# MPL-2.0. Native receipt validation for the disposable probe, not wrapper acceptance.
isdefined(@__MODULE__, :run_cases) || include(joinpath(@__DIR__, "qualify.jl"))

function checked_probe_values(path)
    isfile(path) && filesize(path)>0 || error("missing or empty receipt")
    values = Dict{String,String}()
    for line in eachline(path)
        parts = split(line, '='; limit=2)
        length(parts)==2 || error("malformed receipt line")
        haskey(values, parts[1]) && error("duplicate receipt field: $(parts[1])")
        values[parts[1]]=parts[2]
    end
    for (key, expected) in (
        "probe"=>"ok", "casesRequired"=>string(length(REQUIRED_CASES)+1),
        "casesRecorded"=>string(length(REQUIRED_CASES)+1), "casesFailing"=>"0",
        "abi"=>join(FhcoreCabiProbe.EXPECTED_ABI, "."), "engine"=>FhcoreCabiProbe.EXPECTED_ENGINE,
        "sourceCommit"=>FhcoreCabiProbe.EXPECTED_SOURCE,
        "bundleId"=>FhcoreCabiProbe.EXPECTED_BUNDLE_ID,
        "bundleManifestSha256"=>FhcoreCabiProbe.EXPECTED_BUNDLE_SHA256,
        "headerSha256"=>FhcoreCabiProbe.EXPECTED_HEADER_SHA256)
        get(values,key,"")==expected || error("receipt mismatch: $key")
    end
    for (actual, expected) in (("librarySha256","expectedLibrarySha256"),("faultSha256","expectedFaultSha256"))
        digest=get(values,actual,"")
        occursin(r"^[0-9a-f]{64}$",digest) && digest==get(values,expected,"") || error("unbound artifact: $actual")
    end
    for key in ("hostOs","hostArch","hostLibc","julia")
        !isempty(get(values,key,"")) || error("missing host field: $key")
    end
    return values
end

check_receipt(path) = (checked_probe_values(path); true)

if abspath(PROGRAM_FILE)==@__FILE__
    length(ARGS)==1 || error("usage: check_receipt.jl RECEIPT.properties")
    check_receipt(only(ARGS))
    println("RECEIPT OK: Julia verified required cases, source, bundle and artifact bindings")
end
