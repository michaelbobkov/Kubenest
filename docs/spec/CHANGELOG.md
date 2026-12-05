# Changelog der Spezifikation

## 2026-12-05 – v0.2.0
- Security-Fixes: `admin_cidrs`-Umgehung geschlossen, Values-Schema verschärft, Root-Application im
  eingeschränkten AppProject, Argo CD default-deny, Image-Digest gepinnt.
- Updates: Argo CD v3.6.4, k3s v1.37.3, Terraform 1.17.3, hcloud 1.71.0, Trivy 0.77.0, helm-unittest 1.3.0,
  uv 0.13.13, `uv.lock` aktualisiert.
- CI: Abhängigkeits- und Image-Scan in `security.yml`; ADR-0003.

## 2026-11-15 – v0.1.0
- Initiale Spezifikation: Terraform (Hetzner), Ansible (k3s), Helm (webapp), GitOps (Argo CD).
- ADR-0001 Hetzner Cloud + k3s, ADR-0002 GitOps mit Argo CD.
- Tests: 11 Terraform-Runs, Ansible-Render/Preflight (T-AN-01…04), 21 helm-unittest, 13 GitOps-Policy-Tests,
  kubeconform je Umgebung – alle grün. T-AN-05 (e2e gegen echten Cluster) bleibt `planned`.
- Security-Ausnahme KSV-0125 (MEDIUM) befristet bis 2027-05-15 (ADR-0001).
