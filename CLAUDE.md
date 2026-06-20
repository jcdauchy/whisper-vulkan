# CLAUDE.md — whisper.cpp Windows Vulkan Build

## What This Project Is

Cross-compile [whisper.cpp](https://github.com/ggerganov/whisper.cpp) for Windows x64 using Docker (Ubuntu 24.04 + MinGW-w64). The output is a folder of self-contained `.exe` files with Vulkan GPU acceleration, plus bundled `ffmpeg.exe`/`ffprobe.exe` for video support.

**Target hardware:** AMD Ryzen AI 9 HX 8845 · Radeon 780M iGPU (RDNA3 · Vulkan) · Windows 11 Pro.

---

## Directory Layout

```
C:\code\whisper-vulkan\
├── Dockerfile                   # Full build definition (single file — no external toolchain)
├── extract.sh                   # Copies /output from the Docker image to output\
├── output\                      # All produced .exe, .dll, ffmpeg binaries land here
├── README.md
├── HOW_TO_BUILD.md
├── HOW_TO_TRANSCRIBE_VIDEO.md
└── CLAUDE.md
```

---

## How to Build and Extract

Docker runs inside **Debian WSL2** — never call `docker` from PowerShell directly on this machine.

```bash
# Build (first run ~5–10 min; subsequent runs use cache)
wsl -d Debian -- bash -c "cd /mnt/c/code/whisper-vulkan && docker build --progress=plain -t whisper-vulkan-builder . 2>&1 | tail -80"

# Extract to output\
wsl -d Debian -- bash /mnt/c/code/whisper-vulkan/extract.sh
```

Force a full rebuild (e.g. after whisper.cpp upstream changes):
```bash
wsl -d Debian -- bash -c "cd /mnt/c/code/whisper-vulkan && docker build --no-cache -t whisper-vulkan-builder . 2>&1 | tail -80"
```

---

## Key Design Decisions

### FFmpeg is not linked into whisper — bundled standalone instead

`WHISPER_COMMON_FFMPEG` is gated by `if (CMAKE_SYSTEM_NAME MATCHES "Linux")` in whisper.cpp's `CMakeLists.txt` — it cannot be enabled for a Windows cross-compilation target without patching CMakeLists upstream. Rather than patching, the Dockerfile downloads [BtbN's prebuilt Windows FFmpeg](https://github.com/BtbN/FFmpeg-Builds) and copies `ffmpeg.exe`, `ffprobe.exe`, and the required DLLs into `/output/` alongside the whisper binaries.

### Same Vulkan setup as llama.cpp

Identical pipeline: switch MinGW to posix thread model → download LunarG SDK → symlink `glslc`/`glslangValidator` on PATH → copy `vulkan/`, `vk_video/`, `spirv/`, `glslang/` headers into MinGW sysroot → generate `libvulkan-1.dll.a` stub from Khronos `.def` → configure with `GGML_VULKAN=ON`.

### The patch step is defensive, not mandatory

The `THREAD_POWER_THROTTLING_STATE` typedef is injected via a Python glob that finds `ggml-cpu.c` at any depth. It prints `Pattern not found — skipping` if the struct is already defined upstream. Safe to leave in across whisper.cpp updates.

---

## Executables Produced

| File | Description |
|---|---|
| `whisper-cli.exe` | Main ASR tool. Use `-f audio.wav --gpu-device 0` |
| `whisper-server.exe` | OpenAI Whisper-compatible HTTP API |
| `whisper-bench.exe` | Benchmark; first output line shows `GGML_VULKAN` if GPU is active |
| `whisper-quantize.exe` | Convert `ggml-large-v3.bin` (float16) → Q5_0/Q8_0 etc. |
| `whisper-vad-speech-segments.exe` | Voice Activity Detection — extract speech timestamps |
| `parakeet-cli.exe` | NVIDIA Parakeet ASR model |
| `parakeet-quantize.exe` | Quantize Parakeet models |
| `bench.exe` / `main.exe` | Legacy alias names — same binaries as whisper-bench/whisper-cli |
| `ffmpeg.exe` + `ffprobe.exe` | BtbN GPL FFmpeg — for video → audio extraction |
| `avcodec-62.dll` … `swscale-9.dll` | Required by ffmpeg/ffprobe at runtime |

---

## CMake Flag Reference

| Flag | Value | Why |
|---|---|---|
| `GGML_VULKAN` | ON | Vulkan GPU backend |
| `GGML_AVX2` | ON | Zen 4 / Ryzen 8845HS supports this |
| `GGML_FMA` | ON | FMA3 required by ggml repack intrinsics |
| `GGML_F16C` | ON | Half-precision float conversion |
| `GGML_NATIVE` | OFF | Cross-compiling — never optimise for build host |
| `WHISPER_BUILD_TESTS` | OFF | Skip test suite |
| `BUILD_SHARED_LIBS` | OFF | Static exe — no MinGW DLLs needed on Windows |
| `_WIN32_WINNT` | `0x0A00` | Windows 10 API surface |
| `NTDDI_VERSION` | `0x0A000004` | Windows 10 RS3 (1709) |
| `-fpermissive` | CXX only | `repack.cpp` const-pointer mismatch — MinGW is stricter than GCC-Linux |
| `CMAKE_FIND_ROOT_PATH_MODE_PACKAGE` | BOTH | Lets CMake find SPIRV-Headers from LunarG SDK (host side) |

---

## If the Build Breaks After a whisper.cpp Update

| Symptom | Fix |
|---|---|
| `THREAD_POWER_THROTTLING_STATE` error | Patch already in place; if upstream renamed the struct, update the `needle` string in the Python patch block |
| New `#include` fails in `ggml-vulkan.cpp` | Add missing header dir to the `for d in vulkan vk_video spirv glslang` copy loop |
| `spv has not been declared` | `spirv/` headers not in sysroot — verify copy step ran |
| FFmpeg download 404 | BtbN changed the filename — update the `wget` URL |
| `WHISPER_COMMON_FFMPEG` still Linux-only | Expected — FFmpeg is bundled standalone, not linked |

---

## Sibling Project

The llama.cpp Windows build at `C:\code\llama-cpp\` uses the same Vulkan/MinGW pattern. If a Vulkan header issue is fixed there, apply the same fix here.
