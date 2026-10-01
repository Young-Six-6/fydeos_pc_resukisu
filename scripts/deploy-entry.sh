#!/usr/bin/env bash
set -Eeuo pipefail
export PC_PACKAGE_DIR=${1:?Supply the package directory on FydeOS}
bash "$PC_PACKAGE_DIR/scripts/deploy-pc.sh" "${2:?Supply iris or apu}"
