# 同化者 · 活体炮击与转化

用 Godot 4.6 打开 [mother.tscn](mother.tscn)，按 F6 从同化之母开始。也可以打开 [showcase.tscn](showcase.tscn) 从验尸官开始。独立预览包解压后，导入根目录的 `project.godot`，按 F5。首次加载会导入五个同化者模型和两名远征军士兵。

**按 F 进入联动预览**，按 **1** 看验尸官绕至母体正后方，母体在 5.50 秒开始张口，6.00 秒完成交付。此时验尸官松爪，母体合口并开始转化。按 **2** 看母体后撤、连射、受击、补弹和出舱同时进行。再次按 F 回到验尸官。演示读取兵种配置，预设战斗事件与落点。实战仍使用战术棋子，演示不产生伤害或单位。

## 同化之母

| 按键 | 动作 | 核对时刻 |
| --- | --- | --- |
| 1、2 | 巡视、前进 | 七眼扫视，底缘起波。淤泥向后、两侧、正前方分别用 0.4、0.8、1.2 秒铺开，离开后保留 15 秒。 |
| 3、4 | 活体炮击、后撤射击 | 背口在发射当帧张开并扣弹，后坐后回弹。每 1.5 秒一发，弹速 24 格/秒。预定落点固定，爆鼠触地即爆，冲击环半径 0.6 格。 |
| 5 | 弹仓孵化 | 从 7 只开始，侧囊收紧，10 秒时补足 8 只并暂停。 |
| 6 | 空仓、外部装填、警戒 | 地面爆鼠接触后用 0.3 秒进入侧囊。后续警戒使眼冠张开、停止外部装填，安全持续 1 秒后解除。 |
| 7 | 轻型转化 | 以突击部队示范三种轻型输入共用的 5 秒配方。验尸官从正后方将遗体送入，成品从前方出舱。 |
| 8 | 重型转化 | 爆破手 7 秒完成。演示出口堵塞，直到 8.16 秒出现侧前方空位才破膜落地。堵塞时长仅为本例设定。 |
| 9、0 | 受击、死亡 | 受击时腹仓继续加工。死亡时库存清空，已发射的炮弹继续飞行。死亡后 0.32 秒母体爆开，七眼飞散，地面留下半径 3.36 格的淤泥。 |

## 单位动作

| 单位 | 数字键按顺序选择 | 观察点 |
| --- | --- | --- |
| 验尸官 B | 悬停、巡飞、勾取、负重、卸载、受击、坠落 | 蝇翼独立扑动。勾取约 0.91 秒触及护甲，1.80 秒拉到腹下，2.13 秒四爪承重。负重时加快扑翼，遗体的头、双臂和小腿随惯性垂摆。 |
| 同化之母 V4 | 见上表 | 背口、眼冠、步态、腹仓和弹仓分别采样。 |
| 爆鼠 | 蓄液、奔行、收拢、滚动、受击、爆裂 | 收拢时先屈足再藏头，滚动每圈 0.84 秒。爆裂时囊体增压、碎甲飞散，泥面留下荧光液滴。 |
| 同化突击部队 | 痉挛、跛行、连射、受击、倒地 | 异化右臂单手托住远征军原型长枪，分别在 0.46、0.60、0.74 秒开火。 |
| 同化爆破手 | 蛰伏、重踏、交替炮击、受击、倒地 | 保留残破甲壳与银色炮身，复用远征军护臂部件。左右炮在 0.58、1.06 秒先后击发，躯干向支撑腿转移重心。 |

- 点击单位或按 **Q / E** 切换。点击动作、按数字键或左右方向键选动作。每个单位会按顺序循环演示。
- 空格暂停，拖动进度条任意定位，`[` 和 `]` 前后移动 1/24 秒。**L** 循环当前动作，**S** 切换 0.4 倍慢放。
- 鼠标左键拖动旋转，滚轮缩放，**T** 切换俯视，**H** 隐藏界面，**R** 复位视角并重播当前动作。

## 验尸官搬运

按 **3** 勾取，再按 **S** 慢放。突击兵沿用阵亡末帧的仰卧姿势。舌钩先提起腰带，胸背弯曲、头后仰，肩肘和膝盖随离地高度展开，手腕和靴子最后离地。舌头收回时四肢先落在后方，再向前回摆。按 **4** 看负重飞行，按 **5** 看松爪落地。按 **F** 查看交付，母体后口承接重量时双臂向内收，避免穿过口缘。

[遗体姿势驱动](../../../scripts/visuals/assimilator_cargo.gd) 使用远征军突击兵的骨架。以阵亡末帧为基准，按当前时间和腰部离地高度计算关节旋转，手腕、脚踝分别滞后于肘和膝。联动交接两侧共用同一套收臂姿势。单独打开验尸官 GLB 只能看到它自身的动作，需在 Godot 中查看双模型配合。

## 资源与接口

五个单位的 GLB 位于 `assets/models/assimilator_*/`，对应文件后缀依次为 `coroner`、`mother`、`blastrat`、`converted_assault`、`converted_demolisher`。各自的 Godot 驱动位于 `scripts/visuals/assimilator_*.gd`。朝向为局部 +Z，+Y 向上。模型内含原地动作、PBR 材质和发光贴图。场景位移、翼膜透明、搬运道具、炮弹轨迹、枪炮焰及飞溅由 Godot 驱动。

预览演员调用 `setup()` 一次后，可按 `CLIPS` 和 `LENGTHS` 传入 `sample(clip, seconds)`。蠕行、奔行和滚动预览可包含多个周期。验尸官的 `Hook` 是舌钩定位点，`FrontL/R`、`RearL/R` 是承重爪，另保留两条短口须。联动脚本 [relay.gd](relay.gd) 按接触时刻切换同一模型的显示权，倒放也使用相同时间轴。

母体 GLB 的 15 段动画包括 `idle`、`move`、`retreat`、`fire`、`hatch`、`settle`、`load`、`empty`、`alert`、`receive`、`convert`、`convert_heavy`、`emerge`、`hit` 和 `death`。五个定位点 `Intake`、`Vent`、`Flank`、`Outlet` 和 `Crown` 分别跟随后仓、背口、侧囊、前出口和眼冠。

- [母体驱动](../../../scripts/visuals/assimilator_mother.gd) 在 `setup()` 后使用 `pose(Pose)`，按相对静息姿势的偏移量叠加形态键和定位点。时间单位为秒，负的事件年龄表示尚未发生。移动相位跟随实际行程，后撤时保持面朝前方。
- [演示事件](mother_study.gd) 以每格 0.55 个模型单位换算。每次开火取发射当帧的背口位置，传给独立的 `mother_shell.gd`。正式接入时应使用 `attack` 与 `area_impact` 的时刻和固定落点。孵化和外部装填分别对应 `brood_hatched` 与 `brood_loaded`。
- `receive` 对应交付前的半秒，`convert` 和 `convert_heavy` 从交付时刻开始，首帧沿用张口姿势。血肉碎片直接烘焙在 `death` 中。Godot 用 `mother_eyes.gd` 将眼部表面替换为七颗完整眼球，`mother_spill.gd` 复用蚀泥兽泥面材质表现飞溅和泥泡。战斗在死亡当步铺泥，持续 30 秒。预览只播放前几秒。
- `mother_factory.gd` 接收加工用时、轻重类型、出舱事件年龄、局部目标位置及后仓位置。只有收到 `assimilation_complete` 后才传入非负出舱年龄，单独达到 `conversion_ready_tick` 时保持等待。爆破手原稿只有空降动作，演示基于其末帧调整关节生成仰躺姿势。

## 在完整仓库中重建

原稿由各自的 `.gdignore` 隔离。三个生物模型使用 Python 3 与 NumPy，通过 `assimilation_glb.py` 烘焙形态键和定位点。两个转化步兵的生成器另外需要 SciPy，读取远征军爆破手原稿及突击部队的 `carbine.glb`。请保留各 GLB 的导入配置以维持关键帧与零权重轨道。

```sh
python3 tools/art/build_assimilator_coroner.py
python3 tools/art/build_assimilator_mother.py
python3 tools/art/build_assimilator_blastrat.py
python3 tools/art/build_assimilator_converted.py
godot --headless --import
godot --headless --script res://tests/assimilation_visual_check.gd
godot --headless --script res://tests/mother_animation_check.gd
godot --headless --script res://tests/blastrat_visual_check.gd
```

中文界面使用项目 Noto Sans SC 和本目录的 Noto Sans CJK SC 缺字子集，授权见 `assets/OFL.txt`。
