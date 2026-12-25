extends RefCounted
## 只记录势力出兵偏好。稳定的 ID 用于战报，界面文案可以独立调整。
const DEFAULT := "auto"
const LABELS := {
	"auto": "自动研判",
	"save": "蓄势强攻",
	"firepower": "火力推进",
	"defense": "稳固防线",
	"emergency": "全力动员"
}
const DESCRIPTIONS := {
	"auto": "根据交战位置，在下列四种策略间自动切换。",
	"save": "积攒资源，优先派出高级部队。",
	"firepower": "优先派出火力强或机动性高的部队。",
	"defense": "优先增派耐打的前排，稳住战线。",
	"emergency": "下一波尽量用完资源，集中增援。"
}
