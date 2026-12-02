class_name QuizRules
extends GameSession

func create_session(context: Dictionary) -> Dictionary:
	super.create_session(context)
	state.merge({
		"queues":[], "positions":[], "scores":[], "answers":[],
		"currentPlayer":0, "phase":"question", "selected":-1,
		"primarySelected":-1, "primaryCorrect":false,
		"evidenceQuestion":{}, "evidenceSelected":-1, "evidenceCorrect":false,
	}, true)
	var pools: Array = context.get("pools",[])
	var rounds := maxi(0, int(context.get("rounds",8)))
	var recent_by_player: Array = context.get("recentIds",[])
	for index in pools.size():
		var pool: Variant = pools[index]
		if not pool is Array:
			pool = []
		var recent: Array = recent_by_player[index] if index < recent_by_player.size() and recent_by_player[index] is Array else []
		var seen := {}
		for identifier in recent:
			seen[str(identifier)] = true
		var fresh: Array = []
		var older: Array = []
		for question in pool:
			if not question is Dictionary:
				continue
			var identifier := str(question.get("id",""))
			if not identifier.is_empty() and seen.has(identifier):
				older.append(question)
			else:
				fresh.append(question)
		var queue := random.shuffled(fresh)
		if queue.size() < mini(rounds,pool.size()):
			queue.append_array(random.shuffled(older))
		state.queues.append(queue.slice(0,mini(rounds,pool.size())))
		state.positions.append(0)
		state.scores.append(0)
	if rounds <= 0 or pools.is_empty() or pools.any(func(pool): return not pool is Array or pool.is_empty()):
		state.phase = "empty"
	state.erase("pools")
	state.erase("recentIds")
	return state

func restore(value: Dictionary) -> bool:
	if not super.restore(value):
		return false
	if not state.get("queues") is Array or state.queues.size() != state.players.size() or not state.get("positions") is Array or not state.get("scores") is Array:
		return false
	if state.positions.size() != state.players.size() or state.scores.size() != state.players.size():
		return false
	if not (str(state.get("phase","")) in ["question","evidence","feedback","result","empty"]):
		return false
	var saved_phase := str(state.get("phase", ""))
	for index in state.queues.size():
		if not state.queues[index] is Array:
			return false
		if state.queues[index].is_empty():
			if saved_phase != "empty":
				return false
			continue
		if not _whole(state.positions[index]) or not _whole(state.scores[index]):
			return false
		if int(state.positions[index]) < 0 or int(state.positions[index]) > state.queues[index].size():
			return false
		for question in state.queues[index]:
			if not _valid_question(question):
				return false
	state.merge({"answers":[],"selected":-1,"reported":false,"sessionId":"legacy-quiz-"+str(state.get("questionId",""))+str(state.get("updatedAt",0)),"primarySelected":-1,"primaryCorrect":false,"evidenceQuestion":{},"evidenceSelected":-1,"evidenceCorrect":false},false)
	if not state.get("answers") is Array:
		state.answers = []
	else:
		var clean_answers: Array = []
		for answer in state.answers:
			if not answer is Dictionary:
				continue
			var answer_question: Variant = answer.get("question", {})
			if not _valid_question(answer_question):
				continue
			if not _numeric(answer.get("selected", -1)) or int(answer.selected) not in [0,1,2]:
				continue
			if not _numeric(answer.get("playerIndex", -1)):
				continue
			var answer_player := int(answer.playerIndex)
			if answer_player < 0 or answer_player >= state.players.size():
				continue
			var selected := int(answer.selected)
			var stored_correct: Variant = answer.get("correct", selected == int(answer_question.answer))
			if not stored_correct is bool:
				stored_correct = selected == int(answer_question.answer)
			var clean_answer: Dictionary = answer.duplicate(true)
			clean_answer.playerIndex = answer_player
			clean_answer.selected = selected
			clean_answer.correct = bool(stored_correct)
			clean_answers.append(clean_answer)
		state.answers = clean_answers
	if not _whole(state.get("selected", -1)):
		state.selected = -1
	state.selected = clampi(int(state.selected), -1, 2)
	state.currentPlayer = clampi(_integer(state.get("currentPlayer",0)),0,state.players.size()-1)
	for index in state.scores.size():
		state.scores[index] = clampi(_integer(state.scores[index]),0,state.queues[index].size())
	if not state.answers.is_empty():
		var computed_scores: Array = []
		for index in state.players.size():
			computed_scores.append(0)
		for answer in state.answers:
			if bool(answer.correct):
				computed_scores[int(answer.playerIndex)] = int(computed_scores[int(answer.playerIndex)]) + 1
		state.scores = computed_scores
	if saved_phase == "question":
		state.selected = -1
	elif saved_phase == "evidence":
		var primary_selected := _integer(state.get("primarySelected", -1))
		var evidence_question: Variant = state.get("evidenceQuestion", {})
		if primary_selected < 0 or primary_selected > 2 or not _valid_question(evidence_question):
			return false
		if int(evidence_question.answer) < 0 or int(evidence_question.answer) > 2:
			return false
		state.primarySelected = primary_selected
		state.primaryCorrect = bool(state.get("primaryCorrect", false))
		state.evidenceQuestion = evidence_question.duplicate(true)
		state.evidenceSelected = -1
		state.evidenceCorrect = false
		state.selected = -1
	elif saved_phase == "feedback" and int(state.selected) not in [0,1,2]:
		return false
	if state.phase in ["question","evidence","feedback"] and int(state.positions[int(state.currentPlayer)]) >= state.queues[int(state.currentPlayer)].size():
		return false
	if saved_phase == "feedback":
		var has_current_answer := false
		for answer in state.answers:
			if int(answer.playerIndex) == int(state.currentPlayer) and str(answer.get("questionId","")) == str(question().get("id","")):
				has_current_answer = true
				break
		if not has_current_answer:
			return false
	return true


func _valid_question(value: Variant) -> bool:
	if not value is Dictionary or not (value.get("options") is Array) or value.options.size() != 3:
		return false
	return _whole(value.get("answer", -1)) and int(value.answer) in [0,1,2]


func _whole(value: Variant) -> bool:
	return _numeric(value) and is_equal_approx(float(value), float(int(value)))


func _numeric(value: Variant) -> bool:
	if value is int or value is float:
		return is_finite(float(value))
	if value is String:
		return value.is_valid_float()
	return false


func _integer(value: Variant) -> int:
	if value is int:
		return int(value)
	if value is float and is_finite(value):
		return int(value)
	if value is String and value.is_valid_float():
		return int(float(value))
	return 0

func question() -> Dictionary:
	if state.get("phase","") in ["empty","result"]:
		return {}
	if state.get("phase","") == "evidence":
		var evidence: Variant = state.get("evidenceQuestion", {})
		return evidence.duplicate(true) if evidence is Dictionary else {}
	var player := int(state.currentPlayer)
	var queue: Array = state.queues[player]
	var position := int(state.positions[player])
	return queue[position] if position < queue.size() else {}

func handle_input(action: Dictionary) -> Dictionary:
	var player := int(state.get("currentPlayer",0))
	if action.get("type") == "answer" and state.phase == "question":
		var selected := int(action.get("index",-1))
		if selected < 0 or selected >= 3:
			return {"ok":false}
		var current := question()
		if current.is_empty():
			return {"ok":false}
		var correct := selected == int(current.answer)
		if str(state.get("gameId", "")) == "animals":
			var evidence_question := _build_evidence_question(current, correct)
			state.primarySelected = selected
			state.primaryCorrect = correct
			state.evidenceQuestion = evidence_question
			state.evidenceSelected = -1
			state.evidenceCorrect = false
			state.selected = -1
			state.phase = "evidence"
			return {
				"ok": true,
				"stage": "evidence",
				"primaryCorrect": correct,
				"question": evidence_question,
			}
		state.selected = selected
		state.scores[player] = int(state.scores[player])+(1 if correct else 0)
		state.answers.append({"questionId":str(current.id),"question":current.duplicate(true),"playerIndex":player,"selected":selected,"correct":correct})
		state.phase = "feedback"
		return {"ok":true,"correct":correct,"question":current}
	if action.get("type") == "answer" and state.phase == "evidence":
		var selected := int(action.get("index",-1))
		if selected < 0 or selected >= 3:
			return {"ok":false}
		var evidence: Variant = state.get("evidenceQuestion", {})
		if not evidence is Dictionary or not _valid_question(evidence):
			return {"ok":false}
		var current := question()
		if current.is_empty():
			return {"ok":false}
		var evidence_correct := selected == int(evidence.answer)
		var primary_correct := bool(state.get("primaryCorrect", false))
		var primary_selected := int(state.get("primarySelected", -1))
		var correct := primary_correct and evidence_correct
		state.scores[player] = int(state.scores[player]) + (1 if correct else 0)
		state.answers.append({
			"questionId": str(current.id).trim_suffix("-evidence"),
			"question": _question_for_position(player, int(state.positions[player])),
			"playerIndex": player,
			"selected": primary_selected,
			"correct": correct,
			"primaryCorrect": primary_correct,
			"evidenceSelected": selected,
			"evidenceCorrect": evidence_correct,
			"evidenceQuestion": evidence.duplicate(true),
		})
		state.selected = primary_selected
		state.evidenceSelected = selected
		state.evidenceCorrect = evidence_correct
		state.phase = "feedback"
		return {
			"ok": true,
			"correct": correct,
			"primaryCorrect": primary_correct,
			"evidenceCorrect": evidence_correct,
			"question": question(),
			"evidenceQuestion": evidence,
		}
	if action.get("type") == "next" and state.phase == "feedback":
		state.positions[player] = int(state.positions[player])+1
		state.selected = -1
		var player_count: int = int(state.players.size())
		for offset: int in player_count:
			var target: int = (player+offset+1)%player_count
			if int(state.positions[target]) < state.queues[target].size():
				state.currentPlayer = target
				state.phase = "question"
				return {"ok":true}
		state.phase = "result"
		return {"ok":true,"finished":true}
	return {"ok":false}


func _question_for_position(player: int, position: int) -> Dictionary:
	if player < 0 or player >= state.queues.size():
		return {}
	var queue: Array = state.queues[player]
	return queue[position].duplicate(true) if position >= 0 and position < queue.size() and queue[position] is Dictionary else {}


func _build_evidence_question(question_data: Dictionary, primary_correct: bool) -> Dictionary:
	var primary_options: Array = question_data.get("options", [])
	var answer_index := clampi(int(question_data.get("answer", 0)), 0, 2)
	var correct_label := str(primary_options[answer_index]) if answer_index < primary_options.size() else "正确答案"
	var explanation := str(question_data.get("explanation", "")).strip_edges()
	if explanation.is_empty():
		explanation = "题目里的外形和生活习性都与「%s」相符。" % correct_label
	var options_value: Variant = question_data.get("evidenceOptions", [])
	var evidence_options: Array = []
	var evidence_answer := 0
	if options_value is Array and options_value.size() == 3:
		evidence_options = options_value.duplicate(true)
		evidence_answer = clampi(_integer(question_data.get("evidenceAnswer", 0)), 0, 2)
	else:
		var wrong_labels: Array = []
		for index in primary_options.size():
			if index != answer_index:
				wrong_labels.append(str(primary_options[index]))
		while wrong_labels.size() < 2:
			wrong_labels.append("另一个与题目无关的地方")
		evidence_answer = absi(str(question_data.get("id", "animal")).hash()) % 3
		evidence_options = [null, null, null]
		evidence_options[evidence_answer] = explanation
		var first_wrong_slot := (evidence_answer + 1) % 3
		var second_wrong_slot := (evidence_answer + 2) % 3
		evidence_options[first_wrong_slot] = "只要题目里出现「%s」，就能说明它住在那里。" % str(wrong_labels[0])
		evidence_options[second_wrong_slot] = "它在故事书里偶尔去过「%s」，所以那里就是它的家。" % str(wrong_labels[1])
	var prefix := "答案选对了。再选一条能证明「%s」的线索。" % correct_label if primary_correct else "先记住正确答案「%s」。再选一条真正支持它的线索。" % correct_label
	return {
		"id": str(question_data.get("id", "animal")) + "-evidence",
		"prompt": prefix,
		"visual": str(question_data.get("visual", "")),
		"options": evidence_options,
		"answer": evidence_answer,
		"explanation": explanation,
		"narration": "答案选对了吗？再想一想，哪一条线索最能证明它。",
		"skill": str(question_data.get("skill", "动物分类")),
		"family": "evidence",
		"isEvidence": true,
	}

func final_question() -> bool:
	for index in state.players.size():
		if int(state.positions[index])+(1 if index == int(state.currentPlayer) else 0) < state.queues[index].size():
			return false
	return true

static func stars(correct: int, total: int) -> int:
	if total <= 0:
		return 0
	var ratio := float(correct)/float(total)
	return 3 if correct == total else 2 if ratio >= 0.8 else 1 if ratio >= 0.6 else 0
