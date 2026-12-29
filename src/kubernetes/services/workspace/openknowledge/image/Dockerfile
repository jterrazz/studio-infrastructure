# syntax=docker/dockerfile:1
# outside: the Trixie gh package predates the fix for CVE-2026-48501. Use the
# matching upstream release and verify its checksum before extracting it.
FROM scratch AS gh-arm64
ADD --checksum=sha256:dc79baf37de1cd59e48ea51176ab2e2f86822da14fc1f7aec7a9c5f6792843ac \
    https://github.com/cli/cli/releases/download/v2.108.0/gh_2.108.0_linux_arm64.deb /gh.deb

FROM scratch AS gh-amd64
ADD --checksum=sha256:76a64c047e63e296c7dc193ec56918dd852b6da8f1dbeeab5e60eb1faed01b7f \
    https://github.com/cli/cli/releases/download/v2.108.0/gh_2.108.0_linux_amd64.deb /gh.deb

FROM gh-${TARGETARCH} AS gh

FROM node:24-trixie-slim@sha256:fc3d17e5f2086c620cceb5410af6a7b1e44e6e3079865fbd991101784c896fe6 AS install
# invariant: images.yaml checks this version against the manifest tag.
ARG OPEN_KNOWLEDGE_VERSION=1.3.4
RUN npm install --global --omit=dev --prefix /opt/runtime "@inkeep/openknowledge@${OPEN_KNOWLEDGE_VERSION}"
COPY --from=gh /gh.deb /tmp/gh.deb
RUN dpkg-deb --extract /tmp/gh.deb /opt/cli

# value: the sync helper needs a shell, git and gh. Keep npm and its build
# dependencies out of the running image. Both stages use Debian 13.
FROM debian:trixie-slim@sha256:faa19aad47c2bab02ff384beff2e98af8a452d6a089015a639b502e123d48979 AS runtime
# invariant: verify the three apt pins against the signed Trixie index together.
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
        ca-certificates=20250419+deb13u1 \
        git=1:2.47.3-0+deb13u1 \
        tini=0.19.0-3+b8 \
 && rm -rf /var/lib/apt/lists/* \
 && groupadd --gid 1000 node \
 && useradd --no-log-init --create-home --uid 1000 --gid 1000 node

COPY --from=install /usr/local/bin/node /usr/local/bin/node
COPY --from=install /opt/cli/usr/bin/gh /usr/local/bin/gh
COPY --from=install /opt/runtime/ /usr/local/

# invariant: the chart mounts the data volume for this uid and gid.
USER 1000:1000
ENV NODE_ENV=production \
    HOME=/home/node
WORKDIR /data
EXPOSE 8080

# hazard: orphaned git processes are reparented to the main process and Node never reaps
# them: without an init they stay zombies until the pod reaches its process limit.
# invariant: tini forwards SIGTERM to the adapter, which supervises the local brain and the
# Git sync loop.
ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/node", "/opt/openknowledge/server.mjs"]
