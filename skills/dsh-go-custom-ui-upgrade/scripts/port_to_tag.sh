#!/usr/bin/env bash
# 从官方新 tag 建移植分支，并把上一版自定义界面补丁以 3-way 方式应用过来。
# 用法: port_to_tag.sh <官方仓库目录> <新 tag> <上一版补丁> <新移植分支名>
# 退出码: 0=无冲突已应用; 2=有冲突（工作区已标记，需手工解决后提交）; 其他=参数/仓库错误。
set -euo pipefail

REPO=${1:?用法: port_to_tag.sh <官方仓库目录> <新 tag> <上一版补丁> <新分支名>}
TAG=${2:?缺少新 tag，例如 v2.3.4}
PATCH=$(cd "$(dirname "${3:?缺少上一版补丁路径}")" && pwd)/$(basename "$3")
BRANCH=${4:?缺少新分支名，例如 custom-ui-v2.3.4}

cd "$REPO"
if ! git fetch --tags origin; then
  echo "WARN: git fetch 失败（网络），继续使用本地已有的 tag" >&2
fi
git rev-parse -q --verify "$TAG^{commit}" >/dev/null || {
  echo "ERROR: 找不到 tag: $TAG（先 git fetch origin --tags，或确认是官方 release tag）" >&2
  exit 1
}
if [ -n "$(git status --porcelain)" ]; then
  echo "ERROR: 工作区有未提交改动，先处理再移植" >&2
  git status --short >&2
  exit 1
fi
if git rev-parse -q --verify "refs/heads/$BRANCH" >/dev/null; then
  echo "ERROR: 分支已存在: $BRANCH（换名或先删除）" >&2
  exit 1
fi

git switch -c "$BRANCH" "$TAG"

if git apply -3 --verbose "$PATCH"; then
  echo "PORTED: 补丁已无冲突应用（未提交）。"
  echo "下一步: 对照 references/CHANGES.md 复核 21 项挂载点；有结构调整就手工适配；"
  echo "        git add app/lib && git commit，然后运行 make_patch.sh 生成新补丁。"
else
  echo "CONFLICT: 补丁有冲突（冲突标记已在工作区）。" >&2
  git status --short >&2
  echo "解决冲突并 git add <文件> 后提交，再运行 make_patch.sh。" >&2
  exit 2
fi
