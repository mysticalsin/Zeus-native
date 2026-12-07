# Zeus Native Browser Agent Enhancements (v2)

## Clean-room provenance and license boundary

This document specifies Zeus's native Browser Agent v2 capability pack, inspired at the
high-level product feature checklist level by public browser-agent workflows (including the
public feature overview of `webbrain-one/webbrain`).

**Strict license rule**: `webbrain-one/webbrain` is licensed under **GNU GPL-3.0-or-later**.
Per Zeus's repository license policy:

- Zero repositories, source files, prompts, schemas, extensions, assets, or binaries from
  `webbrain-one/webbrain` were cloned, read, copied, ported, or vendored into `Zeus-native`.
- Every Swift, TypeScript, test, and QA file in this feature pack is 100% original native
  Zeus code built directly on Zeus's existing `BrowserAgentLoop`, `BrowserAgentRunner`,
  `ChromeBridge`, MV3 Chrome extension, `SettingsStore`, `ZeusCLI`, and `ZeusControlMCP`.

## Capabilities delivered natively in Zeus

| Capability | Native Zeus Implementation | Safety & Opt-In Contract |
| --- | --- | --- |
| **Ask / Act / Dev modes & slash directives** | `BrowserAgentMode`, `BrowserAgentModeSetting` (`Auto`, `Ask (read-only)`, `Act`, `Dev`), `BrowserAgentDirective` (`/ask`, `/act`, `/dev`, `/plan`), `FeatureSettings.browserAgentMode()` | Enforced in Swift code inside `BrowserAgentLoop.run` before action mapping or execution. `.ask` blocks all mutating ops (`click`, `type`, `select`, `open`, `back`, `forward`, `inspect`). |
| **Plan before Act & pinned plan context** | `BrowserAgentPlan`, `BrowserAgentPrompt.planPrompt`, `BrowserAgentLoop.planBeforeAct`, `FeatureSettings.browserAgentPlanBeforeAct()` | When enabled (or `/plan` / `--plan`), drafts a bounded 1–8 step plan and requires explicit Notch approval before any mutation; approved plan stays pinned in every subsequent step prompt. |
| **Smart context compaction** | `BrowserAgentContextCompactor.summarize(earlier:maxChars:)` | Keeps the last 3 steps verbatim while compacting older steps into a bounded rolling summary of visited pages and outcomes so long runs stay within fast-tier prompt budgets. |
| **Continue after step limit** | `BrowserAgentContinuation`, `BrowserAgentLoop.resume(from:additionalSteps:)`, `BrowserAgentRunner.continueLastRun` & voice `handleContinue(transcript:)`, CLI `--continue`, MCP `continue_run` | Preserves goal, mode, approved plan, and history when a run hits `.stepLimit`, resuming seamlessly up to a hard 150-step ceiling. |
| **Dev-mode read-only page inspection** | `BrowserAgentOp.inspect(topic:)`, `BrowserAgentAction.inspect(topic:)`, Chrome extension `page.inspect` (`inspectPage` in `extension/src/page.ts` + `sw.ts`) | Only parsed and allowed in `.dev` mode. Runs in Chrome's isolated world, refuses incognito and non-scriptable pages, caps output size, and **never** reads `.value` from inputs or password/card fields. |
| **Value-free reusable workflows** | `BrowserAgentWorkflow`, `BrowserAgentWorkflowStore` | Scrubs all typed text into `{{input_N}}` placeholders, strips query strings and URL credentials, blocks secrets/cards/IBANs/emails/phones via `SensitiveInfoScanner` and `BrowserAgentSafety`, stores atomically with `0600` permissions (cap 64), and supports CLI `--workflow` / `--save-workflow` and Settings save/clear actions. |
| **Opt-in scheduled page watches** | `BrowserPageWatch`, `BrowserPageWatchStore`, `BrowserPageWatchController`, `FeatureSettings.browserAgentWatchesEnabled()` | **OFF by default** (`browserAgent.watchesEnabled = false`), listed in `SettingsStore.neverEnabledByImport`, zero launch-time timers or network traffic. Validates `https://`-only public URLs (rejects `http://`, credentials, localhost, private IP ranges), uses ephemeral `URLSession` without cookies/redirects, caps bodies at 256 KB, posts Notch alerts on match, and stops cleanly on app termination. |

## Verification & Proof Bindings

- **ZeusCore tests**: `Tests/ZeusCoreTests/BrowserAgentCapabilitiesTests.swift` plus unchanged
  `BrowserAgentLoopTests.swift`, `BrowserCommandTests.swift`, `BrowserUseTests.swift`,
  `ZeusCLITests.swift`, and `GeminiPocketJarvisTests.swift`.
- **ZeusApp tests**: `Tests/ZeusAppTests/BrowserAgentV2GuardsTests.swift` registered in
  `qa/feature-map.json` as `native-BrowserAgentV2GuardsTests` under `F13.browser-agent-v2-guards`.
- **Chrome extension tests**: `extension/tests/browser-target.test.mjs` covering `page.inspect`
  across all 5 topics (`structure`, `forms`, `tables`, `links`, `diagnostics`), zero input-value
  leakage, and incognito/stale-target rejection.
- **Closed-loop QA guards**: `qa/closed-loop/tests/test_browser_agent_v2.py` verifying zero GPL
  imports/references, settings catalog/consumer consistency, and opt-in import protections.
