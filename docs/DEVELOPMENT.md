# 开发、测试与打包

各版本的构建与“未运行验证”记录见 [历史归档](archive/DEVELOPMENT_HISTORY.md)。

## 环境

- **Godot**：用户本机为 4.7.2 标准版；云端验证使用 4.6.3（`Godot_v4.6.3-stable_linux.x86_64`）。导出需要对应版本的导出模板。首次打开或命令行导入会重建 `.godot` 缓存。
- **Python 3.8+**：只用于工具与测试（Excel 导入、兵种总表、导入器测试），游戏运行不需要。导入器只用标准库；重新生成 Excel 需要 `openpyxl`，重新裁剪字体需要 `fonttools`。
- **Android**：JDK 21、Android SDK Build Tools 36.0.0；在 Godot 编辑器设置中配置 Java SDK、Android SDK 和调试 keystore，无需 Gradle 自定义构建。导出产生 minSdk 24、targetSdk 36，含 arm64-v8a 与 x86_64。
- **渲染器**：Windows 使用 Compatibility；Android 使用 Mobile/Vulkan（`rendering_method.mobile="mobile"`）。最低 API 24 不代表所有 Android 7 设备都能运行，需要支持 Vulkan 的真机验证。

## 一条命令运行全部检查

Windows（PowerShell）：

```powershell
powershell -ExecutionPolicy Bypass -File tools\check.ps1 -Godot 'C:\路径\Godot_v4.7.2-stable_win64_console.exe'
powershell -ExecutionPolicy Bypass -File tools\check.ps1 -Godot 'C:\路径\Godot_v4.7.2-stable_win64_console.exe' -Perf
```

Linux / macOS：

```bash
GODOT=/path/to/godot tools/check.sh
GODOT=/path/to/godot tools/check.sh --perf
```

Godot 请用**控制台版** exe，否则看不到输出。也可以先设置环境变量 `GODOT`（以及可选的 `PYTHON`）。脚本依次运行下表各项，每项有超时，日志写到 `build/check-logs/<名称>.log`，最后打印汇总；任一项失败时退出码为 1，并列出失败项。退出码非零、日志出现 `SCRIPT ERROR`，或出现以 `FAIL`/`UI FAIL` 开头的行，都算失败。

| 名称 | 内容 | 通过标志 |
| --- | --- | --- |
| `import` | `--editor --import --quit` 导入资源、解析全部脚本 | 无脚本错误 |
| `test_sim` | `tests/test_sim.gd` 规则模拟测试 | `RESULT N checks, 0 failures` |
| `visual_events` | 事件索引与原全扫描的动画结果等价、边界和死亡表现 | 0 失败 |
| `skill_snapshots` | 技能即时字段、步末快照、嵌套容器隔离 | 0 失败 |
| `spatial_queries` | 同层分离、粗桶空区排除与旧搜索的精确对照 | 0 失败 |
| `support_queries` | 医疗/回盾前排缓存与原全场扫描对照、缓存失效 | 0 失败 |
| `area_queries` | 范围技能候选索引与原全扫描的命中、状态和事件顺序对照 | 0 失败 |
| `frame_budget` | 正常模拟节拍、补帧步数/时间预算和积压上限 | 0 失败 |
| `unit_editor` | `tests/test_unit_editor.gd` 兵种卡片、翻页与简介 | `Unit editor failures: 0` |
| `ui_smoke` | `tests/ui_smoke.gd` 真实主场景程序化操作与完整对局 | `UI SMOKE: PASS` |
| `replay` | `tests/replay.gd` 重放 ui_smoke 刚写出的战报 | `REPLAY: PASS` |
| `importer` | `python -m unittest discover -s tests -p 'test_*.py'` Excel 导入器测试 | `OK` |
| `unit_table` | `python tools/unit_table.py --check` 兵种总表与数据同步 | 一致 |
| `crowd_perf`（`-Perf`） | 满兵营纯模拟基准，默认 3 波 | 只输出数据 |
| `presentation_perf`（`-Perf`） | 100/300/600 名特战队员，分别计时模拟与特战队员动画 CPU 工作 | 只输出数据 |
| `spatial_perf`（`-Perf`） | 密集交战、医疗/回盾支援与远距行军的完整模拟步耗时 | 只输出数据 |
| `area_perf`（`-Perf`） | 固定 600 单位、1/8/32 个范围技能的服务耗时 | 只输出数据 |
| `render_perf`（`-Perf`） | 打开渲染窗口采样 10 秒帧率 | 只输出数据 |

注意：`ui_smoke` 会覆盖本机 `user://` 下的最近阵容（`settings.cfg`）与战报（`last_match.json`）；需要保留时先备份。Windows 的 `user://` 通常在 `%APPDATA%\Godot\app_userdata\FightParty`。`check.ps1` 尚未在 Windows 上实际运行过，首次使用若有问题请反馈。

## 单项运行

```bash
godot --headless --path . --editor --import --quit
godot --headless --path . --script res://tests/test_sim.gd
godot --headless --path . --script res://tests/test_visual_events.gd
godot --headless --path . --script res://tests/test_skill_snapshots.gd
godot --headless --path . --script res://tests/test_spatial_queries.gd
godot --headless --path . --script res://tests/test_support_queries.gd
godot --headless --path . --script res://tests/test_area_queries.gd
godot --headless --path . --script res://tests/test_frame_budget.gd
godot --headless --path . --script res://tests/test_unit_editor.gd
godot --headless --path . --script res://tests/ui_smoke.gd -- --capture=/tmp/fightparty.png
godot --headless --path . --script res://tests/replay.gd -- /path/to/last_match.json
godot --headless --path . --script res://tests/crowd_perf.gd -- --waves=3
godot --headless --path . --script res://tests/presentation_perf.gd -- --kind=rifle --count=600
godot --headless --path . --script res://tests/spatial_perf.gd -- --scenario=medic_600
godot --headless --path . --script res://tests/area_perf.gd -- --areas=8
godot --headless --path . --script res://tests/sim_equivalence.gd
godot --path . --script res://tests/render_perf.gd
godot --path . --script res://tests/live_battle_perf.gd -- --count=600 --hold=20
python tools/import_units.py --check
python tools/unit_table.py --check
```

- `test_sim.gd`：覆盖买卖退款与多资源、无效输入、波次与 64 波结束规则、安全时限、永久兵营、同时击杀与同时基地摧毁、基地防御层、宝库与灵核、防御塔选址与种族塔、周期经济/中央井/气厂/兑换、护甲/护盾/溅射/多段、攻击模式与投送、各技能组件、召唤物、种族与公开、电脑购买与建塔、镜像公平、确定性、战报重放、空间查询等价与等预算克制。运行时脚本错误也计为失败；耗时随环境与测试规模变化。
- `test_spatial_queries.gd`：保留旧候选遍历与分离算式作参考，覆盖地空混排、巨型/建筑、重叠与桶边界、隐形和目标优先级、接敌缓存扫描时机，并比较连续战斗的单位状态与事件。
- `test_support_queries.gd`：覆盖医疗/回盾的不同前排筛选条件、同位顺序、哨兵排除自身、空队伍、同一步增兵与结算后的失效，以及缓存和逐个扫描的治疗、护盾、移动结果。
- `test_area_queries.gd`：按步末实际位置检查范围，覆盖瞬移进出、体积相交、友伤与免疫、持续伤害去重、EMP/无敌/显隐、建筑和基地、候选顺序及小规模/单区域回退。
- `test_frame_budget.gd`：用可控时间输入验证正常情况下保持原 20 Hz 节拍，慢步后停止继续补算、快步受步数限制，并保留插值相位。它不测真实画面帧率。
- `ui_smoke.gd`：通过真实主场景验证开局设置与自定义值、种族选择与商店过滤、多兵种放置/移动/删除与翻页、暂停与后台通知、恢复首帧时间预算和终局补算/插值、首次交战公开、已出场单位取消确认与不退款、点选建塔、完整对局（缩短为 3 波）、结算与重开、按种族保存兵营；有显示服务时输出截图，无界面时跳过截图。它用程序调用界面动作，不代替实机触摸验证。
- `replay.gd` 默认读取最近一局战报；规则版本不一致或未完成的日志会拒绝。
- `render_perf.gd` 需要真实显示环境才能代表画面帧率；headless 下的数字只说明脚本能运行。
- `live_battle_perf.gd` 打开真实主场景，双方固定同一种基础兵，默认每波共 600 人、正常血量、真实出生与波次、近景追战镜头，仅关闭额外 AI 购买。默认空场采样 5 秒、等待首次敌方伤害最多 180 秒、交战采样 20 秒；支持 `--count=102 --kind=rifle --idle=5 --max-wait=180 --combat=20 --wave-seconds=45 --hold=20 --output-dir=build/live-perf`。`--hold` 在报告之后继续战斗，便于另录视频而不污染正式采样。测试保留实际绘制与存档，首波准备缩为 1 秒，按兵营规模给予测试资金；运行前隔离测试用户目录。输出 GPU/窗口信息、帧分位、超过 50/100 ms 的帧数、模拟 tick/s、每秒人数与按人数分档统计，以及空场/战斗截图。不能使用 `--headless`；软件渲染结果不能代替实体显卡或手机。
- `presentation_perf.gd` 使用正常地图坐标和高血量固定兵数，预热 60 步、采样 120 步，报告平均/P95/最大耗时；包含模拟与特战队员的快照、索引、动画事件，排除共享 3D 层、通用特效、实际绘图、电脑购买和存档。支持 `--kind=marauder` 等兵种对照，以及 `--warmup=N --samples=N`。这些毫秒数不能换算成实际画面 FPS。
- `spatial_perf.gd` 只计时完整 `sim.step()`，默认运行 `rifle_100`、`rifle_300`、`rifle_600`、`medic_600`、`sentry_600`、`march_600` 六场；`--scenario=名称` 只选一场。医疗场景有 20% 医疗兵和缺血友军；回盾场景有 20% 哨兵与不朽者，使用原护盾上限和初始缺盾。默认预热 60 步、采样 120 步，可用 `--warmup=N --samples=N` 调整。输出平均/P95/最大耗时、`tick % 10` 分组均值和实际移动/攻击/治疗统计，最终状态 SHA-256 在计时外计算。高血量维持了持续拥堵压力，不代表正常对局的平均负载。
- `area_perf.gd` 固定 600 单位，默认依次测 1、8、32 个已生效的持续范围技能；用 `--areas=1`、`--areas=8` 或 `--areas=32` 选一组，默认预热 20 次、采样 80 次，也支持 `--warmup=N --samples=N`。它只计时 `Area.advance()`，包含空间建桶、候选排序、精确判定和真实伤害入队；排除单位生成、输入恢复、结果摘要、完整模拟步、生命结算与渲染。报告每次调用的平均/P95/最大耗时、命中与伤害统计及 SHA-256，不能把服务耗时下降直接当作整局模拟提升。
- `sim_equivalence.gd` 在两个版本上运行同一脚本，比较六场逐步累计的 SHA-256，并检查公开技能状态与组件状态一致；支持 `--scenario=名称 --ticks=N`。它是版本间对照工具，不在一键检查中自动比较历史版本。

做性能前后对比时，两份工程使用同一基准脚本、引擎版本和采样参数，串行运行，先核对行为统计与状态摘要，再比较耗时。性能基准的最终摘要不能代替 `sim_equivalence.gd` 的逐步对照；具体数据与适用范围见 [性能记录](PERFORMANCE.md)。

## 修改兵种数值后

1. 改 `data/units.json`，或改 Excel 后运行 `python tools/import_units.py`（见 README 第十三节）。
2. 运行 `python tools/unit_table.py` 重新生成 [兵种数值总表](UNIT_TABLE.md)。
3. 运行一键检查。平衡调整可能让克制测试失败：先判断是否属于预期变化，再更新测试预期，不要直接删除测试。
4. 价格变化后检查 `races.json` 的默认阵容是否仍买得起（`test_sim` 会打印 WARN）。

## 构建

```powershell
./tools/build.ps1 -Godot 'C:/Tools/Godot/Godot_v4.7.2-stable_win64_console.exe'
./tools/build.ps1 -Godot '...' -SkipAndroid
```

脚本导入资源、运行 `test_sim.gd`，再生成 Windows EXE、ZIP 和 Android 调试 APK；`-OutputDirectory` 可指定输出目录。打包前建议先跑一键检查。也可以直接导出：

```bash
godot --headless --path . --export-release 'Windows Desktop' build/windows/FightParty.exe
godot --headless --path . --export-debug Android build/FightParty-android-test.apk
godot --headless --path . --export-debug 'Android Cloud Test' build/FightParty-cloud-test.apk
```

导出预设：`Windows Desktop`；`Android`（包名 `org.pickher.fightparty`）；`Android Cloud Test`（包名 `org.pickher.fightparty.cloudtest`，显示名 FightParty Test，可与原包并存）。当前两个 Android 预设均为 versionName 0.13.19 / versionCode 66。签名 keystore 只保存在本机或云端编辑器设置中，绝不提交；同包名升级必须使用同一签名。产物放在已忽略的 `build/` 目录。

最近一次实际构建并发布的测试 APK 是 0.7.4（versionCode 24），之后的源码改动没有重新打包；手机上的安装包不会随源码更新。

## 字体与许可

`assets/NotoSansSC.ttf` 是 Noto Sans SC 变量字体 wght=500 的静态子集，覆盖 scripts、data、tests 中出现的文字与基本 ASCII。新增界面中文后，下载 Google Fonts 的原始 `NotoSansSC[wght].ttf`，在装有 fonttools 的环境运行：

```bash
python tools/subset_font.py /path/to/NotoSansSC-original.ttf
```

字体来源 https://github.com/google/fonts/tree/main/ofl/notosanssc ，许可证在 `assets/OFL.txt`；Godot MIT 声明在 `assets/GODOT-LICENSE.txt`（另见 https://godotengine.org/license/ ）。
