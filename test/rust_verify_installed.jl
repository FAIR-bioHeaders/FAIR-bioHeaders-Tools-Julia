# Installed acceptance for the opt-in Rust verification slice.
using FAIRBioHeaders
using Test
using SHA
using Base64
using Libdl
using TOML

include(joinpath(@__DIR__, "..", "tools", "probes", "fhcore-cabi-probe", "check_receipt.jl"))

const REQUIRED = ("valid", "invalid", "unsupported", "limit", "exact-values",
                  "bytes", "ownership", "discovery", "receipt-controls",
                  "gfa-plain", "gfa-gzip", "gfa-tamper", "gfa-unsupported",
                  "fhp-adapter", "fhgff3-adapter",
                  "concurrent-calls")

# Specification v0.6.0, 0ae18b00ee4bd71ab2dc28bae706b0f9d195076b,
# examples/example.fhr.gfa. The pinned release owns these fixture bytes.
const GFA_EXAMPLE_SHA256 = "1f382b5fa87a68f4409c7dc10be258e231b119a81922906e6723e941a46688a0"

function check_cases(cases)
    Set(keys(cases)) == Set(REQUIRED) || error("missing or extra required Rust verification cases")
    for name in REQUIRED
        passed, pending = cases[name]
        passed > 0 || error("zero assertions in required case: $(name)")
        iszero(pending) || error("skipped or unfinished assertions in required case: $(name)")
    end
end

function record_case(f, cases, name)
    haskey(cases, name) && error("duplicate required Rust verification case: $(name)")
    result = @testset "$name" begin
        f()
    end
    cases[name] = (result.n_passed, length(result.results))
end

function with_checksum(text; extra = "", prefix = ";~")
    payload = replace(text, Regex("(?m)^$(prefix)checksum: .*\n") => ""; count = 1)
    payload != text || error("fixture has no checksum")
    payload = extra * payload
    ctx = SHA.SHA2_512_256_CTX()
    SHA.update!(ctx, codeunits(payload))
    checksum = base64encode(SHA.digest!(ctx))
    return prefix * "checksum: " * checksum * "\n" * payload
end

# FHGFF3 requires "##gff-version 3" on line 1, so its checksum must be
# recomputed IN PLACE, never prepended like the FASTA/GFA fixtures above.
function with_checksum_inplace(text::AbstractString; prefix = "#~")
    m = match(Regex("(?m)^" * prefix * "checksum: [^\\r\\n]*\\r?\\n"), text)
    m === nothing && error("fixture has no checksum line")
    payload = text[1:m.offset - 1] * text[m.offset + ncodeunits(m.match):end]
    ctx = SHA.SHA2_512_256_CTX()
    SHA.update!(ctx, codeunits(payload))
    checksum = base64encode(SHA.digest!(ctx))
    return text[1:m.offset - 1] * prefix * "checksum: " * checksum * "\n" *
           text[m.offset + ncodeunits(m.match):end]
end

function concurrent_calls(verify, fasta, gfa, tampered, fasta_checksum, gfa_checksum)
    rounds = 4
    ready = [Base.Event() for _ in 1:2]
    thread_ids = zeros(Int, 2)
    results = [Tuple{VerifyResult, Union{VerifyResult, RustBindingError}}[] for _ in 1:2]
    error_path = fasta * "\0.fasta"

    # Static scheduling pins each worker. Both signal readiness before either
    # proceeds. Each worker owns its result vector and each API call its handles.
    Threads.@threads :static for worker in 1:2
        thread_ids[worker] = Threads.threadid()
        notify(ready[worker])
        wait(ready[3 - worker])
        for _ in 1:rounds
            if worker == 1
                push!(results[worker], (verify(fasta), verify(tampered)))
            else
                valid = verify(gfa)
                failure = try
                    verify(error_path)
                catch e
                    e isa RustBindingError || rethrow()
                    e
                end
                push!(results[worker], (valid, failure))
            end
        end
    end

    @test all(>(0), thread_ids) && length(unique(thread_ids)) == 2
    @test all(rows -> length(rows) == rounds, results)
    # The threads have joined and the native calls have released their handles.
    # Retain the Julia-owned results and errors across GC before examining them.
    GC.gc()
    for (valid, invalid) in results[1]
        @test valid.ok && valid.path == fasta && valid.kind == "fasta"
        @test valid.stated == valid.computed == valid.metadata["checksum"] == fasta_checksum
        @test isempty(valid.errors) && isempty(valid.not_checked)
        @test invalid isa VerifyResult && !invalid.ok && invalid.path == tampered && invalid.kind == "gfa"
        @test invalid.stated == gfa_checksum && invalid.computed isa String && invalid.computed != gfa_checksum
        @test any(s -> startswith(s, "R3."), invalid.errors) && isempty(invalid.not_checked)
    end
    for (valid, failure) in results[2]
        @test valid.ok && valid.path == gfa && valid.kind == "gfa"
        @test valid.stated == valid.computed == valid.metadata["checksum"] == gfa_checksum
        @test isempty(valid.errors) && isempty(valid.not_checked)
        @test failure isa RustBindingError && failure.operation === :fh_verify_file && failure.code == 3
        @test occursin("contains NUL", sprint(showerror, failure))
    end
    return Dict(
        "worker_thread_ids" => thread_ids,
        "default_pool_threads" => Threads.nthreads(:default),
        "completed_calls" => Dict(
            "fasta_valid" => length(results[1]),
            "gfa_tamper" => length(results[1]),
            "gfa_valid" => length(results[2]),
            "native_error" => length(results[2])))
end

function exercise(package, library, sha, receipt, probe_receipt, gfa_fixture)
    loaded = realpath(pkgdir(FAIRBioHeaders))
    loaded == realpath(package) || error("wrong package loaded")
    isabspath(library) || error("the required installed library path is relative")
    !startswith(realpath(pwd()), loaded * Base.Filesystem.path_separator) &&
        realpath(pwd()) != loaded || error("the test must run outside the package")
    isfile(library) || error("missing required installed libfhcore")
    ispath(receipt) && error("installed acceptance requires a fresh receipt path")
    Threads.nthreads(:default) >= 2 ||
        error("installed Rust concurrency requires at least two Julia default threads")
    observed = checked_probe_values(probe_receipt)
    observed["librarySha256"] == sha == bytes2hex(open(sha256, library)) || error("probe and installed library differ")
    engine = fh_engine_version(; library, sha256 = sha)
    engine == observed["engine"] || error("probe and installed engine differ")
    fixture = joinpath(loaded, "tools", "probes", "fhcore-cabi-probe", "fixtures", "example.fhr.fasta")
    text = read(fixture, String)
    gfa_bytes = read(gfa_fixture)
    gfa_sha256 = bytes2hex(sha256(gfa_bytes))
    gfa_sha256 == GFA_EXAMPLE_SHA256 || error("GFA example digest mismatch")
    gfa_text = String(gfa_bytes)
    gfa_checksum = only(match(r"(?m)^#~checksum: (\S+)", gfa_text).captures)
    verify(path) = rust_verify(path; library, sha256 = sha)
    cases = Dict{String, Tuple{Int, Int}}()
    concurrency = nothing
    mktempdir() do dir
        path(name, contents) = (file = joinpath(dir, name); write(file, contents); file)
        good = path("reference.fasta", text)
        original_checksum = only(match(r"(?m)^;~checksum: (\S+)", text).captures)
        record_case(cases, "valid") do
            result = verify(good)
            @test fh_engine_version(; library, sha256 = sha) == "0.6.0"
            @test result isa VerifyResult
            @test result.ok
            @test result.path == good && result.kind == "fasta"
            @test result.stated == result.computed == original_checksum
            @test result.metadata["genome"] == "Synthetic human reference example"
            @test isempty(result.errors) && isempty(result.not_checked)
            zipped = FAIRBioHeaders.transcode(FAIRBioHeaders.CodecZlib.GzipCompressor,
                                             Vector{UInt8}(codeunits(text)))
            compressed = verify(path("reference.fasta.gz", zipped))
            @test compressed.ok && compressed.stated == compressed.computed == original_checksum
            changed = replace(text, "genome: Synthetic human reference example" =>
                                   "genome: 'Synthetic > reference'")
            @test changed != text
            warning = verify(path("warning.fasta", with_checksum(changed)))
            @test warning.ok && any(s -> startswith(s, "R11."), warning.warnings)
            @test any(s -> startswith(s, "R11.") && occursin("(line ", s), warning.warnings)
        end
        record_case(cases, "invalid") do
            changed = replace(text, "AAAATCGATCGGCATA" => "TAAATCGATCGGCATA"; count = 1)
            @test changed != text
            result = verify(path("changed.fasta", changed))
            @test !result.ok && !isempty(result.errors)
            @test result.stated == original_checksum
            @test result.computed isa String && result.computed != original_checksum
            @test isempty(result.not_checked)
            nested = replace(text, ";~taxon:\n;~  name: Homo sapiens" =>
                                   ";~taxon:\n;~  name: 123"; count = 1)
            @test nested != text
            nested_error = verify(path("nested-error.fasta", with_checksum(nested)))
            @test !nested_error.ok
            @test any(s -> occursin(" at /taxon/name", s), nested_error.errors)
        end
        record_case(cases, "unsupported") do
            changed = replace(text, "/fhr/v0.6.0" => "/fhr/v0.0.1"; count = 1)
            @test changed != text
            result = verify(path("unsupported.fasta", with_checksum(changed)))
            @test !result.ok
            @test any(s -> occursin("unsupported schema version", s), result.not_checked)
            newer = replace(text, "/fhr/v0.6.0" => "/fhr/v0.8.0"; count = 1)
            @test newer != text
            outside_slice = verify(path("outside-slice.fasta", with_checksum(newer)))
            @test !outside_slice.ok
            @test any(s -> occursin("Julia Rust FASTA slice: v0.8.0", s), outside_slice.not_checked)
        end
        record_case(cases, "limit") do
            large = path("header-limit.fasta", ";~genome: " * ("A"^(1 << 20)) * "\n" * text)
            result = verify(large)
            @test !result.ok
            @test any(s -> startswith(s, "LIMIT.header-bytes:"), result.errors)
        end
        record_case(cases, "exact-values") do
            extra = ";~x-julia: [9007199254740993, 9223372036854775808, 0.1, true, null, \"A\\0B\"]\n"
            result = verify(path("exact.fasta", with_checksum(text; extra)))
            values = result.metadata["x-julia"]
            @test values[1] === 9007199254740993
            @test values[2] isa BigInt && values[2] == big"9223372036854775808"
            @test values[3] isa Rational{BigInt} && values[3] == big(1)//big(10)
            @test values[4] === true && values[5] === nothing
            @test values[6] == "A\0B" && ncodeunits(values[6]) == 3
        end
        record_case(cases, "bytes") do
            malformed = vcat(codeunits(";~genome: "), UInt8[0xff], codeunits("\n" * text))
            result = verify(path("bad-utf8.fasta", malformed))
            @test !result.ok && any(s -> startswith(s, "R6.invalid-utf8:"), result.errors)
            native = verify(path("référence.fasta", text))
            @test native.ok
            @test_throws RustBindingError verify(good * "\0.fasta")
        end
        record_case(cases, "ownership") do
            retained = verify(good)
            failure = try
                verify(good * "\0.fasta")
            catch e
                e
            end
            @test failure isa RustBindingError
            @test failure.operation === :fh_verify_file && failure.code == 3
            # These operations allocate fresh native handles after both result
            # and error objects for the prior operations have been destroyed.
            for _ in 1:12
                @test verify(good).ok
                @test_throws RustBindingError verify(good * "\0.fasta")
            end
            GC.gc()
            @test retained.stated == original_checksum
            @test retained.metadata["taxon"]["name"] == "Homo sapiens"
            @test occursin("contains NUL", sprint(showerror, failure))
        end
        record_case(cases, "discovery") do
            @test_throws ArgumentError("libfhcore requires an absolute path") rust_verify(good; library = basename(library), sha256 = sha)
            @test_throws ArgumentError("libfhcore SHA-256 mismatch") rust_verify(good; library, sha256 = "0"^64)
            absent = joinpath(dir, basename(library))
            @test !ispath(absent)
            @test_throws ArgumentError("libfhcore path must name a regular file") rust_verify(good; library = absent, sha256 = sha)
            stub = joinpath(loaded, "tools", "probes", "fhcore-cabi-probe", "controls", "stub_fhcore.c")
            flags = Sys.isapple() ? ["-dynamiclib"] : ["-shared", "-fPIC"]
            abi_stub = joinpath(dir, "wrong-abi." * Libdl.dlext)
            engine_stub = joinpath(dir, "wrong-engine." * Libdl.dlext)
            wrong_engine = "-DSTUB_ENGINE=\"9.9.9\""
            run(`cc $flags -DSTUB_ABI_MINOR=4 -o $abi_stub $stub`)
            run(`cc $flags $wrong_engine -o $engine_stub $stub`)
            @test_throws ArgumentError("expected libfhcore ABI 0.6, got 0.4") rust_verify(
                good; library = abi_stub, sha256 = bytes2hex(open(sha256, abi_stub)))
            @test_throws ArgumentError("expected libfhcore 0.6.0, got 9.9.9") rust_verify(
                good; library = engine_stub, sha256 = bytes2hex(open(sha256, engine_stub)))
            txt = path("notes.txt", text)
            @test_throws ArgumentError("rust_verify requires a FASTA, FHP FASTA, GFA or GFF3 " *
                                       "filename in the released Rust lane") rust_verify(
                txt; library, sha256 = sha)
            @test verify_file(good).ok
        end
        gfa = path("reference.gfa", gfa_text)
        record_case(cases, "gfa-plain") do
            result = verify(gfa)
            @test result isa VerifyResult
            @test result.ok
            @test result.path == gfa && result.kind == "gfa"
            @test result.stated == result.computed == gfa_checksum
            @test result.metadata["genome"] == "Synthetic human reference example"
            @test isempty(result.errors) && isempty(result.not_checked)
        end
        record_case(cases, "gfa-gzip") do
            zipped = FAIRBioHeaders.transcode(FAIRBioHeaders.CodecZlib.GzipCompressor,
                                             Vector{UInt8}(codeunits(gfa_text)))
            result = verify(path("reference.gfa.gz", zipped))
            @test result.ok && result.kind == "gfa"
            @test result.stated == result.computed == gfa_checksum
        end
        tampered_text = replace(gfa_text, "\tAAAATCGATCGGCATA\n" => "\tTAAATCGATCGGCATA\n"; count = 1)
        tampered = path("changed.gfa", tampered_text)
        record_case(cases, "gfa-tamper") do
            @test tampered_text != gfa_text
            result = verify(tampered)
            @test !result.ok && result.kind == "gfa"
            @test result.stated == gfa_checksum && result.computed isa String
            @test result.computed != gfa_checksum
            @test any(s -> startswith(s, "R3."), result.errors) && isempty(result.not_checked)
        end
        record_case(cases, "gfa-unsupported") do
            changed = replace(gfa_text, "/fhr/v0.6.0" => "/fhr/v0.8.0"; count = 1)
            @test changed != gfa_text
            result = verify(path("outside-slice.gfa", with_checksum(changed; prefix = "#~")))
            @test !result.ok && result.kind == "gfa"
            @test result.stated isa String && result.stated == result.computed
            @test any(s -> occursin("Julia Rust GFA slice: v0.8.0", s), result.not_checked)
        end
        record_case(cases, "concurrent-calls") do
            concurrency = concurrent_calls(verify, good, gfa, tampered, original_checksum, gfa_checksum)
        end
        # FHP FASTA and FHGFF3 through the same installed adapter (Tools-Julia #20,
        # extending the PR #40 slice). The fixtures are the package's own
        # digest-pinned canonical counterparts; checksum recomputation here is
        # test-fixture construction only (the reader never writes headers).
        # These types are profile-gated: the lane passes the bundled test-narrow
        # profile; the no-profile surface stays exactly the FHR v0.6.0 slice.
        verifyp(path) = rust_verify(path; library, sha256 = sha,
                                    profile = FAIRBioHeaders.FHCORE_JULIA_FHR_PROFILE)
        fhp_ref = joinpath(loaded, "references", "canonical-counterparts",
                           "valid", "fhp-fasta-busco-lineage-dotted-canonical-parent.fhp.fasta")
        fhp_text = read(fhp_ref, String)
        fhp_checksum = only(match(r"(?m)^;~checksum: (\S+)", fhp_text).captures)
        fhp = path("reference.fhp.fasta", fhp_text)
        record_case(cases, "fhp-adapter") do
            result = verifyp(fhp)
            @test result isa VerifyResult
            @test result.ok
            @test result.path == fhp && result.kind == "fhp-fasta"
            @test result.stated == result.computed == fhp_checksum
            @test result.metadata["proteome"] == "Synthetic FHP conformance protein set"
            @test result.metadata["derivedFrom"][1]["checksum"] ==
                  "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="
            @test isempty(result.errors) && isempty(result.not_checked)
            zipped = FAIRBioHeaders.transcode(FAIRBioHeaders.CodecZlib.GzipCompressor,
                                             Vector{UInt8}(codeunits(fhp_text)))
            compressed = verifyp(path("reference.fhp.fasta.gz", zipped))
            @test compressed.ok && compressed.stated == compressed.computed == fhp_checksum
            parent = replace(fhp_text, ";~  checksum: 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA='" =>
                                   ";~  checksum: 'BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB='"; count = 1)
            @test parent != fhp_text
            noncanonical = verifyp(path("parent-r4.fhp.fasta", with_checksum(parent)))
            @test !noncanonical.ok
            @test any(s -> startswith(s, "R4.") && occursin("/derivedFrom/0/checksum", s),
                      noncanonical.errors)
            changed = replace(fhp_text, "MKTAYIAKQRQISFVKSHFSRQ*" => "MKTAYIAKQRQISFVKSHFSRQ."; count = 1)
            @test changed != fhp_text
            tampered_fhp = verifyp(path("tampered.fhp.fasta", changed))
            @test !tampered_fhp.ok && tampered_fhp.stated == fhp_checksum
            @test any(s -> startswith(s, "R3."), tampered_fhp.errors)
            outside = replace(fhp_text, "/fhp/v0.6.0" => "/fhp/v0.8.0"; count = 1)
            @test outside != fhp_text
            unsupported = verifyp(path("outside-slice.fhp.fasta", with_checksum(outside)))
            @test !unsupported.ok && unsupported.kind == "fhp-fasta"
            @test any(s -> occursin("unsupported schema version", s), unsupported.not_checked)
            # Bounded surface: without the profile the same file must report
            # not_checked, never a pass (PR #40 discipline kept).
            bounded = verify(fhp)
            @test !bounded.ok
            @test any(s -> occursin("unsupported schema version in the Julia Rust FHP-FASTA slice: v0.6.0", s),
                      bounded.not_checked)
            precise = ";~x-julia: [9007199254740993, 0.1, true]\n"
            @test !occursin("x-julia", fhp_text)
            exact = verifyp(path("exact.fhp.fasta", with_checksum(precise * fhp_text)))
            @test exact.ok || any(s -> occursin("(rule P1)", s) || startswith(s, "SCHEMA."), exact.errors)
            if exact.ok
                @test exact.metadata["x-julia"][1] === 9007199254740993
                @test exact.metadata["x-julia"][2] isa Rational{BigInt}
            end
        end
        fhgff3_ref = joinpath(loaded, "references", "canonical-counterparts",
                              "valid", "fhgff3-directives-after-header-canonical-parent.fhgff3.gff3")
        fhgff3_bytes = read(fhgff3_ref)
        # String(::Vector{UInt8}) takes ownership (AGENTS.md gotcha): copy first,
        # the bytes below are written out again as fixtures.
        fhgff3_text = String(copy(fhgff3_bytes))
        fhgff3_checksum = only(match(r"(?m)^#~checksum: (\S+)", fhgff3_text).captures)
        fhgff3 = path("reference.fhgff3.gff3", fhgff3_bytes)
        record_case(cases, "fhgff3-adapter") do
            @test startswith(fhgff3_text, "##gff-version 3")   # G1 line-1 directive
            @test occursin("##sequence-region", fhgff3_text)   # carried directive lines
            result = verifyp(fhgff3)
            @test result isa VerifyResult
            @test result.ok
            @test result.path == fhgff3 && result.kind == "fhgff3"
            @test result.stated == result.computed == fhgff3_checksum
            @test isempty(result.errors) && isempty(result.not_checked)
            @test isnothing(result.fhgm)   # the released lane never carries model evidence
            zipped = FAIRBioHeaders.transcode(FAIRBioHeaders.CodecZlib.GzipCompressor, fhgff3_bytes)
            compressed = verifyp(path("reference.fhgff3.gff3.gz", zipped))
            @test compressed.ok && compressed.stated == compressed.computed == fhgff3_checksum
            lines = split(fhgff3_text, r"\r\n|\r|\n")
            first_feature = findfirst(l -> !startswith(l, "#") && !isempty(l), lines)
            @test first_feature !== nothing
            late = vcat(lines[1:first_feature],
                        "#~documentation: a header line placed after a feature line",
                        lines[first_feature + 1:end])
            placement = verifyp(path("late-header.fhgff3.gff3", join(late, "\n") * "\n"))
            @test !placement.ok
            @test any(s -> startswith(s, "R10.") || occursin("(rule G1)", s), placement.errors)
            bad_version = replace(fhgff3_text, "##gff-version 3" => "##gff-version 4"; count = 1)
            @test bad_version != fhgff3_text
            versioned = verifyp(path("bad-version.fhgff3.gff3", with_checksum_inplace(bad_version)))
            @test !versioned.ok
            @test any(s -> occursin("G1", s) || occursin("gff-version", s), versioned.errors)
            outside = replace(fhgff3_text, "/fhgff3/v0.4.0" => "/fhgff3/v0.8.0"; count = 1)
            @test outside != fhgff3_text
            unsupported = verifyp(path("outside-slice.fhgff3.gff3", with_checksum_inplace(outside)))
            @test !unsupported.ok && unsupported.kind == "fhgff3"
            @test any(s -> occursin("unsupported schema version", s), unsupported.not_checked)
        end
        record_case(cases, "receipt-controls") do
            counts = Dict(name => (1, 0) for name in REQUIRED)
            @test_throws ErrorException check_cases(delete!(copy(counts), "concurrent-calls"))
            @test_throws ErrorException check_cases(merge(counts, Dict("concurrent-calls" => (0, 0))))
            @test_throws ErrorException check_cases(merge(counts, Dict("concurrent-calls" => (1, 1))))
            @test check_cases(counts) === nothing
        end
    end
    check_cases(cases)
    concurrency === nothing && error("missing installed Rust concurrency receipt")
    open(receipt, "w") do io
        TOML.print(io, Dict(
            "julia" => string(VERSION), "machine" => Sys.MACHINE,
            "package_version" => string(pkgversion(FAIRBioHeaders)),
            "project_sha256" => bytes2hex(open(sha256, joinpath(loaded, "Project.toml"))),
            "library_sha256" => bytes2hex(open(sha256, library)),
            "gfa_example_sha256" => gfa_sha256,
            "source_revision" => ENV["JULIA_BINDING_COMMIT"],
            "core_revision" => observed["sourceCommit"],
            "engine" => engine, "abi" => observed["abi"],
            "bundle" => observed["bundleId"],
            "bundle_manifest_sha256" => observed["bundleManifestSha256"],
            "concurrency" => concurrency,
            "assertions" => Dict(name => cases[name][1] for name in REQUIRED)); sorted = true)
    end
end

length(ARGS) == 6 || error("required arguments: installed-package absolute-library SHA-256 receipt probe-properties GFA-example")
exercise(ARGS...)
