# 大战场性能与蟑螂显示

镜头内能看见的蟑螂都可以使用 3D 模型。完全埋地时隐藏甲壳，只有 3D 显示不可用时才用二维土纹兜底。敌方侦测、阵营公开和镜头裁剪保持原样。

## 300 对 300 的优化对照

本轮基线为 `cloud/roach_unlimited` 的 `f03aa51`，下表列出首轮对照。云端 Linux 使用 Godot 4.6.3，双方各购买 100 组特战队员，首波各 300 人，保留建筑和正常生命值。种子 42，首波 1 秒，波次间隔 45 秒。双方在第 515 步交战，第 600 步还有 592 名士兵和 2 座建筑。

| 指标 | 修改前 | 优化后 |
| --- | ---: | ---: |
| 行军期平均每步，第 221 至 300 步 | 148.95 ms | 114.02 ms |
| 交战期平均每步，第 521 至 600 步 | 338.05 ms | 142.43 ms |
| 交战期每步 P95 | 535.10 ms | 193.72 ms |
| 主场景交战平均帧率 | 0.91 FPS | 1.83 FPS |
| 主场景推进 80 步耗时 | 32.93 秒 | 16.42 秒 |
| 主场景帧间隔 P95 | 1,629.60 ms | 708.36 ms |

模拟计时只覆盖 `sim.step()`。交战期平均耗时下降约 58%，仍高于 20 Hz 模拟的 50 ms 预算。窗口测试使用 X11 和 llvmpipe 软件渲染，1152 × 720，镜头跟随战斗，每格 24 像素。先用纯模拟跑完 500 步，再由主场景按正常时间推进，禁用 AI 加购。两版均从第 521 步采到第 601 步，记录 30 个绘制帧间隔。结果反映这台云端机器上的同场景差异，样本较短，实际设备应单独测量。

复测时行军平均每步 89.21 ms，交战平均每步 158.41 ms，交战 P95 为 219.11 ms。两次优化版的交战平均耗时比本轮基线低 53% 至 58%。窗口复测两次分别为 1.34 和 1.62 FPS，同样 80 步分别用了 22.36 和 18.57 秒。首轮测试脚本替换主场景脚本时未释放旧播放器，退出时两版都有警告。最终脚本已修正，最后一次复测没有对象泄漏警告。

### 本轮减少了哪些计算

- [地面碰撞](../scripts/units/ground_contact.gd)让同一起点的前进、侧滑和多角度绕行共享候选及接触计算。扩大范围、更换忽略对象或移动任何碰撞体后重新收集。只问路径是否畅通的探测遇阻即停，实际移动仍按最近碰撞时间和稳定编号决胜。
- [战斗决策](../scripts/battle_sim.gd)每步按阵营记录占用范围，同一区域共享搜索环中的非空桶。不同射手分别检查自己的射程、威胁、侦测和武器。近邻分离先排除没有接触的单位，再查标签和通行规则。同队单位共用行军路径点，每个单位独立记录进度。
- 600 步的单位、事件、弹丸、伤害和绕行等累计摘要前后一致。另跑六个混编场景各 300 步，六组摘要也逐一相同。九组规则测试共 1,010 项，6 个失败均在原版复现，涉及五个辅助单位的索敌边界和一项隐形空军碰撞预期。

### 蟑螂地下移动

静止时土纹保持原方向，敌人移动不会触发跟随。地下移动按实际位移转弯，出土过程和第一个地面姿态保留最后朝向，之后恢复向目标转身。镜头移出会释放模型，仍有视野时保留地下朝向。失去侦测或单位死亡后清除记录。

| 每格屏幕像素 | 固定石子 | 移动飞石 | 飞石更新频率 |
| --- | ---: | ---: | ---: |
| 16 及以上 | 44 | 8 | 12 Hz |
| 8 至不足 16 | 16 | 3 | 6 Hz |
| 不足 8 | 8 | 0 | 0 Hz |

[土纹脚本](../scripts/visuals/roach_soil.gd)复用同一批实例和预计算的飞石轨迹，按个体错开刷新。每秒采样 60 帧时，96 只移动蟑螂在近、中、远景分别每帧有 18 至 21、8 至 12、0 只更新飞石，静止时均为 0。限频只作用于移动飞石，整体位置仍跟随画面插值，挖掘与出土保持原动画。另在游戏窗口同屏放置 48 只蟑螂，三档缩放下每只地下移动单位实际显示的石子总数分别为 52、19、8。

### 复测命令

将同一份 [模拟测试](../tests/low_tier_perf.gd) 和 [窗口测试](../tests/low_tier_live.gd) 放到两个版本的 `tests/` 下，在导入资源后分别串行执行。窗口测试会确认开局设置，以下 Linux 命令使用临时用户目录。

```bash
godot --headless --path . --script res://tests/low_tier_perf.gd
XDG_DATA_HOME="$(mktemp -d)" godot --audio-driver Dummy --path . --script res://tests/low_tier_live.gd
godot --headless --path . --script res://tests/sim_equivalence.gd
```

## 早期分段测量

在云端 Linux、Godot 4.6.3 无窗口模式下，用 `1cc3f15` 的规则跑了一场压力测试。双方各买 100 组特战队员，保留正常生命和建筑，种子 42，首波 1 秒，波次间隔 45 秒。第 515 步公开阵营。以下取第 521 至 600 步，场上有 592 至 600 名特战队员。用临时计时点分段测量 [BattleSim.step](../scripts/battle_sim.gd)，不含绘图。

| 每个模拟步 | 平均耗时 | 占比 |
| --- | ---: | ---: |
| 单位决策、技能、移动意图及空中接触等 | 217.5 ms | 47.3% |
| 地面接触、推挤和绕行 | 202.6 ms | 44.1% |
| 其余阶段合计 | 39.5 ms | 8.6% |
| 全步 | 459.6 ms | 100% |

20 Hz 模拟每步只有 50 ms。[主循环](../scripts/main.gd)在同一画面帧内追赶积压的模拟步，交战时容易连续卡住。上述是云端单次压力样本，绝对耗时会随硬件和负载变化。第一项覆盖整个决策循环，还要单独测寻敌、分离、技能各占多少。单独减少绘制面数无法消除模拟超时。

## 早期实验中取消模型上限的代价

给 [SwarmLayer.sync](../scripts/visuals/swarm_layer.gd) 输入 96 只镜头内的蟑螂，双方各 48 只。每组预热 20 次、计时 120 次，轮换顺序跑三轮，取三轮中位数的中位数。表中是每次更新的耗时，排除了初次建模、战斗模拟、二维兜底绘制和 GPU 渲染。

| 96 只的状态 | 原来只处理 32 套模型 | 仅取消上限，处理 96 套 | 静态土纹复用，处理 96 套 |
| --- | ---: | ---: | ---: |
| 地面待机 | 1.39 ms | 4.27 ms | 4.19 ms |
| 完全埋地 | 3.41 ms | 9.77 ms | 1.00 ms |

地面待机两列 96 套模型的微小差别属于波动。完全埋地时，44 块留在地面的石子已经静止，飞石和尘土都已消失。[土纹脚本](../scripts/visuals/roach_soil.gd)复用稳定状态，只更新整体位置和朝向。对照改动前后 372 个采样点，碎石和尘土的实例数据、可见数量、深度参数和节点变换一致。

另做了一次纯行走实验，按每秒 60 次显示更新推进，每次移动 0.045 格。96 只全部更新姿态耗时 4.33 ms，按 ID 错开，每次只更新三分之一的姿态耗时 2.41 ms。两者每次都更新全部位置。此实验未合入，仍要验证转身、攻击、死亡和出入土的观感。

## 其他大型战场的做法与落地顺序

1. **先减少挤在一起时的重复查询。** 《Beyond All Reason》使用的 Recoil 引擎在[邻域查询](https://github.com/beyond-all-reason/RecoilEngine/blob/5dc5e16a47d750e2602aa0d01e4f17a9fedf3c79/rts/Sim/Misc/QuadField.cpp#L726-L754)中只遍历相交网格，复用候选容器，按查询编号去重，用距离平方过滤。本轮已在[地面碰撞](../scripts/units/ground_contact.gd)中复用同一单位连续试探时的候选集，并验证推挤、绕行和同距目标选择。
2. **按画面占用切换细节。** 《全面战争》的[模型格式](https://github.com/donkeyProgramming/TheAssetEditor/blob/8774db596ece81aa0abc786c5adb98371ab23ac8/Shared/GameFiles/RigidModel/LodHeader/RmvLodHeader.cs#L3-L14)有距离和画质字段。开源工具 The Asset Editor 作者对[《全面战争：战锤 3》原版单位的统计](https://github.com/donkeyProgramming/TheAssetEditor/blob/8774db596ece81aa0abc786c5adb98371ab23ac8/Editors/Kitbashing/KitbasherEditor/Services/SceneSaving/GeometrySaveSettings.cs#L119-L160)给出的五档三角形保留比例中位数为 100%、65%、31%、10.5%、2.7%。这是社区对资产的统计，不能据此推断引擎的实际帧率或动画调度。本项目使用正交相机，宜按屏幕像素大小切档。蟑螂在这次导入后已有 8,000 和 4,406 三角形两档，仍要在实机检查切换效果。远景可以进一步简化网格并错开六条腿的姿态计算，近景和关键动作保留完整更新。参考 [Godot 网格 LOD](https://docs.godotengine.org/en/4.6/tutorials/3d/mesh_lod.html)。
3. **把能复用的工作分批做。** Recoil 会[短暂保留可复用路径](https://github.com/beyond-all-reason/RecoilEngine/blob/5dc5e16a47d750e2602aa0d01e4f17a9fedf3c79/rts/Sim/Path/QTPFS/PathManager.cpp#L1654-L1657)并[后台批量处理寻路](https://github.com/beyond-all-reason/RecoilEngine/blob/5dc5e16a47d750e2602aa0d01e4f17a9fedf3c79/rts/Sim/Path/QTPFS/PathManager.cpp#L1163-L1169)。《0 A.D.》[限制同步阶段一次处理的寻路请求](https://github.com/0ad/0ad/blob/master/source/simulation2/components/CCmpPathfinder.cpp#L81-L89)，剩余工作在模拟回合间并行完成，[在确定的时点收集结果](https://github.com/0ad/0ad/blob/master/source/simulation2/components/CCmpPathfinder.cpp#L797-L838)。本项目可先测试同队同方向的粗路线复用，个体近身碰撞仍逐步结算。若引入后台计算，应使用只读快照并按固定顺序提交结果。
4. **只有绘制调用确实偏高时再合批。** 重复的碎石、微粒可按战场分区使用 [Godot MultiMesh](https://docs.godotengine.org/en/4.6/tutorials/performance/using_multimesh.html)。同一批实例一起裁剪，分区能减少屏外开销。独立骨骼动作还需要额外的姿态方案。

## 复查显示和战斗规则

在已导入资源的工程根目录执行以下命令。第一项用真实战场画布覆盖第 33 只、96 只、侦测得失、阵营隐藏、镜头进出和 3D 不可用时的兜底显示。

```bash
godot --headless --path . --script res://tests/roach_overflow_smoke.gd
godot --headless --path . --script res://tests/acid_spines_smoke.gd
godot --headless --path . --script res://tests/swarm_layer_smoke.gd
godot --headless --path . --script res://tests/swarm_animation_smoke.gd
godot --headless --path . --script res://tests/test_sim.gd -- --only=_burrow_movement,_detector_roster
```
