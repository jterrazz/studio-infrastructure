# syntax=docker/dockerfile:1
# The image standard: docs/guides/add-an-application.md#the-image. There is no build: the
# server is upstream's published npm package, so the image installs one pinned version.
#
# outside: the sync helper needs git and gh with their shared libraries.
FROM node:24-trixie-slim@sha256:dba4ec110a0d6a2f5c030319586a231e634325e344b80577e25f9cbf303aa6f7 AS runtime

# value: git for the clone and sync; gh, the credential source (GH_TOKEN from the environment);
# ca-certificates for both; tini, the init. Nothing else: no compiler, no editor, no curl.
# invariant: refresh the four arm64 versions together from the signed Trixie indexes before a new image revision.
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
        git=1:2.47.3-0+deb13u1 \
        gh=2.46.0-3 \
        ca-certificates=20250419+deb13u1 \
        tini=0.19.0-3+b8 \
 && rm -rf /var/lib/apt/lists/*

# hazard: pin the version; an unpinned install reuses a cached layer and silently stays old.
# invariant: the tag manifest.yaml pins; .github/workflows/images.yaml reads it here and refuses a mismatch.
ARG OPEN_KNOWLEDGE_VERSION=1.0.1
RUN npm install -g --omit=dev "@inkeep/openknowledge@${OPEN_KNOWLEDGE_VERSION}" \
 && npm cache clean --force

# invariant: uid 1000 is the image's own `node` user, the uid the chart runs pods as.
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
