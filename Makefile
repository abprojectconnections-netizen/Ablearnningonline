# Makefile for common developer tasks
API_DIR=ab-learning-api
# deployments/docker is legacy (not used); local stack: ab-learning-api/docker-compose.yml

.PHONY: up build api-run api-build seed migrate test fmt

up:
	cd $(API_DIR) && docker compose up --build -d

build:
	cd $(API_DIR) && docker compose build

api-run:
	cd $(API_DIR) && go run ./cmd/api

api-build:
	cd $(API_DIR) && go build -o bin/ab-api ./cmd/api

# LEGACY targets: the old seed files and DSN no longer match the system.
# Migrations and demo data are applied by the API at start-up.
seed migrate:
	@echo "Not used any more. Migrations and dev seed run when the API starts:"
	@echo "  cd $(API_DIR) && make up       # start MySQL + API + Mailpit"
	@echo "  cd $(API_DIR) && make reseed   # wipe the LOCAL database and start again"
	@exit 1

test:
	go test ./...

fmt:
	go fmt ./...
