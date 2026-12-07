---
name: review-julia
description: "Review Julia package behaviour, type stability, portability and applicable native bindings. Produce findings and native test evidence without modifying source."
---

# Review the Julia binding

Review the named source, exact diff or public API surface and produce a report. Read [Project.toml](../../../../Project.toml), [the current capability matrix](../../../../docs/CAPABILITY-MATRIX.md), and the relevant cases in [the Julia test suite](../../../../test/runtests.jl). Use the Julia floor in Project.toml, currently 1.12, and record the actual tested Julia version, platform and artifact. Keep source unchanged.

Use [the Julia review checklist](references/julia-review-checks.md) for public API behaviour, inference, portability and the native boundary where relevant. Review real call sites and distinguish direct observation from a plausible concern. Reuse shared conformance vectors as data and use the repository's Julia-native suite as the primary evidence. Reference-implementation differentials supplement it.

```sh
julia --startup-file=no --project=. -e 'using Pkg; Pkg.test()'
```

Use the receipt and commands in [the C ABI workflow](../../../../.github/workflows/cabi-probe.yml) only when the review includes the pinned ABI or installed Rust-backed path. Record unavailable platforms, skipped cases and fixture pins rather than assigning passes to them.

Produce a report with severity and file/line for each actionable defect, the public effect and a concrete verification case. Include the reviewed commit, executed checks and outstanding evidence. Give an explicit no-findings result for the exact reviewed scope when warranted. Write a report file only when requested.

## Attribution

Based on the workflow in [Luis Chanci and contributors](https://github.com/luischanci/claude-code-research-starter), identified in the [source snapshot](https://github.com/molikd/Auto-Empirical-Research-Skills/blob/13131594972d767e25a9d5bc716be76742206beb/skills/14-luischanci-claude-code-research-starter/dot-claude/skills/review-julia/SKILL.md) (SHA-256 `0ecb4f9d69d8c5a8dcdaecce40f01e4996ea642164946ec546d5ecea927b8cf5`). The original Julia review workflow and conventions informed these repository-specific instructions. See the [upstream README’s MIT licence statement](https://github.com/luischanci/claude-code-research-starter#license).
