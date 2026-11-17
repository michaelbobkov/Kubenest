# ADR-0001: Hetzner Cloud + k3s, Demo-Image podinfo

Datum: 2026-11-15 · Status: akzeptiert

## Kontext
Gefordert ist ein Projekt mit Terraform, Ansible, Helm und GitOps. Jedes Werkzeug soll
eine klare, nicht überlappende Rolle haben; Kosten und Komplexität sollen niedrig sein.

## Entscheidung
- **Hetzner Cloud** als Plattform (günstige VMs, offizieller Terraform-Provider).
- **k3s** als Kubernetes-Distribution, installiert per **Ansible** (keine Managed-K8s-Abhängigkeit,
  Ansible hat damit eine echte Aufgabe: Härtung + Installation).
- k3s wird **nicht** per `curl | sh` installiert, sondern als Release-Binary mit
  SHA256-Prüfung und eigener systemd-Unit (Supply-Chain, OWASP A03/A08).
- 1 Control Plane + n Worker (Default 2). Integrierte Komponenten Traefik/ServiceLB werden
  genutzt statt zusätzlicher Load Balancer (Minimalismus).
- **Demo-Workload:** `ghcr.io/stefanprodan/podinfo` (etabliertes Demo-Image mit Health-Endpoints),
  damit kein eigener Anwendungscode/Container-Build nötig ist.

## Alternativen
- AWS EKS / Azure AKS: höhere Kosten, Ansible kaum nötig.
- kubeadm: mehr Betriebsaufwand als k3s.
- Hetzner-Load-Balancer: zusätzliche Kosten; bei Bedarf später ergänzbar.

## Konsequenzen
- Control Plane ist Single Point of Failure (für Demo/Lernzwecke akzeptiert). HA:
  `control_plane_count = 3` + embedded etcd als spätere Erweiterung.
- Trivy meldet KSV-0125 (MEDIUM, „untrusted registry") für `ghcr.io/stefanprodan/podinfo`.
  Bewusst akzeptiert über `.trivyignore`, befristet bis 2027-05-15; bei eigenem Image entfällt die Ausnahme.
- staging und production teilen sich einen Cluster (Namespaces). Für echte Produktion
  eigener Cluster je Umgebung (Terraform-Workspaces bzw. eigene tfvars).
