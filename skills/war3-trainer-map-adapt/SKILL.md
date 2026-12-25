---
name: war3-trainer-map-adapt
description: 用于适配因地图或游戏版本更新而失效的外部游戏修改器（PyInstaller exe + Cython pyd + Lua 5.4 运行时 guard + engine_layout 引擎结构）：源码哈希不匹配、自动暂停 guard 行号失配、全局接口 nil 报错、全图视野-联机/显示模块提示地图不适配或结构校验失败。用户提到更新修改器、适配新地图、源码已变化、自动暂停调用位置不匹配、地图初始化错误或全图视野开启失败时使用。
---

# 游戏修改器地图更新适配工作流

面向：外部游戏修改器（PyInstaller 单文件 exe + 若干 Cython `.pyd` + 运行时注入 Lua guard），在新地图/新版本更新后失效。

典型报错：
- `自动暂停检测源码已变化，需要重新适配地图：<_path>`
- `检测函数已变化，需要重新适配地图`
- `地图初始化错误: [string "do local attach=(function()..."]:<行号>: 自动暂停清档调用位置不匹配`
- `地图初始化错误: [string "do local attach=(function()..."]:<行号>: attempt to index a nil value (global 'CheatUI')`
- 进图正常但 `全图视野-联机` 开启失败：`当前游戏更新后的部分画面结构未通过校验，该功能暂不可用；其他功能可继续使用` / `此次游戏更新的自动适配未通过结构校验，请保留当前界面以便进一步适配`

## 核心模型

修改器通常有四层适配，**不能只改第一层**：

1. **Python 侧常量层**（`solo_safety`）：`SOURCE_SIGNATURES`、`SIGNATURES`、`TARGET_CALLBACKS`、`RANK_CLEAR_LINES`
   - `SOURCE_SIGNATURES`: 地图脚本相对路径 → 该脚本 UTF-8 原始字节的 SHA-256。
   - `SIGNATURES`: 函数名 → `(Lua 源路径, linedefined, lastlinedefined)`，1-based 文档行号、首尾均包含。
   - `TARGET_CALLBACKS`: `(Lua 源路径, linedefined, lastlinedefined)` → callback 名；嵌套闭包（如 `Timer.wait(..., function() ... end)`）也要覆盖。
   - `RANK_CLEAR_LINES`: 清档调用在 `PlayerObject.lua` 中的行号，例如 `clear_table` / `upload_save_data` 调用点。
2. **运行时注入 guard 模板层**：修改器会往地图 Lua 状态注入一段 guard Lua 源码（如 `_SHELTER_SOLO_GUARD`）。模板里同样硬编码旧地图行号/旧断言，例如 `[P]={[670]=708,...}`、`info.linedefined==754`、`config.rank_clear_lines.clear_table==884`。**这一层不在 pyd 明文常量里，必须从错误行号或运行时内存中找出来一起改。**
3. **可选全局接口兼容层**：旧地图有的全局/模块（如 `CheatUI`、`TechQueue`）可能在新版被删除/改名，guard 顶层或回调里却直接索引。
4. **打包入口层**：PyInstaller `entry` code object；常用最小改动方法是只替换 `entry` 脚本，在 `from app import main; main()` 前覆盖第 1 层常量并给第 2/3 层加钩子。

## 标准流程

### 0. 备份与边界

- 原版 exe 保持不动；每次构建输出新文件名（`...-适配-v2.exe` / `-v3.exe`）。
- 部署前先备份现网 exe 为 `...exe.bak_vN`；关闭旧进程树（`taskkill /PID <parent> /T /F`）再覆盖。
- 运行中地图源码抓取只做 `ReadProcessMemory`，不写游戏内存、不注入游戏进程、不改地图文件。

### 1. 取得新版地图 Lua 源码

先找修改器需要的文件清单：
- 从 `solo_safety` 的 `_path`、`SOURCE_SIGNATURES`、`SIGNATURES`、`TARGET_CALLBACKS` 取出所有被引用的 `virtual_script/...lua`。
- 常见被引用文件：`PlayerObject.lua`、`module/ModifierAntiCheat.lua`、`event/TrigAction.lua`、`module/RelicSystem.lua`、`module/UnitSelection.lua`、`module/SkinSystem.lua`、`util/Timer.lua`、`util/SaveData.lua`，以及 guard 回调里直接比较的其它源文件（例：`unit/buildings/modules/战略指挥中心.lua`）。

抓取方式（game 运行且已进图后）：
- 找 `Game_x64h.exe`（或对应游戏进程），枚举所有可读的私有内存区（务必包含 `MEM_READONLY`/`PAGE_EXECUTE_READ`，不要只扫 RW）。
- 用 `ReadProcessMemory` 分块扫描并转储到工作目录（记录 `regions.json`：基址/大小/保护属性）。
- 在转储中搜索 `virtual_script/`、`@virtual_script/`、`game_lua_files` 等字符串。
- Lua 源码/字节码可能并存：`@virtual_script/...` 一般是 Lua 5.4 字节码 chunk，`virtual_script/...` 常对应纯文本源码常量/字符串（Lua 用 `TString` 保存，源码是 UTF-8，通常以 Lua 注释或首行代码开始，到末尾 `return X` 后跟 NUL/填充）。
- 对每个目标脚本提取**精确的原始字节**（保留 CRLF/LF，不要 trim 掉尾随换行），保存到 `_lua_sources/<virtual_script 相对路径>`。
- 用行号范围辅助校验：新版行号可从源码直接数出 `function` 行到匹配 `end` 行；条件允许时用游戏同版本 `lua54.dll` 加载源码（文本模式 `'t'`），或从运行时 Lua Proto 的 `linedefined/lastlinedefined` 枚举核对。

参考本机脚本：`D:\Downloads\魔兽地图\auto_capture_lua.py`（只读内存抓取）、`D:\Downloads\魔兽地图\_lua_capture\capture_20261222_105524\`（1390 MB 转储）、`D:\Downloads\魔兽地图\_lua_sources\virtual_script\...`（提取后的源码）。

### 2. 导入并读取旧版 `solo_safety` 常量

必须用与 `.pyd` ABI 对应的 Python（本例用 `_modifier_extract\py310\python.exe`，Python 3.10；不要用系统 3.11，否则 `_ctypes` 等扩展会加载失败）：

```bash
cd D:\Downloads\魔兽地图
PYTHONUTF8=1 .\_modifier_extract\py310\python.exe - <<'PY'
import sys
sys.path.insert(0, r'D:\Downloads\魔兽地图\_modifier_extract\py310')
sys.path.insert(0, r'D:\Downloads\魔兽地图\_modifier_extract\_files')
import solo_safety as ss
for name in ('SOURCE_SIGNATURES','SIGNATURES','TARGET_CALLBACKS','RANK_CLEAR_LINES','GUARD_FINGERPRINT','GUARD_VERSION','MODIFIER_SOURCE','TRIGGER_SOURCE','PLAYER_SOURCE','_path'):
    print(name, '=', getattr(ss, name, None))
print([x for x in dir(ss) if not x.startswith('__')])
PY
```

### 3. 重新计算哈希、行号与映射

1. `SOURCE_SIGNATURES`：
   - 路径不带 `@`，如 `virtual_script/module/ModifierAntiCheat.lua`。
   - 值为 `hashlib.sha256(source_bytes).hexdigest()`，其中 `source_bytes` 是提取出的精确 UTF-8 字节（保留原始换行风格）。
2. `SIGNATURES` / `TARGET_CALLBACKS`：
   - 对每个函数重新找：

     ```python
     lines = source.splitlines()
     # Lua 函数范围 = 包含 function 关键字的那一行 .. 对应 end 的那一行
     # 闭包同样算：function(...) ... end，pcall(function() ... end) 等
     ```

   - 旧值只当定位线索，不要照抄；新地图常见整体前移/后移数行（`670->666`、`712->708` 等）。
   - 改名/删除的函数必须逐个对照旧值语义找新位置；找不到就在 guard 中按新地图接口调整。
   - 回调映射不是全部有嵌套闭包；只列出确实会被 guard 调用的内部回调。
3. `RANK_CLEAR_LINES`：
   - 在 `PlayerObject.lua` 的 `init_server_data` 内找 `SaveData.clear_table(...)`、`SaveData.upload_save_data(...)` 的**调用行**（不是函数定义行）。新版为 `880`/`882`（旧 `884`/`886`）。
4. 把新值汇总成条目，直接覆盖 `_ss.*` 常量；同时准备 guard 模板替换对（下一步）。**Python 常量与 guard 模板必须同步更新，否则会自相矛盾触发 assertion。**

### 4. 找出并重写 guard 模板中的硬编码行号

guard 模板通常不在 pyd 明文里。获取方法：

- 看用户报错截图中的行号，例如 `..."])<N>: ...`；它指向运行时注入的 guard 源码第 N 行。
- 在运行的修改器进程内存或历史转储中搜索：
  - `do local attach=(function()`
  - `Session-scoped suspension of the reviewed map`
  - `_SHELTER_SOLO_GUARD`
- 转储对应区域并保存 `guard_chunk.lua`（本例：`D:\Downloads\魔兽地图\_lua_capture\guardmem\guard_chunk.lua`）。
- 用 `grep` 搜索所有数字比较/表字面量：`linedefined==`、`lastlinedefined==`、`=[0-9]+`、`==884`、`rank_clear_lines` 等。

要修改的常见位置：
- 旧 span 表：`[P]={...}`、`[A]={...}`、`['@virtual_script/module/RelicSystem.lua']={...}`、`['@virtual_script/module/UnitSelection.lua']={...}` 等；
- `debug.getinfo(fn,'S')` 的 `info.linedefined==X and info.lastlinedefined==Y`；
- `assert(config.rank_clear_lines.clear_table==884 and config.rank_clear_lines.upload_save_data==886, '自动暂停清档调用位置不匹配')`；
- 顶层 `signature(fn, {P, start, end})` 中的旧区间；
- 其它直接比较的脚本（如 `战略指挥中心.lua` 的 481/517、482/486）先检查新版是否不变；不变就不改。

实现方式：**入口里 hook `runtime_access.install` / `solo_safety.prepare_guard`，在注入前做字符串替换**（不要去改 Cython pyd）：

```python
import os, tempfile, time
def _guard_log(msg):
    with open(os.path.join(tempfile.gettempdir(), 'shelter_guard_fix.log'), 'a', encoding='utf-8') as f:
        f.write(time.strftime('%Y-%m-%d %H:%M:%S ') + str(msg) + '\n')

_GUARD_PAIRS = [
    ("旧串1", "新串1"),
    # ... 每一对在模板里应恰好出现 1 次
]
def _rewrite_guard_source(source):
    if isinstance(source, (bytes, bytearray)):
        text = bytes(source).decode('utf-8'); as_bytes = True
    elif isinstance(source, str):
        text = source; as_bytes = False
    else:
        return source
    if 'Session-scoped suspension of the reviewed map' not in text:
        return source
    counts = []
    for old, new in _GUARD_PAIRS:
        n = text.count(old); counts.append(n)
        if n: text = text.replace(old, new)
    _guard_log('guard rewrite counts=%r leftover_old=%s' % (counts, any(...)))
    return text.encode('utf-8') if as_bytes else text

import runtime_access as _ra
_orig_install = _ra.install
def _patched_install(*args, **kwargs):
    if len(args) >= 2:
        args = list(args); args[1] = _rewrite_guard_source(args[1]); args = tuple(args)
    elif 'source' in kwargs:
        kwargs = dict(kwargs); kwargs['source'] = _rewrite_guard_source(kwargs['source'])
    return _orig_install(*args, **kwargs)
_ra.install = _patched_install

import solo_safety as _ss
_orig_pg = _ss.prepare_guard
def _patched_pg(*args, **kwargs):
    return _rewrite_guard_source(_orig_pg(*args, **kwargs))
_ss.prepare_guard = _patched_pg
```

要求：
- 只做**同行替换**，不增删换行，避免后续错误行号再偏移。
- 每对替换计数记录到日志；全部为 1、旧标记全部消失才算正常。不要静默忽略 0 次。
- 保留注释与原始串精确匹配（包括前导空格/逗号）。

### 5. 新地图移除全局接口时的兼容 shim

完成行号替换后，下一类错误通常是：

```
attempt to index a nil value (global 'CheatUI')
```

处理原则：
1. 在新地图源码中 grep 该全局（例：`grep -R CheatUI _lua_sources`）。看地图自身怎么用。
2. 若地图是防御性可选写法，例如 `CheatUI and CheatUI.get_speed_rate(...) or 1`，说明全局可以为 nil，默认返回值 `1`。可在 guard 第一次访问前补最小 shim：

```lua
if type(CheatUI)~='table' then CheatUI={} end;
if type(CheatUI.get_speed_rate)~='function' then
    CheatUI.get_speed_rate=function() return 1 end
end;
```

- 放在同一行（`local original_rate=...` 前），保持行数不变。
- 语义默认值必须与地图的 nil fallback 一致（例：`or 1` → `return 1`）。
- 先 `type()=='table'` 判断，不覆盖已有真实对象。
- 把这段也加入 `_GUARD_PAIRS`（旧串 `local original_rate=CheatUI.get_speed_rate` → 新串前插 shim）。
- 若地图把该全局当开关（`if SomeGlobal then`）则不能随意创建，需要找其它兼容点。

### 6. 重新打包 PyInstaller 单文件 exe（只替换 `entry`）

用配套 Python 运行 `scripts/repack_entry.py`：

```bash
<matching-python> scripts/repack_entry.py `
  --src original.exe --out adapted-vN.exe --entry entry_vN.py
```

- 必须使用与目标 exe `pyver` 一致的 Python（cookie 中 `pyver=310` 就用 Python 3.10，因为 `marshal.dumps` code object 格式随版本变化）。
- 脚本逻辑：解析 MEI cookie/TOC → 只找 `entry` 记录 → `compile(entry_src, filename, 'exec')` → `marshal.dumps` → `zlib.compress(...,9)` → 把 blob 放到旧 TOC 前 → 重建 entry TOC 记录、TOC 与 cookie 的 `pkg_len/toc_off/toc_len` → 自检非 entry TOC 和数据不变。
- **入口源码末尾只能有一个 `from app import main` + `main()`**。一次真实踩坑：替换时新串已经带了 `main()`，旧尾部的 `main()` 还残留，导致入口把 app 启动两次。构建后检查 `co_names` 并做 mock 执行。
- 入口脚本结构：覆盖 `_ss` 常量 → 安装 install/prepare_guard 包装 → 从 `app` 导入 `main` 并调用一次。

### 7. 离线模拟与部署验证

1. 模拟执行：
   - 用匹配的 py310 导入生成脚本，取 `NEW_ENTRY_SRC`。
   - 设 `runtime_access.install = stub`，伪造 `app.main()` 调用 `runtime_access.install(None, guard_text)`。
   - `exec(compile(NEW_ENTRY_SRC, 'entry.py', 'exec'), {'__name__':'__main__'})`。
   - 断言 captured 数量为 1（不是 2！）、每对替换 count=1、旧标记不存在、CheatUI shim 已注入。
2. 部署：
   - `taskkill /PID <parent> /T /F` 结束旧修改器进程树；
   - 备份旧 exe → 复制新 exe；
   - 启动新 exe，检查进程树和窗口；
   - 查看 `%TEMP%\shelter_guard_fix.log`（或等价日志）是否出现 `runtime_access.install wrapped`、`solo_safety.prepare_guard wrapped`。
3. 真机测试：
   - 让用户重新进图；看日志是否出现 `guard rewrite counts=[1,1,...]`；
   - 若弹新错误，按截图行号重复第 4/5 步（保持版本号递增：v2→v3→…），直到进图成功。

## 引擎结构层适配（全图视野-联机 / engine_layout）

适用：Lua 常量层、guard 层已适配（能进图），但“全图视野-联机”等显示功能开不起来，提示地图不适配/自动适配失败/结构校验失败。详细案例：`references/case-shelter-207890-engine-layout-20261224.md`。

定位顺序：
1. **先确认 Lua 是否也变了**：抓取 8 个 guard 文件比对 SHA-256/行号。若未变，不要再动 `solo_safety` 与 `_GUARD_PAIRS`（案例 2026-12-24：8 个文件全部未变，仅 `Game_x64h.exe` 更新）。
2. **比较游戏 exe**：`Game_x64h.exe` 的 size/mtime、PE TimeDateStamp、SizeOfImage；与 `engine_layout.KNOWN_BUILDS` 的 `(timestamp, image_size)` 对照。可以直接 `engine_layout.discover_image(engine_layout.PEImage(open(exe,'rb').read()))` 看自动布局。
3. 新 build 的自动布局（`automatic=True`）常缺非模式类字段（案例缺 `root`、`position_index`，多了 `bool`）。缺 root/position_index 时 `fog_mask.context` 报 `当前游戏更新后的部分画面结构未通过校验，该功能暂不可用；其他功能可继续使用`；未注册 build 报 `游戏程序尚未完整识别，请等待加载完成后重新连接` / `此次游戏更新的自动适配未通过结构校验...`。
4. **补缺字段**：
   - 找旧 build 里 `root`、`position_index` 相对 `renderer`/`fov_owner` 的偏移，套到新 renderer 上（案例：旧2 root−renderer = 0x10A00 → 新 root 候选 0x6EB3400；旧1 差 0x10A20 → 0x6EB33E0；position_index 掩码命中 0x6E8B950，按旧差值 0x6E8B980，两个都记）。
   - `engine_patterns.PATTERNS['position_index']` 可能有多个 alternative；`_pattern_locations` 若报 `code feature is missing or ambiguous`，说明某 alternative 没命中，要自己用 `pattern + mask` 做文件字节扫描。
   - `_live_root` 启动界面只会读 base+0x6E83E00 的 512KB 然后抛 `EnginePending`，与 root 候选无关，不能靠它选候选。
5. **构建 v4**：自动布局的 locations/signatures/data_bounds/probes 全量带上，手动补 `root`/`position_index`，`automatic=False`，并注册：

   ```python
   import engine_layout as _el
   _KEY = (timestamp, image_size)
   _LOCS = dict(auto_locations)
   _LOCS['root'] = 0x6EB3400
   _LOCS['position_index'] = 0x6E8B950
   _layout = _el.EngineLayout(
       timestamp=_KEY[0], image_size=_KEY[1],
       locations=tuple(sorted(_LOCS.items())),
       signatures=tuple(auto_signatures),
       automatic=False,
       data_bounds=tuple(auto_data_bounds),
       probes=tuple(auto_probes),
   )
   _el.KNOWN_LAYOUTS[_KEY] = _layout
   _el.KNOWN_BUILDS[_KEY] = {'rvas': dict(_LOCS), 'checks': dict(auto_signatures)}
   ```

   注意：游戏运行时 `discover_image` 可能因 CPU 占用超时（`当前游戏更新的自动识别超时`）；最好离线先算好并硬编码或随包带 JSON（案例：`_adapt2_prep/new_engine_layout_20261224.json`）。随后沿用第 6 步只替换 entry 重新打包，不改 pyd。
6. **真实验证**：必须在进图后。启动界面下 `fog_mask.context` 对所有候选都是 `NotReady 等待游戏数据完整加载`；进图后若仍报结构校验错误，检查注册键、`automatic=False` 和 root/position_index 是否在 locations；若 `游戏对象正在切换` 等，换下一个 root 候选。`fog_mask`、`display_keeper`、`unit_models` 共享 `engine_layout`，一般不需要单独改 pyd。

## 常见坑清单

- **只改 Python 常量不改 guard 模板** → 必现 `自动暂停清档调用位置不匹配`；这两层要同步。
- **只按旧值替换，不核对新源码** → 行号偏移后 `debug.getinfo` 检查或 callback 匹配失败。
- **忽略嵌套闭包** → `TARGET_CALLBACKS` 变少，部分反作弊路径未拦截；要逐个核对 `pcall(function()...`、timer 回调等。
- **系统 Python 版本不对** → 导入 pyd / 编译 entry 失败；始终用 exe 匹配的 py310。
- **`.pyc`/`.pyd` 里的常量不是全部** → guard 模板只在运行时字符串里；找内存里的 `do local attach=(function()`。
- **错误行号会因插入换行而变** → guard shim 和替换都尽量原行内替换。
- **部署时旧进程占文件** → 先 taskkill 树再覆盖；保留 `.bak_vN` 以便回滚。
- **新地图移除全局** → 先查源码使用方式，再决定最小默认 shim；不要盲目创建非 nil 对象改变分支逻辑。
- **忘记归档旧版** → 每次输出新版本号，日志轮转（旧的 `shelter_guard_fix.log` 可改名保留）。

## 案例与本机文件

- 详细案例（2026-12-22 地图 Lua 行号/guard 适配）：`references/case-shelter-207890.md`
- 详细案例（2026-12-24 引擎结构/全图视野-联机适配）：`references/case-shelter-207890-engine-layout-20261224.md`
- 通用打包脚本：`scripts/repack_entry.py`

在本机当前工程中的实际产物（截至 2026-12-24 10:30）：
- 构建脚本：`D:\Downloads\魔兽地图\_trainer_patch\build_patch_v2.py`
- 最终成功 exe：`D:\Downloads\魔兽地图\_trainer_patch\dist\尸潮庇护所修改器-v1.6.14-免卡密-英雄三国适配-v3.exe`
- 部署位置：`C:\Users\Administrator\Desktop\abc_decrypted\尸潮庇护所修改器-v1.6.14-免卡密-英雄三国适配.exe`
- 最终 exe SHA-256：`9843b8b2961aa907d5797d991f381050800158e6c95583401174710fdd801ea6`

- 2026-12-24 运行状态：
  - `Game_x64h.exe` 已更新到 build `(1797940532, 128094208)`（新 exe SHA-256 前 16 位 `c11eee2572bc1620`）；
  - 8 个 guard Lua 文件未变，v3 仍是当前可用的地图 Lua 适配版（完整 hash `9843b8b2...`）；
  - 全图视野-联机失败原因：`engine_layout` 缺新 build；自动布局 32 项缺 `root`/`position_index`。候选 root `0x6EB3400`（备选 `0x6EB33E0`），position_index `0x6E8B950`（备选 `0x6E8B980`），**v4 尚未构建/进图验证**；
  - 新 build 自动布局完整数据：`D:\Downloads\魔兽地图\_adapt2_prep\new_engine_layout_20261224.json`
  - 本次对比报告：`D:\Downloads\魔兽地图\_adapt2_prep\compare_20261224.md`
