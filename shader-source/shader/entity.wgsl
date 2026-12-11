override mob_shadows: bool = true;
fn entity(input: EntityInput) -> Surface {
    let texel = input.albedo.rgb * input.tint.rgb;
    let surface = mix(texel, input.overlay.rgb, input.overlay.a);
    // Full-bright mob layers are submitted with both packed light channels at 15.
    let is_mob = input.kind == 0u;
    let fullbright = is_mob && input.full_light;
    let emitted = select(0.0, 1.0, fullbright);
    // `mix(x,1.0,emitted)` is x or 1.0 because emitted is strictly 0/1.
    // Avoid evaluating cave_gain at all for an emissive fullbright layer.
    var ambient = 1.0;
    if !fullbright { ambient = cave_gain(input.light); }
    var lit = surface * input.shade * input.lightmap * ambient;
    if mob_shadows && is_mob && !fullbright && frame.dimension == 0 && input.light.y > 0.05
        && frame.sun_direction.y > 0.0 && stone_engine_present() {
        let vis = stone_visibility_at(input.position, vec3<f32>(0.0));
        lit *= 1.0 - (1.0 - vis) * 0.53 * input.light.y * (1.0 - frame.rain);
    } else if mob_shadows && frame.has_shadow != 0u && is_mob && !fullbright
        && frame.dimension == 0 && input.light.y > 0.05 && frame.sun_direction.y > 0.0 {
        let d2 = dot(input.position, input.position);
        let radius2 = frame.shadow_distance * frame.shadow_distance;
        if d2 < radius2 {
            let uvz = shadow_position(input.position + frame.light_direction * frame.shadow_center_texel * 1.5);
            if all(uvz.xy >= vec2<f32>(0.0)) && all(uvz.xy < vec2<f32>(1.0)) {
                let vis = textureSampleCompareLevel(shadow_map, shadow_sampler, uvz.xy, uvz.z);
                // Fully illuminated texels have an exact multiplicative
                // factor of 1; skip fade and RGB modulation for those faces.
                if vis != 1.0 {
                    // The shadow fade is exactly 1 inside 80% of the radius.
                    var fade = 1.0;
                    if d2 > radius2 * 0.64 {
                        fade = 1.0 - smoothstep(radius2 * 0.64, radius2, d2);
                    }
                    lit *= 1.0 - (1.0 - vis) * fade * 0.53 * input.light.y * (1.0 - frame.rain);
                }
            }
        }
    }
    // Only the mob's emissive layer needs an RGB glow multiply.
    var glow = vec3<f32>(0.0);
    if fullbright { glow = surface * source_glow; }
    return Surface(surface_fog(vec4<f32>(lit + glow, input.albedo.a * input.tint.a), input.position));
}





