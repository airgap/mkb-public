#!/usr/bin/env bash
# Stop the self-contained instance. Pass -v to also delete the data volume.
set -euo pipefail
cd "$(dirname "$0")"
docker compose down "$@"
echo "stopped.${*:+ (}${*}${*:+)}"
[ -z "${*:-}" ] && echo "(data volume kept — re-run ./setup.sh to resume; ./teardown.sh -v to wipe)"
