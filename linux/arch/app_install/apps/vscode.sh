#!/usr/bin/env bash
# 从 deb-transfer 仓库安装或更新 Visual Studio Code。
set -euo pipefail

source "$(dirname -- "${BASH_SOURCE[0]}")/../lib/deb-transfer.sh"

install_deb_transfer_package deb-transfer-code code visual-studio-code-bin
