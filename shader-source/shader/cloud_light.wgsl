override cloud_gradient: f32 = 0.75;
override nether_biome_tint: f32 = 0.55;
override nether_red_strength: f32 = 0.70;
override nether_fog_strength: f32 = 0.20;
override nether_horizon_visibility: f32 = 0.35;

// The engine already supplies a biome-dependent Nether fog hue. Reuse that
// value rather than reconstructing biome IDs or sampling another texture.
// Grading lives in this existing final pass: no extra full-screen pass.
fn nether_atmosphere(rgb: vec3<f32>, depth: f32) -> vec3<f32> {
    if frame.dimension != -1 || (nether_biome_tint <= 0.0 && nether_fog_strength <= 0.0) {
        return rgb;
    }
    let fog_rgb = max(frame.fog_color, vec3<f32>(0.0));
    let inv_peak = 1.0 / max(0.001, max(fog_rgb.r, max(fog_rgb.g, fog_rgb.b)));
    let hue = fog_rgb * inv_peak;
    var graded = rgb;
    if nether_biome_tint > 0.0 {
        // Chromium crimson, cyan soul valleys, purple warped woods and the
        // basalt tint all follow their current biome's own native colour.
        let base_grade = mix(vec3<f32>(1.0), vec3<f32>(0.73) + 0.27 * hue, nether_biome_tint);
        // Red emphasis is reserved for genuinely red-dominant fog colours:
        // do not accidentally turn the Warped Forest red.
        // In blue/green/purple Nether regions the red-only curve is exactly
        // zero. Its predicate is frame-uniform and avoids the cubic work.
        let red_lead = hue.r - max(hue.g, hue.b);
        var crimson = 0.0;
        if red_lead > 0.68 {
            crimson = smoothstep(0.68, 0.96, red_lead);
        }
        let crimson_grade = vec3<f32>(1.0, 1.0 - 0.16 * crimson * nether_red_strength,
            1.0 - 0.12 * crimson * nether_red_strength);
        graded *= base_grade * crimson_grade;
    }
    if nether_fog_strength > 0.0 {
        // Horizon uses reverse depth: distant fragments approach zero.
        // This is an atmospheric tint, not a depth-marched volumetric fog.
        // Lower cutoff postpones the same coloured atmosphere to farther
        // geometry, revealing silhouettes without washing out the Nether hue.
        let cutoff = mix(0.016, 0.003, nether_horizon_visibility);
        // Reverse-Z geometry at or above the cutoff receives EXACTLY zero
        // atmospheric tint; skip smoothstep and colour mixing in foreground.
        if depth < cutoff {
            let distant = 1.0 - smoothstep(0.0, cutoff, depth);
            let amount = nether_fog_strength * distant;
            graded = mix(graded, graded * 0.65 + hue * 0.18, amount);
        }
    }
    return graded;
}

fn cloud_shading(input: PostInput) -> vec4<f32> {
    // Below -0.14 the original daylight factor is exactly zero. Skip the
    // expensive position reconstruction for every pixel at night.
    if cloud_gradient <= 0.0 || frame.dimension != 0 || frame.eye_in != 0u || input.depth <= 0.0
        || frame.sun_direction.y <= -0.14 {
        return input.color;
    }
    // First reconstruct only world Y. Most full-screen pixels are not in
    // vanilla's thin cloud layer: do not calculate world X/Z for those.
    let clip = vec4<f32>(input.uv.x * 2.0 - 1.0, 1.0 - input.uv.y * 2.0, input.depth, 1.0);
    let projected = frame.projection_inverse * clip;
    let view_local = projected.xyz / projected.w;
    let inverse_view = frame.view_inverse;
    let world_y = dot(vec3<f32>(inverse_view[0].y, inverse_view[1].y, inverse_view[2].y), view_local)
        + frame.camera_position.y;
    // Default Overworld fancy-cloud mesh: 12-block cells, four blocks tall.
    let h = (world_y - 192.33) * 0.25;
    if h < -0.001 || h > 1.001 { return input.color; }

    let cap = min(abs(h), abs(h - 1.0)) < 0.001;
    // On the wide, flat top/bottom faces the previous edge check was never
    // consulted. Skip world X/Z reconstruction and the two grid roundings
    // altogether on those faces; thin side strips still use the exact test.
    if !cap {
        let world_xz = vec2<f32>(
            dot(vec3<f32>(inverse_view[0].x, inverse_view[1].x, inverse_view[2].x), view_local),
            dot(vec3<f32>(inverse_view[0].z, inverse_view[1].z, inverse_view[2].z), view_local))
            + frame.camera_position.xz;
        // The native renderer scrolls the cloud grid 0.03 blocks per tick.
        let grid = (world_xz + vec2<f32>(frame.game_time * 720.0, 3.96)) / 12.0;
        let edge = abs(grid - round(grid)) * 12.0;
        if min(edge.x, edge.y) > 0.008 { return input.color; }
    }

    let top = smoothstep(0.0, 1.0, h);
    let daylight = smoothstep(-0.14, 0.12, frame.sun_direction.y);
    let warm = low_sun();
    let tint = mix(vec3<f32>(0.84, 0.86, 0.91), vec3<f32>(1.11, 1.10, 1.07), top)
        + warm * mix(vec3<f32>(0.08, -0.03, -0.11), vec3<f32>(0.30, 0.04, -0.13), top);
    let gain = mix(vec3<f32>(1.0), tint, daylight * cloud_gradient * (1.0 - 0.65 * frame.rain));
    return vec4<f32>(input.color.rgb * gain, input.color.a);
}



fn post(input: PostInput) -> vec4<f32> {
    let base = cloud_shading(input);
    var rgb = base.rgb;
    if frame.dimension == 0 && frame.eye_in == 0u && biome_strength > 0.0 {
        let amount = biome_strength * frame.eye_light.y * smoothstep(-0.12, 0.16, frame.sun_direction.y);
        if amount > 0.0 {
            let climate = textureLoad(air_light, vec2<i32>(0), 0).rgb;
            rgb *= mix(vec3<f32>(1.0), 0.17 + climate * 1.19, amount);
            // Keep the sky's biome colour but no extra washed-out haze when
            // the fog control is off.
            if fog_strength > 0.0 {
                let haze = select(1.0, 1.0 - smoothstep(0.0, 0.014, input.depth), input.depth > 0.0);
                let chroma = climate - min(climate.x, min(climate.y, climate.z));
                rgb += chroma * (0.10 * haze * amount * (1.0 - frame.rain * 0.65) * fog_strength);
            }
        }
    }
    // The previous condition fetched air_light even when its ray target was
    // provably blank (underwater at night, wrong dimension, or disabled rays
    // for that camera medium). Avoid a FULL-RES filtered texture read there.
    let active_rays = select(ray_strength, underwater_sun_shafts, frame.eye_in == 1u);
    let rays_possible = active_rays > 0.0 && frame.dimension == 0
        && frame.eye_in <= 1u && frame.sun_direction.y > -0.015
        && frame.rain < 1.0;
    if effective_halo() > 0.0 || rays_possible {
        var uv = input.uv;
        let size = vec2<f32>(textureDimensions(air_light));
        if all(uv * size < vec2<f32>(1.5)) { uv.x = 1.5 / size.x; }
        rgb += textureSampleLevel(air_light, linear_sampler, uv, 0.0).rgb;
    }
    if frame.dimension == 0 && frame.eye_in == 1u {
        // Depth-aware biome water filter. Its tint comes from the actual
        // underwater fog colour supplied by Horizon, not a fixed blue RGB.
        // Tint/distance live in this existing final pass, with no new texel
        // reads, blur or fog pass. Channel-dependent absorption keeps terrain
        // texture details visible instead of covering them with a flat veil.
        if underwater_color_strength > 0.0 {
            // Reconstruct approximate view depth from just the Z and W
            // components of inverse projection: far cheaper than a full
            // per-pixel XYZ unprojection on an integrated GPU.
            var travelled = 30.0;
            if input.depth > 0.0 {
                let projected_z = frame.projection_inverse[2].z * input.depth
                    + frame.projection_inverse[3].z;
                let projected_w = frame.projection_inverse[2].w * input.depth
                    + frame.projection_inverse[3].w;
                travelled = min(32.0, abs(projected_z)
                    / max(0.00001, abs(projected_w)));
            }
            // Before half a block the exact smoothstep is zero. Skip water
            // hue normalization and the remaining RGB work for those pixels.
            if travelled > 0.5 {
                let water_colour = max(frame.fog_color, vec3<f32>(0.0));
                let peak = max(0.001, max(water_colour.r, max(water_colour.g, water_colour.b)));
                let hue = water_colour * (1.0 / peak);
                let amount = underwater_color_strength * smoothstep(0.5, 18.0, travelled);
                // mix(1, .17 + .83 * hue, .85 * amount), factored into
                // one vector multiply-subtract with no change of curve.
                rgb *= vec3<f32>(1.0) - (vec3<f32>(1.0) - hue) * (0.7055 * amount);
                rgb += hue * (0.012 * amount);
            }
        }
        // Sun disc and nearby luminous halo are a cheap analytical flare.
        // Scene depth at 0 indicates actual sky beyond the water surface;
        // solid cave ceilings thus block it, and the effect does not leak
        // through underwater terrain. No extra depth sample is required.
        if underwater_sun_flare > 0.0 && input.depth <= 0.00001
            && frame.sun_direction.y > 0.02 {
            let clip = frame.projection * (frame.view * vec4<f32>(frame.sun_direction, 0.0));
            if clip.w > 0.15 {
                let sun_uv = vec2<f32>(0.5) + clip.xy / clip.w * vec2<f32>(0.5, -0.5);
                let delta = input.uv - sun_uv;
                let radius2 = dot(delta, delta);
                // Outside the soft halo BOTH curves are exactly zero.
                // This is most submerged pixels when the sun is on screen.
                if radius2 < 0.060 {
                    let glow = 1.0 - smoothstep(0.001, 0.060, radius2);
                    let core = 1.0 - smoothstep(0.0001, 0.003, radius2);
                    let daylight = smoothstep(0.02, 0.18, frame.sun_direction.y) * (1.0 - frame.rain);
                    rgb += vec3<f32>(0.54, 0.76, 1.0) * underwater_sun_flare
                        * daylight * (0.18 * glow + 0.82 * core);
                }
            }
        }
    }
    return vec4<f32>(nether_atmosphere(rgb, input.depth), base.a);
}


