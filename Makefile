# project10 – Kurzbefehle (Linux/macOS/WSL). Secrets kommen aus .env.
SHELL := /bin/bash
.ONESHELL:
.SHELLFLAGS := -euo pipefail -c
-include .env
export

TF := terraform -chdir=terraform
ANSIBLE := cd ansible && uv run
KUBECONFORM_CRDS := https://raw.githubusercontent.com/datreeio/CRDs-catalog/main/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json

.PHONY: help setup test lint tf-test ansible-test helm-test gitops-test security \
        infra-plan infra-apply inventory configure kubeconfig argocd-ui set-repo destroy

help: ## Diese Hilfe
	@grep -E '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  %-14s %s\n", $$1, $$2}'

setup: ## Python-Tools installieren (uv) und Terraform initialisieren
	uv sync --frozen
	$(TF) init -backend=false -input=false

# ---------- Tests & Gates ----------
test: lint tf-test ansible-test helm-test gitops-test ## Alle Tests

lint: ## yamllint, terraform fmt, tflint, ansible-lint, helm lint
	uv run yamllint --strict .
	$(TF) fmt -check -recursive
	cd terraform && tflint --init && tflint
	$(ANSIBLE) ansible-lint
	helm lint --strict charts/webapp

tf-test: ## terraform validate + test (Mock-Provider)
	$(TF) validate
	$(TF) test

ansible-test: ## Syntax-Check + Render-/Preflight-Tests
	$(ANSIBLE) ansible-playbook -i inventory/hosts.example.yml --syntax-check site.yml
	$(ANSIBLE) ansible-playbook -i localhost, tests/render.yml

helm-test: ## helm-unittest + kubeconform je Umgebung
	helm unittest charts/webapp
	for env in staging production; do
	  helm template webapp charts/webapp -n webapp-$$env -f gitops/envs/$$env/values.yaml | kubeconform -strict -summary -
	done

gitops-test: ## Argo-CD-Manifeste validieren + Policy-Tests
	kubeconform -strict -summary -schema-location default -schema-location '$(KUBECONFORM_CRDS)' gitops/apps
	uv run pytest tests/gitops

security: ## gitleaks + Trivy IaC-Scan
	gitleaks dir . --redact --no-banner
	trivy config --severity HIGH,CRITICAL --exit-code 1 .

# ---------- Betrieb ----------
infra-plan: ## Terraform-Plan
	$(TF) init -input=false
	$(TF) plan -out=tfplan

infra-apply: ## Geprüften Plan anwenden
	$(TF) apply tfplan

inventory: ## Ansible-Inventory aus Terraform erzeugen
	$(TF) output -raw ansible_inventory > ansible/inventory/hosts.yml

configure: inventory ## Server härten, k3s + Argo CD installieren
	$(ANSIBLE) ansible-playbook site.yml

kubeconfig: ## Hinweis zur kubeconfig
	@echo "export KUBECONFIG=$(CURDIR)/.secrets/kubeconfig"

argocd-ui: ## Argo-CD-UI unter https://localhost:8080 (Passwort wird ausgegeben)
	export KUBECONFIG=$(CURDIR)/.secrets/kubeconfig
	kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo
	kubectl -n argocd port-forward svc/argocd-server 8080:443

set-repo: ## Repo-URL in gitops/apps setzen: make set-repo REPO=https://github.com/<user>/project10.git
	test -n "$(REPO)"
	sed -i "s#https://github.com/CHANGE-ME/project10.git#$(REPO)#g" gitops/apps/*.yaml
	grep -n "repoURL\|sourceRepos" -A1 gitops/apps/*.yaml

destroy: ## Infrastruktur löschen (Protection vorher mit enable_protection=false deaktivieren)
	$(TF) destroy
