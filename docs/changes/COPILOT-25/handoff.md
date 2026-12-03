# COPILOT-25: Exam — a topic without a question mark is a question

Branch: `feat/copilot-25-exam-topic-questions` (from `main` at 65beaee, after COPILOT-24). Small fix; intent, spec and handoff in one file.

## Intent (owner, 2026-12-02)
In an exam session (civil-law profile) the owner asked «Що таке цивільне право?» and got no answer; the owner read it as "the model
answers only from my uploaded data". The model must answer any question of the profile's subject, whatever the wording.

## Cause (log and session file of 2026-12-02 23:11–23:13, numbers only)
- 3 of 4 turns ended in `not_a_question` (the model replied «—»); `bank_match matched=false`, materials found 4, best 0.49–0.52.
- Speech recognition delivered the question as a statement without a question mark, garbled («Ще таки …» for «Що таке …»). The exam
  prompt lists "a statement with no question or request" among the utterances that need no reply, so the topic name got «—».
- Not the material rule: COPILOT-24 already lets the model answer from its own knowledge.

## Change
| ID | Requirement |
|---|---|
| R-01 | `PromptBuilder.examTopicRule`: in an exam a topic name, term or ticket title said on its own, or a question garbled by recognition, is a question — explain it; never «—» for it; never refuse because materials/cards/data do not cover it. In the exam system prompt and in the exam user-message reminder (not in interview or regular prompts). Connection checks, thanks and logistics still get «—». |
| R-02 | Live scenarios (g) garbled topic + unrelated material, (h) bare topic name, (i) connection check → «—». |

## Acceptance
| AC | Result | Evidence |
|---|---|---|
| AC-01 rule only in exam | PASS | `ExamTopicRuleTests.examPromptTreatsTopicAsQuestion` |
| AC-02 checks of the scenarios | PASS | `ExamTopicRuleTests.topicAnswerCheck`; `swift test` 722 PASS |
| AC-03 live (each ≥ 2/3) | PASS | exam filter ×3: (g) 3/3, (h) 3/3, (i) 3/3; COPILOT-24 (a)–(f) unchanged: 17/18 ((e) 2/3 as before; (f) 3/3, one run served by Gemini) |
| AC-04 no regression | PASS | `run-evals.sh` 0 FAIL; `secret-scan.sh` 0 findings |
| Before-fix run of (g)/(h) | NOT RUN | the owner's session log is the evidence of the failure |
| Owner live check | PASS (owner's word) | owner, 2026-12-03: «проверил, работает»; system-log confirmation NOT RUN — `log show` returned no metrics lines for the session window |

## Executor decisions
- Fix in the prompt, not in code: deciding "question or not" is the model's job in this design (COPILOT-22); a code-side rule would also catch
  the real non-questions. The rule is repeated at the end of the user message because the gate there decides most «—» replies.
- No push; full docs (ARCHITECTURE/AGENTS/CLAUDE) not updated — one prompt rule, recorded here.

## Next step
Owner accepted and asked to push and open a PR (2026-12-03). Merge into `main` only on the owner's decision.
