# Docker build for "The Forgotten Administrator", as a real production
# image alongside the existing qemu/cloud-init VM build under vm/ (which
# remains untouched and is still a valid alternate deployment path).
#
# This ports vm/scripts/remote-provision.sh's effects into image layers
# (static setup: packages, app code + venv, player materials, the
# honeypot login shell, the sshd password-auth drop-in, the intended
# cron/group-writable privesc weakness) plus docker/entrypoint.sh (the
# parts that need a real Linux user database to exist first: creating
# the admin/john/honeypot accounts and their passwords, finalizing
# ownership, seeding the app DB, and starting cron + the Flask app +
# sshd). See docker/entrypoint.sh for the per-boot half of this story.
#
# Build context must be the REPO ROOT, e.g.:
#   docker build -t ctf-boxes/bonus-forgotten-administrator:latest .
FROM debian:bookworm-slim

ENV DEBIAN_FRONTEND=noninteractive

# --- OS packages ----------------------------------------------------------
RUN apt-get update && apt-get install -y --no-install-recommends \
        openssh-server \
        cron \
        cmatrix \
        python3 \
        python3-venv \
        python3-pip \
        rsync \
        ca-certificates \
    && rm -rf /var/lib/apt/lists/*

ARG APP_DIR=/opt/forgotten-admin
ARG VENV=/opt/forgotten-admin/app/.venv

# --- app code + its own venv, built at image-build time (not container
#     start) -- app/.venv, __pycache__, instance/, .pytest_cache excluded
#     from the build context via .dockerignore, same exclude set as
#     vm/scripts/provision.sh's rsync to the VM. -------------------------
COPY app/ ${APP_DIR}/app/
RUN python3 -m venv ${VENV} \
    && ${VENV}/bin/pip install --no-cache-dir -r ${APP_DIR}/app/requirements.txt

# --- player materials (Stage 1-3 content, served by materials.py) --------
# instructor-material/ is never part of the Docker build context (it
# isn't COPYed by this Dockerfile at all), and stage3-git-history/ (the
# already-unpacked folder -- only its .tar.gz ships) is excluded by the
# rsync below, matching vm/scripts/provision.sh's own
# `--exclude "stage3-git-history/"` exactly.
COPY challenge-data/ /opt/build/challenge-data/
RUN mkdir -p ${APP_DIR}/public-data \
    && rsync -a --exclude 'stage3-git-history/' /opt/build/challenge-data/ ${APP_DIR}/public-data/ \
    && chown -R root:root ${APP_DIR}/public-data \
    && find ${APP_DIR}/public-data -type d -exec chmod 755 {} + \
    && find ${APP_DIR}/public-data -type f -exec chmod 644 {} + \
    && rm -rf /opt/build

# --- Stage 4/5 flag artifacts (admin evidence/flags, root's final
#     artifact). scripts/author_flags.py normally writes these into
#     vm/flag-staging/ (gitignored) for vm/scripts/deploy-flags.sh to
#     push onto a long-lived VM over SSH -- there was no equivalent
#     step here, so this Docker image shipped with empty
#     /home/admin/evidence and /home/admin/flags (entrypoint.sh just
#     mkdir -p'd them) and never touched /root at all: flags 4 and 5
#     (350 of 800 total points) had nothing to find. Only
#     build_stage4_and_5_artifacts() is called here, not the script's
#     full main() -- that function reads only the static GENUINE/
#     DECOYS dicts (no dependency on the stage1-3 builders' side
#     effects), so this can't touch the already-committed stage1-3
#     challenge-data/ this image copies in verbatim above. Baked in at
#     build time since every flag here is a static literal by design
#     (this box predates the platform's per-team HMAC flag scheme),
#     so there's nothing per-instance to compute at container start --
#     docker/entrypoint.sh (see below) only needs to place these with
#     the right ownership once the admin/root home dirs exist. ------
COPY scripts/ /opt/flagbuild/scripts/
COPY challenge-data/tools/flagcrypto.py /opt/flagbuild/challenge-data/tools/flagcrypto.py
RUN ${VENV}/bin/python3 -c "\
import sys; sys.path.insert(0, '/opt/flagbuild/scripts'); \
import author_flags; \
author_flags.build_stage4_and_5_artifacts()" \
    && mv /opt/flagbuild/vm/flag-staging /opt/flag-staging \
    && rm -rf /opt/flagbuild

# --- honeypot login shell (verbatim from vm/scripts/remote-provision.sh) -
COPY docker/cmatrix-trap.sh /usr/local/sbin/cmatrix-trap.sh
RUN chmod 755 /usr/local/sbin/cmatrix-trap.sh \
    && echo /usr/local/sbin/cmatrix-trap.sh >> /etc/shells

# --- sshd: password auth enabled ONLY for admin + the 8 honeypot
#     accounts; everyone else key-only/disabled; root login disabled. ----
COPY docker/90-admin-password-auth.conf /etc/ssh/sshd_config.d/90-admin-password-auth.conf
RUN chmod 644 /etc/ssh/sshd_config.d/90-admin-password-auth.conf \
    && sed -i 's/^#\?PasswordAuthentication.*/PasswordAuthentication no/' /etc/ssh/sshd_config \
    && sed -i 's/^#\?PermitRootLogin.*/PermitRootLogin no/' /etc/ssh/sshd_config

# --- the intended privilege-escalation weakness (Section 12): a
#     root-owned cron job that executes a script group-writable by
#     'admin'. chown to root:admin is deferred to the entrypoint -- the
#     'admin' group doesn't exist until docker/entrypoint.sh creates the
#     admin user at container start. -------------------------------------
RUN mkdir -p /opt/admin-tools && chmod 755 /opt/admin-tools
COPY docker/cleanup.sh /opt/admin-tools/cleanup.sh
RUN chmod 664 /opt/admin-tools/cleanup.sh
COPY docker/admin-tools-cleanup.cron /etc/cron.d/admin-tools-cleanup
RUN chmod 644 /etc/cron.d/admin-tools-cleanup \
    && touch /var/log/admin-tools-cleanup.log \
    && chmod 644 /var/log/admin-tools-cleanup.log

# --- static player-facing flavor text, staged here and copied into
#     /home/admin and /home/john by the entrypoint once useradd -m has
#     created those home directories. -------------------------------------
COPY docker/home-admin-README.txt /opt/skel/admin-README.txt
COPY docker/home-john-README.txt /opt/skel/john-IMPORTANT_README.txt

COPY docker/entrypoint.sh /opt/entrypoint.sh
RUN chmod 755 /opt/entrypoint.sh

# Flask app (5000) + sshd (22), matching the orchestrator spec exactly.
EXPOSE 5000 22

ENTRYPOINT ["/opt/entrypoint.sh"]
