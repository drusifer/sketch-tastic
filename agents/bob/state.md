# Agent State

## Context
### Recent Decisions
- 2026-12-22: User: `via-index` and `bobp` 0.8.1 are dev dependencies, Python 3.14 is dropped, no caps, `make update` is the only upgrader.
- 2026-11-23: User selected a full tech-debt audit first before scoping Sprint 8 (Tier 2).

### Key Findings
- Run coverage with `bobp make via-coverage`; report at `coverage/via-test-quality-report.html`.
- The global `via coverage run` cannot import this project (it uses via's own venv).

## Current Task
**Status:** `fix/via-coverage-dev-dep` reviewed (Trin PASS, Switch no blockers, Morpheus APPROVE); user asked to commit and push it. Not merged.

## Next Steps
### Immediate Next Action
Wait for the user: merge to `main`, or Tank follow-up on Switch's CI findings (pin publish actions, dependency audit in CI, gitleaks checksum).

### Planned Work
- [ ] Sprint 8 tech-debt audit handoff to Morpheus (2026-11-23): check whether still open.

---
*Last updated: 2026-12-22*
