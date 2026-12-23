# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.

# ABI 0.6, Tools core-v0.6.0 (b1f1468eee8a6594a2d699137780fcca90faa74a).
# All views from fh_result and fh_error are copied inside their owners' scopes.
const FHCORE_ENGINE_VERSION = "0.6.0"
const FHCORE_BUNDLE = "fhb-e4069b5663d5922e"
const FHCORE_MANIFEST_SHA256 = "e4069b5663d5922eb8e4cbe76bff09300fd4cd9a8390776ff36e61d49d14724b"
const FHCORE_JULIA_FHR_PROFILE = "test-narrow"
# The released header types this opt-in lane can accept under the bundled
# profile, each verified against this package's own digest-pinned contract
# bytes. The bundled test-narrow profile (core-v0.6.0) lists the containers
# fasta, fhp-fasta, gfa and gff3 with releases v0.3.0--v0.6.0 and no draft
# lanes; which (type, release) pairs this package can actually confirm is
# decided by its contract registry, below.
const FHCORE_JULIA_FHR_RELEASES = let
    releases = String[r for r in keys(REGISTRY["files"]) if r != "main"]
    push!(releases, "v0.6.0")
    Set(releases)
end

"This package bundles a contract of `type` for `release` (per `schemas/registry.json`)."
function _bundles_contract(type::AbstractString, release::AbstractString)
    release == "main" && return false
    entry = get(REGISTRY["files"], release, nothing)
    entry === nothing && return false
    return haskey(entry, type)
end
const FH_OK = 0
const FH_E_RANGE = 4
const FH_OP_VERIFY = 1
const FH_C_FASTA = 1
const FH_C_FHP_FASTA = 2
const FH_C_GFA = 3
const FH_C_GFF3 = 4
const FhHandle = Ptr{Cvoid}
const FhText = Ref{Ptr{UInt8}}
const FhLength = Ref{Csize_t}

"Failure at the library or ABI boundary, distinct from a file verification result."
struct RustBindingError <: Exception
    operation::Symbol
    code::Cint
    message::String
end

Base.showerror(io::IO, e::RustBindingError) =
    print(io, e.operation, " (libfhcore status ", e.code, "): ", e.message)

_fh_symbol(lib, name) = Libdl.dlsym(lib, name)

function _fh_check(rc, operation)
    rc == FH_OK || throw(RustBindingError(operation, rc, "unexpected ABI return code"))
    return nothing
end

function _fh_text(f, operation; optional = false)
    p, n = FhText(C_NULL), FhLength(0)
    rc = f(p, n)
    optional && rc == FH_E_RANGE && return nothing
    _fh_check(rc, operation)
    iszero(n[]) && return ""
    p[] == C_NULL && throw(RustBindingError(operation, -1, "null string with nonzero length"))
    return unsafe_string(p[], n[])
end

_fh_version(lib) = _fh_text(:fh_engine_version) do p, n
    ccall(_fh_symbol(lib, :fh_engine_version), Cint, (FhText, FhLength), p, n)
end

function _with_fh_library(f, library::AbstractString, expected_sha256::AbstractString;
                          profile::Union{Nothing,AbstractString} = nothing)
    profile === nothing || profile == FHCORE_JULIA_FHR_PROFILE ||
        throw(ArgumentError("unsupported Rust engine profile: $profile"))
    isabspath(library) || throw(ArgumentError("libfhcore requires an absolute path"))
    occursin(r"\A[0-9a-f]{64}\z", expected_sha256) ||
        throw(ArgumentError("libfhcore requires an exact lowercase SHA-256"))
    isfile(library) || throw(ArgumentError("libfhcore path must name a regular file"))
    path = realpath(library)
    bytes2hex(open(sha256, path)) == expected_sha256 ||
        throw(ArgumentError("libfhcore SHA-256 mismatch"))
    lib = Libdl.dlopen(path, Libdl.RTLD_NOW | Libdl.RTLD_LOCAL)
    try
        major = ccall(_fh_symbol(lib, :fh_abi_major), UInt32, ())
        minor = ccall(_fh_symbol(lib, :fh_abi_minor), UInt32, ())
        (major, minor) == (0, 6) ||
            throw(ArgumentError("expected libfhcore ABI 0.6, got $(major).$(minor)"))
        version = _fh_version(lib)
        version == FHCORE_ENGINE_VERSION ||
            throw(ArgumentError("expected libfhcore $(FHCORE_ENGINE_VERSION), got $(version)"))
        return f(lib, version, profile)
    finally
        Libdl.dlclose(lib)
    end
end

"""
    fh_engine_version(; library, sha256) -> String

Return the version copied from an identified libfhcore ABI 0.6 binary. Supply the
absolute path and expected SHA-256 of a trusted native build from Tools core-v0.6.0.
"""
fh_engine_version(; library::AbstractString, sha256::AbstractString) =
    _with_fh_library((_, version, _) -> version, library, sha256)

function _fh_engine_with_profile(lib, profile::Union{Nothing,AbstractString})
    engine, err = Ref{FhHandle}(C_NULL), Ref{FhHandle}(C_NULL)
    if profile === nothing
        rc = ccall(_fh_symbol(lib, :fh_engine_new), Cint,
            (FhHandle, Ref{FhHandle}, Ref{FhHandle}), C_NULL, engine, err)
        rc == FH_OK || _throw_and_free_fh_error(lib, :fh_engine_new, rc, err)
        engine[] != C_NULL || throw(RustBindingError(:fh_engine_new, -1, "null engine"))
        return engine[]
    end

    options = Ref{FhHandle}(C_NULL)
    rc = ccall(_fh_symbol(lib, :fh_options_new), Cint, (Ref{FhHandle},), options)
    rc == FH_OK || throw(_fh_call_error(lib, :fh_options_new, rc, C_NULL))
    options[] != C_NULL || throw(RustBindingError(:fh_options_new, -1, "null options"))
    profile_bytes = codeunits(String(profile))
    try
        rc = GC.@preserve profile_bytes ccall(_fh_symbol(lib, :fh_options_set_profile), Cint,
            (FhHandle, Ptr{UInt8}, Csize_t), options[], pointer(profile_bytes), length(profile_bytes))
        rc == FH_OK || throw(_fh_call_error(lib, :fh_options_set_profile, rc, C_NULL))
        rc = ccall(_fh_symbol(lib, :fh_engine_new), Cint,
            (FhHandle, Ref{FhHandle}, Ref{FhHandle}), options[], engine, err)
        rc == FH_OK || _throw_and_free_fh_error(lib, :fh_engine_new, rc, err)
        engine[] != C_NULL || throw(RustBindingError(:fh_engine_new, -1, "null engine"))
        return engine[]
    finally
        ccall(_fh_symbol(lib, :fh_options_free), Cvoid, (FhHandle,), options[])
    end
end

function _fh_call_error(lib, operation, rc, handle)
    message = handle == C_NULL ? "ABI call supplied no error detail" :
        _fh_text(:fh_error_message) do p, n
            ccall(_fh_symbol(lib, :fh_error_message), Cint, (FhHandle, FhText, FhLength),
                  handle, p, n)
        end
    return RustBindingError(operation, rc, message)
end

function _throw_and_free_fh_error(lib, operation, rc, handle::Ref{FhHandle})
    error = _fh_call_error(lib, operation, rc, handle[])
    ccall(_fh_symbol(lib, :fh_error_free), Cvoid, (FhHandle,), handle[])
    handle[] = C_NULL
    throw(error)
end

function _fh_result_text(lib, name, result, field; optional = false)
    _fh_text(name; optional) do p, n
        ccall(_fh_symbol(lib, name), Cint, (FhHandle, Cint, FhText, FhLength),
              result, field, p, n)
    end
end

# The canonical ABI number string is exact. Do not round via JSON or Float64.
# The bound also prevents an extreme but compact exponent from becoming a large
# allocation in the Julia consumer.
function _fh_decimal(text)
    pieces = split(text, 'e'; limit = 2)
    digits = split(first(pieces), '.'; limit = 2)
    scale = length(digits) == 2 ? ncodeunits(last(digits)) : 0
    exponent = length(pieces) == 2 ? parse(BigInt, last(pieces)) - scale : -scale
    abs(exponent) <= 4096 || throw(RustBindingError(:fh_value_number_text, FH_E_RANGE,
        "exact decimal exceeds Julia adapter scale limit (4096)"))
    mantissa = parse(BigInt, join(digits))
    exponent >= 0 && return (mantissa * big(10)^Int(exponent)) // big(1)
    return mantissa // big(10)^Int(-exponent)
end

function _fh_value(lib, v)
    v == C_NULL && throw(RustBindingError(:fh_value_at, -1, "unexpected null child"))
    kind = ccall(_fh_symbol(lib, :fh_value_kind), Cint, (FhHandle,), v)
    kind == 0 && return nothing
    if kind == 1
        b = Ref{Cint}()
        _fh_check(ccall(_fh_symbol(lib, :fh_value_bool), Cint, (FhHandle, Ref{Cint}), v, b),
                  :fh_value_bool)
        return Bool(b[])
    end
    if kind in (2, 3, 4)
        name = kind == 4 ? :fh_value_string : :fh_value_number_text
        text = _fh_text(name) do p, n
            ccall(_fh_symbol(lib, name), Cint, (FhHandle, FhText, FhLength), v, p, n)
        end
        kind == 4 && return text
        kind == 3 && return _fh_decimal(text)
        # ABI canonical integer text may be scientific for a very long integer.
        occursin('e', text) && return numerator(_fh_decimal(text))
        parsed = tryparse(Int, text)
        return parsed === nothing ? parse(BigInt, text) : parsed
    end
    kind in (5, 6) || throw(RustBindingError(:fh_value_kind, kind, "unknown value kind"))
    n = FhLength()
    _fh_check(ccall(_fh_symbol(lib, :fh_value_len), Cint, (FhHandle, FhLength), v, n),
              :fh_value_len)
    values = kind == 5 ? Any[] : Dict{String, Any}()
    child = Ref{FhHandle}()
    for i in 1:n[]
        index = i - 1
        _fh_check(ccall(_fh_symbol(lib, :fh_value_at), Cint,
            (FhHandle, Csize_t, Ref{FhHandle}), v, index, child), :fh_value_at)
        value = _fh_value(lib, child[])
        if kind == 5
            push!(values, value)
        else
            key = _fh_text(:fh_value_key_at) do p, len
                ccall(_fh_symbol(lib, :fh_value_key_at), Cint,
                      (FhHandle, Csize_t, FhText, FhLength), v, index, p, len)
            end
            values[key] = value
        end
    end
    return values
end

function _fh_verify_result(lib, result, path, kind, profile::Union{Nothing,AbstractString})
    provenance(i) = _fh_result_text(lib, :fh_result_provenance, result, i)
    (provenance(2), provenance(3)) == (FHCORE_BUNDLE, FHCORE_MANIFEST_SHA256) ||
        throw(ArgumentError("libfhcore resource bundle mismatch"))
    outcome = ccall(_fh_symbol(lib, :fh_result_outcome), Cint, (FhHandle,), result)
    outcome in 0:3 || throw(RustBindingError(:fh_result_outcome, outcome, "unknown outcome"))
    stated = _fh_result_text(lib, :fh_result_checksum, result, 0; optional = true)
    computed = _fh_result_text(lib, :fh_result_checksum, result, 1; optional = true)

    errors, warnings, not_checked = String[], String[], String[]
    count = ccall(_fh_symbol(lib, :fh_result_diagnostic_count), Csize_t, (FhHandle,), result)
    for i in 1:count
        index = i - 1
        info(field) = _fh_text(:fh_diag_text) do p, n
            ccall(_fh_symbol(lib, :fh_diag_text), Cint,
                  (FhHandle, Csize_t, Cint, FhText, FhLength), result, index, field, p, n)
        end
        code, rule_text, message = info(0), _fh_text(:fh_diag_text; optional = true) do p, n
            ccall(_fh_symbol(lib, :fh_diag_text), Cint,
                  (FhHandle, Csize_t, Cint, FhText, FhLength), result, index, 1, p, n)
        end, info(2)
        severity = Ref{Int64}()
        _fh_check(ccall(_fh_symbol(lib, :fh_diag_int), Cint,
            (FhHandle, Csize_t, Cint, Ref{Int64}), result, index, 0, severity), :fh_diag_int)
        pointer_location = _fh_text(:fh_diag_text; optional = true) do p, n
            ccall(_fh_symbol(lib, :fh_diag_text), Cint,
                  (FhHandle, Csize_t, Cint, FhText, FhLength), result, index, 3, p, n)
        end
        diagnostic_line = Ref{Int64}(-1)
        _fh_check(ccall(_fh_symbol(lib, :fh_diag_int), Cint,
            (FhHandle, Csize_t, Cint, Ref{Int64}), result, index, 2, diagnostic_line), :fh_diag_int)
        location = pointer_location === nothing || isempty(pointer_location) ? "" : " at $(pointer_location)"
        diagnostic_line[] >= 1 && (location *= " (line $(diagnostic_line[]))")
        rule_tag = rule_text === nothing || isempty(rule_text) ? "" : " (rule $(rule_text))"
        detail = "$(code): $(message)$(location)$(rule_tag)"
        if severity[] == 1
            push!(warnings, detail)
        elseif severity[] != 0
            throw(RustBindingError(:fh_diag_int, -1, "unknown diagnostic severity"))
        elseif outcome == 2 && occursin("unsupported schema version", message)
            push!(not_checked, detail)
        else
            push!(errors, detail)
        end
    end
    outcome == 2 && isempty(not_checked) &&
        push!(not_checked, "libfhcore reported an unsupported verification outcome")
    outcome == 3 && isempty(errors) && push!(errors, "libfhcore reported a verification limit")
    outcome == 1 && isempty(errors) && push!(errors, "libfhcore reported invalid verification")

    selected(field) = _fh_result_text(lib, :fh_result_selection, result, field; optional = true)
    header_type = selected(0)
    release = selected(1)
    # Bounded exactly like the FHR slice it extends: without a profile only the
    # v0.6.0 FHR result is accepted; FHP and FHGFF3 additionally require the
    # explicit bundled test-narrow profile (Tools-R #20 / PR #40 discipline).
    accepted = header_type == "FHR" ?
        (release == "v0.6.0" || (profile !== nothing && _bundles_contract("FHR", release))) :
        (profile !== nothing && header_type in ("FHP", "FHGFF3") &&
         (release == "v0.6.0" || _bundles_contract(header_type, release)))
    if accepted
        bundled_sha256 = bytes2hex(open(sha256, _path(header_type, release)))
        selected(3) == bundled_sha256 ||
            throw(RustBindingError(:fh_result_selection, -1, "selected contract digest mismatch"))
    elseif release !== nothing
        push!(not_checked, "unsupported schema version in the Julia Rust $(uppercase(kind)) slice: $(release) ($(header_type))")
    elseif outcome == 0
        throw(RustBindingError(:fh_result_selection, -1, "valid result without a selected contract"))
    end

    root = Ref{FhHandle}(C_NULL)
    _fh_check(ccall(_fh_symbol(lib, :fh_result_metadata), Cint,
                   (FhHandle, Ref{FhHandle}), result, root), :fh_result_metadata)
    metadata = root[] == C_NULL ? nothing : _fh_value(lib, root[])
    return VerifyResult(path, kind, outcome == 0 && isempty(errors) && isempty(not_checked), stated, computed,
                        metadata, errors, warnings, not_checked)
end

"""
    rust_verify(path; library, sha256, profile = nothing) -> VerifyResult

Opt in to ABI 0.6 file verification for FASTA or GFA carrying FHR metadata,
FASTA carrying FHP metadata, or GFF3 carrying FHGFF3 metadata. The trusted
native library must be supplied by absolute path and SHA-256. With
`profile = nothing` (the existing bounded behavior), the engine's default support
profile is used and only the v0.6.0 FHR result is accepted; FHP and FHGFF3
readings then report `not_checked` rather than a pass. Passing
`profile = "test-narrow"` selects the bundled core-v0.6.0 Julia support profile
(current release v0.6.0, released v0.3.0--v0.6.0, no draft lane) for conformance
coverage of the released FHR FASTA/GFA, FHP FASTA and FHGFF3 fixtures. Every
accepted selected contract is still checked against this package's bundled
digest-pinned contract bytes of its own type.

`verify_file` remains the default Julia path for other containers, draft and
unchecked modes. The Rust profile never opens a draft lane.

Invalid, unsupported, and engine-limit outcomes live in the result. ABI failures
throw `RustBindingError`. The adapter copies metadata into native Julia values
before releasing the result, including `BigInt` integers and exact
`Rational{BigInt}` decimals where needed. Decimal scale outside ±4096 is refused.
"""
function rust_verify(path::AbstractString; library::AbstractString, sha256::AbstractString,
                     profile::Union{Nothing,AbstractString} = nothing)
    kind = kind_of(path)
    container = if kind == "fasta"
        FH_C_FASTA
    elseif kind == "fhp-fasta"
        FH_C_FHP_FASTA
    elseif kind == "gfa"
        FH_C_GFA
    elseif kind == "fhgff3"
        FH_C_GFF3
    else
        throw(ArgumentError("rust_verify requires a FASTA, FHP FASTA, GFA or GFF3 filename " *
                            "in the released Rust lane"))
    end
    return _with_fh_library(library, sha256; profile = profile) do lib, _, active_profile
        result, err = Ref{FhHandle}(C_NULL), Ref{FhHandle}(C_NULL)
        engine = C_NULL
        free_result = _fh_symbol(lib, :fh_result_free)
        free_error = _fh_symbol(lib, :fh_error_free)
        try
            engine = _fh_engine_with_profile(lib, active_profile)
            bytes = codeunits(String(path))
            rc = GC.@preserve bytes ccall(_fh_symbol(lib, :fh_verify_file), Cint,
                (FhHandle, Cint, Cint, Ptr{UInt8}, Csize_t, Ref{FhHandle}, Ref{FhHandle}),
                engine, FH_OP_VERIFY, container, pointer(bytes), length(bytes), result, err)
            rc == FH_OK || throw(_fh_call_error(lib, :fh_verify_file, rc, err[]))
            result[] != C_NULL || throw(RustBindingError(:fh_verify_file, -1, "null result"))
            return _fh_verify_result(lib, result[], path, kind, active_profile)
        finally
            ccall(free_result, Cvoid, (FhHandle,), result[])
            ccall(free_error, Cvoid, (FhHandle,), err[])
            ccall(_fh_symbol(lib, :fh_engine_free), Cvoid, (FhHandle,), engine)
        end
    end
end
