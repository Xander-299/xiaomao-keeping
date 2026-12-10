#!/usr/bin/env bash
# 部署站点 v2（Vite 产物 site/dist）到 ECS。
#
# 用法：
#   tool/deploy_site.sh                 # 构建 + 校验 + 部署到站点根（正式）
#   tool/deploy_site.sh --target /v2    # 部署到子目录（注意：页面里的 /assets 是绝对路径，子目录会 404）
#   tool/deploy_site.sh --no-build      # 跳过构建，直接传现有 site/dist
#
# 环境变量：ECS_HOST=114.55.99.8 ECS_USER=ecs-user ECS_KEY=/tmp/ecs_key
#          ECS_ROOT=/www/wwwroot/xiaomao2.ccwu.cc SITE_URL=https://xiaomao2.ccwu.cc
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ECS_HOST="${ECS_HOST:-114.55.99.8}"
ECS_USER="${ECS_USER:-ecs-user}"
ECS_KEY="${ECS_KEY:-/tmp/ecs_key}"
ECS_ROOT="${ECS_ROOT:-/www/wwwroot/xiaomao2.ccwu.cc}"
SITE_URL="${SITE_URL:-https://xiaomao2.ccwu.cc}"
SSH_OPTS=(-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -i "$ECS_KEY")

TARGET=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --root) TARGET="" ;;
    --target) TARGET="/${2#/}"; shift ;;
    --no-build) NO_BUILD=1 ;;
    *) echo "未知参数：$1" >&2; exit 2 ;;
  esac
  shift
done

[[ -f "$ECS_KEY" ]] || { echo "缺 SSH 密钥：$ECS_KEY" >&2; exit 1; }
cd "$ROOT_DIR"

if [[ "${NO_BUILD:-0}" != "1" ]]; then
  echo "▶ 构建站点"
  ( cd site && NODE_ENV=development npm ci --include=dev --silent && npm run build )
  echo "▶ 自检"
  node tool/check_site.mjs site/dist
fi

[[ -f site/dist/index.html ]] || { echo "缺 site/dist/index.html" >&2; exit 1; }

ARCHIVE="build/site-v2.tar.gz"
mkdir -p build
echo "▶ 打包 → $ARCHIVE"
tar -czf "$ARCHIVE" -C site/dist .

echo "▶ 上传（${TARGET:-/}）"
scp -q "${SSH_OPTS[@]}" "$ARCHIVE" "$ECS_USER@$ECS_HOST:/tmp/site-v2.tar.gz"

REMOTE_DIR="$ECS_ROOT$TARGET"
echo "▶ 解包到 $REMOTE_DIR"
ssh "${SSH_OPTS[@]}" "$ECS_USER@$ECS_HOST" \
  "set -e; sudo mkdir -p '$REMOTE_DIR'; sudo tar -xzf /tmp/site-v2.tar.gz -C '$REMOTE_DIR'; \
   sudo find '$REMOTE_DIR' -name .user.ini -prune -o -exec chown www-data:www-data {} +; \
   echo '  部署完成'"

echo "▶ 自检"
paths=("/" "/engineering" "/about")
[[ -z "$TARGET" ]] && paths+=("/download/")
for path in "${paths[@]}"; do
  url="$SITE_URL$TARGET$path"
  code=$(curl -sS --noproxy '*' -o /dev/null -w '%{http_code}' --max-time 20 "$url" || echo FAIL)
  printf '  %-45s → %s\n' "$url" "$code"
done
