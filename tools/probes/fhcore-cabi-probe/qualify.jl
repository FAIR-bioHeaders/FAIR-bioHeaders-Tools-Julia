# Case runner for the disposable C-ABI qualification probe.
#
# Included by run_qualification.jl (CLI) and run_negative_controls.jl
# (in-process controls); it is not a module.

include(joinpath(@__DIR__, "src", "FhcoreCabiProbe.jl"))
using .FhcoreCabiProbe
using Dates
using Libdl

# Every case the receipt must contain, each exactly once and passing. The
# manifest case at the end is the fail-closed guard over this list.
const REQUIRED_CASES = (
    "library-load",
    "library-digest",
    "source-pin",
    "header-pin",
    "abi-identity",
    "engine-version",
    "symbol-presence",
    "capability-enumeration",
    "validate-metadata-valid",
    "bundle-identity",
    "verify-fasta-checksum",
    "bytes-nul-non-utf8",
    "rooted-buffer-lifetime",
    "ownership-deallocation",
    "structured-errors",
    "panic-boundary",
    "installed-discovery-outside-source",
)

const CAP_KIND_NAME = Dict(
    FhcoreCabiProbe.FH_CAP_PROFILES => "profiles",
    FhcoreCabiProbe.FH_CAP_CONTAINERS => "containers",
    FhcoreCabiProbe.FH_CAP_DRAFT_LANES => "draft-lanes",
    FhcoreCabiProbe.FH_CAP_RULES => "rules",
)

# Shared CLI parser: `--key value`, the `--expect-fail` flag and repeatable
# `--drop-case NAME` and `--duplicate-case NAME`. Used by both the driver and
# the negative-control driver.
function parse_cli_args(args)
    opts = Dict{String,Any}()
    i = 1
    while i <= length(args)
        a = args[i]
        startswith(a, "--") || error("unexpected argument: $a")
        key = a[3:end]
        if key == "expect-fail"
            opts["expect-fail"] = true
            i += 1
            continue
        end
        i += 1
        i <= length(args) || error("missing value for --$key")
        value = args[i]
        i += 1
        if key == "drop-case" || key == "duplicate-case"
            push!(get!(() -> String[], opts, key), value)
        else
            opts[key] = value
        end
    end
    for key in ("drop-case", "duplicate-case")
        get!(() -> String[], opts, key)
    end
    return opts
end

function skip_reason(loaded_ok::Bool, missing::Vector{String}, identity_ok::Bool,
                     fixture_ok::Bool, fixture_path::String = "")
    loaded_ok || return "skipped: library did not load"
    if !isempty(missing)
        return "skipped: library is missing required symbols: " * join(missing, ",")
    end
    identity_ok || return "skipped: library identity does not match the pin"
    fixture_ok || return "missing fixture: $fixture_path"
    return "skipped"
end

function source_identity(root)
    FhcoreCabiProbe.is_absolute_path(root) && isdir(root) ||
        return (ok=false, commit="", detail="required absolute --core-source-root is missing")
    try
        commit = strip(read(`git -C $root rev-parse HEAD`, String))
        dirty = read(`git -C $root status --porcelain --untracked-files=no`, String)
        bundle = joinpath(root, "crates", "fair-bioheaders-tools-bundles", "data", "bundle.json")
        bundle_ok = isfile(bundle) && FhcoreCabiProbe.sha256_file(bundle) == FhcoreCabiProbe.EXPECTED_BUNDLE_SHA256
        ok = commit == FhcoreCabiProbe.EXPECTED_SOURCE && isempty(dirty) && bundle_ok
        return (ok=ok, commit=commit, detail="source=$commit clean=$(isempty(dirty)) bundle-resource=$bundle_ok")
    catch error
        return (ok=false, commit="", detail="cannot verify pinned source: $(sprint(showerror, error))")
    end
end

function outside_tree(path, root)
    isfile(path) && isdir(root) || return false
    relative = relpath(realpath(path), realpath(root))
    parts = splitpath(relative)
    return isabspath(relative) || (!isempty(parts) && first(parts) == "..")
end

# Native receipt accounting. A true flag with a skipped outcome cannot earn a
# pass, nor can an empty/extra/duplicated set or an integer masquerading as Bool.
function manifest_verdict(results, duplicates=String[])
    absent = [n for n in REQUIRED_CASES if !haskey(results, n)]
    skipped = [n for n in REQUIRED_CASES if haskey(results, n) &&
               (startswith(lowercase(strip(string(get(results[n], "detail", "")))), "skipped") ||
                lowercase(string(get(results[n], "status", ""))) in ("skipped", "not-run", "not_run"))]
    failing = [n for n in REQUIRED_CASES if haskey(results, n) &&
               (get(results[n], "ok", nothing) !== true || get(results[n], "status", "") != "pass" || n in skipped)]
    unexpected = setdiff(collect(keys(results)), collect(REQUIRED_CASES))
    ok = !isempty(REQUIRED_CASES) && isempty(absent) && isempty(failing) && isempty(duplicates) &&
         isempty(unexpected) && length(results) == length(REQUIRED_CASES)
    detail = "required=$(length(REQUIRED_CASES)) recorded=$(length(results)) " *
             "absent=$(join(absent, ",")) failing=$(join(failing, ",")) duplicated=$(join(duplicates, ",")) " *
             "skipped=$(join(skipped, ",")) unexpected=$(join(unexpected, ","))"
    return (ok=ok, detail=detail)
end

"""
    run_cases(opts) -> (ok::Bool, receipt::Dict)

Run every required case against the library named by `opts`. `opts` keys:
`lib`, `header`, `fixtures-dir`, `fault-lib`, `out`, and the control-only
`drop-case` / `duplicate-case` vectors. Returns the fail-closed verdict and the
receipt that was written.
"""
function run_cases(opts)
    lib = get(opts, "lib", "")
    header = get(opts, "header", "")
    fixtures = get(opts, "fixtures-dir", "")
    faultlib = get(opts, "fault-lib", "")
    lib_sha = get(opts, "lib-sha256", "")
    fault_sha = get(opts, "fault-sha256", "")
    core_root = get(opts, "core-source-root", "")
    out = get(opts, "out", "")
    dropped = Set(get(opts, "drop-case", String[]))

    results = Dict{String,Any}()
    duplicates = String[]
    bundle_id = ""
    bundle_sha256 = ""
    record(name, ok, detail) = begin
        haskey(results, name) && push!(duplicates, name)
        status = startswith(lowercase(strip(detail)), "skipped") ? "not-run" : (ok === true ? "pass" : "fail")
        results[name] = Dict("ok" => ok, "status" => status, "detail" => detail)
    end

    source = source_identity(core_root)
    record("source-pin", source.ok, source.detail)
    digest_ok = isfile(lib) && occursin(r"^[0-9a-f]{64}$", lib_sha) &&
                FhcoreCabiProbe.sha256_file(lib) == lib_sha
    record("library-digest", digest_ok, digest_ok ? "verified independently supplied SHA-256 $lib_sha" :
           "required library digest pin missing, mismatched, or library absent")
    loaded = FhcoreCabiProbe.load_library(lib; expected_sha256=lib_sha)
    record("library-load", loaded.ok, loaded.detail)
    libh = loaded.lib

    identity = nothing
    missing = String[]
    if loaded.ok
        missing = FhcoreCabiProbe.missing_symbols(libh)
        identity = FhcoreCabiProbe.abi_identity(libh)
        record("abi-identity",
               identity.ok && (identity.major, identity.minor) == FhcoreCabiProbe.EXPECTED_ABI,
               identity.ok ? "ABI $(identity.major).$(identity.minor)" : identity.detail)
        record("engine-version",
               identity.ok && identity.version == FhcoreCabiProbe.EXPECTED_ENGINE,
               identity.ok ? "engine $(identity.version)" : identity.detail)
        record("symbol-presence", isempty(missing),
               isempty(missing) ? ("resolved: " * libh.path) : ("missing: " * join(missing, ",")))
    else
        record("abi-identity", false, "skipped: library did not load")
        record("engine-version", false, "skipped: library did not load")
        record("symbol-presence", false, "skipped: library did not load")
    end

    header_sha = isfile(abspath(expanduser(header))) ? FhcoreCabiProbe.sha256_file(abspath(expanduser(header))) : ""
    record("header-pin", header_sha == FhcoreCabiProbe.EXPECTED_HEADER_SHA256 && !isempty(header_sha),
           isempty(header_sha) ? "missing header: $(abspath(expanduser(header)))" :
           "header sha256=$header_sha")

    yaml_path = joinpath(fixtures, "example.fhr.yaml")
    fasta_path = joinpath(fixtures, "example.fhr.fasta")
    yaml_ok = isfile(yaml_path)
    fasta_ok = isfile(fasta_path)
    meta = yaml_ok ? FhcoreCabiProbe.read_bytes(yaml_path) : UInt8[]
    fasta = fasta_ok ? FhcoreCabiProbe.read_bytes(fasta_path) : UInt8[]

    # Symbol presence alone does not establish ABI compatibility, so no
    # operational call is made unless the library reports the pinned identity.
    identity_ok = loaded.ok && identity !== nothing && identity.ok &&
                  (identity.major, identity.minor) == FhcoreCabiProbe.EXPECTED_ABI &&
                  identity.version == FhcoreCabiProbe.EXPECTED_ENGINE

    if loaded.ok && isempty(missing) && identity_ok && yaml_ok
        eng = FhcoreCabiProbe.new_engine(libh)

        v = FhcoreCabiProbe.verify_bytes(libh, eng.engine, FhcoreCabiProbe.FH_OP_VALIDATE,
                                         FhcoreCabiProbe.FH_C_METADATA_YAML, meta)
        record("validate-metadata-valid",
               eng.ok && v.rc == FhcoreCabiProbe.FH_OK && v.outcome == FhcoreCabiProbe.FH_OUTCOME_VALID &&
               v.schema_status == FhcoreCabiProbe.FH_STATUS_PASS &&
               v.sha256 == FhcoreCabiProbe.EXPECTED_SCHEMA_SHA256,
               "outcome=$(v.outcome) schema-status=$(v.schema_status) schema-sha256=$(v.sha256)")
        record("bundle-identity",
               v.bundle_id == get(opts, "expected-bundle-id", FhcoreCabiProbe.EXPECTED_BUNDLE_ID) &&
               v.bundle_sha256 == get(opts, "expected-bundle-sha256", FhcoreCabiProbe.EXPECTED_BUNDLE_SHA256),
               "bundle=$(v.bundle_id) manifest-sha256=$(v.bundle_sha256)")
        # Copy provenance into Julia-owned values before releasing the result.
        bundle_id = v.bundle_id
        bundle_sha256 = v.bundle_sha256
        FhcoreCabiProbe.free_result(libh, v.result)
        FhcoreCabiProbe.free_error(libh, v.err)

        # Differential transport control: the same prefix validates alone, but a
        # single trailing NUL must reject. A C-string read would truncate at the
        # NUL and see the valid prefix, so this proves the exact length travelled.
        nul_only = vcat(meta, UInt8[0x00])
        nonutf8 = vcat(meta, UInt8[0xff, 0xfe])
        before_nul = copy(nul_only)
        before_nu = copy(nonutf8)
        v_nul = FhcoreCabiProbe.verify_bytes(libh, eng.engine, FhcoreCabiProbe.FH_OP_VALIDATE,
                                             FhcoreCabiProbe.FH_C_METADATA_YAML, nul_only)
        v_nu = FhcoreCabiProbe.verify_bytes(libh, eng.engine, FhcoreCabiProbe.FH_OP_VALIDATE,
                                            FhcoreCabiProbe.FH_C_METADATA_YAML, nonutf8)
        nul_codes = [d.code for d in v_nul.diags]
        nu_codes = [d.code for d in v_nu.diags]
        nu_msg = isempty(v_nu.diags) ? "" : v_nu.diags[1].message
        exact_pos = occursin("position $(length(meta))", nu_msg)
        record("bytes-nul-non-utf8",
               v.outcome == FhcoreCabiProbe.FH_OUTCOME_VALID &&
               v_nul.rc == FhcoreCabiProbe.FH_OK && v_nul.outcome == FhcoreCabiProbe.FH_OUTCOME_INVALID &&
               "YAML.syntax" in nul_codes &&
               v_nu.rc == FhcoreCabiProbe.FH_OK && v_nu.outcome == FhcoreCabiProbe.FH_OUTCOME_INVALID &&
               "R6.invalid-utf8" in nu_codes && exact_pos &&
               nul_only == before_nul && nonutf8 == before_nu,
               "prefix-valid=$(v.outcome) nul-rejected=$(v_nul.outcome) nul-code=$(join(nul_codes, ",")) " *
               "nonutf8-rejected=$(v_nu.outcome) nonutf8-code=$(join(nu_codes, ",")) " *
               "position=$(length(meta))-reported=$exact_pos buffers-unchanged=$(nul_only == before_nul && nonutf8 == before_nu)")
        FhcoreCabiProbe.free_result(libh, v_nul.result)
        FhcoreCabiProbe.free_error(libh, v_nul.err)
        FhcoreCabiProbe.free_result(libh, v_nu.result)
        FhcoreCabiProbe.free_error(libh, v_nu.err)

        # Buffer lifetime: the buffer is rooted across the call with GC pressure
        # on both sides, and must come back byte-identical.
        buf = copy(meta)
        scratch = Vector{UInt8}(undef, 8 * 1024 * 1024)
        fill!(scratch, 0x41)
        GC.gc()
        ptr_before = Ptr{UInt8}(pointer(buf))
        v_buf = FhcoreCabiProbe.verify_bytes(libh, eng.engine, FhcoreCabiProbe.FH_OP_VALIDATE,
                                             FhcoreCabiProbe.FH_C_METADATA_YAML, buf)
        GC.gc()
        ptr_after = Ptr{UInt8}(pointer(buf))
        record("rooted-buffer-lifetime",
               v_buf.rc == FhcoreCabiProbe.FH_OK && v_buf.outcome == FhcoreCabiProbe.FH_OUTCOME_VALID &&
               ptr_before == ptr_after && buf == meta,
               "outcome=$(v_buf.outcome) pointer-stable=$(ptr_before == ptr_after) bytes-intact=$(buf == meta)")
        FhcoreCabiProbe.free_result(libh, v_buf.result)
        FhcoreCabiProbe.free_error(libh, v_buf.err)

        # Ownership: every result/error handle is released through its matching
        # free function, NULL is a no-op, and the engine is reusable after free.
        v_own = FhcoreCabiProbe.verify_bytes(libh, eng.engine, FhcoreCabiProbe.FH_OP_VALIDATE,
                                             FhcoreCabiProbe.FH_C_METADATA_YAML, meta)
        FhcoreCabiProbe.free_result(libh, v_own.result)
        FhcoreCabiProbe.free_error(libh, v_own.err)
        FhcoreCabiProbe.free_engine(libh, eng.engine)
        # Call the native entry points directly with NULL: the `free_*` helpers
        # short-circuit in Julia, which would not exercise the native no-op.
        FhcoreCabiProbe.native_free_result(libh, C_NULL)
        FhcoreCabiProbe.native_free_error(libh, C_NULL)
        FhcoreCabiProbe.native_free_engine(libh, C_NULL)
        FhcoreCabiProbe.native_free_options(libh, C_NULL)
        eng2 = FhcoreCabiProbe.new_engine(libh)
        v_own2 = FhcoreCabiProbe.verify_bytes(libh, eng2.engine, FhcoreCabiProbe.FH_OP_VALIDATE,
                                              FhcoreCabiProbe.FH_C_METADATA_YAML, meta)
        record("ownership-deallocation",
               v_own.rc == FhcoreCabiProbe.FH_OK && eng2.ok && v_own2.rc == FhcoreCabiProbe.FH_OK,
               "first=$(v_own.rc) second-after-free=$(v_own2.rc) native-null-frees=no-op")
        FhcoreCabiProbe.free_result(libh, v_own2.result)
        FhcoreCabiProbe.free_error(libh, v_own2.err)
        FhcoreCabiProbe.free_engine(libh, eng2.engine)

        eng3 = FhcoreCabiProbe.new_engine(libh)
        v_null = FhcoreCabiProbe.verify_bytes(libh, C_NULL, FhcoreCabiProbe.FH_OP_VALIDATE,
                                              FhcoreCabiProbe.FH_C_METADATA_YAML, meta)
        v_badc = FhcoreCabiProbe.verify_bytes(libh, eng3.engine, FhcoreCabiProbe.FH_OP_VALIDATE, 99, meta)
        v_bado = FhcoreCabiProbe.verify_bytes(libh, eng3.engine, 99, FhcoreCabiProbe.FH_C_METADATA_YAML, meta)
        msg = FhcoreCabiProbe.error_message(libh, v_badc.err)
        record("structured-errors",
               eng3.ok && v_null.rc == FhcoreCabiProbe.FH_E_NULL_ARG &&
               v_badc.rc == FhcoreCabiProbe.FH_E_INVALID_ARGUMENT && !isempty(msg) &&
               v_bado.rc == FhcoreCabiProbe.FH_E_INVALID_ARGUMENT,
               "null-handle rc=$(v_null.rc) bad-container rc=$(v_badc.rc) " *
               "bad-op rc=$(v_bado.rc) message=\"$(msg)\"")
        FhcoreCabiProbe.free_error(libh, v_null.err)
        FhcoreCabiProbe.free_error(libh, v_badc.err)
        FhcoreCabiProbe.free_error(libh, v_bado.err)
        FhcoreCabiProbe.free_engine(libh, eng3.engine)
    else
        for name in ("validate-metadata-valid", "bundle-identity", "bytes-nul-non-utf8", "rooted-buffer-lifetime",
                     "ownership-deallocation", "structured-errors")
            record(name, false, skip_reason(loaded.ok, missing, identity_ok, yaml_ok, yaml_path))
        end
    end

    if loaded.ok && isempty(missing) && identity_ok && fasta_ok
        engf = FhcoreCabiProbe.new_engine(libh)
        vf = FhcoreCabiProbe.verify_bytes(libh, engf.engine, FhcoreCabiProbe.FH_OP_VERIFY,
                                          FhcoreCabiProbe.FH_C_FASTA, fasta)
        record("verify-fasta-checksum",
               engf.ok && vf.rc == FhcoreCabiProbe.FH_OK && vf.outcome == FhcoreCabiProbe.FH_OUTCOME_VALID &&
               vf.checksum == 1 && vf.schema_status == FhcoreCabiProbe.FH_STATUS_PASS,
               "outcome=$(vf.outcome) checksum-matched=$(vf.checksum) schema-status=$(vf.schema_status)")
        FhcoreCabiProbe.free_result(libh, vf.result)
        FhcoreCabiProbe.free_error(libh, vf.err)
        FhcoreCabiProbe.free_engine(libh, engf.engine)
    else
        record("verify-fasta-checksum", false, skip_reason(loaded.ok, missing, identity_ok, fasta_ok, fasta_path))
    end

    if loaded.ok && isempty(missing) && identity_ok
        engc = FhcoreCabiProbe.new_engine(libh)
        if engc.ok
            caps = FhcoreCabiProbe.capabilities(libh, engc.engine)
            containers = get(caps, FhcoreCabiProbe.FH_CAP_CONTAINERS, String[])
            rules = get(caps, FhcoreCabiProbe.FH_CAP_RULES, String[])
            profiles = get(caps, FhcoreCabiProbe.FH_CAP_PROFILES, String[])
            lanes = get(caps, FhcoreCabiProbe.FH_CAP_DRAFT_LANES, String[])
            record("capability-enumeration",
                   "metadata-yaml" in containers && "metadata-json" in containers &&
                   all(r -> r in rules, ("R3", "R4", "V5", "V6")) && !isempty(profiles),
                   "containers=$(join(containers, ",")) rules=$(length(rules)) " *
                   "profiles=$(join(profiles, ",")) draft-lanes=$(join(lanes, ","))")
        else
            record("capability-enumeration", false, engc.detail)
        end
        FhcoreCabiProbe.free_engine(libh, engc.engine)
    else
        record("capability-enumeration", false, skip_reason(loaded.ok, missing, identity_ok, true))
    end

    if !isempty(faultlib)
        fl = FhcoreCabiProbe.load_library(faultlib; expected_sha256=fault_sha)
        if fl.ok
            fid = FhcoreCabiProbe.abi_identity(fl.lib)
            fident_ok = fid.ok && (fid.major, fid.minor) == FhcoreCabiProbe.EXPECTED_ABI &&
                        fid.version == FhcoreCabiProbe.EXPECTED_ENGINE
            fptr = Libdl.dlsym_e(fl.lib.handle, "fh_test_panic")
            if !fident_ok
                record("panic-boundary", false,
                       "fault-injection library identity ABI $(fid.major).$(fid.minor) engine $(fid.version) does not match the pin")
            elseif fptr == C_NULL
                record("panic-boundary", false,
                       "fault-injection library exports no fh_test_panic (wrong build?): " * fl.lib.path)
            else
                err = Ref{Ptr{Cvoid}}(C_NULL)
                rc = ccall(fptr, Cint, (Ptr{Ptr{Cvoid}},), err)
                msg = FhcoreCabiProbe.error_message(fl.lib, err[])
                FhcoreCabiProbe.free_error(fl.lib, err[])
                record("panic-boundary",
                       rc == FhcoreCabiProbe.FH_E_INTERNAL && !isempty(msg),
                       "rc=$(rc) message=\"$(msg)\" (process survived)")
            end
        else
            record("panic-boundary", false, "fault-injection library unavailable: " * fl.detail)
        end
    else
        record("panic-boundary", false, "REQUIRED: --fault-lib with the test-only fh_test_panic build")
    end

    if loaded.ok
        libdir = dirname(libh.path)
        probe_dir = normpath(@__DIR__)
        repo_root = normpath(joinpath(@__DIR__, "..", "..", ".."))
        outside = outside_tree(libh.path, repo_root) && outside_tree(libh.path, core_root)
        record("installed-discovery-outside-source", outside,
               "library is outside the Julia repository and declared core source tree: $outside")
    else
        record("installed-discovery-outside-source", false, "skipped: library did not load")
    end

    # Fail-closed manifest: a dropped case, a missing case or a failing case all
    # fail the run. This is the guard that makes "not run" visible.
    for name in REQUIRED_CASES
        if name in dropped
            delete!(results, name)
        end
    end
    # Control-only hook: record a case a second time, which the manifest must
    # detect rather than silently overwrite.
    for name in get(opts, "duplicate-case", String[])
        if haskey(results, name)
            record(name, results[name]["ok"], results[name]["detail"])
        end
    end
    manifest = manifest_verdict(results, duplicates)
    record("manifest-fail-closed", manifest.ok, manifest.detail)

    receipt = Dict(
        "probe" => "fhcore-cabi-probe v2",
        "issues" => "FAIR-bioHeaders/FAIR-bioHeaders-Tools-Julia#20 / #21",
        "generated" => string(Dates.now(Dates.UTC)),
        "host" => Dict(
            "os" => string(Sys.KERNEL),
            "arch" => string(Sys.ARCH),
            "julia" => string(VERSION),
            "machine" => Sys.MACHINE,
            "libc" => Sys.isapple() ? "Darwin system libc" :
                     (Sys.islinux() && isfile("/proc/self/maps") ?
                      (occursin("musl", read("/proc/self/maps", String)) ? "musl" :
                       (occursin(r"ld-linux|libc\.so\.6", read("/proc/self/maps", String)) ? "glibc" : "unknown")) : "unknown"),
        ),
        "artifact" => Dict(
            "library_path" => libh === nothing ? abspath(expanduser(lib)) : libh.path,
            "library_sha256" => isfile(abspath(expanduser(lib))) ? FhcoreCabiProbe.sha256_file(abspath(expanduser(lib))) : "",
            "expected_library_sha256" => lib_sha,
            "fault_library_sha256" => isfile(faultlib) ? FhcoreCabiProbe.sha256_file(faultlib) : "",
            "expected_fault_sha256" => fault_sha,
            "expected_source_commit" => FhcoreCabiProbe.EXPECTED_SOURCE,
            "checked_source_commit" => source.commit,
            "bundle_id" => bundle_id,
            "bundle_manifest_sha256" => bundle_sha256,
            "header_path" => abspath(expanduser(header)),
            "header_sha256" => header_sha,
            "abi" => (loaded.ok && identity.ok) ? "$(identity.major).$(identity.minor)" : "",
            "engine" => (loaded.ok && identity.ok) ? identity.version : "",
            "schema_sha256" => (loaded.ok && haskey(results, "validate-metadata-valid") ?
                                split(results["validate-metadata-valid"]["detail"], "schema-sha256=")[end] : ""),
            "fixture_sha256" => yaml_ok ? FhcoreCabiProbe.sha256_file(yaml_path) : "",
            "fasta_fixture_sha256" => fasta_ok ? FhcoreCabiProbe.sha256_file(fasta_path) : "",
        ),
        "cases" => results,
    )
    ok = results["manifest-fail-closed"]["ok"] == true

    if !isempty(out)
        open(out, "w") do io
            FhcoreCabiProbe.json_emit(io, receipt)
            println(io)
        end
    end

    # A properties receipt alongside the JSON, in the family's existing
    # key=value convention, so CI can assert the identity fields directly.
    props = get(opts, "properties-out", "")
    if !isempty(props)
        artifact = receipt["artifact"]
        recorded = length(results)
        failing_cases = [k for (k, v) in results if v["ok"] == false]
        open(props, "w") do io
            println(io, "probe=" * (ok ? "ok" : "failed"))
            println(io, "casesRequired=" * string(length(REQUIRED_CASES) + 1))
            println(io, "casesRecorded=" * string(recorded))
            println(io, "casesFailing=" * string(length(failing_cases)))
            println(io, "abi=" * artifact["abi"])
            println(io, "engine=" * artifact["engine"])
            println(io, "librarySha256=" * artifact["library_sha256"])
            println(io, "expectedLibrarySha256=" * artifact["expected_library_sha256"])
            println(io, "faultSha256=" * artifact["fault_library_sha256"])
            println(io, "expectedFaultSha256=" * artifact["expected_fault_sha256"])
            println(io, "headerSha256=" * artifact["header_sha256"])
            println(io, "sourceCommit=" * artifact["checked_source_commit"])
            println(io, "bundleId=" * artifact["bundle_id"])
            println(io, "bundleManifestSha256=" * artifact["bundle_manifest_sha256"])
            println(io, "hostOs=" * receipt["host"]["os"])
            println(io, "hostArch=" * receipt["host"]["arch"])
            println(io, "hostLibc=" * receipt["host"]["libc"])
            println(io, "julia=" * receipt["host"]["julia"])
        end
    end

    return (ok = ok, receipt = receipt)
end
