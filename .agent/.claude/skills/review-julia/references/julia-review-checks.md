# Julia review checklist

- Verify exported behaviour with supported values and typed refusal cases. Check empty and non-UTF-8 byte inputs, precision limits and compressed data only for the operations that claim support.
- Check inference and allocations on a representative call path. Use `@code_warntype` or `@inferred` selectively at relevant hot paths and treat a justified public union as part of its contract. Measure before reporting a regression in speed or memory.
- Check portable paths, platform predicates and the supported Julia floor in Project.toml. Distinguish source checkout and installed package evidence.
- For native calls, verify the pinned engine and ABI, library discovery, rooted inputs, matching ownership/deallocation and typed failures. Keep retained values readable after cleanup. Make explicit whether separate handles or a shared engine were exercised.
- Name the executed native tests and pinned vectors. Require per-case outcomes for any claimed fixture coverage and distinguish a missing or skipped suite from a pass.
