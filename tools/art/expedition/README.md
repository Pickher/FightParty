# 远征军初版六单位动作预览

本目录保存初版 32 段动作，供独立回看和选取。初版炮位、武器与技能可能与当前战场不同。模型和重建结果均在本目录的 `models/` 中，游戏导出时排除 `tools/`。

在 Godot 4.6.3 中打开 [showcase.tscn](showcase.tscn) 并按 F6，或从仓库根目录运行以下命令。预览场景独立于战斗，按空格暂停，拖动鼠标旋转相机，滚轮缩放。数字 1–6 切换单位，左右方向键切换动作，L 循环，S 慢放，F 显示或隐藏特效，R 重置视角和动作进度。

```sh
godot --headless --import
godot --path . res://tools/art/expedition/showcase.tscn
```

## 动作表

所有单位都有 `idle`、`move` 和 `death`，移动为原地循环。下表的键名供美术工具和预览使用。爆破手依据现有的震荡榴弹、机体过载设计，其他五款的武器和技能按模型结构拟定，供确认。下表不定义兵种、技能或战斗数值。

| 键名 | 单位 | 其他动作 | 特效挂点 |
| --- | --- | --- | --- |
| demolisher | 爆破手 | `overload` 背部过载、`fire_r` 和 `fire_l` 分别抬臂发射 | Reactor、MuzzleR、MuzzleL |
| medic | 阵地医疗兵 | `heal` 左手托住右手治疗器，定点引导 | Muzzle、Reactor |
| tank | 破阵战车 | `turn` 四组履带差速转向、`fire` 两组四孔发射巢依次发射 | Muzzle0–7、ExhaustL/R、Blast |
| pyro | 纵火狂徒 | `turn` 转把压弯、`fire` 边斗单管扫射 | Muzzle0、ExhaustL/R、Blast |
| transport | 防卫运输机 | `turn` 侧倾、`fire` 腹炮点射、`land` 垂直起降 | Muzzle、Core、EngineL/R |
| star | 远征之星 | `turn` 侧倾、`fire` 六炮塔轮射、`lance` 双艏展开主炮蓄能 | Muzzle0L–2L、Muzzle0R–2R、Lance、Core、EngineL/R |

[模型播放器](expedition_actor.gd)挂到 3D 场景后调用 `setup(key)`，通过 `sample(动作名, 归一化进度, 启用特效)` 驱动。模型采用 Y 向上、+Z 朝前，保留源文件比例。骨骼、动作和材质在 GLB 内，弹道、火焰、治疗束、尾焰以及爆炸由 [Godot 特效脚本](expedition_effects.gd) 在局部空间绘制。预览中的弹道终点和速度仅为镜头展示。战场接入时应使用实际攻击事件、投射物和目标位置。

## 重建与校验

需要 Python 3、NumPy、SciPy。原稿和独立发光贴图位于 `data/forces/远征军/<单位>/source/`。脚本依赖当前网格的拓扑、姿势和坐标，替换原稿后需重新检查分区、蒙皮、关节与挂点。执行下列命令仅更新本目录中的预览模型，原稿保持不变。可在第一条命令后附上一个或多个键名，只生成指定模型。

```sh
python3 tools/art/expedition/build.py
godot --headless --import
godot --headless --script res://tests/expedition_motion_smoke.gd
```

最后一条命令独立采样六款模型，检查片段、骨架、循环衔接和挂点，不加载战斗场景。需要离线出片时，在预览命令后追加 `-- out=/absolute/path/to/frames fps=24`。目录中每帧保存一张 JPEG。录像模式缩短待机展示，地面单位连续播放三次行进，攻击和技能放慢至约 0.78 倍，方便观察动作。
