#!/bin/bash
# Ignore SIGINT at this (the login shell's own) level -- without this,
# a player hitting Ctrl-C kills this script outright and the punchline
# below never prints. The documented, intended way to dismiss cmatrix
# is any regular keystroke (-s, "screensaver mode"), which this
# doesn't interfere with; Ctrl-C specifically still ends the whole SSH
# session abruptly instead of printing the punchline first -- an
# acceptable, still-plausible outcome for a player who interrupts
# rather than types a key, not worth more complexity to chase further.
trap '' INT
cmatrix -abs || true
echo
echo "Access revoked. This account's credentials were deactivated"
echo "when its owner left SynHub. Nice try though."
exit 0
