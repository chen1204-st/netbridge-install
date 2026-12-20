# 网桥管家 · iStoreOS

适用于局域网地址为 `192.168.100.1` 的 x86_64 主路由。准备好 Docker、Compose v2 和已挂载的数据盘，通过 SSH 以 root 执行。

## 打开中文管理面板

```sh
curl -4fsSL https://raw.githubusercontent.com/chen1204-st/netbridge-install/main/install.sh -o /root/netbridge-install.sh && sh /root/netbridge-install.sh menu
```

按 **1** 安装或启动，**2** 刷新状态，**3** 卸载并保留数据，**4** 一键更新，**0** 退出。打开面板不会自动安装。以后可离线执行 `sh /root/netbridge-install.sh menu`。

输入已有的父目录，例如 `/vol1/1000/docker`，脚本会自动创建 `/vol1/1000/docker/netbridge`。父目录可以包含其他应用。输入完整的 `netbridge` 路径也不会重复追加。首次安装直接回车使用默认目录，之后回车沿用上次安装位置。

脚本记住上次成功安装的位置。卸载保留数据、配置、编排文件和本地镜像。更换位置请先卸载，原数据不会自动迁移。

## 网页一键更新

1.0.4 起，在「系统设置 → 运行状态 → GitHub 更新」点击「一键更新」。网页与 SSH 共用 GitHub Releases，无需 Docker Hub 授权。默认关闭自动更新，开启后每天上海时间凌晨 4 点检查。管理页只应在可信局域网开放。

## 升级旧面板

升级 1.0.3 或更早版本时，先执行上方下载命令更新本机面板，按 **4** 一次完成宿主服务和应用升级。之后可直接在网页更新。使用默认目录或自定义目录均可，安装目录需由 root 持有且不可被组或其他用户写入。更新只短暂中断网桥管家。

脚本读取 GitHub 最新正式版的 version.txt，先核对版本，校验下载包 SHA-256 和镜像 ID 后再更换容器。原有数据目录保持不变，已有 state.json 会备份到安装目录。新版健康检查失败时尝试切回原镜像。若 GitHub 暂时不可用，可稍后重试。

## 直接执行

下载脚本后可跳过菜单，任选一条执行。

```sh
sh /root/netbridge-install.sh install
sh /root/netbridge-install.sh install /vol1/1000/docker
sh /root/netbridge-install.sh status
sh /root/netbridge-install.sh update
sh /root/netbridge-install.sh uninstall
```

安装完成后打开 [网桥管家](http://192.168.100.1:32861/)。安装包从 GitHub Releases 免登录下载并校验。容器使用主机网络并挂载 Docker 套接字用于读取容器信息，请仅在可信局域网使用。

宿主更新服务调用固定的 `/root/netbridge-install.sh`，请保留脚本并确保只有 root 可写。
