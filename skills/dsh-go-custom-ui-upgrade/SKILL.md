---
name: dsh-go-custom-ui-upgrade
description: 当 dsh-Go 官方发布新版本（新 tag）时，把 21 项「自定义界面」开关（ChatUiPart）移植到新版本并触发 GitHub Actions 构建 ARM64 APK。适用于“官方发新版本”“同步自定义界面改动”“移植界面开关”“构建 dsh-go APK”等请求。内含补丁基线 v2.3.3（da15c4d8）、21 项开关挂载点、失败定位与重做补丁流程。
---

# dsh-Go 自定义界面开关升级

## 这是什么

dsh-Go 的「自定义界面」是一套 **App 本地**的 21 项聊天界面开关，不依赖引擎，也不并入官方 `ui.json` 的 `UiHideItem`。用户仓库 `a1991864759/dsh-go-build` 承载它：`custom-ui-*.patch` 打到官方 tag 上，GitHub Actions 在官方源码上打补丁、构建运行时、构建 ARM64 APK。

官方 `ccch1mneyyy/dsh-Go` 发新版本时，按本流程把补丁搬到新 tag 并重新构建。**功能全部保留，不裁剪任何模块。**

## 基线（先读）

| 项目 | 值 |
| --- | --- |
| 官方仓库 | `ccch1mneyyy/dsh-Go` |
| 用户仓库（skill 专属） | `a1991864759/dsh-go-build` |
| 当前基线 tag / commit | `v2.3.3` / `da15c4d81b3c56b58c070838898fcb7a3df33d73` |
| 基线移植提交 | `801e569822d256beddebb216aa303fdc91519972`（分支 `v2.3.3-custom-ui`，父提交即官方 tag） |
| 基线补丁 | `references/custom-ui-2.3.3.patch`（35,999 字节，13 个文件，+286/-46；2 个新文件） |
| 工作流模板 | `references/build-apk.workflow.yml`（来自已验证构建的 `v233-build` 分支） |
| 已验证构建 | run 51530877913 success；artifact `dsh-go-apk-arm64`；APK `app-arm64-release.apk` 288,179,824 字节；sha256 `207c55e6...` |
| 历史 | 21 项最早在 1.3.0 实现（用户仓库 main `8cf6cab1`）；2.3.3 移植即本基线；2.3.1 已被官方撤回，查新版以 GitHub Releases 为准 |

本地示例变量（按需改）：

```bash
REPO=/d/Downloads/dshgo/repo                              # 官方仓库 clone（含 origin 与 userpush remote）
SKILL=~/.dsh/skills/dsh-go-custom-ui-upgrade              # 本 skill 目录
TOKEN_FILE=~/.dsh-secrets/gh_pat_a1991864759              # PAT 文件（只读路径，绝不打印/入库）
```

## 21 项开关速查

`*` = 默认隐藏。

- **输入区 (10)**：`activityStrip*`、`permissionPill*`、`autoApprovePill`、`generateCapsule`、`modelPill`、`contextRing`、`attachButton`、`voiceButton`、`todoPill`、`goalPill`
- **顶栏 (5)**：`headerTitle`、`headerClock`、`headerAgents`、`headerModel`、`headerNewChat`
- **消息区 (5)**：`reasoningDetails`、`toolRows`、`turnFooter`、`tokenCount`、`whaleTail`
- **新对话页 (1)**：`emptySuggestions`

基线文件（2 新 + 11 改，全部在 `app/lib/`）：

- 新增：`state/chat_ui_parts.dart`（枚举 + provider + 默认值）、`ui/settings/custom_ui_page.dart`（页面）
- 修改：`state/settings_state.dart`；`ui/agents/header_agents.dart`；`ui/chat/{chat_header,chat_list,chat_screen,empty_state}.dart`；`ui/chat/widgets/{activity_strip,assistant_message}.dart`；`ui/settings/{interface_page,index/settings_pages,index/spots}.dart`

每一项的挂载点、判定条件与 2.3.3 的坑见 [`references/CHANGES.md`](references/CHANGES.md)。移植时逐项对照，不要凭记忆改。

## 流程

### 0. 取官方新 tag

```bash
cd "$REPO"
git remote -v                                  # origin=ccch1mneyyy/dsh-Go；userpush=a1991864759/dsh-go-build
git fetch origin --tags
git ls-remote --tags https://github.com/ccch1mneyyy/dsh-Go.git | grep -v '\^{}' | tail -20
TAG=v2.3.4                                     # 改成 GitHub Releases 上的新 tag
```

### 1. 建移植分支并应用上一版补丁（3-way）

```bash
VER=${TAG#v}
PORT_BRANCH="v${VER}-custom-ui"        # v2.3.4 -> v2.3.4-custom-ui
bash "$SKILL/scripts/port_to_tag.sh" "$REPO" "$TAG" "$SKILL/references/custom-ui-2.3.3.patch" "$PORT_BRANCH"
```

脚本会：检查工作区干净 → 从新 tag 建分支 → `git apply -3` 上一版补丁。退出码 `0` 表示无冲突，`2` 表示有冲突（工作区已标记，需手工解决）。

接着核对 21 项挂载点（以 `references/CHANGES.md` 为准）：

```bash
cd "$REPO"
git status --short
grep -rn "chatUiHidden\|chatUiHiddenProvider" app/lib --include='*.dart' | wc -l   # 2.3.3 基线 30 行
grep -rn "ChatUiPart\." app/lib/ui --include='*.dart' | awk -F: '{print $1}' | sort -u
```

- 有冲突：解决冲突标记，保留 21 项语义（见 `references/CHANGES.md` 的坑），不要删功能来让编译过。
- 无冲突但上游 API 变了：按 `grep` 找到新位置重挂（例如 `ContextRing`/`ComposerModelPill`/`_suggestionsBlock`），再继续。
- 提交（只暂存明确路径）：

```bash
git add app/lib
git commit -m "feat: port custom chat UI controls to $TAG"
```

### 2. 生成新补丁并验证可应用

```bash
bash "$SKILL/scripts/make_patch.sh" "$REPO" "$TAG" "/d/Downloads/dshgo/custom-ui-$TAG.patch"
```

脚本要求当前在移植分支且改动已提交；输出 `PATCH_OK: ... N files`。它会排除 `.github/`，并确认补丁只含 `app/`，再用干净 worktree 做 `git apply --check`。**这一步不通过就不要 push。**

### 3. 更新用户仓库的构建分支（只推补丁和工作流，不推完整树）

```bash
cd "$REPO"
git fetch userpush
VER=${TAG#v}
BUILD_BRANCH="v${VER//./}-build"        # v2.3.4 -> v234-build
PATCH_DIR="custom-ui-${VER//./}"        # custom-ui-234
if git rev-parse -q --verify "refs/heads/$BUILD_BRANCH" >/dev/null; then
  git switch "$BUILD_BRANCH"      # 已有分支：直接更新补丁/工作流
else
  git switch -c "$BUILD_BRANCH" userpush/main
fi
mkdir -p "$PATCH_DIR"
cp "/d/Downloads/dshgo/custom-ui-$TAG.patch" "$PATCH_DIR/custom-ui.patch"
cp "$SKILL/references/build-apk.workflow.yml" .github/workflows/build-apk.yml
sed -i "s/ref: vX.Y.Z/ref: $TAG/; s/Check out official vX.Y.Z/Check out official $TAG/; s#custom-ui-XXX/#$PATCH_DIR/#" .github/workflows/build-apk.yml
git add .github/workflows/build-apk.yml "$PATCH_DIR/custom-ui.patch"
git commit -m "build: custom UI controls for $TAG"
git push userpush "$BUILD_BRANCH:$BUILD_BRANCH"
```

- 已有构建分支（例如继续用 `v233-build`）时：`git switch "$BUILD_BRANCH"`，用新补丁覆盖同一路径、合成提交，再普通 push。
- 工作流里的 `ref`、补丁路径必须和推上去的文件一致；工具链版本若官方新版本改了（看官方 `ci.yml`），同步更新 `flutter-version`、Gradle、NDK。

### 4. 触发构建并取产物

```bash
bash "$SKILL/scripts/dispatch_build.sh" a1991864759/dsh-go-build "$BUILD_BRANCH" build-apk.yml "$TOKEN_FILE"
# 得到 RUN_ID，等它结束：
TOKEN=$(tr -d '\r\n' < "$TOKEN_FILE")
curl -sS -H "Authorization: Bearer $TOKEN" "https://api.github.com/repos/a1991864759/dsh-go-build/actions/runs/<RUN_ID>" | grep -E '"(status|conclusion|html_url)"'
```

成功后取 artifact（保留期见工作流，一般 7 天）：

```bash
curl -sS -H "Authorization: Bearer $TOKEN" "https://api.github.com/repos/a1991864759/dsh-go-build/actions/runs/<RUN_ID>/artifacts" | grep -E '"(id|name|size_in_bytes)"'
curl -sSL -H "Authorization: Bearer $TOKEN" "https://api.github.com/repos/a1991864759/dsh-go-build/actions/artifacts/<ARTIFACT_ID>/zip" -o /tmp/dsh-go-apk.zip
rm -rf /tmp/dsh-go-apk && mkdir -p /tmp/dsh-go-apk && unzip -o /tmp/dsh-go-apk.zip -d /tmp/dsh-go-apk
sha256sum /tmp/dsh-go-apk/*.apk
unzip -p /tmp/dsh-go-apk/app-arm64-release.apk lib/arm64-v8a/libapp.so > /tmp/libapp.so
strings -e l /tmp/libapp.so | grep -c "自定义界面"          # 期望 > 0
strings /tmp/libapp.so | grep -E "chat_ui_parts|CustomUiPage" | head
```

（`strings` 不可用时在解压出的 `libapp.so` 上用 Python 搜索：`'自定义界面'.encode('utf-16le') in data`、`b'CustomUiPage' in data`、`b'hidden_ui_parts' in data`。）

### 5. 成功后更新基线记录

- 把新补丁另存为 `references/custom-ui-<ver>.patch`（保留旧补丁，不要覆盖）。
- 更新 [`references/CHANGES.md`](references/CHANGES.md) 的基线档案、21 项行号说明、移植记录表。
- 更新本文件「基线」表（tag/sha、移植提交、补丁文件、run 号/APK 大小/sha256）。

## 失败定位与重做补丁

先拿失败 job 日志，**找第一个 `Error:` 或补丁冲突文件**，不要只看最后一行：

```bash
curl -sS -H "Authorization: Bearer $TOKEN" "https://api.github.com/repos/a1991864759/dsh-go-build/actions/runs/<RUN_ID>/jobs" | grep -E '"(id|name|conclusion)"'
curl -sSL -H "Authorization: Bearer $TOKEN" "https://api.github.com/repos/a1991864759/dsh-go-build/actions/jobs/<JOB_ID>/logs" -o /tmp/dsh-go-job.log
grep -n -E "Error:|error:|FAILURE|What went wrong|patch failed" /tmp/dsh-go-job.log | head -40
```

### 常见失败对照

| 现象 | 根因 | 处理 |
| --- | --- | --- |
| `Apply custom UI patch` 步骤失败：`error: patch failed: app/lib/ui/...` / `patch does not apply` | 上游重构，旧补丁不再精确匹配 | 在官方 clone 的新 tag 分支上做 3-way/手工解决冲突，提交后重新生成补丁；不要在用户仓库手改旧补丁 |
| `The return type of the method 'X.createState' is 'State<X>', which does not match the return type, 'ConsumerState<ConsumerStatefulWidget>'` | 类改成了 `ConsumerStatefulWidget`，但 `createState` 或 State 类没改 | 三处一起改：类 extends `ConsumerStatefulWidget`、`ConsumerState<X> createState() => _XState();`、`class _XState extends ConsumerState<X>` |
| `The getter 'chatUiHidden' isn't defined` 或 `chatUiHiddenProvider` 未定义 | 缺失 import / 相对路径层级不对 | 按文件深度 import `state/chat_ui_parts.dart`（`ui/chat/` 用 `../../state/`，`ui/chat/widgets/` 用 `../../../state/`） |
| `_suggestionsBlock` 参数数量/签名不匹配、`showSuggestions` 未定义 | 新版本函数签名变化 | 找到定义和全部调用点（2.3.3 有两处）一起改；语义是「建议卡开关」 |
| `ComposerModelPill`/`AttachButton`/`ContextRing` 参数不存在或编译失败 | 组件被移动/重构 | grep 新位置重挂；2.3.3 里 `ContextRing` 在 `AttachButton` 内，隐藏环是把 `contextFraction` 传 `null`，不是移除附件键 |
| `Target kernel_snapshot_program failed` / `compileFlutterBuildArm64Release failed` | 只是包装错误 | 往上找真正的 `lib/ui/...dart:line:col: Error:` |
| 构建成功但 APK 里搜不到 `自定义界面` / `CustomUiPage` | 工作流没打上补丁或打了旧补丁 | 看 run 里 `Apply custom UI patch` 的日志与文件列表；确认 `ref` 与新补丁路径一致，push 的确是重新生成的补丁 |
| 在 `Apply custom UI patch` 之前失败（checkout / runtime / sdkmanager） | 工具链或网络问题，不是补丁问题 | 检查 tag 拼写/同名 ref；重跑；若官方新版本工具链升级，按官方 `ci.yml` 更新工作流版本 |

### 重做补丁循环

所有修复都发生在官方 clone 的移植分支，然后重新生成补丁：

```bash
# 1) 改代码（当前分支应为 v<ver>-custom-ui，例如 v2.3.4-custom-ui）
cd "$REPO"
git status --short
git add <改动的文件>
git commit -m "fix: adapt custom UI to $TAG"

# 2) 重新生成 + 自动校验
bash "$SKILL/scripts/make_patch.sh" "$REPO" "$TAG" "/d/Downloads/dshgo/custom-ui-$TAG.patch"

# 3) 用新补丁替换用户仓库构建分支里的补丁
git switch "$BUILD_BRANCH"
cp "/d/Downloads/dshgo/custom-ui-$TAG.patch" "$PATCH_DIR/custom-ui.patch"
git add "$PATCH_DIR/custom-ui.patch"
git commit -m "fix: refresh custom UI patch for $TAG"
git push userpush "$BUILD_BRANCH:$BUILD_BRANCH"

# 4) 重新触发，看新 run 的 Apply/编译日志
bash "$SKILL/scripts/dispatch_build.sh" a1991864759/dsh-go-build "$BUILD_BRANCH" build-apk.yml "$TOKEN_FILE"
```

## 硬约束

- 功能全部保留（21 项 + 官方完整功能），不裁剪；构建保持 `--no-companion`（授权 companion 素材包不在公开仓库）。
- 不把官方完整树推到用户仓库（约 351MB，会被拒绝）；用户仓库只放补丁（约 36KB）+ 工作流。
- 不打印、不提交 token 或签名材料；token 仅从文件读取。不 force push `main`。
- 不改 `ChatUiPart` 已有枚举名（持久化 id）；不改 l10n 生成物；补丁不夹带 `.github/` 或构建产物。
- 仓库无 `key.properties` 时构建脚本回退 debug 签名，不要为此改代码。
- 构建绿 + 字符串校验 ≠ 真机功能验证；真机结论由人工给出。

## 完成标准

- 官方新 tag 对应的移植分支已提交；补丁 `PATCH_OK`；用户仓库构建分支已 push。
- 工作流 run `success`；artifact 已下载；APK sha256 已记录；`libapp.so` 能搜到 `自定义界面`（UTF-16LE）、`CustomUiPage`、`hidden_ui_parts`。
- `references/CHANGES.md` 与本文件的基线记录已更新。
