#!/bin/sh
# iStoreOS amd64 · 网桥管家 Docker
set -eu
umask 077
default=/vol1/1000/docker/netbridge
record=/root/.netbridge-path
base=$default
dir=/vol1/1000/docker/1panel/docker/compose/netbridge
legacy_dir=$dir
unset DOCKER_HOST DOCKER_CONTEXT COMPOSE_FILE COMPOSE_PROJECT_NAME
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
location() {
    base=$default
    if [ -f "$record" ]; then base=$(cat "$record"); fi
    if [ -n "$id" ]; then
        mount=$(docker inspect -f '{{range .Mounts}}{{if eq .Destination "/data"}}{{.Source}}{{end}}{{end}}' "$id")
        case "$mount" in /*/data) base=${mount%/data} ;; *) fail '同名容器挂载不匹配' ;; esac
        owned "$id"
    fi
    if [ -n "${1:-}" ]; then
        target=$1
        while [ "${target%/}" != "$target" ]; do target=${target%/}; done
        [ -n "$target" ] || fail '请选择数据盘上的父目录'
        case "$target" in
            */netbridge) ;;
            *) if [ "$target" != "$base" ]; then target=$target/netbridge; fi ;;
        esac
        [ -z "$id" ] || [ "$target" = "$base" ] || fail "已安装在 $base，请先卸载再换目录"
        base=$target
    fi
    case "$base/" in
        *//*|*/../*|*/./*|*[!a-zA-Z0-9_./-]*) fail '路径仅支持英文、数字、下划线、点和短横线' ;;
        /*/*/*) ;;
        *) fail '请输入完整的绝对路径，例如 /mnt/ssd/netbridge' ;;
    esac
    dir=$legacy_dir
    if [ "$base" != "$default" ]; then dir=$base; fi
    file=$dir/docker-compose.yml
}
menu() {
    accent= reset=
    if [ -t 1 ] && [ "${TERM:-}" != dumb ] && [ -z "${NO_COLOR:-}" ]; then
        accent=$(printf '\033[1;36m')
        reset=$(printf '\033[0m')
    fi
    while :; do
        printf '\n%s━━  网桥管家  ·  iStoreOS  ━━━━━━━━━━━%s\n' "$accent" "$reset"
        sh "$0" status </dev/null || echo '无法读取状态，请检查 Docker 和安装目录'
        printf '%s────────────────────────────────────%s\n' "$accent" "$reset"
        printf '  1  安装或启动      2  刷新状态\n  3  卸载并保留数据  0  退出\n\n请选择 [0-3]  '
        IFS= read -r choice || return 0
        case "$choice" in
            1)
                echo '自动创建 netbridge 子目录，已有目录会复用。仅默认目录支持网页更新。'
                printf '父目录（如 /vol1/1000/docker，回车沿用上方安装目录）  '
                IFS= read -r target || return 0
                sh "$0" install "$target" </dev/null || echo '安装未完成'
                ;;
            2) continue ;;
            3)
                printf '确认卸载网桥管家并保留数据？[y/N]  '
                IFS= read -r answer || return 0
                case "$answer" in
                    y|Y) sh "$0" uninstall </dev/null || echo '卸载未完成' ;;
                    *) echo '已取消' ;;
                esac ;;
            0) return 0 ;;
            *) echo '请输入 0 到 3' ;;
        esac
    done
}
main() {
    case "$1" in
        install|status|uninstall) ;;
        menu) menu; return 0 ;;
        help) echo 'sh install.sh [menu | install [目录] | status | uninstall]'; return 0 ;;
        *) fail '未知操作';;
    esac
    [ "$(id -u)" = 0 ] && [ -f /etc/openwrt_release ] && [ "$(uname -m)" = x86_64 ] || fail '需要 iStoreOS x86_64 的 root 终端'
    docker info >/dev/null || fail 'Docker 未启动'
    id=$(docker ps -aq --no-trunc --filter 'name=^/netbridge$')
    if [ "$1" = install ]; then location "${2:-}"; else location; fi
    if [ "$1" = status ]; then
        printf '  安装目录   %s\n' "$base"
        if [ -z "$id" ]; then
            echo '  运行状态   未安装'
        else
            docker ps -a --filter "id=$id" --format '  运行状态   {{.Status}}'
            echo '  管理地址   http://192.168.100.1:32861/'
        fi
        if [ "$base" != "$default" ]; then
            echo '  网页更新   自定义目录不启用宿主更新服务'
        elif [ -n "$id" ]; then
            if api >/dev/null 2>&1; then echo '  更新服务   已连接'; else echo '  更新服务   未连接'; fi
        fi
        return 0
    fi
    for path in "$base" "$base/config" "$base/data" "$dir" "$file" "$svc" "$base/updater"; do
        [ ! -L "$path" ] || fail "拒绝操作符号链接 $path"
    done
    if [ -e "$svc" ]; then
        [ "$base" = "$default" ] || fail '请先卸载默认目录的更新服务'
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
    printf '安装位置   %s\n' "$base"
    docker compose version >/dev/null
    [ -S /var/run/docker.sock ] || fail '请检查 Docker 套接字'
    parent=${base%/*}
    [ -d "$parent" ] && [ "$(cd "$parent" && pwd -P)" = "$parent" ] || fail "请检查上级目录已挂载且无符号链接 $parent"
    if [ "$base" != "$default" ] && [ -z "$id" ] && [ ! -f "$file" ] && [ -d "$base" ]; then
        [ -z "$(ls -A "$base")" ] || fail "目标子目录已有其他文件，请检查 $base"
    fi
    [ "$base" != "$default" ] || [ ! -e "$base/updater" ] || check_helper "$base/updater"
    mkdir -p "$base" "$dir"
    if [ -z "$id" ] || { [ "$base" = "$default" ] && [ ! -e "$base/updater" ]; }; then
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
    [ -e "$file" ] || (set -C; compose > "$file")
    dc config -q
    if [ ! -d "$base/config" ]; then mkdir -m 755 "$base/config"; chmod 755 "$base/config"; fi
    if [ ! -d "$base/data" ]; then
        mkdir -m 700 "$base/data"
        chown 65532:65532 "$base/data"
    fi
    [ "$(stat -c '%u' "$base/data")" = 65532 ] || fail '请核对数据目录属主，应为 65532'
    if [ "$base" = "$default" ] && [ ! -e "$base/updater" ]; then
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
    tmp=$(mktemp "$record.XXXXXX")
    printf '%s\n' "$base" > "$tmp"
    mv -f "$tmp" "$record"
    if [ "$base" = "$default" ]; then
        if [ ! -e "$svc" ]; then (set -C; service > "$svc"); chmod 755 "$svc"; fi
        "$svc" enabled || "$svc" enable
        "$svc" status >/dev/null 2>&1 || "$svc" start
    fi
    tries=0
    until { [ "$base" != "$default" ] || api >/dev/null 2>&1; } && [ "$(docker inspect -f '{{.State.Health.Status}}' netbridge)" = healthy ]; do
        tries=$((tries+1))
        [ "$tries" -lt 100 ] || fail '请检查容器健康状态和更新服务'
        sleep 1
    done
    echo '已就绪 http://192.168.100.1:32861/'
}
main "${1:-install}" "${2:-}"
