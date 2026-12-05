"""Policy- und Contract-Tests für gitops/ (siehe docs/spec/services/gitops.md, T-GO-02 … T-GO-06)."""

from __future__ import annotations

import re
from pathlib import Path
from typing import Any

import pytest
import yaml

ROOT = Path(__file__).resolve().parents[2]
APPS_DIR = ROOT / "gitops" / "apps"
CHART_TEMPLATES = ROOT / "charts" / "webapp" / "templates"
IN_CLUSTER = "https://kubernetes.default.svc"
EXPECTED_ENVS = {"staging", "production"}

Manifest = dict[str, Any]


def _load_manifests() -> list[Manifest]:
    docs: list[Manifest] = []
    for path in sorted(APPS_DIR.glob("*.yaml")):
        docs.extend(d for d in yaml.safe_load_all(path.read_text(encoding="utf-8")) if d)
    return docs


MANIFESTS = _load_manifests()
APPLICATIONS = [m for m in MANIFESTS if m.get("kind") == "Application"]
PROJECTS = {m["metadata"]["name"]: m for m in MANIFESTS if m.get("kind") == "AppProject"}


def _app_id(app: Manifest) -> str:
    return str(app["metadata"]["name"])


def _env(app: Manifest) -> str:
    return str(app["metadata"]["labels"]["environment"])


def _values_files(app: Manifest) -> list[Path]:
    source = app["spec"]["source"]
    chart_dir = ROOT / source["path"]
    return [(chart_dir / f).resolve() for f in source.get("helm", {}).get("valueFiles", [])]


def _merged_values(app: Manifest) -> dict[str, Any]:
    merged: dict[str, Any] = {}
    for path in _values_files(app):
        merged.update(yaml.safe_load(path.read_text(encoding="utf-8")) or {})
    return merged


def test_one_application_per_environment() -> None:
    assert {_env(a) for a in APPLICATIONS} == EXPECTED_ENVS
    assert len(APPLICATIONS) == len(EXPECTED_ENVS)


@pytest.mark.parametrize("app", APPLICATIONS, ids=_app_id)
def test_t_go_02_automated_sync_with_prune_and_self_heal(app: Manifest) -> None:
    sync = app["spec"]["syncPolicy"]
    assert sync["automated"]["prune"] is True
    assert sync["automated"]["selfHeal"] is True
    assert sync["retry"]["limit"] >= 1
    assert "resources-finalizer.argocd.argoproj.io" in app["metadata"].get("finalizers", [])


@pytest.mark.parametrize("app", APPLICATIONS, ids=_app_id)
def test_t_go_03_namespace_enforces_pod_security_restricted(app: Manifest) -> None:
    sync = app["spec"]["syncPolicy"]
    assert "CreateNamespace=true" in sync["syncOptions"]
    labels = sync["managedNamespaceMetadata"]["labels"]
    for mode in ("enforce", "audit", "warn"):
        assert labels[f"pod-security.kubernetes.io/{mode}"] == "restricted"


@pytest.mark.parametrize("app", APPLICATIONS, ids=_app_id)
def test_t_go_04_chart_and_value_files_exist(app: Manifest) -> None:
    chart_dir = ROOT / app["spec"]["source"]["path"]
    assert (chart_dir / "Chart.yaml").is_file()
    files = _values_files(app)
    assert files, "Jede Application braucht eine Umgebungs-Values-Datei"
    for path in files:
        assert path.is_file(), f"valueFile fehlt: {path}"
        assert ROOT in path.parents, "valueFiles müssen im Repo liegen"
        assert path.parent.name == _env(app), "valueFile muss zur Umgebung passen"


def test_t_go_04_single_repo_url_allowed_by_project() -> None:
    repo_urls = {a["spec"]["source"]["repoURL"] for a in APPLICATIONS}
    assert len(repo_urls) == 1
    (repo_url,) = repo_urls
    assert repo_url.startswith("https://")
    assert repo_url in PROJECTS["webapp"]["spec"]["sourceRepos"]


@pytest.mark.parametrize("app", APPLICATIONS, ids=_app_id)
def test_t_go_05_application_uses_restricted_project(app: Manifest) -> None:
    assert app["spec"]["project"] == "webapp"
    dest = app["spec"]["destination"]
    assert dest["server"] == IN_CLUSTER
    assert dest["namespace"] == f"webapp-{_env(app)}"
    allowed = {(d["server"], d["namespace"]) for d in PROJECTS["webapp"]["spec"]["destinations"]}
    assert (dest["server"], dest["namespace"]) in allowed


def test_t_go_05_project_is_least_privilege() -> None:
    spec = PROJECTS["webapp"]["spec"]
    assert "*" not in spec["sourceRepos"]
    assert all("*" not in d["namespace"] and d["server"] == IN_CLUSTER for d in spec["destinations"])
    assert spec["clusterResourceWhitelist"] == [{"group": "", "kind": "Namespace"}]
    whitelisted = {e["kind"] for e in spec["namespaceResourceWhitelist"]}
    assert "*" not in whitelisted
    chart_kinds = {
        m.group(1)
        for t in CHART_TEMPLATES.glob("*.yaml")
        for m in re.finditer(r"^kind:\s*(\w+)", t.read_text(encoding="utf-8"), re.MULTILINE)
    }
    assert chart_kinds <= whitelisted, f"Nicht freigegebene Kinds: {chart_kinds - whitelisted}"


def test_t_go_05_project_is_synced_before_applications() -> None:
    annotations = PROJECTS["webapp"]["metadata"].get("annotations", {})
    assert int(annotations["argocd.argoproj.io/sync-wave"]) < 0


@pytest.mark.parametrize("app", APPLICATIONS, ids=_app_id)
def test_t_go_07_image_is_pinned_by_digest(app: Manifest) -> None:
    digest = _merged_values(app).get("image", {}).get("digest", "")
    assert re.fullmatch(r"sha256:[a-f0-9]{64}", digest)


def test_t_go_06_production_is_highly_available_and_pinned() -> None:
    (prod,) = [a for a in APPLICATIONS if _env(a) == "production"]
    assert prod["spec"]["source"]["targetRevision"] not in ("", "HEAD")
    values = _merged_values(prod)
    autoscaling = values.get("autoscaling", {})
    min_replicas = autoscaling.get("minReplicas", 0) if autoscaling.get("enabled") else values.get("replicaCount", 0)
    assert min_replicas >= 2
    assert values.get("image", {}).get("tag", "") != "latest"
