# Komponente: configuration (Ansible)

## 1. Zweck
Konfiguriert die von Terraform erstellten VMs: OS-Härtung, Kernel-Parameter, k3s-Server
und -Agents (Binary mit SHA256-Prüfung, systemd-Units), holt die kubeconfig und
bootstrapt Argo CD inkl. Root-Application (App-of-Apps).
**Nicht:** Ressourcen anlegen (→ infrastructure), App-Deployments (→ gitops).

## 2. Verbindungen
| Richtung | System | Protokoll | Zweck | sync/async | Auth |
|----------|--------|-----------|-------|-----------|------|
| ausgehend | alle Nodes | SSH 22 | Konfiguration | sync | SSH-Key, User `ops`, sudo |
| ausgehend (Node) | GitHub Releases | HTTPS | k3s-Binary + `sha256sum-amd64.txt` | sync | – (Checksumme) |
| ausgehend (Cluster) | argoproj.github.io/argo-helm | HTTPS | Argo-CD-Charts | sync | – (Version gepinnt) |
| Eingang | infrastructure | Datei | Inventory | – | – |

```mermaid
graph LR
  AN[Ansible] -->|SSH| CP[Control Plane]
  AN -->|SSH| W[Worker]
  CP -->|HTTPS| GH[GitHub Releases]
  W -->|HTTPS| GH
  CP -->|k3s helm-controller| ARGO[Argo CD]
```

## 3. Technologien
| Name | Version | Zweck | Geprüft |
|------|---------|-------|---------|
| ansible-core | 2.22.1 | Engine | 2026-11-15, `git ls-remote ansible/ansible`, `uv.lock` |
| ansible-lint | 26.11.1 | Lint | 2026-11-15, `uv.lock` |
| k3s | v1.37.3+k3s1 | Kubernetes | 2026-11-15, Kanal stable |
| Chart argo-cd | 10.20.4 (Argo CD v3.6.4) | GitOps-Controller | 2026-11-15, Chart.yaml im Tag |
| Chart argocd-apps | 2.0.10 | Root-Application | 2026-11-15 |
Nur Module aus `ansible.builtin` – **keine** zusätzlichen Collections.

## 4. Struktur
```text
ansible/
  ansible.cfg
  site.yml                    # Gesamtablauf
  inventory/hosts.example.yml # Beispiel; echtes hosts.yml kommt aus terraform output
  group_vars/all.yml          # Versionen, Pfade, Env-Lookups
  roles/
    preflight/                # Pflicht-Variablen prüfen (preflight_k3s_token, preflight_gitops_repo_url, preflight_k3s_version)
    common/                   # Pakete, unattended-upgrades, sshd-Härtung, sysctl
    k3s_server/               # Binary, config.yaml, Audit-Policy, systemd, kubeconfig
    k3s_agent/                # Binary, config.yaml, systemd
    k3s_binary/               # gemeinsamer Download mit Checksumme
    gitops_bootstrap/         # HelmChart-Manifeste argo-cd + argocd-apps
  tests/render.yml            # Render-/Policy-Test aller Templates (lokal, ohne Server)
```

## 5. API
Playbook `site.yml` (Plays: preflight → common → k3s_server → k3s_agent → gitops_bootstrap).
Tags: `common`, `k3s`, `gitops`.

## 6. Datenmodell
Erzeugt auf Nodes: `/etc/rancher/k3s/config.yaml` (0600), `/etc/rancher/k3s/audit-policy.yaml`,
`/var/log/k3s-audit/` (Rotation via apiserver-Args), lokal `.secrets/kubeconfig` (0600, gitignored).

## 7. Konfiguration
| Variable | Quelle | Pflicht | Zweck |
|----------|--------|---------|-------|
| `K3S_TOKEN` | Env | ja, ≥ 32 Zeichen | Cluster-Join-Token |
| `GITOPS_REPO_URL` | Env | ja, `https://…` | Repo für Argo CD |
| `GITOPS_TARGET_REVISION` | Env | nein (Default `main`) | Branch/Tag |

## 8. Sicherheit
- SSH: `PermitRootLogin no`, `PasswordAuthentication no`, `KbdInteractiveAuthentication no`,
  `X11Forwarding no`, `MaxAuthTries 3`; Konfig wird vor dem Reload mit `sshd -t` validiert.
- k3s: `secrets-encryption: true`, `protect-kernel-defaults: true`,
  `write-kubeconfig-mode: "0600"`, API-Audit-Log, Kommunikation über private IPs (`node-ip`, `flannel-iface`).
- Supply Chain: Binary-Download nur mit `checksum: sha256:<release-url>`.
- Preflight bricht ab bei fehlendem/zu kurzem Token oder Nicht-HTTPS-Repo-URL (fail fast).
- Argo CD: UI nicht exponiert, Dex deaktiviert, Ingress per NetworkPolicy default-deny.
- Root-Application läuft im AppProject `bootstrap` (nur dieses Repo, nur `AppProject`/`Application` im
  Namespace `argocd`). Restrisiko: Wer nach `main` mergen darf, kann weitere AppProjects definieren →
  Branch-Protection mit Review ist Pflicht.

## 9. Performance
Parallelität über `forks`; Facts-Caching nicht nötig. Idempotent (zweiter Lauf: 0 changed).

## 10. Tests
| ID | Ebene | Prüft | Anforderung | Status |
|----|-------|-------|-------------|--------|
| T-AN-01 | lint | `ansible-lint` (Profil `production`) ohne Befund | Qualität | green |
| T-AN-02 | static | `ansible-playbook --syntax-check site.yml` | Qualität | green |
| T-AN-03 | render | Templates gerendert: sshd-Härtung, k3s-Server (secrets-encryption, protect-kernel-defaults, audit, private node-ip), Agent nutzt private Server-IP, HelmCharts gepinnt + Repo-URL | X-03/X-04/X-06/X-07 | green |
| T-AN-04 | render | Preflight schlägt bei zu kurzem Token / http-Repo fehl | X-02 | green |
| T-AN-05 | e2e (manuell) | `site.yml` gegen echten Cluster, zweiter Lauf idempotent | Funktion | planned |
| T-AN-06 | render | Root-Application nutzt das eingeschränkte AppProject `bootstrap` | A01 | green |
| T-AN-07 | render | Argo CD: NetworkPolicies mit default-deny Ingress | X-05 | green |

## 11. Workflows
`ci.yml` Job `ansible`: `uv sync --frozen` → ansible-lint → syntax-check → render-test.

## 12. Observability
k3s-Logs via `journalctl -u k3s`/`k3s-agent`; API-Audit-Log `/var/log/k3s-audit/audit.log`.

## 13. Changelog
- 2026-11-15 – Initiale Version.
- 2026-12-05 – Argo CD v3.6.4 (Security-Advisories vom 2026-11-24), k3s v1.37.3, Projekt `bootstrap`, default-deny.
