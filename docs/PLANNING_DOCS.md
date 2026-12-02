# Julia Documentation Plan: FAIRBioHeaders.jl

This document outlines the plan for API and user documentation for the `FAIRBioHeaders.jl` package.

## 1. Architecture and Transition State
The package is currently implemented as **pure Julia**. It provides high-performance parsing and validation of FAIR-bioHeaders metadata using native Julia logic.

**Project 14 (Rust Migration) Roadmap**:
This plan serves as the baseline for the current native implementation and defines the documentation requirements for the future Rust-backed version.
- **Current**: Pure Julia implementation.
- **Future**: A thin Julia wrapper around a Rust core via the C ABI (ABI 0.3).
- **Transition**: Documentation for the future version will explicitly detail the C ABI boundary, JLL artifact dependencies, and the shift in ownership of the FH semantics from Julia to Rust.

## 2. API Reference and Docstring Coverage
Every public export defined in `src/FAIRBioHeaders.jl` will have a comprehensive docstring. Coverage is tracked against the actual exported names.

### 2.1 Export Inventory
- **Byte Layer & Framing**: `scan_lines`, `header_checksum`, `checksum_value`, `header_block`, `checksum_line`, `PREFIX`, `kind_of`.
- **Gzip/BGZF Handling**: `is_gzip`, `decompress_gzip`, `read_file_bytes`, `foreach_chunk`.
- **Metadata Parsing**: `read_fhr_header`, `read_fhr_file`, `FHRHeader`, `metadata_of`, `HeaderError`, `portable_plain_tag`, `yaml11_tag`, `yaml12_tag`, `unescape_double`, `fold_lines`.
- **Contract Validation**: `bundled_contracts`, `select_contract`, `parse_citation`, `validate_record`, `contract_validator`, `UnsupportedContract`, `supported`, `v6_warning`, `link_scheme_warnings`, `link_problem`, `uri_scheme`.
- **Rule V7 Draft Lane (Opt-in)**: `draft_registry`, `draft_types`, `draft_entry`, `draft_suite_pin`, `citation_index`, `draft_lane_of`, `draft_warning`, `draft_support`, `load_draft`, `verify_draft_bytes`, `check_suite_pin`, `check_contract_pin`.
- **FHGM Model Checks (Draft Lane)**: `FhgmVerdict`, `check_fhgm_models`, `admits_extension_fields`, `fhgm_rule_coverage`, `fhgm_not_supported`, `MODELS_KEY`.
- **Bundle Audit**: `audit_bundled_schemas`.
- **Verification & Conformance**: `verify_file`, `VerifyResult`, `container_findings`, `header_type_of`, `checksum_line_findings`, `ALLOWED_TYPES`, `run_conformance`, `summarise`, `VectorOutcome`, `implemented_rules`, `runnable_formats`.

### 2.2 Docstring Requirements
- **Signatures**: Explicit type annotations for all arguments and return values.
- **Semantics**: Clear description of the operation, referencing relevant FAIR-bioHeaders rules (e.g., R3 for checksums).
- **Errors**: Documentation of thrown exceptions (e.g., `HeaderError`) and the conditions that trigger them.
- **Lifetimes**: Documentation of buffer ownership (e.g., where the package returns a copy vs a view) and the boundary between raw bytes and UTF-8 strings.

## 3. Support and Compatibility Matrix
The documentation will provide a structured matrix of supported environments.

| Dimension | Supported / Required | Notes |
| :--- | :--- | :--- |
| **Julia Version** | $\ge 1.12$ | Required for `SHA.SHA2_512_256_CTX` support. |
| **Operating Systems** | Linux, macOS, Windows | Validated via GitHub Actions. |
| **CPU Architectures** | x86_64, aarch64 | Standard targets. |
| **Core Version** | v0.6.0 | Based on bundled schemas in `schemas/current/`. |
| **ABI / Backend** | Pure Julia $\to$ C ABI 0.3 | Current: Pure Julia. Future: Rust via C ABI. |
| **Contracts** | FHR, FHP, FHGFF3 |- |

## 4. User Guides and Lifecycle
### 4.1 Guides
- **Installation**: Instructions for installation from GitHub and the process for General registry registration.
- **Quickstart**: "Hello World" examples for reading and verifying a header.
- **Technical Deep-Dive**: Details on the checksum implementation and the `CorvusJsonSchema` validation engine.
- **Troubleshooting**: A guide to common errors (e.g., "invalid checksum", "schema mismatch") and how to resolve them.

### 4.2 Maintenance and Versioning
- **Ownership**: Documentation is maintained by the `FAIR-bioHeaders-Tools-Julia` maintainers.
- **Versioning**: Documentation versions follow the package version. Major version bumps in the specification trigger a review of the documentation's a-priori assumptions.
- **Upgrade/Rollback**: Guidance on upgrading between versions and rolling back to a previous pinned commit if a regression is found.

## 5. Examples and Native Acceptance
### 5.1 Example Strategy
- **Doctests**: Executable examples within API docstrings.
- **Scenario Suite**: Scripts demonstrating valid, tampered, and unsupported input cases.
- **Fixtures**: All examples must use pinned, deterministic fixtures from the `FAIR-bioHeaders-Specification` repository (via the `references/` directory).

### 5.2 Native Acceptance Controls
Acceptance is based on native Julia execution of the installed package.
- **Fixture Provenance**: Every fixture used in tests/examples must be verified by SHA-256 against the specification's provenance records before use.
- **Test Accounting (Fail-Closed)**:
    - **Required Suites**: The test suite must process all 291 shared conformance vectors.
    - **Missing-Suite Guard**: Any missing or empty test suite for a required format (FHR, FHP, FHGFF3) triggers an immediate failure.
    - **Zero-Pass Guard**: A suite that reports 0 passed vectors is treated as a failure (unless the total count is 0 and documented).
- **Receipts**: Test outputs are compared against reference receipts to ensure result stability.
- **CI Integration**: Acceptance is verified through the `test/runtests.jl` suite in GitHub Actions.

## 6. General Registration Evidence
This plan prepares the evidence needed for the Julia General registry submission:
- [ ] 100% public API docstring coverage.
- [ ] Validated, executable examples for primary use cases.
- [ ] Documented installation and dependency requirements.
- [ ] Confirmed support for the Julia 1.12 floor.
- [ ] Maintenance ownership and versioning policy documented.
