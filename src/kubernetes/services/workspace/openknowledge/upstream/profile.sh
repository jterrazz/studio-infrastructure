#!/bin/sh
# hazard: the shared volume is FUSE and cannot chmod Unix sockets. Upstream
# uses /tmp for host.sock when the physical path exceeds 103 bytes. Keep
# the database on the volume and the control socket local to its container.
set -eu
profile=/data/.git/openknowledge/persistent-local-brain-state/keep-runtime-socket-in-container-tmp/.openknowledge
mkdir -p "$profile"
chmod 700 "$profile"
ln -s "$profile" "$HOME/.openknowledge"
