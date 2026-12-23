# Agent State

## Context
### 2026-12-22 fix/makefile-standards (user request + owner: `make test` from fresh checkout)
- Standard = .agents/skills/{make,build-env,devops}; mise+Task only for new projects or an explicit migration request, so the traditional Makefile stays. bobp 0.7.1 (editable from ../bob_protocol) ships identical skills.
- Makefile: `.venv/.synced` stamp auto-syncs (--locked, all groups/extras) + sets hooksPath; `UV_PYTHON_DOWNLOADS ?= automatic` (Fedora uv defaults to manual); added `test-q`; test-all now 3.14+3.15 (was only 3.15); fixed stale security-test-hook probe key. SDLC + DECISIONS updated.
- Trin review fixes done: ENV_OK health check (moved/copied/dangling -> rm .venv + resync), stamp written last with $(CURDIR), UV_PROJECT_ENVIRONMENT pinned, SDLC + README line.
- Final user decision: `make update` = `uv lock --upgrade` + `make test`; `make test` uses committed uv.lock, never rewrites; no `test-locked`; no caps; no test commit hook. Makefile unexports UV_FROZEN. uv.lock in tree is upgraded (filelock 4.7.0, websockets 17.4). Verified, uncommitted. Not migrated to mise/Task; `clean` still deletes data/ (user's call).

### 2026-11-24 Sprint 9 close
- Sprint 9 sdlc-check re-run after owner Phase 4 PASSED (from-clean, test-all 364x2, smoke, quality 0/0/0, security-scan clean); SDLC section 4 + footer updated. Next: none until next sprint.
- 2026-11-24: Sprint 9 owner explicitly approved structured sketch format `version: 1`, no backward compatibility, and recapture. Profile format remains `version: 0`; package remains `0.2.0`. Updated docs/SDLC.md section 7 and Last verified to record this override.
- Sprint phase commits reviewed before closeout: c7d53ec (structured tokens/views), d51518f (derivation core), b9f4484 (CLI/history).
- Fresh conformance ran after atomically moving original `data/` and `.venv/` to a temporary sibling directory; both restored in finally, verified original directory inodes. Temporary fresh environment removed; original optional demo/security dependencies preserved.
- Gates passed: `bobp make distclean`; install twice with identical distribution names/versions; security-install; lint (40 files); test (364); test-all (Python 3.14: 364, Python 3.15: 364); smoke (4, includes wheel/sdist build); security-scan (131 commits, 0 leaks, 0 known vulnerabilities); `uv lock --check`. Lockfile hash unchanged; `.venv` excludes system packages; `.githooks` configured/executable; `.venv/`, `dist/`, `data/` ignored. Dependencies, Make targets and workflows unchanged.
- Evidence: ignored `build/sprint9-conformance/results.json` plus per-target logs. Root's pre-close quality run found 0 extended ruff/vulture/radon C+ findings; no production changes during this conformance run.

## Current Task
**Status:** `fix/via-coverage-dev-dep` done (100%), uncommitted, nothing pushed. `via-index[coverage]>=0.3.0` in dev group; new `make via-coverage`; `via_index` uses .venv. Owner: no per-target upgrades, `make update` handles via like any dep (ran it, nothing moved). SDLC + DECISIONS updated. makefile-standards work is merged.
- Later same day (owner): Python 3.14 dropped (>=3.15), `bobp>=0.8.1` dev dep added. Machine bobp already 0.8.1. All gates pass on 3.15.3.
- via-coverage needs COVERAGE_CORE=ctrace: default sysmon core recorded 642 links/127 tests vs ~14950/333.
- Upstream via 0.3.0: `--version` prints 0.2.0; `coverage run` exits 0 on test failures.

## Next Steps
1. Trin UAT then Morpheus review (SDLC section 6); commit when the user asks.
2. @Switch *sec audit of ci.yml change (publish gates call it); next release bumps minor (3.14 dropped).
3. Before any clean/distclean, preserve data/ if present.
