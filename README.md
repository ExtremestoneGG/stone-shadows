# Stone Shadows 0.5.0
A terrain shadow cache and optional real-time entity shadows for Horizon on Windows x64. This testing release includes the source patch, editable WGSL materials and two shader packs. A prebuilt Windows installer is available. Minecraft assets, saves and accounts are not distributed.

## Install on Windows (no compilation)
1. Prepare 26.3 resources in Horizon Launcher. The installer automatically selects the newest tested base present: nightly-2026-12-03-8c40222-mirror.1 or nightly-2026-11-22-f1bb66f. Both loaded Stone Shader in a local Vulkan world. The Nov 13 base failed during resource loading.
2. [Download the Windows installer ZIP](https://github.com/ExtremestoneGG/stone-shadows/releases/download/v0.5.0/Stone-Shadows-0.5.0-Installer-multibase-win64.zip), extract all files and open **Install.cmd**.
3. Select your installed horizon-launcher.exe and type INSTALL if you trust this unsigned build. The installer verifies its payload, imports the client separately and adds the packs to the default game directory. For custom instances run Install.ps1 with -GameDir pointing to the instance directory.
4. Open the launcher and play the imported version. Enable **Vanilla shadows** under **Graphics > Shaders**. The original nightly remains available. No saves are included.

## Build from source instead
1. Prepare **nightly-2026-11-22-f1bb66f** and its 26.3 game resources in Horizon Launcher. Install its Windows GNU Rust 1.99.1 build tools. Have Git available.
2. Download and extract the source release. Open PowerShell in the extracted folder and run the commands below. Compilation can take a while. Stop if any command reports an error.
~~~powershell
$kit = (Get-Location).Path
git clone https://github.com/rdbtCVS/horizon.git horizon-src
cd horizon-src
git checkout --detach f1bb66f353cf67f2aa4665293fc75c8d91186fc7
git apply --binary "$kit/horizon-f1bb66f.patch"
$tools = "$env:APPDATA/horizon-launcher/rust/1.99.1-x86_64-pc-windows-gnu"
$env:PATH = "$tools/bin;$tools/mingw64/bin;$env:PATH"
$env:RUSTC_BOOTSTRAP = "1"
$env:CARGO_HOME = "$env:APPDATA/horizon-launcher/cargo"
& "$tools/bin/cargo.exe" build --locked --profile fast -p horizon-game --bin horizon-client
~~~
3. From the same folder, replace the launcher path with your installed executable and run the import. It creates a separately selectable native version. Only import builds you trust.
~~~powershell
& "D:/path/to/horizon-launcher.exe" import-build "$PWD/target/fast/horizon-client.exe" --version nightly-2026-11-22-f1bb66f --trust-unsigned
~~~
4. In your instance's game directory, create **shaderpacks/.stone-shadows/**. Copy **vanilla.hshader** there and **Stone-Shader-0.5.0.hshader** into **shaderpacks/**. Preserve any existing packs. If a destination file already exists, back it up first.
5. In the launcher select the imported native version and press **Play**. Under **Graphics → Shaders → Stone Shadows**, enable **Vanilla shadows**. Leave the pack unselected for vanilla terrain or select **Stone Shader** for the full look. Enable **Living entity shadows** for the hybrid mode. To revert, select the original nightly.

## How shadows are generated
A background worker computes local terrain visibility across 32 solar directions. Rows of 16 blocks use bit masks. Full blocks, slabs and stairs participate in the chunk cache. Stair and slab coverage uses eight subdivisions derived from their shape. Receivers store one visibility signature per block, so thin silhouettes are approximate. The shader samples this data as the sun moves and blends between states. Distant terrain uses coarser height information. A page remains visible while its replacement is prepared. Loading terrain populates the world cache; generating chunks offline alone does not pre-bake it.

The optional depth pass handles living entities. Small moving objects and detailed block geometry have separate controls and extra rendering cost. Stairs and slabs do not require detailed block shadows. With external packs check **Shadow provider**. Unsupported packs retain their original shadows. No universal compatibility claim is made.

## Performance
![Historical frame times](frametime.svg)

The figure shows mean run-level 99th-percentile frame time in milliseconds (lower is better). These are measurements of **Horizon’s original shadow cache with Stone Shaders 2.11**, before Stone Shadows 0.5. The integrated GPU was an Intel Iris Xe using Vulkan at 1280 × 720 and eight chunks. Run order was off/on/on/off. Static tests held the sun still. Flight included world updates. See [raw runs](baseline.csv). Static FPS averaged 187.3 off and 159.1 on. Flight averaged 117.9 off and 120.7 on. Neither comparison establishes a gain for the new engine.

**0.5 validation protocol.** Compare the same saved camera path and solar time with shadows off, cached terrain only, and cached terrain plus living entities. Repeat in alternating order with the same pack, resolution, view distance and FPS cap. Separate cold-cache flight from repeat flight. Record median, p95 and p99 frame time, GPU pass time and memory. Place blocks at a chunk border and check that distant shadows stay stable. Controlled 0.5 numbers are pending.

## License and source
See LICENSE, LICENSES and THIRD_PARTY_NOTICES.md. The patch targets the exact upstream commit listed above.

[Drag the interactive shadow comparison](https://extremestonegg.github.io/stone-shadows/). Captured FPS is illustrative only because GPU load was uncontrolled.


