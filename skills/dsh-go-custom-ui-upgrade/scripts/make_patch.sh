#!/usr/bin/env bash
# 从当前移植分支重新生成补丁（相对官方 tag，排除 .github），并用干净 worktree 校验可应用。
# 用法: make_patch.sh <官方仓库目录> <官方 tag> <输出补丁路径>
# 前提: 当前位于移植分支且改动已提交；补丁只应包含 app/ 源码。
set -euo pipefail

REPO=$(cd "${1:?用法: make_patch.sh <官方仓库目录> <官方 tag> <输出补丁>}" && pwd)
TAG=${2:?缺少官方 tag}
OUT=$(cd "$(dirname "${3:?缺少输出补丁路径}")" && pwd)/$(basename "$3")

cd "$REPO"
BASE=$(git rev-parse "$TAG^{commit}")
if [ -n "$(git status --porcelain)" ]; then
  echo "WARN: 工作区有未提交改动，它们不会进入补丁（只打包已提交内容）" >&2
fi

git diff "$BASE" HEAD -- . ':(exclude).github' > "$OUT"
if [ ! -s "$OUT" ]; then
  echo "ERROR: 补丁为空（HEAD 与 $TAG 没有差异？）" >&2
  exit 1
fi
BAD=$(grep '^diff --git ' "$OUT" | grep -v ' a/app/' || true)
if [ -n "$BAD" ]; then
  echo "ERROR: 补丁包含 app/ 以外的改动，请把其它改动移出移植分支：" >&2
  echo "$BAD" >&2
  exit 1
fi

WT=$(mktemp -d "${TMPDIR:-/tmp}/dshgo-patch-check.XXXXXX")
cleanup() { git worktree remove --force "$WT" >/dev/null 2>&1 || true; rm -rf "$WT"; }
trap cleanup EXIT
git worktree add --detach "$WT" "$BASE" >/dev/null
git -C "$WT" apply --check "$OUT"
echo "PATCH_OK: $OUT ($(wc -c < "$OUT") bytes, $(grep -c '^diff --git' "$OUT") files)"
