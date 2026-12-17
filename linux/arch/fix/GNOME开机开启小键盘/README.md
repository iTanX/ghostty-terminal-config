# GNOME 开机开启小键盘

## 作用

配置 GNOME 桌面在登录时默认开启小键盘（Num Lock），并让 GNOME 记住 Num Lock 的开关状态，避免重启或重新登录后小键盘默认关闭。

脚本通过 `gsettings` 修改 `org.gnome.desktop.peripherals.keyboard` 的以下键值：

- `numlock-state = true`：开启 Num Lock。
- `remember-numlock-state = true`：记住 Num Lock 状态。

## 使用方法

需要已安装 GNOME 桌面环境并具备 `gsettings` 命令。以当前 GNOME 桌面用户进入本目录执行（无需 `sudo`）：

```bash
bash enable-gnome-numlock.sh
```

脚本会打印修改后的配置值。执行完成后建议重启系统验证。

## 撤销

如需恢复 GNOME 默认设置，可执行：

```bash
gsettings reset org.gnome.desktop.peripherals.keyboard numlock-state
gsettings reset org.gnome.desktop.peripherals.keyboard remember-numlock-state
```
