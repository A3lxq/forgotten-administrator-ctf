# Docker build (alternative to the VM/OVA)

Everything under `vm/` (the qemu + cloud-init build) remains the primary,
fully-documented delivery path and is unaffected by this. `docker/` adds a
second way to run the exact same app, flags, and vulnerabilities as a
container instead of a VM — useful for faster local iteration, CI, or
anyone who'd rather not run qemu.

Same app code, same flag-authoring script (`scripts/author_flags.py`), same
credential-reuse (Stage 4) and cron-misconfig privesc (Stage 5) as the VM.
Flags are **static across deployments** (this box's own existing design,
documented in `instructor-material/flag-manifest.json`) — not per-deployment
secrets like the newer boxes in the `halcyon-protocol-ctf-series/` sibling
project.

## Build and run

```
docker compose up -d --build
```

- Web app: http://localhost:8081 (mapped from container port 8000; adjust
  in `docker-compose.yml` if 8081/2223 collide with anything else on your
  host — they're deliberately not 8080/2222 so this can run alongside the
  VM build without a port clash)
- SSH: `ssh -p 2223 admin@localhost` (credential reuse from the web app's
  IDOR-disclosed password — same lesson as the VM, see player-material/)

Stop with `docker compose down`. There's no `.env`/secret to generate here
(flags are static by this box's own design) — just rebuild (`--build`) to
get a clean instance.

## What's different from the VM

- No `ctfbuilder` bootstrap account — the image is built directly from
  this repo via Docker's build context, not provisioned over SSH.
- One container instead of a VM; `supervisord` runs `sshd`, `cron`, and
  the Flask app (as the Linux `admin` user, same as the VM's systemd
  unit) in place of systemd services.
- Verified in this build: SSH credential reuse as `admin`, the
  `/opt/admin-tools/cleanup.sh` group-writable cron privesc to a genuine
  `euid=0` root shell, and all of `/materials/...` (OSINT, metadata,
  Stage 3 git-history tarball, `flagcrypto.py`) serving correctly.

## Isolation

Same rule as the VM: this is intentionally vulnerable. Run it only on an
isolated network; never expose the published ports to the internet.
