# 沙漠风暴兵种配置接入（0.11.0）

> 当前规则 0.11.3：本文说明的机制仍是现行实现，文中数值是写作时的版本；当前数值以 `data/units.json` 与 [兵种数值总表](UNIT_TABLE.md) 为准。自动测试已迁移到当前规则并全部通过，见 [测试报告](TEST_REPORT.md)。

以本仓库 `reference/desert-storm` 的地图覆盖项为依据，用户已确认与旧数值冲突时以参考图为准。本版对应现有35个单位/召唤物，不新增地图内上千个指挥官、NPC、特效实体和PVE单位。保留“特战队员”等项目名称、每组人数、内部ID和组件框架；单体矿气价格乘现有组数。腐族及本项目自定义建筑不强行对应无关SC2实体。

运行时读取 `data/units.json`。`tools/desert_storm_units.py --apply` 仅将XML当数据解析并生成覆盖项及来源账本，不执行参考目录中的任何Python或Galaxy。每项写入记录在 `data/units/desert_storm_reference.json`，可追踪原始节点；该命令会覆盖映射字段，手动编辑Excel后不要无意重新运行。

## 明确覆盖与继承边界

- 只读取单位的明确属性、CostResource和Attributes，以及对应武器/伤害效果中的明确数值。不会把Weapon.Level当实际伤害、MinScanRange当射程。新效果的界面显示值不代替结算链。
- 地图常只保存原版或模组的修改部分。生命/射速/加成等没有覆盖时保留项目现值，并记录待确认；保留的值不代表原图最终实战属性。只读入某个属性覆盖也不表示整名单位已经完整复刻。
- 不根据未研究升级的图标自动点满科技，不把存在于文件中的任意效果挂到未引用它的单位。以已识别单位链接及人工核对的标准武器对应关系为边界。
- 原版基础数据、缺失独立依赖、条件升级以及复杂技能的完整效果链尚未齐备。感染虫已接入三种技能，部分继承数值仍待核对，见[感染虫](DESIGN.md#感染虫)。0.13.12 已接入普通幽灵的 EMP 与狙杀，狙杀中断的返还约定见[幽灵与侦测](DESIGN.md#幽灵与侦测)。

## 本版属性和价格

下表仅展示便于核对的部分属性。先锋一行保留原图数值，当前游戏改为每组 280 矿招募 2 名，每名 100 生命、50 护盾，生命护甲 1、护盾护甲 0。蟑螂的酸液喷吐对轻甲额外造成 12 点伤害。重新导入原图时，这些调整沿用兵种表的数值。未变化的字段可能是原图同值，也可能是继承回退，必须结合来源/待确认页判断。价格为每组。

| 兵种 | 原图ID | 生命：之前→当前 | 护盾：之前→当前 | 护甲：之前→当前 | 当前矿 / 气 |
| --- | --- | --- | --- | --- | --- |
| 特战队员 | Marine | 55→55 | 0→0 | 3→3 | 300 / 0 |
| 恶火 | Hellion | 90→90 | 0→0 | 5→5 | 130 / 0 |
| 劫掠者 | Marauder | 125→125 | 0→0 | 4→4 | 560 / 0 |
| 医疗兵 | Medic | 95→78 | 0→0 | 3→4 | 380 / 380 |
| 特工 | Ghost | 125→125 | 0→0 | 3→3 | 750 / 0 |
| 寡妇雷 | WidowMine | 90→90 | 0→0 | 3→3 | 360 / 0 |
| 坦克 | SiegeTank | 175→175 | 0→0 | 4→4 | 850 / 0 |
| 维京 | VikingFighter | 180→180 | 0→0 | 3→3 | 990 / 0 |
| 解放者 | Liberator | 180→180 | 0→0 | 3→3 | 1200 / 0 |
| 雷神 | Thor | 400→400 | 0→0 | 4→4 | 1250 / 0 |
| 大和舰 | Battlecruiser | 550→550 | 0→0 | 6→6 | 1200 / 0 |
| 跳虫 | Zergling | 35→90 | 0→0 | 3→3 | 75 / 0 |
| 毒爆虫 | Baneling | 30→35 | 0→0 | 3→3 | 110 / 0 |
| 蟑螂 | Roach | 145→150 | 0→0 | 4→4 | 120 / 0 |
| 刺蛇 | Hydralisk | 90→100 | 0→0 | 3→3 | 130 / 0 |
| 破坏者 | Ravager | 120→160 | 0→0 | 4→4 | 260 / 0 |
| 穿刺者 | LurkerMP | 190→190 | 0→0 | 4→4 | 850 / 0 |
| 虫群宿主 | SwarmHostMP | 160→160 | 0→0 | 4→4 | 800 / 0 |
| 飞龙 | Mutalisk | 120→120 | 0→0 | 3→3 | 120 / 0 |
| 感染虫 | Infestor | 90→90 | 0→0 | 3→3 | 400 / 0 |
| 雷兽 | Ultralisk | 500→500 | 0→0 | 5→6 | 700 / 0 |
| 巢虫领主 | BroodLord | 225→225 | 0→0 | 4→4 | 1450 / 0 |
| 先锋 | Zealot | 100→200 | 50→100 | 4→4 | 250 / 0 |
| 追猎者 | Stalker | 80→80 | 80→80 | 4→4 | 360 / 0（2 名） |
| 哨兵 | Sentry | 40→40 | 40→40 | 4→4 | 125 / 0 |
| 不朽者 | Immortal | 200→200 | 100→100 | 4→4 | 470 / 0 |
| 高阶圣堂武士 | HighTemplar | 40→40 | 40→40 | 3→3 | 780 / 0 |
| 执政官 | Archon | 10→10 | 350→350 | 3→3 | 450 / 0 |
| 巨像 | Colossus | 250→250 | 100→100 | 4→4 | 1250 / 0 |
| 干扰者 | Disruptor | 100→100 | 100→100 | 4→4 | 1250 / 0 |
| 虚空辉光舰 | VoidRay | 150→150 | 100→100 | 3→3 | 300 / 0 |
| 航母 | Carrier | 300→300 | 150→150 | 5→5 | 1600 / 0 |
| 巢虫 | Broodling | 20→20 | 0→0 | 3→3 | 0 / 0 |
| 蝗虫 | LocustMP | 50→130 | 0→0 | 3→3 | 0 / 0 |
| 拦截机 | Interceptor | 40→40 | 40→40 | 3→3 | 0 / 0 |

## 机制接入

- `combat_mobility.gd`：原图speed225、slowprotoss275等交战速度修正。基础移速不改；已有可攻击目标/出手期间应用速度加值、倍率和上限，脱离后恢复。原引擎“交战”状态用项目的目标/出手状态近似，未重建SC2仇恨记忆计时。
- 刺蛇取消自动突击，基础移速为 3 格/秒。与潜地蟑螂共用 `formation_pace.gd`，按 12 格内较慢友军的基础速度行军。
- `shield_armor_buff.gd`：不朽者护盾受损后触发3秒+40护盾护甲，冷却45秒，替换原吸收盾。生命护甲不享受这40点；伤害结算和选武器的预估共用动态护甲。
- 坦克部署组件增加 `armor_override`：移动护甲4，架设后护甲7，不再让表里7甲仅停留在文字中。
- 普通特战队员与劫掠者分别挂载 `DSStimpack` 与 `DSStimpackMarauder`，进攻指令自动施放，扣 10 / 20 生命，冷却 15 游戏秒。两者都调用自身的 `Stimpack` 效果；原版行为持续 15 游戏秒，攻速和移速均乘 1.5。FightParty 沿用步兵的 15 秒计时，并按项目规则增加严格高于两倍扣血量的门槛。地图公开的这两条技能链未指定此门槛。[特战队员能力](../reference/desert-storm/Base.SC2Data/GameData/AbilData.xml#L6494) · [劫掠者能力](../reference/desert-storm/Base.SC2Data/GameData/AbilData.xml#L14030) · [原版增益](https://github.com/SC2Mapster/SC2GameData/blob/6dd323aae4209a01f110719a00b4e8f7a88389bc/mods/liberty.sc2mod/base.sc2data/GameData/BehaviorData.xml#L680-L686)
- 原图控制芯核每组花费 360 矿，部署两名追猎者，折合每名 180 矿、0 气。FightParty 从 0.13.22 起按同样的组价和数量招募。[控制芯核造价](../reference/desert-storm/Base.SC2Data/GameData/UnitData.xml#L6393) · [部署说明](../reference/desert-storm/zhCN.SC2Data/LocalizedData/GameStrings.txt#L3200)
- 追猎者受伤且护盾低于 30 时，向远离当前目标的方向闪现。原图位移为 14 格，FightParty 从 0.13.21 起采用 7 格。闪现冷却为 8 秒，伤害免疫持续 0.07 秒，按 20 Hz 向上取整到模拟步。[原图闪现位移](../reference/desert-storm/Base.SC2Data/GameData/EffectData.xml#L14297)
- 虫群宿主产蝗冷却改为30秒；医疗兵治疗范围4；灵能风暴使用冷却5秒；虚空辉光舰武器强化冷却60秒。仅这些明确字段覆盖，其余技能参数仍按来源标记区分。
- 武器支持 `strike_offsets` 独立出手表：先锋两刀在0和0.28秒出手，整轮周期1.2秒，轮后等待0.92秒。未填时仍按原等分时间表。
- 武器可设置护甲倍率 `armor_multiplier`、溅射分圈 `splash_rings` 和主目标碰撞半径阈值 `splash_target_radius_limit`。未配置分圈的武器沿用各自的溅射半径和倍率。

## 架设坦克的溅射

普通架设炮的主目标承受一次全额伤害。原图在继承的效果中排除主目标，次目标只取敌方地面目标。主目标碰撞半径严格小于 1.25 格时触发三圈溅射。半径恰为 1.25 格的雷兽和人族地堡只触发直击，半径 1.15 格的雷神仍会让周围单位吃到溅射。[沙漠风暴溅射](../reference/desert-storm/Base.SC2Data/GameData/EffectData.xml#L3274) · [直击伤害](../reference/desert-storm/Base.SC2Data/GameData/EffectData.xml#L3859) · [虚空之遗效果选择](https://github.com/SC2Mapster/SC2GameData/blob/6dd323aae4209a01f110719a00b4e8f7a88389bc/campaigns/void.sc2campaign/base.sc2data/GameData/EffectData.xml#L17854) · [半径判定](https://github.com/SC2Mapster/SC2GameData/blob/6dd323aae4209a01f110719a00b4e8f7a88389bc/mods/liberty.sc2mod/base.sc2data/GameData/ValidatorData.xml#L824)

原图内、中、外圈半径依次为 0.4687、0.7812、1.25 格。FightParty 从 0.13.18 起将各圈半径乘以 1.3，分别为 0.60931、1.01556、1.625 格。按爆心到次目标中心的距离选取覆盖该点的最内圈，依次造成 100%、50%、25% 伤害。每个次目标按自身甲型计算加成，乘上分圈倍率后再结算自身防御。原图目录给出了分圈数值，未明确底层引擎对次目标碰撞边缘的取样方式。[继承的原版分圈](https://github.com/SC2Mapster/SC2GameData/blob/6dd323aae4209a01f110719a00b4e8f7a88389bc/mods/liberty.sc2mod/base.sc2data/GameData/EffectData.xml#L1668)

## 射速口径

原图武器的 `Period` 表示连续两次开火之间的完整周期。FightParty 的 `interval` 表示本轮结束后的等待，导入时从完整周期扣除出手时长及前后摇。地图和已核实的依赖都没有给出周期时，沿用现值并在兵种表中标记待确认。

从 0.13.23 起，以下两门部署武器按沙漠风暴开局 Faster 的实战时间计算，每 1.4 游戏秒折合 1 秒。架设和收起的用时另计。[开局速度](../reference/desert-storm/MapScript.galaxy#L21916)

| 部署武器 | 原图标称周期（游戏秒） | 实战周期（秒/炮） | FightParty 出手 + 轮后等待（秒） |
| --- | ---: | ---: | ---: |
| 坦克 · 攻城炮击 | 3 | 2.142857 | 0.30 + 1.842857 |
| 解放者 · 防卫炮击 | 2.56 | 1.828571 | 0.20 + 1.628571 |

普通攻城炮 `CrucioShockCannon` 继承 Liberty 的 3 游戏秒周期。解放者防卫炮 `LiberatorAGWeapon` 的周期由沙漠风暴直接指定。[地图攻城炮](../reference/desert-storm/Base.SC2Data/GameData/WeaponData.xml#L1388) · [继承的攻城炮周期](https://github.com/SC2Mapster/SC2GameData/blob/6dd323aae4209a01f110719a00b4e8f7a88389bc/mods/liberty.sc2mod/base.sc2data/GameData/WeaponData.xml#L261) · [地图防卫炮周期](../reference/desert-storm/Base.SC2Data/GameData/WeaponData.xml#L2420)

## 矿、气与灵核购买

单位增加可编辑 `gas_cost`、`core_cost`。购买、整份兵营替换、未出场退款均先校验全部资源，再一起修改钱包；已出场单位仍不退款。当前明确气价的医疗兵为380矿+380气。其他未明确气价保留项目默认，不编造灵核价格。电脑配兵只用己方钱包，并通过同样的气厂分流攒气，不能白拿资源。商店对需气兵种显示额外瓦斯费用。

## Excel与来源记录

当前表仍在 `data/units/兵种配置.xlsx`：兵种属性/武器模式/技能参数是可编辑运行数据；新增“沙漠风暴来源”列出逐字段写入依据，“沙漠风暴待确认”列出继承或技能效果未齐的地方。黄色底色保留现有回退数值，而不是伪造原图结果。旧“技能核对”页标为旧原型记录，不应当作本版完整技能清单。

自动测试已于 2026-11-14 迁移到当前规则 0.11.3 并全部通过，覆盖范围见 [测试报告](TEST_REPORT.md)。APK不会因源码变化自行更新。

## 维京机甲

通用维京机甲使用原图 `VikingAssault`。巡逻空港默认每波生产 3 台，单台成本 330 矿。FightParty 将这项生产选择放进人族招募列表，每组 990 矿。原图在单位描述中说明通用机甲已拆除变形系统；它以地面形态出兵并对地作战。[机甲配置](../reference/desert-storm/Base.SC2Data/GameData/UnitData.xml#L15412) · [生产建筑](../reference/desert-storm/Base.SC2Data/GameData/UnitData.xml#L8772) · [单位说明](../reference/desert-storm/zhCN.SC2Data/LocalizedData/GameStrings.txt#L4235)

每台有 220 生命、3 点护甲，属于重甲机械单位。高速格林机关炮每 0.75 秒射击一次，每发基础伤害 18，对机械额外加 14。原图开局授予福波斯级武器系统，机炮射程从 6 格增至 7 格。[伤害效果](../reference/desert-storm/Base.SC2Data/GameData/EffectData.xml#L22047) · [武器周期](../reference/desert-storm/Base.SC2Data/GameData/WeaponData.xml#L2924) · [开局升级](../reference/desert-storm/MapScript.galaxy#L21136)
