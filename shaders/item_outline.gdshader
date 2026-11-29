shader_type canvas_item;

uniform vec4 outline_color : source_color = vec4(0.08, 0.16, 0.25, 0.92);
uniform float outline_width = 2.5;

void fragment() {
	vec4 texel = texture(TEXTURE, UV);
	if (texel.a > 0.01) {
		COLOR = texel * COLOR;
	} else {
		float alpha = 0.0;
		alpha = max(alpha, texture(TEXTURE, UV + vec2(TEXTURE_PIXEL_SIZE.x * outline_width, 0.0)).a);
		alpha = max(alpha, texture(TEXTURE, UV - vec2(TEXTURE_PIXEL_SIZE.x * outline_width, 0.0)).a);
		alpha = max(alpha, texture(TEXTURE, UV + vec2(0.0, TEXTURE_PIXEL_SIZE.y * outline_width)).a);
		alpha = max(alpha, texture(TEXTURE, UV - vec2(0.0, TEXTURE_PIXEL_SIZE.y * outline_width)).a);
		alpha = max(alpha, texture(TEXTURE, UV + TEXTURE_PIXEL_SIZE * outline_width).a);
		alpha = max(alpha, texture(TEXTURE, UV - TEXTURE_PIXEL_SIZE * outline_width).a);
		alpha = max(alpha, texture(TEXTURE, UV + vec2(TEXTURE_PIXEL_SIZE.x, -TEXTURE_PIXEL_SIZE.y) * outline_width).a);
		alpha = max(alpha, texture(TEXTURE, UV + vec2(-TEXTURE_PIXEL_SIZE.x, TEXTURE_PIXEL_SIZE.y) * outline_width).a);
		COLOR = vec4(outline_color.rgb, outline_color.a * alpha) * COLOR;
	}
}
