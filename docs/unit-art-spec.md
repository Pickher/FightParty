# 陆战队员美术规范 v5 · 八方向预渲染

陆战队员（`rifle`）使用[红白装甲枪兵](../assets/models/rifle/rifle.glb)。Hyper3D 输出的静态 GLB 有 8,000 个三角面，内嵌三张 2048 × 2048 贴图，分别提供基础颜色、法线和金属度与粗糙度。战场使用[八方向动画图集](../assets/units/rifle/preview.png)，招募界面使用[单独渲染的头像](../assets/ui/recruits/rifle.png)。

## 模型与视角

`assets/units/rifle/source/special_ops.blend` 为可编辑 Blender 4.3 模型源文件。
源文件时间轴包含 idle（1 起）、move（31 起）、fire（61 起）、death（91 起）的可编辑变换关键帧，24 FPS。
构建时在副本里[分离步枪和护臂](../tools/art/special_ops_rifle.py)，保留 GLB 的材质与贴图。使用[两段式逆向运动学](../tools/art/special_ops_motion.py)让双手跟随握把和护木，髋、膝和脚踝配合迈步。枪口焰、火星和抛壳由[枪口特效脚本](../tools/art/special_ops_fx.py)随步枪渲染，无需在战场上实例化骨架和粒子。
相机为约 49° 斜俯视正交投影，八方向通过旋转模型分别渲染，能看见前后遮挡及不同侧面的体积。
换模型时需要重新检查分件边界、`special_ops_motion.py` 的关节坐标和枪管方向，以及 `build_special_ops_3d.py` 中的蒙皮权重。

## 实际显示与图集

当前框架在独立 SubViewport/Node2D 中绘制战场，设计画布 1440×900；默认窗口 1152×720。
陆战队员逻辑体积为 0.8×0.8 格，角色和死亡表现随相机缩放。

- PNG RGBA 图集每帧 **192×192**，包含翻滚和枪口闪光所需透明留白。
- 锚点 **(96,114.5)** 是地面脚底投影，角色随该锚点定位。死亡共享此坐标，不逐帧裁边。
- 整帧参考尺寸 **66×66** 画布像素（大部分为透明留白），站立角色主体约 20–25 像素。战场中整帧为主体宽高较大值的三倍（当前为 2.4 格），按镜头换算成像素；UI 图标独立设定尺寸。
- X 为时间帧，Y 为方向，顺时针 E、SE、S、SW、W、NW、N、NE。
- 阵营由现有绿/橙圈及血条区分；不修改逻辑位置、攻击范围或单位数据。
- 内部 ID 和资源路径继续使用 rifle，当前中文名称为“陆战队员”。

| 动画 | 帧数 | FPS | 循环 | 表现 |
| --- | --- | --- | --- | --- |
| idle | 6 | 6 | 是 | 持枪警戒、头盔扫视、重心轻移 |
| move | 8 | 12 | 是 | 交替蹬地、屈膝收腿，持枪随步伐轻摆 |
| fire | 8 | 24 | 是 | 转肩抵枪、双臂后坐、连续枪焰与抛壳 |
| death | 16 | 16 | 否 | 受击击飞，枪脱手翻转，背甲落地后回弹 |

`rifle_visual.gd` 仅观察现有单位和事件。单次开火显示 0.66 秒。持续锁定同一目标时，按攻速、轮后间隔与 0.10 秒射击时长衔接下一轮，新事件沿用当前循环。移动立即切回跑动。死亡约 1.4 秒移除，沿可识别来弹方向击飞，参考帧尺寸 66 时位移 32 像素，实际位移和阴影按当前帧尺寸同比例缩放；缺少来源时向后击飞。现有事件缺少完整致死来源，不区分子弹/炮弹强度，未实现火烧、酸液和重物死亡。

## 重建与检查

在项目根目录运行。构建脚本会由 GLB 重新生成并覆盖 `special_ops.blend`，手动调整过的动作请先另存。打包需要 Python 和 Pillow，渲染招募头像需要 Blender 的 Python 环境能导入 Pillow。

1. `blender -b -t 4 --python-exit-code 1 -P tools/art/build_special_ops_3d.py -- render`
2. `python tools/art/pack_special_ops.py`
3. `blender -b -t 4 -P tools/art/build_special_ops_3d.py -- preview` 可渲染正面、背面与另一侧的模型大图（model-preview.png、model-back.png、model-side.png）。

4. `blender -b -t 4 --python-exit-code 1 -P tools/art/render_recruit_models.py -- rifle`
5. `python tools/art/pack_recruit_thumbnails.py`

渲染会重写 `work/rifle-frames/` 中的 304 帧。打包程序验证帧尺寸和透明边界，并生成方向图与[动作预览](../assets/units/rifle/animations.gif)。`source/.gdignore` 使 Godot 跳过 Blender 工程。可用 `godot --headless --path . --script res://tests/test_visual_events.gd` 检查事件播放逻辑。

# 大和舰：实时三维动画

战场加载 `assets/models/battlecruiser/battlecruiser.glb`。原模型沿 +X 为舰首，中间炮膛和两侧上下两对炮口都以模型本地坐标定位。舰体姿态、推进器和爆炸由 `scripts/visuals/battlecruiser_actor.gd` 驱动。`battlecruiser_layer.gd` 接收已有战斗事件，控制显示时机并从相应炮口投射光束。

| 动作 | 战场表现 |
| --- | --- |
| 普通攻击 | 左右舷交替开火，对地用下排，对空用上排。单次攻击触发炮焰、短光束与轻微后坐。 |
| 大和炮 | 中央炮口按实际引导进度聚能；目标丢失即熄灭。发射事件触发橙白光束、扩散光环、命中闪光和整舰后坐。 |
| 被毁 | 舰体倾覆，连爆沿舰身推进，保留原贴图的前、中、后三段向外翻滚，约 1.9 秒后清理。 |
| 转向 | 舰体按移动或瞄准方向沿较短圆弧转向，转弯时侧倾并增强外侧尾焰，转正后回稳。 |

沿用医疗机的共享 3D 视口、相机投影和暂停时钟。可见区最多同时显示 24 艘完整三维大和舰和 8 组残骸；超出的在场单位沿用已有二维标记。动作在 Godot 表现层驱动，可编辑的实现位于上述脚本。GLB 本身保留上传时的网格和材质。

[四组动作预览](media/battlecruiser-actions.gif)
