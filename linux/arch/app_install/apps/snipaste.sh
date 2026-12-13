#!/usr/bin/env bash
# 通过 AppManager 安装 Snipaste，并设置 GNOME 的 Ctrl + F1 截图快捷键。
set -euo pipefail

source "$(dirname -- "${BASH_SOURCE[0]}")/../lib/appmanager.sh"

install_snipaste() {
    local manager="$1" download_dir="${HOME}/Downloads" configured_dir archive
    local digest='e8046ff2045b668ba5fac6d773d83731313a4f00ba171147c6fa1a1385240334'

    # 3.1 在用户下载目录复用或下载官方 AppImage。
    if command -v xdg-user-dir >/dev/null 2>&1; then
        configured_dir="$(xdg-user-dir DOWNLOAD)"
        if [[ "$configured_dir" == /* && "$configured_dir" != "$HOME" ]]; then
            download_dir="$configured_dir"
        fi
    fi
    mkdir -p -- "$download_dir"
    archive="${download_dir}/Snipaste-2.11.3-x86_64.AppImage"
    if [[ -L "$archive" || ( -e "$archive" && ! -f "$archive" ) ]]; then
        printf '下载路径已被其他类型的文件占用：%s\n' "$archive" >&2
        return 1
    fi
    if [[ -f "$archive" ]]; then
        if ! appimage_matches_sha256 "$archive" "$digest"; then
            printf '下载目录中的 Snipaste AppImage 校验失败：%s\n' "$archive" >&2
            return 1
        fi
    else
        download_verified_appimage "https://download.snipaste.com/archives/${archive##*/}" "$archive" "$digest"
    fi

    # 3.2 由 AppManager 移入默认安装目录并登记菜单入口。
    appmanager_install_image "$manager" "$archive" Snipaste.desktop '' "$digest"
}

configure_shortcut() {
    local name="$1" command_line="$2" binding="$3"
    /usr/bin/python3 -I - "$name" "$command_line" "$binding" <<'PY'
import os
import sys

name, command, binding = sys.argv[1:]
try:
    # 4.1 检查 GNOME 会话及快捷键设置权限。
    if 'gnome' not in os.environ.get('XDG_CURRENT_DESKTOP', '').lower():
        raise RuntimeError('当前桌面不是 GNOME')
    try:
        from gi.repository import Gio
    except ImportError as error:
        raise RuntimeError('缺少 python-gobject') from error

    source = Gio.SettingsSchemaSource.get_default()
    parent_id = 'org.gnome.settings-daemon.plugins.media-keys'
    child_id = parent_id + '.custom-keybinding'
    if not source or not all(source.lookup(s, True) for s in (parent_id, child_id)):
        raise RuntimeError('缺少 GNOME 快捷键设置组件')
    parent = Gio.Settings.new(parent_id)
    if not parent.is_writable('custom-keybindings'):
        raise RuntimeError('系统不允许修改自定义快捷键')
    paths = list(parent.get_strv('custom-keybindings'))
    children = [(p, Gio.Settings.new_with_path(child_id, p)) for p in paths]

    def normalized(key):
        return key.lower().replace('<primary>', '<control>').replace('<ctrl>', '<control>')

    # 4.2 复用已有的 Snipaste 条目，并检查自定义快捷键冲突。
    selected = None
    for path, settings in children:
        current_name = settings.get_string('name')
        if settings.get_string('command') == command or current_name == name:
            if selected is not None:
                raise RuntimeError('已有多个 Snipaste 截图快捷键，请手动确认要使用的条目')
            selected = (path, settings)
        elif normalized(settings.get_string('binding')) == normalized(binding):
            raise RuntimeError(f'快捷键已被其他自定义命令占用：{current_name}')

    # 4.3 检查 GNOME 内置快捷键冲突。
    schemas, _ = source.list_schemas(True)
    for schema_id in schemas:
        if not (schema_id.endswith('.keybindings') or schema_id == parent_id):
            continue
        schema = source.lookup(schema_id, True)
        settings = Gio.Settings.new(schema_id)
        for key in schema.list_keys():
            value = settings.get_value(key)
            if value.get_type_string() == 'as':
                if any(normalized(item) == normalized(binding) for item in value.unpack()):
                    raise RuntimeError(f'快捷键已被系统设置占用：{schema_id} / {key}')

    # 4.4 写入截图命令及按键，提交后读取验证。
    if selected is None:
        index = 0
        base = '/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/'
        while f'{base}custom{index}/' in paths:
            index += 1
        path = f'{base}custom{index}/'
        selected = (path, Gio.Settings.new_with_path(child_id, path))
    path, settings = selected
    values = {'name': name, 'command': command, 'binding': binding}
    if not all(settings.is_writable(key) for key in values):
        raise RuntimeError('系统不允许修改该快捷键')
    settings.delay()
    for key, text in values.items():
        if not settings.set_string(key, text):
            raise RuntimeError(f'无法写入快捷键字段：{key}')
    settings.apply()
    if path not in paths and not parent.set_strv('custom-keybindings', paths + [path]):
        raise RuntimeError('无法注册快捷键')
    Gio.Settings.sync()
    if path not in parent.get_strv('custom-keybindings') or any(
        settings.get_string(key) != text for key, text in values.items()
    ):
        raise RuntimeError('快捷键写入后验证失败')
    print(f'已配置快捷键：{name} → {binding}')
except Exception as error:
    print(f'无法自动配置快捷键：{error}', file=sys.stderr)
    sys.exit(1)
PY
}

main() {
    local manager installed shortcut_command

    # 1. 检查 Snipaste 官方 AppImage 支持的架构。
    if [[ "$(uname -m)" != x86_64 ]]; then
        printf 'Snipaste 的当前软件包要求 Linux x86_64。\n' >&2
        return 1
    fi

    # 2. 准备 AppManager 并应用通用便携设置。
    prepare_appmanager manager

    # 3. 复用 AppManager 已登记的 Snipaste，或下载安装，并写入官方最新版更新直链。
    installed="$(appmanager_installed_path Snipaste.desktop)"
    if [[ -z "$installed" ]]; then
        install_snipaste "$manager"
        installed="$(appmanager_installed_path Snipaste.desktop)"
    fi
    if [[ -d "$installed" ]]; then
        installed="$installed/AppRun"
    fi
    if [[ ! -f "$installed" || ! -x "$installed" ]]; then
        printf '未找到 AppManager 登记的 Snipaste 启动程序。\n' >&2
        return 1
    fi
    appmanager_set_update_link Snipaste.desktop 'https://dl.snipaste.com/linux'
    printf 'Snipaste 已就绪，AppManager 更新源：https://dl.snipaste.com/linux\n'

    # 4. 配置截图快捷键。
    shortcut_command="$(/usr/bin/python3 -I -c 'import shlex, sys; print(shlex.join([sys.argv[1], "snip"]))' "$installed")"
    if ! configure_shortcut 'Snipaste 截图' "$shortcut_command" '<Control>F1'; then
        # 4.5 打印手动配置步骤。
        printf '\n在系统设置 → 键盘 → 自定义快捷键中编辑或添加：\n'
        printf '  名称：Snipaste 截图\n  命令：%s\n  快捷键：Ctrl + F1（如被占用，请先解除原绑定）\n' "$shortcut_command"
    fi
    printf '使用提示：先从应用菜单启动 Snipaste 并保持后台运行，再按 Ctrl + F1 截图。\n'
}

main "$@"
