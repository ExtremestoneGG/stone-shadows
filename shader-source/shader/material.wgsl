const stone_darkness: f32 = 0.55;
override stone_entity_shadows: bool = true;
fn stone_caster_visibility(pos:vec3<f32>,normal:vec3<f32>)->f32 {
    if !stone_entity_shadows || frame.has_shadow==0u {return 1.0;}
    let uvz=shadow_position(pos+normal*frame.shadow_center_texel*0.7);
    if any(uvz.xy<vec2<f32>(0.0)) || any(uvz.xy>=vec2<f32>(1.0)) || uvz.z<0.0 || uvz.z>1.0 {return 1.0;}
    let uv = select(uvz.xy,(floor(uvz.xy * frame.shadow_resolution) + 0.5) / frame.shadow_resolution,false /* stone_pixel */);
    return textureSampleCompareLevel(shadow_map,shadow_sampler,uv,uvz.z);
}

override travel_lod: bool = true;
override soft_shadows: bool = false;
override clear_water: bool = true;
override shore_foam: bool = true;
override water_shimmer: bool = true;
override ripple_motion: u32 = 0u;
override ripple_style: u32 = 0u;
override ripple_pixelated: bool = false;
override ripple_cell_size: f32 = 1.0;
override ripple_region_preset: u32 = 0u;
override ripple_strength: f32 = 0.12;
override foam_strength: f32 = 0.55;
override foam_reach: f32 = 24.0;
override water_shadows: bool = true;
override water_opacity: f32 = 0.60;
override water_depth_tint: f32 = 0.65;
override water_biome_strength: f32 = 0.75;
override swamp_murk: f32 = 0.75;
override coastal_clarity: f32 = 0.55;
override shadows: bool = true;
override sun_strength: f32 = 0.8;
override sun_glint_strength: f32 = 0.45;
override sun_glint_model: u32 = 0u;
override sun_glint_focus: u32 = 0u;
override water_caustic_strength: f32 = 0.55;
override underwater_caustic_visibility: f32 = 0.30;
override underwater_caustic_shadowing: f32 = 0.30;
override underwater_surface_opacity: f32 = 0.55;
override fortress_matte_lift: f32 = 0.55;

// A single analytical highlight, without a reflected-scene texture or ray
// march. Water already needs the eye distance, so Phong reuses it and avoids
// the half-vector inverse square root. Blinn-Phong is an optional preset.
fn water_sun_glint(normal: vec3<f32>, position: vec3<f32>, inv_distance: f32) -> f32 {
    var cos_highlight = 0.0;
    if sun_glint_model == 1u {
        // Blinn-Phong: H = normalize(V + L). A clamped squared length avoids
        // NaNs if the two vectors happen to cancel at the sun's antipode.
        let to_eye = -position * inv_distance;
        let half_raw = to_eye + frame.sun_direction;
        cos_highlight = max(0.0, dot(normal, half_raw)
            * inverseSqrt(max(0.000001, dot(half_raw, half_raw))));
    } else {
        // Phong R.V = 2(N.L)(N.V) - L.V. Combine the three dot products
        // directly: no reflected vec3 temporary, only one scalar division.
        let nl = dot(normal, frame.sun_direction);
        let np = dot(normal, position);
        let lp = dot(frame.sun_direction, position);
        cos_highlight = max(0.0, (lp - 2.0 * nl * np) * inv_distance);
    }
    // x^16, x^32 and x^64 via repeated squaring: avoids special-function
    // pow() on the Xe-LP GPU. Blinn uses higher focus for comparable spread.
    let s2 = cos_highlight * cos_highlight;
    let s4 = s2 * s2;
    let s8 = s4 * s4;
    let s16 = s8 * s8;
    if sun_glint_model == 1u {
        let s32 = s16 * s16;
        return select(s32, s32 * s32, sun_glint_focus == 1u);
    }
    return select(s16, s16 * s16, sun_glint_focus == 1u);
}

fn sunlight_visibility(input: MaterialInput, incidence: f32) -> f32 {
    if !shadows || incidence <= 0.0 { return 1.0; }
    if stone_engine_present() {
        return mix(1.0,min(stone_visibility_at(input.position, input.normal),stone_caster_visibility(input.position,input.normal)),stone_darkness);
    }
    if frame.has_shadow == 0u {
        return 1.0;
    }
    let distance2 = dot(input.position, input.position);
    var reach = frame.shadow_distance;
    // Conservative maximum-reach test before per-leaf motion math.
    // travel_lod only shrinks this radius, never enlarges it; all pixels
    // outside the original shadow square are therefore definitely unlit
    // by the map's terrain shadow, even before the camera-speed lookup.
    var radius2 = reach * reach;
    if distance2 >= radius2 {
        return 1.0;
    }
    if travel_lod && (input.tags & 16u) != 0u {
        let dt = max(0.001, frame.delta_time);
        let speed2 = dot(frame.camera_motion, frame.camera_motion) / (dt * dt);
        reach *= mix(1.0, 0.70, smoothstep(36.0, 484.0, speed2));
        radius2 = reach * reach;
        if distance2 >= radius2 {
            return 1.0;
        }
    }
    // Offset the shadow lookup only, in the engine's camera-relative coordinates.
    let bias = frame.shadow_center_texel * (2.0 - incidence);
    let sample_at = shadow_position(input.position + bias * input.normal);
    if any(sample_at.xy < vec2<f32>(0.0)) || any(sample_at.xy > vec2<f32>(1.0)) {
        return 1.0;
    }
    // One comparison instruction; the engine's bilinear sampler softens the edge.
    var uv = sample_at.xy;
    if !soft_shadows {
        // A comparison at the center of one texel cannot blend adjacent depths.
        // Horizon already supplies the shadow side length in the frame.
        let size = vec2<f32>(frame.shadow_resolution);
        uv = (min(floor(uv * size), size - 1.0) + 0.5) / size;
    }
    let lit = textureSampleCompareLevel(shadow_map, shadow_sampler, uv, sample_at.z);
    // Fully lit shadow-map results always stay 1 regardless of radial fade.
    if lit == 1.0 { return 1.0; }
    // Inside the solid central 80% radius the fade is identically zero:
    // return the same comparison result without the radial smoothstep/mix.
    if distance2 <= 0.64 * radius2 { return lit; }
    return mix(lit, 1.0, smoothstep(0.64 * radius2, radius2, distance2));
}

// Probe just across the nearest block boundary. This also finds a bank on
// the camera side, where looking through the current water pixel sees the bed.
fn bank_contact(center_clip: vec4<f32>, offset: vec2<f32>) -> bool {
    // Reuse the projected surface point for both bank probes.
    let offset_view = frame.view * vec4<f32>(offset.x, 0.0, offset.y, 0.0);
    let clip = frame.projection * offset_view + center_clip;
    if clip.w <= 0.0 { return false; }
    let uv = (clip.xy / clip.w) * vec2<f32>(0.5, -0.5) + 0.5;
    if any(uv < vec2<f32>(0.0)) || any(uv >= vec2<f32>(1.0)) { return false; }
    let depth = textureLoad(opaque_depth, vec2<i32>(uv * frame.resolution), 0);
    return depth >= clip.z / clip.w;
}

// marola.png: 4 x 4 animation tiles. Each 160 px tile has a 1 px wrap gutter.
fn tile_sample(uv: vec2<f32>, index: u32) -> vec4<f32> {
    // Power-of-two atlas: exact unsigned integer identities, with no
    // requirement for a general-purpose division or remainder instruction.
    let tile = vec2<f32>(f32(index & 3u), f32(index >> 2u));
    let atlas_uv = (tile * 162.0 + 1.0 + fract(uv) * 160.0) / 648.0;
    return textureSampleLevel(ripple_tile, ripple_tile_sampler, atlas_uv, 0.0);
}

// Nearest atlas texel when the user wants crisp pixel-art cells. This uses
// the EXISTING tile image and avoids a second filtered sampler or texture.
// Foam and the waterfall retain their older interpolation.
fn ripple_sample(uv: vec2<f32>, index: u32) -> vec4<f32> {
    if !ripple_pixelated { return tile_sample(uv, index); }
    let tile = vec2<f32>(f32(index & 3u), f32(index >> 2u));
    let texel = vec2<i32>(tile * 162.0 + 1.0 + floor(fract(uv) * 160.0));
    return textureLoad(ripple_tile, texel, 0);
}

// The same blue/green comparisons drive BOTH water transparency and caustic
// visibility. Keep them in one helper so a water fragment can reuse the pair
// instead of evaluating four smoothsteps per pixel.
fn water_colour_membership(water_tint: vec3<f32>) -> vec2<f32> {
    let green_minus_blue = water_tint.g - water_tint.b;
    // At these endpoints both smoothsteps are constants. Blue beaches and
    // green swamps usually fall here: skip two cubic smoothsteps entirely.
    if green_minus_blue <= -0.22 { return vec2<f32>(0.0, 1.0); }
    if green_minus_blue >= 0.07 { return vec2<f32>(1.0, 0.0); }
    let swamp = smoothstep(-0.025, 0.07, green_minus_blue);
    let clear = 1.0 - smoothstep(-0.22, -0.045, green_minus_blue);
    return vec2<f32>(swamp, clear);
}

// A colour-based regional approximation, not a biome-ID lookup. Presets
// change visibility, not coordinates, keeping the wave field synchronized.
fn ripple_region_from_membership(membership: vec2<f32>) -> f32 {
    if ripple_region_preset == 3u { return 1.0; } // Uniforme
    let swamp = membership.x;
    let clear = membership.y;
    if ripple_region_preset == 1u { // Praias e rios bem detalhados
        return (1.0 + 0.75 * clear) * (1.0 - 0.75 * swamp);
    }
    if ripple_region_preset == 2u { // Discreto e econômico
        return (0.68 + 0.27 * clear) * (1.0 - 0.78 * swamp);
    }
    return (0.90 + 0.32 * clear) * (1.0 - 0.55 * swamp);
}

fn ripple_region_visibility(water_tint: vec3<f32>) -> f32 {
    if ripple_region_preset == 3u { return 1.0; }
    return ripple_region_from_membership(water_colour_membership(water_tint));
}

// Both the water surface and the caustics on the visible lakebed read the
// SAME animated wave field. Only world coordinates change: water X/Z on top,
// and face-oriented coordinates on the reconstructed submerged blocks below.
// A shader option specializes the style.
fn water_ripple_cell(world_xz: vec2<f32>, slope: vec2<f32>, phase: f32) -> vec2<f32> {
    // Option 2: flowing network of brighter cells from the former caustic
    // texture field. It now works on the surface and the lakebed alike.
    var uv = vec2<f32>(0.0);
    if ripple_style == 0u {
        // Option 1: bit-for-bit original coordinate construction. Preserve
        // the subtle cell surface animation already present in Stone 2.4.
        let tile = (floor(world_xz * (16.0 / ripple_cell_size)) + 0.5) / 256.0;
        var downhill = vec2<f32>(0.0);
        if any(slope != vec2<f32>(0.0)) {
            downhill = slope / max(length(slope), 0.12);
        }
        uv = tile + frame.time * (vec2<f32>(0.009, -0.005) - downhill * 0.044);
        if ripple_motion == 1u {
            let flow_uv = tile * 0.53 + frame.time * vec2<f32>(-0.006, 0.008);
            let warp = tile_sample(flow_uv, 0u).ba;
            uv += (warp - 0.5) * 0.056;
        }
    } else {
        uv = world_xz * (0.22 / ripple_cell_size) + frame.time * vec2<f32>(0.025, -0.018);
        if ripple_motion == 1u {
            // Optional organic current is shared by top and bottom in style 2.
            let flow_uv = world_xz * 0.1166 + frame.time * vec2<f32>(-0.006, 0.008);
            uv += (tile_sample(flow_uv, 0u).ba - 0.5) * 0.056;
        }
    }
    // frame.time is nonnegative, so converting phase to u32 already floors
    // it. Avoid an extra floor() on every animated water fragment.
    let cell = ripple_sample(uv, u32(phase) & 15u);
    let ridge = mix(cell.r, cell.g, fract(phase));
    return vec2<f32>(ridge, cell.b);
}

fn water_ripple_shape(cell: vec2<f32>) -> f32 {
    if ripple_pixelated {
        // Hard threshold after nearest-neighbour fetch: no softened edge.
        return step(0.52, cell.x * (0.55 + 0.65 * cell.y));
    }
    if ripple_style == 1u {
        return smoothstep(0.34, 0.77, cell.x);
    }
    return cell.x * (0.55 + 0.65 * cell.y);
}

// One or two water texels along the actual land-water contact. Both axes
// participate at a corner so the edge can turn without a diagonal cut.
fn pixel_foam(input: MaterialInput, xz: vec2<f32>, distance: f32) -> f32 {
    let edge = fract(xz) - 0.5;
    let gaps = 0.5 - abs(edge);
    if min(gaps.x, gaps.y) >= 0.25 { return 0.0; }

    let pixel = (floor(xz * 16.0) + 0.5) / 16.0;
    let flow = tile_sample(pixel * 0.13 + frame.time * vec2<f32>(0.019, -0.012), 0u).ba;
    // The inner row follows the bank. Short sections crest into a second
    // row while the quieter stretches dissolve back into the water.
    let row = floor(flow.x * 3.6);
    // A thin crest moves one pixel at a time off the bank. A second
    // adjacent pixel appears only at the leading tips.
    let rows = floor(gaps * 16.0);
    let width = 1.0 + step(0.66, flow.y);
    let visibility = smoothstep(0.22, 0.54, flow.y);
    if visibility <= 0.0 { return 0.0; }
    // Many shore pixels have no active foam row. Avoid both matrix
    // projections until a row actually intersects this pixel.
    let probe_x = rows.x >= row && rows.x < row + width;
    let probe_y = rows.y >= row && rows.y < row + width;
    if !probe_x && !probe_y { return 0.0; }
    let center_clip = frame.projection * (frame.view * vec4<f32>(input.position, 1.0));
    var contact = false;
    if probe_x {
        contact = bank_contact(center_clip, vec2<f32>(sign(edge.x) * (gaps.x + 0.075), 0.0));
    }
    if !contact && probe_y {
        contact = bank_contact(center_clip, vec2<f32>(0.0, sign(edge.y) * (gaps.y + 0.075)));
    }
    if !contact { return 0.0; }
    let fade = 1.0 - smoothstep(foam_reach * 0.8, foam_reach, distance);
    return visibility * fade * foam_strength;
}
override vanilla_water: f32 = 0.45;

// Water carries vanilla's local biome tint in shaded_tint. Unlike frame's
// camera biome, these interpolated colours change spatially across borders.
// A green-dominant tint tends toward murky swamps; blue-dominant water is clear.
fn water_biome_mix(input: MaterialInput) -> vec2<f32> {
    if water_biome_strength <= 0.0 { return vec2<f32>(0.0); }
    return water_colour_membership(input.shaded_tint.rgb) * water_biome_strength;
}

fn water(input: MaterialInput, base: vec3<f32>, day: f32) -> Surface {
    let distance = length(input.position);
    // The grazing term and both solar reflection models use the SAME inverse
    // eye distance. No second reciprocal on the glint path.
    let inv_distance = 1.0 / max(distance, 0.001);
    let grazing = 1.0 - abs(input.position.y) * inv_distance;
    let exposure = input.light.y * day * (1.0 - frame.rain);
    // Hardware blending shows the actual scene behind this undistorted surface.
    let pixel = vec2<i32>(input.screen * frame.resolution);
    let z = textureLoad(opaque_depth, pixel, 0);
    let clip = vec4<f32>(input.screen * vec2<f32>(2.0, -2.0) + vec2<f32>(-1.0, 1.0), z, 1.0);
    let far_point = frame.projection_inverse * clip;
    // Depth and caustics below share the same inverse clip W.
    let inv_far_w = 1.0 / max(0.00001, far_point.w);
    let thickness = max(0.0, length(far_point.xyz) * inv_far_w - distance);
    let deep = smoothstep(0.0, 5.0, thickness);
    let reflection = grazing * grazing * exposure * 0.64;
    var sunlit = 0.0;
    if exposure > 0.0 {
        let incidence = max(frame.sun_direction.y, 0.0);
        sunlit = exposure * incidence;
        if water_shadows { sunlit *= sunlight_visibility(input, incidence); }
    }
    let still = input.shaded_tint.rgb * input.lightmap * 0.48;
    var rgb = mix(still, base, vanilla_water) * vec3<f32>(0.75, 1.16, 1.13);
    // In unlit water reflection is exactly zero. Do not evaluate the
    // sunset curve or perform a three-channel blend when its factor is 0.
    if reflection > 0.0 {
        let reflected = frame.sky_color + vec3<f32>(0.35, 0.10, 0.01) * low_sun();
        rgb = mix(rgb, reflected, reflection);
    }
    rgb *= (1.0 + sun_strength * (sunlit * 0.36 - exposure * 0.16));
    var alpha = clamp(water_opacity * (0.44 + 0.68 * deep) + reflection * 0.28, 0.12, 0.95);
    let xz = frame.camera_position.xz + input.position.xz;
    // Surface waves and bed caustics share one animation clock.
    let animation_phase = frame.time * 2.0;
    // Both visible effects used to evaluate the same colour-based regional
    // multiplier separately. Compute it at most once, and only if some wave
    // work can actually contribute to this water fragment.
    let show_surface_waves = water_shimmer && ripple_strength > 0.0;
    let show_bed_caustics = water_caustic_strength > 0.0 && sunlit > 0.0
        && thickness > 0.35 && thickness < 7.0 && distance < 36.0;
    var membership = vec2<f32>(0.0);
    if water_biome_strength > 0.0
        || (ripple_region_preset != 3u && (show_surface_waves || show_bed_caustics)) {
        membership = water_colour_membership(input.shaded_tint.rgb);
    }
    var regional_visibility = 1.0;
    if show_surface_waves || show_bed_caustics {
        regional_visibility = ripple_region_from_membership(membership);
    }
    if show_surface_waves {
        let cell = water_ripple_cell(xz, input.normal.xz, animation_phase);
        let distance_gain = mix(1.0, 0.32, smoothstep(18.0, 74.0, distance));
        let crest = water_ripple_shape(cell) * ripple_strength * distance_gain
            * regional_visibility;
        // Option 2 and pixel-perfect style often produce exactly empty cells.
        // Do not calculate their light blend when the crest is zero.
        // The usual continuous style keeps its original straight-line path;
        // only styles with exactly empty cells benefit from this predicate.
        if (ripple_style == 0u && !ripple_pixelated) || crest > 0.0 {
            let glint = (0.38 * rgb + input.lightmap * vec3<f32>(0.045, 0.13, 0.16)) * (0.55 + 0.45 * sunlit);
            rgb += crest * glint;
            alpha += (1.0 - alpha) * crest * 0.08;
        }
    }
    // Reuse sunlight (including the existing water shadow lookup). One
    // directional dot highlight; no extra texture, normal map or post pass.
    if sun_glint_strength > 0.0 && sunlit > 0.0 && frame.dimension == 0 {
        let highlight = water_sun_glint(input.normal, input.position, inv_distance);
        let glint = highlight * sun_glint_strength * sunlit * (0.45 + 0.55 * grazing);
        if glint > 0.0 {
            let warm = low_sun();
            let tint = mix(vec3<f32>(1.0, 0.96, 0.87), vec3<f32>(1.0, 0.72, 0.44), warm);
            rgb += tint * (0.65 * glint);
            alpha += (1.0 - alpha) * glint * 0.24;
        }
    }
    if shore_foam && foam_strength > 0.0 && distance < foam_reach {
        let foam = pixel_foam(input, xz, distance);
        // Most near-shore pixels are between the sparse active foam cells.
        // Zero foam contributes exactly zero, so save the blend math there.
        if foam > 0.0 {
            rgb += foam * (0.3 * rgb + input.lightmap * vec3<f32>(0.20, 0.44, 0.50));
            alpha += (1.0 - alpha) * foam * 0.48;
        }
    }
    let biome = membership * water_biome_strength;
    let murk = biome.x * swamp_murk;
    let clarity = biome.y * coastal_clarity;
    rgb *= 1.0 - 0.055 * murk;
    alpha = clamp(alpha + 0.20 * murk - 0.09 * clarity, 0.10, 0.95);

    // Keep the visible bed behind the water in the same local biome palette
    // as the surface. This is a tint to the water sheet, not a distance fog:
    // alpha, scene depth, and the transparency options remain untouched.
    if water_depth_tint > 0.0 && thickness > 0.35 {
        let tint_amount = water_depth_tint * smoothstep(0.35, 4.0, thickness);
        rgb = mix(rgb, rgb * 0.68 + input.shaded_tint.rgb * 0.32, tint_amount);
    }

    // Simulated lakebed caustics. Reconstruct the already-sampled opaque hit
    // in world space. Project XZ on floors, ZY on X-facing walls, and XY on
    // Z-facing walls. Without this voxel-face orientation the same XZ point
    // repeats along a vertical block face, stretching the lines into stripes.
    // No new depth reads, atlas, post pass, or ray marching.
    if show_bed_caustics {
        let inv_view = frame.view_inverse;
        let hit_view = far_point.xyz * inv_far_w;
        let bed_world = vec3<f32>(
            dot(vec3<f32>(inv_view[0].x, inv_view[1].x, inv_view[2].x), hit_view),
            dot(vec3<f32>(inv_view[0].y, inv_view[1].y, inv_view[2].y), hit_view),
            dot(vec3<f32>(inv_view[0].z, inv_view[1].z, inv_view[2].z), hit_view))
            + frame.camera_position;
        // Minecraft's cubic opaque faces lie on integer world-coordinate
        // planes. The closest such plane approximates the face orientation
        // without a normal buffer or extra texture fetch.
        let face_alignment = abs(fract(bed_world) - vec3<f32>(0.5));
        let light_world = bed_world + frame.sun_direction * (thickness * 0.18);
        var projected_uv = light_world.xz;
        var wall_strength = 1.0;
        if face_alignment.y < max(face_alignment.x, face_alignment.z) {
            wall_strength = 0.38;
            if face_alignment.x > face_alignment.z {
                projected_uv = light_world.zy;
            } else {
                projected_uv = light_world.xy;
            }
        }
        // Same waves as the chosen surface option, now with correctly scaled
        // UVs on vertical faces too; dimmer on walls to avoid harsh bands.
        let cell = water_ripple_cell(projected_uv, input.normal.xz, animation_phase);
        let lines = water_ripple_shape(cell);
        // For a missing cell both smooth fades and the colour contribution
        // would be multiplied by exact zero. This matters for crisp cells.
        if (ripple_style == 0u && !ripple_pixelated) || lines > 0.0 {
            let depth_fade = smoothstep(0.35, 1.0, thickness)
                * (1.0 - smoothstep(3.5, 7.0, thickness));
            let range_fade = 1.0 - smoothstep(20.0, 36.0, distance);
            let strength = water_caustic_strength * sunlit * depth_fade * range_fade
                * (1.0 - 0.60 * murk) * lines * wall_strength
                * regional_visibility;
            // The highlight follows local water tint, avoiding pale-green/white
            // caustics that previously bleached blue water and the lakebed.
            rgb += (input.shaded_tint.rgb * vec3<f32>(0.40, 0.55, 0.60)
                + vec3<f32>(0.025, 0.030, 0.035)) * strength;
        }
    }
    return Surface(vec4<f32>(vivid(rgb), alpha));
}

override mineral_glow: f32 = 0.14;
override emission_rolloff: f32 = 0.84;

// Read the current sprite itself so the emitted hue follows the texture pack.
fn mineral_light(tags: u32, texel: vec3<f32>) -> vec3<f32> {
    // Each special mineral type OVERRIDES the chroma mask. Dispatch first
    // so those texels never calculate a smoothstep that will be discarded.
    if (tags & 2u) != 0u {
        let peak = max(texel.r, max(texel.g, texel.b));
        return vec3<f32>(0.035) * (1.0 - smoothstep(0.012, 0.035, peak));
    }
    if (tags & 4u) != 0u {
        return texel * smoothstep(0.16, 0.53, min(texel.g, texel.b));
    }
    if (tags & 8u) != 0u {
        return texel * smoothstep(0.08, 0.32, texel.g);
    }
    let peak = max(texel.r, max(texel.g, texel.b));
    let chroma = peak - min(texel.r, min(texel.g, texel.b));
    return texel * smoothstep(0.018, 0.13, chroma);
}

// Vertical sheet: keep the waterfall continuous with the pool but send
// narrow streaks down the wall, rather than projecting XZ cells edge-on.
fn water_sheet(input: MaterialInput, base: vec3<f32>) -> Surface {
    let plain = input.shaded_tint.rgb * input.lightmap * 0.48;
    var c = mix(plain, base, vanilla_water);
    if water_shimmer && ripple_strength > 0.0 {
        let world = input.position + frame.camera_position;
        let tangent = select(world.x, world.z, abs(input.normal.x) > 0.5);
        let pixel = floor(vec2<f32>(tangent, world.y) * 16.0) / 16.0;
        let uv = pixel * vec2<f32>(0.095, 0.030) + vec2<f32>(0.0, frame.time * 0.055);
        // Share the animation phase between tile lookup and interpolation.
        let phase = frame.time * 2.0;
        let cell = tile_sample(uv, u32(phase) & 15u);
        let line = mix(cell.r, cell.g, fract(phase));
        c += line * ripple_strength * (0.35 * c + input.lightmap * vec3<f32>(0.035, 0.07, 0.085));
    }
    let biome = water_biome_mix(input);
    let opacity = clamp(water_opacity * 0.75 + 0.12 * biome.x * swamp_murk
        - 0.055 * biome.y * coastal_clarity, 0.12, 0.90);
    return Surface(vec4<f32>(vivid(c), opacity));
}

// The camera now gets a water-specific underside, instead of the previous
// unmodified terrain material when eye_in == water. It carries the exact same
// animated cells as the surface, viewed from beneath and blended transparently.
fn underwater_ceiling(input: MaterialInput, base: vec3<f32>) -> Surface {
    let water_tint = input.shaded_tint.rgb;
    var c = mix(base, water_tint * input.lightmap * 0.48, 0.34);
    if water_shimmer && ripple_strength > 0.0 {
        let xz = input.position.xz + frame.camera_position.xz;
        let cell = water_ripple_cell(xz, input.normal.xz, frame.time * 2.0);
        let crest = water_ripple_shape(cell) * ripple_strength
            * ripple_region_visibility(water_tint);
        if (ripple_style == 0u && !ripple_pixelated) || crest > 0.0 {
            c += (water_tint * vec3<f32>(0.25, 0.39, 0.45)
                + vec3<f32>(0.02, 0.04, 0.06)) * crest;
        }
    }
    let alpha = clamp(underwater_surface_opacity, 0.05, 0.95);
    return Surface(vec4<f32>(vivid(c), alpha));
}

fn block_surface(input: MaterialInput) -> Surface {
    // The baked vertex tint preserves vanilla tint/shade/AO without storing
    // extra quad looks in terrain memory (important for shared-memory iGPUs).
    let pigment = input.albedo.rgb;
    var base = input.albedo.rgb * input.shaded_tint.rgb * input.lightmap * cave_gain(input.light);
    // Nether fortress brick sprites gain a little MATTE bounced ambience,
    // more perceptible in the distance. This is not emissive light: it never
    // changes other blocks, block lighting, shadow maps or bloom parameters.
    if frame.dimension == -1 && fortress_matte_lift > 0.0 && (input.tags & 32u) != 0u {
        let distance2 = dot(input.position, input.position);
        var distant = 0.0;
        // Below 16 and beyond 64 blocks the transition is exactly flat.
        // Coherent fortress geometry avoids the cubic curve in both regions.
        if distance2 > 256.0 {
            distant = 1.0;
            if distance2 < 4096.0 {
                distant = smoothstep(256.0, 4096.0, distance2);
            }
        }
        let diffuse = pigment * input.shaded_tint.rgb;
        base += diffuse * (fortress_matte_lift * (0.11 + 0.29 * distant))
            * vec3<f32>(0.92, 1.01, 1.08);
    }
    let is_emissive = input.emission > 0.0 || input.fluid == 2u;
    // Keep Horizon's existing dynamic/block-light colour. A second coloured
    // sample here tinted every nearby pixel again and was expensive on iGPUs.
    if (input.tags & 1u) != 0u && mineral_glow > 0.0 {
        let dark = 1.0 - smoothstep(0.15, 0.90, max(input.light.x, input.light.y));
        // In full light the mineral glow multiplier is exactly zero.
        if dark > 0.0 {
            base += mineral_light(input.tags, pigment) * mineral_glow * dark;
        }
    }
    if is_emissive {
        let peak = max(pigment.r, max(pigment.g, pigment.b));
        let emitted = select(input.emission, 1.0, input.fluid == 2u);
        let hot = smoothstep(0.04, 0.56, peak);
        var filament = pigment;
        if (input.tags & 1u) != 0u { filament = mineral_light(input.tags, pigment); }
        let radiance = 3.6 * emitted * source_glow;
        // A compile-time configurable ceiling needs one min, not a divide
        // for every visible lava pixel (a big fill-rate case in the Nether).
        let bounded = min(radiance, mix(3.6, 0.85, emission_rolloff));
        base += filament * hot * bounded;
    }
    let alpha = input.albedo.a;
    // Neither Nether nor End uses our Overworld sunlight. Glowing blocks
    // likewise skip the sun path; return before calculating sky strength.
    if frame.dimension != 0 || is_emissive {
        return Surface(vec4<f32>(vivid(base), alpha));
    }
    let day = smoothstep(0.0, 0.18, frame.sun_direction.y);
    // Give block light priority where it is stronger than the sky.
    if clear_water && input.fluid == 1u {
        // Normal rather than face: skip per-quad look storage completely.
        if abs(input.normal.y) < 0.5 { return water_sheet(input, base); }
        if frame.eye_in == 1u { return underwater_ceiling(input, base); }
        if frame.eye_in == 0u {
            if input.normal.y < 0.0 { return Surface(vec4<f32>(vivid(base), alpha)); }
            return water(input, base, day);
        }
    }
    let sky = input.light.y;
    let sky_weight = sky * (1.0 - smoothstep(0.0, 0.4, input.light.x - sky));
    let strength = day * sky_weight * (1.0 - frame.rain) * sun_strength;
    if strength <= 0.0 {
        return Surface(vec4<f32>(vivid(base), alpha));
    }
    let incidence = clamp(dot(input.normal, frame.sun_direction), 0.0, 1.0);
    // A back-facing block can only receive the original ambient solar fill.
    // Direct = 0 and underwater caustics are impossible, so skip shadow-map
    // setup, sunset colour and the more expensive illuminated-face path.
    if incidence <= 0.0 {
        let ambient = mix(vec3<f32>(1.0), vec3<f32>(0.31, 0.35, 0.41), strength);
        return Surface(vec4<f32>(vivid(base * ambient), alpha));
    }
    // Keep the shadow term separate. Underwater caustics use an adjustable
    // attenuation instead of being multiplied to zero by the hard shadow.
    let shadow_visibility = sunlight_visibility(input, incidence);
    let direct = incidence * shadow_visibility;
    // Work in linear light. Retain ambient fill even under a fully opaque caster.
    let solar_gain = mix(vec3<f32>(0.31, 0.35, 0.41), vec3<f32>(1.44, 1.39, 1.31), direct);
    let gain = mix(vec3<f32>(1.0), solar_gain, strength);
    var lit = base * gain * (vec3<f32>(1.0)
        + vec3<f32>(0.28, -0.10, -0.34) * low_sun() * direct * sky);

    // Direct caustics on solids UNDER the camera's water level. Previously
    // they were only an overlay in the top water surface's material, which
    // is never visible when the camera dives. The existing shadow lookup,
    // atlas and sun direction are reused; no depth/texture pass is added.
    if frame.eye_in == 1u && underwater_caustic_visibility > 0.0
        && input.light.y > 0.08 && incidence > 0.0 {
        // Test squared range and height BEFORE a sqrt and atlas fetch.
        // Surfaces at/above the upper fade already contribute exactly zero.
        let distance2 = dot(input.position, input.position);
        if distance2 < 1024.0 && input.position.y < 2.5 {
            let height_fade = 1.0 - smoothstep(0.7, 2.5, input.position.y);
            // At full shadowing, a completely occluded texel also produces
            // zero caustics: avoid fetching the ripple atlas there.
            let shadow_factor = mix(1.0, shadow_visibility, underwater_caustic_shadowing);
            if height_fade > 0.0 && shadow_factor > 0.0 {
                let distance = sqrt(distance2);
                let world = input.position + frame.camera_position;
                var uv = world.xz;
                var face_gain = 1.0;
                if abs(input.normal.y) < 0.5 {
                    face_gain = 0.40;
                    uv = select(world.xy, world.zy, abs(input.normal.x) > 0.5);
                }
                let cell = water_ripple_cell(uv, vec2<f32>(0.0), frame.time * 2.0);
                let lines = water_ripple_shape(cell);
                if (ripple_style == 0u && !ripple_pixelated) || lines > 0.0 {
                    let range = 1.0 - smoothstep(17.0, 32.0, distance);
                    let region = ripple_region_visibility(frame.fog_color);
                    // Dark rock and soil should not carry the same hard neon pattern
                    // as pale, reflective sand. Use existing shaded surface luminance.
                    let surface_response = 0.35 + 0.65 * clamp(
                        dot(lit, vec3<f32>(0.2126, 0.7152, 0.0722)), 0.0, 1.0);
                    let caustic = 0.65 * underwater_caustic_visibility * lines * range
                        * face_gain * region * incidence * sky * (1.0 - frame.rain)
                        * height_fade * shadow_factor * surface_response;
                    lit += (vec3<f32>(0.10, 0.15, 0.18)
                        + frame.fog_color * vec3<f32>(0.20, 0.26, 0.30)) * caustic;
                }
            }
        }
    }
    return Surface(vec4<f32>(vivid(lit), alpha));
}









fn material(input: MaterialInput) -> Surface {
    return Surface(surface_fog(block_surface(input).color, input.position));
}

