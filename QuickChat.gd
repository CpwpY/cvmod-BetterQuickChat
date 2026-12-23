extends Node
## BetterQuickChat 2.2.2 — 快捷发言自定义（气泡/弹幕可切换、按钮竖排/横排） — 仅适配 0.73.0+
## 通过 ModLoader 的 aux_script 接口加载：apply(mod_root) 启用，reset() 停用。
##
## 做法：游戏里「快捷发言」那 5 个按钮就是普通节点，表情/内容/颜色都是可写属性。
## 本 mod 启动时读 user://BetterQuickChat.json，把自定义内容写进这些按钮；
## 不够就追加新按钮（最多 9 个，对应数字键 1-9），多了就隐藏。
## 2.2.0：气泡/弹幕可切换（默认气泡）、按钮竖排/横排可切换。
## 2.2.1：修复 9 条时键盘数字键 6-9 不响应（重排后按槽位重写按钮的 index），竖/横排 1-9 均对应。
## 2.2.2：适配 0.73.0 默认快捷发言翻译键 MsgQuickChat*：键原样写回原生按钮由 tr() 翻译发送；
##        内部/配置保存键（旧默认译文迁移为键），编辑器显示 tr(键)，过滤按键与多语言译文识别。

const MOD_TAG := "[QuickChat]"
const CONFIG_PATH := "user://BetterQuickChat.json"
const FAST_BTN_SCENE := "res://Scene/ShowMessage/one_fast_message_button.tscn"
const SETTINGS_PAGE := "操作"
const MAX_SLOTS := 9
const MAX_ICON_LEN := 6
const MAX_MESSAGE_LEN := 5
const ROW_HEIGHT := 42.0
const DEFAULT_BOX_POS := Vector2(330, 36)
const ORIGINAL_QUICK_MESSAGES := ["MsgQuickChatMine", "MsgQuickChatNice", "MsgQuickChatAttack", "MsgQuickChatGotIt", "MsgQuickChatOk"]
# 0.73.0 自带 en / ja / zh_CN / zh_TW 的原版快捷发言译文；用于跨语言过滤与旧配置默认项迁移。
const ORIGINAL_QUICK_TRANSLATIONS := {
	"MsgQuickChatMine": ["Mine", "こっち", "我的"],
	"MsgQuickChatNice": ["Nice", "ナイス", "好球"],
	"MsgQuickChatAttack": ["Spike", "アタック", "进攻", "進攻"],
	"MsgQuickChatGotIt": ["On it", "任せて", "我来", "我來"],
	"MsgQuickChatOk": ["OK"],
}
const MODE_BUBBLE := "bubble"
const MODE_DANMAKU := "danmaku"
const LAYOUT_VERTICAL := "vertical"
const LAYOUT_HORIZONTAL := "horizontal"
const LAYOUT_MAX_PER_LINE := 5
const DANMAKU_FONT_SIZE := 26
const DANMAKU_OUTLINE_SIZE := 5
const DANMAKU_LANES := 5
const DANMAKU_LANE_TOP := 62.0
const DANMAKU_LANE_HEIGHT := 40.0
const DANMAKU_SPEED := 280.0
const DANMAKU_ALPHA := 0.10
const DANMAKU_MAX_ACTIVE := 24

var _entries: Array = []
var _draft: Array = []
var _defaults: Array = []

var _box: VBoxContainer
var _buttons: Array = []
var _extras: Array = []
var _originals: Array = []
var _orig_restore: Array = []
var _box_min := Vector2.ZERO
var _box_size := Vector2.ZERO

var _settings_btn: Button

var _layer: CanvasLayer
var _rows_box: VBoxContainer
var _add_btn: Button
var _shield_check: CheckBox
var _layout_btn: Button
var _ui_open := false
var _booted := false

var _shield_messages := false
var _layout_enabled := false
var _layout_norm := Vector2.ZERO
var _filter_non_original := false
var _mode := MODE_BUBBLE
var _draft_mode := MODE_BUBBLE
var _button_layout := LAYOUT_VERTICAL
var _draft_layout := LAYOUT_VERTICAL
var _fast_content: Container
var _danmaku_alpha := 0.10
var _draft_alpha := 0.10
var _alpha_slider: HSlider
var _alpha_label: Label

var _filter_check: CheckBox
var _mode_btn: Button
var _layout_mode_btn: Button
var _danmaku_layer: CanvasLayer
var _danmaku_root: Control
var _danmaku_layer_pending := false
var _danmaku_hooked: Dictionary = {}
var _danmaku_lane_until: Array = []
var _danmaku_active: Array = []
var _danmaku_by_key: Dictionary = {}

var _chat_panel: Window
var _layout_layer: CanvasLayer
var _layout_preview: PanelContainer
var _layout_ui_open := false
var _layout_dragging := false
var _layout_drag_touch := false
var _layout_drag_index := -1
var _layout_drag_offset := Vector2.ZERO


# ============================ 生命周期 ============================

func apply(_mod_root: String) -> void:
	_booted = true
	process_priority = 1000
	set_process(true)
	_ensure_box()
	if _box == null:
		push_warning(MOD_TAG + " 找不到快捷发言容器，稍后重试")
		return
	_init_mod()


func _init_mod() -> void:
	if not _originals.is_empty():
		return
	_capture_originals()
	_entries = _load_entries()
	if _entries.is_empty():
		_entries = _clone_entries(_defaults)
	_load_options()
	_apply_entries()
	_ensure_settings_button()
	_apply_mode()


func reset() -> void:
	_booted = false
	set_process(false)
	_clear_danmaku()
	_danmaku_layer_pending = false
	if is_instance_valid(_danmaku_layer):
		_danmaku_layer.queue_free()
	_danmaku_layer = null
	_danmaku_root = null
	_close_layout_ui()
	_apply_shield(false)
	if is_instance_valid(_chat_panel):
		_leave_layout_runtime()
		if _chat_panel.visibility_changed.is_connected(_on_chat_visibility_changed):
			_chat_panel.visibility_changed.disconnect(_on_chat_visibility_changed)
	_chat_panel = null
	_hide_ui()
	if is_instance_valid(_layer):
		_layer.visible = false
		_layer.queue_free()
	_layer = null
	_rows_box = null
	_add_btn = null
	_ui_open = false

	if is_instance_valid(_settings_btn):
		var parent = _settings_btn.get_parent()
		if parent != null:
			parent.remove_child(_settings_btn)
		_settings_btn.queue_free()
	_settings_btn = null

	for b in _extras:
		if not is_instance_valid(b):
			continue
		var p = b.get_parent()
		if p != null:
			p.remove_child(b)
		b.queue_free()
	_extras.clear()

	if is_instance_valid(_box) and is_instance_valid(_fast_content):
		for b in _originals:
			if not is_instance_valid(b):
				continue
			var op = b.get_parent()
			if op != null and op != _box:
				op.remove_child(b)
			if b.get_parent() != _box:
				_box.add_child(b)
		_fast_content.queue_free()
		_fast_content = null

	if is_instance_valid(_box):
		for i in range(_originals.size()):
			var b = _originals[i]
			if not is_instance_valid(b):
				continue
			var d: Dictionary = _orig_restore[i]
			b.text = str(d.get("text", ""))
			b.set("message", d.get("message"))
			b.set("color", d.get("color"))
			b.set("index", d.get("index"))
			b.visible = bool(d.get("visible", true))
			b.set_process_input(bool(d.get("input", true)))
			b.set("clip_text", bool(d.get("clip", false)))
		_box.custom_minimum_size = _box_min
		if _box_size.x > 1.0 and _box_size.y > 1.0:
			_box.size = _box_size

	_buttons.clear()
	_originals.clear()
	_orig_restore.clear()
	_shield_check = null
	_layout_btn = null
	_filter_check = null
	_mode_btn = null
	_layout_mode_btn = null
	_alpha_slider = null
	_alpha_label = null
	_filter_non_original = false
	_mode = MODE_BUBBLE
	_draft_mode = MODE_BUBBLE
	_button_layout = LAYOUT_VERTICAL
	_draft_layout = LAYOUT_VERTICAL
	_danmaku_alpha = 0.10
	_draft_alpha = 0.10


func _process(_delta: float) -> void:
	if not _booted:
		return
	if _box == null or not is_instance_valid(_box):
		_ensure_box()
		if is_instance_valid(_box):
			_init_mod()
		return
	# 设置面板可能晚于 mod 初始化，保险起见持续检查
	if not is_instance_valid(_settings_btn):
		_ensure_settings_button()
	if _mode == MODE_DANMAKU:
		_apply_shield(true)
		_ensure_danmaku_layer()
		_hook_danmaku_players()


# ============================ 快捷发言文本（0.73 翻译键） ============================

func _is_default_quick_key(raw: String) -> bool:
	return ORIGINAL_QUICK_MESSAGES.has(raw)


func _display_message(raw: String) -> String:
	var s := str(raw)
	if _is_default_quick_key(s):
		return str(tr(s)).substr(0, MAX_MESSAGE_LEN)
	return s.substr(0, MAX_MESSAGE_LEN)


func _canonical_message(raw: String) -> String:
	# 默认项统一存 0.73 原生翻译键；旧配置里的原版译文（含简中旧默认）迁移为键，其余自定义保留原文。
	var s := str(raw)
	if _is_default_quick_key(s):
		return s
	for key in ORIGINAL_QUICK_MESSAGES:
		if s == str(tr(key)):
			return key
		var variants: Array = ORIGINAL_QUICK_TRANSLATIONS.get(key, [])
		if variants.has(s):
			return key
	return s.substr(0, MAX_MESSAGE_LEN)


func _button_message(raw: String) -> String:
	# 原生按钮的 message 若是默认键须完整保留，由游戏 _pressed() 动态 tr() 后 clip 发送。
	var s := str(raw)
	if _is_default_quick_key(s):
		return s
	return s.substr(0, MAX_MESSAGE_LEN)


# ============================ 快捷发言容器 ============================

func _ensure_box() -> void:
	if is_instance_valid(_box):
		return
	if not is_instance_valid(GameCanvs):
		return
	var pm = GameCanvs.player_message
	if pm != null and is_instance_valid(pm):
		if _chat_panel != pm:
			if is_instance_valid(_chat_panel) and _chat_panel.visibility_changed.is_connected(_on_chat_visibility_changed):
				_chat_panel.visibility_changed.disconnect(_on_chat_visibility_changed)
			_chat_panel = pm
		if not _chat_panel.visibility_changed.is_connected(_on_chat_visibility_changed):
			_chat_panel.visibility_changed.connect(_on_chat_visibility_changed)
		var fb = pm.get("fast_message_box")
		if fb is VBoxContainer:
			_box = fb
			return
	var fallback = GameCanvs.get_node_or_null(NodePath("MessageControl/FastMessageBox"))
	if fallback is VBoxContainer:
		_box = fallback


func _capture_originals() -> void:
	_originals.clear()
	_orig_restore.clear()
	_buttons.clear()

	for c in _box.get_children():
		if not (c is Button):
			continue
		var btn: Button = c
		_originals.append(btn)
		_orig_restore.append({
			"text": btn.text,
			"message": btn.get("message"),
			"color": btn.get("color"),
			"index": btn.get("index"),
			"visible": btn.visible,
			"input": btn.is_processing_input(),
			"clip": btn.clip_text,
		})

	_buttons = _originals.duplicate()
	_box_min = _box.custom_minimum_size
	_box_size = _box.size

	_defaults.clear()
	for i in range(_originals.size()):
		var d: Dictionary = _orig_restore[i]
		_defaults.append({
			"icon": str(d.get("text", "")),
			"message": str(d.get("message", "")),
			"color": d.get("color", Color.WHITE),
		})


func _make_extra_button():
	var scene = load(FAST_BTN_SCENE)
	if scene == null:
		return null
	var b = scene.instantiate()
	if b == null:
		return null
	if b is Button:
		b.name = "BQC_Fast_%d" % (_extras.size() + 6)
	_extras.append(b)
	return b


func _apply_entries() -> void:
	if not is_instance_valid(_box):
		return

	var need: int = clampi(_entries.size(), 0, MAX_SLOTS)
	while _buttons.size() < need:
		var b = _make_extra_button()
		if b == null:
			break
		_buttons.append(b)

	for i in range(_buttons.size()):
		var b = _buttons[i]
		if not is_instance_valid(b):
			continue
		if i < need:
			var e: Dictionary = _entries[i]
			b.text = str(e.get("icon", ""))
			b.set("message", _button_message(str(e.get("message", ""))))
			b.set("color", e.get("color", Color.WHITE))
			b.set("clip_text", true)
			b.visible = true
			b.set_process_input(true)
		else:
			b.visible = false
			b.set_process_input(false)

	_rebuild_fast_layout(need)


func _rebuild_fast_layout(need: int) -> void:
	if not is_instance_valid(_box):
		return
	# 先把所有快捷按钮从旧容器摘出来（原版 5 个按钮或上次生成的排列容器）
	for b in _buttons:
		if not is_instance_valid(b):
			continue
		var p = b.get_parent()
		if p != null:
			p.remove_child(b)
	if is_instance_valid(_fast_content):
		_fast_content.queue_free()
		_fast_content = null
	# 统一按钮宽度：原版竖排按钮宽约 41；太窄（单字符图标）会变成 8px 细条，按内容最小宽度取大值
	var btn_w: float = maxf(41.0, _box_size.x if _box_size.x > 1.0 else 41.0)
	for i in range(mini(need, _buttons.size())):
		var bb = _buttons[i]
		if is_instance_valid(bb):
			btn_w = maxf(btn_w, minf(72.0, bb.get_combined_minimum_size().x))
	for i in range(mini(need, _buttons.size())):
		var bb2 = _buttons[i]
		if is_instance_valid(bb2):
			bb2.custom_minimum_size = Vector2(btn_w, maxf(40.0, bb2.custom_minimum_size.y))
	var content: Container
	if _button_layout == LAYOUT_HORIZONTAL:
		# 横排：每排最多 5 个，6-9 个自动换到下一排；高度最多 2 排，不再拉长一列
		var rows := VBoxContainer.new()
		rows.name = "BQC_FastRows"
		rows.add_theme_constant_override("separation", 6)
		var row_count: int = int(ceil(float(need) / float(LAYOUT_MAX_PER_LINE)))
		for r in range(row_count):
			var row := HBoxContainer.new()
			row.name = "BQCRow%d" % r
			row.add_theme_constant_override("separation", 6)
			rows.add_child(row)
			for i in range(r * LAYOUT_MAX_PER_LINE, mini(need, (r + 1) * LAYOUT_MAX_PER_LINE)):
				var b = _buttons[i] if i < _buttons.size() else null
				if is_instance_valid(b):
					row.add_child(b)
		content = rows
	else:
		# 竖排：每列最多 5 个，6-9 个自动换到右侧下一列；高度最多 5 行
		var cols := HBoxContainer.new()
		cols.name = "BQC_FastCols"
		cols.add_theme_constant_override("separation", 8)
		var col_count: int = int(ceil(float(need) / float(LAYOUT_MAX_PER_LINE)))
		for c in range(col_count):
			var col := VBoxContainer.new()
			col.name = "BQCCol%d" % c
			col.add_theme_constant_override("separation", 4)
			cols.add_child(col)
			for i in range(c * LAYOUT_MAX_PER_LINE, mini(need, (c + 1) * LAYOUT_MAX_PER_LINE)):
				var b2 = _buttons[i] if i < _buttons.size() else null
				if is_instance_valid(b2):
					col.add_child(b2)
		content = cols
	content.name = "BQC_FastContent"
	_fast_content = content
	_box.add_child(content)
	# 外层仍用游戏原来的 FastMessageBox（位置由游戏脚本每帧更新），尺寸只包住内容
	var cmin: Vector2 = content.get_combined_minimum_size()
	_box.custom_minimum_size = cmin
	_box.size = cmin
	# 原生 OneFastMessageButton._ready() 用 get_index()+1 设数字键 index；BQC 把按钮放进嵌套列/排后，
	# 第 2 组按钮的局部索引会变成 1-4，导致数字键 6-9 无响应、1-4 额外命中。入树后按 BQC 槽位顺序重写。
	_sync_button_keys()
	call_deferred("_sync_button_keys")


func _sync_button_keys() -> void:
	if not _booted or not is_instance_valid(_box):
		return
	for i in range(mini(_buttons.size(), MAX_SLOTS)):
		var b = _buttons[i]
		if is_instance_valid(b) and b is Button:
			b.set("index", str(i + 1))


# ============================ 数据读写 ============================

func _clone_entries(src: Array) -> Array:
	var out: Array = []
	for e in src:
		out.append({
			"icon": str(e.get("icon", "")),
			"message": str(e.get("message", "")),
			"color": e.get("color", Color(1, 1, 1)),
		})
	return out


func _load_entries() -> Array:
	var out: Array = []
	if not FileAccess.file_exists(CONFIG_PATH):
		return out
	var f := FileAccess.open(CONFIG_PATH, FileAccess.READ)
	if f == null:
		return out
	var text := f.get_as_text()
	f.close()
	var data = JSON.parse_string(text)
	if not (data is Dictionary):
		return out
	var arr = data.get("slots", [])
	if not (arr is Array):
		return out

	for raw in arr:
		if not (raw is Dictionary):
			continue
		var icon := str(raw.get("icon", ""))
		var msg := _canonical_message(str(raw.get("message", "")))
		if msg == "":
			continue
		var col := Color(1, 1, 1)
		var col_v = raw.get("color", [1, 1, 1])
		if col_v is Array and col_v.size() >= 3:
			col = Color(float(col_v[0]), float(col_v[1]), float(col_v[2]))
		out.append({"icon": icon, "message": msg, "color": col})
		if out.size() >= MAX_SLOTS:
			break
	return out


func _load_options() -> void:
	_shield_messages = false
	_layout_enabled = false
	_layout_norm = Vector2.ZERO
	_filter_non_original = false
	_mode = MODE_BUBBLE
	_button_layout = LAYOUT_VERTICAL
	_danmaku_alpha = 0.10
	if not FileAccess.file_exists(CONFIG_PATH):
		return
	var f := FileAccess.open(CONFIG_PATH, FileAccess.READ)
	if f == null:
		return
	var text := f.get_as_text()
	f.close()
	var data = JSON.parse_string(text)
	if not (data is Dictionary):
		return

	# 2.0：只读弹幕过滤开关；旧的 shield_messages / layout 配置不再使用
	_filter_non_original = bool(data.get("filter_non_original", false))
	_mode = str(data.get("mode", MODE_BUBBLE))
	if _mode != MODE_BUBBLE and _mode != MODE_DANMAKU:
		_mode = MODE_BUBBLE
	_button_layout = str(data.get("button_layout", LAYOUT_VERTICAL))
	if _button_layout != LAYOUT_VERTICAL and _button_layout != LAYOUT_HORIZONTAL:
		_button_layout = LAYOUT_VERTICAL
	_danmaku_alpha = clampf(float(data.get("alpha", 0.10)), 0.05, 1.0)


func _write_state() -> void:
	var slots: Array = []
	for e in _entries:
		var c: Color = e.get("color", Color(1, 1, 1))
		slots.append({
			"icon": str(e.get("icon", "")),
			"message": str(e.get("message", "")),
			"color": [c.r, c.g, c.b],
		})
	var f := FileAccess.open(CONFIG_PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({
		"slots": slots,
		"filter_non_original": _filter_non_original,
		"mode": _mode,
		"button_layout": _button_layout,
		"alpha": _danmaku_alpha,
	}, "\t"))
	f.close()


func uninstall(_mod_root: String) -> void:
	if FileAccess.file_exists(CONFIG_PATH):
		DirAccess.remove_absolute(CONFIG_PATH)


# ============================ 屏蔽与位置 ============================

func _apply_shield(on: bool) -> void:
	if not is_instance_valid(Game):
		return
	var players = Game.get("players")
	if not (players is Array):
		return
	for p in players:
		if not is_instance_valid(p):
			continue
		var bubble = p.get("player_message")
		if bubble is Label:
			bubble.visible = not on


func _box_viewport_size() -> Vector2:
	var vp := get_viewport()
	if vp == null:
		return Vector2.ZERO
	return vp.get_visible_rect().size


func _default_box_pos() -> Vector2:
	if is_instance_valid(_chat_panel):
		return Vector2(
			float(_chat_panel.position.x) + float(_chat_panel.size.x) + 30.0,
			float(_chat_panel.position.y)
		)
	if is_instance_valid(_box):
		return _box.position
	return DEFAULT_BOX_POS


func _clamp_fast_box_pos(pos: Vector2, box_size: Vector2) -> Vector2:
	var vp := _box_viewport_size()
	if vp.x <= 0.0 or vp.y <= 0.0:
		return pos
	var s := box_size
	if s.x <= 0.0:
		s.x = 41.0
	if s.y <= 0.0:
		s.y = 286.0
	return Vector2(
		clampf(pos.x, 0.0, maxf(0.0, vp.x - s.x)),
		clampf(pos.y, 0.0, maxf(0.0, vp.y - s.y))
	)


func _apply_layout_position() -> void:
	if not is_instance_valid(_box):
		return
	var vp := _box_viewport_size()
	if vp.x <= 0.0 or vp.y <= 0.0:
		return
	_box.position = _clamp_fast_box_pos(_layout_norm * vp, _box.size)


func _enter_layout_runtime() -> void:
	if is_instance_valid(_chat_panel):
		_chat_panel.set_process(false)
	_apply_layout_position()


func _leave_layout_runtime() -> void:
	if is_instance_valid(_chat_panel):
		_chat_panel.set_process(_chat_panel.visible)
	if is_instance_valid(_box):
		_box.position = _clamp_fast_box_pos(_default_box_pos(), _box.size)


func _on_chat_visibility_changed() -> void:
	if not _booted or not _layout_enabled:
		return
	if is_instance_valid(_chat_panel):
		_chat_panel.set_process(false)
	_apply_layout_position()


func _clamp_layout_preview_pos(pos: Vector2) -> Vector2:
	var vp := _box_viewport_size()
	var s := Vector2(72.0, 286.0)
	if is_instance_valid(_layout_preview):
		s = _layout_preview.size
	if vp.x <= 0.0 or vp.y <= 0.0:
		return pos
	return Vector2(
		clampf(pos.x, 0.0, maxf(0.0, vp.x - s.x)),
		clampf(pos.y, 0.0, maxf(0.0, vp.y - s.y))
	)


func _open_layout_ui() -> void:
	if is_instance_valid(_layout_layer):
		return
	var vp := _box_viewport_size()
	if vp.x <= 0.0 or vp.y <= 0.0:
		return

	_layout_layer = CanvasLayer.new()
	_layout_layer.name = "BQC_LayoutLayer"
	_layout_layer.layer = 110
	get_tree().root.add_child(_layout_layer)
	_layout_ui_open = true

	var root := Control.new()
	root.name = "BQCLayoutRoot"
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.position = Vector2.ZERO
	root.size = vp
	_layout_layer.add_child(root)

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.82)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.position = Vector2.ZERO
	dim.size = vp
	root.add_child(dim)

	var hint := Label.new()
	hint.text = "拖动整列快捷发言到合适的位置；保存后立即生效"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint.add_theme_font_size_override("font_size", 22)
	hint.position = Vector2(20.0, 18.0)
	hint.size = Vector2(maxf(200.0, vp.x - 40.0), 40.0)
	root.add_child(hint)

	var preview := PanelContainer.new()
	preview.name = "BQCLayoutPreview"
	preview.mouse_filter = Control.MOUSE_FILTER_STOP
	var pstyle := StyleBoxFlat.new()
	pstyle.bg_color = Color(0.08, 0.09, 0.12, 0.96)
	pstyle.border_color = Color(1, 1, 1, 0.35)
	pstyle.set_border_width_all(1)
	pstyle.set_corner_radius_all(8)
	pstyle.content_margin_left = 6.0
	pstyle.content_margin_right = 6.0
	pstyle.content_margin_top = 6.0
	pstyle.content_margin_bottom = 6.0
	preview.add_theme_stylebox_override("panel", pstyle)
	root.add_child(preview)
	_layout_preview = preview

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview.add_child(col)

	var preview_entries: Array = _entries if not _entries.is_empty() else _defaults
	if preview_entries.is_empty():
		preview_entries = [{"icon": "🙏"}]
	for e in preview_entries:
		var b := Button.new()
		b.text = str(e.get("icon", ""))
		b.custom_minimum_size = Vector2(60, 40)
		b.focus_mode = Control.FOCUS_NONE
		b.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_theme_font_size_override("font_size", 22)
		col.add_child(b)

	var preview_h: float = 286.0
	if is_instance_valid(_box) and _box.size.y > 1.0:
		preview_h = _box.size.y
	preview.size = Vector2(72.0, maxf(preview_h, 46.0 * preview_entries.size() + 16.0))
	var init_pos := _layout_norm * vp if _layout_enabled else _default_box_pos()
	preview.global_position = _clamp_layout_preview_pos(init_pos)

	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 12)
	bar.position = Vector2(vp.x / 2.0 - 290.0, vp.y - 82.0)
	bar.size = Vector2(580.0, 50.0)
	root.add_child(bar)

	var bar_spacer_1 := Control.new()
	bar.add_child(bar_spacer_1)

	var save_btn := Button.new()
	save_btn.text = "保存位置"
	save_btn.custom_minimum_size = Vector2(170, 46)
	save_btn.focus_mode = Control.FOCUS_NONE
	save_btn.add_theme_font_size_override("font_size", 20)
	save_btn.pressed.connect(_on_layout_save_pressed)
	bar.add_child(save_btn)

	var default_btn := Button.new()
	default_btn.text = "使用默认位置"
	default_btn.custom_minimum_size = Vector2(210, 46)
	default_btn.focus_mode = Control.FOCUS_NONE
	default_btn.add_theme_font_size_override("font_size", 20)
	default_btn.pressed.connect(_on_layout_reset_pressed)
	bar.add_child(default_btn)

	var cancel_btn := Button.new()
	cancel_btn.text = "取消"
	cancel_btn.custom_minimum_size = Vector2(130, 46)
	cancel_btn.focus_mode = Control.FOCUS_NONE
	cancel_btn.add_theme_font_size_override("font_size", 20)
	cancel_btn.pressed.connect(_close_layout_ui)
	bar.add_child(cancel_btn)

	var bar_spacer_2 := Control.new()
	bar.add_child(bar_spacer_2)


func _close_layout_ui() -> void:
	_layout_dragging = false
	_layout_drag_touch = false
	_layout_drag_index = -1
	_layout_ui_open = false
	if is_instance_valid(_layout_layer):
		_layout_layer.queue_free()
	_layout_layer = null
	_layout_preview = null


func _input(event: InputEvent) -> void:
	if not _layout_ui_open or not is_instance_valid(_layout_preview):
		return

	# 触屏设备如果同时产生了“触摸 + 模拟鼠标”事件，拖拽以触摸事件为准。
	if _layout_dragging and event is InputEventScreenTouch and event.pressed:
		_layout_drag_touch = true
		_layout_drag_index = event.index
		get_viewport().set_input_as_handled()
		return

	if not _layout_dragging:
		var pressed := false
		var pos := Vector2.ZERO
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			pressed = true
			pos = event.position
			_layout_drag_touch = false
		elif event is InputEventScreenTouch and event.pressed:
			pressed = true
			pos = event.position
			_layout_drag_touch = true
			_layout_drag_index = event.index
		if not pressed:
			return
		if _layout_preview.get_global_rect().has_point(pos):
			_layout_dragging = true
			_layout_drag_offset = pos - _layout_preview.global_position
			get_viewport().set_input_as_handled()
		return

	var moved := false
	var move_pos := Vector2.ZERO
	if event is InputEventMouseMotion and not _layout_drag_touch:
		moved = true
		move_pos = event.position
	elif event is InputEventScreenDrag and _layout_drag_touch and event.index == _layout_drag_index:
		moved = true
		move_pos = event.position

	if moved:
		_layout_preview.global_position = _clamp_layout_preview_pos(move_pos - _layout_drag_offset)
		get_viewport().set_input_as_handled()

	var released := false
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed and not _layout_drag_touch:
		released = true
	elif event is InputEventScreenTouch and not event.pressed and _layout_drag_touch and event.index == _layout_drag_index:
		released = true

	if released:
		_layout_dragging = false
		_layout_drag_touch = false
		_layout_drag_index = -1
		get_viewport().set_input_as_handled()


func _on_layout_save_pressed() -> void:
	if not is_instance_valid(_layout_preview):
		return
	var vp := _box_viewport_size()
	if vp.x <= 0.0 or vp.y <= 0.0:
		return
	var pos := _layout_preview.global_position
	_layout_norm = Vector2(
		clampf(pos.x / vp.x, 0.0, 1.0),
		clampf(pos.y / vp.y, 0.0, 1.0)
	)
	_layout_enabled = true
	_write_state()
	_enter_layout_runtime()
	_close_layout_ui()


func _on_layout_reset_pressed() -> void:
	_layout_enabled = false
	_layout_norm = Vector2.ZERO
	_write_state()
	_leave_layout_runtime()
	_close_layout_ui()


# ============================ 设置入口 ============================

func _ensure_settings_button() -> void:
	if is_instance_valid(_settings_btn):
		return
	if not is_instance_valid(GameCanvs):
		return
	var st = GameCanvs.setting
	if st == null or not is_instance_valid(st):
		return
	var pages = st.get("setting_dic")
	if not (pages is Dictionary) or not pages.has(SETTINGS_PAGE):
		return
	var page = pages[SETTINGS_PAGE]
	if page == null or not is_instance_valid(page):
		return

	var b := Button.new()
	b.name = "BQC_EditButton"
	b.text = "自定义快捷发言"
	b.custom_minimum_size = Vector2(0, 50)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 20)
	b.pressed.connect(_open_ui)
	page.add_child(b)
	_settings_btn = b


# ============================ 编辑界面 ============================

func _ensure_ui() -> void:
	if is_instance_valid(_layer):
		return

	_layer = CanvasLayer.new()
	_layer.name = "BQC_EditorLayer"
	_layer.layer = 100
	get_tree().root.add_child(_layer)

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_layer.add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(920, 600)
	center.add_child(panel)

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.10, 0.11, 0.14, 0.98)
	style.border_color = Color(1, 1, 1, 0.16)
	style.set_border_width_all(2)
	style.set_corner_radius_all(12)
	panel.add_theme_stylebox_override("panel", style)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 14)
	panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	margin.add_child(vbox)

	var title := Label.new()
	title.text = "自定义快捷发言"
	title.add_theme_font_size_override("font_size", 26)
	vbox.add_child(title)

	var hint := Label.new()
	hint.text = "最多 9 条 · 第 N 条对应数字键 N · 内容最长 5 字 · 气泡/弹幕可切换 · 按钮排列可切换（竖排每列≤5 / 横排每排≤5）"
	hint.add_theme_font_size_override("font_size", 16)
	hint.modulate = Color(1, 1, 1, 0.6)
	vbox.add_child(hint)

	var options_row := HBoxContainer.new()
	options_row.add_theme_constant_override("separation", 12)
	vbox.add_child(options_row)

	_mode_btn = Button.new()
	_mode_btn.focus_mode = Control.FOCUS_NONE
	_mode_btn.custom_minimum_size = Vector2(170, 40)
	_mode_btn.add_theme_font_size_override("font_size", 18)
	_mode_btn.pressed.connect(_on_mode_btn_pressed)
	options_row.add_child(_mode_btn)

	_layout_mode_btn = Button.new()
	_layout_mode_btn.focus_mode = Control.FOCUS_NONE
	_layout_mode_btn.custom_minimum_size = Vector2(200, 40)
	_layout_mode_btn.add_theme_font_size_override("font_size", 18)
	_layout_mode_btn.pressed.connect(_on_layout_btn_pressed)
	options_row.add_child(_layout_mode_btn)

	_filter_check = CheckBox.new()
	_filter_check.text = "屏蔽非原版快捷发言"
	_filter_check.focus_mode = Control.FOCUS_NONE
	_filter_check.add_theme_font_size_override("font_size", 18)
	_filter_check.tooltip_text = "开启后只显示原版 5 句快捷发言（我的 / 好球 / 进攻 / 我来 / OK）；其他玩家用 mod 改过的内容不显示。自己的自定义内容也会被过滤，想看到就关掉。"
	options_row.add_child(_filter_check)

	var alpha_row := HBoxContainer.new()
	alpha_row.add_theme_constant_override("separation", 10)
	vbox.add_child(alpha_row)
	_alpha_label = Label.new()
	_alpha_label.add_theme_font_size_override("font_size", 17)
	_alpha_label.custom_minimum_size = Vector2(230, 0)
	alpha_row.add_child(_alpha_label)
	_alpha_slider = HSlider.new()
	_alpha_slider.min_value = 0.05
	_alpha_slider.max_value = 1.0
	_alpha_slider.step = 0.05
	_alpha_slider.value = _danmaku_alpha
	_alpha_slider.focus_mode = Control.FOCUS_NONE
	_alpha_slider.custom_minimum_size = Vector2(300, 32)
	_alpha_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_alpha_slider.value_changed.connect(_on_alpha_changed)
	alpha_row.add_child(_alpha_slider)
	var alpha_hint := Label.new()
	alpha_hint.text = "0.05 最淡 ~ 1.00 完全不透明（默认 0.10）"
	alpha_hint.add_theme_font_size_override("font_size", 14)
	alpha_hint.modulate = Color(1, 1, 1, 0.6)
	alpha_row.add_child(alpha_hint)
	_on_alpha_changed(_danmaku_alpha)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(0, 320)
	vbox.add_child(scroll)

	_rows_box = VBoxContainer.new()
	_rows_box.add_theme_constant_override("separation", 4)
	scroll.add_child(_rows_box)

	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 12)
	vbox.add_child(bar)

	_add_btn = Button.new()
	_add_btn.text = "＋ 添加一条"
	_add_btn.custom_minimum_size = Vector2(150, 46)
	_add_btn.focus_mode = Control.FOCUS_NONE
	_add_btn.add_theme_font_size_override("font_size", 20)
	_add_btn.pressed.connect(_on_add_pressed)
	bar.add_child(_add_btn)

	var reset_btn := Button.new()
	reset_btn.text = "恢复默认"
	reset_btn.custom_minimum_size = Vector2(120, 46)
	reset_btn.focus_mode = Control.FOCUS_NONE
	reset_btn.add_theme_font_size_override("font_size", 20)
	reset_btn.pressed.connect(_on_reset_pressed)
	bar.add_child(reset_btn)

	var spacer := Control.new()
	bar.add_child(spacer)

	var cancel_btn := Button.new()
	cancel_btn.text = "取消"
	cancel_btn.custom_minimum_size = Vector2(100, 46)
	cancel_btn.focus_mode = Control.FOCUS_NONE
	cancel_btn.add_theme_font_size_override("font_size", 20)
	cancel_btn.pressed.connect(_close_ui)
	bar.add_child(cancel_btn)

	var save_btn := Button.new()
	save_btn.text = "保存"
	save_btn.custom_minimum_size = Vector2(100, 46)
	save_btn.focus_mode = Control.FOCUS_NONE
	save_btn.add_theme_font_size_override("font_size", 20)
	save_btn.pressed.connect(_on_save_pressed)
	bar.add_child(save_btn)

	_layer.visible = false


func _open_ui() -> void:
	_ensure_ui()
	if not is_instance_valid(_layer):
		return
	_draft = _clone_entries(_entries)
	_draft_mode = _mode
	_draft_layout = _button_layout
	_draft_alpha = _danmaku_alpha
	_rebuild_rows()
	if is_instance_valid(_filter_check):
		_filter_check.button_pressed = _filter_non_original
	if is_instance_valid(_alpha_slider):
		_alpha_slider.set_value_no_signal(_draft_alpha)
	_on_alpha_changed(_draft_alpha)
	_update_mode_btn_text()
	_update_layout_btn_text()
	_layer.visible = true
	_ui_open = true


func _close_ui() -> void:
	_hide_ui()
	if is_instance_valid(_layer):
		_layer.visible = false
	_ui_open = false


func _hide_ui() -> void:
	if is_instance_valid(_rows_box):
		for c in _rows_box.get_children():
			_rows_box.remove_child(c)
			c.queue_free()


func _rebuild_rows() -> void:
	if not is_instance_valid(_rows_box):
		return
	for c in _rows_box.get_children():
		_rows_box.remove_child(c)
		c.queue_free()
	for i in range(_draft.size()):
		_make_row(i)
	if is_instance_valid(_add_btn):
		_add_btn.disabled = _draft.size() >= MAX_SLOTS


func _make_row(i: int) -> void:
	var e: Dictionary = _draft[i]

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)

	var num := Label.new()
	num.text = str(i + 1)
	num.custom_minimum_size = Vector2(24, 0)
	num.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	num.add_theme_font_size_override("font_size", 20)
	row.add_child(num)

	var icon := LineEdit.new()
	icon.text = str(e.get("icon", ""))
	icon.placeholder_text = "表情"
	icon.max_length = MAX_ICON_LEN
	icon.custom_minimum_size = Vector2(76, ROW_HEIGHT)
	icon.alignment = HORIZONTAL_ALIGNMENT_CENTER
	icon.add_theme_font_size_override("font_size", 24)
	icon.text_changed.connect(_on_icon_changed.bind(i))
	row.add_child(icon)

	var msg := LineEdit.new()
	msg.text = _display_message(str(e.get("message", "")))
	msg.placeholder_text = "发言内容"
	msg.max_length = MAX_MESSAGE_LEN
	msg.custom_minimum_size = Vector2(0, ROW_HEIGHT)
	msg.add_theme_font_size_override("font_size", 20)
	msg.text_changed.connect(_on_message_changed.bind(i))
	row.add_child(msg)

	var col := ColorPickerButton.new()
	col.color = e.get("color", Color(1, 1, 1))
	col.custom_minimum_size = Vector2(64, ROW_HEIGHT)
	col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	col.edit_alpha = false
	col.color_changed.connect(_on_color_changed.bind(i))
	row.add_child(col)

	var del := Button.new()
	del.text = "×"
	del.custom_minimum_size = Vector2(44, ROW_HEIGHT)
	del.focus_mode = Control.FOCUS_NONE
	del.add_theme_font_size_override("font_size", 22)
	del.disabled = _draft.size() <= 1
	del.pressed.connect(_on_delete_pressed.bind(i))
	row.add_child(del)

	_rows_box.add_child(row)


func _on_icon_changed(text: String, i: int) -> void:
	if i >= 0 and i < _draft.size():
		_draft[i]["icon"] = text


func _on_message_changed(text: String, i: int) -> void:
	if i >= 0 and i < _draft.size():
		_draft[i]["message"] = _canonical_message(text)


func _on_color_changed(color: Color, i: int) -> void:
	if i >= 0 and i < _draft.size():
		_draft[i]["color"] = color


func _on_delete_pressed(i: int) -> void:
	if _draft.size() <= 1 or i < 0 or i >= _draft.size():
		return
	_draft.remove_at(i)
	_rebuild_rows()


func _on_add_pressed() -> void:
	if _draft.size() >= MAX_SLOTS:
		return
	_draft.append({"icon": "💬", "message": "新消息", "color": Color(1, 1, 1)})
	_rebuild_rows()


func _on_reset_pressed() -> void:
	_draft = _clone_entries(_defaults)
	_draft_layout = LAYOUT_VERTICAL
	_update_layout_btn_text()
	_draft_alpha = DANMAKU_ALPHA
	if is_instance_valid(_alpha_slider):
		_alpha_slider.set_value_no_signal(_draft_alpha)
	_on_alpha_changed(_draft_alpha)
	_rebuild_rows()


func _on_alpha_changed(v: float) -> void:
	_draft_alpha = clampf(v, 0.05, 1.0)
	if is_instance_valid(_alpha_label):
		_alpha_label.text = "弹幕不透明度：%.2f" % _draft_alpha


func _on_save_pressed() -> void:
	var cleaned: Array = []
	for e in _draft:
		var icon := str(e.get("icon", ""))
		var msg := _canonical_message(str(e.get("message", "")))
		if msg.strip_edges() == "":
			continue
		if icon == "":
			icon = _display_message(msg).substr(0, 1)
		cleaned.append({
			"icon": icon,
			"message": msg,
			"color": e.get("color", Color(1, 1, 1)),
		})
		if cleaned.size() >= MAX_SLOTS:
			break

	if cleaned.is_empty():
		cleaned = _clone_entries(_defaults)

	_entries = cleaned
	if is_instance_valid(_filter_check):
		_filter_non_original = _filter_check.button_pressed
	_mode = _draft_mode
	_button_layout = _draft_layout
	_danmaku_alpha = clampf(_draft_alpha, 0.05, 1.0)
	_write_state()
	_apply_entries()
	_apply_mode()
	_close_ui()


# ============================ 弹幕 ============================

func _apply_mode() -> void:
	if _mode == MODE_DANMAKU:
		_apply_shield(true)
		_ensure_danmaku_layer()
		_hook_danmaku_players()
	else:
		_clear_danmaku()
		_apply_shield(false)


func _on_mode_btn_pressed() -> void:
	_draft_mode = MODE_DANMAKU if _draft_mode == MODE_BUBBLE else MODE_BUBBLE
	_update_mode_btn_text()


func _on_layout_btn_pressed() -> void:
	_draft_layout = LAYOUT_HORIZONTAL if _draft_layout == LAYOUT_VERTICAL else LAYOUT_VERTICAL
	_update_layout_btn_text()


func _update_layout_btn_text() -> void:
	if not is_instance_valid(_layout_mode_btn):
		return
	if _draft_layout == LAYOUT_HORIZONTAL:
		_layout_mode_btn.text = "排列：横排（每排≤5）"
		_layout_mode_btn.tooltip_text = "当前：横排排列，每排最多 5 个，6-9 个自动换到下一排；高度最多 2 排，不会拉长一列。点击切回竖排。"
	else:
		_layout_mode_btn.text = "排列：竖排（每列≤5）"
		_layout_mode_btn.tooltip_text = "当前：竖排排列，每列最多 5 个，6-9 个自动换到右侧下一列；高度最多 5 行，不会把一列拉长。点击切成横排。"


func _update_mode_btn_text() -> void:
	if not is_instance_valid(_mode_btn):
		return
	if _draft_mode == MODE_DANMAKU:
		_mode_btn.text = "模式：弹幕"
		_mode_btn.tooltip_text = "当前：弹幕模式（隐藏头顶气泡，玩家名：内容从上方飘过）；点击切换成气泡"
	else:
		_mode_btn.text = "模式：气泡"
		_mode_btn.tooltip_text = "当前：气泡模式（游戏原版头顶气泡）；点击切换成弹幕"


func _ensure_danmaku_layer() -> bool:
	if is_instance_valid(_danmaku_layer) and is_instance_valid(_danmaku_root):
		if _danmaku_layer.is_inside_tree():
			_danmaku_layer_pending = false
			return true
		if _danmaku_layer_pending:
			return false
		# 之前入树失败/未入树：清掉重建
		var old_layer = _danmaku_layer
		_danmaku_layer = null
		_danmaku_root = null
		if is_instance_valid(old_layer):
			old_layer.queue_free()
	if not is_inside_tree():
		return false
	if get_tree() == null or get_tree().root == null:
		return false
	var layer := CanvasLayer.new()
	layer.name = "BQC_DanmakuLayer"
	layer.layer = 80
	var root := Control.new()
	root.name = "DanmakuRoot"
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(root)
	_danmaku_layer = layer
	_danmaku_root = root
	_danmaku_layer_pending = true
	# 启动时 root 可能正在 setup children，直接 add_child 会失败且不报错返回；
	# 用 call_deferred 延后到当前帧末尾入树，_process 下一帧会重试并返回 true。
	get_tree().root.add_child.call_deferred(layer)
	return layer.is_inside_tree()


func _hook_danmaku_players() -> void:
	if not is_instance_valid(Game):
		return
	var players = Game.get("players")
	if not (players is Array):
		return
	for id in _danmaku_hooked.keys():
		var old = _danmaku_hooked[id]
		var old_pm = old.get("pm")
		if old_pm == null or not is_instance_valid(old_pm):
			_danmaku_hooked.erase(id)
	for p in players:
		if p == null or not is_instance_valid(p):
			continue
		var pm = p.get("player_message")
		if pm == null or not is_instance_valid(pm):
			continue
		var id: int = pm.get_instance_id()
		if _danmaku_hooked.has(id):
			continue
		if not pm.has_signal("on_message_change"):
			continue
		var cb: Callable = _on_danmaku_message.bind(p)
		pm.on_message_change.connect(cb)
		_danmaku_hooked[id] = {"pm": pm, "cb": cb, "player": p}


func _on_danmaku_message(player) -> void:
	if not _booted:
		return
	if _mode != MODE_DANMAKU:
		return
	if player == null or not is_instance_valid(player):
		return
	var pm = player.get("player_message")
	if pm == null or not is_instance_valid(pm):
		return
	var msg: String = str(pm.get("message")).strip_edges()
	if msg == "":
		return
	if _filter_non_original and not _is_original_quick_message(msg):
		return
	var col = pm.get("color")
	if not (col is Color):
		col = Color.WHITE
	_spawn_danmaku(player, msg, col)


func _is_original_quick_message(msg: String) -> bool:
	var s: String = msg.strip_edges()
	for key in ORIGINAL_QUICK_MESSAGES:
		if s == str(key):
			return true
		if s == str(tr(key)).substr(0, MAX_MESSAGE_LEN).strip_edges():
			return true
		var variants: Array = ORIGINAL_QUICK_TRANSLATIONS.get(key, [])
		for v in variants:
			if s == str(v).substr(0, MAX_MESSAGE_LEN).strip_edges():
				return true
	return false


func _player_display_name(player) -> String:
	var gname: String = ""
	if is_instance_valid(Game):
		gname = str(Game.get("player_name")).strip_edges()
	var is_local: bool = false
	var local_raw = player.get("is_local")
	if local_raw != null:
		is_local = bool(local_raw)
	if is_local and gname != "":
		return gname
	var nt_raw = player.get("name_text")
	if nt_raw != null:
		var nt: String = str(nt_raw).strip_edges()
		if nt != "":
			return nt
	if gname != "":
		return gname
	return "玩家"


func _spawn_danmaku(player, msg: String, color: Color) -> void:
	var pid: int = 0
	if player is Node:
		pid = player.get_instance_id()
	var key: String = "%d|%s" % [pid, msg]
	# 同一个玩家短时间内重复发同一条：前一条立即消失，再显示新的，防止刷屏
	if _danmaku_by_key.has(key):
		_remove_danmaku_entry(_danmaku_by_key[key])
	if _danmaku_active.size() >= DANMAKU_MAX_ACTIVE:
		return
	if not _ensure_danmaku_layer():
		return
	var vp: Vector2 = get_viewport().get_visible_rect().size
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 0)
	row.modulate = Color(1, 1, 1, 0)
	var name_label := _make_danmaku_label(_player_display_name(player) + "：", Color.WHITE)
	var body_label := _make_danmaku_label(msg, _readable_color(color))
	row.add_child(name_label)
	row.add_child(body_label)
	_danmaku_root.add_child(row)
	var ms: Vector2 = row.get_combined_minimum_size()
	row.size = ms
	var w: float = maxf(ms.x, 80.0)
	var lane: int = _pick_danmaku_lane()
	var y: float = DANMAKU_LANE_TOP + float(lane) * DANMAKU_LANE_HEIGHT
	var start_x: float = vp.x + 24.0
	var end_x: float = -w - 24.0
	row.position = Vector2(start_x, y)
	var travel: float = maxf(2.4, (start_x - end_x) / DANMAKU_SPEED)
	var tw := row.create_tween()
	tw.set_ignore_time_scale()
	tw.tween_property(row, "modulate:a", _danmaku_alpha, 0.22)
	tw.tween_property(row, "position:x", end_x, travel)
	tw.tween_property(row, "modulate:a", 0.0, 0.45)
	var entry: Dictionary = {"node": row, "key": key, "tween": tw}
	_danmaku_active.append(entry)
	_danmaku_by_key[key] = entry
	tw.tween_callback(_on_danmaku_done.bind(entry))


func _make_danmaku_label(text: String, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", DANMAKU_FONT_SIZE)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.50))
	l.add_theme_constant_override("outline_size", DANMAKU_OUTLINE_SIZE)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l


func _readable_color(c: Color) -> Color:
	var col: Color = c
	col.a = 1.0
	if col.v < 0.38:
		col = col.lightened(0.45)
	return col


func _pick_danmaku_lane() -> int:
	while _danmaku_lane_until.size() < DANMAKU_LANES:
		_danmaku_lane_until.append(0.0)
	var now: float = float(Time.get_ticks_msec()) / 1000.0
	var best: int = 0
	var best_until: float = INF
	for i in range(DANMAKU_LANES):
		var t: float = float(_danmaku_lane_until[i])
		if t < best_until:
			best_until = t
			best = i
	_danmaku_lane_until[best] = now + 0.85
	return best


func _on_danmaku_done(entry) -> void:
	_remove_danmaku_entry(entry)


func _remove_danmaku_entry(entry) -> void:
	if entry == null:
		return
	var key: String = str(entry.get("key", ""))
	var tw = entry.get("tween")
	if tw != null and tw.is_valid():
		tw.kill()
	_danmaku_active.erase(entry)
	if _danmaku_by_key.get(key) == entry:
		_danmaku_by_key.erase(key)
	var node = entry.get("node")
	if node != null and is_instance_valid(node):
		node.queue_free()


func _clear_danmaku() -> void:
	for id in _danmaku_hooked.keys():
		var d = _danmaku_hooked[id]
		var pm = d.get("pm")
		var cb = d.get("cb")
		if pm != null and is_instance_valid(pm) and cb is Callable and pm.on_message_change.is_connected(cb):
			pm.on_message_change.disconnect(cb)
	_danmaku_hooked.clear()
	for e in _danmaku_active.duplicate():
		_remove_danmaku_entry(e)
	_danmaku_active.clear()
	_danmaku_by_key.clear()
	_danmaku_lane_until.clear()
	if is_instance_valid(_danmaku_layer):
		_danmaku_layer.queue_free()
	_danmaku_layer = null
	_danmaku_root = null
