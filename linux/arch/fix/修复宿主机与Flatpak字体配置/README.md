# 修复宿主机与 Flatpak 字体配置

## 作用

统一配置宿主机与当前用户 Flatpak 应用的字体渲染参数和通用字体族优先级，避免在中文环境（如 `LANG=zh_CN.UTF-8`）下因系统规则回退到韩文字形（CJK KR），并让 Flatpak 应用共享宿主机的字体规则。

脚本会完成以下操作：

1. 写入 `${XDG_CONFIG_HOME:-$HOME/.config}/fontconfig/fonts.conf`：
   - 开启抗锯齿、`hintslight` 微调、`rgb` 子像素渲染与 `lcddefault` 滤镜。
   - 使用 `mode="prepend" binding="strong"` 调整通用字体族优先级（不影响应用显式指定的已安装字体）：
     - `sans-serif` / `system-ui` / `ui-sans-serif` / `serif`：`Noto Sans` → `Noto Sans CJK SC` → `Adwaita Sans` → `Noto Color Emoji`。
     - `monospace` / `ui-monospace`：`JetBrainsMono Nerd Font Mono` → `JetBrains Mono` → `Maple Mono NF CN` → `Adwaita Mono` → `Noto Sans Mono CJK SC` → `Noto Color Emoji`。
2. 写入 `${XDG_CONFIG_HOME:-$HOME/.config}/fontconfig/flatpak-fonts.conf`，依次加载 Flatpak 运行时默认配置 `/etc/fonts/fonts.conf` 与宿主机 `fonts.conf`。
3. 通过 `flatpak override --user` 为当前用户的 Flatpak 应用以只读方式挂载 fontconfig 目录，并设置 `FONTCONFIG_FILE`。

当目标文件已存在且内容不同时，脚本会自动备份原文件为 `<原路径>.bak.<时间戳>.<PID>`；重复运行且内容无变化时不会重复备份。

## 使用方法

需要已安装并完成初始化的 `flatpak`。以普通用户进入本目录运行（不要使用 `sudo`）：

```bash
bash fix-host-and-flatpak-fonts.sh
```

执行完成后，完全退出并重新打开应用使新字体规则生效。

## 撤销

如需恢复，请按脚本输出的备份路径还原 `~/.config/fontconfig/fonts.conf`（或删除新建的 `fonts.conf` 与 `flatpak-fonts.conf`），并清除对应的 Flatpak 用户覆盖参数：

```bash
flatpak override --user --nofilesystem="${XDG_CONFIG_HOME:-$HOME/.config}/fontconfig" --unset-env=FONTCONFIG_FILE
```
