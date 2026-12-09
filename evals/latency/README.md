# Latency fixture (COPILOT-33 R-02, AC-02)

`fixture.log` — synthetic unified-log lines (numbers only, no transcript text) for `copilot-eval latency` and
`HintTimingTests`. Real call logs are exported with `log show` into git-ignored `evals/results/`, never committed.

Export the whole subsystem, not only category `metrics` (hint-provider 429 lines are logged elsewhere):
`/usr/bin/log show --info --predicate 'subsystem == "com.itmax04.interviewcopilot"' --start … --end … > evals/results/<name>.log`.
