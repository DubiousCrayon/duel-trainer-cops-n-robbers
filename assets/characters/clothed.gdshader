// Base body + painted-on clothes. clothing_mask: red = top, green = pants, blue = shoes.
shader_type spatial;

uniform sampler2D base_tex : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic;
uniform sampler2D rough_tex : hint_roughness_r, filter_linear_mipmap;
uniform sampler2D mask_tex : filter_linear_mipmap;
uniform vec3 top_color : source_color = vec3(0.12, 0.13, 0.15);
uniform vec3 pants_color : source_color = vec3(0.1, 0.1, 0.11);
uniform vec3 shoe_color : source_color = vec3(0.85, 0.85, 0.82);
uniform float cloth_normal_keep = 0.25;   // how much body detail shows through cloth

// Cheap fabric weave so cloth isn't flat paint.
float weave(vec2 uv) {
	vec2 p = uv * 900.0;
	return 0.5 + 0.5 * sin(p.x) * sin(p.y);
}

void fragment() {
	vec3 m = texture(mask_tex, UV).rgb;
	float cloth = clamp(m.r + m.g + m.b, 0.0, 1.0);
	vec3 skin = texture(base_tex, UV).rgb;
	vec3 c = top_color * m.r + pants_color * m.g + shoe_color * m.b;
	c /= max(cloth, 0.001);
	c *= 0.92 + 0.08 * weave(UV);
	ALBEDO = mix(skin, c, cloth);
	ROUGHNESS = mix(texture(rough_tex, UV).r, 0.92, cloth);
	vec3 n = texture(normal_tex, UV).rgb;
	NORMAL_MAP = mix(n, mix(vec3(0.5, 0.5, 1.0), n, cloth_normal_keep), cloth);
}
