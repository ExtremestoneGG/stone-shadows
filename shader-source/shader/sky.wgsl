fn sky(input: SkyInput) -> vec4<f32> {
    if frame.dimension != 0 || frame.eye_in != 0u { return input.color; }
    let ray = input.direction;

    let gold = low_sun();
    var rgb = input.color.rgb;
    // No sunset tint at midday, night or full rain. The horizon band is
    // also exactly zero at |ray.y| >= 0.65. Keeping one common return
    // avoids duplicating the color-saturation instruction path.
    if gold > 0.0 && abs(ray.y) < 0.65 {
        let toward = max(0.0, dot(ray, frame.sun_direction));
        let haze = (1.0 - smoothstep(0.0, 0.65, abs(ray.y))) * (0.25 + 0.75 * toward * toward);
        rgb = mix(rgb, vec3<f32>(1.0, 0.36, 0.09), gold * haze * 0.85);
    }
    return vec4<f32>(vivid(rgb), input.color.a);
}



