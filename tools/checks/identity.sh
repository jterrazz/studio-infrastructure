#!/bin/bash
# hazard: replace discovery only on the exact rehearsal server, after the platform tests.
set -euo pipefail
: "${KUBECONFIG:?}" "${1:?k3d name}" "${2:?rendered authentication configuration}"
context=$(kubectl config current-context)
node=$(kubectl get nodes -o name)
server="k3d-$1-server-0"
[[ $1 == proof-* && $context == "k3d-$1" && $node == "node/$server" ]] || exit 2
owner=$(docker inspect -f '{{index .Config.Labels "k3d.cluster"}}' "$server")
[[ $owner == "$1" ]] || exit 2
file=$2
work=$(dirname "$file")
image=debian@sha256:3cda3ca472ce45507a5109c6a3907093e24d9ae67d55954c9a07a45665dafba2
id=$(docker run -d --network "k3d-$1" --tmpfs /run -e DEBIAN_FRONTEND=noninteractive "$image" sleep 600)
trap 'docker container rm --force "$id" >/dev/null' EXIT
docker exec "$id" bash -ec 'apt-get -qq update; apt-get -qq install --no-install-recommends -y python3-cryptography' >/dev/null
address=$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' "$id")
api=$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' "$server")
audience=$(yq -er '.jwt[0].issuer.audiences[0]' "$file")
docker cp "$server:/var/lib/rancher/k3s/server/tls/server-ca.crt" "$work/server-ca.crt"
docker exec -i "$id" sh -c 'cat > /run/server-ca.crt' <"$work/server-ca.crt"
docker exec -i "$id" sh -c 'cat > /run/issuer.py' <tools/checks/issuer.py
docker exec -w /run "$id" bash -c 'umask 077; exec python3 issuer.py "$@"' -- "$address" "$api" "$audience" &
pid=$!
for _ in {1..30}; do
    if docker exec "$id" test -f /run/ready; then break; fi
    sleep 1
done
docker exec "$id" cat /run/cert >"$work/ca.pem"
URL="https://$address:8443" CA="$work/ca.pem" yq '.jwt[0].issuer.url = strenv(URL) | .jwt[0].issuer.certificateAuthority = load_str(strenv(CA))' "$file" >"$work/issuer.yaml"
docker cp "$work/issuer.yaml" "$server:/etc/rancher/k3s/authentication.yaml"
printf "%s\n" "kube-apiserver-arg:" "  - authentication-config=/etc/rancher/k3s/authentication.yaml" >"$work/auth-config"
docker cp "$work/auth-config" "$server:/etc/rancher/k3s/config.yaml"
docker restart "$server" >/dev/null
for _ in {1..60}; do
    if kubectl --request-timeout=3s get --raw=/readyz >/dev/null 2>&1; then break; fi
    sleep 2
done
kubectl --request-timeout=5s get --raw=/readyz
docker exec "$id" touch /run/test
wait "$pid"
