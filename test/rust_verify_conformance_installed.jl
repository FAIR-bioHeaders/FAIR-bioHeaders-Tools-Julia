# Installed released-format conformance acceptance through the opt-in Rust verifier.
#
# Selection is derived from the frozen v0.6.0 manifest before any Rust call. The
# reference ledger records the accepted input digests and dispositions; it is
# regression evidence, not the selector. The D9 retirement-crosswalk adjustment
# from src/conformance.jl applies identically here: bytes-verified swap to the
# canonical counterpart, or the valid->invalid R4 retype with an independently
# executed (and here independently Rust-verified) counterpart predicate.

using FAIRBioHeaders
using Libdl
using SHA
using Test

const JSON = FAIRBioHeaders.JSON

include(joinpath(@__DIR__, "..", "tools", "probes", "fhcore-cabi-probe", "check_receipt.jl"))

const SUITE_SHA256 = "cdbb79b1fbfda52b27a9f54b73d3bae1efb662efcbb4c41ba02b9e3be40a51e1"
const SUITE_SPEC_COMMIT = "0ae18b00ee4bd71ab2dc28bae706b0f9d195076b"
const SUITE_VECTORS = 291
const ELIGIBLE_FORMATS = ("fasta", "gfa", "fhp-fasta", "fhgff3")
const ELIGIBLE_VECTORS = 228
const EXPECTED_ELIGIBLE_BY_CONTAINER = Dict("fasta" => 98, "gfa" => 56,
                                            "fhp-fasta" => 36, "fhgff3" => 38)
const EXPECTED_ELIGIBLE_BY_TRANSPORT = Dict("plain" => 217, "gzip" => 7, "bgzf" => 4)
const EXPECTED_ELIGIBLE_BY_OUTCOME = Dict("valid" => 57, "invalid" => 167, "unsupported" => 4)
const EXPECTED_EXCLUSIONS = Dict("jsonld" => 37, "microdata" => 26)
const REQUIRED = ("partition", "ledger", "valid", "invalid", "unsupported",
                  "transport", "contract-selection", "diagnostics", "fixture-identity",
                  "gc-ownership", "fallback-controls", "receipt-controls",
                  "fhp-lane", "fhgff3-lane")

mutable struct LedgerEntry
    id::String
    file::String
    container::String
    transport::String
    expected::String
    outcome::String
    firstRule::Union{String,Nothing}
    policy::String
    fileSha256::String
    stated::Union{String,Nothing}
    computed::Union{String,Nothing}
end

LedgerEntry(r::AbstractDict) = LedgerEntry(
    string(r["id"]), string(r["file"]), string(r["container"]), string(r["transport"]),
    string(r["expected"]), string(r["outcome"]),
    r["firstRule"] === nothing || r["firstRule"] === missing ? nothing : string(r["firstRule"]),
    string(get(r, "policy", "")),
    string(r["fileSha256"]), r["stated"] === missing || r["stated"] === nothing ? nothing : string(r["stated"]),
    r["computed"] === missing || r["computed"] === nothing ? nothing : string(r["computed"]),
)

function record_case(f, cases, name)
    haskey(cases, name) && error("duplicate required conformance case: $name")
    result = @testset "$name" begin
        f()
    end
    cases[name] = (result.n_passed, length(result.results))
    nothing
end

function check_cases(cases)
    Set(keys(cases)) == Set(REQUIRED) || error("missing or extra required Rust conformance cases")
    for name in REQUIRED
        passed, pending = cases[name]
        passed > 0 || error("zero assertions in required conformance case: $name")
        iszero(pending) || error("skipped or unfinished assertions in required conformance case: $name")
    end
    nothing
end

function validate_vector_ids(vectors)
    ids = [string(v["id"]) for v in vectors]
    length(ids) == SUITE_VECTORS || error("manifest vector count is $(length(ids)), expected $SUITE_VECTORS")
    length(unique(ids)) == length(ids) || error("duplicate conformance vector IDs")
    ids
end

transport_of(v::AbstractDict) = get(v, "compressed", false) == true ?
    string(get(v, "compression", "gzip")) : "plain"

function citation_class(schema::AbstractString)
    if occursin(r"\Ahttps://w3id\.org/fair-bioheaders/(?:fhr|fhp|fhgff3)/v[0-9]+\.[0-9]+\.[0-9]+/?\z", schema)
        return "w3id-release"
    elseif occursin(r"\Ahttps://raw\.githubusercontent\.com/FAIR-bioHeaders/(?:FHR|FAIR-bioHeaders)-Specification/main/(?:fhr|fhp|fhgff3)\.json\z", schema)
        return "raw-main"
    elseif occursin(r"\Ahttps://raw\.githubusercontent\.com/FAIR-bioHeaders/(?:FHR|FAIR-bioHeaders)-Specification/[^/]+(?:/[^/]+)?/(?:fhr|fhp|fhgff3)\.json\z", schema)
        return "raw-ref"
    else
        return "other-or-unknown"
    end
end

# The D9 retirement crosswalk of src/conformance.jl, applied here with the same
# byte verification: old bytes must still hash to the recorded digest and the
# canonical counterpart to its own. A retired VALID vector keeps running its
# ORIGINAL bytes and is retyped invalid under rule R4 (the counterpart then
# serves as an independently executed predicate, run below through rust_verify
# rather than the native reader); any other retired vector runs its
# counterpart. Policy labels travel into the ledger records.
crosswalk_cases() = JSON.parsefile(
    joinpath(@__DIR__, "..", "references", "retirement-crosswalk.json"))["cases"]

function d9_adjust(suite::AbstractString, crosswalk, v::AbstractDict)
    retired = filter(x -> x["id"] == v["id"], crosswalk)
    isempty(retired) && return Dict{String,Any}(v), "", nothing
    r = only(retired)
    bytes2hex(open(sha256, joinpath(suite, v["file"]))) == r["oldSha256"] ||
        error("retired source bytes differ: $(v["id"])")
    replacement = normpath(joinpath(@__DIR__, "..", "references", "canonical-counterparts",
                                    r["replacementFile"]))
    bytes2hex(open(sha256, replacement)) == r["replacementSha256"] ||
        error("replacementSha256 mismatch: $(v["id"])")
    current = Dict{String,Any}(v)
    current["file"] = replacement
    # Valid replacements change their self-checksum when canonicalizing a parent.
    current["checksum"] = nothing
    if v["expected"] == "valid"
        w = Dict{String,Any}(v)
        w["expected"] = "invalid"
        w["rule"] = "R4"
        predicate = Dict{String,Any}(v)
        predicate["file"] = replacement
        predicate["checksum"] = nothing
        return w, "D9-R4; independently passed canonical counterpart=" * string(r["replacedBy"]), predicate
    end
    return current, "D9-counterpart=" * string(r["replacedBy"]), nothing
end

"Where an executed file lives: suite-relative, or `package:` under the installed package."
exec_path(suite::AbstractString, loaded::AbstractString, file::AbstractString) =
    startswith(file, "package:") ? joinpath(loaded, chop(file; head = 8, tail = 0)) :
    joinpath(suite, file)

"Read the root `schema` citation for selection accounting only; this is not a verdict."
function manifest_schema(suite::AbstractString, v::AbstractDict)
    # Both FASTA containers (plain FHR and FHP) prefix their header lines with
    # ";~"; GFA and GFF3 use "#~".
    prefix = string(v["format"]) in ("fasta", "fhp-fasta") ? ";~schema: " : "#~schema: "
    bytes = try
        FAIRBioHeaders.read_file_bytes(joinpath(suite, v["file"]))
    catch e
        @warn "eligible fixture cannot be inspected for contract accounting" id=v["id"] exception=(e, catch_backtrace())
        return nothing
    end
    head = String(bytes[1:min(end, 1 << 20)])
    for line in split(head, r"\r\n|\r|\n")
        startswith(line, prefix) || continue
        return strip(replace(String(line[(ncodeunits(prefix) + 1):end]), r"^[\"']|[\"']$" => ""))
    end
    nothing
end

function partition(suite::AbstractString, vectors)
    validate_vector_ids(vectors)
    eligible_raw = Vector{Any}(filter(v -> v["format"] in ELIGIBLE_FORMATS, vectors))
    length(eligible_raw) == ELIGIBLE_VECTORS ||
        error("eligible released byte-oriented count is $(length(eligible_raw)), expected $ELIGIBLE_VECTORS")
    ids = [string(v["id"]) for v in eligible_raw]
    length(unique(ids)) == ELIGIBLE_VECTORS || error("duplicate eligible conformance IDs")
    crosswalk = crosswalk_cases()

    plan = Dict{String,Any}[]
    counts = Dict{String,Int}()
    bump(key) = counts[key] = get(counts, key, 0) + 1
    for raw in eligible_raw
        effective, policy, predicate = d9_adjust(suite, crosswalk, raw)
        exec_file = string(effective["file"])
        exec_label = isabspath(exec_file) ?
            "package:references/canonical-counterparts/" *
                relpath(exec_file, joinpath(@__DIR__, "..", "references", "canonical-counterparts")) :
            exec_file
        push!(plan, Dict{String,Any}("id" => string(raw["id"]), "raw" => raw,
                                     "effective" => effective, "policy" => policy,
                                     "predicate" => predicate, "exec_file" => exec_file,
                                     "exec_label" => exec_label))
        bump("container:" * string(raw["format"]))
        bump("transport:" * transport_of(raw))
        bump("expected:" * string(get(effective, "result", effective["expected"])))
        schema = manifest_schema(suite, raw)
        bump("contract:" * (schema === nothing ? "no-readable-header" : citation_class(schema)))
    end
    exclusions = Dict{String,Int}()
    for v in vectors
        v["format"] in ELIGIBLE_FORMATS && continue
        key = string(v["format"])
        exclusions[key] = get(exclusions, key, 0) + 1
    end
    plan, counts, exclusions
end

function outcome_of(result::VerifyResult)
    result.ok && return "valid"
    any(n -> occursin("unsupported schema version", n), result.not_checked) &&
        isempty(result.errors) && return "unsupported"
    any(s -> startswith(s, "LIMIT."), result.errors) && return "limit"
    return "invalid"
end

const CONTRACT_RULES = Set(["R15", "V1", "V2", "V3", "V5", "V6", "P1", "P2", "G2", "G3"])

function diagnostic_has_rule(result::VerifyResult, rule::AbstractString; warnings::Bool = false)
    strings = warnings ? result.warnings : result.errors
    any(s -> occursin("(rule $rule)", s) || startswith(s, "$rule.") || startswith(s, "$rule:"), strings)
end

function is_contract_finding(s::AbstractString)
    # Engine contract findings arrive shaped "SCHEMA.fhr: ..." (unlabeled schema
    # violations) or "P1.schema: ..."/"G2.schema: ..." (schema violations the
    # engine attributes to a named contract rule); the FHP/FHGFF3 contract
    # prefixes mirror the native reader's wording in src/conformance.jl.
    startswith(s, "SCHEMA.") || occursin("(rule R15)", s) ||
        occursin(r"\A[A-Z][A-Z0-9]+\.schema: ", s) ||
        occursin(r"\A(?:FHR|FHP|FHGFF3) [^ ]+ \([^)]*\.json\):", s)
end

function breaks_rule(result::VerifyResult, rule::AbstractString)
    rule = String(rule)
    rule in CONTRACT_RULES && return any(is_contract_finding, result.errors)
    diagnostic_has_rule(result, rule) && return true
    rule in ("R1", "R4") && return diagnostic_has_rule(result, "R3")
    # src/verify.jl documents rule G1 as naming the same break rule R10 reports
    # in a GFF3 file ("a #~ line follows a feature line or ##FASTA"); the engine
    # words that diagnostic under R10, so the labels are equivalent here.
    rule == "G1" && return diagnostic_has_rule(result, "R10")
    false
end

function comparator_control(v::AbstractDict, result::VerifyResult)
    fails = String[]
    compare_expectation!(fails, v, result)
    fails
end

function control_message(f::Function)
    try
        f()
        return "ACCEPTED"
    catch e
        return sprint(showerror, e)
    end
end

function ledger_matches(p::AbstractDict, result::VerifyResult, entry::LedgerEntry)
    entry.id == p["id"] && entry.file == p["exec_label"] &&
        entry.container == string(p["raw"]["format"]) &&
        entry.transport == transport_of(p["raw"]) &&
        entry.expected == string(p["effective"]["expected"]) &&
        entry.outcome == outcome_of(result) &&
        entry.firstRule == first_rule(result.errors) && entry.stated == result.stated &&
        entry.computed == result.computed && entry.policy == p["policy"]
end

function first_rule(strings)
    for s in strings
        m = match(r"\A([A-Za-z0-9]+)\.", s)
        m !== nothing && return String(m.captures[1])
    end
    nothing
end

function compare_expectation!(failures, v::AbstractDict, result::VerifyResult)
    if v["expected"] == "valid"
        result.ok || push!(failures, "$(v["id"]): expected valid, got $(outcome_of(result)): $(join(vcat(result.errors, result.not_checked), "; "))")
        if haskey(v, "checksum") && !isnothing(v["checksum"])
            result.stated == result.computed == v["checksum"] ||
                push!(failures, "$(v["id"]): checksum stated=$(something(result.stated, "none")) computed=$(something(result.computed, "none")) expected=$(v["checksum"])")
        end
        md = something(result.metadata, Dict{String,Any}())
        for (key, want) in get(v, "metadata", Dict{String,Any}())
            have = get(md, String(key), :absent)
            have === :absent && push!(failures, "$(v["id"]): metadata.$key missing")
            FAIRBioHeaders.json_equal(have, want) ||
                push!(failures, "$(v["id"]): metadata.$key got $(JSON.json(have)), expected $(JSON.json(want))")
        end
        for warning in get(v, "warnings", String[])
            diagnostic_has_rule(result, String(warning); warnings = true) ||
                push!(failures, "$(v["id"]): expected $warning warning")
        end
    else
        result.ok && push!(failures, "$(v["id"]): expected invalid, got valid")
        if get(v, "result", nothing) == "unsupported-version"
            outcome_of(result) == "unsupported" ||
                push!(failures, "$(v["id"]): expected typed unsupported-version, got $(outcome_of(result))")
        else
            rule = get(v, "rule", nothing)
            outcome = outcome_of(result)
            if rule === nothing
                outcome in ("invalid", "unsupported") ||
                    push!(failures, "$(v["id"]): expected invalid, got $outcome")
            else
                breaks_rule(result, String(rule)) ||
                    push!(failures, "$(v["id"]): expected rule $rule, got $outcome: $(join(result.errors, "; "))")
            end
        end
    end
    nothing
end

function verify_fixtures!(suite::AbstractString, loaded::AbstractString, plan, ledger)
    missing = String[]
    changed = String[]
    for p in plan
        id = p["id"]
        file = exec_path(suite, loaded, p["exec_label"])
        isfile(file) || push!(missing, id)
        haskey(ledger, id) || push!(changed, id)
        if isfile(file) && haskey(ledger, id)
            digest = bytes2hex(open(sha256, file))
            digest == ledger[id].fileSha256 || push!(changed, "$id expected $(ledger[id].fileSha256), got $digest")
        end
    end
    isempty(missing) || error("missing eligible Rust conformance fixtures: $(join(missing, ", "))")
    isempty(changed) || error("eligible Rust conformance fixture drift: $(join(changed, ", "))")
    nothing
end

function load_ledger(path)
    isfile(path) || error("missing installed Rust conformance ledger: $path")
    raw = JSON.parsefile(path)
    raw isa AbstractDict || error("Rust conformance ledger is not an object")
    raw["specCommit"] == SUITE_SPEC_COMMIT || error("ledger suite commit mismatch")
    raw["manifestSha256"] == SUITE_SHA256 || error("ledger manifest digest mismatch")
    raw["engine"] == FAIRBioHeaders.FHCORE_ENGINE_VERSION || error("ledger engine identity mismatch")
    raw["coreRevision"] == "b1f1468eee8a6594a2d699137780fcca90faa74a" || error("ledger core revision mismatch")
    entries = LedgerEntry.(raw["records"])
    ids = [e.id for e in entries]
    length(ids) == ELIGIBLE_VECTORS || error("ledger has $(length(ids)) records, expected $ELIGIBLE_VECTORS")
    length(unique(ids)) == length(ids) || error("duplicate ledger IDs")
    raw, Dict(e.id => e for e in entries)
end

function run_installed(package, library, sha, properties, probe_properties, suite, mode = nothing)
    loaded = realpath(pkgdir(FAIRBioHeaders))
    loaded == realpath(package) || error("wrong installed package loaded")
    isabspath(library) || error("the required installed library path is relative")
    pwdpath = realpath(pwd())
    !startswith(pwdpath, loaded * Base.Filesystem.path_separator) && pwdpath != loaded ||
        error("installed Rust conformance must run outside the package")
    isfile(library) || error("missing required installed libfhcore")
    bytes2hex(open(sha256, library)) == sha || error("installed library digest mismatch")
    ispath(properties) && error("installed acceptance requires a fresh receipt path")
    observed = checked_probe_values(probe_properties)
    observed["librarySha256"] == sha || error("probe and installed library differ")
    engine = fh_engine_version(; library, sha256 = sha)
    engine == observed["engine"] || error("probe and installed engine differ")
    ledger_path = joinpath(loaded, "test", "reference", "rust-verify-released-v0.6.0-ledger.json")
    update_ledger = mode == "--update-ledger"

    manifest_path = joinpath(suite, "manifest.json")
    isfile(manifest_path) || error("named conformance suite has no manifest: $suite")
    manifest_digest = bytes2hex(open(sha256, manifest_path))
    manifest_digest == SUITE_SHA256 ||
        error("conformance manifest digest mismatch: expected $SUITE_SHA256, got $manifest_digest")
    manifest = JSON.parsefile(manifest_path)
    manifest["specification"] == "docs/FORMAT.md" ||
        error("conformance specification source mismatch: $(manifest["specification"])")
    vectors = manifest["vectors"]
    plan, counts, exclusions = partition(suite, vectors)
    for key in ("container:fasta" => 98, "container:gfa" => 56, "container:fhp-fasta" => 36,
                "container:fhgff3" => 38, "transport:plain" => 217,
                "transport:gzip" => 7, "transport:bgzf" => 4, "expected:valid" => 57,
                "expected:invalid" => 167, "expected:unsupported-version" => 4)
        counts[key[1]] == key[2] || error("eligible partition drift at $(key[1]): $(counts[key[1]]) != $(key[2])")
    end
    exclusions == EXPECTED_EXCLUSIONS || error("eligible conformance exclusions drift: $(exclusions)")

    sorted = sort(plan; by = p -> p["id"])
    results = Dict{String,VerifyResult}()
    failures = String[]
    for p in sorted
        id = p["id"]
        if p["predicate"] !== nothing
            # The D9 predicate for a retired valid vector: the canonical
            # counterpart must verify as valid, here through the ENGINE, the
            # same independent-oracle role it plays under the native reader.
            pred = p["predicate"]
            pred_result = rust_verify(string(pred["file"]); library, sha256 = sha,
                                      profile = FAIRBioHeaders.FHCORE_JULIA_FHR_PROFILE)
            pred_failures = String[]
            compare_expectation!(pred_failures, pred, pred_result)
            isempty(pred_failures) ||
                error("canonical counterpart predicate failed: $id: " * join(pred_failures, "; "))
        end
        file = p["exec_file"]
        isabspath(file) || (file = joinpath(suite, file))
        results[id] = rust_verify(file; library, sha256 = sha,
                                  profile = FAIRBioHeaders.FHCORE_JULIA_FHR_PROFILE)
        compare_expectation!(failures, p["effective"], results[id])
    end

    if update_ledger
        isempty(failures) || error("cannot generate the Rust conformance ledger while manifest expectations fail:\n" * join(failures, "\n"))
        records = [Dict(
            "id" => p["id"], "file" => p["exec_label"], "container" => string(p["raw"]["format"]),
            "transport" => transport_of(p["raw"]), "expected" => string(p["effective"]["expected"]),
            "outcome" => outcome_of(results[p["id"]]),
            "firstRule" => first_rule(results[p["id"]].errors),
            "policy" => p["policy"],
            "fileSha256" => bytes2hex(open(sha256, isabspath(p["exec_file"]) ? p["exec_file"] : joinpath(suite, p["exec_file"]))),
            "stated" => results[p["id"]].stated,
            "computed" => results[p["id"]].computed,
        ) for p in sorted]
        open(ledger_path, "w") do io
            JSON.print(io, Dict(
                "specCommit" => SUITE_SPEC_COMMIT, "manifestSha256" => SUITE_SHA256,
                "engine" => engine, "coreRevision" => observed["sourceCommit"],
                "bundle" => observed["bundleId"],
                "bundleManifestSha256" => observed["bundleManifestSha256"],
                "records" => records), 2)
        end
        error("Rust conformance ledger generated; rerun without --update-ledger for acceptance")
    end

    _, ledger = load_ledger(ledger_path)
    verify_fixtures!(suite, loaded, plan, ledger)
    cases = Dict{String,Tuple{Int,Int}}()

    record_case(cases, "partition") do
        @test length(plan) == ELIGIBLE_VECTORS
        @test length(unique([p["id"] for p in plan])) == ELIGIBLE_VECTORS
        @test all(counts["container:$f"] == n for (f, n) in EXPECTED_ELIGIBLE_BY_CONTAINER)
        @test all(counts["transport:$t"] == n for (t, n) in EXPECTED_ELIGIBLE_BY_TRANSPORT)
        @test !any(p -> p["raw"]["format"] in ("jsonld", "microdata"), plan)
        @test count(p -> !isempty(p["policy"]), plan) == 69
    end

    by_outcome = Dict{String,Vector{String}}()
    for (id, r) in results
        push!(get!(by_outcome, outcome_of(r), String[]), id)
    end

    record_case(cases, "ledger") do
        @test isempty(failures)
        @test length(results) == ELIGIBLE_VECTORS
        @test all(length(get(by_outcome, outcome, String[])) == n for (outcome, n) in EXPECTED_ELIGIBLE_BY_OUTCOME)
        for p in sorted
            id = p["id"]
            @test ledger[id].id == id
            @test ledger[id].file == p["exec_label"]
            @test ledger[id].container == string(p["raw"]["format"])
            @test ledger[id].transport == transport_of(p["raw"])
            @test ledger[id].expected == string(p["effective"]["expected"])
            @test ledger[id].outcome == outcome_of(results[id])
            @test ledger[id].firstRule == first_rule(results[id].errors)
            @test ledger[id].policy == p["policy"]
            @test ledger[id].stated == results[id].stated
            @test ledger[id].computed == results[id].computed
            @test ledger_matches(p, results[id], ledger[id])
        end
    end

    record_case(cases, "valid") do
        ids = get(by_outcome, "valid", String[])
        @test length(ids) == EXPECTED_ELIGIBLE_BY_OUTCOME["valid"]
        @test all(id -> results[id].ok && results[id].stated == results[id].computed, ids)
        @test all(id -> isempty(results[id].errors) && isempty(results[id].not_checked), ids)
    end

    record_case(cases, "invalid") do
        ids = get(by_outcome, "invalid", String[])
        @test length(ids) == EXPECTED_ELIGIBLE_BY_OUTCOME["invalid"]
        @test all(id -> !results[id].ok && !isempty(results[id].errors), ids)
        @test all(id -> isempty(results[id].not_checked), ids)
    end

    record_case(cases, "unsupported") do
        ids = get(by_outcome, "unsupported", String[])
        @test length(ids) == EXPECTED_ELIGIBLE_BY_OUTCOME["unsupported"]
        @test all(id -> !results[id].ok && isempty(results[id].errors), ids)
        @test all(id -> any(n -> occursin("unsupported schema version", n), results[id].not_checked), ids)
    end

    record_case(cases, "transport") do
        for (transport, expected) in EXPECTED_ELIGIBLE_BY_TRANSPORT
            ids = [p["id"] for p in plan if transport_of(p["raw"]) == transport]
            @test length(ids) == expected
            @test all(id -> results[id].kind == ledger[id].container, ids)
        end
    end

    record_case(cases, "contract-selection") do
        @test all(counts["contract:$x"] > 0 for x in ("w3id-release", "raw-main", "raw-ref", "other-or-unknown"))
        @test get(counts, "contract:w3id-release", 0) == 202
        @test get(counts, "contract:raw-main", 0) == 15
        @test get(counts, "contract:raw-ref", 0) == 5
        @test get(counts, "contract:other-or-unknown", 0) == 2
        missing_header = [p["id"] for p in plan if manifest_schema(suite, p["raw"]) === nothing]
        @test length(missing_header) == 4
        @test all(id -> haskey(results, id), missing_header)
        @test all(id -> outcome_of(results[id]) in ("valid", "invalid", "unsupported"), missing_header)
        @test all(p -> results[p["id"]].kind == p["raw"]["format"], plan)
    end

    record_case(cases, "diagnostics") do
        invalid = get(by_outcome, "invalid", String[])
        @test all(id -> !isempty(results[id].errors), invalid)
        @test any(id -> any(s -> startswith(s, "R3.checksum-mismatch"), results[id].errors), invalid)
        @test any(id -> any(s -> startswith(s, "R6."), results[id].errors), invalid)
        @test any(id -> any(s -> startswith(s, "R12."), results[id].errors), invalid)
        @test any(id -> any(s -> startswith(s, "R15."), results[id].errors), invalid)
    end

    fhp_ids = [p["id"] for p in plan if p["raw"]["format"] == "fhp-fasta"]
    record_case(cases, "fhp-lane") do
        @test length(fhp_ids) == EXPECTED_ELIGIBLE_BY_CONTAINER["fhp-fasta"]
        @test count(id -> outcome_of(results[id]) == "valid", fhp_ids) == 1
        @test count(id -> outcome_of(results[id]) == "invalid", fhp_ids) == 34
        @test count(id -> outcome_of(results[id]) == "unsupported", fhp_ids) == 1
        @test count(p -> p["raw"]["format"] == "fhp-fasta" && startswith(p["policy"], "D9-R4"), plan) == 13
        @test count(p -> p["raw"]["format"] == "fhp-fasta" && startswith(p["policy"], "D9-counterpart"), plan) == 21
        # Parent-checksum semantics (rules P1/P2 and the R4 slot check) must be
        # visible as engine contract findings, exactly like the native reader.
        @test any(id -> any(s -> occursin("(rule P1)", s) || startswith(s, "P1."), results[id].errors), fhp_ids)
        @test any(id -> any(s -> occursin("(rule P2)", s) || startswith(s, "P2.") ||
                            startswith(s, "SCHEMA."), results[id].errors), fhp_ids)
        @test any(id -> any(s -> startswith(s, "R4."), results[id].errors), fhp_ids)
        @test all(p -> results[p["id"]].kind == "fhp-fasta",
                  [p for p in plan if p["raw"]["format"] == "fhp-fasta"])
    end

    fhgff3_ids = [p["id"] for p in plan if p["raw"]["format"] == "fhgff3"]
    record_case(cases, "fhgff3-lane") do
        @test length(fhgff3_ids) == EXPECTED_ELIGIBLE_BY_CONTAINER["fhgff3"]
        @test count(id -> outcome_of(results[id]) == "valid", fhgff3_ids) == 1
        @test count(id -> outcome_of(results[id]) == "invalid", fhgff3_ids) == 36
        @test count(id -> outcome_of(results[id]) == "unsupported", fhgff3_ids) == 1
        @test count(p -> p["raw"]["format"] == "fhgff3" && startswith(p["policy"], "D9-R4"), plan) == 17
        @test count(p -> p["raw"]["format"] == "fhgff3" && startswith(p["policy"], "D9-counterpart"), plan) == 18
        # GFF3 directives and header placement must be reported by the engine's
        # framing/schema layers: G1 (same break as R10), G2, G3 as named or as
        # contract findings. Feature bodies and FHGM model evidence are NOT part
        # of a released header verification and must never appear as such here.
        @test any(id -> any(s -> startswith(s, "R10.") || occursin("(rule G1)", s), results[id].errors), fhgff3_ids)
        @test any(id -> any(s -> occursin("(rule G2)", s) || startswith(s, "G2.") ||
                            occursin("(rule G3)", s) || startswith(s, "G3.") ||
                            startswith(s, "SCHEMA."), results[id].errors), fhgff3_ids)
        @test all(!any(s -> startswith(s, "MODEL."), results[id].errors) for id in fhgff3_ids)
        @test all(isnothing(results[id].fhgm) for id in fhgff3_ids)
    end

    record_case(cases, "fixture-identity") do
        @test length(ledger) == ELIGIBLE_VECTORS
        @test all(isfile(exec_path(suite, loaded, e.file)) for e in values(ledger))
    end

    record_case(cases, "gc-ownership") do
        byfmt = Dict{String,Vector{String}}()
        for p in plan
            outcome_of(results[p["id"]]) == "valid" || continue
            push!(get!(byfmt, p["raw"]["format"], String[]), p["id"])
        end
        sample = vcat(sort(byfmt["fasta"])[1:5], sort(byfmt["gfa"])[1:2],
                      sort(byfmt["fhp-fasta"])[1:1], sort(byfmt["fhgff3"])[1:1])
        retained = [results[id] for id in sample]
        GC.gc()
        for (id, r) in zip(sample, retained)
            @test r.ok
            @test r.stated == r.computed
            @test !isnothing(r.metadata)
        end
    end

    record_case(cases, "fallback-controls") do
        file = exec_path(suite, loaded, first(sorted)["exec_label"])
        @test_throws ArgumentError("libfhcore requires an absolute path") rust_verify(
            file; library = basename(library), sha256 = sha,
            profile = FAIRBioHeaders.FHCORE_JULIA_FHR_PROFILE)
        @test_throws ArgumentError("libfhcore SHA-256 mismatch") rust_verify(
            file; library, sha256 = "0"^64, profile = FAIRBioHeaders.FHCORE_JULIA_FHR_PROFILE)
        @test_throws ArgumentError("unsupported Rust engine profile: not-a-profile") rust_verify(
            file; library, sha256 = sha, profile = "not-a-profile")
        @test_throws ErrorException check_cases(Dict{String,Tuple{Int,Int}}(k => (k == "ledger" ? (0, 0) : (1, 0)) for k in REQUIRED))
        @test_throws ErrorException check_cases(delete!(Dict{String,Tuple{Int,Int}}(k => (1, 0) for k in REQUIRED), "ledger"))
        # The FHP/FHGFF3 acceptance is profile-gated: without the explicit
        # test-narrow profile these readings must report not_checked, never a
        # pass, even though the engine itself resolves the citation.
        fhp_file = exec_path(suite, loaded, first(p["exec_label"] for p in sorted
                                                  if p["raw"]["format"] == "fhp-fasta" &&
                                                     p["policy"] == "" &&
                                                     p["raw"]["expected"] == "valid"))
        bounded = rust_verify(fhp_file; library, sha256 = sha)
        @test !bounded.ok
        @test any(n -> occursin("unsupported schema version in the Julia Rust FHP-FASTA slice", n),
                  bounded.not_checked)
        txt = joinpath(mktempdir(), "notes.txt")
        @test_throws ArgumentError("rust_verify requires a FASTA, FHP FASTA, GFA or GFF3 filename in the released Rust lane") rust_verify(
            txt; library, sha256 = sha, profile = FAIRBioHeaders.FHCORE_JULIA_FHR_PROFILE)
    end

    record_case(cases, "receipt-controls") do
        counts2 = Dict(k => (1, 0) for k in REQUIRED)
        @test_throws ErrorException check_cases(merge(counts2, Dict("ledger" => (1, 1))))
        @test check_cases(counts2) === nothing

        duplicated_rows = deepcopy(vectors)
        duplicated_rows[1] = deepcopy(vectors[2])
        @test length(duplicated_rows) == SUITE_VECTORS
        duplicate_error = control_message(() -> validate_vector_ids(duplicated_rows))
        @test occursin("duplicate conformance vector IDs", duplicate_error)

        sample_id = first(sort!(collect(get(by_outcome, "valid", String[]))))
        sample = results[sample_id]
        @test !isempty(comparator_control(Dict("id" => "wrong-invalid", "expected" => "invalid", "rule" => "R3"), sample))
        @test !isempty(comparator_control(Dict("id" => "wrong-unsupported", "expected" => "invalid", "result" => "unsupported-version"), sample))
        @test !isempty(comparator_control(Dict("id" => "wrong-checksum", "expected" => "valid", "checksum" => "A"^42 * "A="), sample))
        @test !isempty(comparator_control(Dict("id" => "wrong-metadata", "expected" => "valid",
                                               "metadata" => Dict("genome" => "not-the-file-genome")), sample))

        invalid_entries = [p["id"] => ledger[p["id"]]
                           for p in sorted if p["effective"]["expected"] == "invalid" &&
                                              ledger[p["id"]].firstRule !== nothing]
        wrong_rule, _ = first(invalid_entries)
        mutated_ledger_entry = deepcopy(ledger[wrong_rule])
        mutated_ledger_entry.firstRule = "CONTROL-WRONG-RULE"
        wrong_v = first([p for p in sorted if p["id"] == wrong_rule])
        @test !ledger_matches(wrong_v, results[wrong_rule], mutated_ledger_entry)
        @test mutated_ledger_entry.firstRule == "CONTROL-WRONG-RULE"
        @test ledger[wrong_rule].firstRule != "CONTROL-WRONG-RULE"
    end
    check_cases(cases)
    isempty(failures) || error("Rust conformance expectation failures:\n" * join(failures, "\n"))

    mktempdir() do mutation_suite
        cp(suite, mutation_suite; force = true)
        target = joinpath(mutation_suite, ledger["fasta-lf"].file)
        expected_digest = ledger["fasta-lf"].fileSha256
        before = read(target)
        after = copy(before)
        after[end] = xor(after[end], UInt8(0x01))
        write(target, after)
        @test before != read(target)
        message = control_message(() -> verify_fixtures!(mutation_suite, loaded, plan, ledger))
        observed_digest = bytes2hex(open(sha256, target))
        @test occursin("fixture drift", message)
        @test occursin("fasta-lf", message)
        @test occursin(expected_digest, message)
        @test occursin(observed_digest, message)
        @test expected_digest != observed_digest
    end
    mktempdir() do removal_suite
        cp(suite, removal_suite; force = true)
        rm(joinpath(removal_suite, ledger["gfa-lf"].file))
        message = control_message(() -> verify_fixtures!(removal_suite, loaded, plan, ledger))
        @test occursin("missing eligible", message)
        @test occursin("gfa-lf", message)
        @test !occursin("fasta-lf", message)
    end

    open(properties, "w") do io
        case_assertions = sum(c[1] for c in values(cases))
        case_results = sum(c[2] for c in values(cases))
        println(io, "tool=FAIRBioHeaders.jl-rust-verify-conformance")
        println(io, "requiredCases=$(length(cases))")
        println(io, "caseAssertionsPassed=$case_assertions")
        println(io, "caseResults=$case_results")
        println(io, "executedIds=$(join([p["id"] for p in sorted], ","))")
        println(io, "suiteSpecCommit=$SUITE_SPEC_COMMIT")
        println(io, "suiteManifestSha256=$SUITE_SHA256")
        println(io, "suiteVectors=$SUITE_VECTORS")
        println(io, "eligibleVectors=$ELIGIBLE_VECTORS")
        println(io, "executedVectors=$(length(results))")
        println(io, "executedCrosswalked=$(count(p -> !isempty(p["policy"]), sorted))")
        println(io, "failedExpectations=$(length(failures))")
        for (outcome, n) in sort!(collect(EXPECTED_ELIGIBLE_BY_OUTCOME))
            println(io, "$(outcome)=$(n)")
        end
        println(io, "limit=$(length(get(by_outcome, "limit", String[])))")
        for (container, n) in sort!(collect(EXPECTED_ELIGIBLE_BY_CONTAINER))
            println(io, "$container=$(n)")
        end
        for (transport, n) in sort!(collect(EXPECTED_ELIGIBLE_BY_TRANSPORT))
            println(io, "transport$transport=$(n)")
        end
        for (key, n) in sort!(collect(counts))
            startswith(key, "contract:") && println(io, "contract_" * key[(length("contract:") + 1):end], "=$n")
        end
        println(io, "julia=$(VERSION)")
        println(io, "machine=$(Sys.MACHINE)")
        println(io, "engine=$engine")
        println(io, "abi=$(observed["abi"])")
        println(io, "bundle=$(observed["bundleId"])")
        println(io, "bundleManifestSha256=$(observed["bundleManifestSha256"])")
        println(io, "coreRevision=$(observed["sourceCommit"])")
        println(io, "packageRevision=$(ENV["JULIA_BINDING_COMMIT"])")
        println(io, "librarySha256=$sha")
        println(io, "ledgerSha256=$(bytes2hex(open(sha256, ledger_path)))")
        println(io, "projectSha256=$(bytes2hex(open(sha256, joinpath(loaded, "Project.toml"))))")
    end
    records = [Dict(
        "id" => p["id"], "file" => p["exec_label"], "container" => string(p["raw"]["format"]),
        "transport" => transport_of(p["raw"]), "expected" => string(p["effective"]["expected"]),
        "outcome" => outcome_of(results[p["id"]]),
        "firstRule" => first_rule(results[p["id"]].errors),
        "policy" => p["policy"],
        "fileSha256" => ledger[p["id"]].fileSha256,
        "stated" => results[p["id"]].stated,
        "computed" => results[p["id"]].computed,
    ) for p in sorted]
    ledger_out = Dict(
        "specCommit" => SUITE_SPEC_COMMIT, "manifestSha256" => SUITE_SHA256,
        "engine" => engine, "coreRevision" => observed["sourceCommit"],
        "bundle" => observed["bundleId"],
        "bundleManifestSha256" => observed["bundleManifestSha256"],
        "records" => records)
    write(replace(properties, ".properties" => "-ledger.json"), JSON.json(ledger_out, 2) * "\n")
    nothing
end

length(ARGS) >= 6 || error("required arguments: installed-package absolute-library SHA-256 properties probe-properties conformance-suite [--update-ledger]")
run_installed(ARGS...)
