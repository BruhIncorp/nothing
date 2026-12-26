extends ColorRect

@export_range(0.0, 1.0) var opacity: float = 0.5

func _ready() -> void:
	set_random_bright_color()
	# Automatically trigger whenever the node is shown or hidden
	visibility_changed.connect(_on_visibility_changed)

func _on_visibility_changed() -> void:
	# Check is_visible_in_tree() so it only changes when becoming visible
	if is_visible_in_tree():
		set_random_bright_color()

func set_random_bright_color() -> void:
	var random_color := Color.from_hsv(randf(), randf_range(0.85, 1.0), 1.0, opacity)
	
	var mat := material as ShaderMaterial
	if mat:
		mat.set_shader_parameter("color", random_color)
