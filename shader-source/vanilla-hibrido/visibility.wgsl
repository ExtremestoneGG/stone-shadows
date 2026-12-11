override stone_fill: bool = false;
// ABI v1. The PNG supplies an empty slot on clients without the native provider.
override stone_proof: bool = false;
override stone_ridges: bool = true;
override stone_detail: f32 = 64.0;
fn stone_engine_present() -> bool {
    return textureDimensions(stone_visibility_v1).x == 1024u;
}
fn stone_word(p: vec2<i32>) -> u32 {
    let c = vec4<u32>(round(255.0 * textureLoad(stone_visibility_v1, p, 0)));
    return c.r | (c.g << 8u) | (c.b << 16u) | (c.a << 24u);
}
fn stone_horizon(cell: vec3<i32>, section: vec3<i32>) -> f32 {
    let origin = vec2<i32>((section.x & 63)*4, 1040+(section.z & 63)*5);
    let header = origin + vec2<i32>(0,4);
    if stone_word(header + vec2<i32>(2,0)) != 1u ||
        bitcast<i32>(stone_word(header)) != section.x ||
        bitcast<i32>(stone_word(header + vec2<i32>(1,0))) != section.z { return 1.0; }
    let data = stone_word(origin + ((cell.xz & vec2<i32>(15)) >> vec2<u32>(2u)));
    if data == 0u { return 1.0; }
    let dy = abs(f32(cell.y - (i32(data & 65535u)-32768)));
    if dy >= 8.0 { return 1.0; }
    let bound = f32((data >> select(24u,16u,frame.sun_direction.x>0.0)) & 255u);
    if bound == 0.0 {return 1.0;}
    let alt = asin(clamp(frame.sun_direction.y,0.0,1.0))*162.33804;
    return mix(smoothstep(bound-1.0,bound+1.0,alt),1.0,smoothstep(2.0,8.0,dy));
}
fn stone_visibility_at(relative: vec3<f32>, normal: vec3<f32>) -> f32 {
    if frame.dimension != 0 || frame.sun_direction.y <= 0.0 { return 1.0; }
    let cell = vec3<i32>(floor(frame.camera_position + relative + 0.015625 * normal));
    if stone_proof {
        let pattern = stone_word(vec2<i32>(4, 64));
        let bit = u32((cell.x ^ cell.z) & 7);
        return f32((pattern >> bit) & 1u);
    }
    let section = cell >> vec3<u32>(4u);
    var ridge = 1.0;
    if stone_ridges { ridge = stone_horizon(cell,section); }
    let horizontal = max(abs(relative.x),abs(relative.z));
    if horizontal >= stone_detail {return ridge;}
    let slot = (section.x & 7) + 8 * (section.z & 7) + 64 * (section.y & 3);
    let tile = vec2<i32>((slot & 15) * 64, (slot >> 4u) * 65);
    let header = tile + vec2<i32>(0, 64);
    if stone_word(header + vec2<i32>(3,0)) == 0u { return ridge; }
    let owner = vec3<i32>(bitcast<i32>(stone_word(header)),
        bitcast<i32>(stone_word(header + vec2<i32>(1,0))),
        bitcast<i32>(stone_word(header + vec2<i32>(2,0))));
    if any(owner != section) { return ridge; }
    let local = cell & vec3<i32>(15);
    let index = local.x + local.z * 16 + local.y * 256;
    let mask = stone_word(tile + vec2<i32>(index & 63, index >> 6u));
    if mask == 0u { return ridge; }
    let fade = smoothstep(stone_detail*0.7,stone_detail,horizontal);
    if mask == 0xffffffffu { return ridge * fade; }
    let phase = clamp(acos(clamp(frame.sun_direction.x,-1.0,1.0)) * 10.18591636 - 0.5, 0.0, 31.0);
    let bin = u32(phase);
    var weight = fract(phase);
    if stone_fill {
        let world = frame.camera_position + relative;
        let along = select(fract(world.x), fract(world.y), abs(normal.x)>0.5);
        weight = smoothstep(along*0.96,along*0.96+0.04,weight);
    }
    let occlusion = mix(f32((mask >> bin) & 1u), f32((mask >> min(bin + 1u, 31u)) & 1u), weight);
    return min(ridge,1.0-occlusion*(1.0-fade));
}

override stone_entity_shadows: bool = true;
fn stone_caster_visibility(pos:vec3<f32>,normal:vec3<f32>)->f32 {
    if !stone_entity_shadows || frame.has_shadow==0u {return 1.0;}
    let uvz=shadow_position(pos+normal*frame.shadow_center_texel*0.7);
    if any(uvz.xy<vec2<f32>(0.0)) || any(uvz.xy>=vec2<f32>(1.0)) || uvz.z<0.0 || uvz.z>1.0 {return 1.0;}
    let uv = select(uvz.xy,(floor(uvz.xy * frame.shadow_resolution) + 0.5) / frame.shadow_resolution,false /* stone_pixel */);
    return textureSampleCompareLevel(shadow_map,shadow_sampler,uv,uvz.z);
}
