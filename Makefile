# Profile: local or vm.
ENV ?= local
COMPOSE = docker compose -p llm-gateway-$(ENV) -f deploy/compose.yaml -f deploy/compose.$(ENV).yaml --env-file deploy/env/$(ENV).env

.PHONY: init-local up down ps logs config hooks scan

# Enable the versioned pre-commit hook in .githooks (secret, path and syntax checks).
hooks:
	git config core.hooksPath .githooks

# Random local secrets; refuses to overwrite an existing deploy/env/local.env.
init-local:
	sh scripts/init-local.sh

# --remove-orphans: drops containers of services no longer in the compose files (old replicas, mock upstream, tools).
up:
	$(COMPOSE) up -d --build --wait --wait-timeout 300 --remove-orphans

# Keeps volumes: keys, teams and spend live in them.
down:
	$(COMPOSE) down

ps:
	$(COMPOSE) ps

# make logs ARGS='-f litellm'
logs:
	$(COMPOSE) logs $(ARGS)

# Validate only (-q): the rendered config would contain secrets.
config:
	$(COMPOSE) config -q

# Trivy vulnerability scan of every image in the compose files (HIGH/CRITICAL, fixable only).
# Report only; make scan STRICT=1 exits non-zero on findings. The vulnerability DB cache lives in var/.
TRIVY_IMAGE ?= aquasec/trivy:latest
STRICT ?= 0
scan:
	@mkdir -p var/trivy-cache
	@for img in $$($(COMPOSE) config --images | sort -u); do \
		echo "==> $$img"; \
		docker run --rm -v "$(CURDIR)/var/trivy-cache:/root/.cache/trivy" $(TRIVY_IMAGE) image \
			--scanners vuln --severity HIGH,CRITICAL --ignore-unfixed --exit-code $(STRICT) "$$img" || rc=1; \
	done; exit $${rc:-0}
