#!/usr/bin/env bash
# Deploy the MKB web hub to the `mkb` host. The one-time infra (Caddy install,
# tailscale serve, read-only `viewer` user) is captured in infra/ + docs/DESIGN.md §11.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; cd "$here/.."
HOST="${MKB_HOST:-root@mkb}"

echo ">> deploying web/hub -> $HOST:/opt/mkb-web/hub"
tar czf - -C web/hub . | ssh "$HOST" 'tar xzf - -C /opt/mkb-web/hub'

# Surrealist (static) is extracted from its Docker image on a host that has Docker,
# then shipped the same way (one-time; re-run to update Surrealist):
#   id=$(docker create surrealdb/surrealist:latest)
#   rm -rf /tmp/surrealist-web && mkdir /tmp/surrealist-web
#   docker cp "$id:/usr/share/nginx/html/." /tmp/surrealist-web/ ; docker rm "$id"
#   tar czf - -C /tmp/surrealist-web . | ssh "$HOST" 'tar xzf - -C /opt/mkb-web/surrealist'

ssh "$HOST" 'systemctl reload caddy 2>/dev/null || systemctl restart caddy; echo "caddy: $(systemctl is-active caddy)"'
echo ">> live at https://mkb.your-tailnet.ts.net/"
