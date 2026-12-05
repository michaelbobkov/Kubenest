# Komponente: gitops (Argo CD)

## 1. Zweck
Deklarativer Soll-Zustand der Anwendungen im Cluster. Argo CD synchronisiert
`gitops/apps/` (App-of-Apps): AppProject `webapp` und je eine Application für
`staging` und `production`, die das Chart `charts/webapp` mit den Values aus
`gitops/envs/<env>/values.yaml` ausrollen.
**Nicht:** Installation von Argo CD selbst (→ configuration).

## 2. Verbindungen
| Richtung | System | Protokoll | Zweck | sync/async | Auth |
|----------|--------|-----------|-------|-----------|------|
| ausgehend (Argo CD) | Git-Repo | HTTPS | Manifeste lesen | async (Polling 3 min / Webhook) | public bzw. Repo-Secret |
| ausgehend (Argo CD) | Kube-API | HTTPS | apply/prune | async | Argo-CD-ServiceAccount, eingeschränkt über AppProject |

```mermaid
graph LR
  Root[root-app] --> Proj[AppProject webapp]
  Root --> S[webapp-staging]
  Root --> P[webapp-production]
  S -->|charts/webapp + envs/staging| NS1[ns webapp-staging]
  P -->|charts/webapp + envs/production| NS2[ns webapp-production]
```

## 3. Technologien
Argo CD v3.6.4 (CRDs `argoproj.io/v1alpha1`), kubeconform 0.8.0 mit CRD-Schemas aus
dem datreeio CRDs-catalog, pytest + PyYAML (Policy-Tests, Versionen in `uv.lock`).

## 4. Struktur
```text
gitops/
  apps/
    project-webapp.yaml       # AppProject (sync-wave -1)
    webapp-staging.yaml       # Application staging
    webapp-production.yaml    # Application production
  envs/
    staging/values.yaml
    production/values.yaml
tests/gitops/test_gitops.py   # Policy-/Contract-Tests
```

## 5. API
Argo-CD-CRDs: `AppProject`, `Application`. Promotion = PR auf `gitops/envs/production/values.yaml`.

## 6. Datenmodell
Git ist Source of Truth; Argo CD hält nur Cache/Status.

## 7. Konfiguration
`repoURL` steht in den Manifesten (Platzhalter `https://github.com/CHANGE-ME/project10.git`,
ersetzen mit `make set-repo REPO=<url>`).

## 8. Sicherheit
- AppProject: nur dieses Repo als Quelle, nur Namespaces `webapp-staging`/`webapp-production`
  im lokalen Cluster als Ziel, cluster-weit nur `Namespace` erlaubt.
- Namespaces mit Pod-Security-Labels `restricted` (enforce/audit/warn) über `managedNamespaceMetadata`.
- `selfHeal` verhindert Drift durch manuelle Änderungen; `prune` entfernt Verwaistes.
- Produktiv-Änderungen nur über PR + Review (Branch-Protection).

## 9. Performance
Automatischer Sync mit Retry (Backoff 5 s → max. 3 min, 5 Versuche).

## 10. Tests
| ID | Ebene | Prüft | Anforderung | Status |
|----|-------|-------|-------------|--------|
| T-GO-01 | contract | Manifeste gültig gegen Argo-CD-CRD-Schemas (kubeconform strict) | Schnittstelle | green |
| T-GO-02 | policy | Alle Applications: automated `prune` + `selfHeal`, Retry | X-06 / Drift | green |
| T-GO-03 | policy | Namespaces mit PSS `restricted` | X-05 | green |
| T-GO-04 | contract | Chart-Pfad und valueFiles existieren; einheitliche `repoURL`; im AppProject erlaubt | Schnittstelle | green |
| T-GO-05 | policy | AppProject beschränkt Ziele/Cluster-Ressourcen; Apps nutzen Projekt `webapp` | A01 | green |
| T-GO-06 | policy | production: ≥ 2 Replikas, `targetRevision` kein `HEAD` | Verfügbarkeit | green |
| T-GO-07 | policy | Jede Umgebung pinnt das Image per sha256-Digest | X-04 / A08 | green |

## 11. Workflows
`ci.yml` Job `gitops`: kubeconform (T-GO-01) + `pytest tests/gitops` (T-GO-02…06).

## 12. Observability
Argo-CD-UI (port-forward), `argocd app list`, Argo-CD-Metriken (Prometheus).

## 13. Changelog
- 2026-11-15 – Initiale Version.
- 2026-12-05 – Image per Digest gepinnt (T-GO-07).
