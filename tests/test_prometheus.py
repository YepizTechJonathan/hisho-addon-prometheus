"""Prometheus add-on tests. Run with Hisho's venv at the repository's top:
~/code/hisho/.venv/bin/python -m pytest -q"""
import json
import subprocess
from pathlib import Path

import pytest
import yaml

from hisho import addon_store, addons, fleet_power, maintenance  # noqa: F401
from hisho.addon_testing import AUTH, TOKEN, Recorder

HERE = Path(__file__).resolve().parents[1]


def ctx_for(addon):
    return addons.Context(addon, resolve=lambda name: f"value-of-{name}")


def test_manifest_is_valid_and_readme_matches(addon):
    assert addons.validate_manifest(addon.manifest) == []
    assert addon_store.readme_problems(HERE) == []


def test_install_finishes_without_a_site_url_and_hands_the_address_to_hisho():
    """A fresh machine has no site_url: the install stopped on its very last line (set -u, 2026-10-29)."""
    import re
    install = (Path(__file__).resolve().parents[1] / "bin" / "install.sh").read_text()
    assert re.findall(r"\$\{HISHO_OPT_SITE_URL[^}]*\}", install) == ["${HISHO_OPT_SITE_URL:-}"]
    assert 'echo "HISHO_SET site_url=${site}"' in install


def test_prometheus_keeps_the_fleets_app_numbers_from_core():
    import yaml
    cfg = yaml.safe_load((HERE / "prometheus.yml").read_text())
    job = next(j for j in cfg["scrape_configs"] if j["job_name"] == "hisho-apps")
    assert job["metrics_path"] == "/api/app-stats/metrics" and job["honor_labels"] is True
    assert job["authorization"]["credentials_file"] == "@TOKEN@"            # Core's own token file, never a value
    assert job["static_configs"][0]["targets"] == ["127.0.0.1:@CORE_PORT@"]
    assert "@CORE_PORT@" in (HERE / "bin/install.sh").read_text() and "@TOKEN@" in (HERE / "bin/install.sh").read_text()


def test_grafana_is_tailnet_only_and_provisioned():
    import json
    import yaml
    ini = (HERE / "grafana/grafana.ini").read_text()
    assert "http_addr = 127.0.0.1" in ini and "allow_sign_up = false" in ini and "org_role = Viewer" in ini
    assert "admin_password = $__file{" in ini                               # the password never sits in the file
    ds = yaml.safe_load((HERE / "grafana/provisioning/datasources/hisho.yaml").read_text())["datasources"][0]
    assert ds["uid"] == "hisho-prometheus" and ds["url"] == "http://127.0.0.1:@PORT@"
    dash = json.loads((HERE / "grafana/dashboards/hisho-apps.json").read_text())
    assert dash["uid"] == "hisho-apps"
    exprs = [t["expr"] for p in dash["panels"] for t in p.get("targets") or []]
    assert any("hisho_app_stat" in e for e in exprs) and any("node_cpu_seconds_total" in e for e in exprs)
    assert all(t["datasource"]["uid"] == "hisho-prometheus" for p in dash["panels"] for t in p.get("targets") or [])
    sh = (HERE / "bin/grafana.sh").read_text()
    assert "sha256sum -c" in sh and "--value-file" in sh and "cat \"$d/admin-password\"" not in sh


def test_every_panel_query_has_its_own_id():
    import json
    dash = json.loads((HERE / "grafana/dashboards/hisho-apps.json").read_text())
    for p in dash["panels"]:
        ids = [t["refId"] for t in p.get("targets") or []]
        assert len(ids) == len(set(ids)), p["title"]


def test_the_machines_dashboard_uses_hishos_machine_label():
    import json
    dash = json.loads((HERE / "grafana/dashboards/hisho-machines.json").read_text())
    text = json.dumps(dash)
    assert dash["uid"] == "hisho-machines" and "$job" not in text and "${ds_prometheus}" not in text
    assert [v["name"] for v in dash["templating"]["list"]] == ["machine"] and 'machine=\\"$machine\\"' in text
