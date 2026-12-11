override biome_transition_rate: f32 = 1.0;

fn biome_palette() -> vec3<f32> {
    let t = frame.temperature;
    let wet = frame.downfall;
    let cold = 1.0 - smoothstep(0.05, 0.48, t);
    let dry = smoothstep(0.65, 1.45, t) * (1.0 - smoothstep(0.15, 0.68, wet));
    let forest = smoothstep(0.5, 0.87, wet) * smoothstep(0.38, 0.85, t);
    let blossom = (1.0 - smoothstep(0.015, 0.12, abs(t - 0.5)))
        * (1.0 - smoothstep(0.025, 0.13, abs(wet - 0.8)));
    var hue = mix(vec3<f32>(1.0, 0.83, 0.55), vec3<f32>(0.43, 0.73, 1.0), cold);
    hue = mix(hue, vec3<f32>(0.49, 1.0, 0.40), forest);
    hue = mix(hue, vec3<f32>(1.0, 0.42, 0.12), dry);
    hue = mix(hue, vec3<f32>(1.0, 0.33, 0.68), blossom);
    return hue;
}
// The mask is one quarter the width and height. Four samples keep small
// openings and bright torch cores from dropping out as the camera moves.
fn mask_at(uv: vec2<f32>, threshold: f32, need_sky: bool, need_halo: bool) -> vec4<f32> {
    if need_sky && depth_at(uv) <= 0.0 {
        return vec4<f32>(0.0, 0.0, 0.0, 1.0);
    }
    var bright = vec3<f32>(0.0);
    // The quarter-resolution pass computes this frame-uniform predicate once
    // before issuing its four identical neighbourhood probes.
    if need_halo {
        let c = textureSampleLevel(scene_color, linear_sampler, uv, 0.0).rgb;
        let peak = max(c.r, max(c.g, c.b));
        // A sample below the brightness threshold has an EXACT zero mask.
        // Dark indoor samples avoid cubic interpolation and RGB multiply.
        if peak > threshold {
            bright = c * smoothstep(threshold, threshold + 0.50, peak);
        }
    }
    return vec4<f32>(bright, 0.0);
}

fn post(input: PostInput) -> vec4<f32> {
    // The first texel is the palette-history carrier. Both quarter-size
    // outputs have the same dimensions; PostInput.pixel is already the
    // pixel centre in this pass's render target, so no texture-size query
    // or normalized-coordinate multiplication is necessary.
    if all(input.pixel < vec2<f32>(1.0)) {
        let last = textureLoad(air_light, vec2<i32>(0), 0);
        let amount = select(1.0, 1.0 - exp(-biome_transition_rate * min(frame.delta_time, 0.25)), last.a > 0.9);
        return vec4<f32>(mix(last.rgb, biome_palette(), amount), 1.0);
    }
    let halo = effective_halo();
    let active_rays = select(ray_strength, underwater_sun_shafts, frame.eye_in == 1u);
    if active_rays <= 0.0 && halo <= 0.0 { return vec4<f32>(0.0); }
    // Screen-space god rays need the visible-sky mask even with shadow maps.
    // Only view-space Z is needed for the visible-sun test. Three scalar
    // products avoid materializing a four-component matrix/vector result.
    var need_sky = false;
    if active_rays > 0.0 && frame.dimension == 0 && frame.eye_in <= 1u
        && frame.sun_direction.y > -0.015 && frame.rain < 1.0 {
        let sun_view_z = dot(vec3<f32>(frame.view[0].z, frame.view[1].z, frame.view[2].z),
            frame.sun_direction);
        need_sky = sun_view_z < -0.22;
    }
    if !need_sky && halo <= 0.0 { return vec4<f32>(0.0); }
    var threshold = 0.0;
    if halo > 0.0 {
        let indoors = 1.0 - smoothstep(0.1, 0.78, frame.eye_light.y);
        threshold = mix(1.25, 0.46, indoors);
    }
    let s = 1.0 / frame.resolution;
    let need_halo = halo > 0.0;
    return 0.25 * (mask_at(input.uv + s, threshold, need_sky, need_halo)
        + mask_at(input.uv - s, threshold, need_sky, need_halo)
        + mask_at(input.uv + vec2<f32>(s.x, -s.y), threshold, need_sky, need_halo)
        + mask_at(input.uv + vec2<f32>(-s.x, s.y), threshold, need_sky, need_halo));
}






