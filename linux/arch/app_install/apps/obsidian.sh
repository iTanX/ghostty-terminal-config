#!/usr/bin/env bash
# 从 Arch 官方仓库安装 Obsidian。
set -euo pipefail

main() {
    # 1. 检查运行环境。
    if [[ "$EUID" -eq 0 || "$(uname -s)" != Linux ]]; then
        printf '请在 Arch Linux 上以普通用户运行。\n' >&2
        return 1
    fi

    # 2. 安装官方仓库版本，复用已安装的软件包。
    if pacman -Q obsidian >/dev/null 2>&1; then
        printf 'Obsidian 已安装。\n'
        return
    fi
    sudo pacman -S --needed --noconfirm obsidian
}

main "$@"
