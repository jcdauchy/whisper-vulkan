# How to Build whisper.cpp for Windows

Cross-compiles [whisper.cpp](https://github.com/ggerganov/whisper.cpp) inside a Docker container (Ubuntu 24.04 + MinGW-w64) to produce self-contained Windows x64 executables with Vulkan GPU acceleration. FFmpeg Windows binaries are bundled in the output for video support.

---

## Prerequisites

- **WSL2** with Debian running (`wsl --list` should show it)
- **Docker** inside WSL Debian (`wsl -d Debian -- docker version`)
- **~8 GB free disk** for image, packages, and build artefacts
- Internet access for packages, Vulkan SDK, and GitHub clones

---

## Build

```bash
# From PowerShell or WSL
wsl -d Debian -- bash -c "cd /mnt/c/code/whisper-vulkan && docker build -t whisper-vulkan-builder . 2>&1 | tail -80"
```

Extract output:
```bash
wsl -d Debian -- bash /mnt/c/code/whisper-vulkan/extract.sh
```

First build takes **~5–10 minutes** (much faster than llama.cpp — fewer targets).  
Subsequent builds use Docker layer cache and are near-instant unless the Dockerfile changes.

---

## What the Dockerfile Does

### 1. Install tools
```dockerfile
apt install build-essential cmake git ninja-build mingw-w64 wget unzip python3
```

### 2. Switch MinGW to POSIX thread model
```dockerfile
update-alternatives --set x86_64-w64-mingw32-gcc /usr/bin/x86_64-w64-mingw32-gcc-posix
```
Required for `std::thread`. Same issue as llama.cpp — see [llama-cpp HOW_TO_BUILD](../llama-cpp/HOW_TO_BUILD.md) for context.

### 3. Vulkan SDK
Downloads the latest LunarG Linux SDK, symlinks `glslc`/`glslangValidator` on PATH, and copies `vulkan/`, `vk_video/`, `spirv/`, `glslang/` headers into the MinGW sysroot. Builds a `libvulkan-1.dll.a` import stub from Khronos's `.def` file.

### 4. FFmpeg Windows binaries
```dockerfile
wget https://github.com/BtbN/FFmpeg-Builds/releases/latest/download/ffmpeg-master-latest-win64-gpl-shared.zip
```
Downloads BtbN's prebuilt Windows FFmpeg shared build. Only `ffmpeg.exe`, `ffprobe.exe`, and the required DLLs are copied to `/output/` — they are **not** linked into the whisper executables.

> **Why not link FFmpeg into whisper?**  
> `WHISPER_COMMON_FFMPEG` is gated by `if (CMAKE_SYSTEM_NAME MATCHES "Linux")` in whisper.cpp's CMakeLists.txt — it cannot be enabled for a Windows cross-compilation target. Shipping standalone `ffmpeg.exe` achieves the same result: extract audio from video, then feed the WAV to `whisper-cli.exe`.

### 5. Clone whisper.cpp
```dockerfile
git clone --depth 1 https://github.com/ggerganov/whisper.cpp .
```

### 6. Patch ggml-cpu.c (conditional)
Same `THREAD_POWER_THROTTLING_STATE` patch as llama.cpp using a Python glob to find `ggml-cpu.c` wherever it lives in the tree. If the pattern is absent (patched upstream), it prints `Pattern not found — skipping` and continues safely.

### 7. CMake configure

Key flags:

| Flag | Value | Why |
|---|---|---|
| `GGML_VULKAN` | ON | Vulkan GPU backend (Radeon 780M) |
| `GGML_AVX2` | ON | Zen 4 / Ryzen 8845HS |
| `GGML_FMA` | ON | FMA3 SIMD (required by ggml repack) |
| `GGML_F16C` | ON | Half-precision float conversion |
| `GGML_NATIVE` | OFF | Don't optimise for build host CPU |
| `WHISPER_BUILD_TESTS` | OFF | Skip test suite |
| `_WIN32_WINNT` | `0x0A00` | Windows 10 API |
| `NTDDI_VERSION` | `0x0A000004` | Windows 10 RS3 |
| `-fpermissive` | (CXX) | Suppress const pointer mismatch errors in ggml |
| `BUILD_SHARED_LIBS` | OFF | Static binary — no MinGW DLLs on target |

### 8. Build and collect
338 targets compiled. Output:
- `whisper-cli.exe`, `whisper-server.exe`, `whisper-bench.exe`, `whisper-quantize.exe`
- `whisper-vad-speech-segments.exe`, `parakeet-cli.exe`, `parakeet-quantize.exe`
- `ffmpeg.exe`, `ffprobe.exe` + FFmpeg DLLs

---

## Output Structure

```
output\
├── whisper-cli.exe              # Main transcription tool (~78 MB, static)
├── whisper-server.exe           # HTTP API server
├── whisper-bench.exe            # Benchmark
├── whisper-quantize.exe         # Model quantizer
├── whisper-vad-speech-segments.exe
├── parakeet-cli.exe             # Parakeet ASR model
├── parakeet-quantize.exe
├── ffmpeg.exe                   # FFmpeg (GPL, for video → audio extraction)
├── ffprobe.exe
└── *.dll                        # FFmpeg runtime DLLs (avcodec, avformat, …)
```

The whisper `.exe` files are self-contained.  
The ffmpeg `.exe` files require the `.dll` files in the same directory.

---

## Customising the Build

### Pinning a whisper.cpp version
```dockerfile
RUN git clone --depth 1 --branch v1.9.1 https://github.com/ggerganov/whisper.cpp .
```

### Removing FFmpeg (smaller output)
Delete the FFmpeg download step and the `cp "$FFDIR/..."` lines in the collect step. The whisper binaries are unaffected.

### Adding SDL2 (microphone streaming with `whisper-stream.exe`)
```dockerfile
# Download SDL2 Windows development package
RUN wget -q https://github.com/libsdl-org/SDL/releases/download/release-2.30.3/SDL2-devel-2.30.3-mingw.tar.gz \
    -O /tmp/sdl2.tar.gz \
 && tar xf /tmp/sdl2.tar.gz -C /opt && rm /tmp/sdl2.tar.gz \
 && cp -r /opt/SDL2-*/x86_64-w64-mingw32/include/SDL2 /usr/x86_64-w64-mingw32/include/ \
 && cp /opt/SDL2-*/x86_64-w64-mingw32/lib/*.a /usr/x86_64-w64-mingw32/lib/
```
Then add `-DWHISPER_SDL2=ON` to the cmake configure step.

---

## Troubleshooting

**`docker: command not found`**  
Docker runs inside WSL2 Debian, not in Windows PowerShell. Always prefix with `wsl -d Debian --`.

**Vulkan not detected at runtime**  
Install or update your AMD GPU driver. `vulkan-1.dll` must be present in `C:\Windows\System32\`.

**FFmpeg DLL not found error**  
Keep all `.dll` files in the same directory as `ffmpeg.exe`/`ffprobe.exe`.

**Build breaks after pulling a new whisper.cpp**  
Run `docker build --no-cache ...` to force a fresh clone. The patch step is safe to re-run — it skips if the pattern is absent.
