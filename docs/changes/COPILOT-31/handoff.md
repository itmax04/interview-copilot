# COPILOT-31: Handoff

ID: COPILOT-31-handoff · Branch: `feat/copilot-31-prompt-bias-partials` (from COPILOT-30 `ac6e8b0`) · Status: **in progress**

## Goal
Spec R-01…R-06, AC-01…AC-05: the Whisper prompt cannot pull a confident decode toward unrelated bank words (decided by
an eval), no grey partial for noise or sound tags, short quiet noise dropped before Groq.

## Calibration numbers (PID 25477, numbers only)
Kept finals: −25.3…−53.2 dBFS; median of the finals ≈ −33.5. Quietest kept: utt 22 (2530 ms, −53.2), utt 32
(2850 ms, −48.0), utt 51 (3490 ms, −50.7), utt 52 (2370 ms, −51.0, Silero max 0.16). Noise (`filtered
reason=hallucination`, 26 clips): 910–2490 ms, −41.3…−61.1 dBFS, Silero max 0.18–1.00.
Rule «< 2400 ms and ≥ 20 dB below the median» (threshold ≈ −53.5): drops 19 of 26 noise clips, keeps every final
(utt 52 has a 2.5 dB margin). With 18 dB it would drop 23 of 26 but leave utt 52 only 0.5 dB of margin.

## Progress
- P-01: branch and docs.

## Executor decisions
- Quiet-short margin 20 dB, not the 18 dB of the audit proposal: utt 52 (a real phrase, 2370 ms, −51.0 dBFS) would
  sit 0.5 dB from the threshold at 18 dB.
- Silero is not used for the cloud pre-drop: on the retest it gave noise up to 1.00 and real speech 0.16.

## Checks
- none yet.

## Next
P-02 failing tests.
