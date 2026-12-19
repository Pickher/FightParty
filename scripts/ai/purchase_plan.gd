extends RefCounted
## 本轮的兵营与钱包副本。规划的每一组都立即计入能力、限购和占格，不改动真实兵营。
const Catalog = preload("res://scripts/catalog.gd")
const CombatProfile = preload("res://scripts/ai/combat_profile.gd")

var roster: Array = []
var taken := {}
var counts := {}
var layers := {}
var combat_value := 0
var detector_value := 0
var detector_groups := 0
var detector_units := 0
var minerals: int
var gas: int
var cores: int
var future_minerals: int
var future_gas: int
var blocked: Array
var purchases: Array = []
var saving_for := ""
var reason := ""
var tower := ""
var tower_at := -1
var _catalog: Dictionary
var _profiles: Dictionary

func _init(ctx: Dictionary, catalog: Dictionary, profiles: Dictionary) -> void:
	_catalog = catalog
	_profiles = profiles
	minerals = int(ctx.wallet.minerals)
	gas = int(ctx.wallet.get("gas", 0))
	cores = int(ctx.wallet.get("cores", 0))
	future_minerals = int(ctx.get("future_minerals", 2147483647))
	future_gas = int(ctx.get("future_gas", 0))
	blocked = ctx.get("blocked", [])
	for slot in ctx.own_roster:
		_include(slot)

func _include(slot: Dictionary) -> void:
	roster.append(slot)
	taken[int(slot.cell)] = true
	var members := CombatProfile.member_counts(slot, _profiles)
	for kind in members:
		counts[kind] = int(counts.get(kind, 0)) + 1
		var profile: Dictionary = _profiles[kind]
		var value := CombatProfile.mineral_value(profile, members[kind])
		if profile.detector:
			detector_groups += 1
			detector_units += int(members[kind])
			detector_value += value
		if profile.combat:
			combat_value += value
			if profile.sustained:
				layers.merge(profile.layers)

## 瓦斯从基础矿物分流，不能把同一份未来收入同时计为矿和气。灵核只认可已持有的。
func reachable(kind: String) -> bool:
	if blocked.has(kind) or not _profiles.has(kind):
		return false
	var profile: Dictionary = _profiles[kind]
	var stats: Dictionary = _catalog[profile.order.kind]
	if blocked.has(profile.order.kind) or not Catalog.is_ready(stats) or not Catalog.is_ready(_catalog[kind]):
		return false
	if not Catalog.roster_limit_error(_catalog[kind], int(counts.get(kind, 0))).is_empty():
		return false
	var gas_needed := maxi(0, int(stats.get("gas_cost", 0)) - gas)
	return (int(stats.get("core_cost", 0)) <= cores and gas_needed <= future_gas
			and maxi(0, int(profile.cost) - minerals) + gas_needed <= future_minerals)

func append_purchase(kind: String, cell: int) -> void:
	var profile: Dictionary = _profiles[kind]
	var slot: Dictionary = profile.order.duplicate(true)
	slot.cell = cell
	var stats: Dictionary = _catalog[slot.kind]
	purchases.append(slot)
	_include(slot)
	minerals -= int(profile.cost)
	gas -= int(stats.get("gas_cost", 0))
	cores -= int(stats.get("core_cost", 0))

func result() -> Dictionary:
	return {"purchases": purchases, "tower": tower, "tower_at": tower_at,
			"saving_for": saving_for, "reason": reason}
