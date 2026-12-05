# project10 – Globale Spezifikation

Stand: 2026-12-05 · Status: v0.2.0

## 1. Ziel und Grenzen

**Ziel:** Ein reproduzierbares Plattform-Projekt, das eine Beispiel-Web-App auf einem
selbst verwalteten Kubernetes-Cluster (k3s) in der Hetzner Cloud betreibt – vollständig
als Code:

| Schicht | Werkzeug | Verantwortung |
|--------|----------|---------------|
| Infrastruktur | **Terraform** | Netz, Firewall, SSH-Key, Placement Group, VMs (Control Plane + Worker) |
| Konfiguration | **Ansible** | OS-Härtung, k3s-Installation (Binary mit Checksumme), Bootstrap von Argo CD |
| Paketierung | **Helm** | Chart `webapp` (Deployment, Service, Ingress, NetworkPolicy, PDB, HPA) |
| Auslieferung | **GitOps / Argo CD** | Git ist Source of Truth; App-of-Apps synchronisiert `staging` und `production` |

**Nicht im Umfang:**
- Eigener Anwendungscode / Container-Build (Demo-Image `podinfo`, siehe ADR-0001).
- Managed Datenbanken, Object Storage für Anwendungsdaten.
- Multi-Cluster, HA-Control-Plane (erweiterbar, siehe ADR-0001 „Konsequenzen").
- Automatisches `terraform apply` aus CI (bewusst manuell, siehe Abschnitt 8).

## 2. Komponenten („Services")

| Name | Zweck | Sprache/Tool | Typ | Spezifikation |
|------|-------|--------------|-----|---------------|
| infrastructure | Hetzner-Ressourcen | Terraform (HCL) | IaC | [services/infrastructure.md](services/infrastructure.md) |
| configuration | Server-Härtung, k3s, Argo-CD-Bootstrap | Ansible (YAML/Jinja2) | Config-Mgmt | [services/configuration.md](services/configuration.md) |
| webapp-chart | Helm-Chart der Demo-App | Helm (YAML/Go-Templates) | Workload | [services/webapp-chart.md](services/webapp-chart.md) |
| gitops | Argo-CD-Applications, Umgebungs-Values | Argo CD (YAML) | Delivery | [services/gitops.md](services/gitops.md) |

Laufzeit-Systeme: k3s (Kubernetes inkl. Traefik-Ingress, ServiceLB, Flannel), Argo CD.

## 3. Technologie-Stack (geprüfte, aktuelle stabile Versionen)

Prüfdatum: **2026-12-05**, Methode: `git ls-remote --tags` gegen das offizielle Repo
(stabile Tags, ohne alpha/beta/rc), k3s zusätzlich über `https://update.k3s.io/v1-release/channels` (Kanal `stable`).

| Komponente | Version | Wo verwendet |
|-----------|---------|--------------|
| Terraform | 1.17.3 | `terraform/versions.tf` (`>= 1.17.0, < 2.0.0`), CI |
| Provider `hetznercloud/hcloud` | 1.71.0 | `terraform/versions.tf` (`~> 1.71`) + `.terraform.lock.hcl` |
| k3s | v1.37.3+k3s1 (Kanal stable) | `ansible/group_vars/all.yml` |
| Argo CD | v3.6.4 (Chart `argo-cd` 10.20.4) | `ansible/roles/gitops_bootstrap/defaults` |
| Chart `argocd-apps` | 2.0.10 | `ansible/roles/gitops_bootstrap/defaults` |
| Helm | 4.3.2 | CI (lokal: Image `helmunittest/helm-unittest:4.3.2-1.3.0`) |
| helm-unittest | 1.3.0 | CI, Chart-Tests |
| ansible-core | 2.22.1 | `pyproject.toml` / `uv.lock` |
| ansible-lint | 26.11.1 | `pyproject.toml` / `uv.lock` |
| yamllint | 1.38.0 | `pyproject.toml` / `uv.lock` |
| uv | 0.13.13 | Python-Toolchain (Ansible/Lint) |
| kubeconform | 0.8.0 | CI, Manifest-Validierung |
| tflint | 0.66.0 | CI |
| Trivy | 0.77.0 | CI (IaC-, Abhängigkeits- und Image-Scan) |
| gitleaks | 8.30.1 | CI + pre-commit |
| actionlint | 1.7.12 | CI (Workflow-Lint) |
| podinfo (Demo-Image) | 6.17.0 | `charts/webapp/Chart.yaml` (`appVersion`) |
| OS-Image | Ubuntu 24.04 LTS (`ubuntu-24.04`) | `terraform/variables.tf` |

GitHub Actions sind per Commit-SHA gepinnt (Tag als Kommentar), siehe `.github/workflows/`.

## 4. Verbindungsgraph

Siehe [graph.md](graph.md).

## 5. Querschnittsanforderungen

| ID | Anforderung |
|----|-------------|
| X-01 | **Keine Secrets im Repo.** Alle Secrets (`HCLOUD_TOKEN`, `K3S_TOKEN`, Backend-Credentials) kommen aus der Umgebung (`.env`, nie committet) bzw. aus dem CI-Secret-Store. `.env.example` enthält nur Namen. |
| X-02 | **Fail fast:** Terraform-Variablen werden validiert; Ansible bricht ab, wenn Pflicht-Variablen fehlen oder zu schwach sind. |
| X-03 | **Least privilege:** Admin-Zugriff (SSH 22, Kube-API 6443) nur aus `admin_cidrs`; `0.0.0.0/0`/`::/0` sind dort verboten. Root-Login per SSH deaktiviert. |
| X-04 | **Supply Chain:** Versionen gepinnt (Provider-Lockfile, `uv.lock`, Chart-Versionen, Image-Tags, Action-SHAs); k3s-Binary wird gegen offizielle SHA256-Summe geprüft. |
| X-05 | **Kubernetes-Härtung:** Pod Security Standard `restricted` für App-Namespaces, NetworkPolicy default-deny + gezielte Freigaben, Non-Root, read-only Root-FS, keine Privilege Escalation, Ressourcen-Limits. |
| X-06 | **Audit & Nachvollziehbarkeit:** Jede Änderung am Cluster-Zustand über Git (PR + Review). Kube-API-Audit-Log auf der Control Plane. |
| X-07 | **Verschlüsselung:** Kubernetes-Secrets at rest verschlüsselt (`secrets-encryption`), Cluster-intern TLS (k3s Default), Ingress mit TLS konfigurierbar. |

## 6. Bedrohungsmodell (Kurzfassung)

Vertrauensgrenzen: Internet ↔ Hetzner-Firewall ↔ Nodes; Admin-Rechner ↔ SSH/Kube-API;
Git-Repo ↔ Argo CD; CI ↔ Repo.

| STRIDE | Bedrohung | Maßnahme | Test/Gate |
|--------|-----------|----------|-----------|
| S | Fremder meldet sich per SSH an | Nur Key-Auth, kein Root-Login, SSH nur aus `admin_cidrs` | T-TF-01/02, T-AN-01 |
| T | Manipuliertes k3s-Binary | SHA256-Prüfung gegen Release-Checksum | T-AN-02 (Lint/Review), Code |
| T | Drift durch manuelle `kubectl`-Änderungen | Argo CD `selfHeal: true`, `prune: true` | T-GO-02 |
| R | Unklare Cluster-Änderungen | Git-History + Kube-API-Audit-Log | T-AN-03 |
| I | Secrets im Repo/Images | gitleaks, `.gitignore`, Secrets-Encryption at rest | Security-Workflow |
| D | Pod verbraucht Node-Ressourcen | Requests/Limits Pflicht (Schema), PDB | T-HC-03, T-HC-08 |
| E | Container-Ausbruch / Rechteausweitung | PSS restricted, non-root, drop ALL caps, seccomp | T-HC-01/02, T-GO-03 |
| E | Laterale Bewegung im Cluster | NetworkPolicy default-deny, SA-Token nicht gemountet | T-HC-05/06 |

OWASP Top 10:2025 Bezug (Infrastruktur): A01 (Firewall/RBAC/AppProject), A02 (Härtung,
Trivy-IaC-Scan), A03 (Pinning, Lockfiles, SHA-Actions), A04 (TLS, Secrets-Encryption),
A08 (Checksummen, GitOps-Integrität), A09 (Audit-Log), A10 (fail closed: default-deny).

## 7. Umgebungen

| Umgebung | Wo | Namespace | Values | Sync |
|----------|----|-----------|--------|------|
| local/CI | Docker-Container (Tests) | – | – | – |
| staging | k3s-Cluster | `webapp-staging` | `gitops/envs/staging/values.yaml` | automatisch |
| production | k3s-Cluster | `webapp-production` | `gitops/envs/production/values.yaml` | automatisch nach PR-Merge |

`.env`-Dateien: `.env` (lokal, gitignored) nach Vorlage `.env.example`.

## 8. Nicht-funktionale Anforderungen

- Provisionierung eines neuen Clusters (Terraform + Ansible) in < 15 min.
- Webapp: 2 Replikas in production, PDB `minAvailable: 1` → Node-Wartung ohne Ausfall.
- p95-Latenz der Demo-App < 100 ms im Cluster (podinfo, nicht Teil der Tests).
- `terraform apply` erfolgt manuell durch Admins (Plan-Review), App-Deployments ausschließlich über GitOps.

## 9. Entscheidungen

- [ADR-0001 Hetzner Cloud + k3s](decisions/0001-hetzner-k3s.md)
- [ADR-0002 GitOps mit Argo CD (App-of-Apps, Mono-Repo)](decisions/0002-gitops-argocd.md)
- [ADR-0003 Befristete Ausnahme für Schwachstellen im Demo-Image](decisions/0003-image-schwachstellen.md)
