extends RefCounted

const VALUES := {
	"석탄": 5,
	"구리": 8,
	"주석": 11,
	"철": 15,
	"녹옥석": 42,
	"호박석": 102,
	"생명의 결정": 972,
	"은": 45,
	"금": 110,
	"티타늄": 320,
	"늪철석": 40,
	"독안개 결정": 120,
	"월광석": 350,
	"빙정석": 50,
	"서리 은": 140,
	"영구동토 결정": 1148,
	"마정석": 74,
	"자수정": 150,
	"별빛 결정": 1348,
	"흑요석": 62,
	"화염석": 163,
	"용암 결정": 1724,
	"고대 합금석": 217,
	"유물 결정": 431,
	"에테르 광석": 1475,
	"수정": 65,
	"미스릴": 400,
	"공허석": 1450,
	"심연 결정": 1739,
}
# Regional groups are provisional for the opt-in 1024 world.
const GROUPS := {
	"meadow": ["석탄", "구리", "주석", "철"],
	"moss": ["녹옥석", "호박석", "생명의 결정"],
	"canyon": ["은", "금", "티타늄"],
	"mist": ["늪철석", "독안개 결정", "월광석"],
	"frost": ["빙정석", "서리 은", "영구동토 결정"],
	"starlight": ["마정석", "자수정", "별빛 결정"],
	"volcano": ["흑요석", "화염석", "용암 결정"],
}
const DEEP := ["고대 합금석", "유물 결정", "에테르 광석", "수정", "미스릴", "공허석", "심연 결정"]
const EXISTING := {"석탄": "coal", "철": "iron", "마정석": "mana", "수정": "crystal"}

static func resource_for(zone: String, roll: int) -> String:
	var candidates: Array = DEEP if roll % 7 == 0 else GROUPS[zone]
	var ore: String = candidates[(roll / 7) % candidates.size()]
	return inventory_id(ore)

static func is_new_ore(id: String) -> bool:
	return id.begins_with("ore:") and VALUES.has(id.trim_prefix("ore:"))
static func inventory_id(ore: String) -> String:
	return EXISTING.get(ore, "ore:" + ore)