# COPILOT-28: Intent — ParakeetAI-grade accuracy on slurred and fast speech

ID: COPILOT-28-intent · Status: **approved** · Date: 2026-12-07

## Goal
Achieve ParakeetAI-level understanding when the speaker talks quickly, indistinctly, or switches domain sub-topics mid-session:
1. Eliminate phonetic STT substitutions on complex Ukrainian/Russian/English domain terminology without adding latency.
2. Prevent standalone short named tickets/topics (2–8 words) from sticking to a previous exam topic as false follow-ups.
3. Reconstruct slurred ASR transcripts to real domain terminology in the LLM without inventing non-existent terms or falling back to `"didn't catch clearly"` placeholders, cover every sub-topic in compound tickets, auto-retitle the answer card and active topic with the clean reconstructed heading, and keep Cyrillic prompt budgets within ~1 900–2 200 tokens.

## Non-Goals
- Adding third-party audio DSP or STT SDK dependencies outside `ADR-0001`.
- Modifying macOS TCC or Keychain permissions programmatically.
