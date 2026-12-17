# Fcitx5 Num Lock 修复包

适用于 Arch Linux x86_64 上 GNOME Wayland 与 Fcitx5 输入路径中出现的小键盘状态异常。主包基于 Arch 的 Fcitx5 5.1.23，包含上游 [PR #1706](https://github.com/fcitx/fcitx5/pull/1706) 的完整补丁。Chrome 普通框和密码框的实际表现需在安装后验证。

## 重装后使用

1. 把这个文件夹完整复制到新系统。系统需能从 Arch 仓库安装所需的运行依赖。WowType 如有需要，按原方式单独安装。
2. 在桌面终端进入这个文件夹，运行 `./install.sh --check` 校验文件并查看主包信息。
3. 运行 `./install.sh`。脚本通过 `sudo pacman -U` 安装主包。
4. 注销 GNOME 后重新登录。Chrome 地址栏打开下面的本地测试页，保持 Num Lock 灯亮，在普通框和密码框分别按小键盘 7。普通框应显示数字，密码框应出现圆点。

```text
data:text/html,Text%20%3Cinput%3E%3Cbr%3EPassword%20%3Cinput%20type%3Dpassword%3E
```

## 更新与文件

- 本地包版本是 `5.1.23-1.1`。官方仓库发布更高版本后，正常执行 `sudo pacman -Syu` 即可接管更新，更新后可用同一页复测。
- `packages/` 保存用于安装的主包（不含可选的调试符号包）。
- `source/` 保存构建时使用的 `PKGBUILD` 与完整补丁。重新构建需要 Arch 构建工具、配方指定的上游签名公钥及网络。
- `SHA256SUMS` 可用于检查复制或备份过程中包与脚本是否损坏。
