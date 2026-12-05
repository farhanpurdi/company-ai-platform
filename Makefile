# Profile: local or vm.
ENV ?= local
COMPOSE = docker compose -p llm-gateway-$(ENV) -f deploy/compose.yaml -f deploy/compose.$(ENV).yaml --env-file deploy/env/$(ENV).env

.PHONY: init-local up down ps logs config hooks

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
