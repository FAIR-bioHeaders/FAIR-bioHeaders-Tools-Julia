# Julia Documentation Plan: FAIRBioHeaders.jl

This document outlines the plan for API and user documentation for the `FAIRBioHeaders.jl` wrapper.

## 1. Current State and Architecture Transition
The package is currently implemented as pure Julia.

**Project 14 (Rust Migration) Transition**:
This plan describes the documentation requirements for the *future* Rust-backed version of the package, where Julia serves as a thin wrapper via the C ABI and all FH semantics are delegated to the Rust core. Until the cutover is complete and verified, the current build is considered "pre-cutover." Documentation for the current native Julia implementation is maintained as a baseline.

## 2. Inventory of Existing Documentation
- **README.md**: Basic package overview.
- **docs/CAPABILITY.md**: Technical support matrix (measured capabilities).
- **docs/CONFORMANCE.md**: Documentation on the conformance vector suite.
- **Gap**: Lack of comprehensive docstrings for public API, user guides for installation/usage, and structured examples.

## 3. Documentation Scope and Coverage

### 3.1 API Reference (Docstrings)
Every public function will have a detailed Julia docstring.
- **Function Coverage**:
    - **Header Handling**: `read_fhr_header`, `read_fhr_file`, `scan_header`, `header_block`, `checksum_line`.
    - **Verification**: `verify_file`, `validate_record`, `header_checksum`, `checksum_value`.
    - **Metadata Access**: `metadata_of`, `select_records`.
    - **Checksums**: `header_checksum`, `checksum_value`.
    - **Contracts**: `bundled_contracts`, `select_contract`, `supported`.
    - **Draft Lane**: `load_draft`, `verify_draft_bytes`, `check_suite_pin`.
    - **FHGM/Model**: `check_fhgm_models`, `admits_extension_fields`.
    - **Bundle Audit**: `audit_bundled_schemas`.
    - **Conformance**: `run_conformance`, `summarise`.
    - **Other Exports**: All remaining exports (approx. 112 names) will be documented, ensuring 100% public surface coverage.
- **Detailed Content**:
    - **Signatures**: Clear type annotations for inputs and returns.
    - **Semantics**: Description of the Rust-backed logic (post-cutover) or native Julia logic (pre-cutover).
    - **Exceptions**: Documentation of thrown errors (e.g., `HeaderError`).
    - **Memory/Lifetimes**: Post-cutover, explicit guidance on buffer handling and the ownership of strings returned from the C ABI.

### 3.2 User Guides
- **Installation**: Guidance on installing via the General registry (once registered) or from source, including Rust toolchain requirements.
- **Quickstart**: A "Hello World" for reading and verifying a FAIR header.
- **Technical Guide**: Deep dive into the C ABI integration, JLL artifacts, and how to handle raw bytes vs strings.

### 3.3 Examples
- **Doctests**: Simple, executable examples within docstrings.
- **Example Suite**: A set of scripts demonstrating:
    - **Valid cases**: Success paths for different FHR types.
    - **Invalid cases**: Triggering specific errors (e.g., tampered bytes).
    - **Unsupported cases**: Behavior when encountering unknown schema versions.
- **Fixtures**: Examples will use the pinned conformance vectors from the `FAIR-bioHeaders-Specification` repository.

## 4. Technical Constraints and Rust Integration
- **Ownership**: Post-cutover, FH semantics (parsing, validation, checksums) are Rust-owned.
- **ABI**: Integration uses the C ABI. Documentation will explicitly mention the boundary between Julia's GC-managed memory and Rust's ownership.
- **Runtime Floor**: Documentation will maintain the Julia 1.12 floor due to SHA-512/256 requirements.

## 5. CI and Acceptance Plan

### 5.1 Native Julia Acceptance
- **Doctest**: `documenter` or native `test` suite to ensure doc examples are correct.
- **Native Tests**: Primary acceptance via `test/runtests.jl` using the actual installed package.
- **Conformance**: Validation against the 291 shared vectors.

### 5.2 Verification Guards
- **Receipts**: Test outputs matched against reference receipts.
- **C-ABI Boundary**: Post-cutover, tests specifically targeting the transition between Julia and Rust to ensure no memory leaks or corruption.

## 6. General Registration Evidence
This plan prepares the evidence required for the General registry submission (#23):
- [ ] Full API docstring coverage.
- [ ] Validated examples in the documentation.
- [ ] Documentation of installation and dependency requirements.
- [ ] Confirmed support for the targeted Julia version.
- [ ] Documentation of the maintenance owner and versioning policy.
- [ ] Native-language CI logic for documentation and examples.
