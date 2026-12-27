# 远征军低空投放与战车挂载

用 Godot 4.6 打开独立预览包的 `project.godot`，首次导入后按 F5。完整仓库可打开 `res://tools/art/assault/airlift.tscn` 按 F6。场景只播放动画，不启动对局或派遣单位。

| 按键 | 动作 |
| --- | --- |
| 1 | 运输机平飞，逐人投下 3 名突击队员 |
| 2 | 同一高度投下 2 名爆破手 |
| 3 | 并排查看两套着地缓冲，速度为正常的 35% |
| 4 | 运输机下降，四个挂爪伸出、锁紧，带车升空 |
| 5 | 观察挂载后的直飞和转弯 |
| 空格、左右方向键、[ 和 ] | 暂停、切换章节、逐帧查看 |
| 拖动、滚轮、T、R | 旋转镜头、缩放、俯视、复位重播 |
| L、S | 循环当前章节、额外慢放 |

原先的跳板动作保存在 `showcase.tscn`。打开这个场景按 F6，再按 8 或 9 可以单独查看登机和下机。

## 后续对接

- `scripts/visuals/assault/air_drop.gd` 的根节点放在落点。用 `setup(角色脚本, 扬尘倍率)` 创建乘员。新兵种的脚本继承 Node3D，实现 `setup()` 与 `pose_drop(t)`，模型以米为单位，+X 朝前，+Y 向上。落地面在局部 y = 0。
- `sample(t, height, velocity, heading)` 中 t 为相对触地的秒数，height 为离机高度，velocity 为离机时的水平速度，heading 为从 +X 朝 +Z 转过的弧度。由 `fall_time(height)` 计算提前量。t 小于 0 时沿抛物线移动，触地后根节点停住，身体通过髋、膝和肩部动作消化冲击。机身保持封闭，材质只显示已离开机腹的部分。近景分解可传入第五个参数 false 关闭遮挡。
- 预览使用 3.4 米高度、2.48 米/秒平飞速度。投放人数与间隔仅用于展示。突击队员的 `air_drop` 和爆破手的 `drop` 均在第 0.8 秒首次触地。两种模型的动作可独立取样。
- `scripts/visuals/assault/airlift.gd` 以机腹为原点，局部 +Z 指向机头。普通飞行调用 `setup()` 和 `fly(frame, t)`。外挂机调用 `setup(true)`，用 `pickup(t)` 查看挂接，再通过 `carry(frame, t)` 输入飞行变换。框架可直接使用 `cargo_rack.gd` 的 `sample(extension, lock)` 控制挂架。
- 运输机与战车分别使用原始模型派生的绑定资产。运输机保持原比例，战车预览车长 4 米，锁定后车底相对机腹低 3.08 米。四个机械爪收紧后随飞机刚性转动。战车在锁紧前保持接地。

## 重建与检查

在完整仓库的根目录使用 Python 3、NumPy、SciPy 和 Godot 4.6。预览包已经包含生成好的模型，直接打开即可。

```sh
python3 tools/art/build_expedition_assault.py
python3 tools/art/build_expedition_demolisher.py
python3 tools/art/build_expedition_breaker.py
godot --headless --import
godot --headless --script res://tests/airlift_visual_check.gd
godot --headless --script res://tests/assault_boarding_check.gd
```
