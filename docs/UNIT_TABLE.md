# 兵种数值总表

> 由 `python tools/unit_table.py` 从 `data/units.json`（规则 0.14.4）生成，请勿手改；改数值后重新生成。
> 价格按组（每组 `spawn_count` 名），生命、护盾、伤害按个体。间隔单位秒，射程与速度单位格、格/秒。
> 仅可进化的兵种按单只列出追加矿费，原兵种的招募费另计。
> 攻击模式列：伤害（类型/标签加成）×每轮段数 / 轮后间隔 / 射程（可打的层，投送类型）。

## 人族 `terran`

| ID | 名称 | 状态 | 价格 矿/气/核 | 每组 | 生命/护盾 | 护甲 | 层 | 速度 | 攻击模式 | 技能组件 |
|---|---|---|---|---:|---|---|---|---:|---|---|
| `rifle` | 特战队员 | 可用 | 220/0/0 | 3 | 55 | 轻 3 | 地 | 2.25 | 电磁步枪 9 / 0.86 / 5（地、空，projectile） | `stimulant` |
| `hellbat` | 恶火 | 可用 | 460/0/0 | 2 | 90 | 轻 5 | 地 | 4.25 | 火焰喷射 11（+14轻） / 2.5 / 4.5（地，line） | `line_attack` |
| `hellbat_mech` | 恶蝠 | 可用 | 380/0/0 | 1 | 135 | 轻 5 | 地 | 2.25 | 凝固汽油喷射器 24（+25轻） / 1.333 / 1（地，cone） | — |
| `marauder` | 劫掠者 | 可用 | 560/0/0 | 4 | 125 | 重 4 | 地 | 2.25 | 震荡榴弹 13（+13重） / 1.5 / 6（地，projectile） | `stimulant`、`on_hit_slow` |
| `medic` | 医疗兵 | 暂时停用 | 380/380/0 | 1 | 78 | 轻 4 | 地 | 2.25 | 治疗光束 0 / 0 / 4，治疗 12（地、空，beam） | `healing` |
| `medivac` | 医疗运输机 | 可用 | 850/0/0 | 2 | 150 | 重 4 | 空 | 2.5 | 双束医疗 0 / 0 / 4，治疗 1（地、空，beam） | `medivac_healing` |
| `ghost` | 幽灵 | 可用 | 750/0/0 | 1 | 125 | 轻 3 | 地 | 2.75 | C-10步枪 13（+13轻） / 0.05 / 7（地、空，projectile） | `permanent_cloak`、`emp`、`snipe`、`combat_mobility` |
| `widow_mine` | 寡妇雷 | 可用 | 360/0/0 | 2 | 90 | 轻 3 | 地 | 2.8125 | 哨戒导弹 85（+30重） / 23 / 4，溅射 1.75（地、空，projectile） | `deployment`、`combat_mobility` |
| `mortar` | 坦克 | 可用 | 850/0/0 | 1 | 175 | 重 4 | 地 | 2.25 | 机动炮击 21（+14重） / 1.04 / 7（地，projectile）<br>攻城炮击 52（+33重） / 1.84286 / 13，溅射 0.60931 格内 100%、1.01556 格内 50%、1.625 格内 25%，主目标碰撞半径 ≥ 1.25 格时仅直击（地，projectile） | `deployment` |
| `viking` | 维京 | 可用 | 990/0/0 | 2 | 180 | 重 3 | 空 | 2.25 | 对空导弹 26（+8重） / 2 / 11（空，projectile） | `combat_mobility` |
| `viking_assault` | 维京机甲 | 可用 | 990/0/0 | 3 | 220 | 重 3 | 地 | 2.25 | 高速格林机关炮 18（+14 mechanical） / 0.083 / 7（地，projectile） | — |
| `liberator` | 解放者 | 可用 | 1200/0/0 | 1 | 180 | 重 3 | 空 | 3.38 | 对空散射 10 / 1.29 / 5（空，projectile）<br>防卫炮击 160（+30重） / 1.62857 / 17（地，projectile） | `defender_zone`、`combat_mobility` |
| `thor` | 雷神 | 可用 | 1250/0/0 | 1 | 400 | 特殊 4 | 地 | 1.88 | 高射炮击 23（+15重）×2 / 1 / 10（空，projectile）<br>雷神之锤导弹 9（+9轻）×4 / 1.9 / 14，溅射 1.2（空，projectile）<br>重炮射击 39（+11重）×2 / 1 / 7（地，projectile） | `weapon_switch`、`combat_mobility` |
| `battlecruiser` | 大和舰 | 可用 | 1200/0/0 | 1 | 550 | 重 6 | 空 | 1.875 | 对地激光炮组 11 / 0.16 / 6（地，projectile）<br>对空激光炮组 9 / 0.16 / 6（空，projectile） | `weapon_switch`、`yamato`、`mobile_attack`、`combat_mobility` |
| `cyclone` | 飓风 | 可用 | 420/0/0 | 1 | 200 | 重 4 | 地 | 2.9531 | 高速爆弹 8（+4重） / 0.0235714 / 6（地，projectile）<br>台风弹舱 24 / 0.595 / 8（空，projectile） | `combat_mobility`、`weapon_switch` |
| `raven` | 铁鸦 | 可用 | 1100/0/0 | 2 | 140 | 轻 4 | 空 | 2.75 | 侦测支援 0 / 0.9 / 0（地、空，projectile） | `detector`、`anti_armor_missile`、`interference_matrix`、`deploy_point_defense`、`support_escort` |
| `banshee` | 女妖 | 可用 | 450/0/0 | 1 | 140 | 轻 3 | 空 | 3.75 | 反冲火箭 15×2 / 0.666429 / 6（地，projectile） | `reactive_cloak`、`combat_mobility` |
| `herc` | 赫克 | 可用 | 400/0/0 | 1 | 125 | 无 4 | 地 | 2.25 | 近战重击 26 / 1.14286 / 1（地，projectile） | `grapple`、`fatal_guard` |
| `point_defense_drone` | 悬浮标靶 | 召唤物 | 0/0/0 | 1 | 50 | 轻 0 | 空 | 0 | 拦截弹体 0 / 0.9 / 0（地、空，projectile） | `point_defense` |
| `terran_bunker` | 地堡 | 结构体 | 600/0/0 | 1 | 1800 | 重 3 | 地 | 0 | 驻军特战队员 9 / 0.2526 / 7（地、空，projectile）<br>驻军劫掠者 13（+13重） / 0.499 / 8（地，projectile）<br>尖牙炮塔 6 / 0.186933 / 5（地、空，projectile） | `independent_weapons`、`regen`、`on_hit_slow`、`radar_scan` |

## 虫族 `zerg`

| ID | 名称 | 状态 | 价格 矿/气/核 | 每组 | 生命/护盾 | 护甲 | 层 | 速度 | 攻击模式 | 技能组件 |
|---|---|---|---|---:|---|---|---|---:|---|---|
| `zergling` | 跳虫 | 可用 | 300/0/0 | 4 | 50 | 轻 3 | 地 | 3.5 | 利爪撕咬 13 / 0.497 / 0（地，projectile） | `combat_mobility` |
| `baneling` | 毒爆虫 | 仅由跳虫进化 | +50 矿/只 | 1 | 35 | 无 3 | 地 | 3.5 | 酸液自爆 52 / 1 / 0（地，projectile） | `suicide` |
| `roach` | 蟑螂 | 可用 | 380/0/0 | 2 | 150 | 重 4 | 地 | 3 | 酸液喷吐 22 / 1.43 / 4（地，projectile） | `burrow_movement`、`formation_pace` |
| `hydralisk` | 刺蛇 | 可用 | 540/0/0 | 3 | 100 | 轻 3 | 地 | 3.15 | 骨针射击 15 / 0.59 / 5（地、空，projectile） | `mobility_burst` |
| `ravager` | 破坏者 | 仅由蟑螂进化 | +180 矿/只 | 1 | 160 | 无 4 | 地 | 3.85 | 等离子喷吐 22 / 1.4 / 6（地，projectile） | `delayed_area` |
| `piercer` | 穿刺者 | 仅由刺蛇进化 | +650 矿/只 | 1 | 190 | 重 4 | 地 | 4.13 | 地刺穿透 26（+13重） / 1.75 / 9（地，line） | `deployment`、`line_attack` |
| `tunneler` | 虫群宿主 | 可用 | 800/0/0 | 1 | 160 | 重 4 | 地 | 2.9531 | 孵化支援（无普通攻击） 0 / 1 / 7（地，projectile） | `summon` |
| `mutalisk` | 飞龙 | 可用 | 120/0/0 | 1 | 120 | 轻 3 | 空 | 5.6 | 刃虫弹射 12 / 1.09 / 3（地、空，projectile） | `chain_attack` |
| `infestor` | 感染虫 | 可用 | 400/0/0 | 1 | 90 | 重 3 | 地 | 3.15 | 感染支援（无普通攻击） 0 / 1 / 10（地、空，projectile） | `fungal_growth`、`neural_parasite`、`infested_hatch`、`microbial_shroud` |
| `ultralisk` | 雷兽 | 可用 | 700/0/0 | 1 | 500 | 重 6 | 地 | 4.13 | 巨刃横扫 44 / 0.61 / 1（地，cone） | `combat_mobility` |
| `brood_lord` | 巢虫领主 | 仅由腐化者进化 | +850 矿/只 | 1 | 225 | 重 4 | 空 | 2.5 | 巢虫轰击 26 / 每1.5秒补1只 / 10，满仓2只在0.3秒内连发，持续交战时补1只发1只（地，projectile） | `ammo_reserve`、`summon` |
| `scourge` | 爆蚊 | 可用 | 1080/0/0 | 9 | 35 | 轻 3 | 空 | 3.5 | 自毁撞击 190（-80 structure） / 0.594 / 0.25（空，projectile） | `contact_self_destruct` |
| `corruptor` | 腐化者 | 可用 | 200/0/0 | 1 | 200 | 重 5 | 空 | 3.375 | 寄生孢子 17（+9 massive） / 1.15714 / 6（空，projectile） | `corruption`、`combat_mobility` |
| `queen` | 虫后 | 可用 | 420/0/0 | 1 | 175 | 无 4 | 地 | 2.5 | 双刃虫爪 7×2 / 0.380714 / 5（地，projectile）<br>酸性脊刺 12 / 0.595 / 8（空，projectile） | `weapon_switch`、`transfusion`、`creep_source` |
| `viper` | 飞蛇 | 可用 | 1100/0/0 | 1 | 150 | 重 4 | 空 | 2.9531 | 酸性孢子 13（+5重）×4 / 0.952143 / 12（空，projectile） | `spore_volley`、`parasitic_bomb`、`blinding_cloud`、`abduct`、`consume` |
| `overseer` | 眼虫 | 可用 | 550/0/0 | 1 | 200 | 重 4 | 空 | 3.375 | 侦察 0 / 0.9 / 0（地、空，projectile） | `detector`、`support_escort` |
| `broodling` | 巢虫 | 召唤物 | 0/0/0 | 1 | 20 | 轻 3 | 地 | 4.13 | 巢虫撕咬 7 / 0.57 / 0（地，projectile） | — |
| `locust` | 蝗虫 | 召唤物 | 0/0/0 | 1 | 130 | 轻 3 | 地 | 2.62 | 蝗虫喷吐 13 / 0.5 / 3（地，projectile） | — |
| `zerg_tower_cluster` | 爬虫防御群 | 结构体 | 200/0/0 | 1 | 2400 | 重 1 | 地 | 0 | 脊针爬虫 25（+5重） / 0.399 / 7（地，projectile）<br>孢子爬虫 15（+5 biological） / 0.249 / 7（空，projectile） | `independent_weapons`、`detector`、`tower_upgrades` |
| `infested_terran` | 被感染的人类 | 召唤物 | 0/0/0 | 1 | 50 | 轻 3 | 地 | 2.25 | 感染电磁步枪 9 / 0.86 / 5（地，projectile）<br>感染酸刺 23 / 0.796 / 6（空，projectile） | `weapon_switch` |

## 神族 `protoss`

| ID | 名称 | 状态 | 价格 矿/气/核 | 每组 | 生命/护盾 | 护甲 | 层 | 速度 | 攻击模式 | 技能组件 |
|---|---|---|---|---:|---|---|---|---:|---|---|
| `vanguard` | 先锋 | 可用 | 280/0/0 | 2 | 100/50 | 轻 4 | 地 | 3.125 | 双刃斩击 22×2 / 0.92 / 0.1（地，projectile） | `charge`、`combat_mobility` |
| `adept` | 使徒 | 可用 | 280/0/0 | 2 | 70/70 | 轻 4 | 地 | 2.5 | 共鸣之刃 13（+15轻） / 1.38472 / 4（地，projectile） | `psionic_transfer`、`combat_mobility` |
| `stalker` | 追猎者 | 可用 | 360/0/0 | 2 | 80/80 | 重 4 | 地 | 4.13 | 粒子碎裂炮 16（+8重） / 1.34 / 6（地、空，projectile） | `blink`、`formation_pace` |
| `sentry` | 哨兵 | 可用 | 500/0/0 | 2 | 40/40 | 无 4 | 地 | 3.5 | 裂解光束 4.5 / 0 / 5（地、空，beam） | `aura`、`shield_restore` |
| `immortal` | 不朽者 | 可用 | 470/0/0 | 1 | 200/100 | 重 4 | 地 | 3.15 | 相位炮击 26（+39重） / 1.143 / 6（地，projectile） | `combat_mobility`、`shield_armor_buff` |
| `high_templar` | 高阶圣堂武士 | 可用 | 780/0/0 | 1 | 40/40 | 轻 3 | 地 | 2.82 | 灵能冲击 7 / 1.25 / 6（地，projectile） | `delayed_area`、`combat_mobility` |
| `archon` | 执政官 | 可用 | 450/0/0 | 1 | 10/350 | 无 3 | 地 | 3.94 | 灵能震荡 34（+13 biological） / 1.25 / 3，溅射 1（地、空，projectile） | `formation_pace` |
| `colossus` | 巨像 | 可用 | 1250/0/0 | 1 | 250/100 | 重 4 | 地 | 3.15 | 双束热能扫射 21（+11轻）×2 / 1.1 / 7（地，line） | `line_attack`、`combat_mobility` |
| `disruptor` | 干扰者 | 可用 | 1250/0/0 | 1 | 100/100 | 重 4 | 地 | 3.15 | 净化支援（无普通攻击） 0 / 1 / 13（地，projectile） | `delayed_area`、`combat_mobility` |
| `void_ray` | 虚空辉光舰 | 可用 | 300/0/0 | 1 | 150/100 | 重 3 | 空 | 3.3203 | 棱镜光束 9（+4重） / 0 / 6（地、空，beam） | `weapon_buff`、`combat_mobility` |
| `carrier` | 航母 | 可用 | 1600/0/0 | 1 | 300/150 | 重 5 | 空 | 2.62 | 舰载机支援（无普通攻击） 0 / 1 / 8（地、空，projectile） | `summon`、`combat_mobility` |
| `dark_templar` | 黑暗圣堂武士 | 可用 | 210/0/0 | 1 | 40/160 | 轻 4 | 地 | 2.8125 | 暗影曲光战刃 60 / 0.952143 / 0.1（地，projectile） | `permanent_cloak`、`offensive_blink` |
| `tempest` | 风暴战舰 | 可用 | 950/0/0 | 1 | 200/100 | 重 5 | 空 | 2.25 | 谐振盘 58（+21 massive、+20 structure） / 1.78471 / 12（地，projectile）<br>动能过载 48（+42 massive、+40 structure） / 1.78471 / 14（空，projectile） | `weapon_switch`、`air_followup` |
| `observer` | 侦测器 | 可用 | 400/0/0 | 1 | 40/30 | 轻 3 | 空 | 3.2265 | 侦察 0 / 0.9 / 0（地、空，projectile） | `permanent_cloak`、`detector`、`support_escort` |
| `oracle` | 先知 | 可用 | 500/0/0 | 1 | 100/60 | 轻 3 | 空 | 4 | 侦察 0 / 0.9 / 0（地、空，projectile）<br>虚空射线 13（+11轻） / 0 / 4（地，beam） | `permanent_cloak`、`damage_retreat`、`revelation`、`support_escort`、`void_ray` |
| `mothership` | 圣母舰 | 可用 | 3000/0/0 | 1 | 500/500 | 重 5 | 空 | 1.875 | 净化光束 9×4 / 0.864286 / 7（地、空，projectile）<br>净化光幕 23×12 / 0.714286 / 11（地、空，projectile） | `multi_target_beam`、`independent_salvo`、`cloaking_field`、`fleet_standoff` |
| `interceptor` | 拦截机 | 召唤物 | 0/0/0 | 1 | 40/40 | 轻 3 | 空 | 10.5 | 脉冲炮击 8×2 / 2.14 / 2（地、空，projectile） | `strafe_attack` |
| `protoss_photon_cannon` | 光子炮台 | 结构体 | 600/0/0 | 1 | 1500/1500 | 重 1 | 地 | 0 | 光子炮 40 / 0.124 / 9（地、空，projectile） | `detector` |

## 腐族 `blight`

| ID | 名称 | 状态 | 价格 矿/气/核 | 每组 | 生命/护盾 | 护甲 | 层 | 速度 | 攻击模式 | 技能组件 |
|---|---|---|---|---:|---|---|---|---:|---|---|
| `swarm` | 蜂群兵 | 可用 | 50/0/0 | 5 | 90 | 轻 0 | 地 | 3 | 蜂群撕咬 15 / 0.55 / 0.7857（地，projectile） | — |
| `rotling` | 腐仆 | 可用 | 50/0/0 | 4 | 55 | 无 0 | 地 | 2.5 | 腐爪攻击 12 / 0.46 / 0.7857（地，projectile） | — |
| `splitter` | 分裂尸 | 可用 | 75/0/0 | 1 | 200 | 轻 0 | 地 | 2.125 | 裂尸挥击 18 / 0.8 / 0.7857（地，projectile） | `on_death` |
| `bloater` | 膨胀者 | 可用 | 75/0/0 | 1 | 270 | 轻 0 | 地 | 1.625 | 膨胀冲击 15 / 1 / 0.7857（地，projectile） | `on_death` |
| `spitter` | 喷吐者 | 可用 | 75/0/0 | 1 | 150 | 轻 0 | 地 | 2.125 | 毒液喷吐 21（+9重） / 0.8 / 5（地、空，projectile） | `dot` |
| `fly_swarm` | 腐蝇群 | 可用 | 75/0/0 | 3 | 135 | 轻 0 | 空 | 3.125 | 腐蝇啃噬 15 / 0.6 / 2（地、空，projectile） | — |
| `spore_drifter` | 孢子漂浮体 | 可用 | 100/0/0 | 1 | 300 | 轻 0 | 空 | 1.625 | 孢子射击 30 / 0.86 / 7，溅射 1.0714（空，projectile） | `on_death` |
| `abomination` | 缝合巨尸 | 可用 | 175/0/0 | 1 | 900 | 重 3 | 地 | 1.75 | 巨尸劈砍 45 / 1 / 0.9286，溅射 1.0714（地，projectile） | — |
| `plague_herald` | 瘟疫使者 | 可用 | 125/0/0 | 1 | 200 | 轻 0 | 地 | 1.875 | 瘟疫支援（无普通攻击） 0 / 1 / 5（地，projectile） | `aura` |
| `gravedigger` | 掘墓人 | 可用 | 125/0/0 | 1 | 200 | 轻 0 | 地 | 1.875 | 复生支援（无普通攻击） 0 / 1 / 5（地，projectile） | `corpse_raise` |
| `brood_mother` | 腐化之母 | 可用 | 250/0/0 | 1 | 430 | 重 3 | 地 | 1.875 | 孵化支援（无普通攻击） 0 / 1 / 8（地，projectile） | `summon` |

## 中立结构 `neutral`

| ID | 名称 | 状态 | 价格 矿/气/核 | 每组 | 生命/护盾 | 护甲 | 层 | 速度 | 攻击模式 | 技能组件 |
|---|---|---|---|---:|---|---|---|---:|---|---|
| `gate_tower` | 基地防御模块 | 结构体 | 0/0/0 | 1 | 5000 | 重 0 | 地 | 0 | 基地防御光束 300 / 0 / 8（地、空，beam） | — |
| `treasury` | 宝库 | 结构体 | 0/0/0 | 1 | 5000/1000 | 重 3 | 地 | 0 | 宝库守卫炮 10 / 1 / 4.2857（地、空，projectile） | — |
| `tower` | 防御塔 | 结构体 | 500/0/0 | 1 | 1500 | 重 3 | 地 | 0 | 防御炮击 70 / 1.2 / 8.5714（地、空，projectile） | — |
