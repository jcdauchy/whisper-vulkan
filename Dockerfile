FROM ubuntu:24.04

RUN apt update && apt install -y \
    build-essential cmake git ninja-build \
    mingw-w64 \
    wget unzip python3 \
    && rm -rf /var/lib/apt/lists/*

# llama.cpp/whisper.cpp use std::thread — require POSIX thread model
RUN update-alternatives --set x86_64-w64-mingw32-gcc \
        /usr/bin/x86_64-w64-mingw32-gcc-posix \
 && update-alternatives --set x86_64-w64-mingw32-g++ \
        /usr/bin/x86_64-w64-mingw32-g++-posix

# ── Vulkan SDK ────────────────────────────────────────────────────────────────
WORKDIR /opt
RUN wget -q https://sdk.lunarg.com/sdk/download/latest/linux/vulkan-sdk.tar.xz \
        -O vulkan-sdk.tar.xz \
    && tar xf vulkan-sdk.tar.xz \
    && rm vulkan-sdk.tar.xz

# glslc / glslangValidator must be on PATH for CMake find_package(Vulkan)
RUN SDK_BIN=$(find /opt -path "*/x86_64/bin" -type d | head -1) \
 && ln -sf "$SDK_BIN/glslc"             /usr/local/bin/glslc \
 && ln -sf "$SDK_BIN/glslangValidator"  /usr/local/bin/glslangValidator

# Vulkan + SPIRV headers into the MinGW sysroot
RUN SDK_INC=$(find /opt -path "*/x86_64/include" -type d | head -1) \
 && for d in vulkan vk_video spirv glslang; do \
      [ -d "$SDK_INC/$d" ] && cp -r "$SDK_INC/$d" /usr/x86_64-w64-mingw32/include/ || true; \
    done

# Vulkan Windows import library (.dll.a stub — vulkan-1.dll is provided by the GPU driver at runtime)
RUN wget -q https://raw.githubusercontent.com/KhronosGroup/Vulkan-Loader/main/loader/vulkan-1.def \
        -O /tmp/vulkan-1.def \
 && x86_64-w64-mingw32-dlltool \
        -d /tmp/vulkan-1.def \
        -l /usr/x86_64-w64-mingw32/lib/libvulkan-1.dll.a \
        -D vulkan-1.dll

# ── FFmpeg Windows binaries (for video → audio extraction on the target machine) ─
# WHISPER_COMMON_FFMPEG is Linux-only in CMakeLists.txt, so we ship standalone
# ffmpeg.exe + ffprobe.exe alongside the whisper executables instead.
WORKDIR /opt
RUN wget -q -L \
    https://github.com/BtbN/FFmpeg-Builds/releases/latest/download/ffmpeg-master-latest-win64-gpl-shared.zip \
    -O ffmpeg-win64.zip \
 && unzip -q ffmpeg-win64.zip -d ffmpeg-win64 \
 && rm ffmpeg-win64.zip

# ── whisper.cpp ───────────────────────────────────────────────────────────────
WORKDIR /src
RUN git clone --depth 1 https://github.com/ggerganov/whisper.cpp .

# Patch: THREAD_POWER_THROTTLING_STATE is absent from Ubuntu 24.04 MinGW-w64 headers.
# Same issue as llama.cpp — inject compat typedef before first use.
RUN python3 - <<'PYEOF'
import os, glob
# whisper.cpp bundles ggml; find ggml-cpu.c wherever it lives
candidates = glob.glob('/src/**/ggml-cpu.c', recursive=True)
if not candidates:
    print('ggml-cpu.c not found — skipping patch'); exit(0)
path = candidates[0]
print(f'Patching {path}')
src = open(path).read()
needle = 'THREAD_POWER_THROTTLING_STATE t;'
if needle not in src:
    print('Pattern not found — skipping'); exit(0)
compat = (
    '#ifndef THREAD_POWER_THROTTLING_CURRENT_VERSION\n'
    '        typedef struct { ULONG Version; ULONG ControlMask; ULONG StateMask; }'
    ' THREAD_POWER_THROTTLING_STATE;\n'
    '#define THREAD_POWER_THROTTLING_CURRENT_VERSION 1\n'
    '#define THREAD_POWER_THROTTLING_EXECUTION_SPEED 0x1\n'
    '#endif\n        '
)
open(path, 'w').write(src.replace(needle, compat + needle, 1))
print('Patched ok')
PYEOF

# ── CMake toolchain ───────────────────────────────────────────────────────────
RUN cat > /opt/mingw-toolchain.cmake <<'EOF'
set(CMAKE_SYSTEM_NAME Windows)
set(CMAKE_SYSTEM_PROCESSOR x86_64)
set(CMAKE_C_COMPILER   x86_64-w64-mingw32-gcc)
set(CMAKE_CXX_COMPILER x86_64-w64-mingw32-g++)
set(CMAKE_RC_COMPILER  x86_64-w64-mingw32-windres)
set(CMAKE_FIND_ROOT_PATH /usr/x86_64-w64-mingw32)
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE BOTH)
set(CMAKE_EXE_LINKER_FLAGS_INIT
    "-static-libgcc -static-libstdc++ -Wl,-Bstatic,--whole-archive -lwinpthread -Wl,--no-whole-archive,-Bdynamic")
EOF

# ── CMake configure ───────────────────────────────────────────────────────────
RUN SDK_X86=$(find /opt -path "*/x86_64" -maxdepth 3 -type d | head -1) \
 && cmake -S . -B build \
    -G Ninja \
    -DCMAKE_TOOLCHAIN_FILE=/opt/mingw-toolchain.cmake \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_PREFIX_PATH="${SDK_X86}" \
    -DCMAKE_C_FLAGS="-D_WIN32_WINNT=0x0A00 -DNTDDI_VERSION=0x0A000004" \
    -DCMAKE_CXX_FLAGS="-D_WIN32_WINNT=0x0A00 -DNTDDI_VERSION=0x0A000004 -fpermissive" \
    -DWHISPER_BUILD_TESTS=OFF \
    -DGGML_OPENMP=OFF \
    -DGGML_NATIVE=OFF \
    -DGGML_AVX2=ON \
    -DGGML_FMA=ON \
    -DGGML_F16C=ON \
    -DGGML_VULKAN=ON \
    -DVulkan_INCLUDE_DIR=/usr/x86_64-w64-mingw32/include \
    -DVulkan_LIBRARY=/usr/x86_64-w64-mingw32/lib/libvulkan-1.dll.a \
    -DBUILD_SHARED_LIBS=OFF

# ── Build ─────────────────────────────────────────────────────────────────────
RUN cmake --build build -j$(nproc)

# ── Collect output ────────────────────────────────────────────────────────────
RUN mkdir /output \
 && find build -name "*.exe" -not -path "*/CMakeFiles/*" -exec cp -v {} /output/ \; \
 && FFDIR=$(find /opt/ffmpeg-win64 -maxdepth 2 -type d -name "bin" | head -1) \
 && cp "$FFDIR/ffmpeg.exe"  /output/ \
 && cp "$FFDIR/ffprobe.exe" /output/ \
 && cp "$FFDIR/"*.dll       /output/

CMD ["bash"]
