#!/usr/bin/env bash
# Local Synopsys VCS entry point. VCS must be installed and configured.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

TEST_NAME="${1:-burst_seq_w_busy_in_read_write_trans}"
if (( $# > 0 )); then
    shift
fi

if ! command -v vcs >/dev/null 2>&1; then
    echo "Error: vcs not found. Configure your VCS environment first." >&2
    exit 127
fi

vcs -full64 -sverilog "+define+TEST_NAME=${TEST_NAME}" -f sim/filelist.f
./simv "$@"
