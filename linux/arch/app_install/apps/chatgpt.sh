#!/usr/bin/env bash
# 通过 OpenAI 官方 Arch 安装脚本配置签名仓库并安装或更新 ChatGPT。
set -euo pipefail

run_official_installer() (
    local installer_url='https://persistent.oaistatic.com/codex-app-prod/linux/install-arch.sh'
    local temp_dir installer

    # 下载官方安装脚本到临时目录并执行，由官方脚本校验 GPG 指纹与包签名。
    temp_dir="$(mktemp -d)"
    trap 'rm -rf -- "$temp_dir"' EXIT
    installer="$temp_dir/install-arch.sh"
    printf '正在下载 OpenAI 官方 Arch 安装脚本……\n'
    curl --fail --location --retry 3 --connect-timeout 15 --remove-on-error \
        --proto '=https' --proto-redir '=https' --output "$installer" "$installer_url"
    sudo bash "$installer"
)

main() {
    # 1. 检查运行环境与受支持的 CPU 架构。
    if [[ "$EUID" -eq 0 || "$(uname -s)" != Linux ]]; then
        printf '请在 Arch Linux 上以普通用户运行。\n' >&2
        return 1
    fi
    case "$(uname -m)" in
        x86_64|aarch64) ;;
        *) printf 'ChatGPT 官方 Arch 仓库仅支持 x86_64 和 aarch64。\n' >&2; return 1 ;;
    esac

    # 2. 已配置官方仓库时直接通过 Pacman 安装或更新，否则运行官方安装脚本。
    local repos
    repos="$(pacman-conf --repo-list)"
    if grep -Fxq openai-chatgpt <<< "$repos"; then
        sudo pacman -Syu --needed --noconfirm openai-chatgpt/chatgpt-bin
        return 0
    fi
    run_official_installer
}

main "$@"
