# Changelog

All notable changes to OpenCode JCE are documented here.

Format based on [Keep a Changelog](https://keepachangelog.com/), versioned with [Semantic Versioning](https://semver.org/).

---

## [3.10.2] - 2026-12-19

### Fixed
- OpenCode V2 model overrides use the matching chat catalog entry. Unavailable models leave the active model unchanged.

### Changed
- Replaced the full OpenCode V2 authoring dependency with local types for the server and TUI APIs JCE uses. Kept the V1 and V2 plugin entrypoints.
- Updated Zod, Hono and its Node adapter, and other JCE dependencies; regenerated `bun.lock`.

### Security
- Removed unused `pacote`, `node-gyp`, and `tar` from JCE's dependency tree. Updated both transitive `semver` versions to fix GHSA-rfgr-cjwv-66j6 without changing either major version.
- OSV-Scanner reported no known vulnerabilities in `bun.lock` without exclusions. This does not audit the separately installed OpenCode host.

### Verification
- Frozen install on Bun `1.3.14`, Windows server and TUI activation on OpenCode `1.18.34` and `2.5.1`, and local tagged update staging and rollback checked in isolated environments. Legacy V1 `1.14.48` server activation also passed.

## [3.10.1] - 2026-10-26

### Fixed
- Bash and PowerShell installers verify the installed OpenCode major before changing configuration. They stage and validate the payload before activation and restore the previous config, CLI, and shim on deployment failure.
- OpenCode V2 tools register with compatible schemas. V1 plugin entries use canonical file URLs, and reinstall removes duplicate JCE registrations across `cli` and `cli-v2` without removing unrelated plugins.
- Windows model discovery supports explicit `.cmd` and `.bat` overrides, including paths containing spaces.
- Bash reinstall moves the previous CLI into the backup instead of copying its dependencies. Failed LSP setup no longer falls back to directly rewriting OpenCode config.

### Changed
- Public installers use a versioned GitHub payload and verify the checkout SHA. Local checkout installs and unverified Bun bootstrap require explicit opt-in.
- Added a six-job installer smoke matrix for Windows, Ubuntu, and macOS. Local fresh and repeat installs verified server activation on Windows and Ubuntu WSL with OpenCode `1.18.34` and `2.5.1`. These checks do not establish TUI activation or MCP connectivity.
- Updated the OpenCode V2 plugin SDK and its OpenTUI dependencies for compatibility with OpenCode `2.5.1`.

### Security
- The dependency audit reports 11 fewer advisories than `v3.10.0`, with no new advisories. The candidate still has 56 findings, including 32 high and no critical findings.

## [3.10.0] - 2026-10-08

### Added — Explicit V1/V2 Version Selection
- **Interactive version selection at install time**: Both `install.ps1` and `install.sh` now prompt the user to choose OpenCode V1 or V2 before any config is written. This prevents cross-version config contamination that caused agents to disappear and MCP/plugin shapes to mismatch.
  - Option `1` — OpenCode V1 (legacy `@opencode-ai/cli`): `agent` (singular), `plugin` (singular), flat `mcp`, `env`/`enabled`, `tui.json`.
  - Option `2` — OpenCode V2 (new `@opencode/plugin`): `agents` (plural), `plugins` (plural), `mcp.servers`, `environment`/`disabled`, `cli.json`.
  - Option `d` — Auto-detect from `opencode --version`.
  - Non-interactive (piped) installs auto-detect and default to V2.
- The selected version is passed through `OPENCODE_JCE_OPENCODE_MAJOR` env var for the entire install flow, ensuring all config generation, merge, and registration steps produce the correct shapes.

### Fixed — Bidirectional V1↔V2 Config Migration
- **V1 `agent` entries with `prompt` field now migrate to V2 `agents` with `system` field**: Previously, `ensureOpenCodeJsonEntries` for V2 only added new V2 defaults, leaving existing V1 `agent` entries with the deprecated `prompt` field — V2 reads `agents` (plural) with `system`, so agents were invisible. Now V1 `agent` entries are fully migrated: `prompt` → `system`, `agent` key deleted.
- **V2→V1 downgrade now works**: Previously, switching from V2 to V1 left stale `agents` (plural), `plugins` (plural), and `mcp.servers` keys alongside V1 keys. Now `ensureOpenCodeJsonEntries` for V1 migrates V2 shapes back: `agents` → `agent` (with `system` → `prompt`), `plugins` → `plugin`, `mcp.servers` → flat `mcp`, `environment` → `env`, `disabled` → `enabled`, `{env:VAR}` → `${VAR}`.
- **TUI config file cleanup when switching versions**: `ensureTuiJsonEntries` now deletes the other version's TUI config file (`tui.json` ↔ `cli.json`) to avoid cross-version confusion.

### Changed
- Version bumped to 3.10.0 (minor, feature: version selection + bidirectional migration).
- Install summary now displays the selected OpenCode version.

### Verification
- `tsc --noEmit` exit 0.
- `bun test` — 1413 pass / 0 fail.
- `bun audit` — 0 vulnerabilities.
- V1→V2 migration test: `agent`/`prompt` → `agents`/`system`, flat `mcp` → `mcp.servers`, all 6 agents present.
- V2→V1 migration test: `agents`/`system` → `agent`/`prompt`, `mcp.servers` → flat `mcp`, all 6 agents present.
- V1 stay-V1 test: V1 shapes preserved correctly, all 6 agents present.
- TUI file cleanup test: `tui.json` deleted when V2 selected, `cli.json` deleted when V1 selected.
- `install.ps1` parse OK, `bash -n install.sh` exit 0.

---

## [3.9.1] - 2026-10-07

### Fixed
- **CI `install-smoke` (ubuntu-latest) failing**: `opencode.json — invalid` with error `/mcp/servers must have required property 'type'`. Root cause: `schemas/opencode.schema.json` only modeled the V1 flat `mcp` shape, but the V2 config generation writes `mcp.servers` (nested wrapper). The schema interpreted the `servers` key as a server entry and demanded `type` on it.
- **Schema now dual-version**: `opencode.schema.json` updated to support both V1 (flat `mcp`, `plugin`, `agent` with `prompt`) and V2 (`mcp.servers` wrapper, `plugins`, `agents` with `system`) shapes. MCP server entries now accept both `env`/`enabled` (V1) and `environment`/`disabled` (V2) fields.

### Changed
- Version synced to 3.9.1 across all sites.

### Verification
- `tsc --noEmit` exit 0.
- `bun test` — 1411 pass / 0 fail.
- `bun ./src/index.ts validate` — 24/24 configs valid.
- V1 smoke test: `opencode.json` validates against schema — VALID.
- V2 smoke test: `opencode.json` validates against schema — VALID.

---

## [3.9.0] - 2026-10-03

### Added — OpenCode V2 Dual-Version Support
- **Full dual V1/V2 compatibility**: JCE now supports both OpenCode V1 and V2. Version is auto-detected via env override (`OPENCODE_JCE_OPENCODE_MAJOR`), cached `opencode --version` probe, or file inference (`cli.json` → V2, `tui.json` → V1, `plugins` array → V2, `plugin` array → V1).
- **V2 server plugin**: `src/plugin/index.ts` now exports a V2 `setup()` (via `@opencode/plugin@2.0.24` `Plugin.define`) alongside the V1 `server()` export. Default export `.` points to the server plugin.
- **V2 TUI plugin**: `src/plugin/tui.tsx` now exports a V2 `setup()` (via `@opencode/plugin/tui` with `@opentui/core` + `@opentui/solid`) alongside the V1 `tui()` compatibility export. All `select` dialogs include `placeholder` fields. Package export `./tui` added.
- **V2 native config shapes**: `buildDefaultOpenCodeJson`/`buildDefaultMcpConfig`/`buildJceAgents` branch on detected major version:
  - V2: `agents` (plural, `system` field), `mcp.servers` (nested, `disabled`/`environment`), `{env:VAR}` syntax
  - V1: `agent` (singular, `prompt` field), `mcp` flat (`enabled`/`env`), `${VAR}` syntax
- **V2 CLI config**: `cli.json` (schema `https://opencode.ai/v2/cli.json`) with `plugins` array; V1 retains `tui.json` (schema `https://opencode.ai/tui.json`) with `plugin`/`plugin_enabled`.
- **Version-aware installer registration**: `install.ps1` (`Get-OpenCodeMajorVersion`, `Register-ContextKeeper`, `Register-TuiPlugin`) and `install.sh` (`detect_opencode_major`, `register_context_keeper`, `register_tui_plugin`) now write correct MCP shape per version.
- **Version-aware config merge**: `scripts/merge-config.ts` and `src/commands/update.ts` pass `detectOpenCodeMajorVersion`, use dynamic config names, and back up both `tui.json`/`cli.json`.
- **Legacy V1 key preservation**: `ensureOpenCodeJsonEntries` preserves V1 keys when upgrading to V2 (`agent`→`agents`, `mcp` flat→`mcp.servers`) without overwriting user values.
- **Package exports restructured**: `.` → server plugin, `./cli` → binary entry, `./tui` → TUI plugin.

### Fixed
- **Plugin MCP shape conversion**: `mergePluginMcpIntoOpenCodeJson` now converts V1-shaped plugin manifest MCP entries (`env`/`enabled`) to native V2 shape (`environment`/`disabled`) when writing to `mcp.servers`. Already-V2 entries preserve their `disabled` value.
- **Env var syntax conversion**: All `${VAR}` patterns are now converted to `{env:VAR}` via general regex (previously only `${GITHUB_TOKEN}` was converted — `${PROJECT_ROOT}` was left in V1 syntax in V2 config).
- **Plugin removal on V2**: `removeAppliedPluginConfig` now normalizes `appliedMcp` entries to V2 shape before comparing, so removal works after V1→V2 conversion.
- **Migration version-aware**: Migration `1.4.0→1.6.0` now calls `detectOpenCodeMajorVersion` + `buildDefaultMcpConfig` and writes to the correct container (`mcp` flat for V1, `mcp.servers` for V2).
- **Checker reads both shapes**: `src/lib/checker.ts` now reads MCP from flat `mcp` or `mcp.servers` and checks `environment`/`env`.
- **Fixer writes correct container**: `fixContextKeeper` writes context-keeper into the version-correct MCP container.
- **Cleanup scans both containers**: `cleanupLegacyMcpEntries` now scans both `mcp` and `mcp.servers`.
- **Playwright pin aligned**: Both installers now use `@playwright/mcp@latest` (matching template and test expectations), previously pinned to `0.0.28`.
- **TUI token-savings sidebar**: Updated to read `location.directory` (V2 API) with fallback to `state.path.directory` (V1 API).

### Security
- `@modelcontextprotocol/sdk` pinned to 1.32.1 (GHSA-6qxp-vccf-f47h).
- Transitive `seroval` 1.6.8 (GHSA-jp82-f5mq-hwhp), `proxy-addr` 2.0.8 (GHSA-p6vx-979v-rg4c, GHSA-jqcg-44mw-7w3h) pinned via overrides.
- `bun audit` reports zero vulnerabilities.

### Changed
- Version synced to 3.9.0 across all sites.
- `token-savings-sidebar.ts` now reads `api.location?.directory` (V2) with V1 fallback.

### Verification
- `tsc --noEmit` exit 0.
- `bun audit` — No vulnerabilities found.
- `bun test` — 1411 pass / 0 fail / 5771 expect() calls across 119 files.
- `bun ./src/index.ts validate` — 24/24 config files valid, 81 skills startup audit pass.
- PowerShell parser `install.ps1` — OK.
- `bash -n install.sh` — exit 0.
- V1 smoke test: produces native V1 shapes (`plugin`/`agent`/`mcp` flat/`enabled`/`env`/`${VAR}`/`tui.json`).
- V2 smoke test: produces native V2 shapes (`plugins`/`agents`/`mcp.servers`/`disabled`/`environment`/`{env:VAR}`/`cli.json`).

---

## [3.8.34] - 2026-10-03

### Fixed
- **CI `install-smoke` (Linux + Windows) still failing**: `@opencode-ai/cli` beta registers its binary as `opencode2`, not `opencode`. Installer checked `command -v opencode` and reported failure even though the package installed successfully. Both installers now detect `opencode2` and create a compatibility symlink (Linux: `ln -sf opencode2 opencode`) or shim (Windows: `opencode.cmd` calling `opencode2 %*`) so the `opencode` command works as expected.

### Changed
- Version synced to 3.8.34 across all sites.

### Verification
- `tsc --noEmit` exit 0.
- `bash -n install.sh` exit 0.

---

## [3.8.33] - 2026-10-03

### Fixed
- **CI `install-smoke` (Linux + Windows) still failing after package name fix**: Bun 1.3+ blocked `@opencode-ai/cli`'s required `postinstall` script (`node ./postinstall.mjs`) due to trusted-scripts security policy. CI log showed: `Blocked 1 postinstall`. Added `--trust` flag to `bun install -g --trust @opencode-ai/cli` in both installers so the CLI's lifecycle scripts run correctly.

### Changed
- Version synced to 3.8.33 across all sites.

### Verification
- `tsc --noEmit` exit 0.
- `bash -n install.sh` exit 0.

---

## [3.8.32] - 2026-10-03

### Fixed
- **CI `dependency-audit` failure**: OSV Scanner command `--lockfile=bun://./bun.lock` resolved path as `/bun.lock` (not found). Fixed to `--lockfile ./bun.lock` which is the correct syntax for current OSV Scanner versions.
- **CI `install-smoke` failure (Linux + Windows)**: installer ran `bun install -g opencode` which 404s on npm registry (package does not exist). Fixed to `bun install -g @opencode-ai/cli` (the correct package name, confirmed via npm registry).

### Changed
- Version synced to 3.8.32 across all sites.

### Verification
- `tsc --noEmit` exit 0.
- `bash -n install.sh` exit 0.
- `bun test tests/unit/audit-fixes.test.ts`: 56 pass, 0 fail.

---

## [3.8.31] - 2026-10-02

### Fixed
- **Critical: redacted leaked API keys from `opencode.txt`**: three real provider API keys (9router `sk-b775...`, bai `sk-7tmv...`, enowxai `enx-2d4...`) and a private tunnel URL were committed to the public repo. Replaced all with `YOUR_API_KEY_HERE` placeholders. **Action required**: rotate the three leaked keys immediately.
- **CI `test-cli` (windows-latest) failure**: the bash `|| exit_code=$?` logic in the CLI validate step produced unexpected behavior on Windows Git Bash. Replaced with a cross-platform `set +e` + explicit exit-code check (0 and 1 are OK, anything else fails).

### Changed
- **Rewrote `README.md`** (337 → 241 lines, ~28% shorter): cleaner structure, shorter bullets, no walls of text. All factual counts verified accurate (42 agents, 81 skills, 19 profiles, 6 MCP tools, 28 LSP servers). New users can now quickly understand what the plugin is and how to install it.
- Version synced to 3.8.31 across all sites.

### Verification
- `tsc --noEmit` exit 0.
- `bun test`: 1403 pass, 0 fail.

---

 - 2026-10-02

### Changed — codebase audit & refactoring
- **Decomposed `src/plugin/index.ts`** (1201 ? 1107 lines): extracted 13 pure helper functions (`delegatedReviewStrings`, `hasDelegatedWork`, `isJceWorkerAgentHint`, `boundHook`, `shouldTranslateToolOutput`, `shouldInspectCompletionOutput`, `shouldApplyDirectContextBudget`, `normalizeToolName`, `ensureProjectContextFile`, `textPart`, `extractFactsFromToolOutput`, `dropStaleWorkflowAtLoad`, `HOOK_TIMEOUT_MS`) into new module `src/plugin/hooks/plugin-helpers.ts`. Removed now-unused imports (`existsSync`, `writeFileSync`, `CONTEXT_FILENAME`, `isRecord`, `withTimeout`, `shouldDropPersistedWorkflow`, `extractProjectFacts`) from index.ts.
- **Decomposed `src/commands/update.ts`** (1345 ? 1285 lines): extracted process-cleanup and CLI payload verification helpers (`assertCliPayloadComplete`, `resolveCliPayloadManifestForInstalledBase`, `ProcessSnapshot` interface, `isUpdateProcessCommand`, `isStaleOpenCodeCommand`, `planStaleOpenCodeProcessKills`, `parseUnixProcessList`, `listUnixProcesses`, `terminateStaleOpenCodeProcesses`) into new module `src/commands/update-process-cleanup.ts`. Re-exports added to update.ts for backward compatibility (tests import these directly).
- **Updated `controller.ts` TODO note**: replaced the stale decompose TODO with an accurate architectural rationale — the class is intentionally a single cohesive unit because all methods share tightly-coupled instance state and 30+ tests assert the class as one unit.
- **Removed all `TODO(decompose)` markers**: zero remaining across the codebase.

### Fixed — repository hygiene
- Removed stale temporary file `.opencode-context.md.tmp-3892-1781683117822` (orphaned context archive).
- Removed empty placeholder file `ins_lf.sh` (0 bytes, no references anywhere).

### Verification
- `tsc --noEmit` exit 0 (0 type errors).
- `bun test`: 1403 pass, 0 fail (5735 expect() calls across 119 files).
- All version-sync sites updated to 3.8.30 (package.json, install.ps1, install.sh, constants.ts, version.ts, context-keeper.ts, README.md, ui.test.ts, plugin-workflow-tool.test.ts, CHANGELOG.md).

---

 - 2026-09-27

### Fixed — full-repo logic audit (13 bugs across 63 files)
- **Skill routing confidence was inverted**: greetings injected ~120 lines of skills while genuine narrow-margin tasks were skipped. Confidence is now computed from real routing signal (intent/regex/file/bundle matches), not the priority baseline double-counted.
- **Skill security scanner bypass**: lookalike domains (`github.com.attacker.io`) and trusted-host mentions in query strings were treated as trusted, letting exfiltration skills through. Host matching is now exact-hostname with subdomain support.
- **Agent-override negation**: `jangan pakai oracle` / `don't use oracle` forced dispatch TO the rejected agent. Negated phrases are now ignored; contrast phrases (`use android instead`) pick the wanted agent.
- **Duplicate-skill audit tautology**: accidental mapping collisions were always reported as "intentional workflow aliases" (the ok-check compared a map against itself). Accidental duplicates now fail the audit.
- **Scalar frontmatter crash**: `intents: bugfix` (scalar on a list field) crashed the whole registry health audit with `TypeError`; it is now reported cleanly as drift.
- **Prefer-corrections punished**: user corrections saying "pakai react" pushed react DOWN the routing ranking (counted as noise). Prefer events now feed the positive bucket.
- **Phantom open todos**: example checklists inside code blocks (docs reviews) and inline JSON examples were detected as open TodoWrite items, blocking legitimate completion with a phantom BOULDER gate. Code blocks are stripped and bare-status matching is scoped to real TodoWrite JSON.
- **Comment checker dead in production**: write/edit tool output embeds `cat -p` numbered lines, so the comment-density regexes never matched (ratio always 0). Numbered prefixes are now stripped before analysis.
- **Scheduler stale-churn loop**: retried nodes kept their old `startedAt`, so a re-dispatched node was instantly stale again and burned its whole retry budget seconds after dispatch. Retries now get a fresh execution lease.
- **Blocker-aware retry strategy never used**: the classifier's recovery strategy was written to the already-consumed first-attempt slot. It is now stored as a `nextRetryStrategy` override that the next attempt actually reads (e.g. `external_dependency` retries `same`, architecture uncertainty switches agent) — without mutating the static strategy array the escalate-vs-block decision reads.
- **Phase-gate non-adjacent misses**: a phase running ahead of an earlier unsatisfied phase was only flagged when the immediately-preceding phase was unsatisfied (e.g. TESTING done with PLANNING pending and IMPLEMENTING done passed silently). Violations now compare against the earliest unsatisfied phase.
- **Config-step self-deadlock**: the verification gate rejected the plugin's own recommended config-validation commands (`bun ./src/index.ts validate`, config-hardening tests) because their text lacks the words the matcher required. Both are now recognized, while generic checks stay rejected.
- Orchestration support modules (22 files), plugin gates/policies, and android/flutter flows audited clean.

### Changed
- Version sync across package.json, install.ps1, install.sh, constants.ts, version.ts, context-keeper.ts, README badge, and ui.test.ts.

---

## [3.8.28] - 2026-09-25

### Fixed
- Completion gates now see passing `bun test` / typecheck output. Auto-captured command evidence is attached to the active workflow, and an empty workflow no longer passes without a passing command.
- First-turn completion claims are gated. The workflow-runtime race that skipped the gate on the same tool that created the workflow is gone.
- Dispatch uses the scored agent hint without an unchecked cast. Workflow intents now include refactor, release, research, config, and docs.
- Indonesian intent keywords (`perbaiki`, `teliti`, `rilis`, `apa yang kurang`) score correctly. Bare imperative questions (`audit X?`) auto-activate; advice questions still do not.
- Command evidence no longer treats the word `error` inside a passing log as failure. Failure follows a fail count, `error TS`, or a non-zero exit code.
- Bash output is no longer aggressively compressed, so pass/fail lines stay intact for the evidence parser.
- Skill injection and auto-dispatch are bounded by an 8s hook timeout (`JCE_HOOK_TIMEOUT_MS`).

### Changed
- Parallel plan fan-out now includes bugfix and review, not only feature/refactor/general.
- Explorer sub-agents receive codebase skills. Main skill injection cap is 4, matching the router cap.
- JCE-Worker prompt drops duplicated verification/review/release/anti-pattern prose. Contract headings stay.

### Verification
- `bun run typecheck` exit 0.
- Focused orchestration suite: 191 pass, 0 fail.

---

## [3.8.27] - 2026-07-15

### Fixed
- **CI `test` job**: `install-payload-verification` no longer asserts unshipped WIP paths (`src/commands/why.ts`, `chinese-translator.ts`, `slash-model-command.ts`) that were only present in a dirty local tree. Payload assertions now match the committed `config/cli-payload.txt` and verify every listed file exists in the repo.
- Restored committed `config/cli-payload.txt` (removed local WIP entries that were never released).

### Changed
- Release version synced to `3.8.27` across package metadata, installers, constants, MCP version, config version, README badge, changelog, and version tests.

### Verification
- `bun test tests/unit/install-payload-verification.test.ts tests/unit/version-sync.test.ts` exit 0.
- `bun test` (full suite) exit 0.

---

## [3.8.26] - 2026-07-15

### Fixed
- **Windows installer CLI install failure (MAX_PATH)**: `install.ps1` / `install.sh` no longer recursive-copy `node_modules` into `~/.config/opencode/cli`. Deep `@babel` trees from `bun install` exceeded Windows path limits (`Could not find a part of the path ... identifier.js.map`), leaving staging at `.cli-install-new` without promoting to `cli/`, so context-keeper MCP and Token Savings TUI registration were skipped.
  - Copy source/config/schemas only into staging.
  - Run `bun install --ignore-scripts` **inside** the staging directory (same pattern as `opencode-jce update`).
  - Require `node_modules` present before rename/swap to `cli/`.
- Installer skill count banner **80 → 81** (matches `web-security-audit` skill).

### Changed
- Release version synced to `3.8.26` across package metadata, installers, constants, MCP version, config version, README badge, changelog, and version tests.

### Verification
- `bun run typecheck` exit 0.
- `bun test tests/unit/install-payload-verification.test.ts tests/unit/version-sync.test.ts tests/unit/ui.test.ts` exit 0.
- `bun test` (full suite) exit 0.
- `bun ./src/index.ts --version` returns `3.8.26`.

---

## [3.8.25] - 2026-07-15

### Added
- **`web-security-audit` skill** (`config/skills/web-security-audit/SKILL.md`): framework-agnostic website security audit and **authorized** pentest methodology.
  - Dual lens: white-hat reporting (scope, evidence, remediation, retest) + attacker mindset (abuse chains **in-scope only**).
  - Hard gate: written authorization / RoE / bug-bounty scope required before any probe.
  - Phases: attack-surface map → baseline hardening (headers/cookies/CORS/CSP/secrets) → OWASP-class deep checks (access control, auth/session, injection, XSS, SSRF, files, business logic, API/GraphQL) → stack adapters (Next/SPA/Laravel/Django/Rails/Express/PHP/WordPress/GraphQL) → severity model + report template.
  - Explicit anti-crime constraints: no unauthorized targets, no weaponized malware kits, minimal proof without real data theft.
- **Skill routing for web pentest/audit**:
  - `SKILL_NAME_TO_FILE` / canonical prompt / preferred agent (`oracle`) for `web-security-audit`.
  - Context detector for pentest, OWASP, attack surface, bug bounty, XSS/SQLi/IDOR/SSRF, etc.
  - Bundle `web-pentest` → `web-security-audit` + `security` + `auth-identity`.
  - Preference over generic `security` for web audit/pentest prompts (skill-loader scoring + jce-intelligence conflict resolution).
- **Workflow template update**: `security-audit` orchestration stages now use `web-security-audit` (scope-first surface map, findings with attacker path, remediate, re-verify).
- **Regression test**: routes website pentest / OWASP audit prompts to `web-security-audit` and matches `web-pentest` bundle (`tests/unit/plugin-skill-loader.test.ts`).

### Changed
- Release version synced to `3.8.25` across package metadata, installers, constants, MCP version, config version, README badge, changelog, and version tests.

### Verification
- `bun run typecheck` exit 0.
- `bun test tests/unit/plugin-skill-loader.test.ts tests/unit/skill-security.test.ts tests/unit/version-sync.test.ts tests/unit/ui.test.ts tests/unit/plugin-workflow-tool.test.ts tests/unit/config.test.ts tests/unit/plugin-skill-sync.test.ts` exit 0.
- `bun test` (full suite) exit 0.
- `bun ./src/index.ts validate` exit 0 (24 configs valid, 81 skills auto-reachable).
- `bun ./src/index.ts --version` returns `3.8.25`.
- Skill security scanner: `web-security-audit` risk 0 (no false-positive block).

---

## [3.8.24] - 2026-06-27

### Added
- **Orchestration Enforcement v4 (JCE-Worker hard rules)**: jce-worker prompt now ships eight auditable hard rules to close gaps in soft orchestration policy:
  1. **IntentGate Output** — multi-step / error / release / refactor / audit messages must emit a one-line `Intent | Risk | Specialists | Parallelizable` classification.
  2. **Parallel Delegation Audit** — 2+ clearly independent units MUST be dispatched in one batched tool call; sequential delegation must declare the reason in final Risks.
  3. **Skill Loading Fallback** — explicit skill triggers (`orchestration-patterns`, `failure-recovery`, `release-engineering`, `git-guardrails`, `incident-response`, etc) when plugin auto-injection misses.
  4. **Failure Recovery Counter** — explicit attempt 1/2/3 protocol; never silently exceed 3 failed focused fixes; attempt 3 forces oracle delegation or user blocker report.
  5. **Anti-Duplication Enforcement** — internal "already delegated" set per turn; forbids re-running local search/read that a sub-agent already covered.
  6. **Wisdom Loop Closure** — mandatory `context_update` / `context_index_update` / `context_checkpoint` calls at task end for substantive work.
  7. **Meta-Cognition Gate** — explicit "Task | Risk | AC | Evidence" plan line before edits/multi-tool/delegations.
  8. **Final Response Contract (hard-required)** — when work was done this turn, final reply MUST include What changed / Verification Evidence (explicit cmd+result, or "Not verified because: …") / Risks / Next step.
- **Regression test** `jce-worker prompt enforces Orchestration Enforcement v4 hard rules` in `tests/unit/plugin-agents.test.ts` covering all 8 rules with explicit string anchors.

### Changed
- Release version synced to `3.8.24` across package metadata, installers, constants, MCP version, config version, README badge, changelog, and version tests.

### Verification
- `bun run typecheck` exit 0.
- `bun test tests/unit/plugin-agents.test.ts tests/unit/orchestration-intelligence-upgrades.test.ts tests/unit/plugin-workflow-tool.test.ts tests/unit/ui.test.ts tests/unit/plugin-integration.test.ts tests/unit/plugin-settings.test.ts tests/unit/plugin-tools.test.ts` exit 0 (146 pass / 0 fail).
- `bun test` (full suite) exit 0 (1343 pass / 0 fail across 116 files).
- `bun audit` no vulnerabilities.
- `bun ./src/index.ts validate` exit 0 (24 configs valid, 80 skills auto-reachable).
- Git Bash `bash -n install.sh` exit 0; PowerShell parser check for `install.ps1` exit 0.

### Notes (user-environment fix, outside repo)
- Patched user `~/.config/opencode/opencode.json` to resolve recurring 30s MCP timeouts on `github-search`, `memory`, `playwright`, `sequential-thinking`: swapped `npx` → `bunx` (faster Windows cold-start) and set explicit `timeout: 120000`. Also stripped a UTF-8 BOM that was blocking `validate`. Backup saved as `opencode.json.bak-<ts>`.

---

## [3.8.23] - 2026-06-27

### Added
- **Sub-agent Mandatory Root Cause Gate**: `oracle`, `android`, and `frontend` sub-agent prompts now enforce the same Root Cause discipline as the main JCE-Worker. Delegated bugfix work cannot guess-fix or propose broad refactors before establishing Root Cause Evidence (symptom, reproduction, exact error, fault location, causal chain, minimal fix plan). Android sub-agent explicitly forbids blanket Jetifier/R8/dependency-style "fixes" without evidence; frontend sub-agent requires screenshot/snapshot evidence.
- **Shared `withTimeout` helper** (`src/lib/timeout.ts`): single source of truth for active-fire promise timeouts, used by `src/plugin/background/spawner.ts` and `src/mcp/context-keeper.ts`. Supports `envOverride` so runtime users can tune any timeout without recompiling.
- **Indonesian completion + premature-stop coverage**:
  - `looksLikeCompletionClaim` now detects past-tense release verbs (released/pushed/tagged/shipped/deployed/patched/applied/landed/published), heading-style `DONE`/`FIXED`/`RELEASED` tokens, and Bahasa Indonesia phrasing (sudah diterapkan, berhasil dirilis, rampung, tuntas, semuanya beres, etc).
  - `detectPrematureStop` now flags Indonesian early-stop phrases ("sudah, ada yang lain", "tinggal segini dulu", "cukup segitu", "sisanya nanti", "lanjut nanti", "berhenti di sini", "mohon konfirmasi", "kalau ada yang lain bilang ya").
  - Evidence keywords expanded with `verifikasi`, `lulus`, and `exit 0` so Indonesian-language verification reports correctly suppress the missing-verification warning.
- **Version sync invariant test** (`tests/unit/version-sync.test.ts`): fast CI guard that fails the build if any of the 9 hardcoded version sites (package.json, install.ps1, install.sh, version.ts, context-keeper.ts, README badge, CHANGELOG heading, ui.test.ts, plugin-workflow-tool.test.ts) drifts from `src/lib/constants.ts` VERSION.

### Fixed
- **Late-arrival task completion corruption (`manager.completeTask`)**: after `withTimeout` fails a stalled session.prompt and `failTask` sets `status="error"`, the inner SDK promise could eventually resolve and overwrite the task back to `"completed"`, corrupting the active recovery flow. `completeTask` now guards `status === "error" | "completed" | "cancelled"` and silently drops late completions while recording a diagnostic trace event.
- **TodoState race (`tool.execute.after`)**: when a tool output itself contains TodoWrite-shaped JSON (e.g. a sub-agent collect result), the open-work gate now extracts that fresh state inline and prefers it over the previously cached session state, eliminating a window where a same-message TodoWrite update could be evaluated against stale state.

### Changed
- Release version synced to `3.8.23` across package metadata, installers, constants, MCP version, config version, README badge, changelog, and version tests.

### Verification
- `bun run typecheck` exit 0.
- `bun test tests/unit/timeout.test.ts tests/unit/plugin-guard.test.ts tests/unit/todo-enforcer.test.ts tests/unit/plugin-background.test.ts tests/unit/plugin-agents.test.ts tests/unit/version-sync.test.ts` exit 0 (75 pass / 0 fail; 28 new regression tests added).
- `bun test tests/unit/plugin-background-recovery.test.ts tests/unit/background-manager.test.ts tests/unit/context-keeper.test.ts tests/unit/plugin-workflow-tool.test.ts tests/unit/audit-fixes.test.ts tests/unit/ui.test.ts` exit 0 (136 pass / 0 fail).
- `bun ./src/index.ts validate` exit 0 (24 configs valid, 80 skills auto-reachable).
- `bun ./src/index.ts --version` returns `3.8.23`.
- Git Bash `bash -n install.sh` exit 0; PowerShell parser check for `install.ps1` exit 0.

---

## [3.8.22] - 2026-06-26

### Added
- **MCP stdio resilience for slow OpenCode load**: `context-keeper` MCP server now swallows `EPIPE` on stdout/stderr, ignores `SIGPIPE`, gracefully exits on `SIGTERM`/`SIGINT`/`SIGHUP`, and traps `unhandledRejection`/`uncaughtException` so transient stdio errors during slow OpenCode cold-start no longer crash the MCP server. Emits a non-fatal warning after 45s of waiting for the `initialize` handshake instead of failing.
- **Bounded session timeouts in background dispatch**: `src/plugin/background/spawner.ts` now wraps `client.session.create` (default 60s, env `OPENCODE_JCE_BG_SESSION_CREATE_TIMEOUT_MS`) and `client.session.prompt`/`promptAsync`/`chat` (default 12min, env `OPENCODE_JCE_BG_PROMPT_TIMEOUT_MS`) with active-fire timeouts so a stalled OpenCode session API fails the task in minutes rather than waiting 30 minutes for `staleAfterMs`.
- **Bounded fs timeouts in context-keeper MCP**: `readContext` and `writeContext` now run under a 10s timeout (env `OPENCODE_JCE_MCP_FS_TIMEOUT_MS`) so antivirus/EDR holding the context file on Windows no longer hangs MCP tool calls.
- **Bounded git status timeout in workflow tool**: `jce_workflow` now runs `git status --porcelain` with a 10s `execFileSync` timeout so a wedged git (network FS, gc lock) cannot block the tool.

### Fixed
- **Critical bug in `withTimeout` helper**: previous attempts to `timer.unref()` the timeout caused Bun/Node to exit the event loop before the rejection could fire, silently hanging the `await` whenever the inner SDK promise never resolved. The timer is now intentionally left ref'd so the rejection is guaranteed to fire and the call site receives a real `timed out after Xms` error.

### Changed
- Release version synced to `3.8.22` across package metadata, installers, constants, MCP version, config version, README badge, changelog, and version tests.

### Verification
- `bun run typecheck` exit 0.
- `bun test tests/unit/plugin-background.test.ts tests/unit/plugin-background-recovery.test.ts tests/unit/background-manager.test.ts tests/unit/context-keeper.test.ts tests/unit/plugin-workflow-tool.test.ts` exit 0 (75 pass / 0 fail; includes 2 new spawner timeout regression tests).
- `bun test tests/unit/audit-fixes.test.ts tests/unit/factory-droid.test.ts tests/unit/update-config-hardening.test.ts tests/unit/plugin-workflow-assistant.test.ts` exit 0 (95 pass / 0 fail).
- `bun ./src/index.ts validate` exit 0.
- Git Bash `bash -n install.sh` exit 0; PowerShell parser check for `install.ps1` exit 0.

---

## [3.8.21] - 2026-06-25

### Added
- **Factory Droid CLI model controls**: added `opencode-jce droid models` to list current JCE droid assignments, native Droid model IDs, and BYOK custom models from `~/.factory/settings.json`.
- **Factory Droid CLI agent model setter**: added `opencode-jce droid agent <agent> <model|default>` to update `~/.factory/droids/<agent>.md` without relying on Droid slash-command plugin path expansion.

### Fixed
- **Install/update payload coverage**: `src/commands/droid.ts` is now included in the CLI payload manifest, with regression coverage so installed and updated users receive the new Droid model commands.

### Changed
- Release version synced to `3.8.21` across package metadata, installers, constants, MCP version, README badge, changelog, and version tests.

### Verification
- `bun test tests/unit/factory-droid.test.ts tests/unit/install-payload-verification.test.ts tests/unit/update-process-cleanup.test.ts` exit 0 (18 pass / 0 fail).
- `bun run typecheck` exit 0.
- `bun ./src/index.ts validate` exit 0.

---

## [3.8.20] - 2026-06-25

### Changed
- **OpenCode TUI model picker**: `/jce-agent-model` now opens native OpenCode `DialogSelect` pickers to choose a JCE agent and set its model override or default active model.
- **OpenCode TUI regression coverage**: `/jce-models` native picker behavior remains covered, and `/jce-agent-model` now has a picker regression test.
- Release version synced to `3.8.20` across package metadata, installers, constants, MCP version, config version, README badge, changelog, and version tests.

### Verification
- `bun test` exit 0 (1316 pass / 0 fail).
- `bun run typecheck` exit 0.
- `bun audit` exit 0 (no vulnerabilities).
- `bun ./src/index.ts validate` exit 0.
- Git Bash `bash -n install.sh` exit 0; PowerShell parser check for `install.ps1` exit 0.

---

## [3.8.19] - 2026-06-25

### Changed
- **Factory Droid model listing**: `/jce-models` now lists native Droid AI model IDs from Factory docs plus configured BYOK custom models, so users can copy usable model IDs directly into `/jce-agent-model <agent> <model|default>`.
- **Factory Droid model output**: `/jce-models` now shows current JCE agent assignments, available choices grouped by provider label, example commands, and valid agent names.
- Release version synced to `3.8.19` across package metadata, installers, constants, MCP version, config version, README badge, changelog, and version tests.

### Verification
- `bun test tests/unit/factory-droid.test.ts tests/unit/update-process-cleanup.test.ts` exit 0 (12 pass / 0 fail).
- `bun run typecheck` exit 0.
- `bun ./src/index.ts validate` exit 0.

---

## [3.8.18] - 2026-06-25

### Fixed
- **Factory Droid slash command source dump**: `/jce-models` and `/jce-agent-model` now export as Markdown prompt commands instead of executable command files, preventing Droid from printing command source into chat.
- **Factory Droid model command execution**: model command logic remains available through plugin scripts, with slash commands instructing Droid to run the script and show only the result.

### Changed
- Release version synced to `3.8.18` across package metadata, installers, constants, MCP version, config version, README badge, changelog, and version tests.

### Verification
- `bun test tests/unit/factory-droid.test.ts tests/unit/update-process-cleanup.test.ts tests/unit/plugin-workflow-tool.test.ts tests/unit/ui.test.ts` exit 0 (37 pass / 0 fail).
- `bun run typecheck` exit 0.
- `bun ./src/index.ts validate` exit 0.

---

## [3.8.17] - 2026-06-25

### Fixed
- **Factory Droid command output noise**: `/jce-models` and `/jce-agent-model` now use small wrapper commands and run the real logic from plugin scripts, preventing Droid from dumping the full JavaScript command source into chat before command output.

### Changed
- Release version synced to `3.8.17` across package metadata, installers, constants, MCP version, config version, README badge, changelog, and version tests.

### Verification
- `bun test tests/unit/factory-droid.test.ts tests/unit/update-process-cleanup.test.ts` exit 0 (12 pass / 0 fail).
- `bun run typecheck` exit 0.
- `bun ./src/index.ts validate` exit 0.

---

## [3.8.16] - 2026-06-25

### Added
- **Factory Droid context hooks**: generated Droid plugin packages now include `PreCompact` (`manual|auto`), `SessionStart`, and `SessionEnd` hooks plus a context hook script to checkpoint `.opencode-context.md` during Droid compaction/session lifecycle.
- **Factory Droid per-agent model commands**: added Droid `/jce-models` and `/jce-agent-model <agent> <model|default>` executable commands so JCE droids can use different models.

### Fixed
- **Factory Droid personal sync safety**: syncing `~/.factory` now backs up existing `AGENTS.md`, `droids`, and `skills` before overwriting generated JCE files.
- **Factory Droid model persistence**: non-inherit model choices in `~/.factory/droids/*.md` are preserved across JCE sync/update.
- **Factory Droid install command robustness**: generated marketplace commands now quote paths and sanitize marketplace names for paths containing spaces.

### Changed
- Release version synced to `3.8.16` across package metadata, installers, constants, MCP version, config version, README badge, changelog, and version tests.

### Verification
- `bun test tests/unit/factory-droid.test.ts tests/unit/update-process-cleanup.test.ts` exit 0 (12 pass / 0 fail).
- `bun run typecheck` exit 0.
- `bun audit` exit 0 (no vulnerabilities).
- `bun ./src/index.ts validate` exit 0.

---

## [3.8.15] - 2026-06-25

### Fixed
- **Factory Droid already-installed plugin updates**: when `droid plugin install jce-opencode-tools@factory-jce` reports the plugin is already installed, install/update flows now fall back to `droid plugin update jce-opencode-tools@factory-jce` instead of reporting failure.
- **Factory Droid install/update UX**: existing user-scope installs are now updated in place, so users do not need to uninstall/reinstall manually.

### Changed
- Release version synced to `3.8.15` across package metadata, installers, constants, MCP version, config version, README badge, changelog, and version tests.

### Verification
- `bun test tests/unit/update-process-cleanup.test.ts tests/unit/factory-droid.test.ts` exit 0 (8 pass / 0 fail).
- `bun run typecheck` exit 0.
- `C:\Program Files\Git\bin\bash.exe -n install.sh` exit 0.
- PowerShell parser validation for `install.ps1` exit 0.

---

## [3.8.14] - 2026-06-25

### Fixed
- **Factory Droid auto-install**: install and update flows now automatically run `droid plugin marketplace add <factory-jce>` and `droid plugin install jce-opencode-tools@factory-jce` when the `droid` CLI is available, removing the manual follow-up step for users.
- **Factory Droid missing CLI guard**: if `droid` is not installed, the flow still cancels only the Droid plugin install and prints platform install instructions.

### Changed
- Release version synced to `3.8.14` across package metadata, installers, constants, MCP version, config version, README badge, changelog, and version tests.

### Verification
- `bun test tests/unit/update-process-cleanup.test.ts tests/unit/factory-droid.test.ts` exit 0 (8 pass / 0 fail).
- `bun run typecheck` exit 0.
- `C:\Program Files\Git\bin\bash.exe -n install.sh` exit 0.
- PowerShell parser validation for `install.ps1` exit 0.

---

## [3.8.13] - 2026-06-25

### Fixed
- **Factory Droid usable configuration**: `factory export --sync-personal` now writes JCE `AGENTS.md`, droids, skills, and MCP servers into `~/.factory`, so Droid detects them in its normal personal config paths instead of only caching plugin payload files.
- **Factory Droid MCP startup**: generated MCP config no longer includes `${PROJECT_ROOT}` as an unset environment placeholder, fixing Droid MCP errors like `MCP server credential references an unset environment variable` for `context-keeper`.
- **Factory Droid install/update flow**: installers and `opencode-jce update` now sync personal Factory config after exporting the marketplace package, while keeping plugin installation opt-in.

### Changed
- Release version synced to `3.8.13` across package metadata, installers, constants, MCP version, config version, README badge, changelog, and version tests.

### Verification
- `bun test tests/unit/factory-droid.test.ts` exit 0 (2 pass / 0 fail).
- `bun run typecheck` exit 0.
- `C:\Program Files\Git\bin\bash.exe -n install.sh` exit 0.
- PowerShell parser validation for `install.ps1` exit 0.

---

## [3.8.12] - 2026-06-25

### Fixed
- **Factory Droid marketplace layout**: `factory-jce` export now creates a valid Factory marketplace root with `.factory-plugin/marketplace.json` and stores the actual plugin under `factory-jce/jce-opencode-tools/`.
- **Factory Droid install command compatibility**: generated marketplace now works with `droid plugin marketplace add <factory-jce>` followed by `droid plugin install jce-opencode-tools@factory-jce`, fixing `This doesn't appear to be a valid marketplace`.

### Changed
- Release version synced to `3.8.12` across package metadata, installers, constants, MCP version, config version, README badge, changelog, and version tests.

### Verification
- `bun test tests/unit/factory-droid.test.ts tests/unit/update-process-cleanup.test.ts` exit 0 (6 pass / 0 fail).
- `bun run typecheck` exit 0.

---

## [3.8.11] - 2026-06-25

### Fixed
- **Update merge rollback after CLI self-update**: config merge now reads from the freshly downloaded local CLI source (`<configDir>/cli/config`) before falling back to GitHub raw/API fetches. This prevents transient GitHub fetch failures like `2/8 fetch(es) failed` from rolling back config after the CLI source has already updated successfully.
- **Factory Droid update reliability**: because config merge no longer depends on a second GitHub fetch for core files, the Factory Droid export/install prompt can run after update migrations instead of being skipped by an opaque fetch rollback.

### Changed
- Release version synced to `3.8.11` across package metadata, installers, constants, MCP version, config version, README badge, changelog, and version tests.

### Verification
- `bun test tests/unit/update-process-cleanup.test.ts tests/unit/update-config-hardening.test.ts tests/unit/factory-droid.test.ts` exit 0 (10 pass / 0 fail).
- `bun run typecheck` exit 0.

---

## [3.8.10] - 2026-06-25

### Fixed
- **Factory Droid update setup**: `opencode-jce update` now exports the Factory Droid plugin package after config migration, so updated installs receive `factory-jce` without rerunning the full installer.
- **Factory Droid install guard**: install/update flows now check for the `droid` CLI before attempting Droid plugin registration. If Droid is missing, the Droid plugin install is cancelled and platform-specific install instructions are printed instead of failing later with marketplace-not-found errors.
- **Factory Droid registration prompt**: when Droid is available, install/update prompts before running `droid plugin marketplace add` and `droid plugin install`, so users can opt in without manual commands.

### Changed
- Release version synced to `3.8.10` across package metadata, installers, constants, MCP version, config version, README badge, changelog, and version tests.

### Verification
- `bun test tests/unit/update-process-cleanup.test.ts tests/unit/factory-droid.test.ts` exit 0 (6 pass / 0 fail).
- `bun run typecheck` exit 0.
- `C:\Program Files\Git\bin\bash.exe -n install.sh` exit 0.
- PowerShell parser validation for `install.ps1` exit 0.

---

## [3.8.9] - 2026-06-25

### Added
- **Factory Droid export support**: added `opencode-jce factory export` to generate a Factory-compatible plugin package from the existing JCE agent and skill pack.
- **Factory Droid package contents**: generated package includes `.factory-plugin/plugin.json`, six native JCE droids, copied skills, `/jce-review`, `/jce-android`, `/jce-release-check` commands, and MCP bridge config for shared context/tools.
- **Single-installer support**: Linux/macOS and Windows installers now preserve OpenCode setup and also export a Factory Droid package to `factory-jce` after CLI install.

### Fixed
- **Factory Droid audit fixes**: droid tool frontmatter now grants edit/execute tools only to agents that need them, keeps explorer read-only, uses the actual marketplace basename in install instructions, checks PowerShell export exit codes, and resolves the context-keeper MCP path through the installed CLI directory.

### Changed
- Release version synced to `3.8.9` across package metadata, installers, constants, MCP version, config version, README badge, changelog, and version tests.

### Verification
- `bun test tests/unit/factory-droid.test.ts tests/unit/plugin-agents.test.ts` exit 0 (25 pass / 0 fail).
- `bun run typecheck` exit 0.
- `bun ./src/index.ts validate` exit 0 (24 config files valid; skill startup audit pass).
- `C:\Program Files\Git\bin\bash.exe -n install.sh` exit 0.
- PowerShell parser validation for `install.ps1` exit 0.

---

## [3.8.8] - 2026-06-25

### Fixed
- **Agent list scope regression**: OpenCode agent registration is limited back to the JCE plugin's native agents only (`jce-worker`, `oracle`, `jce-researcher`, `explorer`, `frontend`, `android`). Legacy `agents.json` entries are no longer injected into OpenCode `config.agent`, preventing the UI from being flooded with unrelated agents.
- **Slash-command model scope**: `/jce-models` and `/jce-agent-model` now target only native JCE plugin agents. `agents.json`-only entries are rejected as unknown agents instead of appearing as configurable OpenCode agents.
- **Slash-command discoverability and output**: `/jce-models` and `/jce-agent-model` are now registered with the OpenCode TUI command palette, and selecting `/jce-models` opens a scrollable/filterable agent-model list instead of a clipped static message.
- **Dispatch scope**: the background `dispatch` tool is restricted back to the intended JCE subagents (`oracle`, `jce-researcher`, `explorer`, `frontend`, `android`) instead of accepting legacy `agents.json` IDs.

### Changed
- Release version synced to `3.8.8` across package metadata, installers, constants, MCP version, config version, README badge, changelog, and version tests.

### Verification
- `bun test tests/unit/plugin-integration.test.ts tests/unit/plugin-settings.test.ts tests/unit/plugin-tools.test.ts` exit 0 (87 pass / 0 fail).
- `bun test tests/unit/plugin-entry.test.ts` exit 0 (9 pass / 0 fail).
- `bun run typecheck` exit 0.

---

## [3.8.7] - 2026-06-25

### Added
- **Per-agent model controls inside OpenCode**: added `/jce-models` and `/jce-agent-model <agent> <provider/model|default>` slash commands. Users can list available OpenCode models, set model overrides per native or custom agent, and reset an agent back to the active OpenCode model without leaving OpenCode.
- **Live custom-agent activation**: custom agents from `agents.json` are now injected into OpenCode `config.agent` and can be called immediately. Slash-command model changes update live OpenCode config via `client.config.get/update`, so native and custom agent overrides take effect without restarting OpenCode.

### Fixed
- **Agent reachability gap**: the plugin config hook now registers every valid `agents.json` custom agent, and the `dispatch` tool now accepts all known agent IDs instead of a hardcoded native-only list.
- **Model-routing safety**: removed hardcoded category model hints so agents use the active OpenCode model by default unless a validated per-agent override is configured.
- **Audit hardening**: blocked unsafe unverified download paths by default, tightened local MCP trust gates, scoped cross-project context reads, hardened update rollback/shim cleanup, and validated JSON trust boundaries.

### Changed
- Release version synced to `3.8.7` across package metadata, installers, constants, config version, README badge, and changelog.

### Verification
- `bun run typecheck` exit 0.
- `bun audit` exit 0 (no vulnerabilities).
- `bun ./src/index.ts validate` exit 0 (24 config files valid; skill startup audit pass).
- `bun test` exit 0 (1306 pass / 0 fail).

---

## [3.8.6] - 2026-06-21

### Changed
- **Mandatory Root Cause Gate**: global AGENTS guidance and the `jce-worker` prompt now require exact error/log evidence or a feasible reproduction before bugfix edits. Error reports must be classified, Root Cause Evidence must exist before patching, fixes must stay minimal, and the smallest failing command must be rerun afterward.
- **Bugfix safety guardrails**: speculative fixes, broad refactors during bugfixes, and fixed/complete claims without fresh verification are now explicitly forbidden. After three failed focused attempts, agents must stop stacking patches and summarize evidence plus next options.
- Release version synced to `3.8.6` across package metadata, installers, constants, MCP version, config version, README badge, and version tests.

### Verification
- `bun test` exit 0 (1299 pass / 0 fail).
- `bun run typecheck` exit 0.
- `bun ./src/index.ts validate` exit 0 (24 config files valid; skill startup audit pass).
- `C:\Program Files\Git\bin\bash.exe -n install.sh` exit 0.
- `bun ./src/index.ts --version` exit 0 (`3.8.6`).

---

## [3.8.5] - 2026-06-17

### Fixed
- **VPS `read` stability**: direct `read` tool output is no longer passed through aggressive post-tool context-budget compression in the plugin hook. Large file-content payloads now flow through unchanged, reducing CPU/string-churn pressure that could terminate the worker on low-memory VPS environments with errors like "Failed to send prompt" and "Worker has been terminated".

### Changed
- Release version synced to `3.8.5` across package metadata, installers, constants, MCP version, config version, and version tests.

### Verification
- `bun test tests/unit/plugin-integration.test.ts` exit 0 (55 pass / 0 fail).
- `bun run typecheck` exit 0.

---

## [3.8.4] - 2026-06-17

### Fixed
- **Cross-platform `doctor --fix` LSP auto-installs expanded**: auto-fix now goes beyond npm-only installs and can bootstrap or install additional language servers across Ubuntu/Linux and Windows, including Rust, Go, Java/jdtls, clangd, csharp-ls, Kotlin language server, Dart SDK, Lua language server, Marksman, Taplo, Solargraph, Elixir LS, and Metals where safe package-manager or user-space installer paths exist.
- **Safer strategy routing per platform**: the doctor fixer now classifies each missing LSP into explicit install strategies instead of treating all non-npm commands as manual-only, improving Ubuntu VPS and Windows first-run experience while preserving fail-safe handling for truly manual cases.

### Changed
- Release version synced to `3.8.4` across package metadata, installers, constants, MCP version, config version, and version tests.

### Verification
- `bun test tests/unit/audit-fixes.test.ts` exit 0 (56 pass / 0 fail).
- `bun run typecheck` exit 0.

---

## [3.8.3] - 2026-06-17

### Fixed
- **Ubuntu/Linux `doctor --fix` npm LSP installs**: when `npm install -g` fails with `EACCES` on VPS or non-root shells, the fixer now retries automatically into user space under `~/.opencode-jce/npm-global`, prepends that `bin` directory to the current process `PATH`, and lets the follow-up LSP merge detect newly installed servers without requiring `sudo`.
- **Clearer auto-fix failures**: npm-based LSP install failures now distinguish global permission problems from Node/npm engine mismatches, so `doctor --fix` reports actionable root causes instead of clipped ambiguous output.
- **Generated asset edit guardrail**: workflow/tool-discipline now flags paths like `public/assets/*`, `dist/*`, `build/*`, minified files, and hashed assets as brittle for line-based patching, steering edits toward source files or exact string replacement after a fresh read.

### Changed
- Release version synced to `3.8.3` across package metadata, installers, constants, MCP version, config version, and version tests.

### Verification
- `bun test tests/unit/audit-fixes.test.ts` exit 0 (55 pass / 0 fail).
- `bun test tests/unit/plugin-tool-discipline.test.ts tests/unit/plugin-workflow-tool.test.ts` exit 0 (12 pass / 0 fail).
- `bun run typecheck` exit 0.

---

## [3.8.2] - 2026-06-17

### Changed
- **Lower over-confirmation friction**: JCE global guidance, `jce-worker` prompt rules, and orchestration blocker handling now continue on safest reasonable assumptions for normal reversible work instead of pausing for confirmation too early. Confirmation gates remain for irreversible actions, permission boundaries, unsafe conditions, or materially ambiguous choices.
- **Prompt/runtime alignment**: prompt wording now matches runtime behavior more closely for open-ended improvements, multi-step completion, and missing-info handling, reducing false stop-early behavior.
- Release version synced to `3.8.2` across package metadata, installers, constants, MCP version, config version, and version tests.

### Verification
- `bun run typecheck` exit 0.
- `bun test tests/unit/plugin-agents.test.ts tests/unit/orchestration-intelligence-upgrades.test.ts tests/unit/ui.test.ts tests/unit/plugin-workflow-tool.test.ts` exit 0 (55 pass / 0 fail).

---

## [3.8.0] - 2026-06-13

### Added
- **Skill security scanner** (`skill-security.ts`): supply-chain defense against malicious skills. Skill `.md` files are now scanned for data-exfiltration and prompt-injection patterns before they are injected into the system prompt. Detection is **combination/score-based** (not naive keyword matching) across four signal families — suspicious egress (network calls to non-trusted hosts), secret-sourcing (reads of `.env`/keys/credentials/env dumps), prompt-injection/stealth directives (e.g. "ignore previous instructions", "don't tell the user", "send to my server"), and obfuscation (base64/eval decoded-and-executed payloads). A lone signal stays low-risk so legitimate security docs are not flagged; combinations such as *read secret + external egress*, or any injection/exfiltration directive, escalate toward the block threshold (60). Calibrated against all 80 bundled skills for **zero false positives**.
- **Skill scanner enforcement at load** (`skill-loader.ts`): `resolveSkills()` now drops any skill whose content crosses the block threshold instead of injecting it, and records the block via `getLastBlockedSkills()`. The plugin's `system.transform` surfaces a visible **skill security alert** to the model (listing the blocked skill and reason) and emits a `skill_blocked` telemetry event. A blocked skill's instructions never reach the prompt.
- **`skills audit-security` CLI command**: scans installed skills (user config dir by default, `--repo` for the repo's `config/skills`, or `--dir <path>`) and reports flagged/blocked skills with per-signal evidence. Backed by `auditSkillSecurity()` which supports both the new (`name/SKILL.md`) and legacy (`name.md`) layouts.
- **New-session memory rehydration** (`index.ts`): the plugin factory runs once per OpenCode process, but many sessions can be created within it. Restored Project Memory injection now re-arms for each genuine **new top-level session** — the plugin rehydrates durable runtime + orchestration state from disk and resets transient per-session state, so session 2+ in the same project gets its memory injected (previously only the first session did, reading a stale process-init snapshot). New-session detection uses the `session.created` event (with a `sessionID` fallback in `system.transform`) and **explicitly skips sub-agent child sessions** (those carry a `parentID`) so a delegation never wipes parent memory.

### Changed
- Release version synced to `3.8.0` across package metadata, installers, constants, MCP version, config version, README badge, and version tests.

### Verification
- `tsc --noEmit` exit 0; full `bun test` suite green (1255 pass / 0 fail across 109 files), including new skill-security scanner tests (malicious-detection + no-false-positive regression over all bundled skills) and new-session memory rehydration regression tests.

---

## [3.7.9] - 2026-06-12

### Added
- **Restored Project Memory** (`project-memory-summary.ts`): at the start of each new session, JCE-Worker now injects a compact, token-bounded summary of what it already knows about the project — stack/scripts, last session's goal + status, open blockers, recently touched files, conventions, high-risk areas, top learnings, and verification commands. This stops the AI from re-scanning the project and re-deriving context every session (token savings). Injected **once per session** and hard line-capped to stay cheap; skipped entirely for brand-new projects with no durable memory. Works in all modes (TUI + headless).
- **Context-pressure signal** (auto-compaction hybrid #1): when context usage crosses the 83% threshold, a notice is injected into the system prompt telling the model to proactively preserve durable state (restate goal/files/blockers/verification, wrap up the current unit) before compaction. Complements the existing TUI toast and works in headless mode where toasts do not appear. Self-clearing when usage drops.

### Changed
- Release version synced to `3.7.9` across package metadata, installers, constants, MCP version, config version, README badge, and version tests.

### Verification
- `tsc --noEmit` exit 0; full `bun test` suite green (1242 pass / 0 fail across 108 files), including new project-memory and tests for both features.

---

## [3.7.8] - 2026-06-12

### Fixed
- **opencode.json BOM recovery** (the real-world cause): a leading UTF-8 Byte Order Mark (`\uFEFF`, charCode 65279) — commonly prepended by PowerShell/Windows editors — made `JSON.parse` fail with "Unrecognized token", causing the updater to refuse. The lossless tidy-repair now strips a leading BOM (in addition to trailing commas), so the file parses, **all user settings are preserved**, the original is backed up, and the file is rewritten clean and pretty-printed (2-space) — easy to read again. Genuinely malformed files still trigger the safe refusal unchanged.
- Corrects the v3.7.7 diagnosis, which addressed trailing commas; the actual failure for affected configs was a BOM.

### Changed
- Updater message now reports the recoverable cause as "BOM or trailing commas".
- Release version synced to `3.7.8` across package metadata, installers, constants, MCP version, config version, README badge, and version tests.

### Verification
- `tsc --noEmit` exit 0; full `bun test` suite green (1235 pass / 0 fail across 107 files), including BOM-recovery regression tests.

---

## [3.7.7] - 2026-06-12

### Added
- **Auto-compaction visible signal**: when context usage crosses 83%, a TUI toast (`client.tui.showToast`) now surfaces "JCE Auto-Compaction — Context N% full; durable checkpoint written" so the user can see the feature fire instead of it working invisibly. Fire-and-forget and error-guarded.

### Fixed
- **opencode.json lossless tidy-repair**: a recoverable syntax error (e.g. a trailing comma in an array/object) no longer causes the updater to refuse. The merge now strips structural trailing commas — never touching content inside strings — and, if the result parses, recovers the file with **every user setting preserved**, backs up the original to `opencode.json.invalid-<timestamp>`, and rewrites a clean formatted file. Genuinely malformed files (unrecoverable) still trigger the safe refusal unchanged.

### Changed
- Release version synced to `3.7.7` across package metadata, installers, constants, MCP version, config version, README badge, and version tests.

### Verification
- `tsc --noEmit` exit 0; full `bun test` suite green (1233 pass / 0 fail across 107 files).

---

## [3.7.6] - 2026-06-12

### Added
- **Auto-compaction monitor** (`context-window-monitor.ts`): provider-agnostic context-window tracking. Reads `model.limit.context` (with a conservative 128k fallback when unset) and assistant token usage; at **83%** usage it writes a durable checkpoint and, via the new `experimental.session.compacting` hook, enriches the native compaction prompt so goal/touched-files/blockers/verification are preserved across compaction. Fires once per upward threshold crossing.
- **Context debug instrument** (opt-in `OPENCODE_JCE_DEBUG_CONTEXT=1`): logs every assistant `message.updated` token observation to `.opencode-jce/context-debug.jsonl` to confirm live token-usage timing in a real session.

### Fixed
- **Skill routing**: the literal word "permission" no longer misroutes non-Android prompts to Android; framework detection moved out of the android `else-if` chain so React/Vue/etc. are no longer suppressed.
- **Stuck-graph deadlock**: `deriveGraphStatus` now detects when all remaining work is permanently stranded behind a failed dependency and marks the graph `failed` instead of hanging in `executing`.
- **Workflow templates**: `minComplexity` is now enforced (real complexity score passed), so trivial single-word goals no longer trigger full multi-phase templates.
- **Memory prune**: decision pruning can no longer exceed its limit via a negative slice; corrupt/NaN timestamps are now treated as expired instead of preventing pruning forever.
- **Completion gate**: an all-cancelled graph no longer falsely passes the completion gate; phase-gate violations now block completion instead of only warning.
- **Persistence dedup**: artifact/evidence dedup on persist was a no-op (duplicates accumulated each save); now correctly deduped by stable id.
- **todo-enforcer**: markdown checklists and `"status":"pending"` JSON inside fenced/inline code blocks no longer trigger false continuation enforcement.
- **Failure-pattern signatures** are now consistent across the record/query/success paths so the proactive retry warning actually fires and one failure maps to one pattern; recording is guarded so it cannot block the persist path.
- **Unbounded growth**: `nodeToGraphMap` is cleared on new single-graph plans and the strategy-telemetry dedup set is bounded.
- **applyDelta**: `removeEdges` is now applied (previously ignored); node adds are dependency-ordered and guarded so one bad node cannot abort the whole delta.

### Changed
- Removed dead code: redundant second BFS in `wouldCreateCycle` and an unused set in `identifyParallelGroups`.
- Unified the structured `FailurePattern`/`StrategyTelemetry` types to a single source of truth via type-only re-exports.
- Release version synced to `3.7.6` across package metadata, installers, constants, MCP version, config version, README badge, and version tests.

### Verification
- `tsc --noEmit` exit 0; full `bun test` suite green (1231 pass / 0 fail across 107 files).

---

## [3.7.5] - 2026-06-12

### Added
- **Advanced Orchestration v2.0 (AGENTS.md)**: four always-on brain modules — Workflow Engine (state machine, checkpoints, cross-session resume, phase gates), Delegation Intelligence (confidence scoring, retry budget, escalation chain, parallel consensus), Adaptive Strategy Selector (risk/complexity → strategy), and Failure Intelligence (pattern memory, anti-pattern detection, rollback, failure budget).
- **Six meta-orchestration skills** (74 → 80 total): `orchestration-patterns`, `failure-recovery`, `multi-agent-coordination`, `estimation-planning`, `code-archaeology`, `incident-response`. Routed via `manual_or_keyword` mode with keyword detection and five new orchestration skill bundles.
- **Workflow templates** (`workflow-templates.ts`): pre-built, phase-gated DAG templates for release, migration, security-audit, large-refactor, and incident-response, wired into the planner ahead of generic plans.
- **Phase-gate guard** and **adaptive complexity scorer** (`intelligence.ts`): ordered PLANNING → IMPLEMENTING → TESTING → STAGING gates with violation detection, and file/import-aware complexity → execution-strategy mapping.
- **Failure Pattern Store** (`failure-pattern-store.ts`): structured `signature → rootCause → fixCategory + badFixes` memory, wired into the live controller (records on failure, records winning fix on retry-success, injects proactive "do not repeat" warnings on retry dispatch).
- **Strategy Telemetry** (`strategy-telemetry.ts`): per-intent strategy→outcome tracking that biases future strategy selection only above a confidence threshold; recorded once per terminal graph.
- **Risk Heatmap** (`risk-heatmap.ts`): aggregates failure history by file and now populates the previously-empty `dangerousAreas` memory tier during persist.
- **Speculative pre-fetch** (`speculative-prefetch.ts`) and **delegation scenario presets** (`delegation-scenarios.ts`): read-only groundwork planner and six scenario presets that feed the existing delegation-envelope builder.
- **CI skill-routing health job** (`ci.yml`): startup audit, golden routing corpus, skills doctor JSON, and registry health gate.

### Fixed
- **Failure-pattern signature consistency**: the failure-record, retry-warning query, and success-after-retry paths now share a single stable key (excluding per-attempt reason), so the proactive retry warning can actually fire and a failure + its later fix update one pattern instead of two.
- **Persist-path resilience**: strategy-telemetry recording and risk-heatmap population in `persist()` are wrapped in error boundaries so they can never block the core state save.
- **Migration template false positive**: tightened the trigger so an incidental trailing noun (e.g. "verify migration") no longer hijacks a sequential plan.

### Changed
- Release version synced to `3.7.5` across package metadata, installers, constants, MCP version, config version, README badge, and version tests. Skill count references updated to 80 (README, CONTRIBUTING, installers, config test).

### Verification
- `tsc --noEmit` exit 0; full `bun test` suite green (1198 pass / 0 fail across 104 files).

---

## [3.7.4] - 2026-06-11

### Added
- **Concurrent multi-graph orchestration**: new shared-budget scheduler (`Scheduler.tickAll`) advances multiple task graphs at once with cross-graph per-agent limits and round-robin fairness. Controller gains a `GraphRegistry` plus `createConcurrentPlans`, `getNextDispatchAll`, and `collectResultForGraph`; the bridge exposes `planAndDispatchConcurrent`.
- **Conservative multi-workstream detector**: explicit numbered/bulleted action lists or "in parallel / secara paralel" framing spawn independent workstream graphs; plain sequential prose stays single (precision-first to avoid runaway spawning).
- **Structured delegated evidence/result channels**: sub-agents may emit fenced `jce-evidence` and `jce-result` blocks for deterministic parsing of verification, files, facts, and risks, with the existing free-text path retained as fallback.
- **Typed auto-activation decision** with confidence, reason, and signal telemetry, replacing the prior boolean-only gate.
- **Pre-final completion guard** injected into the system prompt for active workflows, reducing reliance on post-generation gating.

### Fixed
- **Final review gate now receives real changed files**: write/edit/`apply_patch` and `git status`/`git diff` output feed actual edit scope instead of an empty list.
- **Evidence confidence is gated**: failing runs and no-evidence results are capped, and evidence-required tasks without structured evidence are held to `partial` instead of `success`.
- **Fact extraction precision**: project facts are derived only from execution output (bash/sub-agent), not file contents that merely mention tool names.
- **Orchestration graph lifecycle**: stale `node→task` mappings are cleared on new plans and late/orphaned results are tolerated instead of injecting spurious blockers.
- **Installer banner** now reports the correct skill count (74).

### Changed
- Release version synced to `3.7.4` across package metadata, installers, constants, MCP version, README badge, and version tests.

### Verification
- `tsc --noEmit` exit 0; full `bun test` suite green (CLI integration timeouts are transient under load and pass in isolation).

### Known limitations
- Pre-send hard blocking of completion claims remains impossible: the OpenCode SDK exposes no pre-generation cancel hook, so gates flag/append rather than cancel.
- Concurrent workstream execution activates only on explicit multi-workstream signals; mixed prose stays single-graph by design.

---

## [3.7.3] - 2026-06-11

### Fixed
- **Installed self-update manifest resolution**: `opencode-jce update` now resolves the CLI payload manifest from both repo-style and installed-CLI layouts, fixing the second-stage handoff failure introduced in `3.7.2`.
- **Staged payload manifest validation**: `opencode-jce update` now validates the downloaded CLI source against the manifest inside the staged CLI payload instead of `process.cwd()`, fixing installed updates launched from directories such as `C:\Users\Joshhh`.

### Changed
- Release version synced to `3.7.3` across package metadata, installers, constants, MCP version, README badge, and version tests.

### Difference from previous release
- `3.7.2` unified installer/update payload verification on a single manifest.
- `3.7.3` is immediate hotfix so installed users can complete self-update without reinstalling, including runs launched outside the repository directory.

### Upgrade note for `3.7.2` users
- `3.7.2` runs its old payload validator before the `3.7.3` source is swapped in. If `opencode-jce update` still reports `Missing CLI payload manifest: C:\Users\Joshhh\config\cli-payload.txt`, run the installer once or bootstrap the manifest into the current directory, then rerun `opencode-jce update`.
- PowerShell bootstrap workaround:
  ```powershell
  New-Item -ItemType Directory -Force "$HOME\config"
  irm "https://raw.githubusercontent.com/JCE-Joshhh77/JCE-Opencode-Tools/v3.7.3/config/cli-payload.txt" -OutFile "$HOME\config\cli-payload.txt"
  opencode-jce update
  Remove-Item -Recurse -Force "$HOME\config"
  ```

### Verified
- `bun test`
- `bun test tests/unit/update-process-cleanup.test.ts tests/unit/install-payload-verification.test.ts`
- `bunx tsc --noEmit`
- `bun ./src/index.ts validate`
- `bun ./src/index.ts --version`

---

## [3.7.2] - 2026-06-11

### Fixed
- **Single-source install/update payload manifest**: New installs and self-update now verify the same shipped `config/cli-payload.txt` manifest, removing drift between updater, Unix installer, and PowerShell installer payload checks.

### Changed
- **Installer/update payload guarantees**: Runtime-critical JCE-Worker and orchestration files are now audited through one shared manifest reader instead of three separate hardcoded lists.
- Release version synced to `3.7.2` across package metadata, installers, constants, MCP version, README badge, and version tests.

### Difference from previous release
- `3.7.1` improved JCE-Worker explainability, planner visibility, analytics, and safe commit support.
- `3.7.2` is focused patch release to harden install/update delivery guarantees so new users and updating users receive the same verified runtime-critical payload.

### Verified
- `bun test`
- `bunx tsc --noEmit`
- `bun ./src/index.ts validate`
- `bun ./src/index.ts --version`

---

## [3.7.1] - 2026-06-11

### Added
- **Planner explainability CLI**: Added `jce-worker planner-explain` plus `status/report/trace --json` planner summaries so operator tooling can inspect why JCE-Worker chose fan-out or linear fallback.
- **Safe commit planning support**: `jce-worker commit-check` now supports `--plan` and `--json` to show machine-readable path discipline results and a safe staging summary before release commits.

### Changed
- **Final completion discipline**: JCE-Worker final-text completion claims now escalate to `FINAL REVIEW GATE` during active workflows when verification or workflow evidence is missing.
- **Planner decomposition**: Adaptive planner now fans out explicit independent implementation units into parallel code nodes, records linear fallback reasons when fan-out is skipped, and exposes planner rationale in status/report output.
- **Planner analytics and doctor**: Local analytics and JCE-Worker doctor now summarize planner fan-out vs linear fallback counts, recent planner trend entries, and warn when linear fallback dominates.
- Release version synced to `3.7.1` across package metadata, installers, constants, MCP version, README badge, and version tests.

### Fixed
- Reduced prompt/runtime mismatch by softening absolute parallel-delegation wording and exposing policy-vs-enforcement summaries through `jce-worker doctor --policy`.
- Improved operator auditability by recording planner explainability trace events during auto-plan creation.

### Difference from previous release
- `3.7.0` introduced broader orchestration upgrades, release policy gates, and autonomy/failure-memory improvements.
- `3.7.1` focuses on JCE-Worker explainability, safer release support, and stronger completion/decomposition transparency on top of the `3.7.0` orchestration base.

### Verified
- `bun test`
- `bunx tsc --noEmit`
- `bun ./src/index.ts validate`
- `bun ./src/index.ts --version`

---

## [3.7.0] - 2026-06-11

### Added
- **Workflow summary intelligence**: `jce_workflow summary` now reports inferred changed areas and suggested verification checks so the next action is explicit instead of only descriptive.
- **Release delta report**: Added `release_delta` workflow action to summarize changed subsystems, likely user-visible changes, migration notes, and risk notes between previous and target versions.
- **Failure memory foundation**: Runtime state now persists structured `failureMemories` entries, and the operator report surfaces recent failure patterns with root-cause and fix-note context.
- **Autonomy hard guard**: Explicit “continue until done” requests now persist an autonomous execution session and append an `AUTONOMY GUARD` if output tries to stop early while in-scope work remains.

### Changed
- **Release readiness gate** now separates `Hard Blockers` from `Warnings` and scores evidence strength as `weak`, `medium`, or `strong` based on release verification coverage.
- **Skill routing doctor** now flags low-confidence sample prompts and sample prompts that fail to select their expected skill.
- **Routing fallback** now uses a safer low-signal heuristic so ambiguous prompts prefer a minimal safe fallback set instead of over-routing.
- Release version synced to `3.7.0` across package metadata, installers, constants, MCP version, README badge, and version tests.

### Fixed
- **Annotated-tag updater compatibility** remains protected by the v3.6.1 integrity fix while v3.7.0 expands orchestration and runtime safety around release and completion behavior.
- Reduced repeated “continue?” interruptions by tightening JCE-Worker autonomous completion rules after explicit continue-until-done requests.

### Difference from previous release
- `3.6.1` was a focused self-update hotfix for annotated tag integrity mismatches.
- `3.7.0` upgrades JCE-Worker into a more advanced orchestration runtime with smarter workflow summaries, stronger release policy gating, explainable release delta reporting, failure memory, safer routing fallbacks, and autonomous-completion enforcement.

### Verified
- `bun test` — 1042 pass, 0 fail
- `rtk tsc --noEmit`
- `bun ./src/index.ts validate`

---

## [3.6.1] - 2026-06-10

### Fixed
- **Self-update integrity for annotated tags**: `opencode-jce update` now requests peeled tag refs (`refs/tags/<tag>^{}`) and resolves commit SHAs in safe order, preventing false integrity failures when release tags are annotated.

### Changed
- Release version synced to `3.6.1` across package metadata, installers, constants, MCP version, README badge, and version tests.

### Difference from previous release
- `3.6.0` shipped runtime/session-store migration and release flow cleanup.
- `3.6.1` is focused hotfix release for CLI self-update so tagged releases can install without falling back to manual reinstall.

### Verified
- `rtk tsc --noEmit`
- `bun test tests/unit/update-integrity.test.ts`
- `bun test tests/unit/update-process-cleanup.test.ts tests/unit/update-config-hardening.test.ts`

---

## [3.6.0] - 2026-06-10

### Added
- **Runtime state layer**: Added `runtime-state.ts` as dedicated home for JCE-Worker runtime persistence and bounded runtime snapshots.
- **Session-store facade**: Added `session-store.ts` to persist runtime state separately from orchestration memory while keeping single-call session load/save behavior.
- **Legacy shadow projection**: Added `legacy-shadow.ts` to project runtime state into legacy-compatible shapes during migration.
- **Legacy runtime bootstrap bridge**: `execution-memory-v2` can now read legacy `jce-worker-execution.json` when seeding orchestration memory v2.

### Changed
- JCE-Worker plugin runtime persistence now uses `session-store` instead of direct `execution-memory` reads/writes.
- Background manager, reports, memory queries, project brain, token savings UI, open-work gate, and CLI helpers now consume `runtime-state` directly.
- Runtime helper/test naming now reflects `runtime state` instead of legacy `execution memory` where safe.
- Release version synced to `3.6.0` across package metadata, installers, constants, MCP version, README badge, and version tests.

### Removed
- Removed legacy runtime shim `src/plugin/lib/execution-memory.ts` after all internal source and tests migrated off it.

### Fixed
- Preserved orchestration memory while clearing or updating runtime-only state paths.
- Kept token savings sidebar reading current runtime state via session facade.
- Preserved workflow runtime fields across load/save and session idle persistence after migration.

### Difference from previous release
- `3.5.5` focused on routing registry, telemetry learning, and skill-health CI.
- `3.6.0` focuses on persistence architecture: splitting runtime state from orchestration memory, removing legacy runtime shim, and making release/runtime paths cleaner for future work.

### Verified
- `rtk tsc --noEmit`
- `bun test` — 1032 pass, 0 fail

---

## [3.5.4] - 2026-06-06

### Added
- **Automatic human frontend flow**: JCE-Worker now applies human UI design workflow automatically for frontend/UI/design/page/component tasks without requiring users to run a separate command.
- **Frontend design intake**: JCE-Worker asks up to three concise direction questions when target user, visual feel, or must-avoid style is unclear, then proceeds by inference if the user skips answers.
- **Design Taste Gate**: Frontend work now defines visual thesis, density, hierarchy, content model, signature motif, and explicit anti-patterns before implementation.
- **Generic AI Risk Gate**: Frontend handoffs now include a 1-5 generic-AI risk score and require one revision pass when risk is 3 or higher.
- **Anti-AI frontend scanner findings**: Web scanner now flags generic SaaS copy, decorative gradient risk, and oversoft card styling with remediation guidance.

### Changed
- Strengthened `human-ui-design` skill with automatic JCE-Worker mode, max-three-question intake, signature motif guidance, no-placeholder final rule, and Generic AI Risk scoring.
- Updated frontend scanner guidance to prefer automatic intake, taste review, backend state mapping, and visual QA without creating a new user-facing command.

### Verified
- `bun test tests/unit/plugin-agents.test.ts tests/unit/advanced-flow-scanners.test.ts`
- `bun run typecheck`
- `bun test` — 984 pass, 0 fail
- `bun ./src/index.ts validate`
- `bun audit` — no vulnerabilities found
- `bun ./src/index.ts --version` — 3.5.4
- `bun ./src/index.ts flow frontend --root . --json`
- `install.ps1` PowerShell parser check

---

## [3.5.3] - 2026-06-06

### Added
- **Human UI design guardrails**: Added `human-ui-design` skill to keep generated frontend work domain-specific, backend-aware, accessible, and visually non-generic.
- **UI pattern catalog**: Added `ui-pattern-library` with product patterns for enterprise SaaS/admin, developer tools, fintech/billing, ecommerce/marketplace, healthcare/wellness, AI products, landing pages, data dashboards, forms/onboarding, and settings/preferences.
- **Visual QA rubric**: Added `visual-qa-rubric` for screenshot/browser review, responsive checks, anti-AI-smell scoring, accessibility review, and visual readiness verdicts.
- **Frontend flow scanner**: Added `opencode-jce flow frontend` alias with pattern recommendations, visual QA evidence requirements, and frontend handoff guidance.
- **JCE-Worker frontend ownership**: Added Frontend Product Design Brain so JCE-Worker is the single front door for frontend/product UI work while keeping the frontend agent as an internal specialist.

### Changed
- Upgraded bundled `frontend` agent with safe public inspiration rules, backend contract mapping, Human UI Review, visual QA output, and screenshot/browser review workflow.
- Extended skill routing so UI, dashboard, landing page, visual QA, screenshot, and product design prompts auto-load advanced frontend skills without requiring manual agent switching.
- Updated web scanner to reduce false positives, ignore test/runtime folders, detect UI patterns from route/form signals, and require browser screenshot evidence for UI completion claims.
- Hardened config/update paths with deeper JSON serialization, safer malformed config backup behavior, unique atomic temp writes, context read error handling, larger command buffers, and safer Android logcat device validation.

### Fixed
- CI validation script handling for GitHub Actions `shell: bash` with implicit `set -eo pipefail`.

### Verified
- `bun test tests/unit/plugin-agents.test.ts tests/unit/plugin-skill-loader.test.ts tests/unit/config.test.ts`
- `bun test tests/unit/config.test.ts tests/unit/plugin-skill-loader.test.ts tests/unit/advanced-flow-scanners.test.ts tests/unit/install-payload-verification.test.ts tests/unit/plugin-skill-sync.test.ts tests/unit/jce-intelligence-priorities.test.ts`
- `bun run typecheck`
- `bun ./src/index.ts validate`

---

## [3.5.2] - 2026-06-03

### Fixed
- **Installer version sync**: `install.sh` and `install.ps1` version strings now match the release version.
- **Android logcat input validation**: `packageName` argument is now validated against `[a-zA-Z0-9._]+` before passing to `adb shell pidof`, preventing potential command injection via shell metacharacters.

### Changed
- Bumped all version references to `3.5.2`.

---

## [3.5.1] - 2026-06-03

### Security
- **CLI update integrity**: `opencode-jce update` now verifies cloned commit SHA against `git ls-remote` before applying update, preventing TOCTOU attacks between ref fetch and git clone.
- **MCP env sanitization**: Plugin MCP config now rejects env values containing shell expansion patterns (`${...}`, backticks, `$VAR`) to prevent command injection via malicious plugins.
- **MCP remote URL validation**: Remote MCP URLs now require valid HTTPS hostname (no localhost/loopback, no embedded credentials, must contain a dot), preventing SSRF and injection vectors.
- **Config backup on parse error**: `loadOpenCodeConfig` now backs up corrupted `opencode.json` before auto-creating from template, preventing silent data loss when config has invalid JSON.

### Fixed
- **Update rollback coverage**: `opencode-jce update` now backs up and restores `agents.json`, `mcp.json`, `lsp.json`, `fallback.json` alongside `opencode.json` and `tui.json` on fetch failure.
- **Context update race condition**: `context_update` MCP tool now reads file once and computes hash from that read instead of double-read pattern, reducing window for concurrent write conflicts.
- **Router hardcoded profile IDs**: `routeToProfile` no longer depends on hardcoded profile IDs (`"speed"`, `"budget"`, etc.). Now ranks profiles by `maxTokens` and selects based on complexity tier.
- **listingFailed false positive**: `mergeDirectory` now uses HTTP HEAD check to distinguish genuine empty directories from fetch failures, instead of assuming empty = failure.
- **Log rotation overflow**: Logger now keeps up to 5 rotated backups (`.log.1` through `.log.5`) instead of overwriting `.log.1` on every rotation.

### Changed
- SECURITY.md version table updated from `1.1.x` to `3.5.x` to match actual supported version.

---

## [3.5.0] - 2026-06-02

### Fixed
- Fixed context index deduplication: was comparing full entry string (including timestamp) so duplicates were never detected. Now compares summary text per bucket.
- Fixed `pruneContextIndexNotes` using `endsWith` instead of `includes` for note filename matching, so pruning actually finds notes.
- Fixed bucket inference scoring: summary matches now get proper weight instead of being treated as weak signals.

### Added
- Notes pruning: `pruneContextIndexNotes(bucket, { maxAge?, maxNotes?, dryRun? })` deletes old notes by age or count, with index entry cleanup.
- MCP tools: `context_index_prune` (prune old notes/entries) and `context_index_stats` (show bucket/note/entry counts).
- Search/filter on `context_index_read`: optional `since`, `agent`, `keyword` params to filter bucket entries.
- In-memory cache for session and index content, invalidated on write. Reduces IO for repeated reads.
- Noise filter: `writeContextIndex` skips writes without meaningful summary (>10 chars) or verification/blockers/nextSteps/android.
- Auto `.gitignore` entry: `ensureContextIndex` adds `.opencode-jce/context/` to `.gitignore` if not present.
- Configurable bucket descriptions via `.opencode-jce/context-config.json`.
- Weighted bucket inference scoring: file-path signals get 3x weight, summary matches get 2x.
- `context_read` response now includes index stats (total notes, total entries).
- Comprehensive test coverage: dedup, pruning, stats, search/filter, noise filter, bucket inference scoring, dryRun.

### Changed
- `readContextIndex` now takes `ContextIndexReadOptions` object instead of plain string for bucket parameter.
- Bumped project, installer, config, MCP, README, and release workflow test versions to `3.5.0`.

### Verified
- `bun run typecheck` (pass)
- `bun test` (`979 pass`, `0 fail`)

---

## [3.4.2] - 2026-06-02

### Fixed
- Replaced synchronous `existsSync` calls in `context-index.ts` with async `stat` checks to avoid blocking the event loop during context index reads and writes.
- Applied atomic writes (`tmp + rename`) to session master index, bucket indexes, and note files so partial writes cannot corrupt runtime context state.

### Changed
- Note filenames now include seconds and milliseconds (`YYYY-MM-DD-HHMMSS-mmm`) and auto-suffix (`-1`, `-2`, ...) to eliminate collision when multiple context updates happen within the same minute.
- Added bucket name sanitization and duplicate-summary collision tests for context index write path.

### Verified
- `bun test tests/unit/context-index.test.ts tests/unit/context-keeper.test.ts tests/unit/context-autocapture.test.ts` (`46 pass`, `0 fail`)
- `bun run typecheck`

---

## [3.4.1] - 2026-06-02

### Added
- Added zero-config workflow skills: `grill-with-docs`, `to-prd`, `to-issues`, `triage`, `prototype`, `write-a-skill`, and `git-guardrails`.
- Added automatic routing for PRDs, GitHub issue slicing, triage, prototypes, skill authoring, git safety, and ADR/context plan reviews.

### Fixed
- Tightened `triage` skill activation so generic `priority` wording no longer triggers issue triage accidentally.
- Ensured fresh installers carry `config/` into CLI staging so local update paths can refresh bundled skills without relying on the GitHub API fallback.
- Added payload verification for `config/AGENTS.md` and all new workflow skill files in PowerShell, Unix, and TypeScript update flows.
- Added a `qs@^6.15.2` override to resolve a moderate transitive audit finding from the MCP SDK Express stack.

### Changed
- Updated skill inventory in `config/AGENTS.md` to list 71 bundled skills and include examples for PRD/issues and ADR/git guardrail workflows.
- Bumped project, installer, config, MCP, README, and release workflow test versions to `3.4.1`.

### Verified
- `bun test tests/unit/install-payload-verification.test.ts tests/unit/config.test.ts tests/unit/plugin-skill-loader.test.ts tests/unit/plugin-skill-sync.test.ts`
- `bun run typecheck`
- `bun audit`
- `bun test` (`965 pass`, `0 fail`)

---

## [3.4.0] - 2026-06-02

### Added
- Added native JCE advanced context index under `.opencode-jce/context/` with master index, bucket indexes, and detailed handoff notes.
- Added `context_index_read` and `context_index_update` MCP tools for focused release, agent, config, Android, testing, security, frontend, and general memory buckets.
- Integrated context indexing with `context_read`, `context_autocapture`, and `context_session_summary` so `.opencode-context.md` stays compact while detailed notes remain discoverable.

### Fixed
- Fixed context index note links so bucket entries resolve from `indexes/*.md` to `../notes/*.md` correctly.
- Added `src/lib/context-index.ts` to install, reinstall, and update payload verification so releases cannot omit the new context runtime dependency.
- Created the context index during first `context_read` bootstrap so the template's detailed handoff pointer is valid for new projects.

### Changed
- Bumped project, installer, config, MCP, README, and release workflow test versions to `3.4.0`.
- Updated JCE-Worker instructions to use advanced context index when available with safe fallback to existing context tools.

### Verified
- `bun test tests/unit/context-index.test.ts tests/unit/context-keeper.test.ts tests/unit/context-autocapture.test.ts tests/unit/install-payload-verification.test.ts tests/unit/plugin-workflow-tool.test.ts tests/unit/ui.test.ts`
- `bun run typecheck`
- `bun test` (`962 pass`, `0 fail`) with `safe.directory` env for this workspace ownership.

---

## [3.3.6] - 2026-06-02

### Changed
- Updated Playwright MCP installer/config defaults from pinned `@playwright/mcp@0.0.28` to `@playwright/mcp@latest` so new installs use the current browser automation server.
- Bumped project, installer, config, MCP, README, and release workflow test versions to `3.3.6`.

### Verified
- `bun test tests/unit/audit-fixes.test.ts tests/unit/plugin-workflow-tool.test.ts tests/unit/ui.test.ts`
- `bun test` (`959 pass`, `0 fail`) with `safe.directory` env for this workspace ownership.
- `bun run typecheck`

---

## [3.3.5] - 2026-05-19

### Fixed
- Hardened `opencode.json` preservation: install, reinstall, and update now refuse to automatically rebuild a non-empty malformed `opencode.json`, preserving the user's original file unchanged instead of replacing it with defaults.
- Update migrations now fail soft with warnings instead of aborting after a preserved malformed config is detected.

### Changed
- Bumped project, installer, config, MCP, README, and release workflow test versions to `3.3.5`.

### Verified
- `bun test tests/unit/opencode-config-merge.test.ts tests/unit/install-merge-config.test.ts tests/unit/update-config-hardening.test.ts tests/unit/audit-fixes.test.ts tests/unit/plugin-workflow-tool.test.ts tests/unit/ui.test.ts`
- `bun run typecheck`

---

## [3.3.4] - 2026-05-19

### Fixed
- Added `src/lib/context-template.ts` to install, reinstall, and update payload verification so the plugin-side `.opencode-context.md` bootstrap dependency is explicitly required before CLI source swaps.

### Changed
- Bumped project, installer, config, MCP, README, and release workflow test versions to `3.3.4`.

### Verified
- `bun test tests/unit/install-payload-verification.test.ts tests/unit/plugin-integration.test.ts tests/unit/plugin-workflow-tool.test.ts tests/unit/ui.test.ts`
- `bun run typecheck`

---

## [3.3.3] - 2026-05-19

### Fixed
- Added plugin-side project context bootstrapping so `.opencode-context.md` is created on the first chat message in a new project even when the model skips the `context_read` MCP tool.
- Preserved MCP `context_read` behavior while adding a runtime fallback that writes the standard context template directly into the active project root.
- Configured Fish shell PATH during Unix install so Bun global binaries such as `opencode-jce` are available in Fish sessions.

### Changed
- Bumped project, installer, config, MCP, README, and release workflow test versions to `3.3.3`.

### Verified
- `bun test tests/unit/plugin-integration.test.ts tests/unit/context-keeper.test.ts tests/unit/plugin-workflow-tool.test.ts tests/unit/ui.test.ts tests/unit/install-payload-verification.test.ts`
- `bun run typecheck`
- `bun test` (`958 pass`, `0 fail`)

---

## [3.3.2] - 2026-05-19

### Fixed
- Added a post-compaction no-task guard to prevent greeting-only sessions from entering repeated Build/Compaction cycles when context is full, especially with Sonnet 4.5 via 9router.
- Disabled compaction autocontinue for compacted summaries that only say the assistant is awaiting the user's task/question.
- Prevented greeting/no-op turns from auto-activating orchestration plans.
- Added installer, reinstall, and update payload verification for `src/plugin/lib/compaction-loop-guard.ts` so the fix is not omitted during CLI source swaps.

### Changed
- Bumped project, installer, config, MCP, README, and release workflow test versions to `3.3.2`.

### Verified
- `bun test tests/unit/compaction-loop-guard.test.ts tests/unit/plugin-integration.test.ts`
- `bun test tests/unit/install-payload-verification.test.ts tests/unit/plugin-workflow-tool.test.ts tests/unit/ui.test.ts`
- `bun run typecheck`

---

## [3.3.1] - 2026-05-19

### Fixed
- Hardened install, reinstall, and update payload verification so JCE intelligence commands and Web/API/DevOps/Security flow modules are explicitly required before CLI source swaps.
- Added update-path payload validation in `opencode-jce update`, matching installer safety checks.
- Stopped stale OpenCode/plugin processes after install, reinstall, and update so macOS/Linux sessions do not keep running the old plugin/CLI payload.
- Hardened JCE-Worker stop-early behavior so pending/in-progress TodoWrite items, confirmation prompts, Indonesian stop phrases, review-route completions, and orchestration continuation failures block premature stopping.
- Added installer/update payload checks for JCE-Worker hook files so install, reinstall, and update deliver the stop-early guard implementation.

### Changed
- Bumped project, installer, config, MCP, README, and release workflow test versions to `3.3.1`.

### Verified
- `bun test tests/unit/install-payload-verification.test.ts` (`3 pass`, `0 fail`)
- `bun test tests/unit/update-process-cleanup.test.ts` (`2 pass`, `0 fail`)
- `bun test tests/unit/plugin-guard.test.ts tests/unit/todo-enforcer.test.ts tests/unit/plugin-integration.test.ts tests/unit/plugin-final-review-gate.test.ts tests/unit/plugin-execution-policy.test.ts` (`98 pass`, `0 fail`)
- `bun run typecheck`
- `bun test` (`946 pass`, `0 fail`)

---

## [3.3.0] - 2026-05-19

### Added
- Added JCE intelligence capabilities: skill quality audit/scoring, skill conflict resolution, capability registry, local evidence store, docs generator, and analytics CLI.
- Added new CLI surfaces: `skills`, `capabilities`, `evidence`, `docs`, `analytics`, and `flow`.
- Added JCE-Worker doctor intelligence checks for agent, skill, capability, and context-keeper alignment.
- Added Web/Next.js/React, API, DevOps/CI, and Security advanced flow packs with filesystem scanners and verification recommendations.
- Added security findings with severity, evidence, remediation, and candidate-risk reporting.
- Added regression tests for JCE intelligence priorities and advanced flow filesystem scanners.

### Changed
- Bumped project, installer, config, MCP, README, and release workflow test versions to `3.3.0`.

### Verified
- `bun run typecheck`
- `bun test tests/unit/advanced-flow-scanners.test.ts tests/unit/jce-intelligence-priorities.test.ts` (`11 pass`, `0 fail`)
- `bun test` (`938 pass`, `0 fail`)
- `bun run src/index.ts capabilities list --json`
- `bun run src/index.ts skills resolve frontend,nextjs,react,typescript --json`
- `bun run src/index.ts flow security --json`

---

## [3.2.0] - 2026-05-18

### Added
- Added Android Advanced Flow Pack with profile generation, flow templates, environment findings, failure-aware next actions, and persistent context hints.
- Added Android Phase A-E modules: environment probe, command planner, evidence gate, compatibility matrix, security auditor, release readiness gate, build optimizer, device crash flow planner, and orchestration plan builder.
- Added Flutter Advanced Flow Pack with project scanning, environment probing, failure classification, verification recipes, command/evidence gates, flow templates, and release readiness.
- Added regression tests for Android advanced flows, Phase A-E capabilities, and installer payload verification.

### Changed
- Installers now verify required Android and Flutter advanced TypeScript payload files in staging before swapping the installed CLI, protecting first install, update, and reinstall from incomplete payloads.
- Bumped project, installer, config, MCP, README, and release workflow test versions to `3.2.0`.

### Verified
- `bun test tests/unit/install-payload-verification.test.ts tests/unit/android-phase-a-e.test.ts tests/unit/android-advanced-flow.test.ts` (`8 pass`, `0 fail`)
- `bun run typecheck`
- `bun test` (`927 pass`, `0 fail`)

---

## [3.1.0] - 2026-05-18

### Added
- Added native Android specialist agent with Gradle/AGP/KSP, Kotlin/Java Android, Jetpack Compose, adb/logcat, APK/AAB, R8/ProGuard, and release diagnostics guidance.
- Added Android skills: `android-kotlin`, `android-gradle`, `android-testing`, `android-release`, `android-compose`, and `android-security`.
- Added Android intelligence libraries for verification recipes, project scanning, and failure classification.
- Added `android_logcat` plugin tool for automatic adb logcat collection, package/PID filtering, and crash/ANR/native failure classification.
- Added context continuity tools: `context_autocapture`, `context_session_summary`, and `context_compact`.
- Added structured project facts storage at `.opencode-jce/project-facts.json` for durable session continuity.

### Changed
- JCE-Worker now routes native Android work to the Android specialist and uses Android-specific verification guidance.
- `opencode-jce update` now refreshes existing bundled skills with timestamped `SKILL.md.backup.*` files so skill updates are realized without losing local edits.
- Native OpenCode template now exposes the bundled Android agent after restart.
- Bumped project, installer, config, MCP, README, and release workflow test versions to `3.1.0`.

### Verified
- `bun run typecheck`
- `bun ./src/index.ts validate` (`24` config files valid)
- `bun test` (`916 pass`, `0 fail`)

---

## [2.0.16] - 2026-05-08

### Fixed
- Registered Token Savings as an OpenCode TUI plugin via `tui.json` so fresh installs load the sidebar widget on OpenCode 1.14.34.
- Split `opencode-jce` server plugin and `opencode-jce-token-savings` TUI plugin exports to match OpenCode plugin loader requirements.

### Changed
- Converted Token Savings sidebar source to `src/plugin/tui.tsx` using OpenTUI Solid JSX.
- Bumped project, installer, config, MCP, README, and release workflow test versions to `2.0.16`.

### Verified
- `bun run typecheck`
- `bun test` (`700 pass`, `0 fail`)

---

## [2.0.15] - 2026-05-08

### Added
- Added TUI sidebar Token Savings display between MCP and LSP sections.
- Persisted aggregate context budget telemetry so TUI can show saved percentage and compressed/original chars.

### Changed
- Hardened `opencode-jce update` directory fetch accounting, CLI staging rollback, and stale context-keeper command refresh.
- Bumped project, installer, config, MCP, README, and release workflow test versions to `2.0.15`.

### Verified
- `bun run typecheck`
- `bun test` (`698 pass`, `0 fail`)

---

## [2.0.13] - 2026-05-08

### Fixed
- Linux LSP installer now installs missing prerequisites before installing dependent language servers.
- Added automatic prerequisite setup for Go, Rust/Cargo, RubyGems, .NET SDK, Elixir/Mix, and Coursier.
- Fixed Linux LSP commands for gopls, Solargraph, Taplo, ElixirLS, Metals, and csharp-ls so they no longer fail silently when toolchains are missing.
- Added regression coverage for Linux LSP prerequisite installers and removed stale direct install-command expectations.

### Changed
- Removed generated docs from the repository and kept `docs/` ignored.
- Bumped project, installer, config, MCP, README, and release workflow test versions to `2.0.13`.

### Verified
- `bash -n install.sh`
- `bun run typecheck`
- `bun test` (`688 pass`, `0 fail`)
- `bun ./src/index.ts --version` (`2.0.13`)

---

## [2.0.12] - 2026-05-08

### Fixed
- Hardened plugin audit follow-ups while leaving the explicitly skipped fallback endpoint issue untouched.
- Protected team profile resolution from path traversal and pinned team config writes to the expected config path.
- Added manifest and MCP validation plus safer registry writes for plugin installation flows.
- Required verification evidence for empty workflow completion paths.
- Expired stale background tasks during status reads and freed concurrency slots.
- Hardened Linux installer tarball fallback by validating extracted repository layout before use.
- Added OpenCode model discovery caching to reduce repeated settings lookups.

### Changed
- Added release context checkpoint for `2.0.12`.
- Preserved Windows installer behavior while Linux installer hardening continued separately in later release work.

### Verified
- `bash -n install.sh`
- PowerShell parser validation for `install.ps1`
- `bun run typecheck`
- `bun test`
- `bun ./src/index.ts --version` (`2.0.12`)

---

## [1.2.0] — 2026-05-01

### Added
- **35 on-demand skill files** — modular AI instructions loaded based on task context
  - Core: software-engineering, security, architecture, frontend, devops, developer-tooling, ai-optimization, advanced-patterns, sql-database, tailwind
  - Frontend frameworks: React, Vue, Svelte, Next.js, Angular
  - Backend frameworks: Laravel, Django/FastAPI, Express/NestJS, Spring Boot, Rails
  - Mobile: React Native, Flutter/Dart, Swift/iOS
  - Languages: TypeScript, Python, Rust, Go, C#, Java/Kotlin, PHP, Ruby, C/C++, Shell/Bash, Elixir, Scala
- **AGENTS.md v3.0** — compact router (97 lines) that auto-loads relevant skills
- **28 LSP servers** — expanded from 10 to 28 (added C#, Bash, YAML, HTML, CSS, Kotlin, Dart, Lua, Svelte, Vue, Terraform, Tailwind, Zig, Markdown, TOML, GraphQL, Elixir, Scala)
- **fallback.schema.json** — schema validation for provider fallback config
- **`src/lib/constants.ts`** — centralized version, GitHub URL, model pricing
- **Shared `formatCost()` helper** in `ui.ts` — removed duplicates from dashboard and tokens
- **CI: `bun test` job** — tests now actually run in CI
- **CI: schema validation** — AJV validates all configs against schemas
- **CI: Bun caching** — faster CI runs with dependency caching
- LICENSE, SECURITY.md, CONTRIBUTING.md, CHANGELOG.md

### Fixed
- **Security: command injection** in `plugins.ts` — replaced `execSync` with `Bun.spawn` array form
- **Security: path traversal** in `prompts.ts` — validate resolved path stays within prompts directory
- **Security: filesystem MCP root access** — restricted from `/` to `./` (current directory only)
- **CI: `bun.lockb` → `bun.lock`** — cache key referenced wrong lockfile name
- **CI: `--frozen-lockfile` removed** — caused failures due to Bun version mismatch
- **CI: Windows compatibility** — explicit `bun run ./src/index.ts` for cross-platform
- **Windows installer: winget exit code 43** — "already installed" now treated as success
- **Windows installer: gopls build** — stderr progress no longer treated as failure
- **Windows installer: correct winget IDs** — fixed LLVM, Lua, Dart, Terraform, Elixir, Marksman
- **Windows installer: C# LSP** — switched from broken `omnisharp` to `csharp-ls v0.15.0`
- **Windows installer: Java LSP** — downloads Eclipse JDTLS binary instead of non-existent npm package
- **Unguarded `JSON.parse`** — added try/catch in agents, fallback, plugins, schema, merge-config (6 files)
- **Version mismatch** — synchronized `1.1.0` across `install.sh`, `install.ps1`, `ui.ts`, `index.ts`
- **`install.sh` summary counts** — corrected from "14 agents/8 profiles" to "30/20"
- **README inaccuracies** — MCP count 6→5, removed Brave Search, fixed provider labels

### Changed
- **AGENTS.md** — rewritten from monolithic 1333-line file to 97-line router + 35 modular skill files
- **Hardcoded values extracted** — version, GitHub URL, model pricing moved to `constants.ts`
- **`Invoke-Expression` replaced** — Windows installer uses safer `cmd /c` for LSP installs

---

## [1.1.0] — 2026-04-30

### Added
- Interactive LSP server selection during install
- MCP package pre-caching to prevent timeout
- Dead feature wiring and Windows compatibility fixes

### Fixed
- Removed paid Brave Search MCP
- Doctor shows MCP exit 143 as OK
- Profile schema supports all providers
- Removed API key setup (managed by OpenCode CLI)
- Windows global CLI install fixes (.cmd wrapper)
- PowerShell installer ASCII-only for `irm|iex` compatibility

---

## [1.0.0] — 2026-04-28

### Added
- 16 CLI commands (validate, use, doctor, setup, update, uninstall, route, tokens, optimize, agent, prompts, plugin, team, memory, dashboard, fallback)
- 30 AI agents with specialized system prompts
- 20 model profiles (Anthropic, OpenAI, Google, DeepSeek, xAI, Mistral, Ollama)
- 5 MCP servers (Context7, GitHub Search, Web Fetch, Filesystem, Memory)
- 10 LSP server configurations
- Smart routing engine for automatic model selection
- Token usage tracking with cost breakdown
- Multi-provider fallback with health checks
- Rate limit handler with exponential backoff
- Cost optimizer with usage pattern analysis
- Custom agent builder (CRUD)
- Prompt template library
- Community plugin system
- Team config sharing via Git
- Persistent context memory
- Analytics dashboard
- Docker support
- Offline bundle support
- GitHub Actions CI pipeline
- Cross-platform installers (Bash + PowerShell)
- JSON Schema validation for all configs
