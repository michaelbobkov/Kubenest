# ADR-0003: Befristete Ausnahme für Schwachstellen im Demo-Image

Datum: 2026-12-05 · Status: vorgeschlagen (Bestätigung durch Owner offen) · Owner: Plattform-Team · Frist: 2027-01-15

## Kontext
`trivy image` (0.77.0) meldet für `ghcr.io/stefanprodan/podinfo:6.17.0` (neueste Version) HIGH-Befunde
mit verfügbarem Fix im Upstream, keine CRITICAL:

| CVE | Paket | Fix |
|-----|-------|-----|
| CVE-2026-107494, CVE-2026-124709 | libssl3/libcrypto3 | 3.5.10-r0 |
| CVE-2026-140044 | busybox | 1.37.0-r32 |
| CVE-2026-116587 | go-jose/v4 | 4.1.6 |
| CVE-2026-78661 | golang.org/x/net | 0.62.0 |

## Entscheidung
Bis zur Frist akzeptiert (Demo-Workload, non-root, read-only FS, NetworkPolicy default-deny).
CI blockiert CRITICAL und berichtet HIGH.

## Konsequenzen
Bis zur Frist: auf neues podinfo-Release aktualisieren (Tag und Digest) oder das Image ersetzen.
Danach den Scan auf HIGH blockierend stellen. Für echte Produktion ist diese Ausnahme nicht geeignet.
