#!/usr/bin/env bash
# Puts node_exporter on the machine it runs on, or takes it off. Core pipes this over SSH:
#   bash -s -- install <version> <sha256> <port> [<darwin-arm64 sha256>]      bash -s -- remove
# A user unit (no root; on a Mac a launchd agent), bound to the machine's tailnet address only, so only the tailnet
# (Prometheus on the Core machine) can read it. Binaries stay in ~/.local/share/hisho/node_exporter.
set -euo pipefail
d=~/.local/share/hisho/node_exporter
unit=~/.config/systemd/user/hisho-node-exporter.service
export XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}
mac=; [ "$(uname -s)" = Darwin ] && mac=1
agent=~/Library/LaunchAgents/hisho.node-exporter.plist
old_agent=~/Library/LaunchAgents/tech.$(printf 'ye%s' piz).hisho.node-exporter.plist   # its name before 0.4.5
if [ -n "$mac" ] && [ -f "$old_agent" ]; then
  launchctl bootout "gui/$(id -u)" "$old_agent" 2>/dev/null || true
  rm -f "$old_agent"
fi
if [ "${1:-}" = remove ] && [ -n "$mac" ]; then
  launchctl bootout "gui/$(id -u)" "$agent" 2>/dev/null || true
  rm -f "$agent"
  echo "node_exporter removed (binaries kept in $d)"
  exit 0
fi
if [ "${1:-}" = remove ]; then
  systemctl --user disable --now hisho-node-exporter.service 2>/dev/null || true
  rm -f "$unit"
  systemctl --user daemon-reload
  echo "node_exporter removed (binaries kept in $d)"
  exit 0
fi
[ "${1:-}" = install ] || { echo "usage: install <version> <sha256> <port> | remove" >&2; exit 2; }
v=$2 sha=$3 port=$4
if [ -n "$mac" ]; then   # a Mac Hashira (Apple silicon): the darwin-arm64 build, its own checksum
  [ "$(uname -m)" = arm64 ] || { echo "only Apple silicon Macs are supported" >&2; exit 1; }
  sha=${5:-}; { [ -n "$sha" ] && [ "$sha" != - ]; } || { echo "no darwin-arm64 checksum given" >&2; exit 1; }
  build=darwin-arm64 ts=$(command -v tailscale || echo /Applications/Tailscale.app/Contents/MacOS/Tailscale)
  check() { shasum -a 256 -c --quiet; }
else
  [ "$(uname -m)" = x86_64 ] || { echo "only x86_64 is supported" >&2; exit 1; }
  build=linux-amd64 ts=$(command -v tailscale || true)
  check() { sha256sum -c --quiet; }
fi
[ -n "$ts" ] && [ -x "$ts" ] || { echo "tailscale is not installed here" >&2; exit 1; }
mkdir -p "$d"
if [ ! -x "$d/node_exporter-$v" ]; then
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  curl -fsSL -m 120 -o "$tmp/ne.tgz" \
    "https://github.com/prometheus/node_exporter/releases/download/v$v/node_exporter-$v.$build.tar.gz"
  echo "$sha  $tmp/ne.tgz" | check
  tar -xzf "$tmp/ne.tgz" -C "$tmp"
  install -m 755 "$tmp/node_exporter-$v.$build/node_exporter" "$d/node_exporter-$v"
fi
ln -sfn "node_exporter-$v" "$d/node_exporter"
if [ -n "$mac" ]; then
  flags=""   # the darwin build has no wifi, processes or systemd collectors
else
  flags="--no-collector.wifi --collector.processes --collector.tcpstat --collector.interrupts --collector.systemd"
fi
cat > "$d/run.sh" <<EOF
#!/bin/sh
# Bind to this machine's tailnet address only (waits for Tailscale after a boot).
ip=\$("$ts" ip -4 2>/dev/null | head -n1)
[ -n "\$ip" ] || { echo "no tailnet address yet" >&2; exit 1; }
exec "$d/node_exporter" --web.listen-address="\$ip:$port" $flags
EOF
chmod 755 "$d/run.sh"
if [ -n "$mac" ]; then
  mkdir -p "$(dirname "$agent")"
  cat > "$agent" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>hisho.node-exporter</string>
  <key>ProgramArguments</key><array><string>$d/run.sh</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ThrottleInterval</key><integer>30</integer>
</dict></plist>
EOF
  launchctl bootout "gui/$(id -u)" "$agent" 2>/dev/null || true
  launchctl bootstrap "gui/$(id -u)" "$agent"
  sleep 3
  ip=$("$ts" ip -4 | head -n1)
  curl -s -m 5 -o /dev/null -w "node_exporter on $ip:$port: %{http_code}\n" "http://$ip:$port/metrics"
  exit 0
fi
mkdir -p "$(dirname "$unit")"
cat > "$unit" <<EOF
[Unit]
Description=node_exporter (Hisho Prometheus add-on; tailnet only)

[Service]
ExecStart=$d/run.sh
Restart=always
RestartSec=30

[Install]
WantedBy=default.target
EOF
systemctl --user daemon-reload
systemctl --user enable hisho-node-exporter.service >/dev/null
systemctl --user restart hisho-node-exporter.service
sleep 2
ip=$(tailscale ip -4 | head -n1)
curl -s -m 5 -o /dev/null -w "node_exporter on $ip:$port: %{http_code}\n" "http://$ip:$port/metrics"
