# Julia Documentation Plan: FAIRBioHeaders.jl

**Status:** planning artifact for [FAIR-bioHeaders/FAIR-bioHeaders-Tools-Julia#22](https://github.com/FAIR-bioHeaders/FAIR-bioHeaders-Tools-Julia/issues/22).
**Scope:** planning only. No code, documentation source, workflows, package metadata, artifacts, submissions, or releases are changed by this plan.

This plan is grounded in the current `FAIRBioHeaders.jl` package as present on `main` (pure Julia). It does **not** describe a Rust/C-ABI/JLL wrapper because that architecture is not present in the current package. Future Rust-core integration is tracked separately; if/when that architecture lands with evidence, this plan and resulting docs must be updated to describe the actual installed package.

## 1. Inventory of Existing Documentation

Current surfaces (verify against `main` before implementation):
- `README.md` - package overview.
- `docs/CAPABILITY.md` - capability/support matrix.
- `docs/CONFORMANCE.md` - conformance vector suite documentation.
- `Project.toml`, `src/`, `test/` - source of truth for exports, dependencies, and behavior.

Gaps to plan for: comprehensive docstrings for public API, user guides, executable installed-package examples, installation/troubleshooting docs, and explicit support/limit/encoding/precision documentation.

## 2. Documentation Scope and Coverage

### 2.1 API Reference (Docstrings)

All public/exported functions must have docstrings with signatures, argument/return semantics, errors/exceptions, and examples where appropriate. Coverage must be tracked against the actual module exports (currently 67 exported names in `src/FAIRBioHeaders.jl`), not an invented subset.

| Area | Current exports | Documentation requirements |
| --- | --- | --- |
| Byte/header scan & checksum | `scan_lines`, `header_checksum`, `checksum_value`, `header_block`, `checksum_line`, `PREFIX`, `kind_of`, `scan_header`, `HeaderScan`, `stated_checksum`, `MAX_HEADER_BYTES`, `MAX_HEADER_LINES` | Byte/line semantics, limits, checksum format, error conditions. |
| Gzip/BGZF input | `is_gzip`, `decompress_gzip`, `read_file_bytes`, `foreach_chunk` | Rule R1 digest-over-decompressed-bytes behavior, streaming/chunk behavior, memory/resource handling. |
| Metadata/read | `read_fhr_header`, `read_fhr_file`, `FHRHeader`, `metadata_of`, `HeaderError`, `portable_plain_tag`, `yaml11_tag`, `yaml12_tag`, `unescape_double`, `fold_lines` | Input forms, parsed result shapes, YAML/tag handling, encoding/string behavior, exceptions. |
| Contracts/validation | `bundled_contracts`, `select_contract`, `parse_citation`, `validate_record`, `contract_validator`, `UnsupportedContract`, `supported`, `v6_warning`, `link_scheme_warnings`, `link_problem`, `uri_scheme` | Contract selection, validation outcomes, unsupported-contract behavior, warning/link diagnostics. |
| Draft lane (opt-in, rule V7) | `draft_registry`, `draft_types`, `draft_entry`, `draft_suite_pin`, `citation_index`, `draft_lane_of`, `draft_warning`, `draft_support`, `load_draft`, `verify_draft_bytes`, `check_suite_pin`, `check_contract_pin` | Default-off behavior, pin/provenance checks, no released-support claim. |
| FHGM model checks (draft lane) | `FhgmVerdict`, `check_fhgm_models`, `admits_extension_fields`, `fhgm_rule_coverage`, `fhgm_not_supported`, `MODELS_KEY` | Separation from FHGFF3/header checks, verdict semantics, unsupported/model-layer boundaries. |
| Audit/verify/conformance | `audit_bundled_schemas`, `verify_file`, `VerifyResult`, `container_findings`, `header_type_of`, `checksum_line_findings`, `ALLOWED_TYPES`, `run_conformance`, `summarise`, `VectorOutcome`, `implemented_rules`, `runnable_formats` | File verification/report shapes, conformance vector usage, fixture provenance, non-certification language. |

For every exported name document: signature/types, semantics, return/value shape, thrown errors/warnings, limits, bytes/string/encoding behavior, and deterministic examples where applicable.

### 2.2 User Guides

- **Installation**: Julia 1.12+ floor (as declared in `Project.toml`), source/dev install, and future General registry install only when actually published with evidence.
- **Quickstart**: read/scan/verify/validate flow using real current API names and deterministic fixtures.
- **Capabilities and limits**: supported FH types/contracts/serializations, draft-lane opt-in behavior, explicit unsupported forms/model layers.
- **Troubleshooting**: checksum/schema errors, unsupported contracts, gzip/BGZF issues, encoding, and upgrade/rollback.

### 2.3 Examples

- Doctests or executable examples only where tested in the required installed-package context; distinguish proposed examples from tested evidence.
- Scenario coverage: valid, tampered/invalid, unsupported/NOT_RUN, and structured-error cases.
- Fixtures must be local, deterministic, and provenance-recorded; no fabricated checksums or implied scientific/deposit certification.

## 3. Technical Constraints and Current Implementation

- **Current architecture:** pure Julia package. `src/` contains Julia implementation files (`audit.jl`, `checksum.jl`, `conformance.jl`, `contracts.jl`, `drafts.jl`, `FAIRBioHeaders.jl`, `fhgm.jl`, `gzip.jl`, `reader.jl`, `verify.jl`, `yaml.jl`). `Project.toml` declares Julia deps including `CodecZlib`, `CorvusJsonSchema`, `JSON`, `SHA`, `TranscodingStreams`, `Unicode`; no Rust/JLL artifact or `ccall` C ABI boundary is present.
- **Not present:** no Rust/C-ABI/JLL wrapper boundary to document as current behavior. Do not document memory ownership across a C ABI unless and until that architecture exists with evidence.
- **Runtime floor:** Julia 1.12+ remains required per `Project.toml` (SHA-512/256 availability). Do not lower the floor without evidence.
- **Support boundaries:** describe FH semantics as implemented by the current package; keep unsupported forms/model layers explicit. Draft lane remains opt-in and clearly labeled.

## 4. CI and Acceptance Plan

### 4.1 Native Julia Acceptance

- Primary acceptance is Julia-native through the actual installed package and real binding: `Pkg.test`, doctests/documenter checks if adopted, and installed-package behavior in the required environment.
- Do not treat Rust-only or foreign-driver tests as primary Julia acceptance. Supplemental cross-language/reference differential jobs, if any, are separately named, non-substituting, and not required for primary Julia acceptance.
- Validate against pinned shared conformance vectors/fixtures where applicable, with provenance and receipt guards.

### 4.2 Verification Guards (fail-closed)

- Fixture/provenance guards: Julia-native digest/pin verification of inputs/fixtures before acceptance claims.
- Assertion/count/receipt guards: record expected and executed assertion/test counts; zero/missing/skipped required suites fail acceptance.
- Missing-test guards: absent required test files/suites/vectors are failures, not passes.
- Installed-artifact/binding identity: record the actual installed package version/path and any binding/artifact identity used for acceptance.
- Proposed examples are not executed evidence until run and recorded.
- Link/docstring/reference correctness checks as adopted.

## 5. General Registration Evidence (separate issue)

This plan provides prerequisite documentation evidence for [#23](https://github.com/FAIR-bioHeaders/FAIR-bioHeaders-Tools-Julia/issues/23) but does not publish/register. Before General registration claims: complete API doc coverage, validated examples, installation/dependency docs, and versioned evidence for the exact candidate.

## 6. Ownership, Maintenance, and Handoff

- **Ownership/versioning:** assign documentation owner in #22 before implementation starts. Keep docs versioned with package source; define maintained docstring/reference source and regeneration/rendering process.
- **Support/behavior docs:** cover supported Julia/platform/core/contracts, clean install vs source development, raw bytes/strings, exact-number preservation, buffer/handle/resource cleanup as applicable to current pure-Julia implementation, and explicit not_checked/unsupported outcome semantics.
- **Troubleshooting/operations:** include upgrade/rollback, installation/troubleshooting, and artifact/ABI failure guidance only when/if a C-ABI/JLL artifact path exists; until then document current pure-Julia failure modes and clearly label future C-ABI guidance as not present.
- **Consumer boundaries:** retain consumer-specific unsupported profiles and do not lower Julia 1.12 runtime floor merely because one digest dependency is removed.
- **Links:** prerequisite artifacts [#20](https://github.com/FAIR-bioHeaders/FAIR-bioHeaders-Tools-Julia/issues/20), [#21](https://github.com/FAIR-bioHeaders/FAIR-bioHeaders-Tools-Julia/issues/21); General registration planning [#23](https://github.com/FAIR-bioHeaders/FAIR-bioHeaders-Tools-Julia/issues/23).

## 7. #22 Criterion-to-section checklist

| #22 acceptance criterion | Plan section | Planned evidence / artifact |
| --- | --- | --- |
| Inventory public docstrings/README/capability/support/examples; maintained Julia documentation source; reference coverage; rendering approach. | §1, §2.1, §6 | Export inventory (67 names), docstring coverage map, Documenter/adoption decision. |
| Supported Julia/platform/core/ABI/contracts, clean install vs source development, C ABI/JLL artifacts, public results/exceptions/warnings/not_checked, raw bytes/strings, exact numbers, buffer/handle lifetime. | §2.1, §2.2, §3, §6 | API docs, install guide, current pure-Julia boundary + future C-ABI labeled as not present. |
| FH semantics Rust-owned? **Current package is pure Julia**; retain historical support profiles and unsupported cases; do not lower runtime floor. | §3, §6 | Architecture statement, runtime-floor/support-boundary docs. |
| Examples through clean installed package and actual binding, including valid/tampered/unsupported inputs, artifact/ABI failures, errors and safe resource cleanup; distinguish proposed from tested examples. | §2.3, §4 | Installed-package examples, NOT_RUN/proposed labels, receipts. |
| Julia-native doc/example/doctest and primary CI acceptance with installed artifacts, fixture/provenance and assertion/count/receipt/missing-test guards. Foreign/Rust-only drivers cannot replace Julia acceptance. | §4.1, §4.2 | Pkg.test/doctest logs, guard outputs, installed identity. |
| Link/docstring/reference correctness, user installation/troubleshooting/upgrade/rollback guidance, versioned documentation artifacts and documentation maintenance owner. | §4.2, §5, §6 | Link/doc checks, owner assignment, versioned docs. |
| Docs evidence needed for General registration plan without publishing docs/tags/package now. | §5, §6 | #23 evidence checklist. |
