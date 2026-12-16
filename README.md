# services-vm stacks

Docker Compose stacks for the `services` VM (`192.168.1.102`), one folder per stack, checked out at `~/stacks`. Secrets live in each stack's `.env` (gitignored). The VM itself is set up by Ansible in the `homelab` repo; its RECOVERY.md covers rebuilding.

## Scheduled jobs (david's crontab)

| When | What |
|------|------|
| 02:30 daily | `bin/move-binned.sh`: moves photos binned in Immich to `Pictures/<person>/@Binned/` on the NAS before the trash forgets them (`-n` = dry run) |
| 02:45 daily | `bin/backup-immich-db.sh`: copies Immich's 02:00 database dump, uncompressed, to `Pictures/David/_Immich/` on the NAS, where Borg keeps its history |
| 04:00 Sundays | `bin/update-all.sh`: pulls and recreates every stack except Immich (update that by hand after reading the release notes) |
| 04:30 daily | `bin/clean-stale-downloads.sh`: deletes stalled SABnzbd downloads |
| 09:00 on the 1st | mail-tagger `monthly_inbox.py` (lives in `~/.local/share/mail-tagger`, not in this repo) |

Logs go to `~/.local/state/<job>/`. Add these lines back with `crontab -e` after a rebuild.

## Immich

- Photos are not uploaded: they are external libraries on the NAS's Pictures share, NFS-mounted at `/mnt/Pictures` (`/pictures` in the container), one per person (David, Jennie, Eden Flowers), scanned hourly.
- Every library excludes `**/@*/**`, `**/_*/**` and `**/.recycle/**`. RAW files with a JPG twin are kept in `@RAW`, so only RAW-only photos show. `@` folders are kept out of Immich and Borg, `_` folders out of Immich only.
- Login is by password only (OAuth/Tailscale login removed). External domain (Administration → Settings → Server) is `https://photos.mccrea.link`, so share links use it.
- Its data (albums, favourites, faces, users, shared links) is the Postgres database, backed up via `backup-immich-db.sh` above. Thumbnails regenerate.

## immich-public-proxy

Serves Immich share links publicly at `https://photos.mccrea.link` through a Cloudflare Tunnel (`tunnel` service, `TUNNEL_TOKEN` in `.env`; the public hostname route is set in the Cloudflare dashboard). Only shared albums and assets are reachable; Immich itself stays on the LAN and Tailscale. `config.json` `allowDownload: 1` follows each share's own "allow download" setting.

Runs the fork `davemccrea/immich-public-proxy` (image `ghcr.io/davemccrea/immich-public-proxy:latest`, built by the fork's GitHub Actions on each push to `main`), which adds a "Save to Photos" button: on iPhone, iPad and Mac it opens the share sheet, whose "Save Image" puts the original in Apple Photos. Merge upstream releases into the fork to stay current. The fork is private, so its image package must be made public or the VM must `docker login ghcr.io`.

## Backups

Only the weekly Proxmox backup of the whole VM (USB drive on `pve`) covers this VM. Immich's database also goes off-site, as above; the other stacks' data (Papra, BookStack, FreshRSS, …) and `.env` files do not.
