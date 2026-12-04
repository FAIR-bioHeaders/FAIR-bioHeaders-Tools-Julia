module FhcoreCabiProbe

# Disposable C-ABI qualification probe for FAIR-bioHeaders-Tools-Julia.
#
# Scope: issues #20 (shared Rust C ABI wrapper) and #21 (installed artifacts).
# This is a *probe*, not the supported implementation. It loads one exact
# `libfhcore` shared library through Julia's `Libdl`/`ccall` and writes a JSON
# receipt. It never falls back to an arbitrary system library, never touches
# Python, and never writes under `src/` or `test/`. See README.md.

using SHA: sha256
using Libdl

# -------------------------------------------------------------------------
# C ABI constants, copied from crates/fair-bioheaders-tools-capi/include/fhcore.h
# at Tools tag core-v0.4.0 (commit 23c2ccd198e709fbb948fc013074647234409766).
# The probe fails closed when the library disagrees with these expectations.
# -------------------------------------------------------------------------
const FH_OP_VALIDATE = 0
const FH_OP_VERIFY = 1

const FH_C_FASTA = 1
const FH_C_FHP_FASTA = 2
const FH_C_GFA = 3
const FH_C_GFF3 = 4
const FH_C_METADATA_YAML = 5
const FH_C_METADATA_JSON = 6

const FH_LAYER_SCHEMA = 3
const FH_STATUS_PASS = 0
const FH_STATUS_FAIL = 1

const FH_OUTCOME_VALID = 0
const FH_OUTCOME_INVALID = 1

const FH_OK = 0
const FH_E_NULL_ARG = 1
const FH_E_INVALID_HANDLE = 2
const FH_E_INVALID_ARGUMENT = 3
const FH_E_RANGE = 4
const FH_E_INTERNAL = 9

const FH_CAP_PROFILES = 0
const FH_CAP_CONTAINERS = 1
const FH_CAP_DRAFT_LANES = 2
const FH_CAP_RULES = 3

const FH_SEL_HEADER_TYPE = 0
const FH_SEL_RELEASE = 1
const FH_SEL_SCHEMA_SHA256 = 3
const FH_PROV_BUNDLE_ID = 2
const FH_PROV_BUNDLE_MANIFEST_SHA256 = 3

const FH_DIAG_CODE = 0
const FH_DIAG_MESSAGE = 2
const FH_DIAG_BYTE_OFFSET = 3
const FH_DIAG_BYTE_LEN = 4

# Pins name the reviewed source, interface and resource bundle separately.
# A header digest alone does not identify the implementation that built a library.
const EXPECTED_ABI = (0, 4)
const EXPECTED_ENGINE = "0.4.0"
const EXPECTED_SOURCE = "23c2ccd198e709fbb948fc013074647234409766"
const EXPECTED_BUNDLE_ID = "fhb-e4069b5663d5922e"
const EXPECTED_BUNDLE_SHA256 = "e4069b5663d5922eb8e4cbe76bff09300fd4cd9a8390776ff36e61d49d14724b"
const EXPECTED_HEADER_SHA256 = "5cc3466dbc6376f725a300ad0648b13292a0a3ef1ffecd89d378e8fb1a68e13c"
const EXPECTED_SCHEMA_SHA256 = "694ab5afaf8c3743eacf9e2aacb5551f7cbe37073b6f4afc3ae4a65b47f9d4df"

# The symbols the probe resolves. `fh_test_panic` is deliberately absent: it is
# a test-only export of the separate fault-injection build and is resolved by
# the panic case alone.
const REQUIRED_SYMBOLS = (
    :fh_abi_major,
    :fh_abi_minor,
    :fh_engine_version,
    :fh_options_new,
    :fh_options_free,
    :fh_engine_new,
    :fh_engine_free,
    :fh_engine_capability_count,
    :fh_engine_capability_at,
    :fh_verify_bytes,
    :fh_result_outcome,
    :fh_result_layer_status,
    :fh_result_selection,
    :fh_result_provenance,
    :fh_result_checksum_matches,
    :fh_result_free,
    :fh_result_diagnostic_count,
    :fh_diag_text,
    :fh_diag_int,
    :fh_error_message,
    :fh_error_free,
)

# -------------------------------------------------------------------------
# Helpers
# -------------------------------------------------------------------------

struct ProbeFailure <: Exception
    case::String
    message::String
end

Base.showerror(io::IO, e::ProbeFailure) = print(io, "FhcoreCabiProbe[$(e.case)]: $(e.message)")

sha256_file(path::AbstractString) = open(path) do io
    bytes2hex(sha256(io))
end

read_bytes(path::AbstractString) = read(path)

cstr(ptr::Ptr{UInt8}, n::Csize_t) = ptr == C_NULL ? "" : unsafe_string(ptr, n)

# Absolute-path test that does not depend on a Base helper being exported.
is_absolute_path(p::AbstractString) =
    startswith(p, '/') ||
    (Sys.iswindows() && (occursin(r"^[A-Za-z]:[\\/]", p) || startswith(p, "\\\\")))

function json_escape(s::AbstractString)
    out = IOBuffer()
    for c in s
        if c == '\\'
            print(out, "\\\\")
        elseif c == '"'
            print(out, "\\\"")
        elseif UInt32(c) < 0x20
            print(out, "\\u", string(UInt32(c); base=16, pad=4))
        else
            print(out, c)
        end
    end
    return String(take!(out))
end

function json_emit(out::IO, value, indent::Int = 0)
    pad = "  "^indent
    if value isa AbstractDict
        println(out, "{")
        ks = collect(string(k) for k in keys(value))
        for (i, k) in enumerate(ks)
            print(out, "  "^(indent + 1), "\"", json_escape(k), "\": ")
            json_emit(out, value[k], indent + 1)
            println(out, i == length(ks) ? "" : ",")
        end
        print(out, pad, "}")
    elseif value isa AbstractVector
        println(out, "[")
        for (i, v) in enumerate(value)
            print(out, "  "^(indent + 1))
            json_emit(out, v, indent + 1)
            println(out, i == length(value) ? "" : ",")
        end
        print(out, pad, "]")
    elseif value isa Bool
        print(out, value ? "true" : "false")
    elseif value isa Integer || value isa Real
        print(out, string(value))
    elseif value isa AbstractString
        print(out, "\"", json_escape(value), "\"")
    elseif value === nothing
        print(out, "null")
    else
        print(out, "\"", json_escape(string(value)), "\"")
    end
end

# -------------------------------------------------------------------------
# Library handle. Exact absolute path only: no PATH search, no bare name.
# -------------------------------------------------------------------------

mutable struct Library
    path::String
    handle::Ptr{Cvoid}
    f::Dict{Symbol,Ptr{Cvoid}}
end

"""
    load_library(path) -> NamedTuple

`dlopen` the exact absolute `path`. A missing file, a relative path, a bare name
or a `~` path is refused: the check is on the argument as given, before
`abspath`/`expanduser`, so a bare name cannot be silently resolved against the
working directory. Symbols are resolved with `dlsym`; missing ones are reported,
not fatal, so the identity cases can be isolated from the symbol cases.
"""
function load_library(path::AbstractString; expected_sha256::AbstractString = "")
    raw = String(path)
    is_absolute_path(raw) || return (ok = false, lib = nothing,
                                    detail = "library path must be absolute as given (no bare-name, relative or PATH fallback): $raw")
    abs = abspath(expanduser(raw))
    isfile(abs) || return (ok = false, lib = nothing, detail = "no such file: $abs")
    occursin(r"^[0-9a-f]{64}$", expected_sha256) ||
        return (ok=false, lib=nothing, detail="required independently supplied library SHA-256 pin is missing or malformed")
    actual = sha256_file(abs)
    actual == expected_sha256 ||
        return (ok=false, lib=nothing, detail="library SHA-256 mismatch: expected $expected_sha256, got $actual (not loaded)")
    handle = Libdl.dlopen_e(abs)
    handle == C_NULL && return (ok = false, lib = nothing, detail = "dlopen failed: $abs")
    f = Dict{Symbol,Ptr{Cvoid}}()
    for sym in REQUIRED_SYMBOLS
        ptr = Libdl.dlsym_e(handle, string(sym))
        ptr == C_NULL || (f[sym] = ptr)
    end
    return (ok = true, lib = Library(abs, handle, f), detail = abs)
end

missing_symbols(lib::Library) = [string(s) for s in REQUIRED_SYMBOLS if !haskey(lib.f, s)]

# -------------------------------------------------------------------------
# Identity and calls (all through resolved function pointers)
# -------------------------------------------------------------------------

function abi_identity(lib::Library)
    for s in (:fh_abi_major, :fh_abi_minor, :fh_engine_version)
        haskey(lib.f, s) || return (ok = false, major = 0, minor = 0, version = "",
                                    detail = "missing symbol: $s")
    end
    major = ccall(lib.f[:fh_abi_major], UInt32, ())
    minor = ccall(lib.f[:fh_abi_minor], UInt32, ())
    out = Ref{Ptr{UInt8}}(C_NULL)
    len = Ref{Csize_t}(0)
    rc = ccall(lib.f[:fh_engine_version], Cint, (Ptr{Ptr{UInt8}}, Ptr{Csize_t}), out, len)
    rc == FH_OK || return (ok = false, major = UInt32(major), minor = UInt32(minor), version = "",
                           detail = "fh_engine_version rc=$rc")
    return (ok = true, major = UInt32(major), minor = UInt32(minor), version = cstr(out[], len[]), detail = "")
end

function new_engine(lib::Library)
    for s in (:fh_options_new, :fh_options_free, :fh_engine_new)
        haskey(lib.f, s) || return (ok = false, engine = C_NULL, detail = "missing symbol: $s")
    end
    opts = Ref{Ptr{Cvoid}}(C_NULL)
    rc = ccall(lib.f[:fh_options_new], Cint, (Ptr{Ptr{Cvoid}},), opts)
    rc == FH_OK || return (ok = false, engine = C_NULL, detail = "fh_options_new rc=$rc")
    engine = Ref{Ptr{Cvoid}}(C_NULL)
    err = Ref{Ptr{Cvoid}}(C_NULL)
    rc = ccall(lib.f[:fh_engine_new], Cint, (Ptr{Cvoid}, Ptr{Ptr{Cvoid}}, Ptr{Ptr{Cvoid}}), opts[], engine, err)
    ccall(lib.f[:fh_options_free], Cvoid, (Ptr{Cvoid},), opts[])
    rc == FH_OK || begin
        if err[] != C_NULL && haskey(lib.f, :fh_error_free)
            ccall(lib.f[:fh_error_free], Cvoid, (Ptr{Cvoid},), err[])
        end
        return (ok = false, engine = C_NULL, detail = "fh_engine_new rc=$rc")
    end
    return (ok = true, engine = engine[], detail = "")
end

function error_message(lib::Library, err::Ptr{Cvoid})
    err == C_NULL && return ""
    haskey(lib.f, :fh_error_message) || return ""
    p = Ref{Ptr{UInt8}}(C_NULL)
    n = Ref{Csize_t}(0)
    rc = ccall(lib.f[:fh_error_message], Cint, (Ptr{Cvoid}, Ptr{Ptr{UInt8}}, Ptr{Csize_t}), err, p, n)
    rc == FH_OK || return ""
    return cstr(p[], n[])
end

free_result(lib, r) = r == C_NULL || ccall(lib.f[:fh_result_free], Cvoid, (Ptr{Cvoid},), r)
free_error(lib, e) = e == C_NULL || ccall(lib.f[:fh_error_free], Cvoid, (Ptr{Cvoid},), e)
free_engine(lib, e) = e == C_NULL || ccall(lib.f[:fh_engine_free], Cvoid, (Ptr{Cvoid},), e)
free_options(lib, o) = o == C_NULL || ccall(lib.f[:fh_options_free], Cvoid, (Ptr{Cvoid},), o)

# The `free_*` helpers above deliberately short-circuit on NULL, so a control
# that wants to qualify the *native* NULL handling must call the entry points
# directly. These do not short-circuit.
native_free_result(lib, r) = ccall(lib.f[:fh_result_free], Cvoid, (Ptr{Cvoid},), r)
native_free_error(lib, e) = ccall(lib.f[:fh_error_free], Cvoid, (Ptr{Cvoid},), e)
native_free_engine(lib, e) = ccall(lib.f[:fh_engine_free], Cvoid, (Ptr{Cvoid},), e)
native_free_options(lib, o) = ccall(lib.f[:fh_options_free], Cvoid, (Ptr{Cvoid},), o)

"""
    verify_bytes(lib, engine, op, container, data) -> NamedTuple

One `fh_verify_bytes` call. `data` is explicitly preserved across the call so
the GC cannot reclaim it while the engine reads it. Returns the rc, the
outcome, the checksum tri-state, the schema status, the selection fields, the
diagnostic summary and the raw result/error handles (both owned by the caller).
"""
function verify_bytes(lib::Library, engine::Ptr{Cvoid}, op::Integer, container::Integer, data::Vector{UInt8})
    out = Ref{Ptr{Cvoid}}(C_NULL)
    err = Ref{Ptr{Cvoid}}(C_NULL)
    rc = GC.@preserve data begin
        ccall(
            lib.f[:fh_verify_bytes],
            Cint,
            (Ptr{Cvoid}, Cint, Cint, Ptr{UInt8}, Csize_t, Ptr{Ptr{Cvoid}}, Ptr{Ptr{Cvoid}}),
            engine, Cint(op), Cint(container), pointer(data), Csize_t(length(data)), out, err,
        )
    end
    (rc == FH_OK) || return (rc = rc, outcome = -1, checksum = -1, schema_status = -1,
                             sha256 = "", release = "", header_type = "", bundle_id="", bundle_sha256="", diags = [],
                             result = C_NULL, err = err[])
    result = out[]
    result == C_NULL && return (rc = rc, outcome = -1, checksum = -1, schema_status = -1,
                                sha256 = "", release = "", header_type = "", bundle_id="", bundle_sha256="", diags = [],
                                result = C_NULL, err = err[])
    outcome = ccall(lib.f[:fh_result_outcome], Cint, (Ptr{Cvoid},), result)
    tri = Ref{Cint}(-2)
    rc_ck = ccall(lib.f[:fh_result_checksum_matches], Cint, (Ptr{Cvoid}, Ptr{Cint}), result, tri)
    status = Ref{Cint}(-2)
    reason = Ref{Ptr{UInt8}}(C_NULL)
    rlen = Ref{Csize_t}(0)
    ccall(lib.f[:fh_result_layer_status], Cint,
          (Ptr{Cvoid}, Cint, Ptr{Cint}, Ptr{Ptr{UInt8}}, Ptr{Csize_t}),
          result, Cint(FH_LAYER_SCHEMA), status, reason, rlen)
    sel(field) = begin
        p = Ref{Ptr{UInt8}}(C_NULL)
        n = Ref{Csize_t}(0)
        ccall(lib.f[:fh_result_selection], Cint, (Ptr{Cvoid}, Cint, Ptr{Ptr{UInt8}}, Ptr{Csize_t}),
              result, Cint(field), p, n)
        cstr(p[], n[])
    end
    prov(field) = begin
        p = Ref{Ptr{UInt8}}(C_NULL)
        n = Ref{Csize_t}(0)
        rc = ccall(lib.f[:fh_result_provenance], Cint,
                   (Ptr{Cvoid}, Cint, Ptr{Ptr{UInt8}}, Ptr{Csize_t}), result, Cint(field), p, n)
        rc == FH_OK ? cstr(p[], n[]) : ""
    end
    nd = Int(ccall(lib.f[:fh_result_diagnostic_count], Csize_t, (Ptr{Cvoid},), result))
    diags = Vector{NamedTuple}()
    for i in 1:nd
        code = Ref{Ptr{UInt8}}(C_NULL)
        clen = Ref{Csize_t}(0)
        ccall(lib.f[:fh_diag_text], Cint, (Ptr{Cvoid}, Csize_t, Cint, Ptr{Ptr{UInt8}}, Ptr{Csize_t}),
              result, i - 1, Cint(FH_DIAG_CODE), code, clen)
        msg = Ref{Ptr{UInt8}}(C_NULL)
        mlen = Ref{Csize_t}(0)
        ccall(lib.f[:fh_diag_text], Cint, (Ptr{Cvoid}, Csize_t, Cint, Ptr{Ptr{UInt8}}, Ptr{Csize_t}),
              result, i - 1, Cint(FH_DIAG_MESSAGE), msg, mlen)
        off = Ref{Int64}(-1)
        ccall(lib.f[:fh_diag_int], Cint, (Ptr{Cvoid}, Csize_t, Cint, Ptr{Int64}),
              result, i - 1, Cint(FH_DIAG_BYTE_OFFSET), off)
        blen = Ref{Int64}(-1)
        ccall(lib.f[:fh_diag_int], Cint, (Ptr{Cvoid}, Csize_t, Cint, Ptr{Int64}),
              result, i - 1, Cint(FH_DIAG_BYTE_LEN), blen)
        push!(diags, (code = cstr(code[], clen[]), message = cstr(msg[], mlen[]),
                      byte_offset = off[], byte_len = blen[]))
    end
    return (rc = rc, outcome = Cint(outcome), checksum = Cint(rc_ck == FH_OK ? tri[] : -1),
            schema_status = Cint(status[]), sha256 = sel(FH_SEL_SCHEMA_SHA256),
            release = sel(FH_SEL_RELEASE), header_type = sel(FH_SEL_HEADER_TYPE),
            bundle_id=prov(FH_PROV_BUNDLE_ID), bundle_sha256=prov(FH_PROV_BUNDLE_MANIFEST_SHA256),
            diags = diags, result = result, err = err[])
end

"""
    capabilities(lib, engine) -> Dict{Int,Vector{String}}

Enumerate `fh_engine_capability_count`/`fh_engine_capability_at` for the four
capability kinds. A missing symbol or a non-OK rc throws `ProbeFailure`.
"""
function capabilities(lib::Library, engine::Ptr{Cvoid})
    for s in (:fh_engine_capability_count, :fh_engine_capability_at)
        haskey(lib.f, s) || throw(ProbeFailure("capability-enumeration", "missing symbol: $s"))
    end
    out = Dict{Int,Vector{String}}()
    for kind in (FH_CAP_PROFILES, FH_CAP_CONTAINERS, FH_CAP_DRAFT_LANES, FH_CAP_RULES)
        n = Ref{Csize_t}(0)
        rc = ccall(lib.f[:fh_engine_capability_count], Cint, (Ptr{Cvoid}, Cint, Ptr{Csize_t}),
                   engine, Cint(kind), n)
        rc == FH_OK || throw(ProbeFailure("capability-enumeration", "capability_count kind=$kind rc=$rc"))
        items = String[]
        count = Int(n[])
        for i in 1:count
            p = Ref{Ptr{UInt8}}(C_NULL)
            l = Ref{Csize_t}(0)
            rc2 = ccall(lib.f[:fh_engine_capability_at], Cint,
                        (Ptr{Cvoid}, Cint, Csize_t, Ptr{Ptr{UInt8}}, Ptr{Csize_t}),
                        engine, Cint(kind), i - 1, p, l)
            rc2 == FH_OK || throw(ProbeFailure("capability-enumeration", "capability_at kind=$kind i=$i rc=$rc2"))
            push!(items, cstr(p[], l[]))
        end
        out[kind] = items
    end
    return out
end

end
