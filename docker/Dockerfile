# Docker build for The Forgotten Administrator, as an alternative to the
# qemu/cloud-init VM (OVA) build under vm/. Same app, same flags, same
# vulnerabilities -- just packaged as a container instead of a VM image.
#
# Build context must be the REPO ROOT (not this docker/ dir), e.g.:
#   docker build -f docker/Dockerfile -t forgotten-admin .
# (docker-compose.yml at the repo root already sets this correctly.)
FROM debian:12-slim

RUN apt-get update -qq && apt-get install -y --no-install-recommends -qq \
        python3 python3-venv python3-pip \
        openssh-server cron cmatrix rsync sudo openssl \
        supervisor libimage-exiftool-perl git \
    && rm -rf /var/lib/apt/lists/*

RUN mkdir -p /var/run/sshd /var/log/supervisor

ARG APP_DIR=/opt/forgotten-admin
ARG VENV=/opt/forgotten-admin/app/.venv

# --- app code + venv ---------------------------------------------------
COPY app/ ${APP_DIR}/app/
RUN rm -rf ${APP_DIR}/app/.venv ${APP_DIR}/app/__pycache__ \
           ${APP_DIR}/app/instance ${APP_DIR}/app/.pytest_cache && \
    python3 -m venv ${VENV} && \
    ${VENV}/bin/pip install -q --no-cache-dir --retries 10 --timeout 120 \
        -r ${APP_DIR}/app/requirements.txt

# --- challenge data (used both to build flags and to serve stage 1-3) --
COPY challenge-data/ /opt/build/challenge-data/
COPY scripts/author_flags.py /opt/build/scripts/author_flags.py
RUN mkdir -p /opt/build/instructor-material

# Build the (static-by-design, same across deployments -- this box's own
# existing convention, unlike the per-deployment-secret boxes elsewhere
# in this CTF series) flag artifacts, then stage the player-facing data.
RUN cd /opt/build && \
    ${VENV}/bin/python3 scripts/author_flags.py && \
    mkdir -p /opt/forgotten-admin/public-data && \
    rsync -a --exclude 'stage3-git-history/' challenge-data/ /opt/forgotten-admin/public-data/ && \
    find /opt/forgotten-admin/public-data -type d -exec chmod 755 {} + && \
    find /opt/forgotten-admin/public-data -type f -exec chmod 644 {} +

# --- Linux identities ---------------------------------------------------
RUN useradd -m -s /bin/bash admin && useradd -m -s /bin/bash john

# The app (run as 'admin' by supervisord) needs to create its own
# instance/ dir (SQLite db, etc.) under its own app directory.
RUN chown -R admin:admin ${APP_DIR}

# admin's web password == admin's Linux password (the intended credential
# reuse / Stage 4 exploit). Matches app/forgotten_admin/db.py's seeded value.
RUN echo 'admin:N3tOps-Diag#7' | chpasswd

# --- honeypot accounts (password-trap.txt): real creds, cmatrix, no shell -
COPY docker/cmatrix-trap.sh /usr/local/sbin/cmatrix-trap.sh
RUN chmod 755 /usr/local/sbin/cmatrix-trap.sh && \
    echo /usr/local/sbin/cmatrix-trap.sh >> /etc/shells
RUN set -e; \
    for pair in \
        "msharma_ops:0psRunb00k\$22" \
        "k.delgado_qa:Qu4lity_First!" \
        "r.obrien_dev:DevOps2016#" \
        "t.nakamura_support:Supp0rtTix#99" \
        "a.ferreira_design:Pix3lPerfect!" \
        "p.wu_infra:Infr4Stack_7" \
        "legacy-ftp:ftpUser_2014" \
        "backup-svc:B4ckupN0w!"; \
    do \
        user="${pair%%:*}"; pass="${pair#*:}"; \
        useradd --badname -m -s /usr/local/sbin/cmatrix-trap.sh "$user"; \
        echo "$user:$pass" | chpasswd; \
    done

# --- sshd: password auth only for admin + the honeypot accounts --------
COPY docker/sshd_password_auth.conf /etc/ssh/sshd_config.d/90-admin-password-auth.conf
RUN sed -i 's/^#\?PermitRootLogin.*/PermitRootLogin no/' /etc/ssh/sshd_config && \
    sed -i 's/^#\?PasswordAuthentication.*/PasswordAuthentication no/' /etc/ssh/sshd_config

# --- /home/admin evidence + /home/john flavor text ----------------------
COPY docker/home-admin-README.txt /home/admin/README.txt
COPY docker/home-john-README.txt /home/john/IMPORTANT_README.txt

# flag-staging produced by author_flags.py lands at vm/flag-staging under
# /opt/build (the script derives its own ROOT from its location); copy it
# out before we discard /opt/build.
RUN mkdir -p /home/admin/evidence /home/admin/flags /root && \
    STAGING=/opt/build/vm/flag-staging; \
    rsync -a --no-perms "$STAGING/admin-evidence/" /home/admin/evidence/ && \
    rsync -a --no-perms "$STAGING/admin-flags/" /home/admin/flags/ && \
    rsync -a --no-perms --chmod=D755,F644 "$STAGING/root/" /root/ && \
    chown -R admin:admin /home/admin && \
    chmod 750 /home/admin/evidence /home/admin/flags && \
    chmod 640 /home/admin/evidence/* /home/admin/flags/* && \
    chown -R root:root /root && \
    chmod 700 /root && \
    chmod 600 /root/final_evidence.enc /root/old_evidence.enc /root/root_note.txt && \
    chmod 644 /home/admin/README.txt && chown admin:admin /home/admin/README.txt && \
    chmod 644 /home/john/IMPORTANT_README.txt && chown john:john /home/john/IMPORTANT_README.txt && \
    rm -rf /opt/build

# flagcrypto.py ships to players, same as the VM build
RUN mkdir -p /opt/tools && \
    cp /opt/forgotten-admin/public-data/tools/flagcrypto.py /opt/tools/flagcrypto.py && \
    chmod 755 /opt/tools /opt/tools/flagcrypto.py

# --- intended privilege-escalation weakness (Stage 5) --------------------
RUN mkdir -p /opt/admin-tools && \
    printf '#!/bin/bash\nmkdir -p /var/cache/admin-tools\nfind /var/cache/admin-tools -type f -mtime +1 -delete 2>/dev/null\n' \
        > /opt/admin-tools/cleanup.sh && \
    chown root:admin /opt/admin-tools/cleanup.sh && \
    chmod 664 /opt/admin-tools/cleanup.sh && \
    chmod 755 /opt/admin-tools && \
    touch /var/log/admin-tools-cleanup.log && chmod 644 /var/log/admin-tools-cleanup.log && \
    printf 'SHELL=/bin/bash\nPATH=/usr/bin:/bin\n* * * * * root bash /opt/admin-tools/cleanup.sh >> /var/log/admin-tools-cleanup.log 2>&1\n' \
        > /etc/cron.d/admin-tools-cleanup && \
    chmod 644 /etc/cron.d/admin-tools-cleanup

# App listens on 0.0.0.0:8000 inside the container (compose maps it out).
RUN sed -i "s/app.run(debug=False)/app.run(host='0.0.0.0', port=8000, debug=False)/" \
    ${APP_DIR}/app/wsgi.py

COPY docker/supervisord.conf /etc/supervisor/conf.d/ctf.conf
COPY docker/entrypoint.sh /opt/entrypoint.sh
RUN chmod +x /opt/entrypoint.sh

EXPOSE 22 8000

ENTRYPOINT ["/opt/entrypoint.sh"]
