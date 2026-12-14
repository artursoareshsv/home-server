.DEFAULT_GOAL := up
.NOTPARALLEL: up

COMPOSE := docker compose --env-file .env
MEDIA := $(COMPOSE) -f compose/media/compose.yaml
EDGE := $(COMPOSE) -f compose/edge/compose.yaml
DNS := $(COMPOSE) -f compose/dns/compose.yaml

.PHONY: up validate legacy-check network up-dns up-media up-edge status logs down

up:
	$(MAKE) validate
	$(MAKE) legacy-check
	$(MAKE) network
	$(MAKE) up-dns
	$(MAKE) up-media
	$(MAKE) up-edge
	$(MAKE) status

validate:
	./scripts/compose-new.sh config

legacy-check:
	@if [ -n "$$($(COMPOSE) --profile cloudflare ps -q)" ]; then \
		echo "The existing root deployment is still running."; \
		echo "Stop it with: docker compose --profile cloudflare down"; \
		exit 1; \
	fi

network:
	./scripts/compose-new.sh network

up-dns:
	$(DNS) up -d

up-media:
	$(MEDIA) up -d

up-edge:
	@if grep -q '^CLOUDFLARE_TUNNEL_TOKEN=.' .env; then \
		$(EDGE) --profile cloudflare up -d; \
	else \
		$(EDGE) up -d; \
	fi

status:
	$(DNS) ps
	$(MEDIA) ps
	$(EDGE) ps

logs:
	$(DNS) logs --tail=100
	$(MEDIA) logs --tail=100
	$(EDGE) logs --tail=100

down:
	$(EDGE) down
	$(MEDIA) down
	$(DNS) down
