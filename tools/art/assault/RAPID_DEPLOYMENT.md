# 防卫运输机 · 战场空运

用 Godot 4.6 打开独立预览包中的 `project.godot`，等待模型导入后按 F5。在完整工程中打开 `res://tools/art/assault/rapid_deployment.tscn` 按 F6。预览只播放美术动作。

| 按键 | 镜头 |
| --- | --- |
| 1 | 正常速度。满载起飞，跨场后从左向右飞入，压右侧机翼转弯，依次投下两名爆破手、两名突击队员。 |
| 2 | 机腹吊挂破阵战车。离场和进场以 0.4 倍速播放，镜头间的空场缩短至 0.8 秒。仅用于查看负重姿态，未开放派遣。 |
| 3 | 正常速度的俯视镜头。从右向左飞入，再向画面上方转弯。 |
| 空格、[ 和 ] | 暂停或继续、前后逐帧查看 |
| 左右方向键、L、S | 切换镜头、循环当前段、额外慢放 |
| 左键拖动、滚轮、T、R | 旋转、缩放、切换俯视、复位重播 |

预览的地面移动、跨场计时条和章节提示仅用于说明时序。单独查看挂爪锁定、投放和着地缓冲，可运行同目录的 `airlift.tscn`。原跳板出舱动作保留在 `showcase.tscn` 第 9 段。

单看三段进场慢放，可在预览工程根目录运行以下命令。

```sh
godot res://tools/art/assault/rapid_deployment.tscn -- approach
```

## 接入方式

- `scripts/visuals/assault/transport_layer.gd` 使用现有空运阶段和插值进度。飞离用时 0.8 秒，在画外停留 2.5 秒，进场用时 0.8 秒，投放间隔 0.45 秒。预览从防卫运输机的 `unit.json` 读取这些时间。
- `deployment.gd` 保留从画面上沿离场的动作。返回时从己方后方进入，先直飞，再沿弧线减速转入投放航线。机头始终沿轨迹切线，镜头缩放只影响进场直线段长度。模型、舱位和血条共用显示位置。跨场时移除可见机体，返回时按当前进度恢复。
- `boarding.gd` 驱动喷口、挂架和机腹投放。战场空运只在接人时使用后舱跳板。投放时让乘员在机腹下显露，落地后屈膝缓冲，随后交回地面单位显示。人员动作演示使用固定编组与错开的落点，战场上的落点由技能决定。

在预览工程中可独立检查动画。

```sh
godot --headless --import
godot --headless --script res://tests/rapid_deployment_check.gd
godot --headless --script res://tests/airlift_visual_check.gd
godot --headless --script res://tests/assault_boarding_check.gd
```
