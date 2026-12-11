const stone_darkness: f32 = 0.55;
override shadows: bool = true;
fn material(input: MaterialInput) -> Surface {
    let vanilla = input.albedo * vec4<f32>(input.lit_tint, 1.0);
    if !shadows || frame.dimension != 0 || frame.sun_direction.y <= 0.0 || !stone_engine_present() {
        return Surface(vanilla);
    }
    let direct = clamp(dot(input.normal, frame.sun_direction), 0.0, 1.0)
        * max(input.light.y - input.light.x, 0.0) * (1.0 - frame.rain);
    if direct <= 0.0 { return Surface(vanilla); }
    let visibility = min(stone_visibility_at(input.position, input.normal),stone_caster_visibility(input.position,input.normal));
    return Surface(vec4<f32>(vanilla.rgb * (1.0 - stone_darkness * direct * (1.0 - visibility)), vanilla.a));
}
