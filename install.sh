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
releases=https://github.com/chen1204-st/netbridge-install/releases
version=1.0.12
archive_url=$releases/download/v$version/netbridge-amd64.tar.gz
archive_sha=48728c221a0de6d1ac33029b9a8945dc34d76caca18997bdfcd540c54506f717
legacy=sha256:35ff5db8bd3232e10925766fc98cdb0ee5e18cf49ea620c3e518004387cab9ff
pinned=sha256:b05195bd0d769d513ffba5d1536b6f4663b52a42417de90ee4829a39bb41a058
previous=sha256:7aabcfd1e01ad4b48e775d2adbd1d7e5f2b149b40034249074943991e7953ff3
image=cyy2712/netbridge-docker:latest
helper_sha=4b4614b01f492b71e5eabb963939ade14e0e4f64bfd23c9ae046f1bb830763f8
v111_helper=52623b8103dc268405e71cc6e1c486264ae53fe9c17c9e5741a0d10043a2146c
v110_helper=f97e6dd46a0f13e30ca061ad2447208aa8739c6823978089263c28c46d699bbb
v109_helper=42dc7978af111b587f098d4095c481260dac6a493074685634c3c45524c0bf38
v108_helper=5e2bbb740ab126596018a8d7f17f46ab0fc9e2dc887fb29fa39e934caeaaafce
v107_helper=5c51678de65278fdd94c5c7df468d335e87d8a5c2e5aeb948ddf68272ff7828f
v106_helper=83a74b2b38c7f920f2c495684ec1e55f704497129ec90a28e2d57b7c3d2da29c
v105_helper=6bc86cb86796d12d8edd789920952cd0d4f9a7b1dd63de174460164de332bf26
v104_helper=7f6324d39398287ec4952fbe678d89216fc3a7a3acace293b4ba1f900972942a
prior_helper=b3ea3fa000e28eaaa9680d1f9b0547fc206095815169f4bb40c117565c62836b
legacy_helper=a3784e997e3a2ea27147cdd91ebc0e308bf80be493e97079846b218c23f21414
host_mode=0
signal_stage() { if [ "$host_mode" = 1 ]; then echo "NB:$1"; fi; }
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
EOF
    if [ "${1:-}" = legacy ]; then
        cat <<EOF
      - /var/run/docker.sock:/var/run/docker.sock:ro
    tmpfs:
      - /inventory:mode=0755,size=16m
EOF
    fi
}
validate_compose() {
    layout=current
    [ -f "$file" ] && [ ! -L "$file" ] || { signal_stage CONFIG; fail '编排文件异常'; }
    # Allow trailing comments and whitespace from 1Panel, never merge custom YAML.
    existing=$(sed 's/  *#.*$//;s/[[:space:]]*$//' "$file")
    if [ "$existing" = "$(compose legacy)" ]; then
        layout=legacy
    elif [ "$existing" != "$(compose)" ]; then
        signal_stage CONFIG
        fail '现有编排与安装模板不同，已保留原文件'
    fi
}
require_kib() {
    free_kib=$(df -Pk "$1" | awk 'NR==2 && $4 ~ /^[0-9]+$/ { print $4 }')
    case "$free_kib" in ''|*[!0-9]*) signal_stage SPACE; fail "无法确认 $1 的可用空间，已取消更新";; esac
    [ "$free_kib" -ge "$2" ] || { signal_stage SPACE; fail "$1 空间不足，至少需要 $2 KiB，当前可用 $free_kib KiB"; }
}
check_space() {
    state_kib=0
    config_file=$base/data/state.json
    [ ! -L "$config_file" ] || fail 配置文件异常
    if [ -e "$config_file" ]; then
        [ -f "$config_file" ] || fail 配置文件异常
        state_bytes=$(stat -c %s "$config_file") || fail 无法读取配置大小
        state_kib=$(((state_bytes + 1023) / 1024))
    fi
    # Budget for a backup, atomic state write and the updater. The Docker
    # storage pool and the downloaded archive may share this filesystem.
    reserve=$((32768 + 2 * state_kib))
    if ! docker image inspect "$pinned" >/dev/null 2>&1; then
        docker_root=$(docker info --format '{{.DockerRootDir}}') || { signal_stage SPACE; fail '无法确认 Docker 存储目录'; }
        case "$docker_root" in /*) ;; *) signal_stage SPACE; fail 'Docker 存储目录无效';; esac
        reserve=$((reserve + 65536))
        require_kib "$docker_root" $((reserve + 196608))
    fi
    require_kib "$base" "$reserve"
    require_kib "$base/data" $((8192 + state_kib))
    require_kib "$dir" 1024
}
service() {
    cat <<EOF
#!/bin/sh /etc/rc.common
START=99
STOP=10
USE_PROCD=1
start_service() {
    procd_open_instance
    procd_set_param command $base/updater host-updater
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
    digest=$(sha256sum "$1" | cut -d' ' -f1)
    [ "$digest" = "$helper_sha" ] || [ "$digest" = "$v111_helper" ] || [ "$digest" = "$v110_helper" ] || [ "$digest" = "$v109_helper" ] || [ "$digest" = "$v108_helper" ] || [ "$digest" = "$v107_helper" ] || [ "$digest" = "$v106_helper" ] || [ "$digest" = "$v105_helper" ] || [ "$digest" = "$v104_helper" ] || [ "$digest" = "$prior_helper" ] || [ "$digest" = "$legacy_helper" ] || fail '宿主更新程序校验失败，请核对安装脚本版本'
    [ "$(stat -c '%u:%a' "$1")" = 0:700 ] || fail '宿主更新程序权限不符'
}
idle() {
    if [ "$host_mode" = 1 ]; then return 0; fi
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
download_image() {
    if ! docker image inspect "$pinned" >/dev/null 2>&1; then
        archive=$(mktemp "$base/.image.XXXXXX")
        trap 'rm -f "$archive"; rmdir "$lock" 2>/dev/null || :' EXIT
        signal_stage DOWNLOAD
        echo "正在从 GitHub 下载网桥管家 $version"
        curl -4fLsS --proto '=https' --retry 3 --connect-timeout 15 --max-time 600 -o "$archive" "$archive_url" || { signal_stage NETWORK; fail 下载失败; }
        signal_stage VERIFY
        [ "$(sha256sum "$archive" | cut -d' ' -f1)" = "$archive_sha" ] || { signal_stage INVALID; fail '安装包校验失败'; }
        docker load -i "$archive"
        rm -f "$archive"
        trap 'rmdir "$lock" 2>/dev/null || :' EXIT
    fi
    [ "$(docker image inspect -f '{{.Id}}' "$pinned")" = "$pinned" ] || fail '镜像版本不符'
}
latest() {
    signal_stage CHECK
    echo '正在检查 GitHub 最新版本…'
    manifest=$(curl -4fsSL --proto '=https' --retry 2 --connect-timeout 12 --max-time 45 --max-filesize 512 "$releases/latest/download/version.txt") || { signal_stage NETWORK; fail '无法获取版本信息，原服务未变更'; }
    printf '%s\n' "$manifest" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+ [0-9a-f]{64} [0-9a-f]{64}$' || { signal_stage INVALID; fail '版本信息校验失败'; }
    [ "$(printf '%s\n' "$manifest" | wc -l)" -eq 1 ] || fail '版本信息异常'
    version=${manifest%% *}
    fields=${manifest#* }
    archive_sha=${fields%% *}
    pinned=sha256:${fields#* }
    archive_url=$releases/download/v$version/netbridge-amd64.tar.gz
}
running_version() {
    case "$1" in
        "$legacy") echo 1.0.2 ;;
        "$previous") echo 1.0.3 ;;
        "$pinned") echo "$version" ;;
        *) docker image inspect -f '{{range .RepoTags}}{{println .}}{{end}}' "$1" | sed -n 's/^netbridge-docker:\([0-9][0-9.]*\)$/\1/p' | head -n 1 ;;
    esac
}
ready() {
    attempts=0
    while [ "$attempts" -lt 15 ]; do
        if code=$(curl --noproxy '*' -fsS --max-time 3 -o /dev/null -w '%{http_code}' http://192.168.100.1:32861/api/readiness 2>/dev/null) && [ "$code" = 200 ]; then
            return 0
        fi
        attempts=$((attempts+1))
        sleep 2
    done
    return 1
}
switch_image() {
    docker tag "$1" "$image" &&
    dc up -d --pull never --no-deps --wait --wait-timeout 100 netbridge &&
    signal_stage HEALTH &&
    [ "$(docker inspect -f '{{.Image}}' netbridge)" = "$1" ] &&
    [ "$(docker inspect -f '{{.State.Health.Status}}' netbridge)" = healthy ] &&
    { [ "$2" = legacy ] || ready; }
}
upgrade() {
    [ -n "$id" ] && [ -f "$file" ] && [ -d "$base/data" ] || fail '请先安装网桥管家'
    [ "$(dc ps -q netbridge)" = "$id" ] || fail '请确认容器正在运行且编排正确'
    old=$(docker inspect -f '{{.Image}}' "$id")
    current=$(running_version "$old")
    [ -n "$current" ] || fail '无法识别当前镜像版本，已保留原服务'
    latest
    if [ "$old" = "$pinned" ]; then
        [ "$layout" = legacy ] || { signal_stage CURRENT; echo "已是最新版本 $version"; return 0; }
    else
        awk -v a="$current" -v b="$version" 'BEGIN{split(a,x,"[.]");split(b,y,"[.]");for(i=1;i<=3;i++){if(y[i]+0>x[i]+0)exit 0;if(y[i]+0<x[i]+0)exit 1}exit 1}' || fail '远端版本未高于当前版本，已跳过'
    fi
    rollback_check=current
    case "$current" in
        1.0.[0-7]) rollback_check=legacy ;;
        *) ready || { signal_stage NOT_READY; fail 现有规则未就绪，请检查监听端口、证书和转发后再升级; } ;;
    esac
    echo "准备更新 $current → $version"
    check_space
    download_image
    idle

    validate_compose
    [ "$(dc ps -q netbridge)" = "$id" ] || fail '运行容器已变化，请刷新后重试'
    signal_stage BACKUP
    if [ -f "$base/data/state.json" ]; then
        [ ! -L "$base/data/state.json" ] || fail 配置文件异常
        backup=$(mktemp "$base/state.before-update.XXXXXX")
        cat "$base/data/state.json" > "$backup" || { signal_stage BACKUP_FAILED; fail 配置备份失败; }
        echo "配置备份 $backup"
    fi
    docker tag "$old" netbridge:previous
    original=
    if [ "$layout" = legacy ]; then
        original=$(mktemp "$dir/.compose.before-update.XXXXXX")
        cp -p "$file" "$original" || fail '旧编排备份失败，已取消更新'
        replacement=$(mktemp "$dir/.compose.new.XXXXXX")
        compose > "$replacement"
        docker compose -p netbridge -f "$replacement" config -q || { signal_stage CONFIG; fail '新编排校验失败，已保留原编排'; }
        validate_compose
        [ "$layout" = legacy ] && cmp -s "$file" "$original" || { signal_stage CONFIG; fail '编排文件已变化，已取消更新'; }
        mv -f "$replacement" "$file"
    fi
    signal_stage INSTALL
    echo '正在替换网桥管家并检查健康状态…'
    if switch_image "$pinned" current; then
        signal_stage SUCCESS
        echo "更新成功 $version，请刷新网页"
        return 0
    fi
    signal_stage ROLLBACK
    if [ -n "$original" ]; then
        if [ -L "$file" ] || [ "$(cat "$file")" != "$(compose)" ] || ! mv -f "$original" "$file"; then
            signal_stage ROLLBACK_FAILED
            fail "无法恢复旧编排，请检查 $original"
        fi
    fi
    if switch_image "$old" "$rollback_check"; then signal_stage ROLLED_BACK; fail '新版未就绪，已恢复原镜像和编排'; fi
    signal_stage ROLLBACK_FAILED
    fail '更新和自动回退均失败，原镜像已保留为 netbridge:previous'
}
setup_web() {
    [ "$0" = /root/netbridge-install.sh ] || fail '请将安装脚本保存为 /root/netbridge-install.sh 再运行'
    [ ! -L "$0" ] && [ -f "$0" ] && [ "$(stat -c %u "$0")" = 0 ] || fail 更新脚本必须为root所有的普通文件
    chmod 700 "$0"
    [ "$(stat -c %u "$base")" = 0 ] && [ "$(cd "$base" && pwd -P)" = "$base" ] || fail '请使用 root 所有的实际安装目录'
    case "$(stat -c %a "$base")" in *[2367]?|*[2367]) fail '请先限制安装目录写权限，仅允许 root 写入' ;; esac
    digest=
    if [ -e "$base/updater" ]; then check_helper "$base/updater"; fi
    if [ ! -e "$base/updater" ] || [ "$digest" != "$helper_sha" ]; then
        download_image
        tmp=$(mktemp "$base/.updater.XXXXXX")
        trap 'rm -f "$tmp"; rmdir "$lock" 2>/dev/null || :' EXIT
        stage=$(docker create --network none "$pinned" --healthcheck)
        trap 'docker rm "$stage" >/dev/null 2>&1 || :; rm -f "$tmp"; rmdir "$lock" 2>/dev/null || :' EXIT
        docker cp "$stage:/app/netbridge" "$tmp"
        docker rm "$stage" >/dev/null
        trap 'rm -f "$tmp"; rmdir "$lock" 2>/dev/null || :' EXIT
        chmod 700 "$tmp"
        check_helper "$tmp"
        [ "$digest" = "$helper_sha" ] || fail 更新服务版本不匹配
        if [ -f "$base/updater" ]; then cp -p "$base/updater" "$base/updater.previous"; fi
        if [ -f "$svc" ] && "$svc" status >/dev/null 2>&1; then "$svc" stop; fi
        mv "$tmp" "$base/updater"
        trap 'rmdir "$lock" 2>/dev/null || :' EXIT
    fi
    if [ ! -e "$svc" ]; then (set -C; service > "$svc"); chmod 755 "$svc"; fi
    "$svc" enabled || "$svc" enable
    "$svc" status >/dev/null 2>&1 || "$svc" start
    count=0
    until api 2>/dev/null | grep -q '"source":"github"'; do
        count=$((count+1))
        if [ "$count" -gt 20 ]; then
            if [ -f "$base/updater.previous" ] && [ ! -L "$base/updater.previous" ]; then
                check_helper "$base/updater.previous"
                "$svc" stop || :
                mv "$base/updater.previous" "$base/updater"
                "$svc" start
            fi
            fail 'GitHub 更新服务未就绪，请检查宿主服务'
        fi
        sleep 1
    done
    echo 'GitHub 网页更新服务已就绪'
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
        printf '  1  安装或启动      2  刷新状态\n  3  卸载并保留数据  4  一键更新\n  0  退出\n\n请选择 [0-4]  '
        IFS= read -r choice || return 0
        case "$choice" in
            1)
                echo '自动创建 netbridge 子目录，已有目录会复用。支持网页更新。'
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
            4) sh "$0" update </dev/null || echo '更新未完成' ;;
            0) return 0 ;;
            *) echo '请输入 0 到 4' ;;
        esac
    done
}
main() {
    case "$1" in
        install|status|update|uninstall|setup-web) ;;
        host-update) host_mode=1 ;;
        menu) menu; return 0 ;;
        help) echo 'sh install.sh [menu | install [目录] | status | update | uninstall]'; return 0 ;;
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
            installed=$(running_version "$(docker inspect -f '{{.Image}}' "$id")")
            echo "  当前版本   ${installed:-未知}"
            docker ps -a --filter "id=$id" --format '  运行状态   {{.Status}}'
            echo '  管理地址   http://192.168.100.1:32861/'
        fi
        if [ -n "$id" ]; then
            if api 2>/dev/null | grep -q '"source":"github"'; then echo '  网页更新   GitHub 已连接'; else echo '  网页更新   请按 4 升级'; fi
        fi
        return 0
    fi
    for path in "$base" "$base/config" "$base/data" "$dir" "$file" "$svc" "$base/updater" "$base/updater.previous"; do
        [ ! -L "$path" ] || fail "拒绝操作符号链接 $path"
    done
    if [ -e "$svc" ]; then
        [ "$(cat "$svc")" = "$(service)" ] || fail '同名服务定义不同，已保留'
    fi
    lock=/var/run/netbridge-panel.lock
    mkdir "$lock" 2>/dev/null || { signal_stage BUSY; fail '已有管理操作正在进行，请稍后再试'; }
    trap 'rmdir "$lock" 2>/dev/null || :' EXIT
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
        validate_compose
    fi
    if [ "$1" = host-update ]; then upgrade; return 0; fi
    if [ "$1" = setup-web ] || [ "$1" = update ]; then
        [ -n "$id" ] && [ -f "$file" ] || fail '请先安装网桥管家'
        check_space
        setup_web
        if [ "$1" = update ]; then upgrade; fi
        return 0
    fi
    printf '安装位置   %s\n' "$base"
    docker compose version >/dev/null
    [ -S /var/run/docker.sock ] || fail '请检查 Docker 套接字'
    parent=${base%/*}
    [ -d "$parent" ] && [ "$(cd "$parent" && pwd -P)" = "$parent" ] || fail "请检查上级目录已挂载且无符号链接 $parent"
    if [ "$base" != "$default" ] && [ -z "$id" ] && [ ! -f "$file" ] && [ -d "$base" ]; then
        [ -z "$(ls -A "$base")" ] || fail "目标子目录已有其他文件，请检查 $base"
    fi
    [ ! -e "$base/updater" ] || check_helper "$base/updater"
    mkdir -p "$base" "$dir"
    if [ -z "$id" ] || { [ "$base" = "$default" ] && [ ! -e "$base/updater" ]; }; then
        download_image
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
    setup_web
    tries=0
    until api >/dev/null 2>&1 && [ "$(docker inspect -f '{{.State.Health.Status}}' netbridge)" = healthy ]; do
        tries=$((tries+1))
        [ "$tries" -lt 100 ] || fail '请检查容器健康状态和更新服务'
        sleep 1
    done
    echo '已就绪 http://192.168.100.1:32861/'
}
main "${1:-install}" "${2:-}"
