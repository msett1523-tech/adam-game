class_name AdamThoughtEngine
extends RefCounted
## In-world inner voice with a hard word filter and an optional slow-brain hook.

signal enriched(thought_text: String)

const FORBIDDEN_PATTERN: String = "(?i)(?<![a-z])(ai|a\\.i\\.|artificial\\w*|models?|llms?|prompt\\w*|cod(e|es|ed|ing)|script\\w*|gam(e|es|er|ing)|players?|developers?|simulat\\w*|servers?|phones?|apps?|npcs?|render\\w*|polygons?|fps|bugs?)(?![a-z])"

var templates: Dictionary = {}
## Optional object with: request_thought(context: Dictionary, reply: Callable) -> void
## It must return at once (run llama.cpp on its own thread) and may call reply(String) later.
var slow_brain: Object = null
var rng := RandomNumberGenerator.new()
var _regex := RegEx.new()
var _last: Dictionary = {}
var _busy: bool = false


func _init() -> void:
	_regex.compile(FORBIDDEN_PATTERN)
	rng.randomize()


func is_clean(text: String) -> bool:
	# Underscores become spaces so ids like "game_trail" are caught too.
	return _regex.search(text.replace("_", " ")) == null


func sanitize(text: String) -> String:
	if is_clean(text):
		return text
	return _pick("fallback", "")


func think(key: String, thing: String = "") -> String:
	return sanitize(_pick(key, thing))


func request_enrichment(context: Dictionary) -> void:
	if slow_brain == null or _busy or not slow_brain.has_method("request_thought"):
		return
	_busy = true
	slow_brain.call("request_thought", context.duplicate(true), _on_reply)


func _on_reply(text: String) -> void:
	_finish.call_deferred(text)  # safe to call from a worker thread


func _finish(text: String) -> void:
	_busy = false
	var line: String = text.strip_edges().left(200)
	if not line.is_empty() and is_clean(line):
		enriched.emit(line)


func _pick(key: String, thing: String) -> String:
	var options: Array = templates.get(key, templates.get("fallback", []))
	if options.is_empty():
		return "I watch and wait."
	var index: int = rng.randi_range(0, options.size() - 1)
	if options.size() > 1 and index == int(_last.get(key, -1)):
		index = (index + 1) % options.size()
	_last[key] = index
	var word: String = thing.replace("_", " ")
	if word.is_empty() or not is_clean(word):
		word = "thing"
	return str(options[index]).replace("{thing}", word)
