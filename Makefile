.DEFAULT_GOAL := help

# The project's one Makefile. Everything runs through the project virtualenv, which uv builds from
# pyproject.toml + uv.lock. Targets that need it build it themselves. See docs/SDLC.md.
#
# Agents run targets as `bobp make <target>` (captures output, posts status). Team tooling such
# as chat and TL;DR summaries is provided by bobp itself (`bobp chat`, `bobp tldr`), not here.
PYTHON := .venv/bin/python
PYTHONS := 3.15
# The command the package installs (docs/SDLC.md section 7).
CLI := .venv/bin/sketch
# Stamp of the last successful sync; inside .venv so that removing the environment removes it too.
ENV := .venv/.synced
# Let uv fetch the Python in .python-version (and those of test-all) when the machine lacks it.
# Some distro packages of uv default to "manual". Set UV_PYTHON_DOWNLOADS yourself to override.
export UV_PYTHON_DOWNLOADS ?= automatic
# Recipes run tools from .venv, so uv must build there whatever the caller's environment says.
export UV_PROJECT_ENVIRONMENT := .venv
# UV_FROZEN would make `uv lock --upgrade` succeed without upgrading anything, and syncs here
# already use --locked. It is never passed on to uv.
unexport UV_FROZEN

define need_uv
	@command -v uv >/dev/null || { echo "uv is not installed - run 'pipx install uv' (see docs/SDLC.md)"; exit 1; }
endef

# "y" only if .venv was built at this path, its Python runs and it imports this checkout's src/.
# A moved or copied checkout fails this: its scripts and editable install still name the old path.
ENV_OK = $(shell test -x $(PYTHON) && test "$$(cat $(ENV) 2>/dev/null)" = "$(CURDIR)" && $(PYTHON) -c 'import importlib.util as u, os, sys; s = u.find_spec("sketchtastic"); sys.exit(not (s and s.origin and os.path.realpath(s.origin).startswith(os.path.realpath("src") + os.sep)))' 2>/dev/null && echo y)

# Every dependency group and extra, so no target needs a separate install step. An unusable .venv
# is rebuilt. The secret-scan hook is turned on here, so a checkout that only ever runs `make test`
# still has it. The stamp is written last: if any step fails, the next run tries again.
define sync_env
	@if [ -z "$(ENV_OK)" ]; then rm -rf .venv; fi
	@uv sync --locked --all-groups --all-extras --quiet
	@if [ -e .git ]; then git config core.hooksPath .githooks; fi
	@printf '%s\n' "$(CURDIR)" > $(ENV)
endef

# Prerequisite of every target that needs the environment: syncs when it is unusable or older than
# the manifest, lockfile or Python pin; otherwise does nothing.
$(ENV): pyproject.toml uv.lock .python-version $(if $(ENV_OK),,FORCE)
	$(need_uv)
	@echo "Setting up .venv from uv.lock ..." >&2
	$(sync_env)

.PHONY: FORCE
FORCE:

.PHONY: help install install-hooks check test update test-q test-all smoke lint quality format secrets build release-check run gharchive profile clean distclean via_index via-coverage

help: ## Show available make targets
	@echo ""
	@echo "  Project targets:"
	@echo ""
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "    \033[36m%-22s\033[0m %s\n", $$1, $$2}'
	@echo ""

install: install-hooks ## Sync .venv from uv.lock (package + all dependency groups) and install the git hooks
	$(need_uv)
	$(sync_env)
	@echo "Installed into .venv"

install-hooks: ## Point git at .githooks/ (gitleaks pre-commit scan)
	@git config core.hooksPath .githooks

check: $(ENV) ## Byte-compile all sources (fast syntax check, no tests run)
	@$(PYTHON) -m compileall -q src tests smoke

# The dashboard's JavaScript tests skip themselves without node; say so instead of hiding it.
define note_node
	@command -v node >/dev/null || echo "note: node is not installed - the dashboard JavaScript tests will be skipped" >&2
endef

# Move uv.lock to the newest versions pyproject.toml allows, keeping the replaced lock in build/.
# An unreachable index is an error: falling back would report old versions as the latest.
define upgrade_lock
	@case "$(UV_OFFLINE)" in ""|0|false) ;; *) \
		echo "UV_OFFLINE is set, so newer versions cannot be looked up. Nothing was tested."; \
		echo "To test the versions in uv.lock: make test"; exit 1;; esac
	@mkdir -p build && cp uv.lock build/uv.lock.tmp
	@uv lock --upgrade || { rm -f build/uv.lock.tmp; \
		echo "Could not upgrade dependencies (offline?). uv.lock is unchanged and nothing was tested."; \
		echo "To test the versions in uv.lock: make test"; exit 1; }
	@if cmp -s uv.lock build/uv.lock.tmp; then rm build/uv.lock.tmp; else mv build/uv.lock.tmp build/uv.lock.before; fi
endef

# Shown when `update` fails and uv.lock was moved. Where git tracks the lock, "moved" means it
# differs from the last commit; without that, it means it differs from the saved pre-upgrade copy.
define how_to_go_back
tracked=; committed=; saved=; \
git ls-files --error-unmatch uv.lock >/dev/null 2>&1 && tracked=y; \
if [ -n "$$tracked" ] && ! git diff --quiet HEAD -- uv.lock; then committed=y; fi; \
if [ -f build/uv.lock.before ] && ! cmp -s uv.lock build/uv.lock.before; then \
	if [ -z "$$tracked" ] || [ -n "$$committed" ]; then saved=y; fi; \
fi; \
if [ -n "$$committed$$saved" ]; then \
	echo ""; \
	echo "FAILED with uv.lock upgraded. It has been left that way."; \
	if [ -n "$$committed" ]; then echo "Back to the committed versions:   git checkout HEAD -- uv.lock && make test"; fi; \
	if [ -n "$$saved" ]; then echo "Back to the lock before upgrade:  cp build/uv.lock.before uv.lock && make test"; fi; \
fi
endef

update: ## Upgrade every dependency to its latest version (rewrites uv.lock), then run the tests
	$(need_uv)
	$(upgrade_lock)
	@$(MAKE) --no-print-directory test || { $(how_to_go_back); exit 1; }

test: $(ENV) ## Run the tests on the versions in uv.lock (ARGS=test_cli runs one module)
	$(note_node)
	@$(PYTHON) -m unittest discover -s tests $(if $(ARGS),-p "$(ARGS).py")

test-q: $(ENV) ## Run a focused test selection quietly (ARGS="-k test_name")
	$(note_node)
	@$(PYTHON) -m unittest discover -s tests -q $(ARGS)

test-all: ## Run the test suite on every supported Python (3.15) in throwaway environments
	$(need_uv)
	@for v in $(PYTHONS); do \
		echo "== Python $$v =="; \
		out=$$(uv run --isolated --locked --all-extras --quiet --python $$v python -m unittest discover -s tests 2>&1) \
			|| { echo "$$out" | tail -n 40; exit 1; }; \
		echo "$$out" | grep -E '^(Ran|OK|FAILED)'; \
	done

lint: $(ENV) ## Static checks: ruff lint + format check (changes nothing)
	@.venv/bin/ruff check .
	@.venv/bin/ruff format --check .

quality: $(ENV) ## Report smells: extended ruff, dead code, complexity (never fails)
	@echo "== ruff (extended rules)"; .venv/bin/ruff check src --select C90,SIM,PL,RET,ARG,PIE,FBT --output-format concise --exit-zero
	@echo "== vulture (dead code)"; .venv/bin/vulture src --min-confidence 60 || true
	@echo "== radon (complexity grade C or worse)"; .venv/bin/radon cc -s -nc src

format: $(ENV) ## Rewrite files to the project style (ruff format + import sorting)
	@.venv/bin/ruff check --select I --fix .
	@.venv/bin/ruff format .

secrets: ## Scan the git history and working tree for leaked secrets (gitleaks)
	@command -v gitleaks >/dev/null || { echo "gitleaks is not installed - see docs/SDLC.md"; exit 1; }
	@gitleaks detect --source .

build: ## Build the wheel + sdist into dist/ and check the built command runs in a clean environment
	$(need_uv)
	@rm -rf dist
	@uv build --out-dir dist --quiet
	@uv run --isolated --no-project --quiet --with dist/*.whl $(notdir $(CLI)) --version
	@ls dist

smoke: build ## Install the built wheel in a throwaway environment and run the smoke suite against it
	@uv run --isolated --no-project --quiet --with dist/*.whl python -m unittest discover -s smoke -t smoke

release-check: ## Fail unless TAG (e.g. TAG=v0.3.0) matches the package version
	$(need_uv)
	@version=$$(uv version --short); \
	test "v$$version" = "$(TAG)" \
		|| { echo "Tag '$(TAG)' does not match package version '$$version' (expected v$$version)"; exit 1; }
	@echo "Tag $(TAG) matches version $$(uv version --short)"

run: $(ENV) ## Run the CLI (ARGS="merge --help")
	@$(CLI) $(ARGS)

GH_HOUR ?= 2024-01-01-15
GH_DIR := data/gharchive

GH_DATA := $(GH_DIR)/$(GH_HOUR).json.gz
PROFILE_DIR := build/profile
# Options for the cProfile run; PROFILE_ARGS= profiles the parallel run's parent process.
PROFILE_ARGS ?= -j 1

$(GH_DATA):
	@mkdir -p $(GH_DIR)
	@curl -sSfL -o $@ https://data.gharchive.org/$(GH_HOUR).json.gz

gharchive: $(ENV) $(GH_DATA) ## Merge one hour of GitHub events from GH Archive (GH_HOUR=YYYY-MM-DD-H); downloads it once into data/
	@gunzip -c $(GH_DATA) | $(CLI) merge -p examples/gharchive.yaml -s $(GH_DIR)/gh.sketch.yaml -

# One timed merge into a fresh sketch: $(1) = label, $(2) = extra merge options.
define timed_merge
	@rm -rf $(PROFILE_DIR)/$(1).sketch.*
	@start=$$(date +%s.%N); \
	gunzip -c $(GH_DATA) | $(CLI) merge -p examples/gharchive.yaml -s $(PROFILE_DIR)/$(1).sketch.yaml $(2) - >/dev/null || exit $$?; \
	end=$$(date +%s.%N); awk -v s=$$start -v e=$$end 'BEGIN { printf "wall time, $(1): %.2f s\n", e - s }' | tee -a $(PROFILE_DIR)/profile.txt
endef

profile: $(ENV) $(GH_DATA) ## Time the GH Archive merge (all cores, then -j 1 with a sketch hash), then cProfile (PROFILE_ARGS, default -j 1); report in build/profile/profile.txt
	@rm -rf $(PROFILE_DIR) && mkdir -p $(PROFILE_DIR)
	$(call timed_merge,parallel,)
	$(call timed_merge,single,-j 1)
	@echo "sketch sha256 (-j 1): $$(sha256sum < $(PROFILE_DIR)/single.sketch.yaml | cut -c1-16) (same day, same code -> same hash)" | tee -a $(PROFILE_DIR)/profile.txt
	@gunzip -c $(GH_DATA) | $(PYTHON) -m cProfile -o $(PROFILE_DIR)/profile.out -m sketchtastic merge -p examples/gharchive.yaml -s $(PROFILE_DIR)/profiled.sketch.yaml $(PROFILE_ARGS) - >/dev/null
	@$(PYTHON) -c "import pstats, sys; pstats.Stats('$(PROFILE_DIR)/profile.out', stream=sys.stdout).strip_dirs().sort_stats('tottime').print_stats(25); pstats.Stats('$(PROFILE_DIR)/profile.out', stream=sys.stdout).strip_dirs().sort_stats('cumulative').print_stats(25)" >> $(PROFILE_DIR)/profile.txt
	@sed -n '1,45p' $(PROFILE_DIR)/profile.txt

clean: ## Remove caches, build output and downloaded test data in data/ (keeps .venv)
	@find . -name __pycache__ -type d -not -path './.venv/*' -prune -exec rm -rf {} +
	@rm -rf .ruff_cache dist data coverage .coverage .coverage.* $(PROFILE_DIR)

distclean: clean ## Also remove the virtualenv
	@rm -rf .venv

via_index: $(ENV) ## Build the via index required by the via MCP server
	@.venv/bin/via index "$(CURDIR)"

# via runs pytest with its own interpreter, so it must be the .venv copy to import this package.
# pytest also collects smoke/, which runs `sketch` by name, hence .venv/bin on PATH.
# coverage's default core cannot record which test ran each line, so per-test data needs ctrace.
via-coverage: $(ENV) ## Per-test coverage report in coverage/ (ARGS go to `via coverage run`)
	$(note_node)
	@COVERAGE_CORE=ctrace PATH="$(CURDIR)/.venv/bin:$$PATH" .venv/bin/via coverage run $(ARGS)

# ── Bluesky terminal demo ────────────────────────────────────────────────────

.PHONY: bluesky-install bluesky-capture bluesky bluesky-live test-bluesky

bluesky-install: ## Re-sync .venv, including the Bluesky capture tools (other targets do this when needed)
	$(need_uv)
	$(sync_env)

bluesky-capture: $(ENV) ## Capture public Bluesky posts (ARGS="--seconds 60 --output data/bluesky.jsonl")
	@$(PYTHON) -m examples.bluesky.capture $(ARGS)

# One pipeline: (capture | file) -> unwrap -> sketch merge. Every stage streams; bash pipefail
# keeps an upstream failure from being reported as success.
BLUESKY_MERGE = $(PYTHON) -m sketchtastic merge -p examples/bluesky/profile.yaml -s "$(SKETCH)" -
bluesky bluesky-live: SHELL := bash
bluesky bluesky-live: .SHELLFLAGS := -o pipefail -c

bluesky: $(ENV) ## Sketch a saved capture (INPUT=data/capture.jsonl SKETCH=data/bluesky.sketch.yaml)
	@test -n "$(INPUT)" -a -n "$(SKETCH)" || { echo "Set INPUT= and SKETCH="; exit 2; }
	@$(PYTHON) -m examples.bluesky.unwrap "$(INPUT)" | $(BLUESKY_MERGE)

bluesky-live: $(ENV) ## Capture live posts straight into a sketch (SKETCH=... ARGS="--seconds 1800")
	@test -n "$(SKETCH)" || { echo "Set SKETCH="; exit 2; }
	@$(PYTHON) -m examples.bluesky.capture --output - $(ARGS) | $(PYTHON) -m examples.bluesky.unwrap | $(BLUESKY_MERGE)

test-bluesky: $(ENV) ## Run focused Bluesky demo tests
	@$(PYTHON) -m unittest discover -s tests -p 'test_bluesky*.py'

# ── Security scans (owned by Switch) ─────────────────────────────────────────

.PHONY: security-install security-scan security-scan-secrets security-scan-python security-test-hook

security-install: ## Re-sync .venv, including the security scanner (other targets do this when needed)
	$(need_uv)
	$(sync_env)

security-scan: security-scan-secrets security-scan-python ## Scan secrets and every lockfile dependency group

security-scan-secrets: ## Scan committed secrets with redacted git-aware output
	@command -v gitleaks >/dev/null || { echo "gitleaks is not installed - see docs/SDLC.md"; exit 1; }
	@gitleaks detect --source . --redact

security-scan-python: $(ENV) ## Audit exact locked Python versions
	$(need_uv)
	@test -x .venv/bin/pip-audit || { echo "No pip-audit - run 'bobp make security-install' first"; exit 1; }
	@mkdir -p build
	@uv export --frozen --all-groups --no-emit-project --no-hashes --format requirements-txt --output-file build/security-requirements.txt --quiet
	@.venv/bin/pip-audit --disable-pip --no-deps --requirement build/security-requirements.txt

security-test-hook: $(ENV) ## Prove staged secret rejection using a disposable alternate git index
	@mkdir -p build
	@probe=$$(mktemp -d build/hook-probe-XXXXXX); \
	trap 'rm -rf "$$probe"' EXIT; \
	export GIT_INDEX_FILE="$(CURDIR)/$$probe/index"; \
	git read-tree HEAD && \
	$(PYTHON) -c 'import pathlib,sys; pathlib.Path(sys.argv[1]).write_text("aws_access_key_id = " + "AKIA" + "2BC4DE6FG7HI2JKL" + "\n")' "$$probe/fake-key.txt" && \
	git add -f "$$probe/fake-key.txt" && \
	if .githooks/pre-commit >"$$probe/hook.log" 2>&1; then \
		echo "ERROR: staged fake-key probe was accepted"; exit 1; \
	else \
		grep -q 'leaks found' "$$probe/hook.log" || { echo "ERROR: hook failed without detecting probe"; exit 1; }; \
		echo "Staged synthetic key rejected; real git index untouched"; \
	fi
