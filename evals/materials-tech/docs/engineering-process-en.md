# Notes: engineering process at Severin Labs (invented company)

Every change goes through a pull request with at least one reviewer from another team. The reviewer checks tests, migrations and security impact. Changes that touch authentication or payments need a second reviewer from the security group, and the merge is blocked until the checklist from ISO 27001 control A.8.28 on secure coding is ticked.

We deploy with a canary release: five percent of traffic for thirty minutes, then fifty, then everything. The pipeline watches the error rate and p95 latency and rolls back on its own if either worsens by more than twenty percent. A rollback is not a failure; it is the system working as designed.

Incidents are classified from SEV-1 to SEV-4. For SEV-1 an on-call engineer must acknowledge within five minutes, and a blameless post-mortem is published within five working days. The post-mortem template follows the practice described in internal standard ENG-STD-17, with a timeline, contributing factors and action items with owners.

Dependency updates run through a bot every night. If the scanner reports a known vulnerability, for example the invented CVE-2031-40012 used in our training, the bot opens a ticket with the SLA already set. Services without an owner in the catalogue are not allowed to deploy.

Documentation lives next to the code. Each service has a README with a runbook, an architecture diagram and the on-call rota. New hires are expected to ship a small change in their first week, which is how we check that onboarding really works.
