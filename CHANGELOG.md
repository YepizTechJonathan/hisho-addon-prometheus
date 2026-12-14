# Changelog

## 0.4.5

- The Mac's node_exporter agent is now named `hisho.node-exporter`; the old agent is taken off when it is installed again or removed. Keeps the owner's names out of the add-on, so it can go in the disk image.

## 0.4.4

- A Mac's Xcode simulator runtimes no longer page "almost full": each is a read-only disk image (under `/private/var/run/com.apple.security.cryptexd` or `/Library/Developer/CoreSimulator`) that always reads ~97% full. The Mac's device and auto-mount file systems (devfs, devicefs, autofs, nullfs) are left out too, in the alert and the Disks list.

## 0.4.2

- Grafana gets the **Hisho machines** dashboard too (Node Exporter Full, grafana.com 1860 rev 105, filtered by Hisho's `machine` label: pick a machine at the top), the one that lived in Home Assistant's Grafana, so that Grafana can be retired.

## 0.4.1

- Hisho apps dashboard: the Download speed panel draws (its two queries had the same id), and the number table leaves out Prometheus's own job and instance columns.

## 0.4.0

- Keeps the numbers inside the fleet's apps too (job `hisho-apps`): Sonarr, Radarr, Lidarr, Whisparr, Prowlarr, Bazarr, SABnzbd, qBittorrent, Overseerr and the Gluetun VPN, as Hisho's Core reads them from each machine (`hisho_app_stat`, `hisho_app_up`, `hisho_app_issues`). Grafana can draw their history. Prometheus reads them from Core on the same machine with Core's own token file; nothing new is opened.
- Grafana can run here too (option `grafana: true`): Grafana 13.2.3 (pinned, sha256 checked) as the user unit `hisho-grafana`, on 127.0.0.1 and published on the tailnet (https :15443). The Hisho Prometheus data source and the **Hisho apps** dashboard (queues, missing, download speeds, torrents, requests, indexers, subtitles, library size, every number in a table, and each machine's CPU, memory and disk) come with it and are kept by the add-on. Anyone on the tailnet can look; changing dashboards needs the admin login, made once and saved in Infisical as `HISHO_GRAFANA_<MACHINE>_ADMIN_PASSWORD`.

## 0.3.1

- Tests use example addresses only (release check for the Souko image).

## 0.3.0

- Windows machines (role `windows` in Fleet.yaml, like the Plex PC) get windows_exporter instead of node_exporter, which is Linux only: before, such a machine stayed red ("on, but its node_exporter doesn't answer") and Hisho retried the Linux install every hour. It runs as a Windows service from the project's MSI (pinned with its sha256), on the same port, with a firewall rule that lets in only the Prometheus machine's tailnet address. Its CPU, RAM and disks (C: and other lettered drives) show on the page and feed the disk and memory alerts.

## 0.2.1

- No "almost full" for disks mounted under /run/media or /media (USB sticks, disk images being tested): they are not the machine's own.

## 0.2.0

- Every field on its setup form says in plain words what it is, and links to where to get it (addon.yaml `help:`, shown by Hisho's dashboard).
- Installs on a fresh machine: without a site_url its install stopped on its last line; now its address comes from this machine's tailnet name, Hisho keeps it in the settings (HISHO_SET site_url), and before Tailscale it runs on this machine only.
- site_url is optional (filled in by the install).

## 0.1.2

- Publishes on the tailnet without sudo when the owner is Tailscale's operator (a fresh Souko).

## 0.1.1

- README says what you need (addon.yaml you_need) and how to use it; the README check requires both.
- Neutral sample names in tests and comments.

## 0.1.0

- Moved out of Hisho into its own repository (hisho-addon-prometheus); installed from the add-on store.

