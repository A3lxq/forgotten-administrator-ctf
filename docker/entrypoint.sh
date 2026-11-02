#!/bin/bash
set -e

ssh-keygen -A >/dev/null 2>&1 || true

echo "[entrypoint] The Forgotten Administrator (Docker build) ready."
exec /usr/bin/supervisord -c /etc/supervisor/conf.d/ctf.conf
