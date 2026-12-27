# 单位 3D 模型

每个单位使用一个子目录，目录名与单位 ID 一致。远征军突击部队使用 `expedition_assault`，旧版陆战队员使用 `rifle`。

远征军突击部队的 [Dot 原稿](../../data/forces/远征军/突击部队/source/model_source.glb)保存在势力目录，`.gdignore` 跳过原稿导入。[绑定模型](expedition_assault/expedition_assault.glb)包含步枪、待机、小跑、跛行、开火、冲击倒地、燃烧挣扎、毒蚀倒地和进出舱动作。战场按每名队员的 ID 独立播放[八方向图集](../units/expedition_assault/manifest.json)，每帧 192 × 192，脚底锚点 (96, 114.5)。

[防卫运输机](expedition_transport/expedition_transport.glb)在实战中通过[运输机显示层](../../scripts/visuals/assault/transport_layer.gd)读取飞行阶段、机头方向与舱单。突击队员逐个通过[后舱跳板](../../scripts/visuals/assault/boarding.gd)，其他乘员使用对应兵种的战场棋子。战场中的队员图集与独立预览中的三维乘员采用同一比例，1.90 米对应 0.8 格。[预览与检查](../../tools/art/assault/README.md)可独立运行。

在仓库根目录依次执行以下命令可重建枪械、绑定模型和图集。Python 需要 NumPy、SciPy，烘焙图集需要图形环境。

```sh
python3 tools/art/build_dot_carbine.py
python3 tools/art/build_expedition_assault.py
godot --headless --import
godot --script res://tools/art/bake_expedition_assault.gd
godot --headless --import
godot --headless --script res://tests/expedition_assault_visual_smoke.gd
```

陆战队员的[枪兵源模型](rifle/rifle.glb)采用红白装甲和金色面罩。战场播放由[带骨骼的 Blender 工程](../units/rifle/source/special_ops.blend)渲染的[八方向动画](../units/rifle/preview.png)。修改模型后，按[美术规范](../../docs/unit-art-spec.md)重建动画图集和招募头像。

当前医疗机使用 [medivac.glb](medivac/medivac.glb)，包含 6,056 个三角面和一张内嵌 JPEG 贴图。

恶火沿用上传的 [原始模型与贴图](hellbat/hellbat.glb)。战场加载[分件模型](hellbat/hellion_rig.glb)，按行驶距离转动车轮，车顶喷火器单独追踪目标，沿已有攻击波喷火。[四组动作预览](../../docs/media/hellion-actions.gif)

收到死亡事件后，后部油罐先爆燃，随后车头、座舱、后舱、炮塔和四个车轮分开抛出。零件落地后停留片刻，再一起淡出。车身的三个断块取自[同一车壳](hellbat/hellion_wreck.glb)，只在解体时使用。[被毁动画特写](../../docs/media/hellion-destruction.gif)

若替换同一造型的源网格，可用 Python 3、NumPy 和 Pillow 运行 `python tools/art/build_hellion_rig.py` 重建分件和断面贴图。车轴、炮塔底座及喷口位置按本次上传的模型标定，造型变化时需重新定位。

优先保存 `.glb` 文件。模型依赖外置贴图时，将贴图放在同一子目录，保留模型引用的相对路径。可用简短的说明记录模型来源、比例、正面方向和动画名称，方便其他开发者接入。

提交并推送到 `cloud/test` 后，云端对话可以同步该分支，再从 `assets/models/<单位 ID>/` 读取模型。

当前大和舰模型为 [battlecruiser.glb](battlecruiser/battlecruiser.glb)，四组实时三维动作及预览见 [美术规范](../../docs/unit-art-spec.md#大和舰实时三维动画)。

雷神的[战场模型](thor/thor_rig.glb)沿用上传的[普通形态机体](thor/thor.glb)和[火箭弹头形态的四根炮管](thor/thor_rocket.glb)。双腿、脚掌、臂炮和背炮各有转轴。两个源文件均为白模，战场模型用钢蓝色装甲、深色机械和金属亮面区分部件。

普通形态对空、对地都由左右臂炮交替开火，四门背炮保持收起。火箭弹头形态对地仍用臂炮，对空则从肩上四个炮孔依次发射火箭。可见飞行用时为原弹道的三分之二，炮口点火与出膛同步，爆炸仍对准实际命中的时刻和位置。命中时火花向外迸开，烟团随火花一起散去，整段爆炸持续约 0.24 秒。[火箭齐射追击移动空军 · 原速预览](../../docs/media/thor-rocket-intercept.gif)

两种形态都按实际行程交替迈步。切换对空武器时，四门炮在同一副机体上展开或收回，历时 0.5 秒。被毁时，武器和腿甲从当时的姿态脱落，落地停留后淡出。[两种形态的战场动作](../../docs/media/thor-actions.gif) · [三视角切换特写](../../docs/media/thor-switch.gif)

在项目根目录运行 `python tools/art/build_thor_rig.py` 可用两份源模型重建雷神分件、转轴和内嵌材质。脚本需要 Python 3、NumPy 和 SciPy，转轴按这两份模型标定。

劫掠者（`marauder`）使用上传的[原始模型](marauder/marauder.glb)生成[战场分件](marauder/marauder_rig.glb)。两条腿按行程迈步，原地转向时换脚支撑。震荡榴弹每次从另一只手的炮口出膛。被毁时从背部反应堆起爆，随后机身、双臂和腿甲散开。[劫掠者四组动作](../../docs/media/marauder-actions.gif)

恶蝠的[原始机甲](hellbat_mech/hellbat_mech.glb)与恶火的[战车模型](hellbat/hellion_rig.glb)各自保留。机甲用双腿行走、转向，向前喷火时两面盾向胸前收拢，背部喷口横扫扇面。被毁时背部燃料罐先爆燃，机体随后解体。变形时机身压低、腿轮收折，最终拼成游戏中的恶火战车。[恶蝠四组动作](../../docs/media/hellbat-mech-actions.gif) · [机甲变战车的三个视角](../../docs/media/hellbat-to-hellion.gif)

在 Godot 中打开[机甲动作预览](../../scenes/art/mech_actions.tscn)，按 F6 可选择单位、动作和观察角度。劫掠者和恶蝠均已接入战场。动作预览中的恶火（`hellbat`）演示变形时，车轮、车壳和炮塔逐步展开为恶蝠（`hellbat_mech`），直接招募的恶蝠也使用同一套机甲动作。[战车展开为恶蝠的动画](../../docs/media/hellion-to-hellbat.gif) · [恶蝠动画脚本](../../scripts/visuals/hellbat_actor.gd)

可在项目根目录分别运行 `python tools/art/build_marauder_rig.py` 和 `python tools/art/build_hellbat_mech_rig.py`，从上传的模型重建两个单位的分件和材质。两个脚本都使用 Python 3、NumPy 和 SciPy。

坦克（`mortar`）的[机动形态](mortar/mortar.glb)和[架起形态](mortar/mortar_siege.glb)均来自上传的白模。[战场模型](mortar/mortar_rig.glb)统一了两份模型的朝向，沙黄色装甲、深色履带和钢色炮节在两种形态中沿用同一套材质。

行驶时左右履带随车身位移和转向运动，炮塔可以独立瞄准。机动双炮轮流开火，开火的那根炮管后坐。架起后改用中央攻城炮，命中时火星迸出，扬尘向实际溅射范围扩散。两种形态被毁时都从当前姿势解体，残件落地后消失。[坦克移动、开火与被毁](../../docs/media/tank-actions.gif)

架起时，两侧装甲舱门先滑开，滑座从车腹推出折叠撑臂。四组履带的内端随曲柄向内收，外端向四角摆开，支撑脚翻平落地。随后炮口护盖向两边翻开，中央炮架抬升，长炮管从导轨之间伸出。两份上传模型里的零件组成同一副车体，架起和收回时都可以一直追踪同一块装甲。[斜前、顶视和低前视同步预览](../../docs/media/tank-deployment.gif)

动画读取战斗已有的 `siege_state` 及结束时刻。完整架起用时 1.5 秒，收回用时 1 秒。架起中途失去目标时，各个关节从当时的位置沿原路径收回。

镜头附近双方合用 16 个完整坦克模型名额。超出名额的坦克使用同一模型预渲染的八方向图集，按当前架设进度显示机动、展开和架起姿态。修改模型、涂装或部署动作后，在项目根目录运行 `godot --path . --script res://tools/art/bake_tank_atlas.gd` 重新生成图集。[战场图集](../units/mortar/battle_atlas.png)

在 Godot 中打开[坦克动作预览](../../scenes/art/tank_actions.tscn)，按 F6 可原速或半速播放，也可暂停后切换观察角度。在项目根目录运行 `python tools/art/build_tank_rig.py`，可从两份源模型重建分件、转轴、炮口和履带路径。脚本使用 Python 3、NumPy 和 SciPy。

## 招募肖像

部队配置和格阵商店共用[招募肖像](../ui/recruits/)。[四族肖像总览](../../docs/media/recruit-roster.jpg)包含 60 个招募位。人族 17 张、虫族 16 张、神族 16 张由[渲染脚本](../../tools/art/render_recruit_models.py)从兵模取景。腐族 11 张沿用原有造型。详情使用 256 × 256 的透明 PNG，宽度不超过 64 像素的按钮读取共用缩略图集。图像文件名取自单位的 `portrait` 字段，缺省时使用单位 ID，例如 `ghost` 使用 `agent.png`。

维京战机取变形骨架的飞行姿态，维京机甲保留地面姿态。高阶圣堂武士的白模在渲染时按部位[分配材质](../../tools/art/recruit_portraits/high_templar.py)。先知的能量球、铁鸦的镜头和毒爆虫的毒囊等[局部发光](../../tools/art/recruit_portraits/scan_finishes.py)仅用于肖像。背景、边框和选中效果由[界面绘制脚本](../../scripts/recruit_portrait.gd)叠加。

在项目根目录使用 Blender 4.3 或更新版本，并在 Blender 的 Python 环境里安装 Pillow、NumPy 和 SciPy。以下命令重建本次更新的 27 张肖像和共用图集。

```sh
blender -b -t 2 --python-exit-code 1 -P tools/art/render_recruit_models.py -- \
  raven herc widow_mine viking \
  adept high_templar archon observer oracle void_ray mothership \
  zergling baneling roach hydralisk ravager piercer tunneler mutalisk \
  infestor ultralisk brood_lord scourge corruptor queen viper overseer
python tools/art/pack_recruit_thumbnails.py
```

单独更新时，将 `--` 后的列表换成所需的单位 ID。删除 `--` 和列表可重建全部 49 张模型肖像。每次更换肖像后都需要重新运行上面的图集打包命令。

## 维京机甲和维京战机

地面机甲 `viking_assault` 和空中战机 `viking` 在战场上共用[可变形模型](viking/viking_rig.glb)。[上传的机甲白模](viking/viking_assault.glb)由 41 个网格部件构成。行走时两条腿交替承重。两臂的格林炮按实际开火事件左右交替发射，转管加速、炮组后坐。变形成战机时，双腿折入机腹，后掠翼展开，机鼻向前伸出。地面和空中被毁都会从当时的姿态解体。[行走、开火与被毁](../../docs/media/viking-actions.gif) · [机甲变形特写](../../docs/media/viking-transform.gif)

招募空中战机时，每架新出场的维京先起步 0.30 秒，接着用 1.20 秒展开升空，左右挂架按已有的对空导弹事件开火。招募地面机甲时，单位保持地面形态。可在 Godot 中打开[维京动作预览](../../scenes/art/viking_actions.tscn)，按 F6 查看两个形态的动作、起飞和反向降落。

在项目根目录运行 `python tools/art/build_viking_rig.py` 可从白模重建可动分件、关节、炮口和涂装。招募界面的[机甲肖像](../ui/recruits/viking_assault.png)沿用[招募用分件](viking/viking_assault_rig.glb)，可用 `python tools/art/build_viking_assault_rig.py` 和上节的肖像渲染脚本重建。

## 星灵源模型

以下八份源模型由用户提供，按 `data/units.json` 中的单位 ID 保存，供后续战场模型、动画与特效接入使用。

- 狂热者（`vanguard`）：[vanguard.glb](vanguard/vanguard.glb)，来自 `先锋3d模型.glb`，未包含纹理图片，无外置文件依赖。
- 哨兵（`sentry`）：[sentry.glb](sentry/sentry.glb)，来自 `哨兵模型.glb`，未包含纹理图片，无外置文件依赖。
- 不朽者（`immortal`）：[immortal.glb](immortal/immortal.glb)，来自 `不朽者模型.glb`，未包含纹理图片，无外置文件依赖。
- 巨像（`colossus`）：[colossus.glb](colossus/colossus.glb)，来自 `巨像模型.glb`，未包含纹理图片，无外置文件依赖。
- 航母（`carrier`）：[carrier.glb](carrier/carrier.glb)，来自 `航母模型.glb`，未包含纹理图片，无外置文件依赖。
- 干扰者（`disruptor`）：[disruptor.glb](disruptor/disruptor.glb)，来自 `干扰者模型.glb`，未包含纹理图片，无外置文件依赖。
- 高阶圣堂武士（`high_templar`）：[high_templar.glb](high_templar/high_templar.glb)，来自 `高阶圣堂武士模型.glb`，未包含纹理图片，无外置文件依赖。
- 追猎者（`stalker`）：[stalker.glb](stalker/stalker.glb)，来自 `追猎者模型.glb`，未包含纹理图片，无外置文件依赖。

### 哨兵与干扰者的展示模型

[哨兵](sentry/sentry_display.glb)以机首为行进方向，蓝色灵能球位于抬高的后部。招募肖像采用横向构图，蓝球在左上，前甲和机首朝右略向下，下方的金色翼片向左延伸。运行 `blender -b --python-exit-code 1 -P tools/art/build_sentry_display.py` 可从上传的白模重建。

[干扰者](disruptor/disruptor_display.glb)的金铜悬甲围着一层透光护罩，罩内有一颗独立的太阳核心。Godot 将模型内嵌的 `SolarIdle-loop` 导入为循环动画 `SolarIdle`。日面翻动，橙色热流持续越过护罩边缘，战场暂停时一起定格。运行 `python tools/art/build_disruptor_display.py` 可重建模型与动画。[核心动态预览](../../docs/media/disruptor-solar-core.gif)

## 解放者

解放者（单位 ID 为 `liberator`）的[飞行形态源模型](liberator/liberator_flight.glb)对应架起前的状态，原文件为 `解放者3d模型.glb`。[架起形态源模型](liberator/liberator_deployed.glb)来自 `解放者_架起3d模型.glb`，内嵌一张贴图。

解放者沿用架起模型的红灰涂装。两侧翼根先向外摆，翼端喷口随后朝下转，喷流始终从同一喷口排出。机腹摇臂托住炮座下降，炮管沿导轨前伸并锁定。收架时先退炮，再收回动力舱和翼根。部署途中撤销会从当前关节角度接续。这些部件的运动顺序参考了《星际争霸 II》皇家卫队解放者的架收动作。[解放者分件模型](liberator/liberator_rig.glb) · [动作参考](https://github.com/Ziktofel/Archipelago-SC2-data/tree/master/Mods/ArchipelagoPlayer.SC2Mod/Base.SC2Assets/AP/Assets/Units/Terran/LiberatorMengsk)

同屏解放者超过三维模型显示上限时，战场依照同一部署进度从 62 个俯视姿态中取帧。两端使用独立图像，60 个中间姿态按行排列在折叠图集中。[架收图集](../units/liberator/fold.png)

飞行时，两侧挂架同时各发射一枚对空飞弹，在目标附近绽开短促的空爆火花。完全架起后，机腹炮以高速弹迹攻击地面目标，机身保持稳定，弹迹在命中处收束。架起和收回途中，两种武器都停止显示开火。

## 狂热者

狂热者用上传模型的金色装甲、蓝色肩甲和双灵能刃。招募和布阵使用同一套涂装。战场模型把肩、肘、腕、刀刃和双腿分开。移动时双腿交替着地，冲锋时压低身体并加大步幅。左右刀分别响应游戏的两次攻击事件。阵亡时收腿、熄刃，机体逐渐消散。[展示模型](vanguard/vanguard_display.glb) · [战场模型](vanguard/vanguard_rig.glb)

双刃连斩参考《星际争霸 II》狂热者的普通 `Attack` 动作。第一刀横切时，另一侧的肩肘向后带刀；重心留在前脚，第二刀借转身反向扫过目标，再收回双臂。[参考模型与原始动作](https://github.com/contacoonta/sgap-direct3d/blob/d9433ab893cfde9943abc5fe2949469980045adc/x00%20resources/Zealot/Zealot.m3)

## 追猎者

追猎者保留招募肖像的蓝紫装甲、中央透镜和四条折腿。行进和转身时，对角的两条腿交替迈步。驻足射击时四脚撑地，由炮座追踪目标，两侧的粒子炮轮流后坐、发射。闪烁时在原地留下收拢的光圈，并在实际落点显形。阵亡时核心迸出灵能，装甲和腿部从当时的姿态散开。[战场模型](stalker/stalker_rig.glb)

这两个单位超过同时显示的三维模型数量上限后，战场按同一朝向和动作改用由战场模型烘焙的八方向图集。每个方向包含待命、移动、攻击、技能和死亡。追猎者的腿部与炮座分层绘制，转移火力时可保留脚下的姿势。重新烘焙追猎者时，图集、炮口位置及炮座在各步态下的偏移会一并更新。

在仓库根目录可按以下顺序重建解放者、狂热者和追猎者的资源。最后两条命令需在有图形渲染器的环境中执行，用同一战场姿态生成布阵和模型数量达到上限时使用的小图。

```sh
python tools/art/build_liberator_rig.py
python tools/art/paint_protoss_units.py vanguard stalker
blender -b --python-exit-code 1 -P tools/art/render_recruit_models.py -- liberator vanguard
python tools/art/pack_recruit_thumbnails.py
godot --headless --editor --import
godot --rendering-method gl_compatibility --script res://tools/art/bake_liberator_vanguard.gd
godot --rendering-method gl_compatibility --script res://tools/art/bake_protoss_walkers.gd
```

## 飓风与女妖

[飓风源模型](cyclone/cyclone.glb)对应单位 `cyclone`，[女妖源模型](banshee/banshee.glb)对应单位 `banshee`。

飓风用四组短履带行驶，顶部发射架能独立追踪移动目标。对地速射使用细短弹迹，对空台风弹从另一排弹孔发射。两种动作都由对应武器的实际发射事件驱动。[战场分件](cyclone/cyclone_rig.glb) · [暴雪的飓风演示](https://news.blizzard.com/en-us/article/16654945/legacy-of-the-void-multiplayer-preview)

女妖的两个涵道各自带有可动叶轮。前飞时涵道前倾，减速时回正，转弯时机身压坡。左右火箭挂架按同一轮攻击的两次出手分别点火和后坐。[战场分件](banshee/banshee_rig.glb) · [暴雪的女妖工程图](https://news.blizzard.com/en-us/article/16280610/new-terran-tech-schematics)

从项目根目录运行以下命令可重建分件、战场图集及对应炮口坐标。烘焙时使用带图形渲染器的 Godot。

```sh
python tools/art/build_cyclone_rig.py
python tools/art/build_banshee_rig.py
godot --headless --editor --import
godot --rendering-method gl_compatibility --script res://tools/art/bake_cyclone_banshee.gd
```

## 巨像的双束热能射线

[巨像战场模型](colossus/colossus_display.glb)沿用上传模型的四足和前部两枚聚焦爪。`Attack` 片段驱动机身俯仰、聚焦爪偏转和镜口充能。左右镜口 `MuzzleL`、`MuzzleR` 随爪移动。运行 `python tools/art/paint_protoss_units.py colossus` 可从原始模型重建分件、动作和涂装。[巨像源模型](colossus/colossus.glb)

左右镜口同时充能。本轮攻击出手时，两束热能射线同帧射出，沿目标阵线从两端相向横扫，交叉后同时熄灭。按当前武器配置，扫过 4.5 格用时 0.75 秒。两束共用首道攻击波的视觉进度，伤害继续按原有两段攻击结算。[战场原速预览](../../docs/media/colossus-thermal-lance.gif)

## 幽灵（原特工）

[幽灵源模型](ghost/ghost.glb)来自 `特工3d模型.glb`，目录名对应现行单位 ID `ghost`。

幽灵沿用石墨灰作战服、浅灰护甲和发光目镜。战场模型把原本竖持的长枪改为双手持枪，行进时双脚在髋部下方交替落地，承重腿随重心前移自然伸展。狙击瞄准时压低身体、抬枪贴肩。部署界面保留静态俯视图，招募肖像沿用资源名 `agent`。[展示模型](ghost/ghost_display.glb) · [战场模型](ghost/ghost_rig.glb)

狙杀按游戏的两秒引导分为举枪、持枪瞄准和开枪。目标失效或施法中断时收枪。普通射击用短枪口焰，狙杀命中时从枪口划出一道短暂的蓝白弹迹。EMP 复用开枪姿势，青紫脉冲弹飞向施放时锁定的地点，并在原有范围内扩散成电环。动作分段参考《星际争霸 II》幽灵的施法配置，狙击的压低重心与持枪姿态参考其黑色行动皮肤。[狙杀与 EMP 的共用出手动作](https://github.com/SC2Mapster/SC2GameData/blob/6dd323aae4209a01f110719a00b4e8f7a88389bc/mods/liberty.sc2mod/base.sc2data/GameData/ActorData.xml#L14396-L14405) · [幽灵动作模型参考](https://github.com/nam-usth/defense-of-the-dominion/blob/a60bb53d2f54b85f84ccbaf0635a238c504739c8/assets/source/m3/Ghost_BlackOps.m3)

隐身过渡以一道光带扫过护甲，可见的隐形轮廓保留目镜和甲片边缘。敌方模型遵循战场侦测判定。同屏三维模型达到上限时使用同一模型烘焙的八方向动画，开火位置取自对应姿势的枪口。[战场图集](../units/ghost/battle_atlas.png) · [动作特写与战场原速预览](../../docs/media/ghost-actions.gif)

重绘贴图后，在仓库根目录运行以下命令可重建战场模型和二维动作。图集烘焙需要 Godot 图形渲染器。

```sh
python tools/art/build_ghost_rig.py
godot --headless --editor --import
godot --rendering-method gl_compatibility --script res://tools/art/bake_ghost.gd
```

## 巢虫领主（虫族）

[巢虫领主源模型](brood_lord/brood_lord.glb)对应单位 `brood_lord`，有 7,878 个三角面。模型内嵌三张 2048 × 2048 的 PNG 贴图，分别用于基础色、法线以及金属度与粗糙度。源文件为静态网格，动画由 Godot 在加载时驱动，单独打开 GLB 不会播放。[战场表现层](../../scripts/visuals/brood_lord_layer.gd)读取每次实际发射、命中和召唤事件。重新入镜时按库存快照恢复育囊，拦截或提前失去目标时撤下飞行中的巢虫。

[骨架脚本](../../scripts/visuals/brood_lord_rig.gd)为原网格绑定 28 根骨骼。两侧各有独立的翼根、翼面、骨刺、上下颚和四个育囊。相同位置的顶点共用权重，贴图接缝在屈伸时保持闭合。首个实例生成骨骼权重和甲壳断面，其余实例共用网格及绑定数据。部位坐标以这份 GLB 的局部空间为准，若更换模型，需重新校准关节和蒙皮范围。

[巢虫动画模型](broodling/broodling_rig.glb)从 `cloud/test` 的 `assets/models/broodling/broodling.glb` 制作，沿用原始 7,390 个三角面和 UV。工作模型宽 0.5 格，头部朝局部 +Z。18 根骨骼控制胸、头、四节尾刺、两侧弯钩、口器和分节前爪。待命、出囊、飞行与落地使用同一实例。多个实例共用网格和一张 1024 × 1024 贴图，单独驱动骨骼。原始贴图已带明暗，将其同时用于底色与部分自发光，保留明暗并接受环境光照。

如需重建，准备上述源文件，在项目根目录运行 `python tools/art/build_broodling_rig.py`。依赖 NumPy、SciPy 和 Pillow。构建脚本只写入 `broodling_rig.glb`。运行时由 [巢虫脚本](../../scripts/visuals/broodling_actor.gd) 驱动，不依赖构建工具。

- [巢虫领主](../../scripts/visuals/brood_lord_actor.gd)的 `setup(model, bounds, facing, seed_value, initially_full)` 将机体宽度归一化为 1，外层按 2.5 格等比缩放。角度用弧度，零朝地图右侧，正方向转向地图下方。用 `advance(dt, desired, distance, aim)` 驱动悬停、滑翔和转向，位移以体宽为单位。
- 默认带两只尾后巢虫。设置 `initially_full = false` 可从空位开始。所有空位按消耗顺序共用一次孵化计时。`hatching_side()` 返回正在孵化的一侧，空闲时返回 -1。`hatch_progress()` 给出本只的进度，`reserve_count()` 只计成熟且未发射的巢虫。
- 满储备接敌时，调用 `prepare(0, 0.15)` 和 `prepare(1, 0.30)` 安排前摇。由外部在第 0.15 秒和第 0.30 秒分别发射一次，尾后两只依次越过翼缘。第二只发出后才开始孵化。若第二次发射取消，调用 `cancel_preparation()` 保留未发出的巢虫并开始补位。
- 持续接敌时，每过 1.50 秒只有一只成熟。在孵化结束前可给当前侧调用 `prepare(side, remaining)`。成熟时立即发射，巢虫直接从育囊上方沿低弧线飞出。以上述起手为例，第 1.80、3.30、4.80 秒各发一只。若停火，当前进度保留，新巢虫成熟后再用 0.44 秒飘到尾后，下一只同时开始孵化。两只齐备后停止计时。
- 每次实际发射时在母体之外创建独立的[飞行节点](../../scripts/visuals/brood_lord_flight.gd)，传入 `fire_at(mode, offset, age, side, flight)`。返回真时，该节点接管同一只巢虫。将 `launch_pose(side)` 从母体局部变换至地图格坐标，调用 `flight.launch(start, goal, seconds, side)`。动画层不自行创建攻击事件。
- 用 `flight.sample(age, goal, hit)` 更新飞行和命中状态。命中前若目标死亡，立即调用 `flight.invalidate()`，该弹体不会再出现或生成落地效果。命中时保留目标接触点作为 `goal`，在随后 0.17 秒内调用 `flight.open_at(feet, after)`。同一只巢虫展开钩爪、转向并弹落到距目标 0.7 格的真实召唤坐标。展开后，原目标或领主死亡均不影响已落地的巢虫。
- 命中后经过 `Flight.OPEN_TIME`，将[巢虫](../../scripts/visuals/broodling_actor.gd)交由召唤单位驱动。`flight.larva.ground_pose(feet, heading, distance, bite_age, hurt_age, remaining)` 接收脚下位置、朝向、累计移动格数、相对撕咬接触的秒数、受击已过秒数（无事件传 `INF`）及剩余寿命。撕咬用负时间张颚，零时合颚并短暂前伸。索敌、移动、受击、存活 3.57 秒和每击 7 点基础伤害由对局规则决定，美术层只播放动作。
- [巢虫死亡动作](../../scripts/visuals/broodling_death.gd)接管原模型。普通击杀时按第二套 UV 中记录的各块中心抛出甲壳、头、尾和前爪。恶火或恶蝠对应的正伤害 `attack_hit` 与死亡发生在同一步时，播放灼烧、碳化、余烬消散。死亡事件未标记致命来源，混合伤害优先显示灼烧。收到 `expired` 后才收爪、卷尾、萎缩。超出视野或动画结束时回收，同屏最多保留 24 个死亡动作。
- `destroy()` 让领主失衡坠落，0.92 秒后触地解体并扬起尘土和孢子，`is_finished()` 为真即可回收。已投出的巢虫可继续独立播放。

导入资源后可运行 `godot --headless --script res://tests/brood_lord_animation_smoke.gd` 检查骨骼、储备、弹射、孵化、落地和解体。用 `godot --headless --script res://tests/brood_lord_layer_smoke.gd` 检查模型交接、拦截、目标失效及巢虫死亡事件分流。用 `godot --headless --script res://tests/broodling_animation_smoke.gd` 检查巢虫甲壳分块、移动、撕咬和三种死亡姿态。三项检查均使用手动时钟，不加载对局。

## 巢虫、潜伏者与眼虫（虫族）

[巢虫](broodling/broodling.glb)是巢虫领主发射的召唤单位，使用独立的单位 ID `broodling`。它有 7,390 个三角面，[眼虫](overseer/overseer.glb)有 7,980 个三角面。两者各内嵌一张自发光贴图。

[潜伏者](piercer/piercer.glb)使用项目中的单位 ID `piercer`，有 7,886 个三角面。模型内嵌三张贴图，分别用于基础色、法线以及金属度与粗糙度。

这三个源模型的贴图均为 2048 × 2048 的 PNG，均不依赖外置贴图。源模型不含骨骼和动画。

### 眼虫动画

[眼虫骨骼模型](overseer/overseer_rig.glb)保留原模型的 7,980 个三角面，使用 29 根骨骼和一张 1024 × 1024 贴图。运行 `python tools/art/build_overseer_rig.py` 可从原模型重新生成。第二套 UV 记录甲壳、前爪和触须碎片的旋转中心。

[虫族显示层](../../scripts/visuals/swarm_layer.gd)按兵种表中的宽度缩放整个眼虫，包含阵亡时的甲壳和喷溅。飞行与驻留时均使用同一个尺寸。[眼虫动作](../../scripts/visuals/overseer_actor.gd)根据航向侧倾，三条触须依次摆动。进入超距视界时向两侧展开眼囊、抬起前爪，恢复移动时收拢。动作进度读取侦测技能的状态和结束时间，重新进入镜头时接续原动作。

导入资源后，运行 `godot --headless --script res://tests/swarm_layer_smoke.gd` 可用手写画面快照检查模型尺寸、飞行、驻留、视野变化和阵亡回收。

### 潜伏者动画

[动画用模型](piercer/piercer_rig.glb)保留上传模型的 7,886 个三角面、UV 和不对称前爪。骨架含 21 根骨骼，基础色、法线、金属度与粗糙度共用三张 1024 × 1024 贴图。使用 NumPy、SciPy 和 Pillow 在项目根目录运行 `python tools/art/build_piercer_rig.py` 可重新生成。GLB 保存网格与绑定，动作由 Godot 实时计算。

- 在单独的 3D 场景中实例化[潜伏者](../../scripts/visuals/piercer_actor.gd)，调用一次 `setup(seed_value)`。一单位长度为一格，+Y 向上，朝向 0 指向地图右侧，正角度转向地图下方。脚下中心为锚点。原地待命时仍有呼吸、抬头和口器动作。
- `sample(time, heading, distance, moving, depth, shot_age, death_age, emerging)` 读取绝对时间（秒）、弧度朝向、累计移动格数、行走强度（0 至 1）和埋地进度。行走时用脚尖目标点反求五条步足的关节角度。埋地用 1.5 秒从 0 到 1，破土时设置 `emerging = true` 并在 0.75 秒内从 1 回到 0。
- 无攻击或死亡时对应参数用 `INF`。仅在完全埋地时，从发射前 0.25 秒开始传入 `shot_age`，发射瞬间为 0。死亡时固定当时的埋地进度并传入 `death_age`，地面与地下各有不同表现，2 秒后可回收。地表遮挡由[甲壳材质](../../scripts/visuals/piercer_shell.gdshader)完成，[土层节点](../../scripts/visuals/piercer_bed.gd)在首次埋地或死亡时创建。
- [地刺波](../../scripts/visuals/piercer_wave.gd)独立于施放者，局部 +X 对准直线方向。调用 `setup(length, speed, half_width, seed_value)` 后，用 `sample(age)` 播放。默认长度 9 格，速度每秒 18.5714 格，半宽 0.5 格。末段沉入地面并散去尘土后，在 `duration()` 回收。该节点不处理命中或伤害。
- [战场显示层](../../scripts/visuals/piercer_layer.gd)按行进距离驱动步足，按部署状态播放埋地与出土。主刺和副刺都是原始尺寸的 35%。同一条地刺波仅创建一次，按原有发射时间与方向推进，施放者死亡后仍可播完。显示地刺时隐藏对应的二维攻击线。
- 导入资源后可运行 `godot --headless --script res://tests/piercer_animation_smoke.gd` 和 `godot --headless --script res://tests/piercer_layer_smoke.gd`。检查使用手动时钟，不启动战斗。核对每根尖刺的实际缩放时，请在支持 OpenGL 的环境下去掉 `--headless`。

## 蟑螂、破坏者、腐化者、感染虫与飞蛇（虫族）

[蟑螂](roach/roach.glb)、[破坏者](ravager/ravager.glb)、[腐化者](corruptor/corruptor.glb)、[感染虫](infestor/infestor.glb)和[飞蛇](viper/viper.glb)均为静态 PBR 源模型，每个模型有 8,000 个三角面，内嵌三张 2048 × 2048 的 PNG 贴图。基础色和法线各用一张，粗糙度和金属度共用一张。模型不含骨骼或动画。

感染虫的正面与其余四个模型相反，统一朝向时需要绕 Y 轴旋转 180°。腐化者与飞蛇各有一部分网格与主体分离，绑定骨骼时需检查这些部件是否跟随主体运动。

## 刺蛇（虫族）

[刺蛇源模型](hydralisk/hydralisk.glb)对应单位 `hydralisk`，有 8,096 个三角面。模型内嵌三张 2048 × 2048 的 PNG 贴图，分别用于基础色、法线以及金属度与粗糙度。源模型不含骨骼和动画。

### 蟑螂与刺蛇动画

[蟑螂绑定模型](roach/roach_rig.glb)含 18 根骨骼和 8,000 个三角面，[刺蛇绑定模型](hydralisk/hydralisk_rig.glb)含 19 根骨骼和 8,096 个三角面。每个模型保留源网格的贴图坐标，内嵌三张 1024 × 1024 贴图。安装 NumPy、SciPy 和 Pillow 后，在项目根目录运行 `python tools/art/build_roach_rig.py` 和 `python tools/art/build_hydralisk_rig.py` 可重新绑定。动作由 Godot 实时计算。

- [蟑螂](../../scripts/visuals/roach_actor.gd)和[刺蛇](../../scripts/visuals/hydralisk_actor.gd)调用一次 `setup(seed_value)`，再用 `sample(time, heading, distance, moving, attack_age, death_age, turn, burrow, elevation)` 设置姿态。原点为脚下地面，朝向 0 指向 +X，正角度转向 +Z。时间以秒计，朝向用弧度，累计移动距离以格计。行走强度和仰射幅度均为 0 到 1，转弯强度为 −1 到 1。
- [战场显示层](../../scripts/visuals/swarm_layer.gd)用位移驱动蟑螂的交替步态和刺蛇的六节尾波。未攻击或未死亡时，对应的时间参数为 `INF`。攻击前摇使用负值，蟑螂从 −0.22 秒撑起前身，刺蛇从 −0.15 秒展开颈甲。发射时刻为 0，按此刻的 `muzzle()` 位置生成[酸液或骨针](../../scripts/visuals/spine_shot.gd)。弹体跟随游戏的目标和命中时间，被拦截或丢失目标时不播放飞溅。
- 蟑螂的埋地与出土各用 0.8 秒。[战场显示层](../../scripts/visuals/swarm_layer.gd)根据 `burrow_phase`、`burrow_until_tick` 和 `burrow_duration_ticks` 计算当前深度，回到镜头内或重新被侦测时直接恢复对应姿态。[土层节点](../../scripts/visuals/roach_soil.gd)随地下移动更新位置，敌方失去侦测时连同模型一起隐藏。只提供 `burrowed` 的旧显示快照仍可按默认时长播放。
- 蟑螂的甲壳和步足按第二套 UV 中的分片数据飞散，1.32 秒后回收。刺蛇在死亡后 0.41 秒倒地，收卷长尾，1.46 秒后回收。
- 导入资源后运行 `godot --headless --script res://tests/acid_spines_smoke.gd`，用手工设置的姿态和事件检查骨架、埋地、弹道和回收，无需启动战斗。

## 单位表面贴图

飓风、女妖、幽灵、巨像、狂热者与追猎者各使用三张 1024 × 1024 纹理。底色与发光图使用 sRGB，表面参数图的绿色、蓝色通道分别存储线性粗糙度和金属度。纹理内嵌在展示或战场 GLB 中，狂热者的两份模型共用同一套图像。装甲分色与灯光位置按上传模型的外形绘制。[六个兵种的涂装对照](../../docs/media/unit-surface-paint.jpg) · [《星际争霸 II》兵种配色参考](https://github.com/MatthewMarinets/ap_sc2_icons/tree/main/icons/blizzard)

从仓库根目录执行以下命令可重绘六套贴图。Python 烘焙脚本用到 NumPy、SciPy、Pillow，并以 xatlas 0.0.11 为原先只有色板的部件展开 UV。Godot 战场动作图集的重建命令见相应兵种章节。

```sh
python tools/art/build_cyclone_rig.py
python tools/art/build_banshee_rig.py
python tools/art/paint_ghost.py
python tools/art/paint_protoss_units.py
blender -b --python-exit-code 1 -P tools/art/paint_ghost.py -- sprite
blender -b --python-exit-code 1 -P tools/art/render_recruit_models.py -- cyclone banshee ghost colossus vanguard stalker
python tools/art/pack_recruit_thumbnails.py
```

## 人族防御塔（地堡）

[地堡 PBR 源模型](terran_bunker/terran_bunker_pbr.glb)对应人族可建造的防御塔 `terran_bunker`。原文件为 `base_basic_pbr.glb`，内嵌三张 PNG 贴图。

## 风暴战舰、光子炮台与使徒

[风暴战舰](tempest/tempest.glb)、[光子炮台（神族防御塔）](protoss_photon_cannon/protoss_photon_cannon.glb)和[使徒](adept/adept.glb)的源模型各内嵌一张贴图。

使徒在战场上使用左前臂的共鸣刃。待机时侧身站立，起步后头部转向行进方向，双腿交替迈步。攻击时抬平持刃的手，将青白光弹从腕部射出。释放灵能传送时，她用右手推出同形的蓝色幻影。幻影沿现有技能路径前行或后撤，本体在传送生效时与它重合。死亡使用狂热者的蓝色消散材质，灰烬从脚下往上飘散。[使徒战场模型](adept/adept_rig.glb) · [《星际争霸 II》使徒的施法与死亡动作](https://github.com/SC2Mapster/SC2GameData/blob/6dd323aae4209a01f110719a00b4e8f7a88389bc/mods/void.sc2mod/base.sc2data/GameData/ActorData.xml#L4958-L4976)

风暴战舰的舰体在转弯时侧倾，直线航行时逐渐回正。对空和对地开火都使用前方圆盘里的蓝色能量球。蓝球离盘时带着一圈贴近球面的辉光，新的球芯从圆盘中心生长。被击毁时，盘内尚存的能量随第一阵闪光消散，舰身随后裂开。两种单位均提供从战场模型烘焙的八方向图集，供大量单位同屏时使用。[风暴战舰战场模型](tempest/tempest_rig.glb) · [《星际争霸 II》风暴战舰的能量球与重装动作](https://github.com/SC2Mapster/SC2GameData/blob/6dd323aae4209a01f110719a00b4e8f7a88389bc/mods/swarm.sc2mod/base.sc2data/GameData/ActorData.xml#L4353-L4361)

## 黑暗圣堂武士

[修复版 PBR 源模型](dark_templar/dark_templar.glb)保留了独立面巾和肩后披带。[战场模型](dark_templar/dark_templar_rig.glb)按关节分件，动作由 Godot 在运行时驱动。待机时保留原模型的侧身架势。走动时胸口和头朝前，左右脚交替迈出，持镰的右手随左腿前摆。暗影闪现只在可见的起点和落点绘制残影与裂隙。死亡沿用狂热者的蓝色消散材质和使徒的灰烬效果。

每名黑暗圣堂武士的首次普通攻击从双刃横扫、低位上挑和高位下劈中随机选择。之后每次排除自己上一招，从剩下两招中等概率选择。横扫和上挑在蓄力时用左手握住镰柄前段，右手握住后段。双臂根据同一根柄上的两个握点弯曲。横扫时转腰带动双臂，上挑时先沉肩再向上提镰。收招时左手松开，手型从握拳的 `GripL` 切回张开的 `WristLShell`。下劈保持右手单手高举双刃，踏步下压后从低位收回。刃光沿两端的实际轨迹展开。表现层单独使用随机数生成器，只有收到新的有效攻击事件才会选定下一招。取消前摇、暂停和切换显示方式都保留当前招式。三种动作共用原有的单次攻击判定。

单屏最多保留 24 个该兵种的实时活动模型，其余使用八方向图集，每格 92 × 92 像素，中心与战场单位位置对齐。[基础图集](../units/dark_templar/battle_atlas.png)保留横扫和其余动作，共 480 格。[额外攻击图集](../units/dark_templar/battle_attacks.png)按需加载，每种招式每个方向有 5 格前摇和 19 格攻击，共 384 格。只重建额外攻击图集时，可在烘焙命令末尾加上 `-- attacks`。

重建时在项目根目录运行以下命令，需要 NumPy、SciPy、Pillow 和 Godot。烘焙图集需要图形环境。

```sh
python tools/art/build_dark_templar_rig.py
godot --headless --editor --import --quit
godot --rendering-method gl_compatibility --script res://tools/art/bake_dark_templar.gd
godot --headless --editor --import --quit
godot --headless --script res://tests/dark_templar_visual_smoke.gd
```

[战场角色脚本](../../scripts/visuals/dark_templar_actor.gd)预留了合体接口。未来的合体控制器可向双方传入相对方向和同步进度。黑暗圣堂武士一侧的 `set_merge_pose(partner_kind, target_offset, progress)` 接受 `dark_templar` 和 `high_templar`，进度范围为 0 到 1。`merge_anchor()` 返回胸前的 3D 世界坐标，供特效连接两人。`clear_merge_pose()` 解除姿态。配对、执政官生成及合体特效留待后续实现。

## 爬虫防御群

[爬虫防御群模型](zerg_tower_cluster/zerg_tower_cluster.glb)由程序化网格与内嵌贴图生成。三根对地脊针和两个对空孢囊共用一座甲壳基座。这份静态模型用于查看四级外观，战场使用下方的可动模型。满级有 17,936 个三角面，六个网格共用一个材质。

根节点 `CrawlerNest` 位于占地中心的地面上，正面朝 +X，+Y 向上。按 1 个模型单位对应 1 格计算，根系宽 2.472 格，适合现有 2.5 × 2.5 格占地。保留 `TowerBase`，按等级累计显示其子节点。

| 等级 | 新增节点 | 脊针 | 孢囊 |
| --- | --- | ---: | ---: |
| 一 | `SpineC` | 1 | 0 |
| 二 | `SporeL` | 1 | 1 |
| 三 | `SpineL`、`SpineR` | 3 | 1 |
| 四 | `SporeR` | 3 | 2 |

各部件的旋转中心位于和塔身连接的根部。每根脊针的 `Tip` 子节点标记尖端，每个孢囊的 `Vent` 子节点标记囊口，例如 `SpineCTip` 和 `SporeLVent`。这些空节点用于动画和特效定位。

在项目根目录运行 `python tools/art/build_zerg_tower.py` 可重建 GLB，需要 NumPy、SciPy 和 Pillow。改动轮廓和部件位置请编辑 [建模脚本](../../tools/art/build_zerg_tower.py)，改动配色和纹理请编辑 [贴图脚本](../../tools/art/zerg_tower_surface.py)。

### 爬虫防御群动作

[可动模型](zerg_tower_cluster/zerg_tower_rig.glb)保留原有外形，将根系、上下颈段、头壳、腔口、白色骨针、孢囊、齿冠和孢子拆成 28 个网格，共 22,268 个三角面。运行 `python tools/art/build_zerg_tower.py --rig` 可以单独重建它。动作由 [Godot 表现脚本](../../scripts/visuals/zerg_tower_actor.gd) 驱动，单独打开 GLB 只能看到默认姿态。[战场显示层](../../scripts/visuals/zerg_tower_layer.gd)将可动模型接入战场的共享 3D 视口，保留阵营圈、等级和血条。模型不可用时沿用原来的二维绘制。

将演员加入 3D 容器后，调用 `setup(load(Actor.RIG_PATH), level, visual_seed)`，再用表现层时钟驱动 `advance(delta)`。传入不同的单位标识作为视觉种子，可以让待机巡视错开。所有目标都是演员局部坐标，地面为 XZ 平面。按上表的解锁顺序，槽位 0 到 4 分别为 `SpineC`、`SporeL`、`SpineL`、`SpineR`、`SporeR`。缩放时使用固定的 2.472 格根系宽度，避免瞄准和飞行改变整塔大小。

- `aim(slot, target)` 让单个器官伸展和瞄准。传入 `Vector3.INF` 解除锁定并收回。
- `fire(slot, target, duration)` 在发射瞬间复制该器官的弹体网格和姿态。下一根骨针约 0.35 秒就位，孢子约 0.22 秒凝聚。可以传入实际飞行时长（秒），缺省时仅用 20 格/秒估算视觉时长。返回的弹体支持 `retarget(point)`，仅在这次飞行期间更新目标。结束后弹体可能被复用。
- `set_level(level)` 只让新出现的器官生长，不重置已有动作。调用 `start_death()` 后两侧孢囊依次破裂。已长出的左、右、中央脊针在第 0.34、0.50、0.69 秒从颈内破裂。上颈段带着当时的头壳与骨针脱离基座，翻滚落地后消散。第 2.5 秒隐藏演员。

[脊针脚本](../../scripts/visuals/zerg_tower_spine.gd)沿骨针中心线拟合的圆弧推出新针。腔口先收紧再扩张，针尖先露出，针根最后小幅回弹。[甲壳材质](../../scripts/visuals/zerg_tower_chitin.gdshader)遮住留在腔内的部分，并在触臂炸断后保留中断时的伸出长度。换模型时需一起校准 `Lip` 的位置、针的曲率和上下颈段的拼合处。

独立的[美术检查](../../tests/zerg_tower_animation_smoke.gd)使用固定点位和手动时钟，覆盖四级生长、八方向瞄准、巡视、双模块同时发射、三根针的再生曲线、一级和满级的断臂时序。导入资源后运行 `godot --headless --script res://tests/zerg_tower_animation_smoke.gd`。

战场按 `tower_level` 更新器官，按 `skill_states.independent_weapons.mounts` 的锁定目标和攻击序号区分同一时刻的多次发射。模型朝向随阵营旋转，发射后按 `projectile_id` 跟踪各自的飞行时间和目标位置。拦截单独移除对应弹体，只有收到命中事件才播放撞击效果。塔被毁后已发射的弹体仍可飞完。

导入资源后运行 `godot --headless --script res://tests/zerg_tower_layer_smoke.gd` 可用手写的单位快照和事件检查显示层，无需启动对局。

## 跳虫、毒爆虫与飞龙

三份上传的源模型保持原样。战场加载各自的 `_rig.glb`，沿用原网格和 UV，内嵌的颜色、法线、金属与粗糙度贴图最长边为 1024 像素。动作由 Godot 脚本按位移和时间采样，单独打开 GLB 可以检查骨架和材质。

| 战场模型 | 三角面 | 骨骼 | 动作 |
| --- | ---: | ---: | --- |
| [跳虫](zergling/zergling_rig.glb) | 6,841 | 26 | 奔跑时主翼扑动，翼尖与下翼延迟跟进。攻击有左右镰击、低身扑咬、侧甩撕扯，死亡有爆裂和火焰碳化 |
| [毒爆虫](baneling/baneling_rig.glb) | 7,403 | 13 | 收头、收爪、卷腹后向前翻滚，停下回正展开，接敌时保持卷曲并充压，死亡时裂成 18 块 |
| [飞龙](mutalisk/mutalisk_rig.glb) | 8,038 | 19 | 悬停拍翼，侧倾转向，腹尾前甩发射刃虫，阵亡时在空中炸开，躯干、尾部、甲片和两翼分别坠落 |

[显示层](../../scripts/visuals/swarm_layer.gd)通过 `sample` 驱动三种单位。位置按格计，XZ 为地面，朝向从 +X 向 +Z 计弧度。攻击计时在扑击接触或弹体离开发射口时为零。

- 跳虫每四次出手穿插一次啃咬。单位 ID 和出手序号决定啃咬的时机，连续两次啃咬分别用不同动作，其余出手交替使用左右镰爪。动画不消耗战斗的随机数。死亡与恶火或恶蝠造成正伤害的命中事件在同一结算步时，使用 1.61 秒的[火焰碳化](../../scripts/visuals/zergling_remains.gd)。其他死亡在 1.16 秒内完成 20 块甲壳的[炸裂和消退](../../scripts/visuals/zergling_break.gdshader)。
- 毒爆虫用约 0.24 秒收展。翻滚半径为 0.34 格，按实际行程驱动，停止时沿较短方向回正。按接敌距离预充，只有收到 `area_impact` 才按事件半径喷酸。
- 飞龙从尾端骨骼的 `muzzle()` 发射，按实际命中和后续 `chain` 事件依次播放弹射。拦截或目标提前消失时取消该弹体。[空中解体](../../scripts/visuals/mutalisk_break.gdshader)时，躯干在 0.70 秒触地，两翼在 0.82 秒和 0.96 秒先后落地。

镜头附近同时最多显示 48 只跳虫、24 只毒爆虫和 24 只飞龙的完整模型，其余单位沿用原有绘制。

在项目根目录用安装了 NumPy、SciPy 和 Pillow 的 Python 3 运行对应的 `tools/art/build_zergling_rig.py`、`tools/art/build_baneling_rig.py` 或 `tools/art/build_mutalisk_rig.py` 即可重建。骨骼位置、权重和碎片边界按本次源网格标定，换造型时需要重新校准。

导入资源后，以下两项检查使用手动时钟、单位快照和事件，独立验证姿态与显示层。

```sh
godot --headless --script res://tests/swarm_animation_smoke.gd
godot --headless --script res://tests/swarm_layer_smoke.gd
```

## 雷兽、寡妇雷与赫克

[地面显示层](../../scripts/visuals/heavy_ground_layer.gd)读取出手序列、已发出的攻击、位移和技能快照。原始 GLB 保留在各自目录里，战场使用独立的骨骼副本。每个副本有 8,000 个三角面，贴图最长边为 1,024 像素。

| 单位 | 动作与触发条件 |
| --- | --- |
| [雷兽](ultralisk/ultralisk_rig.glb) | 四足交错奔跑。每次巨刃横扫依次使用左刃、右刃、双刃。阵亡时双刃、两侧甲壳、背甲与后躯分为六块，短距离下坠，落地扬尘后沉入地面。 |
| [寡妇雷](widow_mine/widow_mine_rig.glb) | 收腿埋地后只露出实体发射头。敌方未侦测到隐形单位时直接隐藏模型，侦测和发射后冷却期间按现有视野判定显示。红线在出手前跟踪目标，取消或发射时关闭。哨戒导弹先垂直弹出，再转向点火、加速直冲目标，按原定命中时间和溅射半径爆炸，遭拦截时直接移除。 |
| [赫克](herc/herc_rig.glb) | 重装行走、抓钩切入、钻刺、霰弹与装甲爆裂。按每个单位实际出手的次数交替攻击，中断前摇和切换镜头保留下一招。临界响应触发时蓝色护盾碎裂，回流粒子随真实生命值变亮。 |

安装 NumPy、SciPy 和 Pillow 后，运行以下命令可重建绑定。Godot 导入后可用最后一条命令检查手写的动画输入、显隐、回收和攻击顺序。

```sh
python tools/art/build_ultralisk_rig.py
python tools/art/build_widow_mine_rig.py
python tools/art/build_herc_rig.py
godot --headless --script res://tests/heavy_ground_smoke.gd
```

## 拦截机与被感染的人类

两份 GLB 均由 Hyper3D 生成，每份含 8,000 个三角面和三张 2048 × 2048 贴图。模型正面朝 +Z，替换模型时需核对[投影尺寸](../../scripts/visuals/summon_models.gd)与[着色器](../../scripts/visuals/summon_models.gdshader)中的枪口、背刺和腿部位置。

| 召唤物 | 战场表现 | 同屏 3D 上限 |
| --- | --- | --- |
| [航母的拦截机](interceptor/interceptor.glb) | 离舰展翼，掠袭时随航向侧倾，两侧炮口按各自开火的位置依次射出蓝色脉冲，失去动力后翻滚坠落。 | 96 架 |
| [被感染的人类](infested_terran/infested_terran.glb) | 孵化后按移动距离迈步，对地射击时步枪后坐，对空攻击时背刺发光。 | 48 个 |

[拦截机](../../scripts/visuals/interceptor_pose.gd)沿用战场航迹。[脉冲炮](../../scripts/visuals/summon_ordnance.gd)跟随弹体时刻，命中才闪光，弹体被拦截或目标移出视野时停止显示。

每种召唤物共用一个 MultiMesh。超出显示上限的单位沿用原有的几何图形，仍参与战斗。召唤数量、伤害和寿命由模拟层决定。

运行 `godot --headless --import` 导入资源，再运行 `godot --headless --script res://tests/summon_models_smoke.gd` 检查朝向、开火、暂停、视野、实例复用和移除。

### 感染虫的孵化卵

[Hyper3D 四向参考图源模型](infested_terran/infested_egg_source.glb)：6,958 个三角面，内嵌三张 2048 × 2048 的 PBR 贴图（基础色、法线、金属度/粗糙度）。此文件为未绑定动画的静态素材，供后续重新分壳与制作孵化动作使用；当前战场仍沿用下方的程序化模型，不直接覆盖。

[感染卵](infested_terran/infested_egg.glb)与被感染的人类放在同一目录。模型有 4,110 个三角面，颜色写在顶点上，五片外壳和内囊共用一个网格。用 Python 3 和 NumPy 运行 `python tools/art/build_infested_egg.py` 即可重建。保留 GLB 导入设置中关闭自动 LOD 的选项，以免简化时合并不同壳瓣的顶点。

[显示层](../../scripts/visuals/infested_eggs.gd)读取待孵化队列，沿用原有的视野规则和 12 像素/格的显示门槛。短抛和落地偏移只改变画面，宿主移动时卵仍留在施法点。[着色器](../../scripts/visuals/infested_egg.gdshader)按孵化进度让内囊脉动、外壳张开。孵化时长由 `infested_hatch.hatch_delay` 控制，当前为 1 秒。

导入资源后运行 `godot --headless --script res://tests/infested_egg_visual_smoke.gd`，检查暂停、宿主死亡、隐形侦测和孵化时的显示。

## 圣母舰、虫群宿主与蝗虫

[显示层](../../scripts/visuals/fleet_spawn_layer.gd)读取单位快照和已发生的武器事件。原始 GLB 保留在单位目录中，战场使用各自的骨骼副本。

| 单位 | 动作与触发条件 |
| --- | --- |
| [圣母舰](mothership/mothership_rig.glb) | 持续绕核心缓慢自转，每 24 秒一圈。平移不改变舰体朝向或转速。净化光束按实际出手前摇聚能，从舰腹向最多四个目标发射脉冲束。净化光幕由六个炮位轮发十二枚金色弹体，发射点锁定在当时的炮位，飞行轨迹向外弯曲。两套武器独立计时。力场半径按技能配置显示。阵亡时核心内收、破裂，舰体分块坠落。 |
| [虫群宿主](tunneler/tunneler_rig.glb) | 前爪交替刨土，身体沉到地面以下，背甲和六个囊泡露在地表。出地时用前爪撑起身体。站立或埋地均可从背部依次排出两大四小共六枚囊泡。[囊泡](../../scripts/visuals/tunneler_clutch.gd)脱落后单独移动，两枚大囊泡落地后先侧倒，再沿蝗虫的身体方向横向撑长，达到蝗虫大小时不规则爆开，四枚小囊泡萎缩。 |
| [蝗虫](locust/locust_rig.glb) | 仅两枚大囊泡和实际召唤的蝗虫关联。囊泡爆开的同一帧即显示正常体型的蝗虫，短暂撑地后跟随对应单位的插值位置。若首次喷吐时间很早，会压缩孵化过程以配合原定出手时刻。被击杀时碎裂，寿命耗尽时萎缩。 |

宿主显示层读取单位快照的 `burrowed` 标志。该标志从关到开时播放刨地，从开到关时播放出地。首次进入镜头就处于埋地状态时直接显示地表背甲。当前宿主只配置了召唤技能，未设置埋地标志时保持地面姿态。动画不修改单位可见性判定或技能冷却。

重建骨骼需要 NumPy、SciPy 和 Pillow。Godot 导入后，最后一条命令用手写的显示快照检查动画。

```sh
python tools/art/build_mothership_rig.py
python tools/art/build_tunneler_rig.py
python tools/art/build_locust_rig.py
godot --headless --script res://tests/fleet_spawn_visual_smoke.gd
```
