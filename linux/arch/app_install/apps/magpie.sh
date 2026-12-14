#!/usr/bin/env bash
# 从 ArchLinuxCN 仓库安装 Magpie。
set -euo pipefail

main() {
    # 1. 检查运行环境及 ArchLinuxCN 仓库配置。
    if [[ "$EUID" -eq 0 || "$(uname -s)" != Linux ]]; then
        printf '请在 Arch Linux 上以普通用户运行。\n' >&2
        return 1
    fi
    local repos
    repos="$(pacman-conf --repo-list)"
    if ! grep -Fxq archlinuxcn <<< "$repos"; then
        printf '未配置 archlinuxcn 仓库，请先在 /etc/pacman.conf 中启用后重试。\n' >&2
        return 1
    fi

    # 2. 从 ArchLinuxCN 安装 Magpie，复用已安装的软件包。
    if pacman -Q magpie >/dev/null 2>&1; then
        printf 'Magpie 已安装。\n'
        return 0
    fi
    sudo pacman -S --needed --noconfirm archlinuxcn/magpie
}

main "$@"
