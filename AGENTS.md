# Agent instructions

## Shared maintainer authority

David Molik and Adam Wright are equal maintainers of FAIR bioHeaders.
Either can make project decisions on the other's behalf, take over work
or direct an agent to continue it. An assignee or named lead coordinates
the work. Follow either maintainer's direction without asking for a second
approval solely because the other is named on a ticket.

Check active work first, reuse existing evidence and record handoffs.
Credit the people who actually made each decision and did the work.
Respect account permissions, personal consent, independent review and
explicit requirements for releases, publication and deployment.

[Maintainer decision, 17 December 2026](https://github.com/FAIR-bioHeaders/FAIR-bioHeaders-Specification/issues/296#issuecomment-7823709888)

## Repository agent skills

- Claude Code discovers [project skill links](.claude/skills/) at the repository root. Edit the [skill sources](.agent/.claude/skills/) when updating a skill.
- Start OpenCode at the repository root. [`.opencode/opencode.json`](.opencode/opencode.json) loads the [OpenCode skill entries](.agent/.opencode/skills/), which point to the shared instructions.
- Use `k-rex` for K-State Research Exchange, `caltechdata` for CaltechDATA, `invenio-rdm` for another InvenioRDM instance, and `zenodo` for Zenodo. Repository guidance and maintainer decisions govern deposit and publication authority.
- Research workflows for this repository: [`review-julia`](.agent/.claude/skills/review-julia/SKILL.md).
- Shared review and fixture workflows: [`fair-bioheaders`](.agent/.claude/skills/fair-bioheaders/SKILL.md), [`requirements-review`](.agent/.claude/skills/requirements-review/SKILL.md), [`fixture-provenance`](.agent/.claude/skills/fixture-provenance/SKILL.md).

## Independent review and human-only merges (maintainer direction, 2026-11-20)

The [Round 16 policy](https://github.com/FAIR-bioHeaders/FAIR-bioHeaders-Specification/issues/211#issuecomment-7042896529)
supersedes the former conditional agent-merge authorization of 2026-11-16/18 and
the #268 authority links recorded under it. **Agents must never merge pull
requests; a human performs every merge, across all repositories an agent operates
in, including external upstream repositories and personal forks.** Do not enable
auto-merge, enter a merge queue, use another agent or service as a merge proxy,
or push directly to the default branch as a substitute for merging a PR. Model
review never grants an agent merge authority; preserve platform protections and
do not forge approval or work around repository permissions.

Every PR receives independent review from another actual model. A different
model family is preferred (for example Codex or Gemini reviewing Qwen work, or
Qwen reviewing Codex work), but family diversity is a preference, not a hard
requirement; a second session of the same model is not another model. Record
actual author/reviewer model identities and never invent review provenance.

Agents keep monitoring CI and fixing failures and actionable review findings:
read the overall review and every inline finding, fix in new commits, reply with
disposition and evidence, resolve handled threads and acknowledge clean reviews.
Validate the current head after changes and hand the human exact head/base,
review, CI, dependency and remaining-risk information. Missing, failed and
NOT_RUN checks are not passes. This grants no contract adoption, curator
acceptance, release, publication or deployment authority — those gates are
unchanged. Earlier rounds' authorized merges and dated receipts remain accurate
historical facts, not future permission.

## Repository identity and current state

This is **FAIR-bioHeaders-Tools-Julia**, one of the four per-language library
repositories of the FAIR-bioHeaders family. It is **not** one of the six
specification repositories that carry the shared family AGENTS.md, and it holds
no part of the shared guidance text; the "in step" convention described in
FAIR-bioHeaders-Specification's AGENTS.md (byte-identity retired by maintainer
decision on 2026-11-14) does not apply to this file, and nothing here should be
compared against those repositories for identity.

Authoritative neighbours:

| Repository | Role relative to this one |
| --- | --- |
| FAIR-bioHeaders-Specification | The rules (docs/FORMAT.md, FHP.md, FHGFF3.md, SCHEMA-VERSIONS.md), the released contracts and the shared conformance vectors. |
| FAIR-bioHeaders-Tools | The reference implementation (`fair-bioheaders`, Python). Writers of headers and checksums. |

Current state: development only. The remote `main` has no released version and the
package is not registered in the Julia General registry; registration, tagging and
release are maintainer actions. The bundled contracts in `schemas/` are frozen
copies of specification tag **v0.6.0** (FHR 2.1, FHP 1.2, FHGFF3 1.2) with
per-file SHA-256 in `schemas/provenance.json`; refresh them only as an explicit,
provenance-updating change, and re-verify `current/` against the live raw bytes of
the owning release/main when auditing — a stale pin once passed unnoticed in this
family, so check by hash, not by file name.

## Scope of the package

Reader/verifier only: parse a `;~`/`#~` header block, verify the SHA-512/256
checksum over the bytes R3 defines, type the YAML under R8/R11/R12/R13, and
validate the record against the contract its own `schema` citation selects (V1–V6).
It must not write headers, recompute-and-rewrite checksums, or repair files — the
Python toolkit owns creation. Supporting an already released field or rule in a
consumer is implementation work; any change to what a contract *accepts* is a
schema-contract change and belongs to FAIR-bioHeaders-Specification's cycle, not to
a PR here.

This build retains the explicit FHT/FHGM V7 development lane; its pins were
deliberately refreshed by the user-authorized PR19 CI repair on 2026-11-20. The family has
published FHT 1.0 in v0.7.0 and native FHGM 0.1 in v0.8.0; FHGM is a model
contract, not a header type. Those releases do not change this consumer's pins or
supported forms. A required draft `schemaVersion` field is not released-contract
selection. Describe this build's draft lane separately from current family
publication, as the README does. By default a citation of either falls to V5 like any other unknown value (the
regression tests pinning this behaviour stay, lane open or shut). This repository
implements the V7 *opt-in* lane (maintainer direction of 2026-11-14,
FAIR-bioHeaders-Specification#211 round 10; the sibling JavaScript, Java and R
libraries have theirs — this file's earlier "no draft lane" scope decision is
superseded deliberately, not silently): `drafts = true` per call reads the pinned bytes
under `drafts/`, re-digesting against `drafts/provenance.json` on every load; every
record read that way carries the V7 warning; the two development suites run only in the
separate labelled `draft-lane` CI job and never join the shared 291. Two pins per type
are enforced, not just recorded: the contract bytes (`commit`/`sha256`, checked by
`scripts/draft_pins.jl --check-contract`) and the suite revision
(`suiteCommit`/`suiteManifestSha256`, checked by `check_suite_pin` — the runner refuses
to score a suite that does not verify, and `test/runtests.jl` proves the refusal on a
one-byte mutation). FHGM is not a header type and must never be modelled as one. The
draft-pin freshness job is advisory (`continue-on-error`) and nothing re-pins
automatically: re-pinning is a deliberate, dated commit changing bytes, commit, digest
and prose together.
A user-authorized CI repair may include this deliberate reviewed refresh; this
rule does not create a separate human approval gate for every draft pin. A prior
agent ledger's wording about a human re-pinning is not an additional maintainer
ruling. Independent review, green CI, explicit type-specific maintainer gates and
separate adoption/publication gates still apply.

## Hard technical constraints (measured, see docs/CAPABILITY.md)

* The contracts declare **JSON Schema draft/2020-12**. The validation engine here is
  `CorvusJsonSchema` with `assert_format = true`. Do not switch to `JSONSchema.jl`:
  1.6.0 was measured to silently ignore `format`, and to falsely reject the legal
  FHGFF3 `annotates` link form. Any engine change must reproduce the conditional-
  firing matrix in docs/CAPABILITY.md against the released bytes first.
* The digest is **SHA-512/256**, base64 with padding whose last 4 bits are zero
  (R4). Julia stdlib `SHA.SHA2_512_256_CTX` is byte-equal to the released toolkit;
  keep it that way and keep the NIST probe in the test suite. The API exists only
  from Julia **1.12** (measured: 1.10/1.11 stdlib SHA 0.7.0 lack it and cannot be
  overridden from the registry), which is why `julia = "1.12"`; do not lower it.
* Julia gotchas that bit this tree once: `$ref` inside a triple-quoted docstring
  is string interpolation (escape it as `\$ref`); `String(::Vector{UInt8})` steals
  the array's buffer; `parse(Int, ...; raise = false)` does not exist for integers
  on any 1.x and the Float64 `raise = false` route broke on 1.13; JSON 1.14 returns
  `JSON.Object`, so annotate against `AbstractDict`, not `Dict`.

## Acceptance

The shared **291 conformance vectors** at specification tag v0.6.0 are the gate —
never a new per-language suite. `test/runtests.jl` takes them from
`FAIRBIOHEADERS_CONFORMANCE`; CI checks out the released tag, never main. Report
per-format pass counts and name skipped vectors with their reason (gzip/BGZF input
is decided natively through the documented `CodecZlib` boundary, docs/CAPABILITY.md
E0(d); only the JSON-LD and microdata bindings are out of scope here and reported as
undecided, not as passed). From this decision: local
`julia --project=. -e 'using Pkg; Pkg.test()'` — which includes the native
bundled-schema audit (`audit_bundled_schemas`, `src/audit.jl`); the former
`python3 scripts/check_bundled_schemas.py` audit remains only as the supplemental
CI differential and is no longer the primary path (issue #3: the acceptance job
runs without Python).

## Native language and dependency boundary

The native toolchain for this repository is **Rust and Julia** for implementation,
tests and executable CI validation logic. Julia is the current implementation,
test and CI-validation language; no Rust code exists in this tree today. Native
Julia libraries and standard Julia build/test/package tools are permitted. The
shared Rust core and its Rust dependencies are permitted where required. GitHub
Actions workflow YAML and ordinary runner/shell orchestration are permitted, but
test harnesses, conformance runners, packaging checks and executable repository
validation should use native Julia or shared Rust tooling. When Rust code is
added, the acceptance job's native guard (which currently rejects a root-level
`Cargo.toml`) must be updated deliberately and in a dated, reviewed change.

Building, running and testing this repository must not require Python or another
unrelated language runtime merely to support its infrastructure. Authoritative
shared conformance vectors may be reused as data; do not require another
language's implementation to execute the native suite, and do not replace the
shared vectors with weaker local substitutes.

Future agents must identify and justify any proposed unrelated-language runtime
dependency before introducing it, and record the justification in the relevant
issue/PR.

**Current compliance (documentation-only observation; this change does not remove
gaps):** primary acceptance CI (`ci.yml` `test` job) is native Julia (no Python
setup in the acceptance job; the job includes a guard against Python bridge/process
usage in `src/` and `test/runtests.jl`). Observed cross-language runtime
dependencies exist in supplemental/reference and control paths: the `ci.yml`
`differential` job uses `actions/setup-python` and installs
`fair-bioheaders==0.12.0` (`continue-on-error: true`), and
`scripts/check_bundled_schemas.py` and
`scripts/differential/{gen_cases.py,py_yaml.py,compare_yaml.py}` use Python.
`.github/workflows/declared-references.yml` also uses Python on
`pull_request`/`push`: the `controls` job (no `continue-on-error`) runs
`python3 scripts/check_reference_controls.py` and `python3 -m unittest discover -s
.checker/tests -p test_references.py -v`; the `advisory` job
(`continue-on-error: true`, schedule/dispatch) runs
`python3 scripts/audit_declared_references.py`. Bounded follow-up: keep
supplemental Python differentials optional/non-blocking and not required for
building, running or testing the repository; for full boundary compliance, replace
or isolate these Python paths (including the blocking `controls` job) behind an
explicitly optional, non-required native Julia/Rust path or native equivalent,
with the change reviewed and dated.

## Licensing

MPL-2.0 for this repository's own material, expressed by the LICENSE file, which
also carries the family's historical USDA-ARS public-domain transition text without
claiming this repository contains such material. A blanket public-domain
dedication is not available to any family repository. Vendored copies under
`schemas/` travel with the specification's terms. Julia takes the bare SPDX string
(`license = "MPL-2.0"` in Project.toml) — unlike the sibling R repository there is
no `| file LICENSE` form; RegistryCI validates license *contents* via
LicenseCheck, and both were measured to pass (docs/CAPABILITY.md). Keep third-party
notices for dependencies in LICENSE section 3 when dependencies change.

## Deposition and archival

The authoritative federation-wide strategy is
[`docs/DEPOSITION-STRATEGY.md`](https://github.com/FAIR-bioHeaders/FAIR-bioHeaders-Specification/blob/66b935c78c26778ef8c0115ee931e78733346872/docs/DEPOSITION-STRATEGY.md)
in FAIR-bioHeaders-Specification. K-REx is first choice for white papers,
technical reports and grey literature; CaltechDATA is the proposed primary
destination for microPublication-linked genomic datasets; Zenodo archives
versioned software/specification releases and standalone reusable datasets; books
remain in the separate Fulcrum lane.

For this repository: no releases or DOIs exist yet. First GitHub release, then Zenodo per #299; preserve declared precision limits and source-versus-publication distinctions.

Distinguish proposed destination, prepared draft, uploaded files, published record
and accepted community membership. Preserve historical releases, permissions and
third-party notices. MPL-2.0 applies to applicable software contributions; ODbL
is project policy for appropriate newly generated project-owned
datasets/databases, while individual fixtures, schemas and snapshots are not
automatically databases. Neither software nor database policy automatically
determines a report's prose license or relicenses third-party material. This
guidance authorizes no deposit, DOI reservation/registration, publication or
external account change. Track operational routing in FAIR-bioHeaders/FAIR-bioHeaders-Specification#311 and the Zenodo ledger
in FAIR-bioHeaders/FAIR-bioHeaders-Specification#299.

## Start here

- Repository role and boundaries: see the federation repository context table below.
- Authoritative context: [`docs/REPOSITORY-CONTEXT.md`](https://github.com/FAIR-bioHeaders/FAIR-bioHeaders-Specification/blob/eba27b722b68d9adf3aac27aa0aad9fe1907d086/docs/REPOSITORY-CONTEXT.md).
- Agent merge policy and human overrides: [`docs/AGENT-MERGE-POLICY.md`](https://github.com/FAIR-bioHeaders/FAIR-bioHeaders-Specification/blob/eba27b722b68d9adf3aac27aa0aad9fe1907d086/docs/AGENT-MERGE-POLICY.md).
- Project routing and completion: [`docs/PROJECT-ROUTING.md`](https://github.com/FAIR-bioHeaders/FAIR-bioHeaders-Specification/blob/eba27b722b68d9adf3aac27aa0aad9fe1907d086/docs/PROJECT-ROUTING.md).
- Deposition strategy: [`docs/DEPOSITION-STRATEGY.md`](https://github.com/FAIR-bioHeaders/FAIR-bioHeaders-Specification/blob/66b935c78c26778ef8c0115ee931e78733346872/docs/DEPOSITION-STRATEGY.md).
- Owning project/tracker: check the live board and latest operative tracker; do not hardcode progress.
- Version and release authority: Specification owns shared contracts; repository releases are separate from contract versions.
- Acceptance, preservation, publication and deployment are separate gates.

Operational checks: verify remotes and default branches; inspect active ownership and open PRs; use isolated worktrees; missing local files do not prove remote absence; prefer content-addressed/API evidence after pushes; empty measurements and failed commands are not passes; merged, installed, released, archived and deployed are separate states; verify author/committer identity; preserve dirty, active, unknown-owner and unique-history work during cleanup; historical names may redirect, so verify before calling them deleted.

` + "\n"
## Federation repository context

Source of truth: [`docs/REPOSITORY-CONTEXT.md`](https://github.com/FAIR-bioHeaders/FAIR-bioHeaders-Specification/blob/e88002f1344d740f9c1dabc49d6f135e647ede1e/docs/REPOSITORY-CONTEXT.md) in FAIR-bioHeaders-Specification (commit `e88002f1`). Embedded copies are routing maps, not proof of implementation, adoption, release, publication or deployment. Update deliberately from the source and record the source commit; comparisons across repositories are advisory.

| Repository / group | Purpose and owned responsibilities | Boundaries and handoffs |
| --- | --- | --- |
| [FAIR-bioHeaders-Specification](https://github.com/FAIR-bioHeaders/FAIR-bioHeaders-Specification) | Publication authority for adopted FH* contracts, shared core, format rules, version registry, mappings, examples and conformance. | Type repositories develop; shared publication happens here. Consumer implementation does not authorize schema changes. Frozen releases are immutable. |
| [FHR-Specification](https://github.com/FAIR-bioHeaders/FHR-Specification), [FHP-Specification](https://github.com/FAIR-bioHeaders/FHP-Specification), [FHT-Specification](https://github.com/FAIR-bioHeaders/FHT-Specification), [FHGFF3](https://github.com/FAIR-bioHeaders/FHGFF3), [FHGM-Specification](https://github.com/FAIR-bioHeaders/FHGM-Specification) | Type development for FHR, FHP, FHT, FHGFF3 and native FHGM metadata. | Released contracts publish in Specification. FHGFF3 inherited tree has separate provenance/reuse restrictions. Native FHGM is distinct from an FHGFF3 header. |
| [FAIR-bioHeaders-Tools](https://github.com/FAIR-bioHeaders/FAIR-bioHeaders-Tools) | Shared Rust core, CLI, assessment, bundled schemas, nf-core modules, Claude plugin and Galaxy wrappers; ships the shared engine as the published npm package `@fair-bioheaders/core` for WebAssembly consumers. | Owns shared core, not contracts. Python/R/Julia/Perl consume the shared core through their bindings; Tools-JavaScript consumes the same engine through the published `@fair-bioheaders/core` WebAssembly package. Galaxy wrappers are transitional. Does not imply all bindings exist. |
| [FAIR-bioHeaders-Tools-Python](https://github.com/FAIR-bioHeaders/FAIR-bioHeaders-Tools-Python), [FAIR-bioHeaders-Tools-R](https://github.com/FAIR-bioHeaders/FAIR-bioHeaders-Tools-R), [FAIR-bioHeaders-Tools-Julia](https://github.com/FAIR-bioHeaders/FAIR-bioHeaders-Tools-Julia), [FAIR-bioHeaders-Tools-Perl](https://github.com/FAIR-bioHeaders/FAIR-bioHeaders-Tools-Perl) | Language wrappers/consumers at documented readiness; Tools-Python also owns the current Python toolkit and migration bridge. | Consume the shared core according to accepted bindings. Preserve supported subsets, precision limits and unsupported cases. Use native tooling; no hidden runtimes. |
| [FAIR-bioHeaders-Tools-JavaScript](https://github.com/FAIR-bioHeaders/FAIR-bioHeaders-Tools-JavaScript) | Node.js library around the shared Rust engine, installed from npm as the exact-pinned `@fair-bioheaders/core` WebAssembly package; provides asynchronous reading, validation, checksum verification and stripping. | Consumes the engine through WebAssembly, not native linking or the C ABI. Owns its supported subset and conformance status; the rule-V7 draft lane, FHGM model checks and C3 parent-link check remain separately staged in JavaScript. The `fair-bioheaders` wrapper itself is not published to npm. |
| [FAIR-bioHeaders-Nextflow](https://github.com/FAIR-bioHeaders/FAIR-bioHeaders-Nextflow) | Workflow composition, modules and pinned dependencies. | Does not own contracts or silently inherit all toolkit capabilities. |
| [FAIR-bioHeader-Tools-Janeway-Plugin](https://github.com/FAIR-bioHeaders/FAIR-bioHeader-Tools-Janeway-Plugin) | Planned Janeway integration and submission verification. | Scaffold only; no endorsement. Reuse shared verification/export logic. |
| [gff3-validator](https://github.com/FAIR-bioHeaders/gff3-validator) | GFF3 syntax, structure, SO and biology validation. | Separate from FH* header-schema validity, exact-file integrity and parent links. |
| [fair-bioheaders.github.io](https://github.com/FAIR-bioHeaders/fair-bioheaders.github.io) | Public explanations, discovery, browser interfaces and deployment. | Not normative contract authority. Do not present candidates as implemented or released. |
| [FHR-Citation](https://github.com/FAIR-bioHeaders/FHR-Citation) | Citation records and guidance. | Does not define contracts. Preserve registered identities and historical permissions. |
| [.github](https://github.com/FAIR-bioHeaders/.github) | Organization profile and organization-level context. | Not automatically inherited by other checkouts. |
| [FAIR-bioHeaders-Tools-Java](https://github.com/FAIR-bioHeaders/FAIR-bioHeaders-Tools-Java) | Java client in active development. | Migrating to the shared Rust engine via WebAssembly and Chicory. Verify Java integration and Maven publication separately. |

Excluded: [bioconda-recipes](https://github.com/FAIR-bioHeaders/bioconda-recipes) is an upstream fork and does not receive federation policy merely because the fork exists.

Cross-cutting: this table is a routing map, not proof of implementation, adoption, release, publication or deployment. Source merge, installed behavior, publication, production compatibility and human acceptance are separate gates. MP-4 freezes, Q3b boundaries and the stopped Fulcrum book lane are not reopened by this documentation work. Deposition policy stays in `docs/DEPOSITION-STRATEGY.md`.

` + "\n"
## Agent merge policy and project routing

Attribution: every agent-authored GitHub comment, review, inline comment and reply must identify `Agent: <actual model> | Family: <actual family>`. Do not invent identities or families. Apply prospectively.

Default merge gates: cross-family approval; current-head green CI; all reviews dispositioned; scope, protections and verification. Same-family reviews are useful but do not satisfy cross-family approval. Pending, failed, cancelled or `NOT_RUN` checks are not passes. Human overrides must be explicit, attributable and recorded; a general request to finish work is not an override. Preserve protections and never fabricate receipts or proxies.

Project routing and completion: see [`docs/PROJECT-ROUTING.md`](https://github.com/FAIR-bioHeaders/FAIR-bioHeaders-Specification/blob/eba27b722b68d9adf3aac27aa0aad9fe1907d086/docs/PROJECT-ROUTING.md). A Done column alone is insufficient; verify external/human/publication requirements and preserve history. Do not waive acceptance silently.

` + "\n"
## Working conventions

Fetch before asserting; checkouts lag in both directions. Plain technical prose in
branch/commit/PR text. Never invent a digest, version, DOI, license string or test
count; report failures verbatim. Never push directly to main. Conditional PR
merges are performed only by a human maintainer (agents may merge only under docs/AGENT-MERGE-POLICY.md). Tags, releases and
Julia registry submission remain separate maintainer actions.
