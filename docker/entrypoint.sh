#!/bin/bash
# entrypoint.sh -- runs as root, once per container start. Ports the
# per-boot parts of vm/scripts/remote-provision.sh (which runs once over
# SSH against a long-lived VM) to a container that starts from a clean
# filesystem every time: creates the Linux accounts and passwords, lays
# out home directories, finalizes the intended privesc weakness's
# ownership, seeds the app database, then backgrounds cron and the Flask
# app (as the unprivileged Linux "admin" user) before exec-ing sshd as
# PID 1. Static file content (cmatrix-trap.sh, the sshd_config.d
# drop-in, cleanup.sh, the cron.d file, the README/troll-file text) is
# already baked into the image by the Dockerfile -- this script only
# does the parts that genuinely need a real Linux user database to
# exist first.
set -euo pipefail

APP_DIR=/opt/forgotten-admin
VENV="$APP_DIR/app/.venv"
PUBLIC_DATA_DIR="$APP_DIR/public-data"

echo "[entrypoint] Generating SSH host keys"
mkdir -p /run/sshd
ssh-keygen -A >/dev/null

echo "[entrypoint] Creating Linux accounts (admin, john)"
id -u admin >/dev/null 2>&1 || useradd -m -s /bin/bash admin
id -u john  >/dev/null 2>&1 || useradd -m -s /bin/bash john

echo "[entrypoint] Syncing the Linux admin password to match the web app's (Stage 4)"
# Same credential disclosed via the IDOR -- this reuse IS the exploit.
echo 'admin:N3tOps-Diag#7' | chpasswd

echo "[entrypoint] Provisioning the credential-trap honeypot accounts (password-trap.txt)"
# These usernames/passwords are EXACTLY what challenge-data/stage1-osint/
# password-trap.txt hands to players -- the trap is that the credentials
# genuinely work for SSH password auth, but the only thing waiting on
# the other end is cmatrix (see docker/cmatrix-trap.sh).
for pair in \
  "msharma_ops:0psRunb00k\$22" \
  "k.delgado_qa:Qu4lity_First!" \
  "r.obrien_dev:DevOps2016#" \
  "t.nakamura_support:Supp0rtTix#99" \
  "a.ferreira_design:Pix3lPerfect!" \
  "p.wu_infra:Infr4Stack_7" \
  "legacy-ftp:ftpUser_2014" \
  "backup-svc:B4ckupN0w!"
do
  user="${pair%%:*}"
  pass="${pair#*:}"
  id -u "$user" >/dev/null 2>&1 || useradd --badname -m -s /usr/local/sbin/cmatrix-trap.sh "$user"
  echo "$user:$pass" | chpasswd
done

echo "[entrypoint] Laying out /home/admin evidence directories (Section 11)"
mkdir -p /home/admin/evidence /home/admin/flags
install -m 644 /opt/skel/admin-README.txt /home/admin/README.txt
chmod 750 /home/admin /home/admin/evidence /home/admin/flags
chown -R admin:admin /home/admin

echo "[entrypoint] Placing Stage 4/5 flag artifacts (baked in at build time -- see Dockerfile)"
# Same placement vm/scripts/deploy-flags.sh does over SSH onto the VM,
# just locally: admin's evidence/flags dirs already exist above, but
# /root doesn't get its own mkdir -- it's root's real home directory.
cp -a /opt/flag-staging/admin-evidence/. /home/admin/evidence/
cp -a /opt/flag-staging/admin-flags/. /home/admin/flags/
cp -a /opt/flag-staging/root/. /root/
# `cp -a src/. dst/` also copies src's own mode onto the pre-existing
# dst directory (same gotcha deploy-flags.sh's own comment documents
# for `rsync -a` loosening /root the same way) -- re-assert all three
# directories' modes explicitly rather than trust the copy left them
# alone. Confirmed empirically: without this, evidence/flags silently
# end up world-readable 755 and /root ends up group/other-readable.
chown -R admin:admin /home/admin/evidence /home/admin/flags
chmod 750 /home/admin/evidence /home/admin/flags
chmod 640 /home/admin/evidence/* /home/admin/flags/*
chown root:root /root/final_evidence.enc /root/old_evidence.enc /root/root_note.txt
chmod 600 /root/final_evidence.enc /root/old_evidence.enc /root/root_note.txt
chmod 700 /root

echo "[entrypoint] Planting a troll file in john's home directory (pure flavor -- no flag)"
mkdir -p /home/john
install -m 644 /opt/skel/john-IMPORTANT_README.txt /home/john/IMPORTANT_README.txt
chmod 755 /home/john
chown -R john:john /home/john

echo "[entrypoint] Finalizing the intended privilege-escalation weakness (Phase 5)"
# INTENTIONAL WEAKNESS: group-writable by 'admin' (which the Linux admin
# account belongs to), and root's cron runs it unmodified every minute.
# Deferred to runtime because the 'admin' group doesn't exist until the
# useradd above creates it.
chown root:admin /opt/admin-tools/cleanup.sh

echo "[entrypoint] Giving 'admin' ownership of its own app dir (instance DB, etc.)"
chown -R admin:admin "$APP_DIR/app"

echo "[entrypoint] Seeding the application database"
su admin -s /bin/bash -c "FLASK_APP='$APP_DIR/app/wsgi.py' '$VENV/bin/flask' seed"

echo "[entrypoint] Verifying the privesc weakness is in place as intended"
PERM=$(stat -c "%a %U:%G" /opt/admin-tools/cleanup.sh)
echo "  cleanup.sh: $PERM (expected: 664 root:admin)"
su admin -s /bin/bash -c "test -w /opt/admin-tools/cleanup.sh" \
  && echo "  confirmed: admin CAN write cleanup.sh"
su admin -s /bin/bash -c "test -w /etc/cron.d/admin-tools-cleanup" \
  && echo "  WARNING: admin can also write the cron file itself (unintended)" \
  || echo "  confirmed: admin cannot write the cron definition (only the script it runs)"

echo "[entrypoint] Starting cron"
cron

echo "[entrypoint] Starting the Flask app as Linux user 'admin' on 0.0.0.0:5000"
su admin -s /bin/bash -c "cd '$APP_DIR/app' && FLASK_APP=wsgi.py PUBLIC_DATA_DIR='$PUBLIC_DATA_DIR' '$VENV/bin/flask' run --host=0.0.0.0 --port=5000" \
  >/var/log/forgotten-admin-app.log 2>&1 &

echo "[entrypoint] Ready. Starting sshd (PID 1)."
exec /usr/sbin/sshd -D -e
