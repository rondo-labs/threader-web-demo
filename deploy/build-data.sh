#!/bin/sh
# Run on the server after deploy/push-from-mac.sh: rebuild the match data from ~/data/opta and ~/videos, then publish
# the site into the folder nginx serves. nginx handles PIN access independently (deploy/install-pin.sh).
# The publish itself needs no sudo. Set THREADER_PIN to also check verified access after publishing.
#   /                     web/dist (built on the Mac)
#   /teams/, /team/<id>/, /match/<id>/, /players/, /player/<id>/, /review/
#                         a copy of the page at each (site-data/pages.txt), so every link opens without nginx rewrites
#   /data/                site-data/ (index.json, leagues/, teams/, matches/, players/, ask/)
#   /media/<league>/...   the videos, hard-linked from ~/videos (same disk, no extra space)
# The raw lake in ~/data stays out of the published folder.
# Env: THREADER_PUBLIC (default the server folder), THREADER_MEDIA_DIR (default ~/videos),
#      THREADER_PYTHON (default a virtualenv filled from the Tencent PyPI mirror; pypi.org is slow from the server).
set -e
repo="$(cd "$(dirname "$0")/.." && pwd)"
pub="${THREADER_PUBLIC:-/var/www/threader.matchmate.chat/public}"
videos="${THREADER_MEDIA_DIR:-$HOME/videos}"
python="${THREADER_PYTHON:-}"
[ -f "$repo/web/dist/index.html" ] || { echo "没有 web/dist：先在 Mac 上运行 deploy/push-from-mac.sh" >&2; exit 1; }
[ -w "$pub" ] || { echo "写不了 $pub" >&2; exit 1; }

echo "== 生成比赛数据"
if [ -z "$python" ]; then
  venv="$repo/pipeline/.venv-server"
  if [ ! -x "$venv/bin/python" ]; then
    python3 -m venv "$venv"
    "$venv/bin/pip" install -q -i "${PIP_INDEX_URL:-https://mirrors.cloud.tencent.com/pypi/simple}" "pyarrow>=17" "pypinyin>=0.55.0"
  fi
  python="$venv/bin/python"
fi
(cd "$repo/pipeline" && PYTHONPATH=. THREADER_MEDIA_DIR="$videos" "$python" -m threader_demo.site)

echo "== 发布到 $pub"
stage="$repo/.publish"
rm -rf "$stage"
cp -R "$repo/web/dist" "$stage"
cp -R "$repo/site-data" "$stage/data"
# A copy of the page at every address the site has (teams, team/<id>, match/<id>, ...): the folder is served as is.
while read -r path; do
  [ -n "$path" ] || continue
  mkdir -p "$stage/$path"
  cp "$stage/index.html" "$stage/$path/index.html"
done <"$repo/site-data/pages.txt"
rm -f "$stage/data/pages.txt"
printf 'User-agent: *\nDisallow: /\n' >"$stage/robots.txt"
chmod -R a+rX "$stage"
rsync -a --delete --exclude=/media/ "$stage/" "$pub/"
rm -rf "$stage"
mkdir -p "$pub/media" "$videos"
rsync -a --delete --prune-empty-dirs --link-dest="$videos/" --include='*/' --include='*.mp4' --exclude='*' "$videos/" "$pub/media/"
chmod -R a+rX "$pub/media"

if [ -z "$THREADER_PUBLIC" ]; then
  echo "== 检查 https://threader.matchmate.chat"
  site=https://threader.matchmate.chat
  first="$(ls "$repo"/site-data/matches | head -1 | sed 's/\.json$//')"
  code() { curl -sS -o /dev/null -w '%{http_code}' "$@" || true; }
  failed=0
  row() {
    if [ "$2" = "$3" ]; then
      echo "  ✓ $1"
    else
      echo "  ✗ $1：得到 $2，应为 $3" >&2
      failed=1
    fi
  }
  v="$(cd "$pub/media" && find . -name '*.mp4' | head -1 | sed 's|^\./||')"
  row "首页要求 PIN"     "$(code "$site/")" 403
  row "数据要求 PIN"     "$(code "$site/data/index.json")" 403
  row "比赛页要求 PIN"   "$(code "$site/match/$first/?team=x")" 403
  if [ -n "$v" ]; then
    row "视频要求 PIN"   "$(code -r 0-99 "$site/media/$v")" 403
  fi
  [ "$failed" = 0 ] || exit 1
  if [ -z "${THREADER_PIN:-}" ]; then
    echo "完成。"
    exit 0
  fi
  case "$THREADER_PIN" in
    [0-9][0-9][0-9][0-9]) ;;
    *) echo "THREADER_PIN 必须是四位数字。" >&2; exit 1 ;;
  esac
  cookies="$(mktemp)"
  trap 'rm -f "$cookies"' EXIT
  login="$(printf 'header = "X-Threader-Pin: %s"\n' "$THREADER_PIN" |
    code --config - -X POST -c "$cookies" "$site/_threader/session")"
  unset THREADER_PIN
  row "PIN 验证" "$login" 204
  [ "$failed" = 0 ] || exit 1
  code() { curl -sS -b "$cookies" -o /dev/null -w '%{http_code}' "$@" || true; }
  row "首页"            "$(code "$site/")" 200
  row "比赛列表数据"     "$(code "$site/data/index.json")" 200
  row "单场比赛链接"     "$(code "$site/match/$first/?team=x")" 200
  row "球队入口"         "$(code "$site/teams/")" 200
  row "球队页"           "$(code "$site/team/4zx5qt414dn1x6nxpbtu2ni8k/")" 200
  row "球队数据"         "$(code "$site/data/leagues/chinese-football-league-2-2026.json")" 200
  row "球员入口"         "$(code "$site/players/")" 200
  row "球员页"           "$(code "$site/player/7nmzfh8zrpkoow2wvj0aehvqh/")" 200
  row "球员数据"         "$(code "$site/data/players/chinese-football-league-2-2026.json")" 200
  row "robots.txt 禁止收录" "$(curl -sS -b "$cookies" "$site/robots.txt" | tail -1)" "Disallow: /"
  if [ -n "$v" ]; then
    row "视频可以跳着播" "$(code -r 0-99 "$site/media/$v")" 206
  fi
  [ "$failed" = 0 ] || exit 1
fi
echo "完成。"
