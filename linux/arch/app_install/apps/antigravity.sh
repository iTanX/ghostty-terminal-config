#!/usr/bin/env bash
# 从 AUR 安装 Antigravity 2.0 桌面端（不含 IDE）。
set -euo pipefail

main() {
    local aur_helper=''

    # 1. 检查运行环境与受支持的 CPU 架构。
    if [[ "$EUID" -eq 0 || "$(uname -s)" != Linux ]]; then
        printf '请在 Arch Linux 上以普通用户运行。\n' >&2
        return 1
    fi
    case "$(uname -m)" in
        x86_64|aarch64) ;;
        *) printf 'Antigravity 仅支持 x86_64 和 aarch64。\n' >&2; return 1 ;;
    esac

    # 2. 复用已安装的软件包，否则通过本机 AUR 助手安装。
    if pacman -Q antigravity >/dev/null 2>&1; then
        printf 'Antigravity 已安装。\n'
        return 0
    fi
    if command -v yay >/dev/null 2>&1; then
        aur_helper=yay
    elif command -v paru >/dev/null 2>&1; then
        aur_helper=paru
    else
        printf '未找到 yay 或 paru，请先安装 AUR 助手后重试。\n' >&2
        return 1
    fi

    "$aur_helper" -S --needed --noconfirm antigravity
}

main "$@"
