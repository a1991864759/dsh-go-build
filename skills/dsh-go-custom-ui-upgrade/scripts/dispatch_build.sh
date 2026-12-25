#!/usr/bin/env bash
# 触发 GitHub Actions workflow_dispatch，并列出该分支最近 3 次 run。
# 用法: dispatch_build.sh <owner/repo> <分支> <workflow 文件名> <token 文件>
set -euo pipefail

REPO=${1:?用法: dispatch_build.sh <owner/repo> <分支> <workflow> <token 文件>}
REF=${2:?缺少分支}
WF=${3:-build-apk.yml}
TF=${4:?缺少 token 文件}

TOKEN=$(tr -d '\r\n' < "$TF")
[ -n "$TOKEN" ] || { echo "ERROR: token 为空" >&2; exit 1; }

code=$(curl -sS -o /dev/null -w '%{http_code}' -X POST \
  -H "Authorization: Bearer $TOKEN" \
  -H "Accept: application/vnd.github+json" \
  -H "X-GitHub-Api-Version: 2022-11-28" \
  "https://api.github.com/repos/$REPO/actions/workflows/$WF/dispatches" \
  -d "{\"ref\":\"$REF\"}")
echo "HTTP $code"
if [ "$code" != "204" ]; then
  echo "ERROR: dispatch 失败（检查分支是否已 push、workflow 文件名是否存在于该分支）" >&2
  exit 1
fi

sleep 6
curl -sS -H "Authorization: Bearer $TOKEN" -H "Accept: application/vnd.github+json" \
  "https://api.github.com/repos/$REPO/actions/workflows/$WF/runs?event=workflow_dispatch&branch=$REF&per_page=3" \
  | grep -E '"(id|status|conclusion|html_url)"' | head -12 || true
