# Julia Documentation Plan: FAIRBioHeaders.jl

This document outlines the plan for API and user documentation for the Rust-backed `FAIRBioHeaders.jl` wrapper.

## 1. Inventory of Existing Documentation
- **README.md**: Basic package overview.
- **docs/CAPABILITY.md**: Technical support matrix (measured capabilities).
- **docs/CONFORMANCE.md**: Documentation on the conformance vector suite.
- **Gap**: Lack of comprehensive docstrings for public API, user guides for installation/usage, and structured examples.

## 2. Documentation Scope and Coverage

### 2.1 API Reference (Docstrings)
Every public function will have a detailed Julia docstring.
- **Function Coverage**:
    - `read_header()`: Parsing headers.
    - `verify_header()`: Integrity and contract validation.
    - `select_records()`: Filtering and selection.
    - `calculate_checksum()`: SHA-512/256 calculation.
- **Detailed Content**:
    - **Signatures**: Clear type annotations for inputs and returns.
    - **Semantics**: Description of the Rust-backed logic.
    - **Exceptions**: Documentation of thrown errors (e.g., `HeaderError`).
    - **Memory/Lifetimes**: Guidance on buffer handling and the ownership of strings returned from the C ABI.

### 2.2 User Guides
- **Installation**: Guidance on installing via the General registry (once registered) or from source, including Rust toolchain requirements.
- **Quickstart**: A "Hello World" for reading and verifying a FAIR header.
- **Technical Guide**: Deep dive into the C ABI integration, JLL artifacts, and how to handle raw bytes vs strings.

### 2.3 Examples
- **Doctests**: Simple, executable examples within docstrings.
- **Example Suite**: A set of scripts demonstrating:
    - **Valid cases**: Success paths for different FHR types.
    - **Invalid cases**: Triggering specific errors (e.g., tampered bytes).
    - **Unsupported cases**: Behavior when encountering unknown schema versions.
- **Fixtures**: Examples will use the pinned conformance vectors from `FAIR-bioHeaders-Specification`.

## 3. Technical Constraints and Rust Integration
- **Ownership**: FH semantics (parsing, validation, checksums) are Rust-owned. Julia provides the high-level interface.
- **ABI**: Integration uses the C ABI. Documentation will explicitly mention the boundary between Julia's GC-managed memory and Rust's ownership.
- **Runtime Floor**: Documentation will maintain the Julia 1.12 floor due to SHA-512/256 requirements.

## 4. CI and Acceptance Plan

### 4.1 Native Julia Acceptance
- **Doctest**: `documenter` or native `test` suite to ensure doc examples are correct.
- **Native Tests**: Primary acceptance via `test/runtests.jl` using the actual installed package.
- **Conformance**: Validation against the 291 shared vectors.

### 4.2 Verification Guards
- **Receipts**: Test outputs matched against reference receipts.
- **C-ABI Boundary**: Tests specifically targeting the transition between Julia and Rust to ensure no memory leaks or corruption.

## 5. General Registration Evidence
This plan prepares the evidence required for the General registry submission (#23):
- [ ] Full API docstring coverage.
- [ ] Validated examples in the documentation.
- [ ] Documentation of installation and dependency requirements.
- [ ] Confirmed support for the targeted Julia version.
