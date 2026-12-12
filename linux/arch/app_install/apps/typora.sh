#!/usr/bin/env bash
# 从 deb-transfer 仓库安装或更新 Typora。
set -euo pipefail

source "$(dirname -- "${BASH_SOURCE[0]}")/../lib/deb-transfer.sh"

install_deb_transfer_package deb-transfer-typora typora

# 安装完成后提示许可证要求。
printf 'Typora 安装完成；完整功能需购买许可证。\n'
