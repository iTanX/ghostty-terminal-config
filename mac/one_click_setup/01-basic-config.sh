#!/bin/bash

set -euo pipefail

progress() {
    printf '\n==> %s\n' "$1"
}

# 1. 检查运行环境
progress "1. 检查运行环境"
if [ "$(uname -s)" != "Darwin" ] || [ "$(uname -m)" != "arm64" ]; then
    echo "错误：请在 Apple Silicon Mac 上原生运行本脚本。" >&2
    exit 1
fi
if [ "$(id -u)" -eq 0 ] || [ ! -x /opt/homebrew/bin/brew ]; then
    echo "错误：请使用普通用户运行，并先完成 00-system-preparation.sh。" >&2
    exit 1
fi

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
TERMINAL_INSTALL="$SCRIPT_DIR/../terminal/install.sh"
if [ ! -f "$TERMINAL_INSTALL" ]; then
    echo "错误：未找到终端安装脚本：$TERMINAL_INSTALL" >&2
    exit 1
fi

# 2. 安装终端环境
progress "2. 安装终端环境"
# 让安装器在当前会话也能使用刚装好的 Homebrew。
export PATH="/opt/homebrew/bin:$PATH"
exec /bin/bash "$TERMINAL_INSTALL"
