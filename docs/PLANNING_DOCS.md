# Julia Documentation Plan: FAIRBioHeaders.jl (Tools-Julia #22)

**Status:** planning artifact for [FAIR-bioHeaders/FAIR-bioHeaders-Tools-Julia#22](https://github.com/FAIR-bioHeaders/FAIR-bioHeaders-Tools-Julia/issues/22).
**Agent:** Veronica (Iceman Contributor Free, opencode-go) | **Family:** Iceman
**Date:** 2026-12-01 (completion pass; reconciles original 7 criteria and reopen audits #issuecomment-7322554147 / #issuecomment-7327686468)

This document is **planning only**. It does not implement bindings/JLLs, register packages, publish docs/tags/releases, or claim executed installed-package evidence. Proposed examples are PROPOSED and are not executed evidence. Current pure-Julia/pre-cutover behavior and future Rust-backed behavior are explicitly separated.

## Evidence / label legend

| Label | Meaning |
|---|---|
| **CURRENT (observed)** | Observed in current repository sources/CI/docs on the cited revision; not a future-support claim. |
| **PROPOSED** | Planned future documentation/test/example/packaging behavior; not executed. |
| **NOT_RUN** | Identified but not executed. Not a pass/fail. |
| **BLOCKED** | Cannot be completed until a named dependency/gate is satisfied. |

## 1. Current state, architecture transition, and sources (Criterion 1,3)

### 1.1 Current observed state

- Package: `FAIRBioHeaders` v0.1.0, UUID `f3408912-9baf-4073-ad3f-ef1cab950432`, license MPL-2.0 (`Project.toml`).
- Julia compat: `julia = "1.12"` (`Project.toml`); CI matrix runs Julia `1.12` and `1` on `ubuntu-latest` (`.github/workflows/ci.yml`).
- Current implementation: pure Julia package (no Rust binding in this repo). Dependencies: Base64, CodecZlib, CorvusJsonSchema 0.1, JSON 1, SHA 0.7/1, TranscodingStreams 0.11, Unicode 1 (`Project.toml`).
- Public exports (CURRENT, `src/FAIRBioHeaders.jl`): byte/header layer (`scan_lines`, `header_checksum`, `checksum_value`, `header_block`, `checksum_line`, `PREFIX`, `kind_of`, `scan_header`, `HeaderScan`, `stated_checksum`, `MAX_HEADER_BYTES`, `MAX_HEADER_LINES`); gzip/BGZF (`is_gzip`, `decompress_gzip`, `read_file_bytes`, `foreach_chunk`); metadata (`read_fhr_header`, `read_fhr_file`, `FHRHeader`, `metadata_of`, `HeaderError`, `portable_plain_tag`, `yaml11_tag`, `yaml12_tag`, `unescape_double`, `fold_lines`); contracts (`bundled_contracts`, `select_contract`, `parse_citation`, `validate_record`, `contract_validator`, `UnsupportedContract`, `supported`, `v6_warning`, `link_scheme_warnings`, `link_problem`, `uri_scheme`); draft lane (`draft_registry`, `draft_types`, `draft_entry`, `draft_suite_pin`, `citation_index`, `draft_lane_of`, `draft_warning`, `draft_support`, `load_draft`, `verify_draft_bytes`, `check_suite_pin`, `check_contract_pin`); FHGM draft model (`FhgmVerdict`, `check_fhgm_models`, `admits_extension_fields`, `fhgm_rule_coverage`, `fhgm_not_supported`, `MODELS_KEY`); bundle audit (`audit_bundled_schemas`); verification/conformance (`verify_file`, `VerifyResult`, `container_findings`, `header_type_of`, `checksum_line_findings`, `ALLOWED_TYPES`, `run_conformance`, `summarise`, `VectorOutcome`, `implemented_rules`, `runnable_formats`). **`select_records` is not an exported/current public function**; actual selector/metadata functions are `select_contract`, `parse_citation`, `supported`, and `metadata_of` as applicable.
- Existing docs/sources: `README.md`, `docs/CAPABILITY.md`, `docs/CONFORMANCE.md`, `docs/PLANNING_DOCS.md`, CI workflows under `.github/workflows/`.

### 1.2 Future Rust-backed transition (PROPOSED)

Post-cutover target: Julia becomes a thin wrapper over shared Rust core through C ABI/JLL artifacts; FH semantics (parsing, selection, validation, checksums) remain Rust-owned. Until cutover is complete and verified, current pure-Julia implementation is the pre-cutover baseline. Docs must not claim Rust-backed behavior as current.

### 1.3 Criterion 3 boundaries

| Area | Rule |
|---|---|
| FH semantics ownership | CURRENT: pure-Julia implementation in this repo. PROPOSED post-cutover: Rust-owned parsing/selection/validation/checksums; Julia wrapper does not reimplement semantics. |
| Support profiles / unsupported cases | Preserve historical/current support profiles and explicit unsupported/NOT_RUN cases. Do not lower runtime floor merely because one old digest dependency is removed. |
| Exact numbers / raw bytes / strings / lifetime | Docs must cover raw bytes vs decoded strings, exact numeric handling, buffer/handle lifetime, and GC/ownership boundaries at C ABI (post-cutover). |
| Public outcomes and exceptions | Document public result fields and return shapes, exceptions versus collected errors, warnings versus failures, and `not_checked` semantics. Preserve the distinction between declined validation (`validate=false`, which can leave `ok=true`) and an unsupported V4 citation (`ok=false`); describe the separate FHGM verdict. |
| Clean installation versus source development | Plan separate user installation and contributor `Pkg.develop` guides. Clean-installed examples must run outside the checkout in an isolated Julia environment through the installed package and, post-cutover, its actual binding/artifacts; source-development examples must be labeled separately. |
| Draft lane / model layers | FHT/FHGM draft-lane behavior remains opt-in and separately reported; no release-form claim. |

## 2. Documentation inventory, maintained source, regeneration, coverage (Criterion 1)

| Source | Type | Maintained by | Regeneration / check | Status |
|---|---|---|---|---|
| `src/*.jl` docstrings | API reference source | Code/doc maintainers | Julia docstring/Documenter checks when adopted; `Pkg.test`/doctests | CURRENT partial / PROPOSED full coverage |
| `README.md` | User entry | Maintainers | Manual review; link checks | CURRENT |
| `docs/CAPABILITY.md` | Capability evidence | Maintainers | Update only with measured evidence | CURRENT |
| `docs/CONFORMANCE.md` | Conformance documentation | Maintainers | Update with suite/provenance changes | CURRENT |
| `docs/PLANNING_DOCS.md` | #22 planning artifact | Maintainers / #22 assignees | Reviewed PR updates; criterion reconciliation | CURRENT |
| `docs/src/` / Documenter (if adopted) | Rendered docs site source | Maintainers | `Documenter.jl` build in CI; fail on broken links/doctests as configured | PROPOSED |
| `Project.toml` / CI workflows | Package/CI metadata | Maintainers | Reviewed PR; CI green | CURRENT |

### 2.1 Public API coverage controls

| Control | Requirement | Status |
|---|---|---|
| Export inventory | Every exported/public symbol in `src/FAIRBioHeaders.jl` is documented or explicitly marked internal/private (not exported). | PROPOSED; current export list must be inventoried against docstrings. |
| Nonexistent API guard | Do not document nonexistent public functions (e.g., `select_records` is not exported/current). Proposed APIs must be labeled PROPOSED and not described as existing. | REQUIRED (this plan correction) |
| Duplicate/missing alias/topic controls | Documenter/reference build fails on missing docs for exported names (when policy enabled) and on duplicate/conflicting anchors. | PROPOSED |
| Example coverage | Exported functions have doctest/example or justified exception; proposed examples labeled PROPOSED. | PROPOSED |

### 2.2 Corrected current public API inventory (CURRENT, from `src/FAIRBioHeaders.jl` exports)

| Group | Exported symbols (current) | Notes |
|---|---|---|
| Byte/header layer | `scan_lines`, `header_checksum`, `checksum_value`, `header_block`, `checksum_line`, `PREFIX`, `kind_of`, `scan_header`, `HeaderScan`, `stated_checksum`, `MAX_HEADER_BYTES`, `MAX_HEADER_LINES` |  |
| Gzip/BGZF | `is_gzip`, `decompress_gzip`, `read_file_bytes`, `foreach_chunk` | Rule R1 decompressed bytes. |
| Metadata/reading | `read_fhr_header`, `read_fhr_file`, `FHRHeader`, `metadata_of`, `HeaderError`, `portable_plain_tag`, `yaml11_tag`, `yaml12_tag`, `unescape_double`, `fold_lines` | **No `select_records` export exists.** |
| Contracts/selection | `bundled_contracts`, `select_contract`, `parse_citation`, `validate_record`, `contract_validator`, `UnsupportedContract`, `supported`, `v6_warning`, `link_scheme_warnings`, `link_problem`, `uri_scheme` | `select_contract` selects a contract; `parse_citation` parses citations and `supported` reports available versions. Any future `select_records`-like API must be labeled PROPOSED until implemented/exported. |
| Draft lane | `draft_registry`, `draft_types`, `draft_entry`, `draft_suite_pin`, `citation_index`, `draft_lane_of`, `draft_warning`, `draft_support`, `load_draft`, `verify_draft_bytes`, `check_suite_pin`, `check_contract_pin` | Opt-in only. |
| FHGM draft model | `FhgmVerdict`, `check_fhgm_models`, `admits_extension_fields`, `fhgm_rule_coverage`, `fhgm_not_supported`, `MODELS_KEY` | Draft lane/model checks, not header type. |
| Audit/verification/conformance | `audit_bundled_schemas`, `verify_file`, `VerifyResult`, `container_findings`, `header_type_of`, `checksum_line_findings`, `ALLOWED_TYPES`, `run_conformance`, `summarise`, `VectorOutcome`, `implemented_rules`, `runnable_formats` |  |

## 3. Current/proposed platform–core–ABI–contract matrix (Criterion 2)

Sources: `Project.toml`, `.github/workflows/ci.yml`, `src/FAIRBioHeaders.jl`, `docs/CAPABILITY.md`, `docs/CONFORMANCE.md`. No invented platform support.

| Dimension | CURRENT (observed) | PROPOSED / TARGET (not claimed supported) | Evidence required before claiming |
|---|---|---|---|
| Julia version | `Project.toml` compat `julia = "1.12"`; CI tests Julia `1.12` and `1` on ubuntu-latest. | Maintain 1.12 floor unless separately justified; expand matrix only with evidence. | CI receipts on declared Julia versions. |
| OS/CPU/arch | CI observed: `ubuntu-latest` (GitHub-hosted). `docs/CAPABILITY.md` also records a local macOS 14/arm64 study on Julia 1.13.2; this is a measured study, not a CI matrix or complete artifact-support claim. | macOS/Windows/arm64 only as proposed until executed CI/receipts exist. | CI matrix receipts naming OS/arch/Julia version. |
| Core implementation | Pure Julia (SHA stdlib, CodecZlib, CorvusJsonSchema, JSON/YAML reader as implemented). | Post-cutover: shared Rust core via C ABI/JLL; Rust owns FH semantics. | Cutover design, ABI tests, installed-package acceptance, CI. |
| ABI | No C ABI/JLL binding in current pre-cutover repo. | PROPOSED: C ABI contract + JLL artifact distribution; document load/ABI mismatch/fallback rules. | ABI spec, compatibility tests, artifact provenance. |
| Contracts/profiles | Bundled released contracts v0.6.0 (FHR/FHP/FHGFF3) per repo docs/CI; draft lane opt-in pinned bytes. | Additional contracts/profiles only when separately accepted and evidenced. | Contract provenance, conformance receipts, capability matrix update. |
| Draft lane | Opt-in V7 lane; draft vectors separate from shared 291; pin freshness advisory. | Keep opt-in; no release-form claim. | CI receipts and provenance checks. |

## 4. Julia-native acceptance, provenance, missing/zero/skipped guards (Criterion 5)

Primary acceptance is Julia-native through the actual installed package and real binding/artifacts. Foreign/Rust-only drivers cannot replace Julia acceptance. Cross-language differentials remain separately labeled supplemental evidence.

| Control | Fail-closed rule | Status |
|---|---|---|
| Required suite presence | Missing required suite (unit, doctest/doc build if required, conformance, draft-lane when required) is **FAIL**. | PROPOSED required |
| Zero executed cases | Any required suite reporting zero executed tests/assertions/vectors is **FAIL**. | PROPOSED required |
| Skipped required case/suite | Skipped required case/suite is **FAIL** unless explicitly optional by documented policy with rationale and maintainer-reviewed disposition; optional skips remain visible. | PROPOSED required |
| Count/provenance receipt | Receipts record package version/commit, Julia version, OS/arch, deps, commands, expected/observed counts, pass/fail/skip/NOT_RUN, fixture/provenance digests, and artifact identities. Julia-native guards reject missing required fields, expected/observed count mismatches, assertion counts below a declared floor, and failed or errored required assertions. Nonzero counts and a complete receipt alone are not sufficient. | PROPOSED required; CI receipt pattern exists in `ci.yml` for conformance assertions |
| Fixture provenance | Pinned fixture/vector provenance verified by digest before use; mismatch/missing is **FAIL**. | PROPOSED required / partially CURRENT in draft/conformance tooling |
| Installed-package acceptance | Primary acceptance runs against installed package/artifacts, not only source checkout. | PROPOSED required for release claims |

The shared conformance suite is the released v0.6.0 suite checked out by CI and
provided to the native runner through `FAIRBIOHEADERS_CONFORMANCE`; it is not the
declared-reference metadata or canonical-counterpart fixtures under `references/`.
Account for all 291 vectors by runner format: `fasta` (98), `gfa` (56),
`fhp-fasta` (36), `fhgff3` (38), `jsonld` (37), and `microdata` (26). The
supported profile expects 228 decided passes and zero failures across the four
sequence formats, plus 63 explicitly undecided JSON-LD/microdata vectors. Those
63 are reported as undecided, not passed or skipped; any missing format, count
mismatch, failure, or additional unexpected undecided/skipped case is **FAIL**.
The nonzero-suite guard applies to executed assertions and recorded vector
outcomes; it must not reject the explicitly undecided formats merely because
they have zero decided passes.

## 5. Troubleshooting, upgrade/rollback, and maintenance handoff (Criterion 6,7)

| Area | Planned documentation requirement | Status |
|---|---|---|
| Installation troubleshooting | Document Julia version floor, package instantiation, precompilation, CodecZlib/CorvusJsonSchema issues, conformance checkout/env vars, and post-cutover JLL/ABI load failures. | PROPOSED |
| Upgrade | Versioned compatibility notes for package, contracts, ABI/JLL, Julia floor; migration notes; re-run acceptance receipts. | PROPOSED |
| Rollback | Reinstall prior known-good version/artifact set; preserve receipts; verify compatibility; do not mix incompatible wrapper/JLL/core artifacts. | PROPOSED |
| Documentation maintenance owner | Repository maintainers own planning doc; package/doc maintainers own docstrings/Documenter/README after implementation. Named owner assignment recorded in release handoff; no owner consent invented here. | PROPOSED |
| Versioned documentation handoff | Candidate release includes doc build, doctest/example receipts, link checks, API coverage report, capability/support matrix update, and provenance. General registration (#23) requires this evidence; no registration/publication performed by #22. | PROPOSED |

## 6. Proposed examples (Criterion 4)

All PROPOSED, not executed. No fabricated checksums or implied scientific/deposit certification.

| ID | Case | Proposed installed API | Expected outcome | Status |
|---|---|---|---|---|
| J-EX-VALID | Valid read/verify/validate | `read_fhr_file`, `verify_file`, `validate_record`/`select_contract` as appropriate | Valid/expected pass | PROPOSED |
| J-EX-TAMPER | One-byte tamper | `verify_file` on mutated copy | Checksum/integrity failure; no pass | PROPOSED |
| J-EX-UNSUPPORTED | Recognized V4 citation naming an unavailable contract version | `select_contract`/validation path | `UnsupportedContract` from selection; unsupported finding from validation; `verify_file` reports `not_checked` with `ok=false`, without selecting another schema | PROPOSED |
| J-EX-V5 | Unrecognized citation, including an unadopted FHT release form | `select_contract`/validation path | V5 selects current FHR; subsequent validation uses that contract, without implying FHT support | PROPOSED |
| J-EX-ERROR | Structured error / bad input | Public API with malformed input | Structured error/exception; no crash | PROPOSED |
| J-EX-ABI | Artifact-loading failure and ABI mismatch (post-cutover) | Clean-installed package through the actual Julia binding | Explicit artifact-load/ABI errors; verify safe resource cleanup after both successful and failing calls | PROPOSED/BLOCKED on cutover |

## 7. Seven-criterion verification matrix

| #22 criterion | Plan coverage | Status |
|---|---|---|
| 1. Inventory public docstrings, README, capability/support tables and examples; define maintained Julia documentation source, reference coverage and rendering approach such as Documenter if adopted. | §1.1, §2, §2.1 | **Satisfied by plan** (actual export inventory; `select_records` removed/corrected; Documenter PROPOSED). |
| 2. Cover supported Julia/platform/core/ABI/contracts, clean installation versus source development, C ABI/JLL artifacts, public results/exceptions/warnings/not_checked semantics, raw bytes/strings, exact numbers and buffer/handle lifetime. | §1.3, §3, §5, §6 | **Satisfied by plan** (current/proposed matrix; no invented support). |
| 3. Explain that FH semantics remain Rust-owned; retain historical support profiles and unsupported cases and do not lower the runtime floor merely because one old digest dependency is removed. | §1.2, §1.3, §3 | **Satisfied by plan**. |
| 4. Plan examples through a clean installed package and actual binding, including valid/tampered/unsupported inputs, artifact/ABI failures, errors and safe resource cleanup; distinguish proposed documentation from tested examples. | §6, labels | **Satisfied by plan** (all PROPOSED). |
| 5. Use Julia-native doc/example/doctest and primary CI acceptance with installed artifacts, fixture/provenance and assertion/count/receipt/missing-test guards. Foreign/Rust-only drivers cannot replace Julia acceptance; cross-language differentials remain separately labelled supplemental evidence. | §4 | **Satisfied by plan** (explicit missing/zero/skipped fail-closed rules). |
| 6. Define link/docstring/reference correctness, user installation/troubleshooting/upgrade/rollback guidance, versioned documentation artifacts and a documentation maintenance owner. | §2.1, §5 | **Satisfied by plan**. |
| 7. Specify the docs evidence needed for the General registration plan without publishing docs, tags or a package in this planning run. | §5, §7, §8 boundary | **Satisfied by plan**. |

## 8. Boundaries / non-claims

- No bindings/JLL implementation, package registration, tag/release, or publication performed.
- No invented supported platform/owner consent/executed example.
- No runtime/CRAN/PyPI/CPAN/General publication action (General registration is separate #23).
