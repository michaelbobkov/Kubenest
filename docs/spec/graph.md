# Verbindungsgraph

```mermaid
graph LR
  Admin[Admin-Rechner] -->|terraform apply / HTTPS API| HAPI[Hetzner Cloud API]
  Admin -->|SSH 22, nur admin_cidrs| CP
  Admin -->|Kube-API 6443, nur admin_cidrs| CP
  HAPI -->|erstellt| CP[k3s Control Plane]
  HAPI -->|erstellt| W[k3s Worker 1..n]
  W -->|privates Netz 10.0.1.0/24, 6443| CP
  CP -->|Pull Release + SHA256| GH[GitHub Releases k3s]
  subgraph Cluster[k3s-Cluster]
    Argo[Argo CD] -->|HTTPS git fetch| Repo[(Git-Repo)]
    Argo -->|apply| App[webapp staging/production]
    Traefik[Traefik Ingress] -->|HTTP 9898| App
  end
  User[Benutzer] -->|HTTPS 443 / HTTP 80| Traefik
  CI[GitHub Actions] -->|lint, test, scan| Repo
```

Regeln:
- Keine Zyklen. Argo CD **zieht** aus Git (Pull-Modell); CI hat keinen Cluster-Zugriff.
- Synchrone Kette maximal: Benutzer → Traefik → webapp (2 Sprünge).
- Jede neue Kante muss in den betroffenen Komponenten-Specs begründet werden.
