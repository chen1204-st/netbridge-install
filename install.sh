#!/bin/sh
# iStoreOS amd64 · 网桥管家 Docker
set -eu
umask 077
base=/vol1/1000/docker/netbridge
dir=/vol1/1000/docker/1panel/docker/compose/netbridge
file=$dir/docker-compose.yml
svc=/etc/init.d/netbridge-update
archive_url=https://github.com/chen1204-st/netbridge-install/releases/download/v1.0.2/netbridge-amd64.tar.gz
archive_sha=f128a0ae2006c26d4c33b92a3ef2337b66f512bcb6d40fe0b071988f422657a3
pinned=sha256:35ff5db8bd3232e10925766fc98cdb0ee5e18cf49ea620c3e518004387cab9ff
image=cyy2712/netbridge-docker:latest
helper_sha=a3784e997e3a2ea27147cdd91ebc0e308bf80be493e97079846b218c23f21414
fail() { echo "$*" >&2; exit 1; }
api() { curl --noproxy '*' -fsS --max-time 6 --unix-socket "$base/config/update.sock" "$@" http://localhost/update; }
dc() { docker compose -p netbridge -f "$file" "$@"; }
compose() {
    cat <<EOF
services:
  netbridge:
    image: $image
    container_name: netbridge
    read_only: true
    cap_drop: [ALL]
    cap_add: [SETUID, SETGID, KILL]
    security_opt: [no-new-privileges:true]
    user: "0:0"
    restart: always
    network_mode: host
    environment:
      - TZ=Asia/Shanghai
    volumes:
      - $base/config:/config:ro
      - $base/data:/data
      - /etc/openwrt_release:/host/openwrt_release:ro
      - /var/run/docker.sock:/var/run/docker.sock:ro
    tmpfs:
      - /inventory:mode=0755,size=16m
EOF
}
service() {
    cat <<'EOF'
#!/bin/sh /etc/rc.common
START=99
STOP=10
USE_PROCD=1
start_service() {
    procd_open_instance
    procd_set_param command /vol1/1000/docker/netbridge/updater host-updater
    procd_set_param env PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/root
    procd_set_param respawn 3600 10 5
    procd_set_param stderr 1
    procd_close_instance
}
EOF
}
owned() {
    meta=$(docker inspect -f '{{.Config.Image}} {{index .Config.Labels "com.docker.compose.project"}} {{index .Config.Labels "com.docker.compose.service"}} {{range .Mounts}}{{if eq .Destination "/data"}}{{.Source}}{{end}}{{end}}' "$1")
    [ "$meta" = "$image netbridge netbridge $base/data" ] || fail '同名容器不属于此部署，已停止操作'
}
check_helper() {
    [ "$(sha256sum "$1" | cut -d' ' -f1)" = "$helper_sha" ] || fail '宿主更新程序校验失败，请核对安装脚本版本'
    [ "$(stat -c '%u:%a' "$1")" = 0:700 ] || fail '宿主更新程序权限不符'
}
idle() {
    if [ -S "$base/config/update.sock" ] && [ -f "$svc" ] && "$svc" status >/dev/null 2>&1; then
        state=$(api) || fail '请先检查更新服务'
        case "$state" in *'"busy":false'*) ;; *) fail '更新中，请稍后重试';; esac
    fi
}
main() {
    case "$1" in
        install|status|uninstall) ;;
        help) echo 'sh install.sh [install | status | uninstall]'; return 0 ;;
        *) fail '未知操作';;
    esac
    [ "$(id -u)" = 0 ] && [ -f /etc/openwrt_release ] && [ "$(uname -m)" = x86_64 ] || fail '需要 iStoreOS x86_64 的 root 终端'
    unset DOCKER_HOST DOCKER_CONTEXT COMPOSE_FILE COMPOSE_PROJECT_NAME
    docker info >/dev/null || fail 'Docker 未启动'
    id=$(docker ps -aq --no-trunc --filter 'name=^/netbridge$')
    if [ -n "$id" ]; then owned "$id"; fi
    if [ "$1" = status ]; then
        [ -n "$id" ] || { echo '未安装网桥管家容器'; return 0; }
        docker ps -a --filter "id=$id" --format '{{.Names}} {{.Image}} {{.Status}}'
        api || echo '更新服务未连接'
        return 0
    fi
    for path in "$base" "$base/config" "$base/data" "$dir" "$file" "$svc" "$base/updater"; do
        [ ! -L "$path" ] || fail "拒绝操作符号链接 $path"
    done
    if [ -e "$svc" ]; then
        [ "$(cat "$svc")" = "$(service)" ] || fail '同名服务定义不同，已保留'
    fi
    idle
    if [ "$1" = uninstall ]; then
        if [ -f "$svc" ]; then
            if "$svc" status >/dev/null 2>&1; then "$svc" stop; fi
            "$svc" disable
            rm "$svc"
        fi
        if [ -n "$id" ]; then
            docker stop -t 30 "$id" >/dev/null
            docker rm "$id" >/dev/null
        fi
        echo "已卸载网桥管家，保留 $base、编排文件、本地镜像"
        return 0
    fi
    if [ -e "$file" ]; then
        [ "$(sed 's/  *#.*$//;s/[[:space:]]*$//' "$file")" = "$(compose)" ] || fail '现有编排与安装模板不同，已保留原文件'
    fi
    docker compose version >/dev/null
    [ -d /vol1/1000/docker ] && [ -S /var/run/docker.sock ] || fail '请检查 /vol1/1000/docker 和 Docker 套接字'
    [ ! -e "$base/updater" ] || check_helper "$base/updater"
    mkdir -p "$base" "$dir"
    if [ -z "$id" ] || [ ! -e "$base/updater" ]; then
        if ! docker image inspect "$pinned" >/dev/null 2>&1; then
            archive=$(mktemp "$base/.image.XXXXXX")
            trap 'rm -f "$archive"' EXIT
            echo '正在从 GitHub 下载网桥管家 1.0.2'
            curl -4fLsS --proto '=https' --retry 3 --connect-timeout 15 --max-time 600 -o "$archive" "$archive_url"
            [ "$(sha256sum "$archive" | cut -d' ' -f1)" = "$archive_sha" ] || fail '安装包校验失败'
            docker load -i "$archive"
            rm -f "$archive"
            trap - EXIT
        fi
        [ "$(docker image inspect -f '{{.Id}}' "$pinned")" = "$pinned" ] || fail '镜像版本不符'
        if [ -z "$id" ]; then docker tag "$pinned" "$image"; fi
    fi
    if [ ! -d "$base/config" ]; then mkdir -m 755 "$base/config"; chmod 755 "$base/config"; fi
    if [ ! -d "$base/data" ]; then
        mkdir -m 700 "$base/data"
        chown 65532:65532 "$base/data"
    fi
    [ "$(stat -c '%u' "$base/data")" = 65532 ] || fail '请核对数据目录属主，应为 65532'
    [ -e "$file" ] || (set -C; compose > "$file")
    dc config -q
    if [ ! -e "$base/updater" ]; then
        tmp=$(mktemp "$base/.updater.XXXXXX")
        trap 'rm -f "$tmp"' EXIT
        stage=$(docker create --network none "$pinned" --healthcheck)
        trap 'docker rm "$stage" >/dev/null 2>&1 || :; rm -f "$tmp"' EXIT
        docker cp "$stage:/app/netbridge" "$tmp"
        docker rm "$stage" >/dev/null
        trap 'rm -f "$tmp"' EXIT
        chmod 700 "$tmp"
        check_helper "$tmp"
        mv "$tmp" "$base/updater"
        trap - EXIT
    fi
    if [ -z "$id" ]; then
        dc up -d --pull never --no-deps --wait --wait-timeout 100 netbridge
    else
        case "$(docker inspect -f '{{.State.Status}}' "$id")" in
            created|exited) docker start "$id" >/dev/null ;;
            running|restarting) ;;
            *) fail "请先核对 netbridge 容器运行状态" ;;
        esac
    fi
    owned netbridge
    if [ ! -e "$svc" ]; then (set -C; service > "$svc"); chmod 755 "$svc"; fi
    "$svc" enabled || "$svc" enable
    "$svc" status >/dev/null 2>&1 || "$svc" start
    tries=0
    until api >/dev/null 2>&1 && [ "$(docker inspect -f '{{.State.Health.Status}}' netbridge)" = healthy ]; do
        tries=$((tries+1))
        [ "$tries" -lt 100 ] || fail '请检查容器健康状态和更新服务'
        sleep 1
    done
    echo '已就绪 http://192.168.100.1:32861/'
}
main "${1:-install}" </dev/null
