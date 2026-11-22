#!/usr/bin/env bash
# 把 patches/custom-ui.patch 打到当前 checkout（升级用）。用法：
#   tooling/custom-ui-apply.sh
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
git apply -3 --whitespace=nowarn patches/custom-ui.patch
echo "applied. 冲突时：git status → 改文件 → git add <file> → git apply --continue 2>/dev/null || true"
