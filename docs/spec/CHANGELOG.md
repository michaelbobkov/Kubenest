# Changelog der Spezifikation

## 2026-11-15 – v0.1.0
- Initiale Spezifikation: Terraform (Hetzner), Ansible (k3s), Helm (webapp), GitOps (Argo CD).
- ADR-0001 Hetzner Cloud + k3s, ADR-0002 GitOps mit Argo CD.
- Tests: 11 Terraform-Runs, Ansible-Render/Preflight (T-AN-01…04), 21 helm-unittest, 13 GitOps-Policy-Tests,
  kubeconform je Umgebung – alle grün. T-AN-05 (e2e gegen echten Cluster) bleibt `planned`.
- Security-Ausnahme KSV-0125 (MEDIUM) befristet bis 2027-05-15 (ADR-0001).
