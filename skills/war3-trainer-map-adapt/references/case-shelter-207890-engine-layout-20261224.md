# 案例续：2026-12-24 新 build 引擎结构（engine_layout）适配记录

> 目标：下次去网吧继续做 v4 时，按本文档直接定位、构建、验证。
> 当前稳定产物仍是 v3（Lua 侧适配），尚未生成 v4。

## 0. 一页结论

- 2026-12-24 08:15:58，`Game_x64h.exe` 更新。新 build 的 PE 身份为 `(timestamp=1797940532, image_size=128094208)`，原 `engine_layout` 只内置 `(1789961034,127647744)` 和 `(1794922254,128380928)` 两个旧 build，因此匹配失败。
- 2026-12-24 08:51 抓取的地图 Lua 源码：guard 依赖的 8 个关键文件逐字节未变（见 `compare_20261224.md`）。所以 v3 的 `solo_safety` 常量、14 对 guard 替换、CheatUI shim 都不需要改。
- 网吧反馈“全图视野-联机开不起来、提示地图不适配/开启失败”，根因是 `engine_layout` 没有新游戏 build，不是地图 Lua 适配问题。
- `engine_layout.discover_image(PEImage(raw))` 对新 exe 能产出自动布局：32 locations、10 signatures、5 data_bounds、2 probes；但缺 `root`、`position_index`（旧 33 项，多了 `bool`）。直接把 32 项自动布局拿来用，`fog_mask.context` 会报：

  `当前游戏更新后的部分画面结构未通过校验，该功能暂不可用；其他功能可继续使用`

- v4 的补法：在 entry 里手动注册新 build 的 manual layout（automatic=False），字段用自动布局的全部字段，再补 `root` 与 `position_index`：
  - `root` 首选 `0x6EB3400`，备用 `0x6EB33E0`、`0x6EB33D0`、`0x6EB33C0`
  - `position_index` 首选 `0x6E8B950`（掩码模式 alt1 命中），备用 `0x6E8B980`
- 已在本机启动界面测试过：候选 root 下 `_verify_live` 全部通过，`fog_mask.context` 均停在 `NotReady 等待游戏数据完整加载`，无法区分；必须进图后实测（或直接找用户进图看报错/功能是否生效）。
- 机器可读数据：`_adapt2_prep/new_engine_layout_20261224.json`（locations/signatures/data_bounds/probes 全量十六进制）。

## 1. 环境与文件

- 游戏根目录：`D:\Documents\leidian14\kkduizhan\Games\y3`
- 新 exe：`D:\Documents\leidian14\kkduizhan\Games\y3\2.0\game\Engine\Binaries\Win64\Game_x64h.exe`
  - 大小 `121,808,344`，mtime `2026-12-24 08:15:58`
  - SHA-256 `c11eee2572bc1620a2c1dec9d42786927c59c068a7488114c2a4f7864535470d`
  - PE: e_lfanew=0x50，TimeDateStamp=`1797940532`，SizeOfImage=`128094208`（0x7A29000）
  - 11 个段：`.text` 0x1000/0x47f8600 raw 0x600；`.rdata` 0x47fa000/0x19e8e00 raw 0x47f8c00；`.data` 0x61e3000/0xb57e00 raw 0x61e1a00；`.pdata` 0x7339000；`_RDATA` 0x7703000；`.fptable` 0x7723000；`PyRuntim` 0x7724000；`AsyncioD` 0x7771000；`.rsrc` 0x7772000；`.reloc` 0x7794000；第二 `.text` 0x7923000/0x105400 raw 0x7320000
  - 平台上 Game_x64h.exe 更新记录：08:16 更新 `https://up5.gdl.netease.com/game_produp5_release_2.5.29.780432.zip`（size 155,681,258，类型 Y3UPDATE），随后 `update server game 2.0 version 202612222218`
  - 全盘（D:\ 和 C:\Users\Administrator）只找到这一份 Game_x64h.exe，没有旧 exe 备份
- 修改器 v3：`D:\Downloads\魔兽地图\_trainer_patch\dist\尸潮庇护所修改器-v1.6.14-免卡密-英雄三国适配-v3.exe`
  - 大小 78,617,044；SHA-256 `9843b8b2961aa907d5797d991f381050800158e6c95583401174710fdd801ea6`
  - 部署位置 `C:\Users\Administrator\Desktop\abc_decrypted\尸潮庇护所修改器-v1.6.14-免卡密-英雄三国适配.exe`
  - 构建脚本 `D:\Downloads\魔兽地图\_trainer_patch\build_patch_v2.py`（含 14 对 guard 替换 + CheatUI shim）
- 12-24 抓取：`D:\Downloads\魔兽地图\_lua_capture\capture_20261224_085103\mem_private.bin`（511.9 MB，1693 区间，08:51:03–08:51:42）
- 对比报告：`D:\Downloads\魔兽地图\_adapt2_prep\compare_20261224.md`
- 旧基线：`D:\Downloads\魔兽地图\_adapt2_prep\baseline_v3.md`

## 2. 地图 Lua 对比（8 个 guard 文件全部未变）

| 文件（virtual_script/） | 字节数 | 12-24 SHA-256（与 12-22 相同） |
|---|---:|---|
| PlayerObject.lua | 129097 | 937a08d4e0f514e3a83479aea3c977da44e0a049f68e63b6efc09a0ce572fd56 |
| event/TrigAction.lua | 20266 | d40a3a13e60debd901e1b26c1c0ba668bd12a833aa0ca9dc380a97784038fb2b |
| module/ModifierAntiCheat.lua | 14223 | b24a7fc0bda49ba819e14e838f834de744e80c7ea83dfe9e3674a53aadf43c5d |
| module/RelicSystem.lua | 88747 | 24a5850d6b051dca7e2d2e0aab5e4e55d49ccda99a093bb1285fbe2c55099395 |
| module/SkinSystem.lua | 102285 | 8e49c964894b1b3f8b4dec5455f822b1191dec0fa6ff8f4ebae531eee22cec60 |
| module/UnitSelection.lua | 37753 | 0655f4b8c8507c3d94628c82d518c19a981257333c39978147b7671f46470c2b |
| util/SaveData.lua | 12437 | 48c1f0c0802167e1409a36775d4df52b6d037e39acee4b2f60242485458cf546 |
| util/Timer.lua | 8374 | dda6be3bb8aad9d21f270e790fbaf217d4a42b19679c3a2f8c85cf29cfaaca81 |

说明：`_adapt2_prep/baseline_v3.md` 有 v3 使用的 `SOURCE_SIGNATURES`、`SIGNATURES`、`TARGET_CALLBACKS`、`RANK_CLEAR_LINES` 和 14 对 `_GUARD_PAIRS`，保持不变。`战略指挥中心.lua` 上次抓取时没有加载（只出现路径键），其 guard 行号 481–517 / 482–486 仍未最终核对，可等下次进图后补。

## 3. engine_layout 已知 build 与新 build

`engine_layout` 内置（均 `automatic=False`，33 locations，10 signatures，data_bounds/probes 为空）：

| 字段 | 旧1 (1789961034,127647744) | 旧2 (1794922254,128380928) |
|---|---:|---:|
| renderer | 0x6E612C0 | 0x6F07A80 |
| fov_owner | 0x6E62998 | 0x6F09150 |
| position_index | 0x6E28E40 | 0x6ECF600 |
| root | 0x6E508A0 | 0x6EF7080 |
| vector4_type | 0x6D0FFA8 | 0x6DAA928 |
| pyfix | 0x6CB4E30 | 0x6D4F700 |

相对关系：
- root − renderer：旧1 `0x10A20`，旧2 `0x10A00`
- position_index − renderer：旧1 `0x38480`，旧2 `0x38480`
- 新 renderer = `0x6EC3E00`，故 root 候选 `0x6EB3400`（按旧2）或 `0x6EB33E0`（按旧1）
- 按旧差值推 position_index 候选 `0x6E8B980`（0x6EC3E00 − 0x38480）；掩码扫描命中值为 `0x6E8B950`（比前者小 0x30），两者都记下

### 新 build 自动发现（`engine_layout.discover_image`）

- `timestamp=1797940532`，`image_size=128094208`，`automatic=True`
- 32 locations、10 signatures、5 data_bounds、2 probes
- 注意：**缺少 `root` 和 `position_index`，多了 `bool`**

locations（十进制 / 十六进制）：

| key | value | hex |
|---|---:|---:|
| actor_control | 83993088 | 0x501A200 |
| black_box | 83922576 | 0x5008E90 |
| bool | 104302544 | 0x63787D0 |
| compact_dict | 104349872 | 0x63840B0 |
| dict | 104298384 | 0x6377790 |
| entity | 83900696 | 0x5003918 |
| entry_control | 83918008 | 0x5007CB8 |
| false | 103917400 | 0x631A758 |
| fix | 83994960 | 0x501A950 |
| fix_control | 83921736 | 0x5008B48 |
| fog_branch | 11965621 | 0xB694B5 |
| fog_branch2 | 27847602 | 0x1A8EBB2 |
| fog_write | 13703228 | 0xD1183C |
| fov_owner | 116151504 | 0x6EC54D0 |
| fov_type | 83877480 | 0x4FFDE68 |
| icons_filter | 4894253 | 0x4AAE2D |
| int | 104296720 | 0x6377110 |
| item_get | 24750416 | 0x179A950 |
| item_set | 24722784 | 0x1793D60 |
| item_type | 83389992 | 0x4F86E28 |
| list | 103917440 | 0x631A780 |
| minimap_type | 83878488 | 0x4FFE258 |
| node_type | 10282624 | 0x9CE680 |
| node_visible | 9548800 | 0x91B400 |
| pyfix | 114344096 | 0x6D0C0A0 |
| renderer | 116145664 | 0x6EC3E00 |
| resource | 96210776 | 0x5BC0F58 |
| str | 104272928 | 0x6371420 |
| true | 103917368 | 0x631A738 |
| unit_visible | 3010032 | 0x2DEDF0 |
| unit_warming | 3003824 | 0x2DD5B0 |
| vector4_type | 114715752 | 0x6D66C68 |

自动发现 signatures（name → 代码字节 hex，可用于 KNOWN_BUILDS['checks']）：

```text
fog_write   8890ac000000c3
fog_branch  4438b8ac0000007438
fog_branch2 4038b8ac0000007433
item_get    488d822c020000c3
item_set    418b0089822c020000b001c3
icons_filter 488b11488b49088a5228e874d5ffff
node_visible 448a4150418ac0c0e80624013ad0
node_type    48895c2408574883ec20488b
unit_visible 410fb60080a258010000fe088258010000b001c3
unit_warming 410fb60080a259010000efc0e004088259010000b001c3
```

data_bounds：

```python
((102641664, 120818288),
 (124923904, 124924416),
 (124928000, 125243392),
 (125243392, 125243904),
 (127021056, 128091136))
```

probes：两个（地址 2000589 / 2000786，各带 通道 pattern+mask）。完整 hex 在 `new_engine_layout_20261224.json`，构建 v4 时从该 JSON 读取并用 `bytes.fromhex` 还原。

## 4. 候选与验证记录

- `engine_layout._pattern_locations(img, engine_patterns.PATTERNS['position_index'], None, deadline)` 会抛 `code feature is missing or ambiguous`，因为 PATTERNS 中 position_index 有 2 个 alternative，alt0 在新 exe 0 命中，alt1 命中 RVA `0x42587e3`，指令 RIP 相对目标为 `0x6E8B950`。可自己按 `(pattern, mask)` 全文件掩码扫描绕过该 API。
- `_live_root(memory, base, layout, cancel, deadline)` 独立于 root 值：固定读 base+`0x6E83E00` 的 512KB 数据块，然后抛 `EnginePending 正在等待当前地图对象就绪，随后自动完成版本适配`。启动界面阶段无法用它确认 root。
- 手动布局（`automatic=False`，含 root）时 `_verify_live` 返回 None；但 `fog_mask.context` 只在真实对局数据加载后才继续，启动界面下所有候选都返回 `NotReady 等待游戏数据完整加载`（读 root qword 为 0）。自动布局（automatic=True / 缺 root）会报 `当前游戏更新后的部分画面结构未通过校验，该功能暂不可用；其他功能可继续使用`。
- 曾用真实进程（直接启动 Game_x64h.exe，WARP proxy 仍位于 Win64）测试，`winmem.ProcessMemory(pid).main_module()` 返回 `(base, 128094208)`；启动后需轮询等 module 加载完成（10s 不一定够）。脚本：`_adapt2_prep/live_probe3.py`。
- 候选 root 的 xref：`0x6EB3400` 与 `0x6EB33E0` 都各有 2 处 RIP 引用（读写），仅凭扫描无法区分；要进图看效果/错误信息或读 live 数据值确认。

## 5. v4 构建步骤（待执行）

1. 以 `_trainer_patch/build_patch_v2.py`（或 skill 的 `scripts/repack_entry.py`）为基础生成 v4 entry。保留 v3 原有的：
   - `solo_safety` 4 组常量覆写（当前值与 12-22 相同）
   - 14 对 `_GUARD_PAIRS` 替换
   - `runtime_access.install` / `solo_safety.prepare_guard` 包装
2. 在 entry 中注册新 build（root 先试 `0x6EB3400`，position_index 先试 `0x6E8B950`）：

```python
# 假设已从 JSON 读出 _AUTO_LOCS / _AUTO_SIGS / _AUTO_DB / _AUTO_PROBES
import engine_layout as _el
_KEY = (1797940532, 128094208)
_LOCS = dict(_AUTO_LOCS)
_LOCS['root'] = 0x6EB3400          # 备选：0x6EB33E0, 0x6EB33D0, 0x6EB33C0
_LOCS['position_index'] = 0x6E8B950  # 备选：0x6E8B980
_LAYOUT = _el.EngineLayout(
    timestamp=_KEY[0], image_size=_KEY[1],
    locations=tuple(sorted(_LOCS.items())),
    signatures=tuple(_AUTO_SIGS),
    automatic=False,
    data_bounds=tuple(_AUTO_DB),
    probes=tuple(_AUTO_PROBES),
)
_el.KNOWN_LAYOUTS[_KEY] = _LAYOUT
_el.KNOWN_BUILDS[_KEY] = {'rvas': dict(_LOCS), 'checks': dict(_AUTO_SIGS)}
```

> 最好离线预先算好 `_AUTO_*` 并硬编码/随包带 JSON（游戏运行占 CPU 时 `discover_image` 会超时 `当前游戏更新的自动识别超时`）。自动发现的 signatures/probes 可用 `repr()` 直接转成 Python 字面量；hex 转 bytes 用 `bytes.fromhex`。

3. 重新打包（只替换 PyInstaller `entry`，不要改 pyd），输出 `...-v4.exe`；保留 v3 作为回退。
4. 模拟验证（skill 第 7 步）与 `main()` 只执行一次的检查。
5. 网吧/真机测试：
   - 备份 v3 → 关闭旧修改器 → 启动 v4 → 进图；
   - 开“全图视野-联机”；若成功，记录并归档 v4；
   - 若失败看提示：
     * `当前游戏更新后的部分画面结构未通过校验...` → 检查 KNOWN_LAYOUTS/KNOWN_BUILDS 是否被正确注册、root/position_index 是否放入 locations、automatic 是否 False；
     * `游戏对象正在切换，等待自动识别` / `等待游戏数据完整加载` / 画面对局不对 → 换下一个 root 候选；
     * 如仍报与 `_live_root` 或 `fog_owner`/renderer 相关 → 需要进图后读内存确认实际指针，可用 `live_probe3.py` 修改候选后重试。
6. 完成后把 v4 构建脚本、成功 hash、截图/日志补到案例文档末尾。

## 6. 可直接复用的脚本

- `_adapt2_prep/live_probe3.py`：启动游戏 → 轮询 main_module → 逐个 root 候选注册 → `_verify_live` / `_live_root` / `fog_mask.context` 测试（当前只测到启动界面）。
- `_adapt2_prep/trace_lr2.py`：虚存测试 `_live_root` 的读取行为。
- `_adapt2_prep/compare_live_globals.py`（如果存在）/ 其他 `_adapt2_prep` 脚本：PE 段解析、xref 反汇编、模式扫描等。
- `_adapt2_prep/new_engine_layout_20261224.json`：新 build 自动布局完整数据。
