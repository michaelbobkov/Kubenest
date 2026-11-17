# project10 – Terraform · Ansible · Helm · GitOps

Ein k3s-Cluster in der Hetzner Cloud, komplett als Code. Die Demo-App wird per GitOps ausgerollt.

```mermaid
graph LR
  TF[Terraform] -->|VMs, Netz, Firewall| H[Hetzner Cloud]
  TF -->|Inventory| AN[Ansible]
  AN -->|Härtung, k3s, Argo CD| K[k3s-Cluster]
  Git[(Git-Repo)] -->|Pull| Argo[Argo CD]
  Argo -->|Helm-Chart webapp| K
```

| Ordner | Inhalt |
|--------|--------|
| [terraform/](terraform/) | Netz, Firewall, SSH-Key, Placement Group, Control Plane + Worker, cloud-init |
| [ansible/](ansible/) | Rollen `preflight`, `common`, `k3s_binary`, `k3s_server`, `k3s_agent`, `gitops_bootstrap` |
| [charts/webapp/](charts/webapp/) | Gehärtetes Helm-Chart (podinfo) mit Schema und Unit-Tests |
| [gitops/](gitops/) | Argo CD: AppProject, Applications (staging/production), Umgebungs-Values |
| [docs/spec/](docs/spec/) | Spezifikation, Graph, ADRs, Komponenten-Specs mit Testlisten |
| [.github/workflows/](.github/workflows/) | CI (Lint/Tests) und Security (gitleaks, Trivy) |

## Voraussetzungen

- Hetzner-Cloud-Projekt + API-Token, SSH-Key (ed25519)
- Terraform ≥ 1.17, Helm 4, kubectl, [uv](https://docs.astral.sh/uv/) (installiert Ansible aus `uv.lock`)
- Ansible läuft nicht nativ unter Windows → **WSL** verwenden (oder Linux/macOS)
- Ein Git-Repo (z. B. GitHub), auf das Argo CD zugreifen kann
- Für `make test`/`make security` lokal zusätzlich: tflint, kubeconform, helm-unittest-Plugin, trivy, gitleaks
  (oder einfach die GitHub-Actions-Workflows nutzen)

## Schnellstart

```bash
cp .env.example .env        # Werte eintragen (HCLOUD_TOKEN, K3S_TOKEN, GITOPS_REPO_URL, TF_VAR_*)
```

```bash
make setup
```

```bash
make set-repo REPO=https://github.com/<user>/project10.git
```

Danach committen und pushen – Argo CD liest das Repo, nicht deinen lokalen Stand.

```bash
make infra-plan
```

```bash
make infra-apply
```

```bash
make configure
```

```bash
make argocd-ui
```

`make configure` erzeugt das Inventory aus Terraform, härtet die Server, installiert k3s
(Binary mit SHA256-Prüfung) und Argo CD. Die kubeconfig landet in `.secrets/kubeconfig` (gitignored).
Argo CD synchronisiert dann `gitops/apps/` → `webapp-staging` und `webapp-production`.

App lokal aufrufen:

```bash
kubectl --kubeconfig .secrets/kubeconfig -n webapp-staging port-forward svc/webapp 8080:80
```

## GitOps-Workflow

1. Änderung am Chart oder an `gitops/envs/staging/values.yaml` per PR → CI prüft → Merge.
2. Argo CD rollt staging automatisch aus (`prune` + `selfHeal`).
3. Promotion: PR auf `gitops/envs/production/values.yaml` (z. B. `image.tag` anheben).

Privates Repo: in Argo CD ein Repository-Secret anlegen (Deploy-Key/Token, nur Lesezugriff).

## Tests und Quality Gates

| Bereich | Befehl | Inhalt |
|---------|--------|--------|
| Terraform | `make tf-test` | 11 `terraform test`-Runs mit Mock-Provider (kein Token nötig) |
| Ansible | `make ansible-test` | Syntax-Check, Render-/Policy-Tests, Preflight-Negativtests |
| Helm | `make helm-test` | 21 helm-unittest-Tests, kubeconform je Umgebung |
| GitOps | `make gitops-test` | kubeconform gegen Argo-CD-CRDs, 13 pytest-Policy-Tests |
| Lint | `make lint` | yamllint, terraform fmt, tflint, ansible-lint (production), helm lint |
| Security | `make security` | gitleaks, Trivy IaC-Scan (HIGH/CRITICAL blockiert) |

Ohne lokale Tools laufen dieselben Gates in GitHub Actions (`ci.yml`, `security.yml`).

## Sicherheit (Auszug)

- SSH und Kube-API nur aus `admin_cidrs` (Terraform verbietet `0.0.0.0/0`), kein Root-Login, nur Key-Auth
- k3s mit `secrets-encryption`, `protect-kernel-defaults`, API-Audit-Log
- Pods: non-root, read-only Root-FS, keine Capabilities, seccomp, NetworkPolicy default-deny, PSS `restricted`
- Versionen gepinnt: Provider-Lockfile, `uv.lock`, Chart-Versionen, Image-Digests, Action-SHAs; Renovate hält sie aktuell
- Secrets nur aus `.env` / CI-Secrets – nie im Repo

Details: [docs/spec/SPEC.md](docs/spec/SPEC.md).

## Aufräumen

```bash
terraform -chdir=terraform apply -var enable_protection=false
```

```bash
make destroy
```
