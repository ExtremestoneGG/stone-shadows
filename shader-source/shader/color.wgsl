override biome_strength: f32 = 0.50;
override sun_warmth: f32 = 0.75;
override saturation: f32 = 1.14;

fn low_sun() -> f32 {
    return (1.0 - smoothstep(0.0, 0.55, abs(frame.sun_direction.y))) *
        smoothstep(-0.19, -0.02, frame.sun_direction.y) * (1.0 - frame.rain) * sun_warmth;
}

fn vivid(rgb: vec3<f32>) -> vec3<f32> {
    return max(vec3<f32>(0.0), mix(vec3<f32>(dot(rgb, vec3<f32>(0.2126, 0.7152, 0.0722))), rgb, saturation));
}

override cave_darkness: f32 = 0.68;
override source_glow: f32 = 0.65;

fn cave_gain(light: vec2<f32>) -> f32 {
    if frame.dimension != 0 { return 1.0; }
    // Both smoothsteps are EXACTLY zero at their upper bound. Bright terrain
    // and torch-lit surfaces therefore need no cave-darkening arithmetic.
    if light.y >= 0.65 || light.x >= 0.64 || cave_darkness == 0.0
        || frame.night_vision == 1.0 { return 1.0; }
    let shelter = 1.0 - smoothstep(0.03, 0.65, light.y);
    let unlit = 1.0 - smoothstep(0.07, 0.64, light.x);
    return 1.0 - cave_darkness * shelter * unlit * (1.0 - frame.night_vision);
}

override ray_strength: f32 = 0.0;
override local_halo: f32 = 0.45;
override nether_halo: f32 = 0.0;
override fog_strength: f32 = 0.0;

fn effective_halo() -> f32 {
    // Nether's wall-to-wall lava needs no extra post-bloom by default.
    return select(local_halo, local_halo * nether_halo, frame.dimension == -1);
}

override underwater_clarity: f32 = 0.8;
// Shared by the already-existing sun mask, quarter-resolution ray pass and
// final post: underwater effects never need another full-screen pass.
override underwater_sun_shafts: f32 = 0.40;
override underwater_sun_flare: f32 = 0.60;
override underwater_color_strength: f32 = 0.65;

// Surface fog is applied before alpha blending so underwater glass, mobs,
// blocks and flowing water all use their own view distance.
fn surface_fog(c: vec4<f32>, position: vec3<f32>) -> vec4<f32> {
    // Preserve an optional fog slider, but make its entire per-pixel cost
    // compile away in the clear-view preset.
    if fog_strength <= 0.0 { return c; }
    let starts = max(0.0, min(frame.fog_environment.x, frame.fog_render.x));
    if frame.eye_in != 1u && dot(position, position) < starts * starts { return c; }
    let sphere = length(position);
    var env = frame.fog_environment;
    var fog_rgb = frame.fog_color;
    var attenuation = 1.0;
    if frame.eye_in == 1u && underwater_clarity > 0.0 && frame.blindness <= 0.0 && frame.darkness <= 0.0 {
        let swamp = smoothstep(0.74, 0.90, frame.downfall) * (1.0 - smoothstep(0.03, 0.12, abs(frame.temperature - 0.8)));
        let turquoise = smoothstep(0.20, 0.76, fog_rgb.g / max(0.001, fog_rgb.b));
        let reach = (0.85 + 1.15 * turquoise) * (1.0 - swamp * 0.93);
        env.y += (env.y - env.x) * reach * underwater_clarity;
        let dark_water = (1.0 - frame.eye_light_smooth.y) * (1.0 - frame.eye_light_smooth.x);
        attenuation -= dark_water * underwater_clarity * (1.0 - frame.night_vision) * 0.36;
        fog_rgb *= attenuation;
    }
    if frame.eye_in == 0u && frame.dimension == 0 {
        fog_rgb *= mix(1.0 - cave_darkness * 0.95, 1.0, frame.eye_light_smooth.y);
    }
    let env_fog = (sphere - env.x) / max(0.001, env.y - env.x);
    // Full fog is already the final fog colour: skip the second square root
    // and the blend for far geometry, keeping the exact same fog formula.
    if env_fog >= 1.0 { return vec4<f32>(fog_rgb, c.a); }
    let cylinder = max(length(position.xz), abs(position.y));
    let fog = fog_strength * clamp(max(env_fog,
        (cylinder - frame.fog_render.x) / max(0.001, frame.fog_render.y - frame.fog_render.x)), 0.0, 1.0);
    return vec4<f32>(mix(c.rgb * attenuation, fog_rgb, fog), c.a);
}


