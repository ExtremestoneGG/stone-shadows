override ray_samples: u32 = 0u;
override ray_biome: f32 = 0.50;

fn post(input: PostInput) -> vec4<f32> {

    // This pass and the mask share the 0.25 render scale. PostInput.pixel
    // pinpoints the reserved first texel without a textureDimensions query.
    if all(input.pixel < vec2<f32>(1.0)) { return textureLoad(light_mask, vec2<i32>(0), 0); }
    var glow = vec3<f32>(0.0);

    let halo = effective_halo();
    if halo > 0.0 {
        let r = 1.4 / vec2<f32>(textureDimensions(light_mask));
        glow = textureSampleLevel(light_mask, linear_sampler, input.uv, 0.0).rgb * 0.28;
        glow += 0.18 * (textureSampleLevel(light_mask, linear_sampler, input.uv + r, 0.0).rgb
            + textureSampleLevel(light_mask, linear_sampler, input.uv - r, 0.0).rgb
            + textureSampleLevel(light_mask, linear_sampler, input.uv + vec2<f32>(r.x, -r.y), 0.0).rgb
            + textureSampleLevel(light_mask, linear_sampler, input.uv + vec2<f32>(-r.x, r.y), 0.0).rgb);
        glow *= halo;
    }
    // Submerged cameras now have their own independently adjustable sunlight.
    // The same quarter-resolution sky mask and eight-sample radial path are
    // reused, so this never adds another ray pass to the frame.
    let active_rays = select(ray_strength, underwater_sun_shafts, frame.eye_in == 1u);
    if active_rays <= 0.0 || frame.dimension != 0 || frame.eye_in > 1u {
        return vec4<f32>(glow, 0.0);
    }
    let day = smoothstep(-0.015, 0.12, frame.sun_direction.y) * (1.0 - frame.rain);
    if day <= 0.0 {
        return vec4<f32>(glow, 0.0);
    }
    let clip = frame.projection * (frame.view * vec4<f32>(frame.sun_direction, 0.0));
    if clip.w < 0.22 {
        return vec4<f32>(glow, 0.0);
    }
    let sun_uv = vec2<f32>(0.5) + clip.xy / clip.w * vec2<f32>(0.5, -0.5);
    let delta = sun_uv - input.uv;
    // Radial, screen-space crepuscular rays: the visible-sky mask forms
    // actual streaks around terrain and foliage, not a uniform lit-air wash.
    // Reject distant fragments using squared distance; they contributed
    // precisely zero and no longer need a square root or smoothstep.
    let radius2 = dot(delta, delta);
    if radius2 >= 1.1236 { return vec4<f32>(glow, 0.0); }
    let facing = 1.0 - smoothstep(0.18, 1.06, sqrt(radius2));
    if facing <= 0.0 { return vec4<f32>(glow, 0.0); }
    let samples = select(8u, 12u, ray_samples == 1u);
    let stride = delta * (0.64 / f32(samples));
    var uv = input.uv + stride * 0.5;
    var sum = 0.0;
    var weight = 1.0;
    for (var i = 0u; i < samples; i++) {
        if all(uv >= vec2<f32>(0.0)) && all(uv <= vec2<f32>(1.0)) {
            sum += textureSampleLevel(light_mask, linear_sampler, uv, 0.0).a * weight;
        }
        weight *= 0.87;
        uv += stride;
    }
    let local_sky = textureSampleLevel(light_mask, linear_sampler, input.uv, 0.0).a;
    // The geometric-weight sum depends only on the compile-time preset,
    // not on pixels. Eliminates the accumulator and its serial dependency.
    let sum_weight = select(5.1676025, 6.2459102, ray_samples == 1u);
    let shaft = max(0.0, sum / sum_weight - local_sky * 0.82)
        * (1.0 - local_sky * 0.85);
    // Ground pixels with no visible-sky contribution need no palette texel
    // fetch, sun-colour interpolation or output arithmetic for the ray.
    if shaft <= 0.0 { return vec4<f32>(glow, 0.0); }
    var sun_tint = vec3<f32>(1.0, 0.90, 0.76);
    if ray_biome > 0.0 {
        sun_tint = mix(sun_tint, textureLoad(light_mask, vec2<i32>(0), 0).rgb, ray_biome);
    }
    let underwater_tint = select(vec3<f32>(1.0), vec3<f32>(0.55, 0.83, 1.0), frame.eye_in == 1u);
    return vec4<f32>(glow + sun_tint * underwater_tint
        * (0.28 * active_rays * day * facing * shaft), 0.0);
}




