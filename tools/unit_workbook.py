#!/usr/bin/env python3
"""当前兵种工作簿：生成需 openpyxl，读取和导入只用标准库。"""
import copy
import json
import math
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_WORKBOOK = ROOT / 'data' / 'units' / '兵种配置.xlsx'
ATTACK_TYPES = ('projectile','beam','line','cone')
FLIGHT_TYPES = ('contact','fixed','distance')
LABELS = dict(zip(
    'id name race cost spawn_count hp shield shield_armor energy initial_energy armor_type armor damage interval range speed splash splash_multiplier size collision_radius separate_when_stopped bonus target_layers targetable_layers layer tags unit_type damage_type windup backswing health_regen health_regen_delay shield_regen shield_regen_delay energy_regen energy_regen_delay attacks_base attacks_structures structure status symbol color role counter requires sc2'.split(),
    '内部ID 显示名称 种族 每组价格 每组数量 生命上限 护盾上限 护盾护甲 能量上限 初始能量 护甲类型 护甲值 基础伤害 攻击间隔秒 射程格 移速格每秒 溅射半径 次目标伤害倍率 模型尺寸宽高 碰撞半径 停步分散 对甲额外伤害 攻击目标层 可被攻击层 自身层级 单位标签 单位类型 伤害类型 前摇秒 后摇秒 每秒回血 回血延迟秒 每秒回盾 回盾延迟秒 每秒回能 回能延迟秒 可攻击基地 可攻击建筑 是否建筑 实装状态 符号 颜色 定位 特点 前置兵种 星际原型'.split()))
# 伤害类型仍供内部减甲规则使用，编辑表改展示每轮命中次数。
LABELS.pop('damage_type', None)
LABELS['available']='可进入游戏（false暂时停用）'
LABELS['hit_count']='每轮命中次数'
LABELS['damage']='每段基础伤害'
LABELS['primary_mode']='默认攻击模式ID'
LABELS.update(food='补给占用（每名）',roster_limit='每方限购组数',evolution='可进化为（兵种ID）',evolution_cost='单只进化费用（矿）')
LABELS['collision_radius']='碰撞半径（最终值）'
LABELS.update(portrait='复用招募肖像',gas_cost='每组瓦斯价格',core_cost='每组灵核价格',source_profile='参考配置来源')
LABELS.update(splash_inner_ratio='溅射内圈半径比例',splash_inner_multiplier='溅射内圈伤害倍率')
LABELS.update(bonus_tags='按单位标签额外伤害',shield_bonus='仅对护盾额外伤害',range_from_edge='按双方碰撞边缘量射程',pending='未研究或待实现项目')
PARAM_LABELS = {
    'air_share_threshold':'上波对地空军占作战矿值的比例门槛（0～1）','min_hp':'目标当前生命下限',
    'damage_reduction':'空中武器减伤比例（0～1）','search_radius':'检查施法人数的半径（格）',
    'hatch_delay':'产卵至孵化的时间（秒）',
    'cloak_when_ready':'埋地时武器就绪隐形，发射后冷却期间显形',
    'retreat_ratio':'避战埋地生命比例（严格低于）','rejoin_ratio':'恢复参战生命比例（严格高于）',
    'burrow_regen':'地下每秒总回血','disengage_seconds':'脱战等待（秒）',
    'transition_seconds':'埋地或出土耗时（秒）','burrowed_only':'仅在地下跟随部队限速',
    'activation_energy':'开启所需能量（须超过此值）','ally_range':'寻找交战友军的半径（格）','charges':'每个单位可施放次数',
    'upgrade_cost':'每级升级费用（矿）','max_level':'最高等级','max_level_health_regen':'满级每秒回血',
    'min_level':'解锁所需等级','range_bonus':'侦测半径超过主武器射程的距离（格）','linger':'离开扫描区域后继续显形（秒）',
    'prefer_retaliators':'优先选择能反击自身的敌人','retarget_on_higher_priority':'发现更高优先目标时转火',
    'deployed_radius':'驻留侦测半径（格）','morph_seconds':'进出监察形态用时（秒）',
    'deploy_enemy_range':'展开时的敌军距离（格）','deploy_ally_range':'展开时的友军距离（格）',
    'release_enemy_range':'保持监察所需敌军距离（格）','release_ally_range':'保持监察所需友军距离（格）',
    'launch_speed':'弹体初速（格/秒）','armor_reduction':'削减的生命与护盾护甲',
    'max_projectile_damage':'拦截伤害上限（严格小于）','lifetime':'召唤物存续时间（秒）',
    'cast_priority':'施法优先级（数字越小越优先）','energy_per_health':'每消耗1点生命恢复的能量',
    'ground_standoff':'对地施法停驻距离（格）','hidden_in_summary':'在招募技能简介中隐藏',
    'minimum_food':'目标最低补给','min_food':'目标最低补给','min_targets':'至少命中目标数',
    'trigger_weapon':'触发本技能的武器ID','mode_id':'使用的武器ID','mode_ids':'武器ID列表',
    'minimum_energy':'启动所需能量','energy_per_second':'每秒能耗','healing_per_second':'每秒自愈',
    'range_loss':'减少射程（格）','min_distance':'最短施法距离（格）','pull_duration':'拖拽时长（秒）',
    'tongue_speed':'舌头速度（格/秒）','immunity_seconds':'重复施法免疫时间（秒）',
    'min_health_or_shield':'目标生命或护盾最低值','health_ratio':'触发时生命比例上限',
    'min_max_health':'目标生命上限最低值','pulse_damage':'每次脉冲伤害','pulse_heal':'每次持续治疗量',
    'period':'作用周期（秒）','pulses':'作用次数','min_vital':'生命或护盾最低值',
    'draw_fire':'吸引火力','scan_range':'扫描半径（格）','damage_multiplier':'承伤倍率',
    'move_factor':'移动速度倍率','attack_factor':'攻击速度倍率','radius':'作用半径（格）',
    'scatter_radius':'散布半径（格）','search_range':'搜索距离（格）','scatter':'横向散布（格）',
    'reservation_seconds':'友军预留目标时长（秒）','acceleration':'弹体加速度（格/秒²）','max_speed':'弹体速度上限（格/秒）',
    'target_kind':'变形后的兵种ID', 'escort_speed':'随队移速上限（格/秒）',
    'acquire_range':'自动选取目标半径（格）', 'secondary_range':'副束搜索半径（格）', 'scan_interval':'副束扫描间隔（秒）',
    'max_targets':'同时作用目标上限', 'start_energy':'启动所需最低能量', 'sustain_energy':'维持所需最低能量',
    'energy_cost':'每次生效消耗的能量', 'follow_distance':'跟随前排的距离（格）', 'danger_distance':'与威胁保持的距离（格）',
    'attack_speed_multiplier':'炮位常驻攻速倍率',
    'max_health_ratio':'可恢复至最大生命的比例', 'weapon_modes':'可触发的武器模式', 'exclude_tags':'免疫此效果的目标标签',
    'strike_offsets':'各段出手时刻（秒）','armor_multiplier':'护甲减免倍率','splash_rings':'溅射分圈',
    'splash_target_radius_limit':'仅受直击的主目标碰撞半径下限（格，0 表示不限）',
    'launch_delay':'投射前延迟（秒）','shade_speed':'支援投影速度（格/秒）','contact_range':'投影遇敌半径（格）',
    'retreat_shield_threshold':'触发后撤的护盾下限（低于时触发）','retreat_cooldown':'后撤冷却（秒）','retreat_distance':'后撤距离（格）',
    'retreat_speed':'后撤投影速度（格/秒）','attacker_range':'触发后撤的地面攻击者范围（格）',
    'speed_maximum':'交战速度上限','health_cost':'固定扣血量','shield_threshold':'触发护盾阈值','armor_override':'部署后生命护甲',
    'shield_armor_buff':'临时护盾护甲','damage_trigger':'仅受伤后触发','initial_cooldown':'初始冷却',
    'healing':'治疗量','tick_interval':'光束结算间隔（秒）','switch_delay':'切换目标等待（秒）','attack_duration':'本轮持续/光束面板周期（秒）','delivery':'攻击行为','seconds':'固定弹道耗时（秒）','tracking':'弹道跟踪目标','continue_on_target_death':'目标死亡后继续打完本轮','type':'攻击类型（projectile/beam/line/cone）','flight':'射弹飞行方式（contact/fixed/distance）','label':'攻击模式名称','id':'模式ID（勿改）','damage_type':'伤害类型',
    'shield_bonus':'仅对护盾额外伤害','structure_damage':'对建筑伤害','blast_edge_padding':'自爆超出自身碰撞边缘的距离（格）','range_from_edge':'按双方碰撞边缘量射程',
    'hit_count':'每轮命中次数', 'preferred_distance':'期望距离（格）', 'single_target_limit':'移动追击敌人数上限',
    'damage':'基础伤害', 'heavy':'重甲额外伤害', 'light':'轻甲额外伤害',
    'range':'射程（格）', 'interval':'攻击间隔（秒）', 'splash':'溅射半径（格）',
    'splash_multiplier':'次目标伤害倍率', 'length':'传播长度（格）', 'speed':'传播速度（格/秒）',
    'splash_inner_ratio':'内圈占总半径比例', 'splash_inner_multiplier':'内圈伤害倍率',
    'half_width':'攻击半宽（格）', 'duration':'持续时间（秒）', 'duration_seconds':'持续时间（秒）',
    'health_cost_ratio':'最大生命消耗比例', 'min_health_cost_multiplier':'施放时生命须严格高于消耗的倍数',
    'display_name':'技能显示名称', 'attack_multiplier':'攻速倍率', 'speed_multiplier':'移速倍率',
    'deploy_seconds':'架设/埋地耗时（秒）', 'pack_seconds':'收起耗时（秒）',
    'deploy_enemy_threshold':'立即部署人数阈值（需大于）', 'scan_seconds':'扫描间隔（秒）',
    'hold_range_multiplier':'部署保持外围倍率', 'mobile_can_attack':'未部署可攻击',
    'cooldown':'冷却（秒）', 'cooldown_seconds':'冷却（秒）', 'channel_seconds':'引导时间（秒）',
    'min_target_hp':'目标最低当前生命+护盾', 'angle_degrees':'扇形角度', 'heal':'每次治疗量',
    'fallback_min_target_hp':'候补目标最低当前生命+护盾', 'fallback_delay_seconds':'选择候补目标前等待（秒）',
    'switch_seconds':'切换耗时（秒）', 'count':'数量（炮位/技能）', 'light_air_threshold':'轻甲空军数量阈值',
    'pass_distance':'掠袭航段半长度（格）', 'lateral_spread':'航段随机横向偏移上限（格）',
    'approach_angle_degrees':'下一航段偏转上限（度）', 'turn_rate_degrees':'最大转向速度（度/秒）',
    'arrival_radius':'航点到达容差下限（格）', 'follow_radius':'待命跟随范围（格）',
}


# 加减量字段可以为负（如跳虫交战机动 speed_bonus -0.5507）；运行时由 combat_mobility 把最终速度钳到 0 以上。
SIGNED_KEYS = {'speed_bonus'}


def kind(value):
    if isinstance(value, bool): return 'bool'
    if isinstance(value, (int, float)): return 'number'
    if isinstance(value, str): return 'text'
    return 'json'


def encode(value):
    return json.dumps(value, ensure_ascii=False) if kind(value) in ('bool', 'json') else value


def decode(raw, expected, where, signed=False):
    if isinstance(raw, tuple): raise ValueError(where + '：不支持公式、日期或错误值，请粘贴为值。')
    text = str(raw).strip()
    if expected == 'text': return str(raw)
    if not text: raise ValueError(where + '：数值/布尔/JSON 不能为空。')
    if expected == 'number':
        try: value = float(text)
        except ValueError: raise ValueError(where + '：请填数字。')
        if not math.isfinite(value): raise ValueError(where + '：须为有限数。')
        if value < 0 and not signed: raise ValueError(where + '：须为非负有限数。')
        return int(value) if value.is_integer() else value
    if expected == 'bool':
        if text.lower() not in ('true', 'false'): raise ValueError(where + '：填 true 或 false。')
        return text.lower() == 'true'
    try: return json.loads(text, parse_constant=lambda s: (_ for _ in ()).throw(ValueError(s)))
    except ValueError: raise ValueError(where + '：请填合法 JSON。')


def keep_precision(value, original):
    """Excel 只保留约 15 位有效数字；与快照仅差舍入误差的数值保留原值，避免未编辑的格子产生变更。"""
    if kind(value) == kind(original) == 'number' and value != original and math.isclose(value, original, rel_tol=1e-12, abs_tol=0.0):
        return original
    return value


def leaves(value, path=()):
    if isinstance(value, dict) and value:
        for key, item in value.items(): yield from leaves(item, path + (str(key),))
    elif isinstance(value, list) and value:
        for i, item in enumerate(value): yield from leaves(item, path + (str(i),))
    else: yield path, value


def set_path(unit, path, value):
    node = unit
    for part in path[:-1]: node = node[int(part)] if isinstance(node, list) else node[part]
    if isinstance(node, list): node[int(path[-1])] = value
    else: node[path[-1]] = value


def is_weapon(path):
    return path[0]=='attack_modes' or 'weapon' in path or 'weapons' in path


def allows_negative(path):
    return path[-1] in SIGNED_KEYS or (len(path) > 1 and path[-2] in ('bonus', 'bonus_tags') and is_weapon(path))


def validate(units):
    for uid, unit in units.items():
        where = uid + '：'
        if 'evolution' in unit or 'evolution_cost' in unit:
            target = unit.get('evolution')
            if not isinstance(target,str) or target not in units or target == uid:
                raise ValueError(where+'进化目标须为另一个已存在的兵种 ID。')
            if units[target].get('race') != unit.get('race') or units[target].get('structure') or units[target].get('status') == 'summoned':
                raise ValueError(where+'进化目标须为同族作战或支援兵种。')
            if type(unit.get('evolution_cost')) is not int or unit['evolution_cost'] <= 0:
                raise ValueError(where+'单只进化费用须为正整数。')
        if 'roster_limit' in unit and (type(unit['roster_limit']) is not int or unit['roster_limit'] < 1):
            raise ValueError(where+'每方限购组数须为正整数。')
        if type(unit.get('hp')) is not int or unit['hp'] <= 0:
            raise ValueError(where + '生命上限 hp 必须为正整数。')
        for key in ('cost', 'spawn_count', 'gas_cost', 'core_cost'):
            val = unit.get(key, 0 if key in ('gas_cost','core_cost') else 1)
            if not isinstance(val, (int, float)) or isinstance(val, bool) or int(val) != val or val < (0 if key in ('gas_cost','core_cost') or (key == 'cost' and (unit.get('structure') or unit.get('status')=='summoned')) else 1):
                raise ValueError(where + key + ' 必须为整数，兵种价格/数量须为正。')
        modes=unit.get('attack_modes',[])
        if 'attack_modes' in unit and (not isinstance(modes,list) or not modes or any(not isinstance(m,dict) for m in modes)):
            raise ValueError(where+'必须显式保留至少一种攻击/支援模式。')
        if modes:
            if any(key in unit for key in ('damage','bonus','bonus_tags','damage_type','hit_count','range','interval','splash','target_layers')):raise ValueError(where+'武器字段应只填写在attack_modes内，不能与单位顶层重复。')
            ids=[m.get('id') for m in modes]
            if len(ids)!=len(set(ids)) or not all(isinstance(x,str) and x for x in ids) or unit.get('primary_mode') not in ids:raise ValueError(where+'攻击模式ID重复、为空或默认模式不存在。')
            for m in modes:
                if not m.get('label') or m.get('interval',0)<0 or m.get('attack_duration',0)<=0:raise ValueError(where+'每个攻击模式需要名称、正持续时间和非负间隔。')
                if not isinstance(m.get('bonus',{}),dict) or not isinstance(m.get('bonus_tags',{}),dict):raise ValueError(where+'模式加成须为对象。')
                for field in ('damage','range','interval','attack_duration'):
                    if not isinstance(m.get(field),(int,float)) or isinstance(m[field],bool):raise ValueError(where+'模式'+field+'须为数值。')
                for field in ('bonus','bonus_tags'):
                    if any(not isinstance(v,(int,float)) or isinstance(v,bool) for v in m.get(field,{}).values()):raise ValueError(where+'模式加成须为数值对象。')
                if any(not isinstance(t,(int,float)) or t<0 or t>m['attack_duration'] for t in m.get('strike_offsets',[])):raise ValueError(where+'分段出手时刻须在本轮持续时间以内。')
                if m.get('strike_offsets') and (len(m['strike_offsets'])!=m.get('hit_count',1) or m['strike_offsets']!=sorted(m['strike_offsets'])):raise ValueError(where+'分段时间表须按顺序排列且数量等于段数。')
                if m.get('damage_type') not in ('physical','spell','true'):raise ValueError(where+'攻击模式伤害类型无效。')
                layers=m.get('target_layers',[])
                if not layers or any(x not in ('ground','air') for x in layers):raise ValueError(where+'攻击模式目标层无效。')
                delivery=m.get('delivery',{}); typ=delivery.get('type')
                if typ not in ATTACK_TYPES:raise ValueError(where+'攻击类型须为 projectile（射弹）、beam（激光）、line（直线推进）或 cone（瞬发扇形）。')
                if typ!='beam' and m['interval']<=0:raise ValueError(where+'非光束攻击的轮后间隔必须大于0。')
                if typ=='beam':
                    if delivery.get('tick_interval',0)<=0 or delivery.get('switch_delay',0)<0:raise ValueError(where+'光束结算间隔或切换延时无效。')
                    if abs(m['attack_duration']-delivery['tick_interval'])>0.000001 or m.get('hit_count',1)!=1:raise ValueError(where+'光束每个面板周期完整结算一次，段数为1，结算间隔须等于面板周期。')
                    if m['interval']!=0:raise ValueError(where+'连续光束的轮后间隔为0，改用switch_delay控制切换目标等待。')
                flight=delivery.get('flight')
                if typ=='projectile' and flight not in FLIGHT_TYPES:raise ValueError(where+'射弹飞行方式须为contact/fixed/distance。')
                if typ=='projectile' and flight=='fixed' and ('seconds' not in delivery or delivery['seconds']<0):raise ValueError(where+'固定弹道需要非负seconds。')
                if (typ=='line' or (typ=='projectile' and flight=='distance')) and delivery.get('speed',0)<=0:raise ValueError(where+'弹道速度必须大于0。')
                if typ=='line' and (delivery.get('length',0)<=0 or delivery.get('half_width',0)<=0 or delivery.get('pattern') not in ('forward','transverse')):raise ValueError(where+'传播弹道的长度、半宽或形状无效。')
                if typ=='cone':
                    for key in ('length','angle_degrees'):
                        value=delivery.get(key)
                        if isinstance(value,bool) or not isinstance(value,(int,float)) or not math.isfinite(value) or value<=0:
                            raise ValueError(where+'瞬发扇形的长度与角度必须是正数。')
                    if delivery['angle_degrees']>360:raise ValueError(where+'扇形角度不能超过360度。')
            skills=unit.get('skills',{})
            references=list(skills.get('weapon_switch',{}).get('mode_ids',[]))
            if 'ammo_reserve' in skills:
                references.append(skills['ammo_reserve'].get('mode_id'))
            for key in ('deployment','defender_zone','void_ray'):
                if 'mode_id' in skills.get(key,{}):references.append(skills[key]['mode_id'])
            references.extend(g['mode_id'] for g in skills.get('independent_weapons',{}).get('weapons',[]) if 'mode_id' in g)
            if any(x not in ids for x in references):raise ValueError(where+'技能引用了不存在的攻击模式。')
        for key, choices in [('race', ('terran','zerg','protoss','blight','neutral')), ('armor_type', ('none','light','heavy','special')), ('layer', ('ground','air')), ('status', ('ready','stub','summoned')), ('damage_type', ('physical','spell','true'))]:
            if key in unit and unit[key] not in choices: raise ValueError(where + key + ' 枚举值无效。')
        if 'available' in unit and not isinstance(unit['available'],bool): raise ValueError(where+'available 必须为布尔值。')
        if not unit.get('name') or not re.fullmatch('[0-9a-fA-F]{6}', str(unit.get('color',''))): raise ValueError(where + '名称或颜色无效。')
        if len(str(unit.get('symbol',''))) != 1: raise ValueError(where + 'symbol 必须为单字符。')
        if not isinstance(unit.get('skills',{}), dict): raise ValueError(where + 'skills 须为对象。')
        upgrades = unit.get('skills',{}).get('tower_upgrades')
        if upgrades is not None:
            max_level = upgrades.get('max_level')
            if type(max_level) is not int or max_level < 1:
                raise ValueError(where+'防御塔最高等级须为正整数。')
            if type(upgrades.get('upgrade_cost')) is not int or upgrades['upgrade_cost'] < 0:
                raise ValueError(where+'防御塔升级费用须为非负整数。')
            min_level = unit['skills'].get('detector',{}).get('min_level',1)
            if type(min_level) is not int or not 1 <= min_level <= max_level:
                raise ValueError(where+'侦测解锁等级须在1至最高等级之间。')
            for group in unit['skills'].get('independent_weapons',{}).get('weapons',[]):
                if 'unlock_levels' not in group: continue
                levels = group['unlock_levels']
                if not isinstance(levels,list) or len(levels) != group.get('count'):
                    raise ValueError(where+'每个独立炮位都须有一个解锁等级。')
                if any(type(level) is not int or not 1 <= level <= max_level for level in levels):
                    raise ValueError(where+'炮位解锁等级须在1至最高等级之间。')
        skills = unit.get('skills', {})
        if 'infested_hatch' in skills:
            egg = skills['infested_hatch']
            if units.get(egg.get('kind'), {}).get('status') != 'summoned':
                raise ValueError(where + '孵化目标必须为已配置的召唤物。')
            if egg.get('lifetime', 0) <= 0:
                raise ValueError(where + '孵化后的寿命必须大于 0。')
        for skill in ('fungal_growth', 'neural_parasite', 'microbial_shroud'):
            if skill in skills and skills[skill].get('duration', 0) <= 0:
                raise ValueError(where + skill + ' 持续时间必须大于 0。')
        if 'neural_parasite' in skills and skills['neural_parasite']['search_range'] < skills['neural_parasite']['range']:
            raise ValueError(where + '神经寄生搜索距离不能小于施法距离。')
        burrow = skills.get('burrow_movement')
        if burrow is not None:
            for key in ('retreat_ratio', 'rejoin_ratio', 'burrow_regen', 'transition_seconds', 'disengage_seconds'):
                if kind(burrow.get(key)) != 'number':
                    raise ValueError(where + '潜地参数 ' + key + ' 必须填写数字。')
            if not 0 < burrow['retreat_ratio'] < burrow['rejoin_ratio'] < 1:
                raise ValueError(where + '埋地和参战生命比例须满足 0 < 埋地比例 < 参战比例 < 1。')
            if burrow['transition_seconds'] <= 0 or burrow['burrow_regen'] <= 0:
                raise ValueError(where + '埋地时间和地下每秒回血必须大于 0。')
        morph = unit.get('skills', {}).get('proximity_morph')
        if morph is not None:
            target = morph.get('target_kind')
            if target not in units or target == uid:
                raise ValueError(where+'变形目标须引用另一个已有的兵种ID。')
            for key in ('duration', 'escort_speed'):
                value = morph.get(key)
                if not isinstance(value, (int, float)) or isinstance(value, bool) or not math.isfinite(value) or value <= 0:
                    raise ValueError(where+'变形耗时与随队速度上限须为有限的正数。')
        for path, value in leaves(unit):
            key = path[-1]
            if key == 'min_health_cost_multiplier' and (not isinstance(value,(int,float)) or isinstance(value,bool) or value < 1):
                raise ValueError(where + '/'.join(path) + ' 须为不小于1的生命消耗倍数。')
            if isinstance(value, (int,float)) and not isinstance(value,bool) and (not math.isfinite(value) or (value < 0 and not allows_negative(path))): raise ValueError(where + '/'.join(path) + ' 须为非负有限数。')
            if key in ('interval','speed','projectile_speed','scan_seconds','scan_interval','length') and isinstance(value,(int,float)) and value <= 0 and path[0]=='skills': raise ValueError(where + '/'.join(path) + ' 必须大于 0。')
            if len(path)>1 and path[-2] in ('target_layers','targetable_layers') and value not in ('ground','air'): raise ValueError(where + '/'.join(path) + ' 只能填 ground/air。')
            if key in ('hit_count','max_targets','min_targets','charges','single_target_limit','count','max_count','bounces','max_stacks','deploy_enemy_threshold','light_air_threshold','default_index') and (not isinstance(value,(int,float)) or isinstance(value,bool) or int(value)!=value): raise ValueError(where + '/'.join(path) + ' 必须为整数。')
            if key in ('hit_count','max_targets','min_targets') and value<1: raise ValueError(where + '/'.join(path) + ' 必须至少为1。')
            if key in ('splash_multiplier','splash_inner_ratio','splash_inner_multiplier','health_cost_ratio','max_health_ratio','air_share_threshold','damage_reduction') and not 0 <= value <= 1: raise ValueError(where + '/'.join(path) + ' 应在 0～1 之间。')
        for key in ('size',):
            val = unit.get(key,[1,1])
            if not isinstance(val,list) or len(val)!=2 or any(not isinstance(x,(int,float)) or isinstance(x,bool) or x<=0 for x in val): raise ValueError(where + 'size 须为两个正数的 JSON 数组。')
        for key in ('target_layers','targetable_layers'):
            if key in unit and (not isinstance(unit[key],list) or not unit[key] or any(x not in ('ground','air') for x in unit[key])): raise ValueError(where + key + ' 须为 ground/air 的非空 JSON 数组。')
        if not isinstance(unit.get('bonus',{}),dict) or any(not isinstance(v,(int,float)) or isinstance(v,bool) for v in unit.get('bonus',{}).values()): raise ValueError(where + 'bonus 须为数值对象。')
        for key in ('tags','requires'):
            if key in unit and (not isinstance(unit[key],list) or any(not isinstance(x,str) for x in unit[key])): raise ValueError(where + key + ' 须为文字数组。')


def merge_edits(base, edited, current, path=''):
    """仅应用用户相对导出快照的编辑；保留随后代码变更，同字段并发修改报冲突。"""
    if edited == base: return copy.deepcopy(current)
    if current == base or current == edited: return copy.deepcopy(edited)
    if all(isinstance(x,dict) for x in (base,edited,current)):
        result = copy.deepcopy(current)
        for key in edited:
            if key not in base:
                if key in current and current[key] != edited[key]: raise ValueError('并发修改冲突：'+path+'/'+key)
                result[key]=copy.deepcopy(edited[key])
            elif key in current: result[key]=merge_edits(base[key],edited[key],current[key],path+'/'+key)
            elif edited[key]!=base[key]: raise ValueError('字段已被代码删除：'+path+'/'+key)
        return result
    raise ValueError('表格和代码修改了同一字段：'+path+'；请刷新表格后重新填写。')


def parse_workbook(path, current, read_rows):
    source = read_rows(path, '源数据')
    base = {}
    for n,cells in source.items():
        if n > 1 and cells.get('A'): base[str(cells['A'])]=json.loads(cells['B'])
    if not base: raise ValueError('源数据快照为空，请使用完整工作簿。')
    edited=copy.deepcopy(base)
    try:
        review_rows=read_rows(path,'待确认字段')
    except ValueError as error:
        if '找不到“待确认字段”' not in str(error):raise
        review_rows={}
    review_keys={(str(c.get('A','')),str(c.get('B',''))) for n,c in review_rows.items() if n>1 and c.get('A')}
    touched={}
    rows=read_rows(path,'兵种属性')
    headers=rows[2]
    if len(set(headers.values()))!=len(headers) or 'id' not in headers.values(): raise ValueError('兵种属性字段缺失或重复。')
    samples={k:v for u in base.values() for k,v in u.items() if k not in ('skills','attack_modes')}
    if not set(headers.values()).issubset(set(samples)|{'id'}): raise ValueError('存在未知属性列。')
    seen=set()
    for n,cells in rows.items():
        if n <= 2 or not any(v!='' for v in cells.values()): continue
        if any(v!='' for c,v in cells.items() if c not in headers): raise ValueError('兵种属性：字段范围外有内容。')
        uid=str(next((cells.get(c,'') for c,k in headers.items() if k=='id'),''))
        if uid not in base or uid in seen: raise ValueError('未知或重复兵种 ID：'+uid+'；新增兵种请先由开发者接入。')
        seen.add(uid)
        expected=set(base[uid])-{'skills','attack_modes','damage_type'}
        if not expected.issubset(set(headers.values())): raise ValueError(uid+'：属性列被删除。')
        for col,key in headers.items():
            if key=='id': continue
            raw=cells.get(col,'')
            if key not in base[uid]:
                if raw!='':
                    value=decode(raw,kind(samples[key]),'兵种属性第%d行 %s'%(n,key))
                    if type(value)!=type(samples[key]) and not (kind(value)==kind(samples[key])=='number'): raise ValueError(uid+'：'+key+' 类型错误。')
                    edited[uid][key]=value
                continue
            if raw=='' and (uid,key) in review_keys:continue
            value=keep_precision(decode(raw,kind(base[uid][key]),'兵种属性第%d行 %s'%(n,key)),base[uid][key])
            if type(value)!=type(base[uid][key]) and not (kind(value)==kind(base[uid][key])=='number'): raise ValueError(uid+'：'+key+' 类型错误。')
            edited[uid][key]=value
            touched[(uid,key)]=value
    if seen!=set(base): raise ValueError('不能删除兵种数据行或更改 ID。')
    expected={(uid,'/'.join(p)):v for uid,u in base.items() for key in ('skills','attack_modes') if key in u for p,v in leaves(u[key],(key,))}
    seen=set()
    for sheet in ('武器模式','技能参数'):
        for n,cells in read_rows(path,sheet).items():
            if n<=2 or not any(v!='' for v in cells.values()): continue
            uid,p=str(cells.get('A','')),str(cells.get('D',''))
            key=(uid,p)
            if key not in expected or key in seen: raise ValueError(sheet+'：未知或重复参数 '+uid+'/'+p)
            seen.add(key)
            if cells.get('F','')=='' and key in review_keys:continue
            value=keep_precision(decode(cells.get('F',''),kind(expected[key]),sheet+'第%d行 %s/%s'%(n,uid,p),allows_negative(p.split('/'))),expected[key])
            if type(value)!=type(expected[key]) and not (kind(value)==kind(expected[key])=='number'): raise ValueError(uid+'/'+p+' 类型错误。')
            set_path(edited[uid],p.split('/'),value)
            touched[key]=value
    if seen!=set(expected): raise ValueError('不能删除技能或武器参数行，请修改值；机制增删由开发者处理。')
    if review_keys:
        for n,cells in read_rows(path,'待确认清单').items():
            if n<=2 or cells.get('D','')=='':continue
            uid,p=str(cells.get('A','')),str(cells.get('C',''))
            if (uid,p) not in review_keys:raise ValueError('待确认清单：未知字段 '+uid+'/'+p)
            original=base[uid]
            for part in p.split('/'):original=original[int(part)] if isinstance(original,list) else original[part]
            value=keep_precision(decode(cells['D'],kind(original),'待确认清单第%d行 %s/%s'%(n,uid,p),allows_negative(p.split('/'))),original)
            if type(value)!=type(original) and not (kind(value)==kind(original)=='number'):raise ValueError('待确认清单：类型错误 '+uid+'/'+p)
            if (uid,p) in touched and touched[(uid,p)]!=value:raise ValueError('同一字段在属性/技能页和待确认清单填了不同值：'+uid+'/'+p)
            set_path(edited[uid],p.split('/'),value)
    result=merge_edits(base,edited,current['units'])
    validate(result)
    return result


def export_workbook(source=ROOT/'data/units.json', destination=DEFAULT_WORKBOOK):
    # 仅生成工具需要 openpyxl；导入路径不会加载此依赖。
    from openpyxl import Workbook
    from openpyxl.styles import Font, PatternFill, Alignment
    from openpyxl.comments import Comment
    from openpyxl.worksheet.datavalidation import DataValidation
    data=json.loads(source.read_text(encoding='utf-8'))
    units=data['units']
    reference_path=source.parent/'units'/'sc2_reference.json'
    reference=json.loads(reference_path.read_text(encoding='utf-8')) if reference_path.exists() else {}
    reviews={(r['id'],r['path']):r for r in reference.get('review',[])}
    wb=Workbook()
    wb.remove(wb.active)
    guide=wb.create_sheet('填写说明')
    notes=[['FightParty 兵种数值表', '源码版本 '+data.get('version','')],
        ['编辑流程','修改下方三页并保存 → 在项目根目录执行 python tools/import_units.py；或把文件交给 AI 导入。'],
        ['审核标记','黄色空白=待确认，灰色空白=不适用。批注记录当前游戏兼容值，空白导入不会写0。可在原页或待确认清单D列填写，勿填两个不同值。'],
        ['数据口径','0.11.0起按沙漠风暴明确配置覆盖旧数值。价格按组填写；采用原图定价时为单价×每组人数。恶火、恶蝠、特战队员、跳虫、蟑螂、刺蛇、先锋按项目指定组价。先锋的生命和护盾按单名填写。未覆盖项保留项目回退值，不代表已还原原版继承。详见沙漠风暴来源/待确认页。'],
        ['技能核对','该页保留旧原版原型资料；本版实际覆盖和未齐效果链见沙漠风暴来源/待确认。填数字不会自动实现技能。'],
        ['兵种属性','一行一个单位。价格按组，生命上限按单体填写正整数，伤害按单体填写。间隔单位秒，射程单位格。'],
        ['虫族进化','在原兵种行填写目标 ID（evolution）和单只进化费用（evolution_cost）。每进化 1 只扣一次费用。目标兵种只能通过进化获得，目标行的每组价格不参与扣费。'],
        ['武器模式','每个兵种均显式列出攻击模式；伤害、加成、目标层、射程、每轮段数、出手持续时间、轮后间隔和弹道属于模式，单位属性不再重复保存武器值。技能通过mode_id引用。'],
        ['技能参数','一行一个参数；布尔填 true/false；倍率 1.3 表示增加30%，0.5 表示一半。'],
        ['编辑范围','只改属性数据格或参数页 F 列“数值”；保留英文列名、ID、路径、全部数据行及源数据页。支持筛选和整行排序。'],
        ['碰撞体积','collision_radius 填最终圆半径，直径等于半径的 2 倍。空军初始半径取模型长边的 40%，如医疗运输机模型 1.6×1.6 格，半径 0.64 格。地面特战队员模型 0.8×0.8 格，半径 0.3 格。修改模型尺寸后可独立调整半径。'],
        ['复杂字段','size 填 [宽,高]；bonus 填 {"heavy":14}；tags/target_layers 等为 JSON 数组，文字用英文双引号。'],
        ['空白与公式','属性空白表示未配置，可按相同列其他单位的格式补值；不支持公式，请粘贴为值。新增列/单位/技能请交给开发者。'],
        ['并发更新','记录了导出快照；导入只应用你的编辑，保留远程新增数据。同字段并发修改会报错；列表按整体判断冲突。'],
        ['生效范围','导入写入 data/units.json 并自动备份；重启源码游戏生效，已有APK/EXE需要重新打包。'],
        ['刷新表格','python tools/unit_workbook.py --output 新文件.xlsx；生成需安装 openpyxl，导入仅需 Python 标准库。请先保存并导入已有编辑。'],
        ['恶火','开火距离4.5格，火焰固定传播5格，总宽0.6格（half_width为0.3）。'],
        ['幽灵','C-10步枪对空地瞬时命中。永久隐形、电磁脉冲与狙杀的参数见技能参数页。'],
        ['明确覆盖与回退','原图明确值已导入单位和武器；旧的额外加成、缺失的原版间隔等以待确认页为准。不得把Weapon.Level当伤害、MinScanRange当射程。'],
        ['人族防御塔','地堡驻军和堡顶机炮独立索敌。武器模式页的 count 决定炮位数量，attack_speed_multiplier 决定该组常驻攻速倍率，hit_count 决定每轮命中段数。雷达扫描的半径、时长和离场显形延迟均在技能参数页。'],
        ['虫族防御塔','建造费用与基础回血在兵种属性页。武器模式页列出每个脊针、孢子炮位的解锁等级。升级费用、最高等级、满级回血和侦测解锁等级在技能参数页。'],
        ['基地防御模块','gate_tower不再生成独立单位；hp为基地额外生命5000，射程8，每0.5秒300真实伤害，0.5秒结算一次；health_regen为防御层存在时整座基地的回血5/秒。'],
        ['基地核心规则','data/rules.json中base_hp=10000、base_regen_per_second=5（核心阶段回血）。初始15000，降至10000及以下永久失去额外上限与反击；两阶段均只回血5/秒，不能复活。'],
        ['宝库','5000生命/1000护盾；持续回血2/秒，15秒未受伤后回盾10/秒，回血和回盾同时进行。地图点位见data/rules.json。'],
        ['连续光束','武器的 tick_interval 是结算周期，switch_delay 是切换目标的额外等待。每个周期结算一次伤害或治疗，治疗量填在 healing。医疗运输机每束约每0.0793秒恢复1生命，每次消耗0.33能量，每束断开后独立等待0.1秒再接新目标。'],
        ['攻击类型','projectile射弹（contact接触/fixed固定耗时/distance按距离飞行）、beam激光、line直线推进、cone瞬发扇形。扇形的length从发射者前缘算起，angle_degrees为两条侧边的全夹角。'],
        ['零飞行耗时','特战队员、幽灵步枪、坦克双模式、地堡驻军特战队员：projectile + flight=fixed/seconds=0，发射当步命中，出手持续时间不变；地堡劫掠者保留飞行弹道。'],
        ['多段攻击','段数与出手持续时间共同决定发射时刻；各段独立飞行、命中、扣甲/盾及触发技能；最后一段出手（含后摇）后再等待interval，飞行不占冷却。目标死亡后的未发出段由continue_on_target_death控制，已发出范围弹仍爆炸。'],
        ['坦克分圈溅射','在“武器模式”页找到坦克的“攻城炮击”，可分别编辑每圈半径、伤害倍率和主目标只受直击的碰撞半径下限。主目标全额承伤。触发溅射时，按爆心到旁兵中心的距离，从小到大选取第一个覆盖该距离的分圈。各自对甲加成先计入伤害，再乘倍率、扣甲。'],
        ['巢虫储备','在武器模式页调整巢虫轰击。hit_count 决定储备上限和满仓连发数，attack_duration 是满仓连发用时，interval 是孵化一只的时间。有目标时孵化一只就发射一只，脱战后继续孵化直到满仓。'],
        ['雷神','各模式伤害和射程以武器模式页实际数据为准；原图没有明确覆盖的另一对空模式保留回退并标记，未用Level推算伤害。'],
        ['技能能力','填参数仅能调整已实现机制；填写文字不会自动产生新的技能效果。']]
    for row in notes: guide.append(row)
    fields=['id']+[k for k in LABELS if k!='id' and any(k in u for u in units.values())]
    if 'hit_count' in fields:
        fields.remove('hit_count')
        fields.insert(fields.index('damage')+1,'hit_count')
    fields += sorted({k for u in units.values() for k in u}-set(fields)-{'skills','attack_modes','damage_type'})
    basic=wb.create_sheet('兵种属性')
    basic.append([LABELS.get(k,k) for k in fields]);basic.append(fields)
    evolution_sources = {u['evolution']:u['name'] for u in units.values() if 'evolution' in u}
    for uid,u in units.items():
        basic.append([uid if k=='id' else encode(u[k]) if k in u else None for k in fields])
        if uid in evolution_sources:
            source_name = evolution_sources[uid]
            basic.cell(basic.max_row,fields.index('cost')+1).comment = Comment(
                f'仅由{source_name}进化获得。单只费用在{source_name}行的 evolution_cost 列中调整。','FightParty')
    tabs={}
    for name in ('武器模式','技能参数'):
        ws=wb.create_sheet(name);ws.append(['兵种ID','名称','参数说明','参数路径（勿改）','类型（勿改）','数值（编辑此列）']);ws.append(['id','name','label','path','type','value']);tabs[name]=ws
    delivery_validations={}
    for uid,u in units.items():
        for key in ('attack_modes','skills'):
            if key not in u:continue
            for p,v in leaves(u[key],(key,)):
                ws=tabs['武器模式' if is_weapon(p) else '技能参数']
                context=p[1] if len(p)>1 else key
                if key=='attack_modes':context=u[key][int(p[1])]['label']
                elif 'weapons' in p:
                    i=p.index('weapons')
                    group=u['skills'][p[1]]['weapons'][int(p[i+1])]
                    context=group.get('label',group.get('id',context))
                elif key == 'skills' and len(p)>1:
                    context=u[key][p[1]].get('display_name',context)
                if context == 'medivac_healing': context = '双束医疗'
                field = p[-2] if p[-1].isdigit() and p[-2] in ('weapon_modes','exclude_tags') else p[-1]
                label=context+' · '+PARAM_LABELS.get(field,LABELS.get(field,field))
                if len(p) >= 2 and p[-2] == 'strike_offsets':
                    label = f'{context} · 第{int(p[-1])+1}段出手时刻（秒）'
                if len(p) >= 2 and p[-2] == 'unlock_levels':
                    label = f'{context} · 第{int(p[-1])+1}个炮位解锁等级'
                if len(p) >= 3 and p[-3] == 'splash_rings':
                    ring_field = {'radius':'半径（格）', 'multiplier':'伤害倍率'}.get(field, field)
                    label = f'{context} · 溅射第{int(p[-2])+1}圈{ring_field}'
                if key == 'attack_modes' and field == 'splash' and u[key][int(p[1])].get('splash_rings'):
                    label = context+' · 备用溅射半径（有分圈时使用最外圈半径）'
                if key=='attack_modes' and u[key][int(p[1])].get('delivery',{}).get('type')=='beam':
                    period=u[key][int(p[1])]['attack_duration']
                    if p[-1] in ('damage','healing','heavy','light','shield_bonus') or 'bonus' in p or 'bonus_tags' in p:label+='（每%s秒总量）'%period
                    if p[-1]=='hit_count':label=context+' · 面板周期内结算次数'
                if key=='attack_modes' and len(p)==3 and u[key][int(p[1])]['id']==u.get('skills',{}).get('ammo_reserve',{}).get('mode_id'):
                    reserve_labels={'hit_count':'储备上限与满仓连发数', 'attack_duration':'满仓连发用时（秒）', 'interval':'单只孵化时间（秒）'}
                    if field in reserve_labels:label=context+' · '+reserve_labels[field]
                ws.append([uid,u['name'],label,'/'.join(p),kind(v),encode(v)])
                if key=='attack_modes' and len(p)>2 and p[-2]=='delivery':
                    options=ATTACK_TYPES if p[-1]=='type' else FLIGHT_TYPES if p[-1]=='flight' else None
                    if options:
                        validation_key=(ws.title,options)
                        if validation_key not in delivery_validations:
                            dv=DataValidation(type='list',formula1='"'+','.join(options)+'"')
                            dv.showErrorMessage=True;dv.errorTitle='无效攻击类型';dv.error='请选择已有类型，并保留或补全相应参数。'
                            ws.add_data_validation(dv);delivery_validations[validation_key]=dv
                        delivery_validations[validation_key].add('F%d'%ws.max_row)
    if reviews:
        review_manifest=wb.create_sheet('待确认字段');review_manifest.append(['id','path'])
        todo=wb.create_sheet('待确认清单')
        todo.append(['兵种ID','名称','字段路径','确认值（填写）','原因','当前兼容值（仅参考）','来源'])
        todo.append(['id','name','path','value','reason','runtime_value','source'])
        for (uid,p),item in reviews.items():
            review_manifest.append([uid,p])
            todo.append([uid,units[uid]['name'],p,None,item['reason'],encode(item['runtime_value']),reference['units'][uid]['source']])
        review_manifest.sheet_state='hidden'
    if reference:
        inventory=wb.create_sheet('技能核对')
        inventory.append(['兵种ID','名称','原型技能','实现/研究状态','参考参数（不直接导入）','说明','来源'])
        inventory.append(['id','name','ability','status','parameters','note','source'])
        for uid,entry in reference.get('units',{}).items():
            for ability in entry.get('abilities',[]):
                inventory.append([uid,units[uid]['name'],ability['name'],('旧原型记录：'+ability['status']) if units[uid].get('source_profile') else ability['status'],json.dumps(ability['parameters'],ensure_ascii=False),ability.get('note',''),entry['source']])
    baseline=wb.create_sheet('源数据');baseline.append(['id','json'])
    for uid,u in units.items(): baseline.append([uid,json.dumps(u,ensure_ascii=False)])
    baseline.sheet_state='hidden'
    ds_path=source.parent/'units'/'desert_storm_reference.json'
    ds=json.loads(ds_path.read_text(encoding='utf-8')) if ds_path.exists() else {}
    if ds:
        provenance=wb.create_sheet('沙漠风暴来源')
        provenance.append(['明确覆盖项（只读说明，编辑数值仍在兵种/武器/技能页）'])
        provenance.append(['兵种ID','名称','参数路径','实际写入值','参考原型ID','来源'])
        for uid,entry in ds.get('units',{}).items():
            for parameter,origin in entry.get('fields',{}).items():
                value=units[uid]
                for part in parameter.split('/'):value=value[int(part)] if isinstance(value,list) else value[part]
                provenance.append([uid,units[uid]['name'],parameter,encode(value),entry['source_unit'],origin])
        unresolved=wb.create_sheet('沙漠风暴待确认')
        unresolved.append(['黄色条目表示保留回退，未宣称还原；原始脚本的能力名称不等于该能力已完整实现'])
        unresolved.append(['兵种ID','名称','字段/技能','原因'])
        for item in ds.get('unresolved',[]):
            unresolved.append([item['id'],units[item['id']]['name'],item['path'],item['reason']])
    for ws in wb:
        if ws==baseline: continue
        ws.freeze_panes='D3' if ws==basic else 'F3' if ws in tabs.values() else 'B2'
        ws.sheet_view.zoomScale=85
        if ws!=guide: ws.auto_filter.ref='A2:'+ws.cell(ws.max_row,ws.max_column).coordinate
        for row in ws:
            for c in row:
                c.alignment=Alignment(vertical='top',wrap_text=True)
                if c.row<= (1 if ws==guide else 2):
                    c.fill=PatternFill('solid',fgColor='233D58');c.font=Font(color='FFFFFF',bold=True)
                elif c.row%2: c.fill=PatternFill('solid',fgColor='EEF4FA')
                # 强制文字，避免以 = 开头的说明/名称成为 Excel 公式。
                if isinstance(c.value,str): c.data_type='s'
        ws.row_dimensions[1].height=32
        for col in ws.columns:
            ws.column_dimensions[col[0].column_letter].width=20
    guide.column_dimensions['A'].width=30;guide.column_dimensions['B'].width=115
    for i in range(2,guide.max_row+1): guide.row_dimensions[i].height=35
    for ws in tabs.values():
        for col,width in [('B',20),('C',27),('D',66),('F',28)]: ws.column_dimensions[col].width=width
    for i,k in enumerate(fields,1):
        basic.cell(1,i).comment=Comment('源码字段：'+k+'。空白表示未配置，可按同列其他单位的格式补值。','FightParty')
        if k in ('bonus','tags','target_layers','requires','counter','role'): basic.column_dimensions[basic.cell(1,i).column_letter].width=36
        options={'race':'terran,zerg,protoss,blight,neutral','armor_type':'none,light,heavy,special','layer':'ground,air','status':'ready,stub,summoned','damage_type':'physical,spell,true'}.get(k)
        if options:
            dv=DataValidation(type='list',formula1='"'+options+'"');dv.errorTitle='无效枚举';dv.error='请选择下拉选项';dv.showErrorMessage=True;ws=basic;ws.add_data_validation(dv);dv.add('%s3:%s%d'%(basic.cell(1,i).column_letter,basic.cell(1,i).column_letter,basic.max_row))
    if reviews:
        def mark(cell,item):
            cell.value=None
            cell.fill=PatternFill('solid',fgColor='E7E6E6' if item.get('kind')=='不适用' else 'FFF2CC')
            cell.comment=Comment(item['reason']+'\n当前运行兼容值：'+str(encode(item['runtime_value']))+'\n留空则保留兼容值，不代表已确认。','FightParty')
        for row in basic.iter_rows(min_row=3):
            uid=str(row[0].value)
            for i,field in enumerate(fields):
                if (uid,field) in reviews:mark(row[i],reviews[(uid,field)])
        for ws in tabs.values():
            for row in ws.iter_rows(min_row=3):
                key=(str(row[0].value),str(row[3].value))
                if key in reviews:mark(row[5],reviews[key])
        for row in todo.iter_rows(min_row=3):mark(row[3],reviews[(str(row[0].value),str(row[2].value))])
        for row in todo.iter_rows(min_row=3):todo.row_dimensions[row[0].row].height=48
        for col,width in [('C',62),('D',24),('E',72),('F',32),('G',72)]:todo.column_dimensions[col].width=width
    if reference:
        for row in inventory.iter_rows(min_row=3):
            inventory.row_dimensions[row[0].row].height=48
            if row[4].value=='{}':
                row[4].value=None
                row[4].fill=PatternFill('solid',fgColor='FFF2CC')
                row[4].comment=Comment('该能力的完整参数尚未核对，待人工补充；此页不直接导入技能实现。','FightParty')
        for col,width in [('C',36),('D',20),('E',80),('F',70),('G',72)]:inventory.column_dimensions[col].width=width
    if ds:
        for ws in [provenance,unresolved]:
            ws.freeze_panes='D3'
            ws.column_dimensions['C'].width=60
            ws.column_dimensions['D'].width=85
            ws.row_dimensions[1].height=35
        provenance.column_dimensions['F'].width=100
        for row in unresolved.iter_rows(min_row=3):
            for cell in row:cell.fill=PatternFill('solid',fgColor='FFF2CC')
        # Mark unresolved source fields without erasing their compatible runtime value.
        source_reviews={(r['id'],r['path']):r['reason'] for r in ds.get('unresolved',[]) if not r['path'].startswith('ability:')}
        for row in basic.iter_rows(min_row=3):
            for column,key in enumerate(fields,1):
                reason=source_reviews.get((row[0].value,key))
                if reason:
                    row[column-1].fill=PatternFill('solid',fgColor='FFF2CC')
                    row[column-1].comment=Comment(reason+'；此格保留项目回退值，可正常编辑。','FightParty')
        for ws in tabs.values():
            for row in ws.iter_rows(min_row=3):
                uid,path=row[0].value,row[3].value
                if path in ds['units'].get(uid,{}).get('fields',{}) and (uid,path) not in source_reviews:continue
                reason=next((source_reviews[(row[0].value,'/'.join(str(row[3].value).split('/')[:i]))] for i in range(len(str(row[3].value).split('/')),0,-1) if (row[0].value,'/'.join(str(row[3].value).split('/')[:i])) in source_reviews),None)
                if reason:
                    row[5].fill=PatternFill('solid',fgColor='FFF2CC')
                    row[5].comment=Comment(reason+'；此格为现有回退值。','FightParty')
    destination.parent.mkdir(parents=True,exist_ok=True)
    wb.save(destination)
    print('已生成 %s（%d 个单位，保留源码原值）'%(destination,len(units)))


if __name__=='__main__':
    import argparse
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source',type=Path,default=ROOT/'data/units.json')
    parser.add_argument('--output',type=Path,default=DEFAULT_WORKBOOK)
    args=parser.parse_args()
    if args.output.exists(): parser.error('目标文件已存在；为避免覆盖未导入编辑，请指定新的 --output 路径。')
    export_workbook(args.source,args.output)
