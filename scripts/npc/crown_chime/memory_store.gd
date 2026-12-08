class_name MemoryStore
extends RefCounted
## 회차 중 새로 축적되는 기억(에피소드 기억).
## 원작 설정(canon)은 res://data/canon/*.json 에서 읽기 전용으로만 로드되며 여기 섞이지 않는다.
## 기억은 회차 저장 파일에만 들어간다.

const CAP := 200


## origin은 항상 "run"(회차 기억). source: "game"(게임 사건) | "ai"(AI가 생성한 대사) | "fallback"(내장 대사)
static func make(day: int, minute: int, kind: String, text: String, importance: int = 1, with: String = "",
		source: String = "game") -> Dictionary:
	return {"day": day, "minute": minute, "kind": kind, "text": text.left(200), "importance": clampi(importance, 1, 5),
		"with": with, "origin": "run", "source": source}


static func add(list: Array, entry: Dictionary, cap: int = CAP) -> void:
	list.append(entry)
	if list.size() <= cap:
		return
	# 1순위: 오래된 날의 사소한 기억(중요도 2 이하) 여러 개를 하루 요약 하나로 압축
	if summarize_oldest_day(list):
		return
	# 가장 중요도 낮고 오래된 것부터 정리(중요 기억은 보존)
	var victim := -1
	var best := 99
	for i in range(list.size() - 20):  # 최근 20개는 보호
		var imp := int(list[i].get("importance", 1))
		if imp < best:
			best = imp
			victim = i
	if victim < 0:
		victim = 0
	list.remove_at(victim)


## 최근 n개 + 중요 기억 + 키워드 일치 기억을 합쳐 시간순으로 반환
static func recall(list: Array, n: int = 6, keyword: String = "") -> Array:
	var picked := {}
	var size := list.size()
	for i in range(max(0, size - n), size):
		picked[i] = true
	var important := []
	for i in range(size):
		if int(list[i].get("importance", 1)) >= 4:
			important.append(i)
	for i in important.slice(max(0, important.size() - 3)):
		picked[i] = true
	if keyword.strip_edges().length() >= 2:
		var hits := 0
		for i in range(size - 1, -1, -1):
			if hits >= 2:
				break
			if str(list[i].get("text", "")).contains(keyword):
				picked[i] = true
				hits += 1
	var idx := picked.keys()
	idx.sort()
	var out := []
	for i in idx:
		out.append(list[i])
	return out


static func format_line(m: Dictionary) -> String:
	var mm := int(m.get("minute", 0))
	var tag := " [AI 생성 대화]" if m.get("source", "") == "ai" else ""
	return "(%d일차 %02d:%02d) %s%s" % [int(m.get("day", 1)), mm / 60, mm % 60, m.get("text", ""), tag]


## 최근 20개를 제외한 기억 중, 사소한 기억이 3개 이상 있는 가장 오래된 날을 요약 1개로 합친다.
## 중요도 3 이상 기억과 기존 요약은 건드리지 않는다. 압축했으면 true.
static func summarize_oldest_day(list: Array) -> bool:
	var limit := list.size() - 20
	var by_day := {}
	for i in range(max(0, limit)):
		var m: Dictionary = list[i]
		if int(m.get("importance", 1)) <= 2 and m.get("kind", "") != "summary":
			var d := int(m.get("day", 1))
			if not by_day.has(d):
				by_day[d] = []
			by_day[d].append(i)
	var days := by_day.keys()
	days.sort()
	for d in days:
		var idx: Array = by_day[d]
		if idx.size() < 3:
			continue
		var kinds := {}
		var samples := PackedStringArray()
		for i in idx:
			var k: String = list[i].get("kind", "")
			kinds[k] = int(kinds.get(k, 0)) + 1
			if samples.size() < 2:
				samples.append(str(list[i].get("text", "")).left(40))
		var parts := PackedStringArray()
		for k in kinds:
			parts.append("%s %d건" % [KIND_KO.get(k, k), kinds[k]])
		var text := "%d일차 요약: %s. 예) %s" % [d, ", ".join(parts), " / ".join(samples)]
		var first: Dictionary = list[idx[0]]
		var summary := make(d, int(first.get("minute", 0)), "summary", text, 2, "", "game")
		summary["count"] = idx.size()
		for j in range(idx.size() - 1, -1, -1):
			list.remove_at(idx[j])
		list.insert(idx[0], summary)
		return true
	return false


const KIND_KO := {"talk": "대화", "npc_chat": "캐릭터 간 대화", "gift": "선물", "help": "도움", "event": "사건",
	"relationship": "관계"}


# ================================================================ 기억 검색(중요도·최근성·관련성)
## 한국어에도 동작하도록 공백·문장부호를 뺀 2글자 묶음(bigram)으로 관련성을 잰다.
static func bigrams(t: String) -> Dictionary:
	var clean := ""
	for ch in t.to_lower():
		if not (ch in " \t\n.,!?~…'\"()[]{}:;·-—/"):
			clean += ch
	var out := {}
	for i in range(clean.length() - 1):
		out[clean.substr(i, 2)] = true
	return out


static func relevance(text: String, q: Dictionary) -> float:
	if q.is_empty():
		return 0.0
	var g := bigrams(text)
	var hit := 0
	for k in q:
		if g.has(k):
			hit += 1
	return float(hit) / float(q.size())


## 이 캐릭터(owner)의 회차 기억 중 프롬프트에 넣을 것을 고른다.
## - 격리: origin이 'run'이 아닌 항목, 다른 캐릭터 소유(owner) 항목은 제외
## - 최근 3개는 항상 포함, 나머지는 점수(중요도 + 최근성 + 질문 관련성) 순
## - 글자 예산(budget_chars)과 개수 상한 안에서, 결과는 시간순
static func retrieve(list: Array, query: String, now_day: int, owner: String = "", budget_chars: int = 900,
		max_items: int = 8) -> Array:
	var cand := []
	for i in list.size():
		var m: Dictionary = list[i]
		if str(m.get("origin", "run")) != "run":
			continue
		if owner != "" and m.has("owner") and str(m["owner"]) != owner:
			continue
		cand.append(i)
	var q := bigrams(query)
	var chosen := {}
	var used := [0]  # 람다는 숫자 변수를 값으로 캡처하므로 배열로 누적
	var take := func(i: int) -> bool:
		var cost: int = format_line(list[i]).length() + 3
		if chosen.size() >= max_items or used[0] + cost > budget_chars:
			return false
		chosen[i] = true
		used[0] += cost
		return true
	for i in cand.slice(max(0, cand.size() - 3)):
		take.call(i)
	var scored := []
	for i in cand:
		if chosen.has(i):
			continue
		var m: Dictionary = list[i]
		var age := maxf(0.0, float(now_day - int(m.get("day", now_day))))
		var sc := float(m.get("importance", 1)) + 2.0 * exp(-age / 3.0) + 4.0 * relevance(str(m.get("text", "")), q)
		scored.append([sc, i])
	scored.sort_custom(func(a, b): return a[0] > b[0])
	for p in scored:
		take.call(p[1])
	var idx := chosen.keys()
	idx.sort()
	return idx.map(func(i): return list[i])
