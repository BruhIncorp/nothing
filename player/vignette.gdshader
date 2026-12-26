shader_type canvas_item;

uniform vec4 color : source_color = vec4(1.0, 0.0, 0.5, 1.0);
uniform float multiplier : hint_range(0.0, 1.0) = 0.55;
uniform float softness : hint_range(0.0, 1.5) = 0.85;

void fragment() {
	float dist = distance(UV, vec2(0.5));
	float vignette = smoothstep(multiplier, softness, dist);
	COLOR = vec4(color.rgb, vignette * color.a);
}
