# COPILOT-38: Intent — a split question must still be answered, garbled terms must not be invented

Status: requested by the owner after the test call of 2026-12-09 (build `37.594`, `ac91744`, «Микрофон» source,
Ukrainian, synthetic phrases from the checklist).

## Problem
1. The interviewer said «Мені цікавить ваш досвід.», paused 2 s and continued «…з розгортанням сервісів, особливо як ви
   налаштовували масштабування і стеження за їх роботою».
   - The 4-word lead-in was judged a complete question and answered at once.
   - The hint heading was taken from the previous question («Досвід роботи з чергами повідомлень»).
   - The repeated lead-in produced a second, similar hint.
   - The full question got no answer.
2. With an accent, recognition breaks words («процес від потоку» → «процес відпотоку»; «Що таке індекс у базі даних і
   навіщо він потрібен» → «Ще таки, індексу бази даних і новіші потреби»), and the hint confidently explains a term that
   does not exist («Відпотік процесу»).
3. The wizard step «Бесплатный ключ» shows «Проверить» twice. In «Микрофон» mode there was no `precheck_start` line —
   intended, or is `checkOnPartial` not wired?

## What the call log shows (numbers only; category `metrics` / `turns`)
| Turn | Words | Verdict | Effect |
|---|---|---|---|
| 15 | 4 | `question` | lead-in answered |
| 15 (glued) | +3 | `incomplete` | pending 3, no auto-answer (< 4 words) |
| 16 | 4 | `incomplete` → `auto_after_wait` | second hint for the repeated lead-in |
| 17 | 13 | `incomplete` | `turn_unglued reason=answered`: checked without the lead-in |
| 17 (glued ×3) | 16, 22, 25 | `incomplete`, `not_question`, `not_question` | each phrase cancels the 4 s wait; the last one adds 3 words, so the wait is not armed again; session ends, nothing answered |

So the full question was lost for two reasons, not because the chain had used its one auto-answer: the continuation of an
`auto_after_wait` answer was unglued as «already answered» (COPILOT-34 R-02 says «answered with a `question` verdict»,
the app counted every answer), and the long-`not_question` safety net looks only at the new phrase, not at the 25 pending
words.

## Constraints
Project rules (CLAUDE.md / AGENTS.md): synthetic test data only, no utterance text in logs, no TCC changes, no
force-push / reset / merge into `main` without the owner's decision.
