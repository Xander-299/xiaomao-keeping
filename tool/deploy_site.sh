#!/usr/bin/env bash
# 一键部署落地页到 ECS（宝塔站点 /www/wwwroot/xiaomao2.ccwu.cc）
#
# 用法：
#   tool/deploy_site.sh                 # 构建 + 部署（只页面，不含 APK）
#   tool/deploy_site.sh --with-apk      # 连 APK 一起（本地 build/app/outputs/flutter-apk 有三包时）
#
# 环境变量（都有默认值）：
#   ECS_HOST=114.55.99.8  ECS_USER=ecs-user  ECS_KEY=/tmp/ecs_key  ECS_ROOT=/www/wwwroot/xiaomao2.ccwu.cc
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ECS_HOST="${ECS_HOST:-114.55.99.8}"
ECS_USER="${ECS_USER:-ecs-user}"
ECS_KEY="${ECS_KEY:-/tmp/ecs_key}"
ECS_ROOT="${ECS_ROOT:-/www/wwwroot/xiaomao2.ccwu.cc}"
TAR="build/page-deploy.tar.gz"

cd "$ROOT"
[ -f "$ECS_KEY" ] || { echo "缺 SSH 密钥：$ECS_KEY" >&2; exit 1; }

if [[ "${1:-}" == "--with-apk" ]]; then
  echo "▶ 构建（页面 + APK）"
  python3 tool/build_site.py
else
  echo "▶ 构建（只页面）"
  python3 tool/build_site.py --no-apk
fi

echo "▶ 打包"
tar -czf "$TAR" -C build/site .

echo "▶ 上传"
scp -q -i "$ECS_KEY" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null "$TAR" "$ECS_USER@$ECS_HOST:/tmp/"

echo "▶ 解包 + 修权限"
ssh -i "$ECS_KEY" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null "$ECS_USER@$ECS_HOST" \
  "sudo tar -xzf /tmp/page-deploy.tar.gz -C '$ECS_ROOT' && \
   sudo find '$ECS_ROOT' -name .user.ini -prune -o -exec chown www-data:www-data {} + && \
   echo '  部署完成'"

echo "▶ 自检"
curl -sS --noproxy '*' -o /dev/null -w "  https://xiaomao2.ccwu.cc/ → %{http_code} (%{size_download} B)\n" https://xiaomao2.ccwu.cc/
