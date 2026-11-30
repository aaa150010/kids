shader_type canvas_item;
render_mode unshaded;

uniform vec4 fluid_color : source_color = vec4(0.13, 0.62, 0.94, 1.0);
uniform bool steam = false;

void fragment() {
	vec2 pixel = TEXTURE_PIXEL_SIZE;
	float density = texture(TEXTURE, UV).a * 0.40;
	density += texture(TEXTURE, UV + vec2(pixel.x, 0.0)).a * 0.15;
	density += texture(TEXTURE, UV - vec2(pixel.x, 0.0)).a * 0.15;
	density += texture(TEXTURE, UV + vec2(0.0, pixel.y)).a * 0.15;
	density += texture(TEXTURE, UV - vec2(0.0, pixel.y)).a * 0.15;
	float edge = smoothstep(0.24, 0.57, density);
	float highlight = texture(TEXTURE, UV + vec2(0.0, pixel.y * 1.5)).a;
	vec3 surface = mix(fluid_color.rgb, vec3(0.91, 0.98, 1.0), max(0.0, density - highlight) * 0.35);
	COLOR = vec4(surface, edge * (steam ? 0.62 : 0.96));
}
