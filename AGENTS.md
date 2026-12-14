# Repository Agent Guidelines

## Repository Explorer Protocol (Dual-Graph: CodeGraph + GitNexus)

When exploring, mapping, or auditing this repository (`VistaCore`, `VistaUpdater`, `VistaApp`, `VistaTests`), you MUST use the Dual-Graph MCP explorers (`codegraph` and `gitnexus`) before reading files directly. Blind recursive directory listings (`ls -R`, `find`) and broad global `grep` searches are prohibited unless both graph engines are unavailable or fail to index non-code/config literals.

### 1. Topology & Symbol Discovery (`codegraph`)

- **First check:** Read `PROJECT_MAP.md` (or the root architecture index such as `Package.swift`, if present) once to orient yourself.
- **1-shot exploration (Pre-Build / `/100x` Stages 1–4):** Call `codegraph_explore` (or `codegraph explore` / `codegraph context` CLI) to locate entry points, symbols, module boundaries, and literal code slices without loading full files into context.

### 2. Call-Graph, Context & Impact Analysis (`gitnexus`)

- **Verify index:** Run `gitnexus` (`list_repos`) to confirm the repository is indexed.
- **Trace flows & symbols:** Use `query` or `context` (and `cypher` for custom graph queries) to inspect callers, callees, and cross-file dependencies across `VistaCore`, `VistaUpdater`, and `VistaApp`.
- **Pre-edit / Post-edit blast radius (`/100x` Stages 5–6):**
  - Before modifying shared symbols or public contracts (`public` Swift APIs, SQLite schemas, CLI contracts), run `impact` to map downstream dependents.
  - After changes, run `detect_changes` (plus `check` / `api_impact` / `shape_check` as needed) against `main` to audit affected symbols and detect breaking changes.

### 3. Surgical File Reading & Reporting Rules

- **Bounded reads only:** Only call `read_file` on the exact `file:line` ranges surfaced by `codegraph` or `gitnexus`. Never read entire large files upfront.
- **Fallback rule:** Only fall back to targeted `rg`/`grep` when searching for non-AST assets (env keys, markdown text, YAML/JSON config values) not captured by the syntax graphs.
- **Output format:** Report findings strictly with verified `path:line` references, symbol names, and observed call paths.

---

### `/100x` Integration & Index Hygiene

1. **Stage 0 (Open):** `/100x` reads this `AGENTS.md` in step 4; enforce this Dual-Graph protocol throughout the run.
2. **Refresh indexes:** Run `codegraph sync` and `gitnexus analyze --index-only` after major edits or between `/100x` stages so `.codegraph/` and `.gitnexus/` stay current.
3. **Never overwrite `AGENTS.md`:** Always pass `--index-only` or `--skip-agents-md` to `gitnexus analyze`. Keep `.codegraph/` and `.gitnexus/` untracked (`.gitignore` / `.git/info/exclude`).

<!-- gitnexus:start -->
# GitNexus — Code Intelligence

This project is indexed by GitNexus as **vista** (2292 symbols, 5257 relationships, 93 execution flows).

> Index stale? Run `node .gitnexus/run.cjs analyze --index-only` from the project root — it auto-selects an available runner. No `.gitnexus/run.cjs` yet? Bootstrap with `npx`, `bunx`, or `pnpm dlx` — e.g. `bunx gitnexus@latest analyze` (npm 11 npx crash; #1939).

## Always Do

- **MUST run impact before editing.** Use `impact({target: "symbolName", direction: "upstream"})` or `node .gitnexus/run.cjs impact "symbolName" --direction upstream --repo .`; report callers, processes, and risk. Never substitute grep for graph analysis.
- **MUST analyze graph changes before committing.** Use `detect_changes({scope: "all"})` (MCP) or `node .gitnexus/run.cjs detect-changes --scope all --repo .` (CLI fallback). `partial: true` or `truncated: true` is not a clean check — a zero means unseen, not unaffected; re-run it. For regression review: `detect_changes({scope: "compare", base_ref: "main"})` or `node .gitnexus/run.cjs detect-changes --scope compare --base-ref "main" --repo .`.
- MUST warn on HIGH/CRITICAL `risk` pre-edit; never use `riskSharedAxes` to waive a HIGH/CRITICAL `risk` warning. Compare File/symbol: MCP File omits axes; Graph-RAG expands File.
- **MUST treat `risk: UNKNOWN` as unresolved, not as low.** An empty caller set is not evidence the symbol is unused — it can also mean the callers are not resolvable by the index (plain-object property access, dynamic dispatch, cross-language calls). `impact` pairs `UNKNOWN` with a `riskNote` saying so. Confirm with a text search before treating the symbol as safe to change or delete; do not proceed on the strength of a zero.
- **MUST use `query({search_query: "concept"})` for concepts/flows, `context({name: "symbolName"})` for a named symbol, or `impact` for blast radius, on read-only callers, dependencies, imports, or execution flow.** Graph first; text search only for empty/`UNKNOWN`/literals.
- For security review, `explain({target: "fileOrSymbol"})` lists taint findings (source→sink flows; needs `analyze --pdg`).

## Never Do

- NEVER edit a function, class, or method before MCP/CLI impact analysis.
- NEVER ignore HIGH or CRITICAL risk warnings from impact analysis, and never read `UNKNOWN` as an all-clear — it means the walk could not answer, which is the one verdict that requires confirming by other means.
- NEVER rename symbols with find-and-replace — use `rename` which understands the call graph.
- NEVER commit before MCP/CLI graph change analysis.

## Resources

| Resource | Use for |
| --- | --- |
| `gitnexus://repo/vista/context` | Codebase overview, check index freshness |
| `gitnexus://repo/vista/clusters` | All functional areas |
| `gitnexus://repo/vista/processes` | All execution flows |
| `gitnexus://repo/vista/process/{name}` | Step-by-step execution trace |

## CLI

| Task | Read this skill file |
| --- | --- |
| Understand architecture / "How does X work?" | `.claude/skills/gitnexus-exploring/SKILL.md` |
| Blast radius / "What breaks if I change X?" | `.claude/skills/gitnexus-impact-analysis/SKILL.md` |
| Trace bugs / "Why is X failing?" | `.claude/skills/gitnexus-debugging/SKILL.md` |
| Rename / extract / split / refactor | `.claude/skills/gitnexus-refactoring/SKILL.md` |
| Tools, resources, schema reference | `.claude/skills/gitnexus-guide/SKILL.md` |
| Index, status, clean, wiki CLI commands | `.claude/skills/gitnexus-cli/SKILL.md` |

<!-- gitnexus:end -->
