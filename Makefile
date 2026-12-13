SHELL := /bin/bash
.PHONY: test lint build up down smoke load tf-validate plan deploy evidence destroy integration container-test
export GOCACHE ?= $(CURDIR)/.cache/go-build
export GOPATH ?= $(CURDIR)/.cache/gopath
export GOTOOLCHAIN := go1.26.12

test:
	go test ./...
	go test -race ./...
	python3 -m unittest discover -s tests -p 'test_*.py'
lint:
	test -z "$$(gofmt -l cmd internal)"
	go vet ./...
build:
	mkdir -p bin
	go build -trimpath -o bin/gateway ./cmd/gateway
	go build -trimpath -o bin/mock ./cmd/mock
integration: build
	python3 scripts/local-integration.py
container-test:
	python3 scripts/container-integration.py
up:
	docker compose up --build -d --wait
down:
	docker compose down
smoke:
	bash scripts/smoke.sh
load:
	k6 run tests/load.js
tf-validate:
	terraform fmt -check -recursive infra
	terraform -chdir=infra/bootstrap init -backend=false -input=false
	terraform -chdir=infra/bootstrap validate
	terraform -chdir=infra/environments/demo init -backend=false -input=false
	terraform -chdir=infra/environments/demo validate
plan:
	terraform -chdir=infra/environments/demo plan -out=demo.tfplan
deploy:
	terraform -chdir=infra/environments/demo apply demo.tfplan
evidence:
	bash scripts/collect-evidence.sh
destroy:
	terraform -chdir=infra/environments/demo plan -destroy -out=destroy.tfplan
	terraform -chdir=infra/environments/demo apply destroy.tfplan
