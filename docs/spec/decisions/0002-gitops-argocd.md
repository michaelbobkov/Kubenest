# ADR-0002: GitOps mit Argo CD (App-of-Apps, Mono-Repo)

Datum: 2026-11-15 · Status: akzeptiert

## Kontext
Deployments sollen ausschließlich über Git erfolgen, nachvollziehbar und ohne
Cluster-Credentials in der CI.

## Entscheidung
- **Argo CD** (Pull-Modell). Bootstrap über den in k3s integrierten Helm-Controller
  (`HelmChart`-Manifeste in `/var/lib/rancher/k3s/server/manifests`), geschrieben von Ansible.
  Kein zusätzliches Helm-Binary oder Python-Kubernetes-Client auf den Nodes nötig.
- **App-of-Apps:** Root-Application (Chart `argocd-apps`) zeigt auf `gitops/apps/`.
  Dort liegen AppProject + je eine Application pro Umgebung.
- **Mono-Repo:** Chart (`charts/webapp`) und Umgebungs-Values (`gitops/envs/*`) im selben Repo;
  Applications referenzieren die Values relativ zum Chart-Pfad.
- Promotion staging → production per Pull Request auf `gitops/envs/production/values.yaml`.
- Argo-CD-UI wird nicht öffentlich exponiert (Zugriff per `kubectl port-forward`).

## Alternativen
- Flux CD: gleichwertig; Argo CD gewählt wegen UI und AppProject-RBAC.
- Push-Deployments aus CI (`helm upgrade`): erfordert Cluster-Credentials in der CI (abgelehnt).
- Getrennte Config-Repos: sauberer bei vielen Teams, für dieses Projekt unnötig.

## Konsequenzen
- Repo-URL muss vor dem Bootstrap gesetzt werden (`GITOPS_REPO_URL`, `make set-repo`).
- Private Repos benötigen ein Repository-Secret in Argo CD (siehe README).
