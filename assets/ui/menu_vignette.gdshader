shader_type canvas_item;
render_mode unshaded;

void fragment() {
	vec2 p = (UV - vec2(0.5, 0.43)) * vec2(1.0, 1.15);
	float edge = smoothstep(0.18, 0.74, length(p));
	float ground = smoothstep(0.58, 1.0, UV.y);
	COLOR = vec4(vec3(0.039, 0.055, 0.086), 0.09 + 0.46 * edge + 0.20 * ground);
}
