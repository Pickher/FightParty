# 远征军 · 突击部队

用 Godot 4.6 打开独立预览包的 project.godot，首次导入结束后按 F5。完整项目中可打开 `res://tools/art/assault/showcase.tscn` 按 F6。两个入口都只播放模型，不启动战斗。

[战场空运](RAPID_DEPLOYMENT.md)可在 `rapid_deployment.tscn` 查看加速离场、返回制动和快速投放。

[低空投放与战车挂载](AIRLIFT.md)使用单独的 `airlift.tscn` 场景，原有尾舱进出动作仍保留在本场景中。

[吊挂战车坠毁](SLUNG_CRASH.md)在 `slung_crash.tscn` 独立展示运输机失速后的两种坠毁动画，分别为机械臂先后脱扣导致战车翻覆，以及战车空中爆炸。

[破阵战车](BREAKER.md)在 `breaker.tscn` 展示双仓轮射、飞弹仓特写、战场俯视、行进转向与地面摧毁。

## 查看动作

| 按键 | 动作 |
| --- | --- |
| 1、2、3 | 持枪待命、小步跑进、负伤跛行 |
| 4 | 枪口连射 |
| 5、6、7 | 冲击倒地、燃烧挣扎、毒蚀倒地 |
| 8、9 | 小队逐人登机、着陆逐人出舱 |
| 左右方向键、空格 | 切换动作、暂停或继续 |
| [ 和 ] | 暂停并按 1/24 秒前后查看 |
| 拖动、滚轮、T | 旋转、缩放、切换俯视 |
| L、S、R | 循环当前动作、切换慢放、复位视角并重播 |

## 表现接口

- `expedition_assault` 复用步兵绘制入口。普通和受伤步态按实际位移播放，每周期分别走 1.26 和 0.99 格。只读取队员的 `injured`，不在表现层重新判断血量。开火时枪口节点带火光和短促后坐，战场继续使用已有的无曳光设置。
- 死亡事件未标注时使用冲击倒地。命中来源可以提供 `death_style`。结算依次处理伤害，仅将真正使生命降至零的那次命中的标记写入死亡事件。纵火狂徒火区使用 `burn`。为后续毒液来源预留 `corrode`，也可直接由死亡事件提供该标记。
- `RifleVisual.take_corroded(id)` 在 2.6 秒后移交遗体的位置、朝向、队伍和编号，首次取走后再次调用返回空字典。未移交时末帧保持不透明，重置战场时清理。预览自动切换到下一章不会改变游戏中的保留逻辑。
- `expedition_transport` 的战场模型按[兵种配置](../../../data/forces/远征军/防卫运输机/unit.json)缩放。[运输机显示层](../../../scripts/visuals/assault/transport_layer.gd)使用 `setup(0)` 和 `sample_battle()`，根据空运阶段与进度播放起降、投放和接应，机腹炮口跟随射击事件。接应时突击队员依次从跳板登机。投放时舱门保持关闭，突击队员和爆破手从机腹下落并屈膝缓冲。独立演示调用 `sample_passage(seconds)` 可连贯播放登机、升降和出舱动作。每名队员的高度基准对应 0.8 格，整帧宽度由图集的烘焙密度换算，透明边距不计入碰撞。
- [boarding.gd](../../../scripts/visuals/assault/boarding.gd) 的 `setup()` 创建运输机及三名乘员，`sample(true, seconds)` 登机，`sample(false, seconds)` 出舱。局部 +Z 指向机头。机体倍率 4，按原队员站高 1.90 米换算，停机收梯时长约 7.61 米、翼展 5.90 米。降低门槛、抬高尾舱内部后，通道净宽约 1.02 米，灯下净高约 1.94 米，跳板水平跨度约 1.43 米。三段循环 `board`、`exit` 和 `cabin` 接在地面跑步上，跟随实际路径同步脚步。登机时前一人完全进入舱内，下一人才开始跑向跳板。出舱时待前一人双脚落地并让开入口，下一人才出发。独立演示保留三名队员。实战按空运技能提供的舱单显示，血条上方的分段横条表示舱位占用。GLB 只保存骨骼动作，舱门、坡道、粒子和腐蚀材质由 Godot 叠加。

## 在完整项目中重建

保留原始人物模型与独立的卡宾枪。使用 Python 3、NumPy 和 SciPy，先导出骨骼和动作，导入后在有图形上下文的 Godot 中烘焙。运输机使用远征军模型动画分支 c923ea3 的绑定资产。

```sh
python3 tools/art/build_expedition_assault.py
godot --headless --import
godot --script res://tools/art/bake_expedition_assault.gd
godot --headless --import
```

只改火焰时可将烘焙命令换成 `godot --script res://tools/art/bake_expedition_assault.gd -- burn`。完整项目的下列检查只读取单位配置、美术资源和表现事件。

```sh
godot --headless --script res://tests/expedition_assault_visual_smoke.gd
godot --headless --script res://tests/assault_scale_check.gd
godot --headless --script res://tests/assault_boarding_check.gd
godot --headless --script res://tests/rapid_deployment_check.gd
godot --headless --script res://tests/assault_presentation_check.gd
godot --headless --script res://tests/test_visual_events.gd
```
