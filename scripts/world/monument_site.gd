class_name MonumentSite
extends Node3D
## Shared by the island's monuments (MilitaryMonument, ExclusionZone): a fixed layout of models placed on the
## levelled site, streamed in two layers by the WorldStreamer.
##   core   - always resident: whatever holds gameplay state (crates, NPCs) plus FarProxy, one merged low-detail mesh
##            of the big pieces with 64 px textures (a few draw calls).
##   detail - every structure and prop with full textures and colliders. Loaded on a worker thread when somebody
##            comes within DETAIL_LOAD m, instanced a few pieces per frame, freed again when everybody is beyond
##            DETAIL_UNLOAD m; built synchronously if somebody is already within DETAIL_REQUIRED m. Gameplay state
##            never lives in the detail layer, so unloading it can never reset, duplicate or lose anything.
## Subclasses fill _plan in build() ([group, model, x, z, yaw, y offset, collision, tilt, visibility]), set `center`
## and `map`, then call _build_layers().

const DETAIL_LOAD := 280.0          ## somebody this close (to the yard centre): start loading the detail layer
const DETAIL_REQUIRED := 200.0      ## ...this close and it is still not there: finish it now (one short hitch)
const DETAIL_UNLOAD := 320.0        ## everybody further than this for UNLOAD_GRACE s: free it
const UNLOAD_GRACE := 6.0
const SWAP_IN := 230.0              ## camera closer than this: draw the detail layer (when loaded)...
const SWAP_OUT := 250.0             ## ...further than this: draw FarProxy
const PROXY_MIN_VIS := 400.0        ## pieces visible at least this far go into FarProxy (buildings, walls)
const PROXY_TEX := 64               ## FarProxy texture size (px): what a 1k texture mips down to at 240 m anyway
const BUILD_BUDGET_USEC := 3000     ## detail pieces instanced per frame while streaming in

enum Detail { UNLOADED, LOADING, BUILDING, READY }

var detail_state := Detail.UNLOADED
var detail_loads := 0                     ## stats: how often the detail layer was streamed in / out
var detail_unloads := 0
var detail_sync_builds := 0               ## stats: times the detail layer had to be finished synchronously
var proxy: MeshInstance3D
var _detail: Node3D
var _plan: Array = []                     ## [group, model, x, z, yaw, y offset, collision, tilt, visibility]
var _build_i := 0
var _loading: Array[String] = []
var _unload_t := 0.0
var _proxy_parts := {}                    ## material key -> {mat, verts, normals, uvs, idx} while building FarProxy
var _small_tex := {}
var _dying: Array[Node] = []              ## unloaded detail pieces still being freed, a few per frame

var map: IslandMap
var center := Vector2.ZERO                ## site centre (world x, z); local coordinates are relative to it
var dir := "res://assets/models/monument/"
var detail_groups: Array[String] = ["Structures", "Perimeter", "Props"]
var _scenes := {}
var _shapes := {}


## First build: everything at once (behind the loading screen), collecting FarProxy on the way.
func _build_layers() -> void:
	position = Vector3(center.x, 0.0, center.y)
	for path in _plan_paths():
		_scenes[path.get_file().get_basename()] = load(path)
	_begin_detail()
	_build_detail(-1)
	_build_proxy()
	_detail.visible = true        # until the WorldStreamer takes over (or for good with -- --no-streaming)
	detail_loads = 0


## Path of a model's glb (subclasses may keep models in several folders).
func _model_path(model: String) -> String:
	return dir + model + ".glb"


## A collider was made for a placed piece (MilitaryMonument lists the fence panels soldiers see through).
func _collider_added(_model: String, _body: StaticBody3D) -> void:
	pass


## The detail layer was (re)started or dropped.
func _detail_reset() -> void:
	pass


func _group(nm: String, parent: Node = self) -> Node3D:
	var g := Node3D.new()
	g.name = nm
	parent.add_child(g)
	return g


# ---------------------------------------------------------------- detail streaming

## Called by the WorldStreamer a few times a second. `nearest` is the distance from the yard centre to the closest
## player (all players on the server), `camera` the distance to this peer's own camera.
func update_streaming(nearest: float, camera: float, delta: float) -> void:
	var d := minf(nearest, camera)
	if d < DETAIL_LOAD and detail_state == Detail.UNLOADED:
		_start_loading()
	if d < DETAIL_REQUIRED and detail_state != Detail.READY:
		_finish_now()
	if d > DETAIL_UNLOAD and detail_state != Detail.UNLOADED:
		_unload_t += delta
		if _unload_t >= UNLOAD_GRACE:
			_unload_detail()
	else:
		_unload_t = 0.0
	var show_detail := detail_state == Detail.READY and (camera < SWAP_IN or (camera < SWAP_OUT and _detail.visible))
	if _detail:
		_detail.visible = show_detail
	proxy.visible = not show_detail


func _plan_paths() -> Array[String]:
	var out: Array[String] = []
	for e in _plan:
		var path: String = _model_path(e[1])
		if not out.has(path):
			out.append(path)
	return out


func _start_loading() -> void:
	detail_state = Detail.LOADING
	_loading.clear()
	for path in _plan_paths():
		if ResourceLoader.load_threaded_request(path) == OK:
			_loading.append(path)
		else:
			_scenes[path.get_file().get_basename()] = load(path)


func _process(_delta: float) -> void:
	if not _dying.is_empty():
		var t0 := Time.get_ticks_usec()
		while not _dying.is_empty() and Time.get_ticks_usec() - t0 < BUILD_BUDGET_USEC:
			var n: Node = _dying.pop_back()
			if is_instance_valid(n):
				n.free()
	if detail_state == Detail.LOADING:
		for path in _loading.duplicate():
			var st := ResourceLoader.load_threaded_get_status(path)
			if st == ResourceLoader.THREAD_LOAD_LOADED or st == ResourceLoader.THREAD_LOAD_FAILED or st == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
				_take_loaded(path)
		if _loading.is_empty():
			_begin_detail()
	elif detail_state == Detail.BUILDING:
		_build_detail(BUILD_BUDGET_USEC)


func _take_loaded(path: String) -> void:
	var res := ResourceLoader.load_threaded_get(path)        # blocks until loaded if it is not yet
	_scenes[path.get_file().get_basename()] = res if res else load(path)
	_loading.erase(path)


func _begin_detail() -> void:
	_detail = _group("Detail")
	_detail.visible = false
	for g in detail_groups:
		_group(g, _detail)
	_detail_reset()
	_build_i = 0
	detail_state = Detail.BUILDING


## Instance planned pieces until the time budget is spent (budget < 0: all of them).
func _build_detail(budget_usec: int) -> void:
	var t0 := Time.get_ticks_usec()
	while _build_i < _plan.size():
		var e: Array = _plan[_build_i]
		_put(_detail.get_node(e[0]), e[1], e[2], e[3], e[4], e[5], e[6], e[7], e[8])
		_build_i += 1
		if budget_usec >= 0 and Time.get_ticks_usec() - t0 > budget_usec:
			return
	detail_state = Detail.READY
	detail_loads += 1


func _finish_now() -> void:
	var t0 := Time.get_ticks_msec()
	if detail_state == Detail.UNLOADED:
		_start_loading()
	if detail_state == Detail.LOADING:
		for path in _loading.duplicate():
			_take_loaded(path)
		_begin_detail()
	_build_detail(-1)
	detail_sync_builds += 1
	print("[%s] detail layer completed synchronously in %d ms" % [name, Time.get_ticks_msec() - t0])


## Free every detail piece and drop the scene references, so their meshes and textures leave memory. Crates,
## soldiers and FarProxy stay.
func _unload_detail() -> void:
	if detail_state == Detail.LOADING:
		for path in _loading.duplicate():
			_take_loaded(path)
	if _detail:
		# hidden at once, freed piece by piece over the next frames (nobody is within DETAIL_UNLOAD m, so the
		# colliders lingering for those few frames are never touched)
		_detail.visible = false
		_detail.name = "DetailUnloading"
		for g in _detail.get_children():
			_dying.append_array(g.get_children())
		_dying.push_front(_detail)            # popped last: the empty groups go with it
		_detail = null
	_detail_reset()
	_scenes.clear()
	_build_i = 0
	_unload_t = 0.0
	detail_state = Detail.UNLOADED
	detail_unloads += 1


# ---------------------------------------------------------------- FarProxy

## Merge the buildings and walls into one mesh, one surface per material (cheap 64 px copies of the textures,
## no normal maps), with automatic LODs. Kept for the whole session; drawn only when the detail layer is not.
func _build_proxy() -> void:
	var im := ImporterMesh.new()
	for key in _proxy_parts:
		var part: Dictionary = _proxy_parts[key]
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = part.verts
		arrays[Mesh.ARRAY_NORMAL] = part.normals
		arrays[Mesh.ARRAY_TEX_UV] = part.uvs
		arrays[Mesh.ARRAY_INDEX] = part.idx
		im.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, part.mat, String(key))
	im.generate_lods(25.0, 60.0, [])
	proxy = MeshInstance3D.new()
	proxy.name = "FarProxy"
	proxy.mesh = im.get_mesh()
	proxy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	proxy.visibility_range_end = 600.0
	proxy.visibility_range_end_margin = 10.0
	proxy.visible = false
	add_child(proxy)
	_proxy_parts.clear()
	_small_tex.clear()


func _collect_proxy(mi: MeshInstance3D) -> void:
	var xf := global_transform.affine_inverse() * mi.global_transform
	var nb := xf.basis.inverse().transposed()
	var mesh := mi.mesh
	for si in mesh.get_surface_count():
		var src := mi.get_active_material(si) as BaseMaterial3D
		if src and src.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
			continue
		var key := "%s_%s" % [src.resource_name if src else "none", src.albedo_color.to_html() if src else ""]
		if not _proxy_parts.has(key):
			_proxy_parts[key] = {"mat": _proxy_material(src), "verts": PackedVector3Array(), "normals": PackedVector3Array(),
				"uvs": PackedVector2Array(), "idx": PackedInt32Array()}
		var part: Dictionary = _proxy_parts[key]
		var a := mesh.surface_get_arrays(si)
		var base: int = part.verts.size()
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var nrm = a[Mesh.ARRAY_NORMAL]
		var uv = a[Mesh.ARRAY_TEX_UV]
		for k in v.size():
			part.verts.append(xf * v[k])
			part.normals.append((nb * nrm[k]).normalized() if nrm else Vector3.UP)
			part.uvs.append(uv[k] if uv else Vector2.ZERO)
		var ix = a[Mesh.ARRAY_INDEX]
		if ix:
			for k in ix:
				part.idx.append(base + k)
		else:
			for k in v.size():
				part.idx.append(base + k)


func _proxy_material(src: BaseMaterial3D) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	if src == null:
		return m
	m.albedo_color = src.albedo_color
	m.albedo_texture = _small(src.albedo_texture)
	m.roughness = src.roughness
	m.metallic = src.metallic
	m.metallic_specular = src.metallic_specular
	m.cull_mode = src.cull_mode
	m.vertex_color_use_as_albedo = src.vertex_color_use_as_albedo
	m.texture_filter = src.texture_filter
	return m


## A PROXY_TEX copy of a texture: the matching mip level cut straight out of the (compressed) image.
func _small(tex: Texture2D) -> Texture2D:
	if tex == null:
		return null
	if _small_tex.has(tex):
		return _small_tex[tex]
	var img := tex.get_image()
	var out: Image = null
	if img and img.has_mipmaps():
		var w := img.get_width()
		var h := img.get_height()
		var lvl := 0
		while (w > PROXY_TEX or h > PROXY_TEX) and lvl < img.get_mipmap_count():
			w = maxi(1, w / 2)
			h = maxi(1, h / 2)
			lvl += 1
		out = Image.create_from_data(w, h, true, img.get_format(), img.get_data().slice(img.get_mipmap_offset(lvl)))
	elif img:
		out = img.duplicate()
		if out.is_compressed():
			out.decompress()
		out.resize(PROXY_TEX, PROXY_TEX, Image.INTERPOLATE_BILINEAR)
		out.generate_mipmaps()
	var t: Texture2D = ImageTexture.create_from_image(out) if out else null
	_small_tex[tex] = t
	return t


## Ground height at a local position (the yard is exactly flat; props just outside it follow the terrain).
func _ground(lx: float, lz: float) -> float:
	return map.height_at(center.x + lx, center.y + lz)


func _put(parent: Node3D, model: String, lx: float, lz: float, yaw: float, y_off: float, collide: String, tilt: float, vis: float) -> Node3D:
	if not _scenes.has(model):
		_scenes[model] = load(_model_path(model))
	var n := (_scenes[model] as PackedScene).instantiate() as Node3D
	n.name = model.capitalize().replace(" ", "")
	var basis := Basis(Vector3.UP, deg_to_rad(yaw)) * Basis(Vector3.RIGHT, deg_to_rad(tilt))
	n.transform = Transform3D(basis, Vector3(lx, _ground(lx, lz) + y_off, lz))
	parent.add_child(n)
	for mi: MeshInstance3D in n.find_children("*", "MeshInstance3D", true, false):
		var helper := String(mi.name).begins_with("COL")
		mi.visible = not helper
		mi.visibility_range_end = vis
		if proxy == null and not helper and vis >= PROXY_MIN_VIS:
			_collect_proxy(mi)
		if collide == "none" and not helper:
			continue
		var body := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var shape_kind := "tri" if helper else ("box" if model == "fence" else collide)
		cs.shape = _shape(mi.mesh, shape_kind, "%s/%s" % [model, mi.name])
		if shape_kind == "box":
			cs.position = mi.mesh.get_aabb().get_center()
		if String(mi.name) == "COLStairs":
			# the stair ramp sits below the tread nosings (0.2 m lips the player can't step over): push it 0.45 m
			# out along the stair run so it rides just above every tread edge, ending level with the deck
			body.position = Vector3(0.0, 0.0, 0.45)
		body.add_child(cs)
		mi.add_child(body)
		_collider_added(model, body)
	return n


## Collision shapes are cached by model / mesh name (not by Mesh object), so they survive the detail layer being
## unloaded and make streaming it back in cheap.
func _shape(mesh: Mesh, kind: String, id: String) -> Shape3D:
	var key := "%s_%s" % [id, kind]
	if not _shapes.has(key):
		if kind == "box":
			var panel := BoxShape3D.new()
			panel.size = mesh.get_aabb().size
			_shapes[key] = panel
		else:
			_shapes[key] = mesh.create_trimesh_shape() if kind == "tri" else mesh.create_convex_shape(true, true)
			# Render meshes used as trimesh colliders (no COL helper) can be dense scans: a wolf pressing into the
			# 11.6k-triangle rubble pile cost ~1 s of physics per second (island-walk). Hand-made COL helpers stay
			# exact; dense render meshes get a clustered copy (10 cm cells: walk/shoot surfaces stay within cm).
			if kind == "tri" and not id.contains("/COL"):
				var tris := 0
				for i in mesh.get_surface_count():
					tris += mesh.surface_get_array_index_len(i) / 3
				if tris > SIMPLIFY_ABOVE:
					var simple := Props.simplified_trimesh(mesh, 0.1)
					if debug_shapes:
						print("[%s] collider %s: %d -> %d triangles" % [name, id, tris, simple.get_faces().size() / 3])
					_shapes[key] = simple
	return _shapes[key]


const SIMPLIFY_ABOVE := 2000
static var debug_shapes := OS.get_cmdline_user_args().has("--debug-shapes")
