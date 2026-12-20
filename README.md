# 网桥管家 · iStoreOS

适用于局域网地址为 `192.168.100.1` 的 x86_64 主路由。准备好 Docker、Compose v2 和已挂载的数据盘，通过 SSH 以 root 执行。

## 打开中文管理面板

```sh
curl -4fsSL https://raw.githubusercontent.com/chen1204-st/netbridge-install/main/install.sh -o /root/netbridge-install.sh && sh /root/netbridge-install.sh menu
```

按 **1** 安装或启动，**2** 刷新状态，**3** 卸载并保留数据，**0** 退出。打开面板不会自动安装。以后可离线执行 `sh /root/netbridge-install.sh menu`。

输入已有的父目录，例如 `/vol1/1000/docker`，脚本会自动创建 `/vol1/1000/docker/netbridge`。父目录可以包含其他应用。输入完整的 `netbridge` 路径也不会重复追加。首次安装直接回车使用默认目录，之后回车沿用上次安装位置。

脚本记住上次成功安装的位置。卸载保留数据、配置、编排文件和本地镜像。更换位置请先卸载，原数据不会自动迁移。

## 直接执行

下载脚本后可跳过菜单，任选一条执行。

```sh
sh /root/netbridge-install.sh install
sh /root/netbridge-install.sh install /vol1/1000/docker
sh /root/netbridge-install.sh status
sh /root/netbridge-install.sh uninstall
```

安装完成后打开 [网桥管家](http://192.168.100.1:32861/)。安装包从 GitHub Releases 免登录下载并校验。容器使用主机网络并挂载 Docker 套接字用于读取容器信息，请仅在可信局域网使用。

1.0.2 的宿主更新服务依赖固定路径，默认目录沿用原 1Panel 编排和宿主更新服务，网页更新需私有 Docker Hub 授权。自定义目录将配置、数据和编排文件放在所选目录，不启用网页更新。
