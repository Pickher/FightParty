# 同化者 · 收运与转化

在 Godot 4.6 中打开 [showcase.tscn](showcase.tscn) 按 F6。独立预览包可直接打开根目录的 `project.godot` 按 F5。首次加载需要导入五份动画模型和一份远征军士兵模型。

**按 F 进入联动预览。** 按 1 看验尸官将阵亡士兵交给同化之母，按 2 看爆鼠从背口弹出、落地滚动和爆裂。再次按 F 回到验尸官。动画时长、位移和特效只用于美术演示，未新增战斗、收尸、转化或伤害判定。

## 单位动作

| 单位 | 数字键按顺序选择 | 观察点 |
| --- | --- | --- |
| 验尸官 B | 悬停、巡飞、勾取、负重、卸载、受击、坠落 | 蝇翼独立扑动。勾取约 0.91 秒触及护甲，1.80 秒拉到腹下，2.13 秒四爪承重。负重时加快扑翼，尾部后摆。 |
| 同化之母 V4 | 巡视、蠕行、转化、孵化、受击、崩解 | 从后侧看转化仓牵引士兵，侧囊依次发亮，同化突击部队扶枪走出。孵化时背口在 1.20 秒弹射爆鼠，2.09 秒落地。 |
| 爆鼠 | 蓄液、奔行、收拢、滚动、受击、爆裂 | 收拢时先屈足再藏头，滚动每圈 0.84 秒。爆裂时囊体增压、碎甲飞散，泥面留下荧光液滴。 |
| 同化突击部队 | 痉挛、跛行、连射、受击、倒地 | 异化右臂单手托住远征军原型长枪，分别在 0.46、0.60、0.74 秒开火。 |
| 同化爆破手 | 蛰伏、重踏、交替炮击、受击、倒地 | 保留残破甲壳与银色炮身，复用远征军护臂部件。左右炮在 0.58、1.06 秒先后击发，躯干向支撑腿转移重心。 |

- 点击单位或按 **Q / E** 切换。点击动作、按数字键或左右方向键选动作。每个单位会按顺序循环演示。
- 空格暂停，拖动进度条任意定位，`[` 和 `]` 前后移动 1/24 秒。**L** 循环当前动作，**S** 切换 0.4 倍慢放。
- 鼠标左键拖动旋转，滚轮缩放，**T** 切换俯视，**H** 隐藏界面，**R** 复位视角并重播当前动作。

## 资源与接口

五个单位的 GLB 位于 `assets/models/assimilator_*/`，对应文件后缀依次为 `coroner`、`mother`、`blastrat`、`converted_assault`、`converted_demolisher`。各自的 Godot 驱动位于 `scripts/visuals/assimilator_*.gd`。朝向为局部 +Z，+Y 向上。模型内含原地动作、PBR 材质和发光贴图。场景位移、翼膜透明、搬运道具、孵化轨迹、枪炮焰及飞溅由 Godot 驱动。

调用 `setup()` 一次后，可按 `CLIPS` 和 `LENGTHS` 传入 `sample(clip, seconds)`。蠕行、奔行和滚动预览可包含多个周期。验尸官的 `Hook` 是舌钩定位点，`FrontL/R`、`RearL/R` 是承重爪，另保留两条短口须。母体的 `Intake`、`Vent` 和 `Crown` 跟随仓口、背口和眼冠。联动脚本 [relay.gd](relay.gd) 按接触时刻切换同一模型的显示权，倒放也使用相同时间轴。

## 在完整仓库中重建

原稿由各自的 `.gdignore` 隔离。三个生物模型使用 Python 3 与 NumPy，通过 `assimilation_glb.py` 烘焙形态键和定位点。两个转化步兵的生成器另外需要 SciPy，读取远征军爆破手原稿及突击部队的 `carbine.glb`。请保留各 GLB 的导入配置以维持关键帧与零权重轨道。

```sh
python3 tools/art/build_assimilator_coroner.py
python3 tools/art/build_assimilator_mother.py
python3 tools/art/build_assimilator_blastrat.py
python3 tools/art/build_assimilator_converted.py
godot --headless --import
godot --headless --script res://tests/assimilation_visual_check.gd
godot --headless --script res://tests/blastrat_visual_check.gd
```

中文界面使用项目 Noto Sans SC 和本目录的 Noto Sans CJK SC 缺字子集，授权见 `assets/OFL.txt`。
