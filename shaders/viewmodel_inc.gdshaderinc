// Shared first-person projection (keeps the sign of the projection's Y scale, which is negative under Vulkan):
// own field of view + depth pulled in front of the world (reversed-Z: 1 = near).
#define VIEWMODEL_PROJECT \
	vec4 vm_view = MODELVIEW_MATRIX * vec4(VERTEX, 1.0); \
	mat4 vm_p = PROJECTION_MATRIX; \
	float vm_t = 1.0 / tan(radians(viewmodel_fov) * 0.5); \
	vm_p[0][0] *= vm_t / abs(vm_p[1][1]); \
	vm_p[1][1] = vm_t * sign(vm_p[1][1]); \
	POSITION = vm_p * vm_view; \
	POSITION.z = mix(POSITION.z, POSITION.w, 0.97);
