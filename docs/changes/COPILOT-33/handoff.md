# COPILOT-33: Handoff

ID: COPILOT-33-handoff · Branch: `feat/copilot-33-hint-latency` (from `main` `7bfe82d`, COPILOT-32 merged via PR #13) ·
Status: **P-06 done (full checks PASS on `b7084d7`, review fixed, signed app on the Desktop); waiting for owner H-03 call** — history below

## Identity
- Base: `main` `7bfe82d`. Intent + handoff commit: see `git log`.
- Tree clean at the start; no draft code.

## Goal and scope
`intent.md`. Owner picked «Задержка подсказки» on 2026-12-08 out of four candidates (hint latency, UI redesign,
AC-02 eval alone, bank cards from the call review). Key constraints:
- Measure per stage first, then cut waits; every change judged by p50/p90 numbers from the unified log.
- No quality loss: question-check verdicts, COPILOT-32 auto-answer, recognition accuracy unchanged.
- TPM headroom on `openai/gpt-oss-120b` (429 seen in call PID 14337); spare model `groqBackup` already exists.
- AC-02/AC-12 Groq eval of COPILOT-32 folded in, run when the owner provides `GROQ_API_KEY`.

## Done
- Candidates offered to the owner; owner chose hint latency.
- Branch created; `intent.md` and this handoff written; `CLAUDE.md` and `.relay/handoff.md` point at COPILOT-33.

## Verified
- Documents only — `swift build` / `swift test` NOT RUN (no code changed).

## Open
- The ~1.4 s Whisper wait before every hint is a backlog note, not measured on current `main`.
- Whether `groqBackup` took over on the 429s of PID 14337 and what each 429 cost in ms.
- Unmerged `claude/copilot-32-local-gate-bench-cc1b57` may hold local-check latency numbers.

## Executor decisions
- Branch name `feat/copilot-33-hint-latency`.
- AC-02/AC-12 eval kept as a side item, not a separate task (it needs only the owner's key and one command).

## Spec and plan (2026-12-08)
- `spec.md`: current path read from code (turn_end → Whisper redecode, budget 2 s / 6 s precise → Groq check →
  hint; redecode and check never overlap). R-01…R-03 measurement (`hint_timing` line, `copilot-eval latency`,
  baseline on PIDs 14337/22089), R-04 parallel check on provisional text, R-05 early hint on `question`, R-06 redecode
  skip (riskiest, bench-gated), R-07 429 → `groqBackup` without wait + short glue keeps the hint, R-08/R-09 quality
  guard + AC-02/AC-12 eval; AC-01…AC-06.
- `plan.md`: H-01 → P-01 timing + report → P-02 baseline → H-02 (owner picks cuts from numbers) → P-03 R-04/R-05 →
  P-04 R-07 → P-05 R-06 (optional) → P-06 checks + review → H-03 owner call.
- Defaults for H-01: target −400 ms median speech end → first token; re-check if > 2 words differ; short glue ≤ 2
  words; no new UI.
- Checks: documents only — NOT RUN.

## P-01 — stage timing (R-01, R-02; AC-01, AC-02)

| Step | Done | Commit | Checks | Next |
|---|---|---|---|---|
| P-01a | Failing tests `Tests/CopilotCoreTests/HintTimingTests.swift` (stage sum, clamping, paths, log line, hint-only; report on `evals/latency/fixture.log`, legacy logs; gate stamps) + synthetic fixture | `3986055` | `swift build --build-tests` **FAIL** (compile: no `HintTiming`, `LatencyReport`, `Turn.checkedAt`) — expected red | P-01b |
| P-01b | `CopilotCore/Turns/HintTiming.swift` (`HintTiming`, `LatencyReport`); `Turn.redecodedAt/checkedAt/checkOutcome`; `QuestionGate.stamp` + `deliver(outcome:)` (`question`/`fail_open`/`auto_after_wait`, nil for manual/forced); `TurnController.emit` stamps `redecodedAt`; `AnswerController.makeConsumer(requestedAt:)` logs `hint_timing` at first token for `.hint` (draft: `requestedAt = d.startedAt`); `copilot-eval latency [--log]` | see git log «P-01b» | `swift build` PASS; `swift test --filter "HintTiming|LatencyReport|QuestionGateTiming"` **PASS 14/14**; `copilot-eval latency` on fixture prints expected table. Full `swift test --no-parallel` **FAIL ×3**: process crash `freed pointer was not the last allocation` (signal 6) at a different test each run, also with the new suites skipped. Same run on clean `main` started in worktree `/private/tmp/claude-501/s/292963061413/scratchpad/main-wt`, output `…/scratchpad/test-main.txt` (last line `EXIT=<n>`) — result unknown at handoff | decide crash origin |

### Executor decisions (P-01)
- Stage points are rounded first and clamped to be non-decreasing, so stages always sum to `total_ms` (draft requests start before the turn → `queue_ms` 0).
- Output-guard retries log another `hint_timing` for the same turn (rare; report counts lines).
- Report rate limits: hint-provider 429 lines only (`(429)`, `HTTP 429`, `лимит запросов`, `rate limit`), question-check lines excluded.

## P-02 — baseline (R-03, AC-03)
Source: unified log, `/usr/bin/log show --info --predicate 'subsystem == "com.itmax04.interviewcopilot" AND category ==
"metrics" AND processID == <pid>'`, exported to git-ignored `evals/results/latency-pid14337.log` /
`latency-pid22089.log` (numbers only, not committed); `copilot-eval latency --log …` (legacy mode — calls predate
`hint_timing`) + per-line extraction. Nearest rank; ms.

| Stage | PID 14337 (21:31) p50 / p90 | PID 22089 (22:03) p50 / p90 | Note |
|---|---|---|---|
| Speech end → turn end (pause + waiting for the cloud STT final) | 1419 / 10676 | 1401 / 1618 | detector 1000 ms + Groq Whisper final; 14337 p90 = forced turns |
| Cloud STT per segment (`cloud_stt stt_ms`, `whisper-large-v3`) | 416 / 713 (n=20) | 487 / 723 (n=17) | runs before `turn_end`, inside the pause stage |
| Redecode before the hint (`redecode`) | **1 per call** (547) | **1 per call** (461) | the backlog's «~1.4 s Whisper wait before every hint» is **not** per turn on current `main` |
| Question check (`question_check ms`) | 499 / 544 (n=11) | 499 / 546 (n=13) | sequential before the hint |
| Turn end → first token (check + prompt + LLM) | 1049 / 1658 (n=12) | 1258 / 5038 (n=12) | 22089 p90 = the 2 `auto_after_wait` (4 s by design) |
| **Speech end → first token (`first_token ms_from_speech_end`, hint)** | **2886 / 11644** | **2612 / 6656** | owner-felt total |
| Hint 429 (`gpt-oss-120b` TPM 8000) | 2 (not in `metrics` category — report misses them; fix in P-04) | 0 | |

Reading: of ~2.6–2.9 s median, ≈ 1.0 s is the detector pause, ≈ 0.4 s the cloud STT final, ≈ 0.5 s the question
check, ≈ 0.5–0.7 s the hint LLM to first token. R-06 (redecode skip) has almost nothing to win — recommend dropping it.
Biggest candidates: R-04/R-05 (check overlapped with STT/LLM: up to ~0.5 s), R-07 (429 tail), plus a new candidate
the spec lacks: start the check on the streaming partial before the cloud final (overlaps the ~0.4 s STT).
AC-02/AC-12 Groq eval: NOT RUN (no `GROQ_API_KEY` in this session).

## P-01c — crash root cause and fix (2026-12-08, strong tier)

**Symptom.** Full `swift test` on the branch: `freed pointer was not the last allocation`, signal 6, at a «random»
test; clean `main` passes; the earlier bisect pinned it on any change to `Turn`.

**Evidence.**
- All 10 crash reports (`~/Library/Logs/DiagnosticReports/swiftpm-testing-helper-2026-12-08-22*.ips`) have the same
  faulting frame: `swift_task_dealloc` ← `closure #1 in QuestionGate.armAutoAnswer` — the resume right after
  `await sleep(wait)`, freeing the callee context. The «random test» is only whatever ran when the timer task resumed.
- Deterministic repro: `swift test --no-parallel --filter "QuestionGateTests/resetClearsPendingText"` (also
  `fragmentThenContinuation…`, `failOpenAfterAFragment…`) crashes in ~1 s on the branch; the same three PASS on a clean
  `main` worktree. These are the gate tests that use the **default** `sleep` and cancel an armed auto-answer;
  `ManualSleeper` tests never crash.
- Cause: `QuestionGate.init(…, sleep: … = { try? await Task.sleep(…) })` — an **async closure in a default argument**.
  Swift emits the default-argument closure into every client object as a weak copy (`QuestionCheck.swift.o`,
  `QuestionCheckTests.swift.o`, `HintTimingTests.swift.o`, `App.swift.o`), each with its own local partial functions
  and async function pointer (`…fA2_ySdYaYbcfU_Tu`). The copies disagree on the async context size: **0x40** in
  CopilotCore, **0x30** in the clients (read from the `Tu` records of each `.o`). In the branch's test binary the
  linker paired CopilotCore's code (it touches context slot 0x30) with a 0x30-byte `Tu` → the caller allocates 16 bytes
  too few, the closure writes past its task-allocator block, and the next `swift_task_dealloc` in the parent sees a
  corrupted stack. `main` has the same 0x40/0x30 mismatch in its objects but did not crash — the `Turn` change only
  shifted object/link layout; the bug was latent since P-07 (`8b2c440`). Exactly why `main`'s link survives was not
  traced further.
- First fix attempt (default `= QuestionGate.realSleep`, a named function) still crashed: the implicit `@MainActor`
  thunk around it is again a closure in a default argument, again 0x40 vs 0x30.

**Fix.** `sleep` is now `(@Sendable (TimeInterval) async -> Void)? = nil`; the real sleep closure is built in the
init body (`sleep ?? { … }`), so it exists only in CopilotCore. Scan of every `Tu` defined in more than one `.o`
(`scan.py` over `.build/arm64-apple-macosx/debug`): no mismatches left in the test binary (the only remaining pair is
`_async_MainTu` of two separate executables, never linked together). No other async closure in a default argument in
`Sources/`. `Turn` keeps the P-01b fields; tests unchanged.

| Step | Done | Commit | Checks | Next |
|---|---|---|---|---|
| P-01c | Root cause (ODR mismatch of an async default-argument closure) + fix in `QuestionGate.init` | see git log «P-01c» | repro tests 3/3 PASS (were 3/3 crash); `QuestionGateTests` + temporary 6 s keep-alive test PASS (20 tests; helper deleted, not committed); `swift test --no-parallel` **PASS 953 tests / 148 suites** EXIT=0; `swift test` (parallel) **PASS 953** EXIT=0, no flakes; `scripts/check-localization.sh` PASS (0 missing); evals / secret-scan / build-app NOT RUN | H-02 |

P-01 (R-01, R-02; AC-01, AC-02) is **closed**: P-01a red tests, P-01b timing + report, P-01c crash fix.

## H-02 decision (2026-12-09, owner: «По рекомендации», relayed by the parent session)
- Build: R-04 + R-05 (parallel check, early hint on `question`), R-07 (429 path: verify the Groq backup model against
  the live model list — `llama-3.3-70b-versatile` reportedly retired — replace if so, put 429 lines of any log
  category into the report, log backup HTTP status), new R-10 (check on the streaming partial before the cloud final).
- Not built: R-06. Detector pause 1 s stays.
- Each cut behind its own settings flag, **off by default** (AC-07, AC-09); on only with evidence in the handoff.
- Crash: tests fixed on the branch in `7da66d5` (see git log); P-01 closed by that.

## P-03 finding (2026-12-09, read before coding)
R-04/R-05 already exist as the **draft** («опережающий запрос», COPILOT-04 R-01): `AppSettings.speculativeAnswers`
(default `false`, kept off for the free-tier Groq TPM), `TurnController.startDraft` → `AnswerController` draft; since
COPILOT-32 a draft is adopted only after a `question` verdict (`QuestionCheck.draftAdoptable`, `AnswerController.handle`).
It starts the hint request *during the pause*, i.e. earlier than the proposed «hint on `question` verdict» — so no new
code is needed for R-05, and R-04 (check in parallel with the redecode) has nothing to overlap (redecode runs once per
call). My P-01b `hint_timing` already logs the draft path (`path=draft`, `requestedAt = d.startedAt`).
**Re-scope confirmed by the owner on 2026-12-09 («Да, свести»):** P-03 = no new code; measure the existing flag on the owner's next call
(`speculativeAnswers = true`, report via `copilot-eval latency`: total p50/p90, 429 count, discarded drafts) and decide
by numbers whether TPM allows it; real new work = R-10 (P-05) and R-07 (P-04). AC-07/AC-09 hold: the flag stays off
by default until the owner switches it on.

## P-04 — R-07 backup model and 429 in the report
- Checked 2026-12-09 against console.groq.com/docs/deprecations (+ models page): `llama-3.3-70b-versatile` and
  `llama-3.1-8b-instant` shut down 2026-08-16 (the models page still lists them — conflict, deprecations page wins);
  `qwen/qwen3.6-27b` shut down 2026-09-14 (replacement `qwen/qwen3.8-27b`, preview). So the old backup default was a dead
  model: every 429 of `gpt-oss-120b` fell through to a failing step.
- `bf6ac83` red tests `GroqBackupMigrationTests`; fix: `ModelIDs.groqBackup` default **`openai/gpt-oss-20b`** (Production,
  250K TPM listed per model id, own row = own bucket as far as the page shows), saved retired IDs migrated on decode
  (`retiredGroqBackup`), owner-chosen IDs and empty (= off) kept. Existing expectations updated
  (`SettingsStoreTests`, `LLMTests`, AGENTS.md). `swift test --no-parallel` **PASS 956 tests / 149 suites**, EXIT=0, no crash.
- Executor decision: `openai/gpt-oss-20b` rather than preview `qwen/qwen3.8-27b` (preview may vanish at short notice).
  It is also the question-check model — shares a bucket with the check (tiny requests, 250K TPM): note for H-03.
- 429 in the report: the parser already counts provider 429 lines of any category; my P-02 export filtered on
  `category == "metrics"` and missed them → export the whole subsystem (comment + `evals/latency/README.md` updated).
  Backup HTTP status: `hint_timing` carries `model=`, so a backup hint is visible; failed-step status is already in the
  provider error lines. No extra log line added (not needed).

## P-05 — R-10 check on the streaming partial (gate part done, wiring open)
- `dc68d1d` red tests `QuestionGatePrecheckTests` (6: same words reused → 1 checker call; different final re-checked and
  the final's verdict/heading used; flag off ignores `precheck`; `reset` drops it; fail-open of the partial reused as
  fail-open; < 3 words / empty never start a check).
- Implementation (commit after this note): `QuestionGate.checkOnPartial` (default off), `precheck(partial:)`,
  `cancelPrecheck()` (also in `reset()`), reuse in `submit` only when the normalised words of the final are **identical**
  and the pending text is the same (stricter than the spec default «> 2 words differ → re-check»: guarantees the heading
  always comes from the final text, per AC-07); `AppSettings.checkOnPartial` (default `false`, decoded with default).
  `swift test --no-parallel` **PASS 962 tests / 150 suites**, EXIT=0.
- **Premise check (2026-12-09, calls 14337 / 22089):** all 24 auto turns fired later than the 1 s threshold; mean excess
  of the late ones 338 ms / 487 ms — the turn waits for the cloud final beyond the pause, so up to ~0.3–0.5 s can overlap
  with the check. Unverified: how often the partial text equals the final's words (reuse needs identical words).
- Wiring done (`P-05c` red `PrecheckTriggerTests`, then implementation): `PrecheckTrigger` (CopilotCore: text = pending finals + partial,
  after ≥ 600 ms silence, once per distinct text), `TurnDetector.silence(at:)`, `TurnController` (`precheckEnabled`,
  `onPrecheck`/`onPrecheckCancel`, trigger reset on new speech and on `emit`), `App` (checker refresh, `checkOnPartial`
  applied from settings, cancel when off), Settings toggle «Проверять вопрос по черновому тексту…» + English strings
  (`check-localization` 1019 keys, 0 missing). Logs: `precheck_start words silence_ms`, `precheck turn reused=0|1
  partial_words final_words` (the hit rate for AC-08). Flag off == today. `swift test --no-parallel` **PASS 967 tests /
  151 suites**, EXIT=0.
- **Still open:** AC-08 evidence — needs the flag **on** in a real call (hit rate from `precheck … reused=`, check
  `total_ms` p50/p90 via `copilot-eval latency`; `LatencyReport` does not parse `precheck` lines yet) and the Groq
  question-check eval (NOT RUN, no key). Full pipeline (evals, secret-scan, build-app) NOT RUN — P-06.

## P-06 — full checks, independent review, Desktop (2026-12-09)
- Full pipeline on `f8c4f73` (before fixes): `swift test --no-parallel` 967 tests / 151 suites, `run-evals.sh`,
  `secret-scan.sh` (0 findings), `check-localization.sh` (1019 keys, 0 missing), `build-app.sh` — all EXIT=0.
- Independent review (relay-review): standard tier (no named strong reason; flag-gated change, off by default), one
  fresh subagent on Sonnet medium, 3 tool calls, whole diff `main...f8c4f73`. Verdict **approve with fixes**, 0
  critical/major. Findings and outcome:
  1. Unused partial check not cancelled when the final differs → a second Groq call per turn (TPM). **Fixed:**
     `a4b71d5` red test `unusedPartialCheckIsCancelledWhenTheFinalDiffers` (FAIL), `b7084d7` cancel in `submit`.
  2. Reuse on identical *normalised* words keeps the partial's `clean` heading (case/punctuation from the partial).
     **Kept — executor decision:** spec R-10 says «same normalised words → reuse the verdict»; the words are identical,
     only case/punctuation differ, and the checker writes its own clean heading. Watch headings at H-03; if a heading
     looks off, switch reuse to verdict-only + clean from the final (small change).
  3. Model ID with a space would break the `key=value` parser — not a privacy issue; IDs have no spaces. Not changed.
  4. Saved `llama-3.3-70b-versatile` backup is migrated even if chosen on purpose — intended by R-07 (model is shut down).
  - Nits not changed: checker re-assigned on each `onPrecheck` (cheap); draft `queue_ms` clamped to 0 (lead time is in
    `draft_used`). Reviewer's unchecked item — `hint_timing` twice for one turn — has the same trigger as the existing
    `first_token kind=hint` line (one per stream), so parity with the baseline holds.
- `LatencyReport` now counts `precheck_start` / `precheck turn= reused=` and renders
  `precheck: starts=… finals=… reused=… (…%)` (AC-08 hit rate); README updated. Red tests in `a4b71d5`, green `b7084d7`.
- Full pipeline on `b7084d7`: 970 tests / 151 suites, evals, secret-scan 0, l10n 0 missing, build — all EXIT=0.
- Desktop: app not running (`pgrep -x InterviewCopilot` empty) → `~/Desktop/InterviewCopilot.app` replaced via
  `ditto --noextattr --noqtn`; `codesign --verify --deep --strict` PASS.
- NOT RUN: Groq question-check eval (no `GROQ_API_KEY`), AC-04/AC-05/AC-08 live numbers (need H-03 call).

## H-03 — owner call (prepared 2026-12-09)
Owner, in the Desktop app → Settings: switch **on** «Начинать ответ заранее, не дожидаясь паузы» (`speculativeAnswers`)
and «Проверять вопрос по черновому тексту, не дожидаясь итога распознавания» (`checkOnPartial`); hold a normal practice
call (≥ 10 questions); tell the executor the approximate start/end time. Then the executor:
1. Exports the whole subsystem log into git-ignored `evals/results/` and runs `copilot-eval latency --log …`.
2. Compares `total_ms` p50/p90 with the baseline (p50 2.6–2.9 s; AC-05 target −400 ms), counts 429s, `paths: draft=`,
   discarded drafts, and the `precheck` hit rate.
3. Asks the owner: forced key presses vs PID 22089 (0), wrong or odd hints/headings.
4. Per AC-07/AC-09 proposes per flag: keep on (change default) or keep off, with the numbers.

## Owner report 2026-12-09 07:4x — «не распознаёт / неверно, нет ответа» (diagnosis, no code change)
- Runs on the P-06 Desktop build: PID 60272 (07:37–07:40, both flags on — `precheck_start` present) and PID 60653
  (07:42, 10 s session). Log read by numbers only; transcript text not read.
- PID 60272: cloud STT fine until 07:39:11 (`cloud_stt` 726–805 ms, turn 1 → `not_question`). From 07:39:31 **every**
  network call timed out: Groq Whisper slots 1–3, Groq `gpt-oss-120b`/`gpt-oss-20b`, Gemini (both models), last resort.
  Other Mac processes show hanging connections at 07:39:18–28; network = iPhone hotspot (172.20.10.x). Without cloud the
  final falls back locally (`transcript_final … phrase_end_to_final_ms=12318`), forced turn 2 got no hint (all
  providers timed out). Before the outage 2 fragments were dropped as `hallucination` and 2 as `nonverbal`
  (snoring/cough/sneeze labels) — COPILOT-32 filters, unchanged on this branch.
- PID 60653: network back; `cloud_stt` 1141 ms, 4-word turn → `not_question` → no hint (by design).
- `lang=uk` on every final — same in all earlier calls (14337, 22089, …), not new.
- Branch diff touches no STT code; precheck only calls the question checker (cached instance). Conclusion: the
  failure is the network outage, not COPILOT-33.
- Found: `precheck_start` is logged for 1-word text although the gate starts a check only from 3 words → inflates
  `starts` in the report. Fix proposed to the owner (trigger requires ≥ 3 words).

## Owner run PID 62089 (2026-12-09 07:46–07:48, both flags on) — «модель запуталась»
Correction: the earlier report (PID 60272) was the owner's own network mistake. This run, network fine. Session text
read locally on the owner's request; not copied here (Ukrainian law practice questions).
- `copilot-eval latency --log evals/results/pid62089.log` (git-ignored): 9 hints, total p50 **3369** / p90 7574 ms
  (baseline p50 2.6–2.9 s — worse, driven by glued/auto_after_wait turns: check p90 4818); pause p50 1485; check p50 623;
  first token p50 682; 2× 429 on `gpt-oss-120b` (hint model); no `draft` path.
- **R-10 hit rate 0/6** (`precheck: starts=10 finals=6 reused=0`), even where partial and final word counts match
  (4/4, 11/11, 5/5) → words differ between streaming partial and Groq final. As built, `checkOnPartial` adds Groq check
  calls and saves nothing. Recommendation for H-03: keep it **off** (AC-07/AC-08 not met).
- Where the model got confused (none of it from COPILOT-33 code):
  1. Gluing: three separate questions 3.5 s apart were glued into one turn (hint rebuilt 3×, final hint answered only
     the last one). Same for turn 3: 4 short fragments glued, check `incomplete` twice → auto-answer twice.
  2. STT errors on legal terms (Ukrainian «право» heard as «правило», misspelled verbs/«Кодекс …») → turns 3–5
     asked about a wrong word; session `terms` empty.
  3. Hint model facts: wrong code cited for labour law; turn 3–4 drifted to an unrelated topic (source of that topic
     unverified: materials/bank retrieval or previous answer).
  4. Screenshot of a non-task screen: Gemini said so, then invented a task anyway (prompt issue).
- Report bug found: in `timing` mode `LatencyReport` still adds `first_token` providers to `models` (`groq=9` next to
  model IDs). Small fix in `parse` (count providers only in legacy mode).
- Also open: `precheck_start` counted for < 3 words (see above).

## Next
**Owner decision 2026-12-09: fix the gluing of separate questions first** → new task COPILOT-34 (branch
`feat/copilot-34-<short-name>` from `feat/copilot-33-hint-latency`; intent → spec → plan). Evidence: PID 62089 turns 1
and 3 (`turn_glued gap_ms=3637/3485`, 4 fragments glued with 2× `auto_after_wait`). Earlier note:
Owner decides from «Owner run PID 62089»: (a) `checkOnPartial` stays off / is reworked; (b) which confusion to fix
first (gluing of separate questions, STT terms, hint facts, screenshot prompt) — likely a new task. Small fixes on this
branch: `models` count in timing mode, `precheck_start` < 3 words. Previous plan:
H-03 (owner): call on the Desktop build with both flags on (checklist in «H-03» above). After it — audit by numbers
(standard), decision per flag, then the owner decides on push/PR. Optional before the call: Groq question-check eval
if the owner gives `GROQ_API_KEY`. No push.
