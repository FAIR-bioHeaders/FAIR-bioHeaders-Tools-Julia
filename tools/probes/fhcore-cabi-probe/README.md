# fhcore-cabi-probe — disposable C-ABI qualification probe

**Status: disposable research probe, not an implementation and not an acceptance
gate.** It exists to qualify the two prerequisite questions for
[#20](https://github.com/FAIR-bioHeaders/FAIR-bioHeaders-Tools-Julia/issues/20)
(shared Rust C ABI wrapper) and
[#21](https://github.com/FAIR-bioHeaders/FAIR-bioHeaders-Tools-Julia/issues/21)
(installed artifacts) before any wrapper code is written. Delete it, and its CI
job, when the real wrapper lands.

It is a *probe*: it loads one exact `libfhcore` shared library through Julia's
`Libdl`/`ccall`, exercises the boundary, and writes a JSON receipt. It never
falls back to an arbitrary system library, never touches Python, and never
writes under `src/` or `test/`.

## Artifact prerequisite (there is no published C-ABI library)

No released `libfhcore` shared library exists. The `core-v0.4.0` wheels/sdist
carry the Python extension module, whose `_native.abi3.so` exports **zero**
`fh_*` symbols; the C ABI is not a published artifact. The probe therefore
requires a library **built from the pinned Tools source**:

| Item | Value |
| --- | --- |
| Repository | `FAIR-bioHeaders/FAIR-bioHeaders-Tools` |
| Tag | `core-v0.4.0` (peels to `23c2ccd198e709fbb948fc013074647234409766`) |
| Crate | `fair-bioheaders-tools-capi` |
| Header | `crates/fair-bioheaders-tools-capi/include/fhcore.h` |
| Header SHA-256 | `5cc3466dbc6376f725a300ad0648b13292a0a3ef1ffecd89d378e8fb1a68e13c` |

Build (from that commit):

```sh
cargo build -p fair-bioheaders-tools-capi --release
cargo build -p fair-bioheaders-tools-capi --release --features fault-injection
```

Measured on the authoring host (macOS 27.2.0, Darwin arm64/aarch64, Apple clang
21.0.0, rustc/cargo 1.100.1, Julia 1.13.4, Darwin system libc):

| Artifact | Bytes | SHA-256 |
| --- | --- | --- |
| `libfhcore.dylib` (release) | 8,755,152 | `3638bebbb4f703838a46f207b4ccfdc27e5f20e9f35385b3ac427433aa8fb98d` |
| `libfhcore.dylib` (`fault-injection`) | 8,754,864 | `b781f5a0c9e95402e6f3d8f59bca4535215547983db5ceca10eacdd330e58a43` |

The release library exports 111 `fh_*` symbols and **no** `fh_test_panic`; the
fault-injection build exports 112, adding `fh_test_panic`. The fault-injection
build is test-only and must never ship.

Byte-reproducibility of the dylib was **not** verified across hosts or toolchains;
the SHA-256 values are recorded evidence for the measured host, and CI verifies
the library's *reported identity* (`fh_abi_major`/`fh_abi_minor`/`fh_engine_version`)
plus the pinned header digest rather than gating on a byte-reproducible build.

## Running

```sh
julia --project=. run_qualification.jl \
  --lib /abs/libfhcore.dylib \
  --header /abs/fhcore.h \
  --fixtures-dir /abs/fixtures \
  --fault-lib /abs/libfhcore-fault-injection.dylib \
  --out receipt.json

julia --project=. run_negative_controls.jl \
  --lib /abs/libfhcore.dylib --header /abs/fhcore.h \
  --fixtures-dir /abs/fixtures --fault-lib /abs/libfhcore-fault-injection.dylib
```

`--lib` must be an absolute path, and the check is on the argument as given,
before `abspath`/`expanduser`: a bare name (`libfhcore.dylib`) or a relative path
is refused even when a file of that name exists in the working directory.
`dlopen` on a bare name would resolve against the working directory, which is
exactly the fallback this probe exists to rule out. There is no other discovery
mechanism.

## Required cases

The initial receipt listed 14 required cases plus `manifest-fail-closed`.
The December 4 extension below is operative and adds source, artifact and bundle
pins; the guard is itself required by native receipt validation. Any absent, duplicated or
failing case fails the run.

| Case | What it qualifies |
| --- | --- |
| `library-load` | exact-path `dlopen`; no `PATH` search |
| `header-pin` | header SHA-256 equals the pinned cbindgen output |
| `abi-identity` | `fh_abi_major`/`fh_abi_minor` == 0.4 |
| `engine-version` | `fh_engine_version` == `0.4.0` |
| `symbol-presence` | all 21 resolved `fh_*` symbols present |
| `capability-enumeration` | 4 capability kinds; `metadata-yaml`/`metadata-json` containers; `R3`,`R4`,`V5`,`V6` rules |
| `validate-metadata-valid` | YAML `VALIDATE` → `FH_OUTCOME_VALID`, schema layer pass, schema SHA-256 pinned |
| `verify-fasta-checksum` | FASTA `VERIFY` → valid and checksum tri-state `1` (matched) |
| `bytes-nul-non-utf8` | exact-length byte transport past a NUL and a non-UTF-8 byte |
| `rooted-buffer-lifetime` | buffer rooted across the call under GC pressure; bytes intact |
| `ownership-deallocation` | result/error/engine released through matching frees; NULL frees are no-ops; engine reusable after free |
| `structured-errors` | NULL handle → `FH_E_NULL_ARG`; bad container/op → `FH_E_INVALID_ARGUMENT` with a message |
| `panic-boundary` | `fh_test_panic` returns `FH_E_INTERNAL` with a message and the process survives |
| `installed-discovery-outside-source` | library directory is outside the probe package tree |

### The `bytes-nul-non-utf8` differential

The same YAML prefix is verified three ways. It validates alone; a single
trailing `0x00` must reject with `YAML.syntax`; a trailing `0xff 0xfe` must
reject with `R6.invalid-utf8`. A C-string read would truncate at the NUL and see
the valid prefix, so the NUL case proves the exact length travelled. The
non-UTF-8 diagnostic must also name `position 1452`, which is exactly the length
of the valid prefix — a measured, byte-precise confirmation that the engine saw
byte 1452 rather than a NUL-terminated or UTF-8-reinterpreted buffer.

## Negative controls

`run_negative_controls.jl` compiles `controls/stub_fhcore.c` twice (the only C in
the probe; see "Control infrastructure language" below) and runs the same case
runner with one deliberately bad input per control. Each control must fail
closed, and must fail on the expected case:

| Control | Expected failing case |
| --- | --- |
| missing library path | `library-load` |
| absolute path to a non-library file | `library-load` |
| bare library name, with a loadable library of that name present in the working directory | `library-load` |
| header with one appended byte | `header-pin` |
| stub library reporting ABI 0.3 | `abi-identity` |
| stub library reporting engine 9.9.9 | `engine-version` |
| missing fixtures directory | `validate-metadata-valid` |
| `--fault-lib` omitted | `panic-boundary` |
| release library passed as `--fault-lib` (no `fh_test_panic`) | `panic-boundary` |
| `--drop-case panic-boundary` | `manifest-fail-closed` |
| `--duplicate-case panic-boundary` | `manifest-fail-closed` |

The stub exports every required symbol, so `wrong-abi` and `wrong-engine` fail
on identity alone rather than being confounded by missing symbols. The
`--drop-case` and `--duplicate-case` hooks exist only to prove the manifest guard
can fail: the first removes a required case, the second records one twice, and
`manifest-fail-closed` rejects both instead of silently overwriting.

Each control also requires its prerequisite cases to pass (for example
`wrong-engine` requires `symbol-presence` and `abi-identity` to pass) and counts
only cases that failed for a reason other than a skipped dependency, so a control
cannot be satisfied by a collateral failure. The two manifest controls go further
and require the manifest to fail for exactly their declared reason: the
`absent`, `failing` and `duplicated` fields of its detail must match, so a
dropped or duplicated case cannot hide behind unrelated failures. Operational
calls in the probe are gated on the library reporting the pinned identity, so a
rejected library is never called with 0.4 signatures.

### Control infrastructure language

`controls/stub_fhcore.c` is the only non-Julia, non-Rust source in the probe. It
is compiled by the host C compiler at control time and is never loaded by the
supported package. Issue #20's acceptance criteria explicitly allow "Cargo/native
compilers, package-build tools, workflow YAML, shell setup and artifact
transport", and a C-ABI qualification needs a C linkable object to isolate one
failure at a time; a Julia-only fake cannot produce a `dlopen`-able library with
chosen `fh_*` definitions. Recorded here as the required justification for an
otherwise-unrelated-language artifact.

## Measured host facts

The receipt records `os`, `arch`, `julia` and `libc`. Two native hosts have been
measured, and both are green:

| Host | os / arch / libc | Julia | Result |
| --- | --- | --- | --- |
| authoring host | Darwin / aarch64 / Darwin system libc | 1.13.4 | 15/15 cases, all 11 controls |
| `ubuntu-latest` CI | Linux / x86_64 / glibc | 1.12.7 | 15/15 cases, all 11 controls |

The two hosts produce different library digests (the Linux release artifact is
`5b60e6c4f035f44bfa96d320a6ec31922ef26c82dd49244cd8020b2af0b7cf9e`), which is
why the byte digest is recorded as evidence and the library's reported identity
is what CI gates on. The probe is platform-neutral apart from the `dlopen` call
and the `.dylib`/`.so` suffix used by the controls.

## musl / Alpine: NOT_RUN, with a narrow exception

**The Julia-on-musl leg is NOT_RUN and is not claimed.** What was measured:

* The family's existing Alpine image (`fh-core-alpine:acceptance-…`, Alpine
  3.22.8, aarch64) is musl (`/lib/ld-musl-aarch64.so.1`) and ships a **static**
  `/usr/local/lib/libfhcore.a`; it contains **no Julia runtime**.
* No matching current official Julia musl runtime is qualified here, and no Yggdrasil/JLL artifact for
  this wrapper exists yet (issue #21). A glibc Julia cannot load a musl-built
  shared object.

So the real distribution path is the issue #21 path: a BinaryBuilder/Yggdrasil
JLL artifact built per-target, with a Julia runtime matching that target's libc.
The narrow exception to document for a slim Alpine image is: **an Alpine image
needs a matching musl Julia runtime and a loadable C-ABI product, measured
natively first (a static archive by itself cannot be loaded by this probe).** Until then, Alpine/musl
is an experimental, unsupported target and a cross-build or import-only success
is not evidence.

A second, independent musl measurement is still missing: no native musl run of
this probe has been executed. Recording it here as NOT_RUN rather than inferring
it from the Darwin result.

## Boundaries

* Not acceptance. The 291-vector gate in `.github/workflows/ci.yml` is
  untouched; this probe joins a separate workflow.
* Not the wrapper. It is a disposable qualification harness. It writes nothing
  under `src/` or `test/`.
* No Python, no package publication, no artifact deposit, no deployment.
* The library is loaded from an explicit absolute path only. No bare name, no
  `PATH`, no system library.

## December 4 qualification extension (same disposable probe)

The earlier 15-case/11-control measurements above are historical evidence, not
receipts for this extension. The current runner requires **17 named cases plus
the manifest guard (18 total)**. New required cases are `source-pin`,
`library-digest` and `bundle-identity`.

The source checkout must be a clean tracked tree at
`23c2ccd198e709fbb948fc013074647234409766`, and its bundle manifest must have
SHA-256 `e4069b5663d5922eb8e4cbe76bff09300fd4cd9a8390776ff36e61d49d14724b`.
The existing `fh_result_provenance` export supplies the measured
`fhb-e4069b5663d5922e` bundle ID and full manifest digest; no ABI export is added.
The library must be outside **both the Julia repository and the declared core
source tree**, resolving symlinks before checking containment.

Add these required arguments to **both** commands in Running:

```sh
--core-source-root /abs/clean-pinned-Tools-checkout \
--lib-sha256 <trusted-release-library-sha256> \
--fault-sha256 <trusted-test-only-library-sha256>
```

For the already measured Darwin libraries, the two SHA-256 values in the
Artifact prerequisite table are the pins. The runner verifies each hash **before
`dlopen`**; it does not discover or bless a new hash itself. CI binds hashes
immediately after a clean pinned-source `--locked` build and passes them to the
separate qualification phase. The build executes from the core checkout so its
pinned Rust toolchain is selected. This checks the chosen source and artifact
separately: a common header or self-reported version alone cannot attest which
implementation produced a binary. Source-to-binary provenance still relies on
the trusted build/recorded artifact receipt; cross-host byte reproducibility is
not claimed. Do not substitute an arbitrary system library and compute a new
pin at verification time.

The new controls cover wrong/missing library pins, wrong fault-library pins,
missing source, wrong bundle ID/digest, an inside-source library and zero recorded
cases. Julia-native accounting controls reject absent, empty, skipped/not-run,
non-boolean and duplicated results. The native receipt validator also rejects
empty receipts, zero recorded counts, duplicate fields, missing bundle identity
and unbound artifact digests. Receipt JSON escapes all 32 C0 characters. CI uses
`check_receipt.jl` rather than shell parsing to decide whether a receipt passes.
There are 30 named negative/receipt controls; the runner requires all 30 unique
controls to execute successfully. With `--out CONTROLS.json` it also emits their
Julia-native receipt, which CI uploads separately from the 18-case receipt.

**Panic boundary:** the test covers Rust unwinding contained by the existing
C-ABI guard and returned as `FH_E_INTERNAL`. It does not establish recovery from
abort/OOM, `panic=abort`, double panic or panic during unwinding, stack overflow,
signals, unsafe/FFI memory corruption or an incompatible native signature.

### Runtime and JLL prerequisites, checked December 4

- The current [official Julia 1.13.4 manual downloads](https://julialang.org/downloads/manual-downloads/)
  list Linux glibc x86 and ARM builds; they do not list a matching musl runtime.
  This is a statement about the selected current distribution, not a claim that
  no historical/community musl Julia has ever existed.
- [JLL products](https://docs.binarybuilder.org/stable/jll/) are per-target
  artifacts with `Artifacts.toml` hashes and generated platform wrappers. A
  future `libfhcore` LibraryProduct must match the Julia runtime's CPU, OS and
  libc, and report the exact accepted ABI/engine/bundle. No family JLL has been
  submitted or published by this probe.
- A static `libfhcore.a` in the existing Alpine core image is **not** a shared
  library that Julia can `dlopen`. A tested musl runtime plus a matching loadable
  C-ABI library (or separately reviewed static-link arrangement) is still needed.
  This is not a blanket assertion that Rust/musl cannot produce a shared object.
- The narrow interim exception is a **glibc slim runtime** with an official Julia
  runtime and matching glibc C-ABI artifact. The existing native Linux x86_64
  receipt qualifies that host's boundary; it does not qualify a new container.
  Alpine/musl and an arm64 Linux/container/JLL path remain NOT_RUN here until
  native installed-runtime measurements exist. No emulation or cross-build is
  credited as native support.

Current pre-G1 supported-package tests, schemas, fixtures, public API and Julia
floor are unchanged. No production wrapper scaffolding, Yggdrasil/General/JLL
submission or image push is part of this extension.
