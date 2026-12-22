#!/usr/bin/env bash
# 从 deb-transfer 仓库安装或更新微信，并修复 Wayland 下的输入法候选栏。
set -euo pipefail

source "$(dirname -- "${BASH_SOURCE[0]}")/../lib/deb-transfer.sh"

configure_wechat_input_method() (
    [[ "${XDG_SESSION_TYPE:-}" == wayland ]] || return 0

    local apps_dir="${XDG_DATA_HOME:-${HOME}/.local/share}/applications"
    local src_desktop=/usr/share/applications/wechat.desktop
    local dst_desktop="${apps_dir}/wechat.desktop"
    local temp_desktop

    # 优先保留已有的用户级启动器设置，首次安装时以系统启动器为模板。
    if [[ -f "$dst_desktop" ]]; then
        src_desktop="$dst_desktop"
    fi
    mkdir -p -- "$apps_dir"
    temp_desktop="$(mktemp -- "${apps_dir}/.wechat-desktop.XXXXXXXX")"
    trap 'rm -f -- "$temp_desktop"' EXIT

    # 仅修改主启动命令，为微信进程切换输入法接口。
    if ! awk '
        /^\[/ { in_entry = ($0 == "[Desktop Entry]") }
        in_entry && /^Exec=/ {
            if ($0 == "Exec=/usr/bin/wechat %U") {
                $0 = "Exec=/usr/bin/env -u QT_IM_MODULES QT_IM_MODULE=text-input-unstable-v3 /usr/bin/wechat %U"
            }
            if ($0 == "Exec=/usr/bin/env -u QT_IM_MODULES QT_IM_MODULE=text-input-unstable-v3 /usr/bin/wechat %U") {
                configured++
            }
            exec_count++
        }
        { print }
        END { if (configured != 1 || exec_count != 1) exit 1 }
    ' "$src_desktop" > "$temp_desktop"; then
        printf '无法为微信配置输入法，请检查启动器 %s 的 Exec 字段。\n' "$src_desktop" >&2
        return 1
    fi

    # 通过原子替换写入用户级启动器，内容一致时保留已有文件。
    if ! cmp -s -- "$temp_desktop" "$dst_desktop"; then
        chmod 0644 -- "$temp_desktop"
        mv -fT -- "$temp_desktop" "$dst_desktop"
    fi
)

install_deb_transfer_package deb-transfer-wechat
configure_wechat_input_method
