shader_type spatial;
render_mode unshaded, shadows_disabled;
// Провода между домами: готовая тонкая трубка. Вдали раздувается по нормали до точки экрана, иначе рвётся на штрихи (как props/wire.gdshader).
uniform vec3 tint : source_color = vec3(0.045, 0.043, 0.05);
uniform float radius = 0.011; // какой трубка сделана, м

void vertex() {
	float z = max(-(MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).z, 0.05);
	float px = 2.0 * z / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
	VERTEX += NORMAL * max(px * 0.7 - radius, 0.0); // 0,7: у трубки 3–4 грани, силуэт уже окружности
}

void fragment() {
	ALBEDO = tint;
}
