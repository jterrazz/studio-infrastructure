#!/bin/bash
# hazard: systemd runs in its own PID and cgroup namespace. No host files or sockets are mounted.
set -euo pipefail
name="proof-node-$(openssl rand -hex 5)"
image=debian@sha256:3cda3ca472ce45507a5109c6a3907093e24d9ae67d55954c9a07a45665dafba2
id=$(docker run -d --name "$name" --cgroupns=private --tmpfs /run --tmpfs /run/lock \
    --privileged -e container=docker -e DEBIAN_FRONTEND=noninteractive "$image" \
    /bin/bash -ec 'apt-get -qq update; apt-get -qq install --no-install-recommends -y systemd-sysv python3 python3-apt openssh-server sudo; exec /sbin/init')
trap 'docker container rm --force "$id" >/dev/null' EXIT
for _ in {1..120}; do
    if docker exec "$id" systemctl is-active basic.target >/dev/null 2>&1; then break; fi
    sleep 2
done
docker exec "$id" systemctl is-active basic.target
cd src/ansible
export ANSIBLE_NOCOLOR=1
for play in converge verify; do
    ansible-playbook -e ansible_connection=community.docker.docker -i "$name," "playbooks/$play.yml"
done
again=$(ansible-playbook -e ansible_connection=community.docker.docker -i "$name," playbooks/converge.yml)
grep -E 'changed=0 +unreachable=0 +failed=0' <<<"$again"
