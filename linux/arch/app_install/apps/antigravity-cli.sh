#!/usr/bin/env bash
# 通过 Google 官方脚本安装或更新 Antigravity CLI（agy）。
set -euo pipefail

run_official_installer() (
    local installer_url='https://antigravity.google/cli/install.sh'
    local temp_dir installer

    # 下载官方安装脚本到临时目录并运行，由官方脚本完成 SHA-512 校验与环境初始化。
    temp_dir="$(mktemp -d)"
    trap 'rm -rf -- "$temp_dir"' EXIT
    installer="$temp_dir/install.sh"
    printf '正在下载 Antigravity CLI 官方安装脚本……\n'
    curl --fail --location --retry 3 --connect-timeout 15 --remove-on-error \
        --proto '=https' --proto-redir '=https' --output "$installer" "$installer_url"
    bash "$installer"
)

main() {
    local binary_path="${HOME}/.local/bin/agy"

    # 1. 检查运行环境、架构与必需命令。
    if [[ "$EUID" -eq 0 || "$(uname -s)" != Linux ]]; then
        printf '请在 Arch Linux 上以普通用户运行。\n' >&2
        return 1
    fi
    case "$(uname -m)" in
        x86_64|aarch64) ;;
        *) printf 'Antigravity CLI 仅支持 x86_64 和 aarch64。\n' >&2; return 1 ;;
    esac
    if pacman -Q antigravity-cli >/dev/null 2>&1; then
        printf '已通过 Pacman 安装了 antigravity-cli，请先移除该软件包以避免与 ~/.local/bin/agy 冲突。\n' >&2
        return 1
    fi
    if ! command -v curl >/dev/null 2>&1; then
        sudo pacman -S --needed --noconfirm curl
    fi

    # 2. 已安装时执行内置自更新，否则运行官方安装脚本。
    if [[ -x "$binary_path" ]]; then
        "$binary_path" update
        return 0
    fi
    run_official_installer
    if [[ ! -x "$binary_path" ]]; then
        printf '未找到安装后的 Antigravity CLI：%s\n' "$binary_path" >&2
        return 1
    fi
}

main "$@"
