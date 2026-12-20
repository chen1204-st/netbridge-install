# 网桥管家 · iStoreOS

适用于 x86_64 主路由，管理地址为 `192.168.100.1`。请先确保 Docker 和 Compose v2 已可用，数据盘已挂载到 `/vol1/1000/docker`，然后通过 SSH 以 root 执行。

## 安装

```sh
curl -4fsSL https://raw.githubusercontent.com/chen1204-st/netbridge-install/main/install.sh -o /root/netbridge-install.sh && sh /root/netbridge-install.sh
```

安装完成后打开 [网桥管家](http://192.168.100.1:32861/)。脚本从 GitHub Releases 免登录下载并校验运行包。容器使用主机网络，挂载 Docker 套接字用于读取容器信息，并安装宿主更新服务。请只在可信局域网内使用。

## 卸载

```sh
sh /root/netbridge-install.sh uninstall
```

卸载容器和宿主更新服务，保留 `/vol1/1000/docker/netbridge`、编排文件和本地镜像。重新安装可沿用配置。

## 查看状态

```sh
sh /root/netbridge-install.sh status
```

1.0.2 版安装与卸载均无需登录。网页内的更新功能仍需私有 Docker Hub 拉取权限，自动更新默认关闭。
