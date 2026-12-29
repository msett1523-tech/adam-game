class_name FoliageStreamer
extends RefCounted
## Equiangular cube-sphere chunk streamer (N=96, R=30,000m) with proven hole-free caps.

const PLANET_RADIUS: float = 30000.0
const GRID_N: int = 96
const MAX_HALF_DIAG: float = 405.0
const MAX_BUILDS_PER_FRAME: int = 2

const QUALITY_CONFIG: Dictionary = {
	&"LOW":  {"load_radius": 1000.0, "unload_radius": 1300.0, "hard_cap": 64,  "max_instances": 6000},
	&"MED":  {"load_radius": 1800.0, "unload_radius": 2200.0, "hard_cap": 144, "max_instances": 15000},
	&"HIGH": {"load_radius": 3000.0, "unload_radius": 3500.0, "hard_cap": 304, "max_instances": 35000},
}

var quality: StringName = &"MED"
var active_chunks: Dictionary = {} # chunk_id -> true
var pending_queue: Array[Dictionary] = [] # {chunk_id: int, gen: int}
var _request_gen: int = 0


static func dir_to_chunk_id(dir_in: Vector3) -> int:
	if not dir_in.is_finite() or dir_in.length_squared() < 0.000001:
		return -1
	var d := dir_in.normalized()
	var ax := absf(d.x)
	var ay := absf(d.y)
	var az := absf(d.z)
	var face: int
	var u: float
	var v: float
	# Deterministic tie-break: X > Y > Z, then + > -
	if ax >= ay and ax >= az:
		if d.x >= 0.0:
			face = 0; u = -d.z / ax; v = d.y / ax
		else:
			face = 1; u =  d.z / ax; v = d.y / ax
	elif ay >= az:
		if d.y >= 0.0:
			face = 2; u = d.x / ay; v = -d.z / ay
		else:
			face = 3; u = d.x / ay; v =  d.z / ay
	else:
		if d.z >= 0.0:
			face = 4; u =  d.x / az; v = d.y / az
		else:
			face = 5; u = -d.x / az; v = d.y / az
	var s := (atan(u) * (2.0 / PI)) + 0.5
	var t := (atan(v) * (2.0 / PI)) + 0.5
	var cx := clampi(int(floor(s * GRID_N)), 0, GRID_N - 1)
	var cy := clampi(int(floor(t * GRID_N)), 0, GRID_N - 1)
	return PlantRegistry.pack_chunk_id(face, cx, cy)


static func cube_to_dir(face: int, u: float, v: float) -> Vector3:
	match face:
		0: return Vector3( 1.0,  v, -u).normalized()
		1: return Vector3(-1.0,  v,  u).normalized()
		2: return Vector3( u,  1.0, -v).normalized()
		3: return Vector3( u, -1.0,  v).normalized()
		4: return Vector3( u,  v,  1.0).normalized()
		_: return Vector3(-u,  v, -1.0).normalized()


static func chunk_center_dir(cid: int) -> Vector3:
	var v := PlantRegistry.unpack_chunk_id(cid)
	var s := (float(v.y) + 0.5) / float(GRID_N)
	var t := (float(v.z) + 0.5) / float(GRID_N)
	return cube_to_dir(v.x, tan((s - 0.5) * PI * 0.5), tan((t - 0.5) * PI * 0.5))


static func geodesic_distance(dir_a: Vector3, dir_b: Vector3) -> float:
	return PLANET_RADIUS * acos(clampf(dir_a.normalized().dot(dir_b.normalized()), -1.0, 1.0))


static func chunk_neighbors(cid: int) -> PackedInt32Array:
	var v := PlantRegistry.unpack_chunk_id(cid)
	var face := v.x
	var cx := v.y
	var cy := v.z
	var seen: Dictionary = {}
	var out := PackedInt32Array()
	var step := 1.0 / float(GRID_N)
	for dy in [-1, 0, 1]:
		for dx in [-1, 0, 1]:
			if dx == 0 and dy == 0:
				continue
			var s := (float(cx) + 0.5 + float(dx)) * step
			var t := (float(cy) + 0.5 + float(dy)) * step
			var dir := cube_to_dir(face, tan((s - 0.5) * PI * 0.5), tan((t - 0.5) * PI * 0.5))
			var ncid := dir_to_chunk_id(dir)
			if ncid != cid and not seen.has(ncid):
				seen[ncid] = true
				out.append(ncid)
	return out


func get_config() -> Dictionary:
	return QUALITY_CONFIG.get(quality, QUALITY_CONFIG[&"MED"])


func select_chunks_in_radius(cam_dir: Vector3, radius_m: float) -> PackedInt32Array:
	var d := cam_dir.normalized()
	var start := dir_to_chunk_id(d)
	var visited: Dictionary = {start: true}
	var queue: Array[int] = [start]
	for n in chunk_neighbors(start):
		if not visited.has(n):
			visited[n] = true
			queue.append(n)
	var expand_limit := radius_m + 2.0 * MAX_HALF_DIAG
	var select_limit := radius_m + MAX_HALF_DIAG
	var result := PackedInt32Array()
	var head := 0
	while head < queue.size():
		var cid := queue[head]
		head += 1
		var dist := geodesic_distance(d, chunk_center_dir(cid))
		if dist <= select_limit:
			result.append(cid)
		if dist <= expand_limit:
			for n in chunk_neighbors(cid):
				if not visited.has(n):
					visited[n] = true
					queue.append(n)
	return result


func update_streaming(cam_dir: Vector3) -> Dictionary:
	_request_gen += 1
	var cfg := get_config()
	var desired := select_chunks_in_radius(cam_dir, float(cfg["load_radius"]))
	var desired_set: Dictionary = {}
	var queued: Dictionary = {}
	for waiting in pending_queue:
		queued[int(waiting["chunk_id"])] = true
	for cid in desired:
		desired_set[cid] = true
		if not active_chunks.has(cid) and not queued.has(cid):
			pending_queue.append({"chunk_id": cid, "gen": _request_gen})

	var unloaded: Array[int] = []
	var unload_limit := float(cfg["unload_radius"]) + MAX_HALF_DIAG
	for cid in active_chunks.keys():
		if geodesic_distance(cam_dir, chunk_center_dir(int(cid))) > unload_limit:
			unloaded.append(int(cid))
	for cid in unloaded:
		active_chunks.erase(cid)

	# Cancel stale pending chunks outside unload radius
	var filtered: Array[Dictionary] = []
	for item in pending_queue:
		var cid := int(item["chunk_id"])
		if geodesic_distance(cam_dir, chunk_center_dir(cid)) <= unload_limit:
			filtered.append(item)
	pending_queue = filtered

	var loaded: Array[int] = []
	var cap := int(cfg["hard_cap"])
	var built := 0
	while not pending_queue.is_empty() and built < MAX_BUILDS_PER_FRAME and active_chunks.size() < cap:
		var item: Dictionary = pending_queue.pop_front()
		var cid := int(item["chunk_id"])
		if not active_chunks.has(cid):
			active_chunks[cid] = true
			loaded.append(cid)
			built += 1

	return {"loaded": loaded, "unloaded": unloaded, "active_count": active_chunks.size(), "pending_count": pending_queue.size()}
