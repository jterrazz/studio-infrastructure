# syntax=docker/dockerfile:1
# The image standard: docs/reference/dockerfile.md. There is no build: the
# server is upstream's published npm package, so the image installs one pinned version.
#
# outside: not distroless. OpenKnowledge runs a git preflight at boot and its history and sync
# shell out to the git binary, and gh is how it finds its GitHub credential headless (upstream
# docs/remote-control/methods/docker.mdx, features/git/sync.mdx). Copying git and its libraries
# into a distroless runtime would be a hand-kept list of shared objects; the slim image of the
# same Debian release the standard builds on is the honest runtime.
FROM node:24-trixie-slim@sha256:dba4ec110a0d6a2f5c030319586a231e634325e344b80577e25f9cbf303aa6f7 AS runtime

# value: git, the hard boot requirement; gh, the credential source (GH_TOKEN from the environment);
# ca-certificates for both. Nothing else: no compiler, no editor, no curl.
# outside: Debian replaces security revisions in its live package indexes.
# hadolint ignore=DL3008
RUN apt-get update \
 && apt-get install -y --no-install-recommends git gh ca-certificates \
 && rm -rf /var/lib/apt/lists/*

# hazard: pin the version; an unpinned install reuses a cached layer and silently stays old.
# invariant: the tag manifest.yaml pins; .github/workflows/images.yaml reads it here and refuses a mismatch.
ARG OPEN_KNOWLEDGE_VERSION=0.89.23
RUN npm install -g --omit=dev "@inkeep/open-knowledge@${OPEN_KNOWLEDGE_VERSION}" \
 && npm cache clean --force

# invariant: uid 1000 is the image's own `node` user, the uid the chart runs pods as.
USER 1000:1000
ENV NODE_ENV=production \
    PORT=8080 \
    OK_BIND=0.0.0.0 \
    HOME=/home/node
WORKDIR /data
EXPOSE 8080

# invariant: exec form, node as PID 1; the project on /data is prepared by startup.sh, the manifest's migrate task.
ENTRYPOINT ["/usr/local/bin/node", "/usr/local/lib/node_modules/@inkeep/open-knowledge/dist/cli.mjs", "start"]
