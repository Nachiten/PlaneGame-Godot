shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;

// Shader procedural para terreno de montañas estilizado Low-Poly
// Colores vibrantes: pasto verde en valles, faldas boscosas, roca en laderas y nieve en cumbres altas

// Paleta de colores estilizada Low-Poly (tonos naturales cohesivos)
uniform vec4 valley_color : source_color = vec4(0.32, 0.48, 0.26, 1.0);   // Pasto de valle suave
uniform vec4 foothill_color : source_color = vec4(0.21, 0.35, 0.20, 1.0); // Verde pino en faldas
uniform vec4 rock_color : source_color = vec4(0.45, 0.41, 0.38, 1.0);     // Roca cálida de montaña
uniform vec4 snow_color : source_color = vec4(0.95, 0.97, 1.0, 1.0);      // Nieve en cumbres

// Umbrales de Elevación (calibrados a la altura real de las cordilleras ~50m-340m)
uniform float grass_max_height : hint_range(0.0, 300.0) = 95.0;
uniform float foothill_blend : hint_range(5.0, 100.0) = 30.0;
uniform float rock_start_height : hint_range(50.0, 400.0) = 145.0;
uniform float rock_blend : hint_range(10.0, 100.0) = 35.0;
uniform float snow_start_height : hint_range(150.0, 500.0) = 235.0;
uniform float snow_blend : hint_range(10.0, 100.0) = 28.0;

// Umbral de acantilado: laderas empinadas (< ~44° desde la horizontal) muestran roca
uniform float cliff_slope_threshold : hint_range(0.0, 1.0) = 0.72;

varying float v_world_y;
varying vec3 v_world_normal;

void vertex() {
	v_world_y = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float flatness = clamp(v_world_normal.y, 0.0, 1.0);
	
	// 1. Capa verde de pasto a bosque/faldas
	float foothill_factor = smoothstep(grass_max_height - foothill_blend, grass_max_height + foothill_blend, v_world_y);
	vec3 green_layer = mix(valley_color.rgb, foothill_color.rgb, foothill_factor);
	
	// 2. Transición a roca por altura
	float rock_by_height = smoothstep(rock_start_height, rock_start_height + rock_blend, v_world_y);
	
	// Acantilados y laderas empinadas muestran roca incluso en cotas medias
	float cliff_factor = 1.0 - smoothstep(cliff_slope_threshold - 0.12, cliff_slope_threshold + 0.08, flatness);
	
	float to_rock = clamp(max(rock_by_height, cliff_factor * 0.95), 0.0, 1.0);
	vec3 terrain_base = mix(green_layer, rock_color.rgb, to_rock);
	
	// 3. Nieve en las cimas altas (se adhiere mejor en zonas menos verticales)
	float snow_by_height = smoothstep(snow_start_height, snow_start_height + snow_blend, v_world_y);
	float snow_adhesion = smoothstep(0.45, 0.70, flatness);
	float to_snow = clamp(snow_by_height * snow_adhesion, 0.0, 1.0);
	
	vec3 final_color = mix(terrain_base, snow_color.rgb, to_snow);
	
	ALBEDO = final_color;
	ROUGHNESS = mix(0.9, 0.5, to_snow);
	SPECULAR = 0.15;
}
