#!/usr/bin/env bash
# Run once on the nginx host as root. Only the Threader demo virtual host is changed.
set -euo pipefail

if [[ $EUID != 0 ]]; then
  echo "请用 sudo 运行此脚本。" >&2
  exit 1
fi

assets="$(cd "$(dirname "$0")/nginx" && pwd)"
vhost=/etc/nginx/conf.d/threader.matchmate.chat.conf
config=/etc/nginx/threader-pin
if [[ -e $config || -L $config ]]; then
  echo "$config 已存在，请先检查现有的 PIN 配置。" >&2
  exit 1
fi

read -rsp '设置四位 Threader PIN 码: ' pin
printf '\n'
if [[ ! $pin =~ ^[0-9]{4}$ ]]; then
  echo "PIN 码必须是四位数字。" >&2
  exit 1
fi
token="$(openssl rand -hex 32)"
stage="$(mktemp -d /etc/nginx/.threader-pin.XXXXXX)"
installed_config=0
replaced_vhost=0
cleanup() {
  if [[ $replaced_vhost == 1 ]]; then
    mv -f "$stage/original.conf" "$vhost"
  fi
  if [[ $installed_config == 1 ]]; then
    rm -r "$config"
  fi
  rm -r "$stage"
}
trap cleanup EXIT

cp -p "$vhost" "$stage/original.conf"
cp -p "$vhost" "$stage/vhost.conf"
awk '
  BEGIN { print "include /etc/nginx/threader-pin/pin-limits.conf;\n" }
  /^[[:space:]]*server_name threader\.matchmate\.chat;[[:space:]]*$/ { names++ }
  { print }
  /^[[:space:]]*listen 443 ssl;[[:space:]]*$/ {
    tls++
    print "    include /etc/nginx/threader-pin/pin-gate.conf;"
  }
  /^[[:space:]]*location \/ \{[[:space:]]*$/ {
    site++
    print "        error_page 403 =403 /_threader/login.html;"
  }
  END { if (names != 2 || tls != 1 || site != 1) exit 1 }
' "$vhost" >"$stage/vhost.conf" || {
  echo "线上站点配置与安装脚本预期不同，未修改 nginx。" >&2
  exit 1
}

install -d -m 0755 "$stage/config"
install -m 0644 "$assets/pin-gate.conf" "$assets/pin-limits.conf" "$assets/login.html" "$stage/config/"
(
  umask 077
  printf 'set $threader_pin "%s";\nset $threader_session_token "%s";\n' "$pin" "$token" >"$stage/config/credentials.conf"
)
unset pin token

mkdir -m 0755 "$config"
installed_config=1
mv "$stage/config/"* "$config/"
mv "$stage/vhost.conf" "$vhost"
replaced_vhost=1
nginx -t
systemctl reload nginx
replaced_vhost=0
installed_config=0
echo "Threader PIN 保护已启用。"
