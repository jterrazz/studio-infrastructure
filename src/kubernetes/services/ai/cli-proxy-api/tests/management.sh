#!/bin/bash
# hazard: five missing keys ban the shared proxy for thirty minutes. Keep the challenge on loopback in a disposable container.
set -euo pipefail
cd "$(dirname "$0")/.."
image=$(yq -er '.runtime.cli-proxy-api.image' manifest.yaml)
port=$(yq -er '.runtime.cli-proxy-api.port' manifest.yaml)
yq -e '.runtime.cli-proxy-api.secrets | contains(["MANAGEMENT_PASSWORD"])' manifest.yaml >/dev/null
id=$(docker create --network none --log-driver none --user 1000:1000 --tmpfs /data:uid=1000,gid=1000 \
    -e MANAGEMENT_PASSWORD=ci-fixture "$image" /CLIProxyAPI/CLIProxyAPI -config /CLIProxyAPI/config.yaml)
trap 'docker container rm --force "$id" >/dev/null' EXIT
# outside: a remote Docker daemon cannot bind the checkout.
docker cp -q upstream/config.yaml "$id:/CLIProxyAPI/config.yaml"
docker start "$id" >/dev/null
# invariant: read only the status line. The image includes bash but no HTTP client.
docker exec -i "$id" timeout 30 bash -s -- "$port" <<'PROBE'
set -euo pipefail
for _ in {1..50}; do
    if { exec 3<>"/dev/tcp/127.0.0.1/$1"; } 2>/dev/null; then break; fi
    sleep 0.2
done
printf 'GET /v0/management/config HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n' >&3
read -r _ denied _ <&3
[[ $denied == 401 ]]
exec 4<>"/dev/tcp/127.0.0.1/$1"
printf 'GET /v0/management/config HTTP/1.1\r\nHost: localhost\r\nAuthorization: Bearer %s\r\nConnection: close\r\n\r\n' "$MANAGEMENT_PASSWORD" >&4
read -r _ allowed _ <&4
[[ $allowed == 200 ]]
echo 'Management refused anonymous access and admitted the fixture.'
PROBE
