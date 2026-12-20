# 可复用技能配置（0.6.0）

> 当前规则 0.11.3：本文说明的机制仍是现行实现，文中数值是写作时的版本；当前数值以 `data/units.json` 与 [兵种数值总表](UNIT_TABLE.md) 为准。自动测试已迁移到当前规则并全部通过，见 [测试报告](TEST_REPORT.md)。

每个 `data/units.json` 兵种可添加 `skills` 字典。未配置技能时使用普通移动、索敌和攻击。技能实现位于 `scripts/skills/`；状态与计算属于模拟层，外观由 `main.gd` 绘制。

## 已支持的技能

| 配置键 | 用途 | 参数 |
| --- | --- | --- |
| `deployment` | 展开后攻击，收起后移动 | `deploy_seconds`、`pack_seconds`：转换秒数；`deploy_enemy_threshold`：立即展开人数阈值 X，需严格大于 X；`scan_seconds`：少量敌人连续两次确认间隔；`hold_range_multiplier`：检查外围接近敌人的射程倍率；`mode` 可选 `siege` 架设或 `burrow` 埋地，虫族完成埋地后自动隐形 |
| `line_attack` | 沿固定路径逐步推进，到达才伤害 | `pattern`：`forward`/`transverse`；`length`：路径长度，默认兵种 range；`speed`：传播速度；`half_width`：路径半宽；`effect`：`spike`/`beam` 外观 |
| `multi_attack` | 一次攻击分别打击多次，共享一次冷却 | `count`：次数，默认 1，巨像为 2 |
| `healing` | 跟随后排、躲避敌军、治疗友军 | `heal`：单次治疗；`follow_distance`：前排后方距离；`danger_distance`：敌军后方安全距离；使用兵种 range/interval 作为治疗距离/间隔 |
| `weapon_switch` | 多把武器，按目标自动切换（0.3.0） | `switch_seconds`：换武器耗时，期间不能开火；`weapons`：武器数组，每把可覆盖 `damage`、`bonus`、`interval`、`range`、`splash`、`target_layers`、`attacks_base`，并带 `id`、`label` |
| `regen` | 脱战后自动回血（0.3.0） | `delay`：最后一次受伤后多少秒开始；`per_second`：每秒回复生命 |
| `yamato` | 引导后的单体重炮 | `damage` 伤害，`range` 射程，`channel_seconds` 引导秒数，`cooldown_seconds` 冷却秒数，`min_target_hp` 立即选敌血盾门槛，`fallback_min_target_hp` 候补血盾门槛，`fallback_delay_seconds` 候补等待秒数 |

必填参数按表完整填写；仅 `line_attack.length`、`multi_attack.count` 有默认值。正向直线从自身向目标方向走满 length；横向直线以开火瞬间目标位置为中心，垂直于攻击方向。横向多击从两端交替起始，每条都走完全长。

`damage` 是每击伤害，`interval` 是整组攻击间隔，`range` 是启动攻击/锁定的距离。每条传播轨迹独立记录命中，不保证命中目标。没有 `line_attack` 的多重攻击会在开火步分别结算普通单体/溅射伤害；有此技能时使用传播判定，不使用 `splash` 圆形溅射。

## 多武器、回血与护盾（0.3.0）

`weapon_switch.gd`：索敌时用兵种顶层的 `range`、`target_layers`（应填写各武器的并集），选定目标后对每把能打该层的武器计算“预期每击伤害 ÷ 间隔”，取最高者，同分保留当前武器；没有敌军目标（攻击基地）时用第一把 `attacks_base` 不为 false 的武器。换到另一把武器后 `switch_seconds` 内不能开火，产生 `weapon_switch` 事件。合并后的武器按“兵种:序号”缓存在 `sim.mode_weapons`。以下是 0.3.0 特工换弹的历史配置。0.13.12 起该席位由幽灵接替，单一 C-10 步枪与两个主动技能分别配置。[幽灵与侦测](DESIGN.md#幽灵与侦测)

```json
"weapon_switch": {
  "switch_seconds": 1.5,
  "weapons": [
    { "id": "armor_piercing", "label": "穿甲弹", "damage": 30, "bonus": { "heavy": 60 }, "interval": 1.5 },
    { "id": "precision", "label": "狙击弹", "damage": 30, "bonus": { "light": 30 }, "interval": 1.07 }
  ]
}
```

`regen.gd`：单位最后一次受伤（`last_hit_tick`）`delay` 秒后，每步回复 `per_second × 0.05` 生命，封顶最大生命。蟑螂为 3 秒、20/秒；缝合巨尸为 5 秒、8/秒。

护盾不是技能，而是兵种顶层的 `shield` 数值，由 `shield.gd` 处理：出生时初始化；每击的加成后伤害先由护盾全额吸收（不减护甲值），溢出部分再减护甲值进入生命；距上次受伤 `rules.shield_regen_delay` 秒后按 `shield_regen_per_second` 恢复。治疗不恢复护盾。

## 兴奋剂与命中减速

特战队员和劫掠者共用 `stimulant` 组件。敌方可攻击目标（含敌方建筑和基地）进入武器射程时，步兵立即尝试注射，即使普通攻击仍在冷却。追向射程外的敌人时保留生命。施放前检查当前生命是否**严格高于两倍扣血量**以及上一针是否已经结束。

| 步兵 | 单次扣血 | 可施放生命 | 持续 / 冷却 | 攻速 / 移速 |
|---|---:|---:|---|---|
| 特战队员 | 10 | > 20 | 15 秒 / 15 秒 | ×1.5 / ×1.5 |
| 劫掠者 | 20 | > 40 | 15 秒 / 15 秒 | ×1.5 / ×1.5 |

每名步兵独立计时和扣血。效果到期且仍在交战时重新检查门槛；生命不足可以继续普通攻击。治疗后重新越过门槛即可在交战时注射。工作簿“技能参数”页的 `min_health_cost_multiplier` 乘以该单位的单次扣血量，得到施放血线。

`on_hit_slow.gd` 在命中时记录待施加状态，统一结算后开始影响后续移动。重复命中不叠乘，取最强减速和最晚到期时间；同配置命中即刷新两秒。若未来配置不同强度，同名减速当前也采用此合并规则。普通、多重、溅射、传播攻击都可携带；传播波保存发射时配置，允许发射者死亡后仍命中施加。不会影响基地或改变伤害。

这两项可与攻击类技能组合；治疗目前替代攻击流程，挂载兴奋剂不会自动给医疗兵生成施放行为。治疗单位仍可以被敌方减速。增益和减速倍率相乘，架设/埋地的禁止移动限制优先。

## 巨像的组合

```json
"skills": {
  "line_attack": {
    "pattern": "transverse",
    "length": 180,
    "speed": 180,
    "half_width": 14,
    "effect": "beam"
  },
  "multi_attack": { "count": 2 }
}
```

## 穿刺者的组合

穿刺者与坦克共用展开判断。穿刺者会发现 13.5 格内的敌人，只有 9 格射程内的可攻击目标才会触发埋地。中央井和已被摧毁的宝库只作为行军路点。射程内有至少 3 个有效目标，或能打到敌方基地时，立即开始埋地。只有 1 至 2 个目标时，间隔 0.5 秒的两次扫描必须看到同一个目标。等待确认期间丢失全部目标会清空记录并继续行进。

埋地耗时 1.5 秒。埋地过程中和完成后，只要射程内还有目标，或 10.8 格内有可攻击的敌人正在靠近，就会保持埋地。否则用 0.75 秒出土。地刺从自身出发，沿发射方向固定推进 9 格，约 0.485 秒走完全程。宽度仍为 1 格，沿途每个敌人最多命中一次。

以下摘录展示技能与武器参数的配置位置。

```json
{
  "skills": {
    "deployment": {
      "deploy_seconds": 1.5,
      "pack_seconds": 0.75,
      "deploy_enemy_threshold": 2,
      "scan_seconds": 0.5,
      "hold_range_multiplier": 1.2,
      "mode": "burrow"
    },
    "line_attack": {}
  },
  "attack_modes": [{
    "id": "lurker_spines",
    "range": 9,
    "delivery": {
      "type": "line",
      "pattern": "forward",
      "length": 9,
      "speed": 18.5714,
      "half_width": 0.5,
      "effect": "spike",
      "tracking": false
    }
  }]
}
```

给其他攻击兵种挂载 `deployment` 即可使用相同展开限制；给穿刺者增加 `multi_attack` 则可产生多条独立地刺。所有虫族兵种配置 `skills.deployment.mode = "burrow"` 后，完成埋地时自动隐形。埋地攻击保持隐形，开始出土时解除这项隐形。详见[随队侦测](DESIGN.md#随队侦测)。

### 寡妇雷的伏击隐形

给 `deployment` 的埋地模式设置 `cloak_when_ready = true`。埋地就绪和瞄准期间保持隐形。取消未发射的攻击不会显形。发射时记录隐形来源供地堡扫描判断，然后解除隐形，直至武器冷却结束。出土期间不享受这项隐形。

### 蟑螂的潜地移动与再生

`burrow_movement` 复用现有索敌和行军路线。入地、出土用时均为 0.8 秒，与动画共用进度。地表自然回复每秒 0.38 点。完全埋地后进入隐形和低仇恨状态，地下总回复每秒 25 点，不能攻击。

- 生命严格低于 15% 时，即使正在交战也尝试埋地。附近有可攻击目标时原地养伤，生命严格高于 80% 后才出土参战。
- 索敌范围内无可攻击目标且最近 1 秒没有交火或受伤时潜地行军。无敌人时养好伤也继续随队前进。通过 `formation_pace.burrowed_only` 仅在地下跟随 12 格内慢速友军，最高为自身基础速度 3 格/秒。
- 正常行军时，发现可攻击的敌人或敌方基地进入索敌距离就出土，当前距离为 6 格。养伤状态优先于接敌。

## 调度与扩展约束

1. `healing` 当前是替代攻击的支援行为，优先执行并结束该单位本步行为；不能通过同时配置其他技能得到“边治疗边攻击”或“架设后治疗”。
2. 普通攻击单位先索敌，再经过 `deployment` 的移动/开火限制；允许攻击敌军时先判断兴奋剂，再按增益倍率递减冷却。允许开火时消耗一次冷却，按 `multi_attack` 生成多击。已有展开状态只限制单位，已发出的攻击波仍继续。
3. 所有单位决定移动后，推进旧攻击波并判断命中。治疗、伤害、自身生命代价、减速和移动最终统一应用，保持双方同时行动；同一步各击分别产生 `attack_hit`，HP 使用总伤害结算。

新增兵种复用上述能力只需挂载配置，并补充价格/数值、UI 外观与 AI 选择。新增突进、隐身或变形等能力时，需要实现独立技能模块，并在生成单位、移动/索敌或攻击阶段接入相应调用，补充行为测试。任意填写一个新技能名不会自动获得功能，当前没有通用触发器或插件注册系统。

0.1.5 的顶层 `deploy_seconds` 等字段已迁至 `skills.deployment`，治疗字段迁至 `skills.healing`，`spike_speed`/`spike_half_width` 改为 `skills.line_attack.speed`/`half_width`。自定义旧兵种配置需一并迁移；规则版本 0.1.6 会拒绝旧版本战报重放。

## 大和炮

`yamato.gd` 在每步普通行动前检查技能状态。冷却就绪时，以目标当前生命值加当前护盾值为准。射程内有血盾达到 `min_target_hp` 的敌人时，立即开始引导，沿用普通单位优先于建筑、同类优先血盾最高者、同分取较小 ID 的规则。仅有血盾达到 `fallback_min_target_hp` 的候补目标时，开始等待 `fallback_delay_seconds` 秒。到时选择射程内当前血盾最高者。等待期间出现高门槛目标会立即引导。候补目标全部离场或跌破门槛会清除等待计时。

开始引导时记录 `yamato_target` 与开炮 tick，发出 `yamato_charge` 事件。引导期间及开炮当步，大和舰停止移动和普通攻击，普通武器冷却照常恢复。锁定后可追踪离开射程的目标。若目标死亡或不再可见，引导取消，下次选敌时即可重新引导。命中时经护盾与护甲结算 `damage`，发出 `attack_hit` 与 `yamato` 事件，然后开始冷却，冷却期间跳过选敌。

```json
"yamato": { "damage": 720, "range": 10, "channel_seconds": 2.0, "cooldown_seconds": 71.0, "min_target_hp": 300, "fallback_min_target_hp": 150, "fallback_delay_seconds": 0.5 }
```

## 解放者防卫扇区

飞行模式使用对空武器。准备对地架设时，解放者从自身指向最近可见的敌方地面部队，用该方向扫描防区。符合部署条件的那一刻锁定中线，以机体为扇尖，向两侧各展开 20°。从开始架设到收起完毕，中线保持固定。目标横向移出扇区后，解放者可以攻击扇区内的其他地面部队。下次架设时重新瞄准。

`skills.defender_zone` 复用部署状态机。`angle_degrees` 是扇区的总夹角，`mode_id` 指向“武器模式”页的防卫炮击，扇区半径取该武器的射程。部署扫描、开火、外围敌人接近时的保持判定以及战场显示共用同一方向。解放者全程属于空中单位。[兵种与武器数值](UNIT_TABLE.md#人族-terran)

```json
"defender_zone": {
  "deploy_seconds": 2.9,
  "pack_seconds": 1.5,
  "deploy_enemy_threshold": 2,
  "scan_seconds": 0.5,
  "hold_range_multiplier": 1.2,
  "mode": "defender",
  "shape": "sector",
  "angle_degrees": 40,
  "mode_id": "defender_cannon"
}
```

## 武器模式切换

weapon_switch.policy=air_superiority 用于雷神，preferred_layer=air 控制未锁定时优先对空，light_air_threshold=3 与 cluster_radius=2.5 控制成群轻甲模式。weapons 顺序为高爆单体对空、轻甲溅射对空、后备对地。数值与边界见 [WORLD_UNITS.md](WORLD_UNITS.md)。

spawn_count 与 size 是单位基础字段，而不是需要单独调度的技能；各个个体仍独立使用自己的技能和状态。

## 兵种技能实现

各兵种技能的行为、状态和召唤时序见 [ROSTER_SKILLS.md](ROSTER_SKILLS.md)。当前所有可购买兵种均为 ready，已没有 stub 兵种。

## 当前组件接口

0.6.0 保持本文配置键兼容。每个键对应独立实例类，具体状态归属、调用顺序与复用示例见 [SKILL_COMPONENTS.md](SKILL_COMPONENTS.md)；此前的集合脚本名为历史说明。
