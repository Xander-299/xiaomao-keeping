#!/usr/bin/env bash
# 把站点 v2 同步到 Cloudflare Pages（xiaomao2.ccwu.cc 的镜像 / 备份）。
#
# 前提：本机已 `wrangler login`（凭据在 ~/.config/.wrangler）。
# 用法：
#   tool/deploy_pages.sh              # 构建 + 自检 + 部署
#   tool/deploy_pages.sh --no-build   # 直接部署现有 site/dist
# 环境变量：CF_PAGES_PROJECT=xiaomao-site
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT="${CF_PAGES_PROJECT:-xiaomao-site}"
NO_BUILD=0
[[ "${1:-}" == "--no-build" ]] && NO_BUILD=1

cd "$ROOT_DIR"

if [[ "$NO_BUILD" != "1" ]]; then
  echo "▶ 构建站点"
  ( cd site && NODE_ENV=development npm ci --include=dev --silent && npm run build )
  echo "▶ 自检"
  node tool/check_site.mjs site/dist
fi

[[ -f site/dist/index.html ]] || { echo "缺 site/dist/index.html" >&2; exit 1; }

echo "▶ 同步到 Cloudflare Pages（$PROJECT）"
wrangler pages deploy site/dist \
  --project-name "$PROJECT" \
  --branch main \
  --commit-dirty=true

echo "▶ 完成："
echo "   生产：https://$PROJECT.pages.dev/"
echo "   工程：https://$PROJECT.pages.dev/engineering"
echo "   关于：https://$PROJECT.pages.dev/about"
