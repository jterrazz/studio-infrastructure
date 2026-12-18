#!/bin/bash
set -euo pipefail
node "$(dirname "$0")/adapter.test.mjs"
