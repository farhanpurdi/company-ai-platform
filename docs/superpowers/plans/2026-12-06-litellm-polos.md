# LiteLLM Polos Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Reduce the repo to plain LiteLLM (one `litellm` + Postgres + Redis, no `config.yaml`), configured entirely through the Admin UI.

**Architecture:** Delete the pilot machinery (gatewayctl, entitlements, config.yaml, mock, tools, tests, scripts, docs) with `git rm` on a feature branch from `main`. Slim compose, env examples, Makefile, and hooks to what the plain stack needs. LiteLLM reads models from the DB (`STORE_MODEL_IN_DB=True`) and picks up Redis from the `REDIS_*` env fallback.

**Tech Stack:** Docker Compose, LiteLLM `v1.108.15` (pinned by digest), Postgres 16, Redis 7, POSIX sh, make.

**Spec:** `docs/superpowers/specs/2026-12-06-litellm-polos-design.md`

## Global Constraints

- Image exactly: `ghcr.io/berriai/litellm:v1.108.15@sha256:431c1cc770b6b324cc7458ca842fd0c02c28ba86838ac3e2d013c6cf421696cf`
- Compose project name stays `llm-gateway-$(ENV)`, and the volume stays `pgdata`. Otherwise the VM gets an empty database.
- Env vars kept: `LITELLM_MASTER_KEY`, `LITELLM_SALT_KEY`, `POSTGRES_PASSWORD`, `REDIS_PASSWORD`, `DATABASE_URL`, `LITELLM_PORT` (VM only). Gone: `OPENAI_API_KEY`, `OPENAI_API_BASE`, `LLM_HOST`, `LLM_ADMIN_HOST`.
- `LITELLM_LOG` stays `INFO`, never `DEBUG`.
- `make init-local` still refuses to overwrite `deploy/env/local.env`.
- Never print or read `deploy/env/*.env`. Never `docker compose down -v`. No `--no-verify`. No push without the owner.
- Operator docs and CLI messages are in Indonesian. Identifiers and code comments are in English.

## Review Focus

1. **The VM upgrade keeps its data.** `make up ENV=vm` on the existing VM must reuse `llm-gateway-vm_pgdata`, and old `litellm-a`/`litellm-b` containers must be removed via `--remove-orphans`. Task 2 verifies that the project name and volume name are unchanged in `docker compose config`.
2. **Redis is unreachable at boot.** LiteLLM falls back to memory silently. Task 2 verifies the success log line (`coordination_redis: using a standalone Redis built from REDIS_*`) on the local stack, and the README tells operators to look for it.
3. **An old `local.env` or `vm.env` still has `OPENAI_*` or `LLM_*` vars.** Compose must not reference them, so stale values are ignored. Task 2 checks this with grep, and the README tells the operator to remove them.
4. **Existing virtual keys point to `company-fast`, `company-coding`, and `company-reasoning`.** After the switch, these models don't exist until they are re-created in the UI. The README (Task 3) documents re-creating them with exactly those names.
5. **The pre-commit hook still calls `make unit`** after `tools/` is gone, and would block every commit. Task 1 removes that step before any deletion is staged.

---

### Task 1: Branch, design docs, and hooks that survive the cleanup

**Files:**
- Modify: `.githooks/pre-commit` (drop the `make unit` block, lines 46–51, and item 4 of the header comment)
- Modify: `.claude/hooks/guard-bash.sh` (drop the acceptance-test rule and the `make restore` rule; keep volume, `--no-verify`, env-read, `LITELLM_LOG=DEBUG`, and `git push`)
- Modify: `.claude/hooks/guard-files.sh` (yaml rule keeps only `LITELLM_LOG: *DEBUG`; drop `allow_requests_on_db_unavailable`, `cache: true`, and `fail_closed_budget_enforcement` from the pattern and message)
- Add: `docs/superpowers/specs/2026-12-06-litellm-polos-design.md`, `docs/superpowers/plans/2026-12-06-litellm-polos.md`

Note: `.claude/hooks/` cannot be written from the Bash sandbox. Edit it with the Edit tool; the owner may be asked to approve.

- [ ] **Step 1: Create the branch from `main`**, carrying the uncommitted working-tree changes:
  `git switch -c chore/litellm-polos main`
  Expected: switches cleanly. `git status` shows `M deploy/litellm/config.yaml`, `D docs/README.md`, and the untracked `docs/superpowers/`.
- [ ] **Step 2: Edit the three hook files** as listed under Files.
- [ ] **Step 3: Verify the hooks.** Each command below prints the expected exit code:
  ```sh
  printf '%s' '{"tool_input":{"command":"docker compose down -v"}}' | sh .claude/hooks/guard-bash.sh; echo $?   # 2
  printf '%s' '{"tool_input":{"command":"git commit --no-verify -m x"}}' | sh .claude/hooks/guard-bash.sh; echo $?   # 2
  printf '%s' '{"tool_input":{"command":"make up"}}' | sh .claude/hooks/guard-bash.sh; echo $?   # 0
  printf '%s' '{"tool_input":{"file_path":"/r/deploy/env/vm.env"}}' | sh .claude/hooks/guard-files.sh; echo $?   # 2
  printf '%s' '{"tool_input":{"file_path":"/r/deploy/compose.yaml","new_string":"LITELLM_LOG: DEBUG"}}' | sh .claude/hooks/guard-files.sh; echo $?   # 2
  printf '%s' '{"tool_input":{"file_path":"/r/deploy/compose.yaml","new_string":"cache: true"}}' | sh .claude/hooks/guard-files.sh; echo $?   # 0
  sh -n .githooks/pre-commit && ! grep -q 'make -s unit' .githooks/pre-commit && echo ok
  ```
- [ ] **Step 4: Commit**
  ```bash
  git add .githooks/pre-commit .claude/hooks/guard-bash.sh .claude/hooks/guard-files.sh docs/superpowers/
  git commit -m "chore: design doc for plain LiteLLM and hooks without make unit"
  ```

### Task 2: Plain stack (delete machinery, slim compose, env, and Makefile)

**Files:**
- Delete (`git rm -r -f`): `deploy/litellm/`, `deploy/tests/`, `entitlements/`, `gatewayctl/`, `mock_upstream/`, `tools/`, `tests/`, `scripts/backup.sh`, `scripts/restore.sh`, `scripts/failure-tests.sh`, `scripts/t10-scan-logs.sh`
- Rewrite: `deploy/compose.yaml`, `deploy/compose.local.yaml`, `deploy/compose.vm.yaml`, `deploy/env/local.env.example`, `deploy/env/vm.env.example`, `scripts/init-local.sh`, `Makefile`

**Interfaces:**
- Produces: compose service name `litellm` (was `litellm-a`). Make targets `hooks`, `init-local`, `up`, `down`, `ps`, `logs`, `config`. Task 3 documents exactly these.

- [ ] **Step 1: Delete** the paths above with `git rm -r -f`. `-f` is needed because `deploy/litellm/config.yaml` has an uncommitted change, which the owner accepted losing.
- [ ] **Step 2: Rewrite `deploy/compose.yaml`.** Keep:
  - `postgres` and `redis` unchanged.
  - Volume `pgdata`.

  Drop `litellm-b`, `tools`, and the `x-litellm` anchor (inline it). Service `litellm`:
  - **image:** the pinned digest from Global Constraints
  - **command:** `["--port", "4000"]`, no volume
  - **depends_on:** postgres and redis `service_healthy`
  - **healthcheck and restart policy:** same as today
  - **environment:** `LITELLM_MASTER_KEY`, `LITELLM_SALT_KEY`, and `DATABASE_URL`, each with `:?… belum diisi`. Also `REDIS_HOST: redis`, `REDIS_PORT: "6379"`, `REDIS_PASSWORD` (`:?`), `STORE_MODEL_IN_DB: "True"`, `LITELLM_MODE: PRODUCTION`, `LITELLM_LOG: INFO`, `JSON_LOGS: "True"`, and `LITELLM_LOCAL_MODEL_COST_MAP: "True"` (no cost-map download at startup).

  Comments are in English and say models, keys, and teams live in the DB and are managed in `/ui`.
- [ ] **Step 3: Slim the overlays.**
  - `compose.local.yaml`: only `litellm: ports: ["127.0.0.1:${LITELLM_PORT:-4000}:4000"]`.
  - `compose.vm.yaml`: only `litellm: ports: ["${LITELLM_PORT:-4000}:4000"]`.
- [ ] **Step 4: Update env.**
  - `local.env.example` and `vm.env.example`: drop the `OPENAI_*` lines. `vm.env.example` keeps `LITELLM_PORT` and its comment.
  - `init-local.sh`: stop writing the two `OPENAI_*` lines. Everything else, including the refuse-to-overwrite guard, stays.
- [ ] **Step 5: Rewrite `Makefile`.**
  - Keep `ENV ?= local` and the `COMPOSE` line unchanged.
  - Keep targets `hooks`, `init-local`, `up` (same flags, including `--remove-orphans`), `down`, `ps`, `logs`, and `config`.
  - Drop everything else: `TOOLS_IMAGE`, `FILE*`, `OPERATOR`, `GIT_SHA`, `HOST_UID`/`HOST_GID`, `CTL`, and the targets `tools-build`, `unit`, `plan`, `apply`, `ctl`, `backup`, `restore`, `test-failure`, `loadtest`, `test`, and `smoke`.
- [ ] **Step 6: Verify the config for both profiles.** Example env files stand in for the secret ones. Expected: both print nothing and exit 0, and the name is `llm-gateway-vm` with volume `llm-gateway-vm_pgdata`.
  ```sh
  for e in local vm; do docker compose -p llm-gateway-$e -f deploy/compose.yaml -f deploy/compose.$e.yaml --env-file deploy/env/$e.env.example config -q || echo FAIL $e; done
  docker compose -p llm-gateway-vm -f deploy/compose.yaml -f deploy/compose.vm.yaml --env-file deploy/env/vm.env.example config --format json | python3 -c 'import json,sys;c=json.load(sys.stdin);print(c["name"],c["volumes"]["pgdata"]["name"],sorted(c["services"]))'
  # llm-gateway-vm llm-gateway-vm_pgdata ['litellm', 'postgres', 'redis']
  ! git grep -n -E 'OPENAI_API|LLM_HOST|LLM_ADMIN_HOST|config\.yaml|gatewayctl|litellm-[ab]' -- deploy Makefile scripts && echo clean
  sh -n scripts/init-local.sh && echo ok
  ```
- [ ] **Step 7: Verify the local stack.** Docker needs to run outside the sandbox.
  ```sh
  make up                        # exit 0; old litellm-a/b, mock-upstream, and tools containers removed as orphans
  make ps                        # litellm, postgres, redis all healthy
  curl -fsS http://127.0.0.1:4000/health/liveliness            # "I'm alive!"
  curl -s -o /dev/null -w '%{http_code}\n' -L http://127.0.0.1:4000/ui/   # 200
  make logs ARGS=litellm | grep -c 'coordination_redis: using a standalone Redis built from REDIS_'   # >= 1
  make logs ARGS=litellm | grep -c 'stays in-memory'                                                  # 0
  ```
- [ ] **Step 8: Commit**
  ```bash
  git add -A deploy Makefile scripts entitlements gatewayctl mock_upstream tools tests
  git commit -m "chore: plain LiteLLM stack without config.yaml, gatewayctl, or tests"
  ```

### Task 3: Docs (README, CLAUDE.md) and removal of old docs

**Files:**
- Delete (`git rm -r`): `docs/` except `docs/superpowers/` (`docs/README.md` is already deleted in the working tree; stage it)
- Rewrite: `README.md`, `CLAUDE.md`

**Interfaces:**
- Consumes: service name `litellm` and the make targets from Task 2.

- [ ] **Step 1: Delete the old docs**: `git rm -r docs/fase-0-1-pilot docs/fase-2-vm-production docs/panduan docs/referensi docs/README.md`
- [ ] **Step 2: Rewrite `README.md` in Indonesian.** Sections:
  1. **What this is:** plain LiteLLM + Postgres + Redis, configured in `/ui`.
  2. **Running locally:** `make init-local` once, then `make up`, then open `http://127.0.0.1:4000/ui`. Log in with username `admin` and the `LITELLM_MASTER_KEY` password.
  3. **VM:** copy `vm.env.example` to `vm.env`, then `chmod 600` and `make up ENV=vm`. **Upgrading from the old layout:** remove `OPENAI_API_KEY`, `OPENAI_API_BASE`, `LLM_HOST`, and `LLM_ADMIN_HOST` from `vm.env`, but do not change `LITELLM_SALT_KEY`. Do not `down -v`, because the existing data stays in `llm-gateway-vm_pgdata`.
  4. **After the first `up` on the VM:** in the UI, create models named exactly `company-fast`, `company-coding`, and `company-reasoning`, with the OpenAI key and per-token prices entered there, so existing virtual keys keep working.
  5. **Redis check:** `make logs ARGS=litellm | grep coordination_redis` must show `using a standalone Redis`. If you see `stays in-memory`, budget and rate limits are not shared.
  6. **Backup:** `docker compose -p llm-gateway-vm -f deploy/compose.yaml -f deploy/compose.vm.yaml --env-file deploy/env/vm.env exec -T postgres pg_dump -U litellm -Fc litellm > litellm-$(date +%F).dump`
  7. **Conscious limitations** (from the design doc's "Konsekuensi" section): no `fail_closed_budget_enforcement`, prices and logging settings live in the UI, no Prometheus `/metrics`, no file audit trail.
- [ ] **Step 3: Rewrite `CLAUDE.md`.** Keep the `Larangan` items that still apply:
  - no printing or committing secrets (master key, salt key, Postgres/Redis passwords, virtual keys)
  - `deploy/env/*.env` and `var/` never committed
  - `LITELLM_SALT_KEY` never changed, and `init-local` refuses to overwrite
  - never `LITELLM_LOG=DEBUG`
  - no direct writes to LiteLLM's Postgres tables
  - no `down -v` or volume removal
  - no `--no-verify`
  - no push without the owner

  Replace the sources-of-truth list with the design doc path. "Cara kerja" becomes: configuration happens in `/ui`, the host needs only Docker and make, and run `make hooks` once per clone. Drop every entitlements, gatewayctl, test, and threshold (T03, T09, T13, T16) item and the fail-closed config items. Keep the `Konvensi` section.
- [ ] **Step 4: Verify** that no stale references remain.
  ```sh
  ! git grep -n -E 'gatewayctl|entitlements|make (plan|apply|test|unit|loadtest|backup|restore)|litellm-a|config\.yaml|OPENAI_API' -- README.md CLAUDE.md && echo clean
  git ls-files | sort
  # expected: .claude/hooks/*, .claude/settings.json, .githooks/pre-commit, .gitignore, CLAUDE.md, Makefile, README.md,
  #           deploy/compose{,.local,.vm}.yaml, deploy/env/{local,vm}.env.example, docs/superpowers/**, scripts/init-local.sh
  ```
- [ ] **Step 5: Commit**
  ```bash
  git add -A docs README.md CLAUDE.md
  git commit -m "docs: README and CLAUDE.md for plain LiteLLM configured via UI"
  ```
