# VhsCompositor.gd — bande VHS en CompositorEffect (rapport Gemini 2, 3.6) : appliquee dans le tampon
# HDR lineaire, avant le tonemapping, pour que le bavement de chrominance et le bruit de tete
# s'eclairent comme le reste de l'image (au lieu d'etre peints par-dessus en fin de chaine).
#   - chrominance YIQ floutee horizontalement (bande passante ~0,5 MHz du VHS) et decalee ;
#   - luminance legerement adoucie ;
#   - bande de commutation des tetes en bas de l'image, lignes de bruit rares.
class_name BkrVhsCompositor
extends CompositorEffect

var amount: float = 1.0
var time_s: float = 0.0

var _rd: RenderingDevice
var _shader: RID
var _pipeline: RID

const SRC := """
#version 450
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(rgba16f, set = 0, binding = 0) uniform image2D color_image;
layout(push_constant, std430) uniform Params {
	vec2 size;
	float amount;
	float time_s;
} p;

vec3 to_yiq(vec3 c) {
	return vec3(dot(c, vec3(0.299, 0.587, 0.114)),
		dot(c, vec3(0.596, -0.274, -0.322)),
		dot(c, vec3(0.211, -0.523, 0.312)));
}
vec3 from_yiq(vec3 y) {
	return vec3(y.x + 0.956 * y.y + 0.621 * y.z,
		y.x - 0.272 * y.y - 0.647 * y.z,
		y.x - 1.106 * y.y + 1.703 * y.z);
}
float h1(float n) { return fract(sin(n * 12.9898) * 43758.5453); }

void main() {
	ivec2 px = ivec2(gl_GlobalInvocationID.xy);
	ivec2 sz = ivec2(p.size);
	if (px.x >= sz.x || px.y >= sz.y) return;
	float line = float(px.y);
	// decalage horizontal par ligne : instabilite de la base de temps, et commutation des tetes
	float v = line / p.size.y;
	float jitter = (h1(line + floor(p.time_s * 30.0) * 7.0) - 0.5) * 1.2;
	float head = smoothstep(0.955, 1.0, v);
	jitter += head * (8.0 + 6.0 * h1(floor(p.time_s * 60.0))) ;
	int sx = int(jitter * p.amount);
	// luminance : flou leger sur 3 pixels ; chrominance : flou large (~14 px a 1080p) decale a droite
	float sc = p.size.x / 1920.0;
	int cw = max(2, int(7.0 * sc));
	vec3 ysum = vec3(0.0);
	float yl = 0.0;
	for (int k = -1; k <= 1; k++) {
		ivec2 q = ivec2(clamp(px.x + sx + k, 0, sz.x - 1), px.y);
		yl += to_yiq(imageLoad(color_image, q).rgb).x * (k == 0 ? 0.5 : 0.25);
	}
	vec2 ch = vec2(0.0);
	float wsum = 0.0;
	for (int k = -cw; k <= cw; k++) {
		ivec2 q = ivec2(clamp(px.x + sx + k - cw / 2, 0, sz.x - 1), px.y);
		float w = 1.0 - abs(float(k)) / float(cw + 1);
		ch += to_yiq(imageLoad(color_image, q).rgb).yz * w;
		wsum += w;
	}
	ch /= wsum;
	vec3 orig = imageLoad(color_image, px).rgb;
	vec3 o = to_yiq(orig);
	vec3 res = from_yiq(vec3(mix(o.x, yl, 0.6), ch * 0.88));
	// lignes de bruit rares (drop-out) et neige dans la bande de tete
	float drop = step(0.9993, h1(line * 0.37 + floor(p.time_s * 24.0) * 3.1));
	float snow = h1(float(px.x) * 0.11 + line * 1.7 + p.time_s * 97.0);
	res = mix(res, vec3(snow * 0.6), drop * 0.7 + head * 0.35);
	res = max(res, vec3(0.0));
	imageStore(color_image, px, vec4(mix(orig, res, p.amount), 1.0));
}
"""

func _init() -> void:
	effect_callback_type = CompositorEffect.EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	_rd = RenderingServer.get_rendering_device()
	if _rd == null:
		return
	var src := RDShaderSource.new()
	src.language = RenderingDevice.SHADER_LANGUAGE_GLSL
	src.source_compute = SRC
	var spirv := _rd.shader_compile_spirv_from_source(src)
	if spirv.compile_error_compute != "":
		push_error("VHS : compilation du shader impossible : " + spirv.compile_error_compute)
		return
	_shader = _rd.shader_create_from_spirv(spirv)
	if _shader.is_valid():
		_pipeline = _rd.compute_pipeline_create(_shader)

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _rd != null and _shader.is_valid():
		_rd.free_rid(_shader)

func _render_callback(cb_type: int, data: RenderData) -> void:
	if _rd == null or not _pipeline.is_valid() or amount <= 0.001:
		return
	if cb_type != CompositorEffect.EFFECT_CALLBACK_TYPE_POST_TRANSPARENT:
		return
	var buffers := data.get_render_scene_buffers() as RenderSceneBuffersRD
	if buffers == null:
		return
	var size := buffers.get_internal_size()
	if size.x == 0 or size.y == 0:
		return
	var groups := Vector3i((size.x - 1) / 8 + 1, (size.y - 1) / 8 + 1, 1)
	var pc := PackedFloat32Array([float(size.x), float(size.y), amount, time_s])
	for view in buffers.get_view_count():
		var img := buffers.get_color_layer(view)
		var u := RDUniform.new()
		u.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
		u.binding = 0
		u.add_id(img)
		var set_rid := UniformSetCacheRD.get_cache(_shader, 0, [u])
		var cl := _rd.compute_list_begin()
		_rd.compute_list_bind_compute_pipeline(cl, _pipeline)
		_rd.compute_list_bind_uniform_set(cl, set_rid, 0)
		_rd.compute_list_set_push_constant(cl, pc.to_byte_array(), pc.size() * 4)
		_rd.compute_list_dispatch(cl, groups.x, groups.y, groups.z)
		_rd.compute_list_end()
