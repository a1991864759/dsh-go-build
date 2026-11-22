# patches/

## custom-ui.patch

对话界面控件开关（设置 → 界面 → 自定义界面）。基线：v1.2.0（`c1a84e3`）。

```sh
# 新版本升级后：
git fetch --tags upstream
git checkout -B custom-ui v1.2.0        # 换成新 tag
git apply -3 patches/custom-ui.patch    # 冲突时逐个 git checkout --merge
(cd app && flutter pub get && flutter analyze && flutter test)
# 构建：GitHub Actions → build-apk（workflow_dispatch，ref=custom-ui）
```

不碰 `app/lib/l10n/**`：开关标签内联在 `app/lib/state/chat_ui_parts.dart`，
所以补丁不会把生成的 `lib/l10n/gen/**` 拖进 diff（那些文件冲突最多）。

## 数据

- 开关状态：SharedPreferences `hidden_ui_parts`（字符串列表，值是 `ChatUiPart.name`）。
- 首次保存会把默认值一起写进去（`activityStrip`、`permissionPill`），
  之后上游改默认不会反噬用户的选择。
