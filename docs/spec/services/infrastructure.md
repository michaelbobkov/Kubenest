# Komponente: infrastructure (Terraform)

## 1. Zweck
Erstellt alle Hetzner-Cloud-Ressourcen für den k3s-Cluster: privates Netz, Cloud-Firewall,
SSH-Key, Placement Group, 1 Control-Plane-VM und n Worker-VMs inkl. cloud-init
(Admin-User `ops`, SSH-Härtung). Liefert ein Ansible-Inventory als Output.
**Nicht:** Software-Installation auf den VMs (→ configuration), Kubernetes-Objekte (→ gitops).

## 2. Verbindungen
| Richtung | System | Protokoll | Zweck | sync/async | Auth |
|----------|--------|-----------|-------|-----------|------|
| ausgehend | Hetzner Cloud API | HTTPS | Ressourcen verwalten | sync | API-Token `HCLOUD_TOKEN` (Env) |
| ausgehend | S3-kompatibler Backend-Speicher (optional) | HTTPS | Remote State | sync | Access Key (Env) |
| Output → | configuration | Datei (`ansible/inventory/hosts.yml`) | Inventory | – | – |

```mermaid
graph LR
  TF[Terraform] -->|HTTPS| HAPI[Hetzner API]
  TF -->|output ansible_inventory| INV[ansible/inventory/hosts.yml]
```

## 3. Technologien
| Name | Version | Zweck | Geprüft |
|------|---------|-------|---------|
| Terraform | 1.17.3 (Constraint `>= 1.17.0, < 2.0.0`) | IaC | 2026-11-15, `git ls-remote hashicorp/terraform` |
| hetznercloud/hcloud | 1.71.0 (`~> 1.71`) | Provider | 2026-11-15, `git ls-remote` + Lockfile |
| tflint | 0.66.0 | Lint | 2026-11-15 |
Keine weiteren Provider (Inventory wird als String-Output erzeugt statt über `hashicorp/local`).

## 4. Struktur
```text
terraform/
  versions.tf            # Terraform-/Provider-Constraints, Backend (partial config)
  providers.tf           # hcloud-Provider (Token aus HCLOUD_TOKEN)
  variables.tf           # Eingaben inkl. Validierung (fail fast)
  network.tf             # Netz + Subnetz
  firewall.tf            # Cloud-Firewall
  servers.tf             # SSH-Key, Placement Group, Control Plane, Worker
  outputs.tf             # IPs, Kube-API-Endpoint, Ansible-Inventory
  templates/cloud-init.yaml.tftpl
  backend.hcl.example    # Vorlage Remote State (ohne Secrets)
  terraform.tfvars.example
  .tflint.hcl
  tests/*.tftest.hcl     # terraform test mit mock_provider (ohne Cloud-Zugriff)
```

## 5. API (Ein-/Ausgaben)
Eingaben (`variables.tf`): `cluster_name`, `location`, `network_zone`, `image`,
`control_plane_server_type`, `agent_server_type`, `agent_count` (0–10), `admin_cidrs`
(Pflicht, mindestens /8 IPv4 bzw. /32 IPv6), `ssh_public_key` (Pflicht, ed25519/ecdsa/rsa),
`network_cidr`, `subnet_cidr`, `enable_protection` (Default `true`), `labels`.
Ausgaben: `control_plane_ipv4`, `agent_ipv4`, `kube_api_endpoint`, `ansible_inventory`.

## 6. Datenmodell
Terraform-State (enthält IPs, keine Secrets außer Provider-intern). Remote State auf
S3-kompatiblem Speicher (z. B. Hetzner Object Storage) mit Versionierung empfohlen;
`terraform.tfstate*` ist gitignored.

## 7. Konfiguration
| Variable (Env) | Pflicht | Zweck |
|----------------|---------|-------|
| `HCLOUD_TOKEN` | ja | Hetzner API-Token (Read/Write, nur für dieses Projekt) |
| `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` | nur bei Remote State | S3-Backend |
| `TF_VAR_ssh_public_key`, `TF_VAR_admin_cidrs` | alternativ zu tfvars | Eingaben |

## 8. Sicherheit
- S: SSH/Kube-API nur aus `admin_cidrs` (Validierung verbietet „überall"). cloud-init:
  `PermitRootLogin no`, `PasswordAuthentication no`, Admin-User `ops` mit Key.
- T: Delete-/Rebuild-Protection der Control Plane standardmäßig aktiv.
- I: Interner Cluster-Verkehr über privates Netz; Hetzner-Firewall filtert nur das öffentliche Interface.
- E: Keine Root-Anmeldung; sudo nur für `ops`.
- OWASP: A01, A02, A05 (keine String-Konkatenation in Shell – cloud-init deklarativ).

## 9. Performance
Placement Group `spread` (Ausfall eines Hosts trifft max. eine VM). Servertypen variabel.

## 10. Tests
| ID | Ebene | Prüft | Anforderung | Status |
|----|-------|-------|-------------|--------|
| T-TF-01 | unit (`terraform test`) | `admin_cidrs` mit `0.0.0.0/0` oder `::/0` wird abgelehnt | X-03 | green |
| T-TF-02 | unit | Firewall: 22/6443 nur aus `admin_cidrs`, 80/443 öffentlich, ICMP, sonst nichts | X-03 | green |
| T-TF-03 | unit | `agent_count` Worker, alle im privaten Netz mit IP im Subnetz | Funktion | green |
| T-TF-04 | unit | Delete-/Rebuild-Protection Control Plane per Default aktiv | Sicherheit T | green |
| T-TF-05 | unit | cloud-init: Root-Login und Passwort-Login aus, User `ops` | X-03 | green |
| T-TF-06 | unit | Output `ansible_inventory` enthält Gruppen `k3s_server`/`k3s_agent`, private IPs, `ansible_user: ops` | Schnittstelle | green |
| T-TF-07 | unit | `agent_count` außerhalb 0–10 wird abgelehnt | X-02 | green |
| T-TF-08 | unit | ungültiger `ssh_public_key` wird abgelehnt | X-02 | green |
| T-TF-09 | unit | alle Server hängen an der Firewall und der Placement Group | X-03 | green |
| T-TF-10 | unit | zu breite `admin_cidrs` (`x.x.x.x/0`, Aufteilung in /1, IPv6 /3) werden abgelehnt | X-03 | green |
| G-TF-01 | lint | `terraform fmt -check`, `terraform validate`, `tflint` | Qualität | green |
| G-TF-02 | security | Trivy config scan (HIGH/CRITICAL blockiert) | A02 | green |

Tests laufen mit `mock_provider "hcloud"` – keine Cloud-Kosten, kein Token nötig.

## 11. Workflows
`ci.yml` Job `terraform`: fmt → init (`-backend=false`) → validate → tflint → test.
`security.yml`: Trivy config, gitleaks. `apply` nur manuell (Admin, Plan-Review).

## 12. Observability
Hetzner-Konsole/Metriken; Labels `project`, `cluster`, `role` auf allen Ressourcen.

## 13. Changelog
- 2026-11-15 – Initiale Version.
- 2026-12-05 – Security-Fix: `admin_cidrs`-Prüfung ließ z. B. `10.0.0.0/0` oder zwei /1-Netze durch. Terraform 1.17.3, hcloud 1.71.0.
