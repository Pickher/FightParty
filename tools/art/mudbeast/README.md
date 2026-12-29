# 同化者 · 蚀泥兽

Godot 4.6 独立动作预览。在完整项目中打开 [showcase.tscn](showcase.tscn) 按 F6，独立包中打开根目录的 `project.godot` 按 F5。预览只加载一只蚀泥兽、灯光和地面，不启动对局。

| 按键 | 动作 | 观察点 |
| --- | --- | --- |
| 1 | 蛰伏 · 2.4 秒 | 体腔缓慢起伏，两侧黄绿色囊体错开鼓起，外沿贴地。 |
| 2 | 蠕行 · 每周期 1.4 秒 | 前缘先伸出，收缩波沿腹面传到后缘，身体由低长变为短厚。顺播放三步，按 L 可检查连续循环。 |
| 3 | 铺泥 · 2.4 秒 | 约 0.76 秒囊体收紧抬高，约 1.1 秒俯压，泥从底缘挤出，飞滴沿弧线落地。 |
| 4 | 受击 · 0.8 秒 | 约 0.13 秒迎击侧内陷，随后反向回弹，余震逐渐减弱。 |
| 5 | 消融 · 2 秒 | 囊体短暂亮起，重心偏向一侧，身体塌陷，余气从泥面冒出。 |

鼠标拖动旋转，滚轮缩放，**T** 切换近景和战场俯角。空格暂停，左右方向键切动作，`[` 和 `]` 每次前后移动 1/24 秒。点击动作名可选段，拖进度条可定位。**L** 循环当前动作，**S** 切换 0.4 倍慢放，**H** 隐藏界面，**R** 复位视角并重播。

## 美术与规则边界

原稿没有独立四肢，沿用它的轮廓、脉络、结节和三张 2K 贴图。将黄绿色双囊一端作为前方，转为局部 +Z，+Y 向上。动画模型使用 27 个形态键，16 个连续姿势负责蠕行，其余形态控制鼓胀、受力和消融。一个周期前进 1.10 个模型单位，预览地面每格对应一个周期。战场模型按 2 × 2 格显示，碰撞半径 1 格。

GLB 内含原地形变与五段动画。预览脚本按绝对时间取样，演示位移、囊体亮度、地面泥迹、飞溅和气泡。[战场表现层](../../../scripts/visuals/mudbeast_layer.gd)按实际行程推进步态，移除预览的前进位移与示意泥滩。铺泥俯压对齐出手时刻，消融期间的地表由[战斗规则](../../../data/forces/同化者/蚀泥兽/DESIGN.md)决定。

镜头移开时释放模型，只保留单位的步末位置、累计行程和最后移动方向。静止攻击沿用最后朝向，消融时读取阵亡快照。可用 `godot --headless --script res://tests/mudbeast_layer_check.gd` 检查暂停时移出再返回、离屏转弯、阵亡以及姿态清理。

## 在完整项目中重建

保留 `data/forces/同化者/蚀泥兽/source/model_source.glb`。重建只需 Python 3 和 NumPy，普通播放无需重建。导入时保留形态权重归零轨道，避免切换动作时残留上一段的姿势。

```sh
python3 tools/art/build_assimilator_mudbeast.py
godot --headless --import
godot --headless --script res://tests/mudbeast_visual_check.gd
```

运行模型在 `assets/models/assimilator_mudbeast/`。取样和特效见 `scripts/visuals/mudbeast.gd`、`mudbeast_skin.gdshader`、`mudbeast_pool.gdshader`。预览字体使用项目的 Noto Sans SC，`glyphs.otf` 为 Noto Sans CJK SC 缺字子集，授权见 `assets/OFL.txt`。
