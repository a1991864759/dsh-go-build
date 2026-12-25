# 案例：尸潮庇护所修改器 v1.6.14 → 英雄三国新版地图适配

日期：2026-12-22（本机 Windows 10 x64，Administrator）

## 对象

- 原始修改器：`C:\Users\Administrator\Desktop\abc_decrypted\尸潮庇护所修改器-v1.6.14-免卡密.exe`
  - 大小 78,613,808；SHA-256 `63198f7851ae05d98bba2dc1e250d84d5e1cfde8d8702a4a6b9c986d7cc33015`
  - PyInstaller onefile；cookie pyver=310；TOC 1347 条；`entry` 为 type 98 脚本记录。
- 游戏/地图：KK 平台，`D:\Documents\leidian14\kkduizhan\Games\y3`，map id `MjA3ODkw`（207890）《英雄三国》。
- 抓取的 LUA 内存转储：`D:\Downloads\魔兽地图\_lua_capture\capture_20261222_105524\mem_private.bin`（1.39 GB，5692 区间）。
- 提取的新版地图源码：`D:\Downloads\魔兽地图\_lua_sources\virtual_script\...`
- 早期分析：`D:\Downloads\魔兽地图\_newmap_scripts\`、`_signatures_report.txt`。

## 新源码（关键）

| 相对路径 | 字节数 | SHA-256 |
|---|---:|---|
| virtual_script/module/ModifierAntiCheat.lua | 14223 | b24a7fc0bda49ba819e14e838f834de744e80c7ea83dfe9e3674a53aadf43c5d |
| virtual_script/event/TrigAction.lua | 20266 | d40a3a13e60debd901e1b26c1c0ba668bd12a833aa0ca9dc380a97784038fb2b |
| virtual_script/PlayerObject.lua | 129097 | 937a08d4e0f514e3a83479aea3c977da44e0a049f68e63b6efc09a0ce572fd56 |
| virtual_script/module/SkinSystem.lua | 102285 | 8e49c964894b1b3f8b4dec5455f822b1191dec0fa6ff8f4ebae531eee22cec60 |
| virtual_script/module/RelicSystem.lua | 88747 | 24a5850d6b051dca7e2d2e0aab5e4e55d49ccda99a093bb1285fbe2c55099395 |
| virtual_script/module/UnitSelection.lua | 37753 | 0655f4b8c8507c3d94628c82d518c19a981257333c39978147b7671f46470c2b |
| virtual_script/util/Timer.lua | 8374 | dda6be3bb8aad9d21f270e790fbaf217d4a42b19679c3a2f8c85cf29cfaaca81 |
| virtual_script/util/SaveData.lua | 12437 | 48c1f0c0802167e1409a36775d4df52b6d037e39acee4b2f60242485458cf546 |

旧 `SOURCE_SIGNATURES` 中只有两项：
- `virtual_script/module/ModifierAntiCheat.lua`: 旧 `09748bb5ccfcdf5039ddfd6a0820e454c49f2b258574838e27500cc464a56b07` → 新 `b24a7fc0...`
- `virtual_script/event/TrigAction.lua`: `d40a3a13...` 不变。

## 旧签名/回调 → 新行号（1-based，含首尾）

| 函数/回调 | 旧路径/范围 | 新范围 |
|---|---|---|
| PlayerObject ExitGame / exit_game | 495–497 | 495–497（不变） |
| PlayerObject Kick / kick | 504–510 | 504–510（不变） |
| PlayerObject report_cheat_to_server | 517–535 | 518–531 |
| PlayerObject clear_cheat_save_data | 539–585 | 535–581 |
| PlayerObject is_cheat_by_resources | 670–708 | 666–704 |
| PlayerObject check_anti_cheat | 712–732 | 708–728 |
| PlayerObject schedule_anti_cheat_check | 735–743 | 731–739 |
| PlayerObject __init | 754–836 | 750–832 |
| PlayerObject init_server_data | 874–955 | 870–951 |
| 闭包 pcall (clear) | 572–578 | 568–574 |
| 闭包 pcall (check) | 725–727 | 721–723 |
| 闭包 pcall (exit) | 914–918 | 910–914 |
| 闭包 pcall inner | 915–917 | 911–913 |
| 闭包 usage (check list) | 739–742 | 735–738 |
| ModifierAntiCheat.flag_player | 48–70 | 52–74 |
| flag_player closure | 57–60 | 61–64 |
| A check_all_caps（modifier_resource_poll） | 98–108 | 110–120 |
| A check_all_selected_units（modifier_unit_attr_poll） | 154–163 | 166–175 |
| RelicSystem.clear_cloud_for_cheat | 1493–1497 | 1368–1372 |
| UnitSelection.clear_cloud_for_cheat | 394–398 | 380–384 |
| TrigAction 回调 | 450–463 / 460–460 | 不变 |
| SkinSystem.clear_cloud_for_cheat | 2122–2126 | 不变 |
| Timer.Wait / wait / loop | 182–197 / 318–324 / 306–312 | 不变 |
| SaveData.clear_table / upload_save_data | 271–293 / 364–371 | 不变 |
| RANK_CLEAR_LINES | clear_table 884，upload_save_data 886 | 880，882 |

`战略指挥中心.lua`：新源码里 `StartEquipment` 仍是 481–517，Timer 闭包仍是 482–486，guard 中的 `strategy_source` 检查无需改。

## 运行时报错链与修复

1. 第一版只更新 Python 常量 (v1/v2)：
   - 进图报错：`[string "do local attach=(function()..."]:274: 自动暂停清档调用位置不匹配`。
   - 定位：guard 模板（115904 字节、LF、2270 行）里仍有旧行号；`_GUARD_PAIRS` 13 对替换后修复。
   - 13 对包含：`[P]` 表、`[A]` 表、`RelicSystem` 表、`UnitSelection` 表、`754/836`、`517/535`、`539/585`、`572/578`、`725/727`、`874/955`、`874`、`clear_table==884`、`upload_save_data==886`。
2. 第二版（v2）行号替换生效（日志 `guard rewrite counts=[1,1,...13]`），随后新错误：
   - `[string "do local attach=(function()..."]:1842: attempt to index a nil value (global 'CheatUI')`
   - guard 第 1842 行 `local original_rate=CheatUI.get_speed_rate`；新版地图源码里 `CheatUI` 仅为可选：`CheatUI and CheatUI.get_speed_rate(...) or 1`，因此新版全局为 nil。
   - 修复（v3）：在第 1842 行同一行内先补：
     ```lua
     if type(CheatUI)~='table' then CheatUI={} end;
     if type(CheatUI.get_speed_rate)~='function' then CheatUI.get_speed_rate=function() return 1 end end;
     local original_rate=CheatUI.get_speed_rate
     ```
   - 进图成功。

## 最终构建产物

- 构建脚本：`D:\Downloads\魔兽地图\_trainer_patch\build_patch_v2.py`（已含 14 对 `_GUARD_PAIRS`，含 CheatUI shim）
- 构建命令：
  ```bash
  cd D:\Downloads\魔兽地图
  PYTHONUTF8=1 .\_modifier_extract\py310\python.exe _trainer_patch\build_patch_v2.py
  ```
- v3 exe：`D:\Downloads\魔兽地图\_trainer_patch\dist\尸潮庇护所修改器-v1.6.14-免卡密-英雄三国适配-v3.exe`
  - 大小 78,617,044
  - SHA-256 `9843b8b2961aa907d5797d991f381050800158e6c95583401174710fdd801ea6`
- 部署路径：`C:\Users\Administrator\Desktop\abc_decrypted\尸潮庇护所修改器-v1.6.14-免卡密-英雄三国适配.exe`
- 旧版备份：同目录 `...适配.exe.bak_v1`（旧 exe 12a257...）；另有 `.bak_v2`。
- 调试日志：`%TEMP%\shelter_guard_fix.log`
  - 成功启动：`runtime_access.install wrapped`、`solo_safety.prepare_guard wrapped`
  - 进图：`guard rewrite counts=[1, 1, ...] leftover_old=False`

## 经验

- 一旦爆发 `自动暂停...` 断言，先 dump guard 模板全文，把所有行号/表项一起映射；不要只改 Python 常量。
- Python 侧自检和 Lua 侧 guard 自检是两套独立断言，必须同时更新。
- 修改后无论多小的 shim 都要保持原行数，方便按截图行号立即定位；下一轮错误同样从「行号 → guard 源码行 → nil/接口变化」定位。
- 每轮打包成新版本号，部署前备份；入口 mock 测试必须校验 `main()` 只执行一次。

## 后续更新（2026-12-24）

2026-12-24 08:15:58，`Game_x64h.exe` 更新到新 build `(1797940532, 128094208)`；8 个 guard Lua 文件仍逐字节一致，v3 的 Lua 适配无需变更。新出现的“全图视野-联机”开启失败来自 `engine_layout` 缺少新 build（自动发现缺 `root`/`position_index`）。详见 `case-shelter-207890-engine-layout-20261224.md`。
