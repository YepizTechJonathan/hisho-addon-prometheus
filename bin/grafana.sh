#!/usr/bin/env bash
# Grafana next to Prometheus (option grafana: true), run from bin/install.sh in this folder. Downloads the pinned
# release (checked against its sha256), keeps it under ~/.local/share/hisho/grafana, provisions the Hisho Prometheus
# data source and Hisho's dashboards from grafana/, runs it as a user unit on 127.0.0.1 and publishes it on the
# tailnet. Viewers need no login (tailnet only, like Prometheus); the admin password is made here once, kept in a
# 0600 file and saved in Infisical as HISHO_GRAFANA_<MACHINE>_ADMIN_PASSWORD (its value is never printed).
set -euo pipefail
d=~/.local/share/hisho/grafana
v=${HISHO_OPT_GRAFANA_VERSION}
port=${HISHO_OPT_GRAFANA_PORT:-3007}
https_port=${HISHO_OPT_GRAFANA_HTTPS_PORT:-15443}
mkdir -p "$d/data" "$d/logs" "$d/plugins" "$d/provisioning/datasources" "$d/provisioning/dashboards" "$d/dashboards"
if [ ! -x "$d/grafana-v$v/bin/grafana" ]; then
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  curl -fsSL -m 600 -o "$tmp/g.tgz" "https://dl.grafana.com/oss/release/grafana-$v.linux-amd64.tar.gz"
  echo "${HISHO_OPT_GRAFANA_SHA256}  $tmp/g.tgz" | sha256sum -c --quiet
  tar -xzf "$tmp/g.tgz" -C "$tmp"
  rm -rf "$d/grafana-v$v"
  mv "$tmp"/grafana-v"$v" "$d/grafana-v$v" 2>/dev/null || mv "$tmp"/grafana-"$v" "$d/grafana-v$v"
fi
ln -sfn "grafana-v$v" "$d/current"
if [ ! -s "$d/admin-password" ]; then
  ( umask 077; python3 -c 'import secrets; print(secrets.token_urlsafe(24))' > "$d/admin-password" )
  key="HISHO_GRAFANA_$(hostname -s | tr '[:lower:]-' '[:upper:]_')_ADMIN_PASSWORD"
  ~/.local/bin/hisho secret put "$key" --value-file "$d/admin-password" --note "Grafana admin login on $(hostname -s) (Prometheus add-on)" >/dev/null 2>&1 \
    && echo "Grafana admin password saved in Infisical as $key" \
    || echo "Grafana admin password is in $d/admin-password (0600); Infisical didn't take it: save it as $key"
fi
chmod 600 "$d/admin-password"
dns=$(tailscale status --json 2>/dev/null | python3 -c 'import json,sys; print(json.load(sys.stdin)["Self"]["DNSName"].rstrip("."))' 2>/dev/null || true)
root="${dns:+https://${dns}:${https_port}/}"
root="${root:-http://127.0.0.1:${port}/}"
sub() { sed -e "s#@DATA@#${d}#g" -e "s#@PORT@#${HISHO_OPT_PORT}#g" -e "s#@GRAFANA_PORT@#${port}#g" -e "s#@ROOT_URL@#${root}#g" "$1"; }
sub grafana/grafana.ini > "$d/grafana.ini"
sub grafana/provisioning/datasources/hisho.yaml > "$d/provisioning/datasources/hisho.yaml"
sub grafana/provisioning/dashboards/hisho.yaml > "$d/provisioning/dashboards/hisho.yaml"
install -m 644 grafana/dashboards/*.json "$d/dashboards/"
install -m 644 grafana/hisho-grafana.service ~/.config/systemd/user/hisho-grafana.service
systemctl --user daemon-reload
systemctl --user enable hisho-grafana.service >/dev/null
systemctl --user restart hisho-grafana.service || { journalctl --user -u hisho-grafana.service -n 15 --no-pager >&2; exit 1; }
for i in $(seq 1 45); do
  curl -s -m 3 -o /dev/null "http://127.0.0.1:${port}/api/health" && break
  sleep 2
done
curl -s -m 5 -o /dev/null -w "grafana local: %{http_code}\n" "http://127.0.0.1:${port}/api/health"
tailscale serve --bg --https="${https_port}" "http://127.0.0.1:${port}" >/dev/null 2>&1 \
  || sudo -n tailscale serve --bg --https="${https_port}" "http://127.0.0.1:${port}" >/dev/null 2>&1 \
  || echo "not on the tailnet yet: Grafana answers on this machine only (127.0.0.1:${port})"
[ -n "$dns" ] && echo "HISHO_SET grafana_url=https://${dns}:${https_port}/d/hisho-apps" && echo "HISHO_SET grafana_dashboard=Hisho apps"
true
