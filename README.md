<p align="left">
  <img src=".github/assets/kolba-logo.png" alt="Kolba" width="64" />
</p>

# Kolba

**Kolba** is a high-performance standalone Windows x64 (with experimental Linux support) **analog and fork of [VODKA](https://github.com/skuza-oss/vodka)** (`larp` — an Xbox Series compatibility layer). Built on top of VODKA v0.7.0, Kolba ships with a monochrome Vercel-style GUI launcher (`kolba-launcher.exe`), one-click GPU presets (including **GTX No-RT** support via `LARP_RT=off`), and ready-to-use `.bat` launchers under `presets/`.

**This repository contains complete source code only — no original game files, game code, game assets, saves, caches, debug logs, or proprietary SDK binaries.** Supply your own copy of the Xbox Series title. The project is independent of the game's developer and publisher. Replacement HLSL shaders are written by hand or adapted from the layer's own shader translation output (see `shaders/replace/README.md`).

---

## Key Enhancements Over Upstream VODKA v0.7.0

Kolba integrates an extensive set of engine, GPU, memory, and shader compiler optimizations on top of VODKA v0.7.0:

### GPU Submission, Barriers & Frame Pacing
- **Cross-batch & per-list barrier coalescing** (`crates/larp-gpu/src/barriers.rs`, `list/thin.rs`): Merges consecutive non-split barrier batches targeting disjoint resources into fewer `Barrier()` groups (`LARP_COALESCE_LIST_BARRIERS`) with zero-allocation stack `SmallVec` paths.
- **Lock-free sharded `heapfeed` + compute `heap_scatter_send`** (`crates/larp-gpu/src/heapfeed.rs`, `host.rs`): Unlocks 8 lock-free shards with selective `pending_conflicts`, 4 KiB ReBAR direct-write stripes (`heapfeed/direct.rs`), and a lowered scatter-send threshold (`24` copies) into `PreludeSends`.
- **Zero-allocation hot paths & cache-line padding** (`host.rs`, `allocators.rs`, `submitahead.rs`): Lock-free `behind_copies`, fast `flights()`, 64-byte cache-line-padded allocator counters, stack `SmallVec` in `card_before`/`texture_drain`/`record_prelude`, expanded pending closes (`MOST_PENDING_CLOSES = 96`), and high-priority non-EcoQoS submit-ahead queue (`128` depth).
- **Responsive worker scheduling** (`list/thin.rs`): Reduced `WORKER_QUANTUM` (`2 -> 1`) to eliminate `thin_wait_ms` spikes and GPU starvation when `submit` is waiting.

### VRAM & 8 GB Card Stability
- **Shared 1 MiB `CardConstPool`** (`host.rs`): Pools `Pool::Bind` constant buffers (up to 32 MiB spare cap) to cut D3D12 resource creation churn.
- **Batch idle shadow retirement** (`shadow.rs`, `host.rs`): `retire_batch` retires idle shadow objects under a single lock acquisition and view invalidation.
- **Aggressive 8 GB VRAM pressure management** (`heaps.rs`, `ownedslab.rs`, `allocators.rs`): Sweeps up to 2 cold spare heaps under VRAM pressure, tightens compact slab limits (`1.5x live + 32 MiB`), allocates geometry in finer 256 KiB blocks from 8 MiB heaps, and trims idle command allocators.
- **Faster descriptor staging** (`descriptor/stage.rs`): Doubles staging block size (`256 -> 512`) to halve `heap.free` mutex contention.

### Shader Compiler & Replacement HLSL
- **Automatic Early-Z recovery** (`crates/larp-shader/src/emit/bitcode/opt.rs`, `shader.rs`, `lower.rs`): Detects post-optimization pixel shaders free of `discard` and UAV writes (`has_discard_or_uav_write`) and promotes eligible candidates to `EARLY_DEPTH` (`LARP_EARLY_DEPTH_RECOVER`).
- **4-dword wide `s_buffer_load` lowering** (`crates/larp-shader/src/emit/lower.rs`): Reduces scalar buffer load overhead in translated shaders.
- **Hand-optimized GPU Meshlet Culling shader** (`shaders/replace/4fb416369fc50b6e.compute.hlsl`): Replaces the critical-path async compute meshlet culling pass (cone backface + frustum + Hi-Z pyramid, 64 meshlets/group), cutting culling time by 16–25% on city workloads.
- **Additional replacement pixel shader variants** (`shaders/replace/d9fcb8a4425fc59b.pixel.hlsl` and refined `ped_mesh_common`, `prop_foliage_gbuffer`, `tiled_light_rect`).
- **Whole-program Release Codegen** (`Cargo.toml`): Fat LTO with `codegen-units = 1` across `larp-hle` and `larp-gpu`.

### Core Features Inherited from VODKA
- **Native PC Keyboard & Mouse Controls**: 1:1 raw mouse aiming, context-aware per-seat driving/boat/aircraft controls, partial trigger pressure, and live in-game `F10 → Controls` editor.
- **Upscaling & Frame Generation**: DLSS (including DLAA & Ray Reconstruction), native DLSS Frame Generation via Streamline + MFG-Unlocker on RTX 20/30/40/50, Intel XeSS Frame Generation, and AMD FSR (experimental Radeon RDNA 2+ support).
- **Built-in VI-Ultrawide**: Native 21:9, 32:9, and 16:10 resolution/aspect-ratio/HUD scaling (`crates/larp-ultrawide`).
- **GUI Launcher**: Tauri-based launcher (`launcher/`) with runtime downloader, PC Setup diagnostics, mod manager (native `.dll`/`.asi` + VISE), and offline shader prewarming (`prepare-shaders`).
- **Post-Processing Toggles**: Motion Blur, Depth of Field, Vignette, Aim & Speed Vignette, Dark Screen Edges, and Heat Haze.
- **Audio & Stability Fixes**: MMCSS `"Pro Audio"` workers, XMA/Opus decoded-ahead buffers, background saves, and NVIDIA DXCache working-set trimming.

---

## Release History

- **`v0.4.1` (Experimental — Pre-release):** Rebased onto **VODKA `0.9.0-rc.2`** with full `v0.4.1` engine tuning: **async texture upload pipeline** (`LARP_TEXTURE_ASYNC_UPLOAD=1`, cuts `SEND_MIP_HANDLES` cross-queue waits by 78.5% and frame gaps from 12.82 → 8.85 ms), **true triple-buffered swap chain** (`LARP_SWAP_BUFFERS=3`, previously hardcoded to 2), **deferred standalone `object_send` execution** (removes 2.0 ms/frame GPU idle bubbles after texture object uploads), `VODKA_COPY_CAP_MB` window-mapping fix, `queues::line` release diagnostics, `LARP_AUTO_LANE_PAIRS=1` wave64 barrier elimination, fast RT trace, 3-way lighting split, and `subrender_workers=5`. Verified on **RTX 4060 8 GB + Ryzen 5 7500F** at strictly native **2560×1440 DLAA**: **16.62 → 22.66 FPS** (median **56.7 → 42.3 ms**; static **19.17**, drive **21.51**, beach **26.33**, bay **20.00**).
- **`v0.3.1` (Experimental — Pre-release):** Tuned experimental engine defaults in launcher & presets (`LARP_LAZY_PIPELINES=1`, `LARP_COALESCE_LIST_BARRIERS=1`, `LARP_COALESCE_SENDS=1`, `LARP_COMPACT_SLABS=1`, `LARP_ALLOCATOR_LOCAL=1`, `LARP_GEOMETRY_CHUNK_KB=256`, `LARP_DSTORAGE_WORKERS=3`, `LARP_MMCSS_RELAY=1`, `subrender_workers=5`, RTX 4060 1440p preset updated to `0.45`).
- **`v0.3.0` (Experimental — Pre-release):** Experimental optimized build with new `copyback` / `readbacks` / `buffers`, `host.rs`, `draw.rs`, `pipeline/host.rs`, and `larp-hle/settings.rs` optimizations (Series X on 8 GB RTX 4060 up to **28.46 FPS** avg, Series S `0.50` up to **28.91 FPS** avg), universal `x86-64-v3` binary, and fixed launcher self-updater (`kolba-launcher.exe` without duplicate `vodka-launcher.exe`).
- **`v0.2.1` (Stable Release — Universal `x86-64-v3` R29):** Rebuilt `kolba.exe` with `-C target-cpu=x86-64-v3` (AVX2) so it runs on all modern Intel & AMD CPUs without AVX-512 (fixes `0xC000001D Illegal Instruction` on non-Zen4 CPUs).
- **`v0.2.0` (Release — R29):** First full release based on the **R29** engine build (`barriers.rs`, `host.rs`, `draw.rs`, `detile_gpu.rs`, `heapfeed`, `frame.rs`, `dstorage`, `larp-shader` `bitcode`/`opt`/`lower` improvements), fixed GitHub self-updater (`kolba-win64.zip`), Inter Vercel/Stripe B&W launcher UI, and **Series X on 8 GB VRAM** capability.
- **`v0.1.0` (Alpha):** Initial alpha port & launcher rebrand (pre-R29 builds).

## Benchmarks (RTX 4060 8 GB + Ryzen 5 7500F)

Measured on **NVIDIA GeForce RTX 4060 8 GB**, **AMD Ryzen 5 7500F**, **32 GB DDR5**, **2560×1440**, **Hardware RT ON**, **Frame Generation OFF**, **DLSS Preset E**, full texture detail, warm cache, zero graphics cuts.

### 1:1 City / 4-Scene Comparison — Kolba v0.2.0 (R29) vs VODKA v0.7.0 (`2560×1440`, DLSS `0.50` / `1280×720`)

| Build | Profile | Avg FPS | p50 | p95 | p99 | `≤33.3 ms` |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| **VODKA v0.7.0** (`ad61e45`, city) | Series S | `23.38 fps` | `42.7 ms` | `50.0 ms` | `59.6 ms` | — |
| **Kolba v0.1.0 Alpha** (pre-R29) | Series S | `28.19 fps` | `35.0 ms` | `39.1 ms` | `46.4 ms` | `27.6%` |
| **Kolba v0.2.0 (R29)** (`0.50` / 720p→1440p) | Series S | **`28.74 fps`** (`29.26` drive) | **`33.7 ms`** | **`40.3 ms`** | **`49.2 ms`** | **`41.8%`** |
| **Kolba v0.2.0 (R29)** (`0.50`, Series X on 8 GB!) | Series X | **`27.73 fps`** | **`35.6 ms`** | **`41.6 ms`** | **`51.3 ms`** | `26.3%` |
| **Delta v0.2.0 vs VODKA v0.7.0** | Series S | **+5.36 fps (+22.9%)** | **-9.0 ms** | **-9.7 ms** | **-10.4 ms** | — |

### 4-Scene Route on Daily Config — Kolba v0.2.0 (R29, `2560×1440`, DLSS Preset E `0.45` / `1152×648`, 30 FPS Cap)

| Scene | FPS | p50 | p95 | p99 | `≤33.3 ms` |
| --- | ---: | ---: | ---: | ---: | ---: |
| `static_city` | **28.77** | `34.8 ms` | `35.7 ms` | `35.9 ms` | `1.6%` |
| `city_drive` | **29.74** | `33.0 ms` | `41.5 ms` | `54.5 ms` | `64.1%` |
| `ocean_beach` | **30.00** | `33.3 ms` | `34.8 ms` | `42.9 ms` | `61.7%` |
| `bay_skyline` | **29.86** | `33.4 ms` | `34.9 ms` | `37.8 ms` | `56.2%` |
| **All 4 scenes (R29)** | **29.65** | **`33.5 ms`** | **`35.9 ms`** | **`45.1 ms`** | **`49.3%`** |

---

## System Requirements & Hardware Tiers

- **OS:** Windows 10 or 11 x64 (experimental Linux support via Proton/umu or Wine + vkd3d-proton; see [linux/README.md](linux/README.md)).
- **CPU:** x86-64-v3 CPU with AVX2 (6+ cores strongly recommended).
- **GPU:** Direct3D 12 GPU and driver with Enhanced Barriers, Shader Model 6.6, Resource Binding Tier 3 (direct descriptor indexing), and 32-lane waves. Hardware ray tracing requires DXR. NVIDIA GeForce RTX is the primary tested configuration; GTX 16-series (Turing, no RT) works via FSR; AMD Radeon RDNA 2+ is experimental.
- **Runtimes:** Microsoft Direct3D 12 Agility SDK 1.620.2 (plus optional DLSS, Streamline, MFG-Unlocker, FidelityFX, and SDL3 via `scripts/get-runtimes.ps1`).

### Recommended Profiles by PC Tier

| Tier | Example GPU / VRAM | CPU / RAM | Profile & Resolution | Upscaler & Scale | Target FPS |
| --- | --- | --- | --- | --- | --- |
| **Entry (No RT, 6 GB)** | GTX 1660 Super / RTX 2060 6 GB | 6C/12T, 16 GB RAM + 16 GB pagefile | `series-s`, **1920×1080** | **FSR**, `0.45` (`~864×486` internal) | **Stable 30 FPS** |
| **Mid (8 GB RTX)** | RTX 3060 Ti / 3070 / 4060 8 GB | 6C/12T (Ryzen 5 5600 / 7500F), 16–32 GB RAM | `series-s`, **1920×1080** or **2560×1440** | **DLSS** Quality (`0.67`) at 1080p or Performance (`0.50`) at 1440p | **30–45+ FPS** (60+ w/ FG) |
| **High (12+ GB RTX)** | RTX 4070 / 4070 Super / 4080 / 5070+ | 8C/16T, 32 GB RAM | `series-s` or `series-x`, **2560×1440** | **DLSS** Quality (`0.67`) or DLAA (`1.0`) | **45–60+ FPS** (90–120+ w/ FG) |
| **AMD Radeon (Exp.)** | RX 6700 XT / 7700 XT / 7800 XT (12–16 GB) | 6C/12T+, 16–32 GB RAM | `series-s`, **1920×1080** | **FSR** Quality (`0.67`) or Balanced (`0.58`), NVIDIA features off | **30–45+ FPS** |

> **Note on 6 GB cards (e.g. GTX 1660 Super):** Turing GTX cards have no hardware RT cores and no DLSS, so use **FSR** with `LARP_UPSCALER_SCALE=0.45`, `--console series-s`, `texture_detail = 1 level down` (or `2 levels down` in heavy city areas), and `LARP_ASYNC_COMPUTE=0` for stable 30 FPS frametimes.

### Ready-to-Use Preset: GTX 1660 Super (6 GB, No RT, Stable 30 FPS @ 1080p)

```powershell
# Download D3D12 + FSR runtimes once:
# .\scripts\get-runtimes.ps1 -Components D3D12,FSR

$env:LARP_FSR_PATH               = Join-Path $PWD.Path 'fsr'
$env:LARP_RESOLUTION             = '1920x1080'
$env:LARP_FRAME_RATE             = '30'
$env:LARP_UPSCALER               = 'fsr'
$env:LARP_UPSCALER_SCALE         = '0.45'      # ~864x486 -> 1080p (accepts any float 0.33..1.0)
$env:LARP_SHARPENING             = '0.3'       # FSR RCAS sharpening
$env:LARP_TEXTURE_DETAIL         = '1 level down' # use '2 levels down' if VRAM hits 6 GB in city
$env:LARP_REFLEX                 = 'on'
$env:LARP_FRAME_GENERATION       = 'off'       # keep off on 6 GB VRAM for rock-solid 30 FPS pacing

# Kolba engine & VRAM optimizations
$env:LARP_HEAP_DIRECT            = '0'
$env:LARP_HEAP_SCATTER           = '1'
$env:LARP_OBJECT_DIRECT          = '1'
$env:LARP_COALESCE_LIST_BARRIERS = '1'
$env:LARP_EARLY_DEPTH_RECOVER    = '1'
$env:LARP_ASYNC_COMPUTE          = '0'         # avoids WDDM cross-queue stalls on Turing
$env:LARP_PENDING_CLOSES         = '64'

.\target\release\larp.exe run 'F:\Games\Xbox Series Title\game_scarlett_master.exe' --execute --console series-s
```

---

## Build from Source

### Prerequisites
- **Rust** via `rustup` (toolchain pinned in `rust-toolchain.toml`)
- **Visual Studio Build Tools** with the C++ x64 workload and Windows SDK
- **DirectX Shader Compiler (`dxc.exe`)** x64 (set `DXC` env var if not on `PATH`)
- For the GUI launcher: **Node.js 24**, **pnpm 11**, **WebView2**, and optionally **NSIS** for the installer

### Verification & Checks
```powershell
.\scripts\check.ps1                   # Runtime and launcher
.\scripts\check.ps1 -Scope Runtime    # Runtime only
.\scripts\check.ps1 -Scope Launcher   # Launcher only
```

### Building the Runtime
```powershell
cargo build --release -p larp
```
Replacement shaders under `shaders/replace/` are compiled automatically during build (use `cargo build -j 1` if you prefer serial DXC compilation). Keep the compiled `shader-replace` directory beside the executable, or point `LARP_SHADER_REPLACE` to it.

### Packaging a Release
```powershell
.\scripts\build-release.ps1                # Full portable ZIP + NSIS installer
.\scripts\build-release.ps1 -SkipInstaller # Portable build only
```
The script builds with `-C target-cpu=x86-64-v3`, stages `shader-replace` and the launcher, and outputs artifacts under `dist\`.

---

## Running from Command Line

Download the required D3D12/upscaler runtimes (with pinned SHA-256 verification):
```powershell
.\scripts\get-runtimes.ps1 -Components D3D12,DLSS,Streamline,MFG,FSR,SDL3
```

Example launch:
```powershell
$env:LARP_DLSS_PATH = Join-Path $PWD.Path 'dlss'
$env:LARP_STREAMLINE_DIR = Join-Path $PWD.Path 'streamline'
$env:LARP_MFG_UNLOCKER = Join-Path $PWD.Path 'mfg\MFGUnlocker.dll'
$env:LARP_FSR_PATH = Join-Path $PWD.Path 'fsr'
$env:LARP_RESOLUTION = '1920x1080'
$env:LARP_FRAME_RATE = '60'
.\target\release\larp.exe run 'F:\Games\Xbox Series Title\game_scarlett_master.exe' --execute --console series-s
```

Offline shader prewarming:
```powershell
.\target\release\larp.exe prepare-shaders 'F:\Games\Xbox Series Title' --pipelines
```

### Useful Environment Variables
| Variable | Effect |
| --- | --- |
| `LARP_HEAP_SCATTER=1` | Enable compute `heap_scatter_send` with lock-free sharded `heapfeed` (combine with `LARP_HEAP_DIRECT=0`). |
| `LARP_OBJECT_DIRECT=1` | Enable in-place direct writes for object slabs. |
| `LARP_COALESCE_LIST_BARRIERS=1` | Enable cross-batch barrier coalescing inside thin command lists. |
| `LARP_EARLY_DEPTH_RECOVER=1` | Promote clean translated pixel shaders to `EARLY_DEPTH` after bitcode optimization. |
| `LARP_PENDING_CLOSES=64` | Maximum pending barrier lists merged into open command lists (up to `96`). |
| `LARP_ASYNC_COMPUTE=0\|1` | Toggle async compute queue usage (set `0` to avoid WDDM cross-queue stalls on some GPUs). |
| `LARP_THIN_THREADS=6` | Number of thin command-list translator worker threads. |
| `LARP_THIN_PRIORITY=above_normal` | Translator thread priority (`normal` / `above_normal`). |
| `LARP_SUBRENDER_WORKERS=5` | Number of subrender worker threads. |
| `LARP_HITCH_MS=100` | Log frames of 100 ms or longer (`0` disables hitch reports). |
| `LARP_LAZY_PIPELINES=1` | Skip full startup pipeline replay (compute, bake, cull, and previously used pipelines still preload). |
| `LARP_ULTRAWIDE=1` | Enable built-in VI-Ultrawide support. |

---

## Repository Structure

```text
├── apps/larp/          # Main runtime binary crate & shader build script
├── crates/             # Core engine crates (larp-gpu, larp-hle, larp-shader, larp-loader, larp-ultrawide, etc.)
├── launcher/           # Tauri + TypeScript GUI launcher
├── linux/              # Experimental Linux (Proton/umu & Wine/vkd3d-proton) scripts and guide
├── scripts/            # Build, check, runtime downloader, and release packaging scripts
├── shaders/            # Hand-written & optimized replacement HLSL shaders
└── third-party/        # Third-party source notices and dependencies
```

---

## License and Credits

**Kolba** is licensed under **GPL-3.0-or-later**. See [LICENSE](LICENSE) and [GPLv3 section 6](https://www.gnu.org/licenses/gpl-3.0.html#section6). Third-party source retains its upstream notices.

Kolba builds directly upon the work of the community:
- **VODKA** (`skuza-oss/vodka`), by skuza and contributors — direct upstream base (`v0.7.0`).
- **VIctory** (`Marvisak/VIctory`) — original Xbox Series compatibility layer.
- **XCL** (`ivall/xcl`) — title behavior reference.
- **larp (CNF build)** (`roystonfernz21/CNF-larp-GTA-6`) and **larpcity/larp** — upstream source and community PRs.
- **Community Enhanced larp** (`gamingwithhomie/larp`) — stability, correctness, and screen-effect ports.
- **Darner** (`TrustNo1/Darner`) — mouse/keyboard bindings, 1:1 mouse look, and post-processing hooks.
- **VI-Ultrawide** (`outcome/VI-Ultrawide`) — built-in ultrawide and HUD scaling (`crates/larp-ultrawide`).
- **Universal MFG-Unlocker** (`dashdogy/MFG-Unlocker`) — Streamline DLSS Frame Generation unlock for RTX 20/30/40.
- **OceanDrive** (`SpaYco/OceanDrive`) — async PSO compilation and shader-heap setup.
- **GIMZZY** (`GimzzyLarpSrcV3.0.0`) — audio crackling fixes, DXCache trimming, and RT/shader passes.
- **DropItLikeItsHot**, **MiniXS**, **Boxon**, and **recompdev/Tequila** — barrier coalescing, scheduling, and memory tracking improvements.
