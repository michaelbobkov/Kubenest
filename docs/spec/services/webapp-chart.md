# Komponente: webapp-chart (Helm)

## 1. Zweck
Helm-Chart `charts/webapp` für die Demo-Web-App (podinfo). Gehärtete Defaults, per
Values pro Umgebung konfigurierbar (Replikas, Ingress-Host, Ressourcen, Nachricht).
**Nicht:** Cluster-weite Ressourcen (keine CRDs, kein ClusterRole).

## 2. Verbindungen
| Richtung | System | Protokoll | Zweck | sync/async | Auth |
|----------|--------|-----------|-------|-----------|------|
| eingehend | Traefik (Namespace `kube-system`) | HTTP 9898 | Ingress-Traffic | sync | NetworkPolicy |
| ausgehend | kube-dns | UDP/TCP 53 | DNS | sync | NetworkPolicy |
| Eingang | gitops | Helm-Values | Umgebungs-Konfiguration | – | – |

```mermaid
graph LR
  Traefik -->|HTTP 9898| Pod[webapp Pod]
  Pod -->|DNS 53| DNS[kube-dns]
```

## 3. Technologien
| Name | Version | Zweck | Geprüft |
|------|---------|-------|---------|
| Helm | 4.3.2 | Templating | 2026-11-15 |
| helm-unittest | 1.3.0 | Unit-Tests | 2026-11-15 |
| kubeconform | 0.8.0 | Schema-Validierung | 2026-11-15 |
| podinfo | 6.17.0 | Demo-Image (`appVersion`) | 2026-11-15, `git ls-remote stefanprodan/podinfo` |

## 4. Struktur
```text
charts/webapp/
  Chart.yaml
  values.yaml              # gehärtete Defaults
  values.schema.json       # Validierung der Values (fail fast beim Rendern)
  templates/
    _helpers.tpl  deployment.yaml  service.yaml  serviceaccount.yaml
    ingress.yaml  networkpolicy.yaml  pdb.yaml  hpa.yaml  NOTES.txt
  tests/*_test.yaml        # helm-unittest
```

## 5. API (Values)
| Key | Default | Beschreibung |
|-----|---------|--------------|
| `replicaCount` | 2 | ignoriert bei `autoscaling.enabled` |
| `image.repository` / `tag` / `digest` | podinfo / `""`→appVersion / `""` | `latest` ist per Schema verboten; `digest` hat Vorrang |
| `message` | `"Hello from project10"` | UI-Nachricht (`PODINFO_UI_MESSAGE`) |
| `resources` | req 50m/64Mi, lim 500m/128Mi | Pflicht laut Schema |
| `ingress.enabled/className/host/tls` | false/traefik/""/{} | TLS-Secret-Name optional |
| `networkPolicy.enabled` / `ingressNamespace` | true / `kube-system` | default-deny + Freigaben |
| `podDisruptionBudget.enabled/minAvailable` | true/1 | nur bei > 1 Replika gerendert |
| `autoscaling.*` | disabled, 2–5, CPU 80 % | HPA (autoscaling/v2) |

## 6. Datenmodell
Zustandslos. `emptyDir` für `/tmp` und `/data` (wegen read-only Root-FS).

## 7. Konfiguration
Ausschließlich über Values (keine Secrets nötig).

## 8. Sicherheit
- Pod: `runAsNonRoot`, `runAsUser/Group 65532`, `fsGroup 65532`, `seccompProfile: RuntimeDefault`.
- Container: `allowPrivilegeEscalation: false`, `readOnlyRootFilesystem: true`, `capabilities.drop: [ALL]`.
- `automountServiceAccountToken: false` (Pod und ServiceAccount).
- NetworkPolicy: Ingress nur aus `ingressNamespace` auf Port `http`, Egress nur DNS.
- Image-Tag `latest` verboten; Digest-Pinning unterstützt.
- Erfüllt Pod Security Standard `restricted`.

## 9. Performance
Requests/Limits, Readiness-/Liveness-Probes (`/readyz`, `/healthz`), optional HPA,
PDB, `topologySpreadConstraints` über Nodes.

## 10. Tests
| ID | Ebene | Prüft | Anforderung | Status |
|----|-------|-------|-------------|--------|
| T-HC-01 | unit | Pod-/Container-securityContext (restricted) | X-05 | green |
| T-HC-02 | unit | `automountServiceAccountToken: false` | X-05 | green |
| T-HC-03 | unit | Requests/Limits gesetzt | X-05 / D | green |
| T-HC-04 | unit | Image-Tag = appVersion, Digest überschreibt | X-04 | green |
| T-HC-05 | unit | NetworkPolicy default-deny + Freigaben | X-05 | green |
| T-HC-06 | unit | NetworkPolicy abschaltbar | Funktion | green |
| T-HC-07 | unit | Ingress aus per Default; an mit Host + TLS | Funktion | green |
| T-HC-08 | unit | PDB bei > 1 Replika, nicht bei 1 | Verfügbarkeit | green |
| T-HC-09 | unit | HPA an → Deployment ohne `replicas` | Funktion | green |
| T-HC-10 | unit | Schema lehnt `image.tag: latest` ab | X-04 | green |
| T-HC-11 | unit | Probes konfiguriert | Verfügbarkeit | green |
| T-HC-12 | contract | Chart mit staging-/production-Values rendert und ist gültig (kubeconform, strict) | Schnittstelle gitops | green |
| T-HC-13 | unit | Schema lehnt schreibbares Root-FS, zusätzliche/fehlende Capability-Drops, `Unconfined`, UID 0 ab | X-05 | green |
| G-HC-01 | lint | `helm lint --strict` | Qualität | green |

## 11. Workflows
`ci.yml` Job `helm`: lint → unittest → template + kubeconform je Umgebung.

## 12. Observability
podinfo stellt `/metrics` (Prometheus) bereit; Logs strukturiert (JSON) auf stdout.

## 13. Changelog
- 2026-11-15 – Initiale Version.
- 2026-12-05 – Values-Schema verschärft (T-HC-13), helm-unittest 1.3.0.
