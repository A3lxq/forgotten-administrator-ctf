#!/bin/bash
# Login shell for the password-trap.txt honeypot accounts. Credentials
# genuinely work for SSH password auth; there is no real shell on the
# other end. Ignores its own argv entirely, so `ssh user@host 'cmd'`
# (non-interactive, sshd runs this shell with -c '<cmd>') can't turn into
# command execution either.
trap '' INT
cmatrix -abs || true
echo
echo "Access revoked. This account's credentials were deactivated"
echo "when its owner left SynHub. Nice try though."
exit 0
