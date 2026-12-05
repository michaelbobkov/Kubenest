# Kubenest

**Ein gehärteter k3s-Cluster in der Hetzner Cloud – komplett als Code.**
Terraform baut die Infrastruktur, Ansible installiert Kubernetes, Helm paketiert die App, Argo CD rollt sie per GitOps aus.

> Technischer Bezeichner: `project10` (Ordnername sowie Präfix für Cluster- und Cloud-Ressourcen). Der Anzeigename „Kubenest" ändert daran nichts.

```mermaid
graph LR
  TF[Terraform] -->|VMs, Netz, Firewall| H[Hetzner Cloud]
  TF -->|Inventory| AN[Ansible]
  AN -->|Härtung, k3s, Argo CD| K[k3s-Cluster]
  Git[(Git-Repo)] -->|Pull| Argo[Argo CD]
  Argo -->|Helm-Chart webapp| K
```

## Inhalt

- [Überblick](#überblick)
- [Voraussetzungen](#voraussetzungen)
- [Schnellstart](#schnellstart)
- [GitOps-Workflow](#gitops-workflow)
- [Tests und Quality Gates](#tests-und-quality-gates)
- [Sicherheit](#sicherheit)
- [Aufräumen](#aufräumen)

## Überblick

| Schicht | Werkzeug | Ordner | Aufgabe |
|---------|----------|--------|---------|
| Infrastruktur | Terraform | [terraform/](terraform/) | Netz, Firewall, SSH-Key, Placement Group, Control Plane + Worker, cloud-init |
| Konfiguration | Ansible | [ansible/](ansible/) | Server-Härtung, k3s (Binary mit SHA256-Prüfung), Argo-CD-Bootstrap |
| Paketierung | Helm | [charts/webapp/](charts/webapp/) | Gehärtetes Chart (podinfo) mit Schema und Unit-Tests |
| Auslieferung | GitOps / Argo CD | [gitops/](gitops/) | AppProject, Applications für staging und production, Umgebungs-Values |

Weitere Ordner: [docs/spec/](docs/spec/) (Spezifikation, Graph, ADRs, Testlisten) und [.github/workflows/](.github/workflows/) (CI und Security-Scans).

## Voraussetzungen

- Hetzner-Cloud-Projekt mit API-Token und ein SSH-Key (ed25519)
- Terraform ≥ 1.17, Helm 4, kubectl, [uv](https://docs.astral.sh/uv/) (installiert Ansible aus `uv.lock`)
- Ansible läuft nicht nativ unter Windows → **WSL** (oder Linux/macOS) verwenden
- Ein Git-Repo (z. B. GitHub), auf das Argo CD zugreifen kann
- Für `make test` / `make security` lokal zusätzlich: tflint, kubeconform, helm-unittest-Plugin, trivy, gitleaks
  (oder einfach die GitHub-Actions-Workflows nutzen)

## Schnellstart

**1. Konfiguration** – Werte eintragen: `HCLOUD_TOKEN`, `K3S_TOKEN`, `GITOPS_REPO_URL`, `TF_VAR_*`.

```bash
cp .env.example .env
```

**2. Setup** und eigenes Repo eintragen:

```bash
make setup
```

```bash
make set-repo REPO=https://github.com/<user>/project10.git
```

Danach committen und pushen – Argo CD liest das Repo, nicht deinen lokalen Stand.

**3. Cluster aufbauen:**

```bash
make infra-plan
```

```bash
make infra-apply
```

```bash
make configure
```

`make configure` erzeugt das Inventory aus Terraform, härtet die Server, installiert k3s und Argo CD.
Die kubeconfig landet in `.secrets/kubeconfig` (gitignored). Argo CD synchronisiert danach `gitops/apps/`
und legt `webapp-staging` und `webapp-production` an.

**4. Prüfen:**

```bash
make argocd-ui
```

```bash
kubectl --kubeconfig .secrets/kubeconfig -n webapp-staging port-forward svc/webapp 8080:80
```

## GitOps-Workflow

1. Änderung am Chart oder an `gitops/envs/staging/values.yaml` per Pull Request → CI prüft → Merge.
2. Argo CD rollt staging automatisch aus (`prune` + `selfHeal`).
3. Promotion: Pull Request auf `gitops/envs/production/values.yaml` (z. B. `image.tag` anheben).

Privates Repo: in Argo CD ein Repository-Secret anlegen (Deploy-Key oder Token, nur Lesezugriff).

## Tests und Quality Gates

| Bereich | Befehl | Inhalt |
|---------|--------|--------|
| Terraform | `make tf-test` | 14 `terraform test`-Runs mit Mock-Provider (kein Token nötig) |
| Ansible | `make ansible-test` | Syntax-Check, Render-/Policy-Tests, Preflight-Negativtests |
| Helm | `make helm-test` | 26 helm-unittest-Tests, kubeconform je Umgebung |
| GitOps | `make gitops-test` | kubeconform gegen Argo-CD-CRDs, 15 pytest-Policy-Tests |
| Lint | `make lint` | yamllint, terraform fmt, tflint, ansible-lint (production), helm lint |
| Security | `make security` | gitleaks, Trivy IaC-Scan (HIGH/CRITICAL blockiert); CI zusätzlich Abhängigkeits- und Image-Scan |

`make test` führt alle Tests aus; dieselben Gates laufen in GitHub Actions (`ci.yml`, `security.yml`).

## Sicherheit

- SSH und Kube-API nur aus `admin_cidrs` (Terraform verbietet `0.0.0.0/0`), kein Root-Login, nur Key-Auth
- k3s mit `secrets-encryption`, `protect-kernel-defaults` und API-Audit-Log
- Pods: non-root, read-only Root-FS, keine Capabilities, seccomp, NetworkPolicy default-deny, Pod Security Standard `restricted`
- Versionen gepinnt: Provider-Lockfile, `uv.lock`, Chart-Versionen, Image-Digests, Action-SHAs; Renovate hält sie aktuell
- Secrets nur aus `.env` bzw. CI-Secrets – nie im Repo

Details: [docs/spec/SPEC.md](docs/spec/SPEC.md).

## Aufräumen

Die Control Plane ist standardmäßig gegen Löschen geschützt – Schutz zuerst abschalten:

```bash
terraform -chdir=terraform apply -var enable_protection=false
```

```bash
make destroy
```
