# 自定义界面 21 项开关 — 移植基线改动点

本文件记录 21 项开关在 `v2.3.3` 上的基线改动点。以后每个新版本移植成功后，在文末「移植记录」追加一行，并保留旧基线补丁。

## 基线档案

| 项目 | 值 |
| --- | --- |
| 官方仓库 | `ccch1mneyyy/dsh-Go` |
| 官方 tag / commit | `v2.3.3` / `da15c4d81b3c56b58c070838898fcb7a3df33d73` |
| 移植分支 / 提交 | `v2.3.3-custom-ui` / `801e569822d256beddebb216aa303fdc91519972`（父提交即官方 tag） |
| 基线补丁 | `references/custom-ui-2.3.3.patch`（35,999 字节；13 个文件；+286/-46；只含 `app/`） |
| 用户仓库构建分支 | `a1991864759/dsh-go-build` : `v233-build`（补丁 `custom-ui-233/custom-ui.patch`，工作流 `.github/workflows/build-apk.yml`） |
| 已验证构建 | run 51530877913 success；artifact `dsh-go-apk-arm64`；APK `app-arm64-release.apk` 288,179,824 字节；sha256 `207c55e6340e37c277dbc527d312b7947e22528099bb79e71b8134a27f61dca8` |
| 历史 | 21 项最早在 1.3.0 实现（用户仓库 main `8cf6cab1`）；2.3.3 移植即本基线。2.3.1 已被官方撤回。 |

## 设计决策（移植时必须保持）

- 开关是 **App 本地偏好**：`SharedPreferences` key `hidden_ui_parts`，值是 `ChatUiPart.name` 字符串列表；不写 `ui.json`，也**不并入**官方 `UiHideItem`。
- 2.3.3 已有 `UiHideItem`：`turnFooter`、`tokenCount`、`reasoningDetails`、`activityStrip`、`whaleTail`、`todoPill`、`goalPill`、`pluginCapsule`。与 21 项重叠的 7 项在挂载点用 **OR** 合并（`uiHidden || chatUiHidden`），不能替换掉官方检查。
- `enum ChatUiPart` 的**名字就是持久化 id**（`String get id => name`）。不能改已有项名字，新增项只能加在末尾/合适分组里并注意默认值。
- 中英文标签写在 `chat_ui_parts.dart` 的 `zh`/`en` 字段里（`locale.startsWith('en') ? en : zh`），不写 l10n ARB，避免把 `lib/l10n/gen/**` 拉进补丁。
- 默认隐藏的只有 `activityStrip` 和 `permissionPill`（`hiddenByDefault: true`）；其余默认显示。
- 状态额外字段 `AppSettings.hiddenUiParts` 默认 `const {}`；`loaded == false` 时隐藏项按 `defaultHiddenUiParts` 判定；首次切换会把「当前完整集合（用户集合或默认集合）」排序写回，之后用户集合为准；重置删除 key 并回默认。
- 设置入口在 `设置 → 界面 → 自定义界面`；页面按 `ChatUiGroup` 四组渲染 `SettingsSwitchTile`，并带「恢复默认」`SettingsTile`。
- 补丁**不裁剪任何官方功能**；构建保持 `--no-companion`（授权 companion 素材包不在公开仓库）。

## 21 项开关与挂载点（行号为 v2.3.3 基线参考）

| 组 | 开关 id | 默认 | 中文 / 英文标签 | 挂载点与判定 |
| --- | --- | --- | --- | --- |
| 输入区 | `activityStrip` | 隐藏 | 活动条（生成中） / Activity strip | `ui/chat/chat_screen.dart:2525`：`if (!chatUiHidden(ref, ChatUiPart.activityStrip)) ActivityStripSlot(...)`；`ui/chat/widgets/activity_strip.dart:48` `ActivityStripSlot` 的 `hideStrip` 与 `UiHideItem.activityStrip` 取 OR |
| 输入区 | `permissionPill` | 隐藏 | 完全权限胶囊 / Permission capsule | `chat_screen.dart:2723` `_composerPills` 的 `else if (sessionId != null && !chatUiHidden(ref, ChatUiPart.permissionPill))`；`:2758` `_stripRisk` 的 `if (chatUiHidden(ref, ChatUiPart.permissionPill)) return null;` |
| 输入区 | `autoApprovePill` | 显示 | 自动允许胶囊 / Auto-approve capsule | `_composerPills`：`if (chatUiHidden(ref, ChatUiPart.autoApprovePill)) return capsule;`；`_stripRisk`：`if (chatUiHidden(ref, ChatUiPart.autoApprovePill)) return null;` |
| 输入区 | `generateCapsule` | 显示 | 生成模式胶囊 / Generate capsule | `_composerPills`：`final capsule = generate == null || chatUiHidden(ref, ChatUiPart.generateCapsule) ? null : GenerateCapsule(...)` |
| 输入区 | `modelPill` | 显示 | 输入框模型胶囊 / Model capsule (composer) | `chat_screen.dart:2663` footer：`viewport.composerOpens && !isChild && !chatUiHidden(ref, ChatUiPart.modelPill) ? ComposerModelPill(...)` |
| 输入区 | `contextRing` | 显示 | 上下文环 / Context ring | `chat_screen.dart:2663`：`AttachButton(..., contextFraction: chatUiHidden(ref, ChatUiPart.contextRing) ? null : contextFraction)`（2.3.3 的 `ContextRing` 在 `AttachButton` 内部） |
| 输入区 | `attachButton` | 显示 | 附件键 / Attach button | `chat_screen.dart:2663` leading：`chatUiHidden(ref, ChatUiPart.attachButton) ? null : TextFieldTapRegion(child: AttachButton(...))` |
| 输入区 | `voiceButton` | 显示 | 语音键 / Voice button | `chat_screen.dart:2655`：`voice: chatUiHidden(ref, ChatUiPart.voiceButton) ? null : _voice` |
| 输入区 | `todoPill` | 显示 | 待办条 / Todo bar | `chat_screen.dart:2525`：`if (!chatUiHidden(ref, ChatUiPart.todoPill)) TodoDockSlot(sessionId: sessionId)`（`TodoDockSlot` 内部另有 `UiHideItem.todoPill` 检查） |
| 输入区 | `goalPill` | 显示 | 目标条 / Goal bar | `chat_screen.dart:2525`：`if (!chatUiHidden(ref, ChatUiPart.goalPill)) GoalDockSlot(...)`（`GoalDockSlot` 内部另有 `UiHideItem.goalPill` 检查） |
| 顶栏 | `headerTitle` | 显示 | 标题胶囊 / Title capsule | `ui/chat/chat_header.dart:269`：`if (!chatUiHidden(ref, ChatUiPart.headerTitle))` 包住**整个** `Semantics(...)`（button/hint + `GlassSurface` 子项） |
| 顶栏 | `headerClock` | 显示 | 定时任务钟 / Schedule clock | `chat_header.dart:170`：`scheduled = widget.dshSession && !chatUiHidden(ref, ChatUiPart.headerClock) && ref.watch(...)` |
| 顶栏 | `headerAgents` | 显示 | 子代理胶囊 / Agents capsule | `ui/agents/header_agents.dart:88`：`showsKey = agents != null && (agents.hasTeam || agents.children > 0) && !ref.watch(chatUiHiddenProvider(ChatUiPart.headerAgents))` |
| 顶栏 | `headerModel` | 显示 | 顶栏模型胶囊 / Model capsule (header) | `chat_header.dart:360`：`HeaderTrailingSlot(trailing: chatUiHidden(ref, ChatUiPart.headerModel) ? null : switch (...))` |
| 顶栏 | `headerNewChat` | 显示 | 新对话键 / New chat button | `chat_header.dart:406`：`child: widget.onNewChat == null || chatUiHidden(ref, ChatUiPart.headerNewChat) ? SizedBox.shrink() : ...` |
| 消息区 | `reasoningDetails` | 显示 | 思考过程 / Reasoning details | `ui/chat/widgets/assistant_message.dart:206`：Consumer 内 `hideReasoning: ref.watch(uiHiddenProvider(UiHideItem.reasoningDetails)) \|\| chatUiHidden(ref, ChatUiPart.reasoningDetails)` |
| 消息区 | `toolRows` | 显示 | 工具调用行 / Tool rows | `ui/chat/chat_list.dart:1592` `_rowWidget` 开头：`if (row is ToolCallRow \|\| row is ToolGroupRow) { if (chatUiHidden(ref, ChatUiPart.toolRows)) return const SizedBox.shrink(); }` |
| 消息区 | `turnFooter` | 显示 | 回合脚注 / Turn footer | `chat_list.dart:1366` `_footnote`：`if (ref.watch(uiHiddenProvider(UiHideItem.turnFooter)) \|\| chatUiHidden(ref, ChatUiPart.turnFooter)) return SizedBox.shrink();` |
| 消息区 | `tokenCount` | 显示 | 脚注 token 数 / Token count | `chat_list.dart:1366`：`showTokens: !ref.watch(uiHiddenProvider(UiHideItem.tokenCount)) && !chatUiHidden(ref, ChatUiPart.tokenCount)`；`activity_strip.dart:48` `showTokens` 同样 OR |
| 消息区 | `whaleTail` | 显示 | 鲸尾动画 / Whale tail | `ui/chat/empty_state.dart:384` hero：`hideWhaleTail = uiHidden(UiHideItem.whaleTail) \|\| chatUiHidden(ref, ChatUiPart.whaleTail)`；`activity_strip.dart:48` `showWhale` OR；`activity_strip.dart:317`：`if (!chatUiHidden(ref, ChatUiPart.whaleTail)) RepaintBoundary(child: WhaleTail(...))` |
| 新对话页 | `emptySuggestions` | 显示 | 建议卡 / Suggestion cards | `empty_state.dart:482/490` 两处 `_suggestionsBlock(..., !chatUiHidden(ref, ChatUiPart.emptySuggestions))`；定义改为 `_suggestionsBlock(..., bool showSuggestions)`，条件 `if (suggestions.isNotEmpty && showSuggestions) SuggestionCards(...)` |

## 基础设施改动

- **新增** `app/lib/state/chat_ui_parts.dart`（87 行）
  - `enum ChatUiGroup { composer, header, messages, empty }`（带 `zh`/`en` 与 `label(locale)`）。
  - `enum ChatUiPart`：上述 21 项（带 `group`、`zh`、`en`、`hiddenByDefault`、`id`、`label`）。
  - `Set<String> get defaultHiddenUiParts`。
  - `final chatUiHiddenProvider = Provider.family<bool, ChatUiPart>((ref, part) { ... })`：`settings.hiddenUiParts.contains(part.id)` → true；否则 `!settings.loaded && part.hiddenByDefault`。
  - `bool chatUiHidden(WidgetRef ref, ChatUiPart part) => ref.watch(chatUiHiddenProvider(part));`
- **新增** `app/lib/ui/settings/custom_ui_page.dart`（63 行）
  - `CustomUiPage extends ConsumerWidget`；`AppPage.list` 标题 `Customize interface` / `自定义界面`；顶部 `SettingsSection` 放「恢复默认」`SettingsTile`（`onTap: controller.resetHiddenUiParts`）。
  - 按 `ChatUiGroup.values` 分组，每组一个 `SettingsSection`；每个 part 一个 `SettingsSwitchTile`：`value = visible(part)`（`!hiddenUiParts.contains(part.id)`，未加载时用 `!part.hiddenByDefault`）；`onChanged: (shown) => controller.setUiPartHidden(part.id, !shown)`；`hiddenByDefault` 的项 `subtitle` 写「默认隐藏」/「Hidden by default」。
- **修改** `app/lib/state/settings_state.dart`
  - `AppSettings` 增加 `hiddenUiParts`（`Set<String>`，默认 `const {}`）、构造参数、`copyWith`。
  - `SettingsController`：`_hiddenUiPartsKey = 'hidden_ui_parts'`；`_load` 用 `prefs?.getStringList(_hiddenUiPartsKey)?.toSet() ?? defaultHiddenUiParts`。
  - `setUiPartHidden(String part, bool hidden)`：`await _loaded; if (!ref.mounted) return;` 取 `state.loaded ? state.hiddenUiParts : defaultHiddenUiParts` 的副本增删 → `copyWith` → `prefs.setStringList(_hiddenUiPartsKey, next.toList()..sort())`。
  - `resetHiddenUiParts()`：`await _loaded; state = state.copyWith(hiddenUiParts: defaultHiddenUiParts); await _prefs.remove(_hiddenUiPartsKey);`
- **修改** 设置页索引与入口
  - `ui/settings/index/spots.dart`：`SettingsPageId` 增加 `customUi`（在 `interface` 之后）；`_pages` 增加 `SettingsPageMeta(SettingsPageId.customUi, title: (l) => '自定义界面', parent: SettingsPageId.interface, links: const ['custom-ui'])`。
  - `ui/settings/index/settings_pages.dart`：import `custom_ui_page.dart`；switch 增加 `SettingsPageId.customUi => const CustomUiPage(),`。
  - `ui/settings/interface_page.dart`：import `custom_ui_page.dart`；`AppPage.list` children 开头插入 `SettingsSection` → `SettingsTile(icon: AppIcons.theme, title: '自定义界面', subtitle: '对话界面上的控件，开就是显示、关就是隐藏', onTap: Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const CustomUiPage())))`。

## 2.3.3 特有的坑（重做补丁时最容易错）

1. **ActivityStrip 的类声明**：2.3.3 里必须三处一起改成 Consumer：
   - `class ActivityStrip extends ConsumerStatefulWidget`
   - `ConsumerState<ActivityStrip> createState() => _ActivityStripState();`
   - `class _ActivityStripState extends ConsumerState<ActivityStrip>`
   第一次 2.3.3 构建就因 `createState` 返回类型不匹配失败（`State<ActivityStrip>` vs `ConsumerState<ConsumerStatefulWidget>`）。
2. **assistant_message.dart 保持 `StatefulWidget`**，只在 build 里用 `Consumer` 包裹并读取 `hideReasoning`；不要改成 ConsumerWidget。
3. `chat_screen.dart` 的 state 是 `_ChatScreenState extends ConsumerState<ChatScreen>`，可直接用 `chatUiHidden(ref, ...)`；`chat_list.dart` 的 `_rowWidget` 也在 ConsumerState 内；`_footnote` 在 `Consumer` builder 里。
4. **empty_state.dart**：`ChatEmptyState` 改为 `ConsumerWidget`，`build(BuildContext context, WidgetRef ref)`；`_suggestionsBlock` 两处调用都要传 `showSuggestions` 参数。
5. **headerTitle** 的 `if` 必须包住整个 `Semantics(...)`（含 `button:`/`hint:` 与 `GlassSurface` 子项），不要只包内部 child。
6. **ContextRing** 在 2.3.3 里位于 `AttachButton` 内部（`attachments.dart:74-75` 附近的 `contextFraction`）；隐藏上下文环是把 `contextFraction` 传 `null`，不是移除整颗附件键。
7. **UiHideItem 的 OR 合并**：2.3.3 已在多处检查 `uiHiddenProvider(UiHideItem.*)`，新增条件只能是 `||`，不能替换；`todoPill`/`goalPill` 的官方检查在 `TodoDockSlot`/`GoalDockSlot` 内部，自定义开关在 `chat_screen.dart` 外层包一层即可。
8. `_composerPills` 的 autoApprove 分支包含 `return capsule;`（隐藏自动允许胶囊时仍保留 generate 胶囊）；`_stripRisk` 里有独立的 autoApprove / permission 判断——两处都要改。
9. **import 相对深度**：`lib/ui/chat/chat_screen.dart` 用 `../../state/chat_ui_parts.dart`；`lib/ui/chat/widgets/activity_strip.dart` 用 `../../../state/chat_ui_parts.dart`。
10. 2.3.3 的 `_rowWidget` 行布局和 `_composerPills`/`_stripRisk`/`_suggestionsBlock` 函数名若再次变化，先用 grep 找同类点（`GenerateCapsule`、`ComposerModelPill`、`AttachButton`、`ContextRing`、`WhaleTail`、`_suggestion`），再按上表语义重挂，不要删功能。

## 复核清单（生成新补丁前）

```bash
cd <官方 clone，当前在新 tag 的移植分支>
git diff --stat <新tag> HEAD
grep -rn "chatUiHidden\|chatUiHiddenProvider" app/lib --include='*.dart' | wc -l   # 2.3.3 基线为 30
grep -rn "ChatUiPart\." app/lib/ui --include='*.dart' | awk -F: '{print $1}' | sort -u   # 基线 7 个 UI 文件 + chat_ui_parts.dart
```

- 21 个 id 都要在 `ChatUiPart` 里且挂载点全在。
- 新文件与 11 个改动文件都在 `git diff --stat` 中（13 文件基线）。
- 补丁只应包含 `app/` 下的改动，不得夹带 `.github/`、l10n 生成物、测试或构建产物。

## 移植记录

| 日期 | 官方 tag / sha | 移植提交 | 补丁 | 构建 run | 结果 |
| --- | --- | --- | --- | --- | --- |
| 2026-12-24 | v2.3.3 / da15c4d81b3c56b58c070838898fcb7a3df33d73 | 801e5698（基线） | custom-ui-2.3.3.patch（35,999 B） | 51530877913 | success，APK 288,179,824 B |
