# skills/ — skill 专属仓库

> **本仓库是 skill 专属仓库（skill-only repository）。** 所有 skill 统一存放在 `skills/` 目录下，一 skill 一目录；新增或更新 skill 时只改这个目录。

## 目录约定

```
skills/
  README.md                     # 本说明
  <skill-name>/
    SKILL.md                    # 必须有：YAML frontmatter（name、description）+ 使用说明
    references/                 # 可选：补丁、清单、模板等只读资料
    scripts/                    # 可选：可重复执行的辅助脚本（bash）
```

- `<skill-name>` 用小写字母、数字和连字符（kebab-case），并与 `SKILL.md` 的 `name` 一致。
- `SKILL.md` 的 `description` 要写清「什么时候用这个 skill」以及覆盖的关键词。
- references 里的补丁/模板按版本命名（如 `custom-ui-2.3.3.patch`），不要覆盖旧基线，方便回退与对比。
- 不要放任何 token、密钥、证书、登录态或个人隐私；凭据一律只写路径或环境变量名。

## 现有 skill

| skill | 用途 |
| --- | --- |
| [`dsh-go-custom-ui-upgrade`](dsh-go-custom-ui-upgrade/SKILL.md) | dsh-Go 官方发新版本时，自动移植 21 项「自定义界面」开关并构建 ARM64 APK；含补丁基线、21 项挂载点、失败定位与重做补丁流程 |
| [`war3-trainer-map-adapt`](war3-trainer-map-adapt/SKILL.md) | 适配因地图或游戏版本更新而失效的外部魔兽修改器：修复源码哈希、自动暂停 guard 行号、全局接口与 engine_layout 结构校验；含失败定位与重打包入口脚本 |

## 使用与安装

- DSH：把 `skills/<skill-name>/` 整个目录复制或链接到 `~/.dsh/skills/<skill-name>/`（或按宿主版本的 skill 安装方式加载）。
- 通用 Agent Skills 宿主：把目录放到宿主的 skills 目录，保证 `SKILL.md` 在 skill 的根目录。
- 每次官方 dsh-Go 发新版后，按对应 skill 内的流程执行，并在成功后更新该 skill 记录的基线。
