# whisper.cpp — Windows x64 Build with Vulkan GPU

Pre-built Windows executables of [whisper.cpp](https://github.com/ggerganov/whisper.cpp), cross-compiled from Linux via MinGW-w64 in Docker. Runs automatic speech recognition (ASR) on audio and video files, accelerated by your AMD Radeon 780M (or any Vulkan GPU).

## What's Included

```
output\
├── whisper-cli.exe              # Main transcription tool
├── whisper-server.exe           # OpenAI-compatible HTTP API
├── whisper-bench.exe            # GPU/CPU benchmark
├── whisper-quantize.exe         # Compress models to smaller size
├── whisper-vad-speech-segments.exe  # Voice activity detection
├── parakeet-cli.exe             # NVIDIA Parakeet ASR model support
├── parakeet-quantize.exe
├── ffmpeg.exe                   # Bundled for video → audio extraction
├── ffprobe.exe                  # Media file inspection
├── avcodec-62.dll
├── avformat-62.dll
├── avutil-60.dll
├── avfilter-11.dll
├── avdevice-62.dll
├── swresample-6.dll
└── swscale-9.dll
```

> `bench.exe` and `main.exe` are legacy aliases — prefer `whisper-bench.exe` and `whisper-cli.exe`.

**All whisper `.exe` files are fully self-contained** — no extra DLLs required.  
**ffmpeg/ffprobe require the `.dll` files** to be in the same folder.

---

## Prerequisites

**1 — A whisper model** (download once, reuse forever)

| Model | Size | Speed on 780M | Quality |
|---|---|---|---|
| `ggml-tiny.bin` | 75 MB | Very fast | Low |
| `ggml-base.bin` | 142 MB | Fast | OK |
| `ggml-small.bin` | 466 MB | Medium | Good |
| `ggml-medium.bin` | 1.5 GB | Slow | Very good |
| `ggml-large-v3-turbo-q5_0.bin` | 574 MB | Fast | Best |

Download from: `https://huggingface.co/ggerganov/whisper.cpp/tree/main`

Recommended for everyday use: **`ggml-large-v3-turbo-q5_0.bin`** — best accuracy at reasonable speed.

**2 — AMD GPU driver** installed and up to date (provides `vulkan-1.dll`)

---

## Quick Start

### Transcribe an audio file
```
whisper-cli.exe -m ggml-large-v3-turbo-q5_0.bin -f audio.wav
```

### Transcribe a video file (two steps)
```
ffmpeg.exe -i video.mp4 -ar 16000 -ac 1 audio.wav
whisper-cli.exe -m ggml-large-v3-turbo-q5_0.bin -f audio.wav
```

### Use the GPU (Radeon 780M via Vulkan)
```
whisper-cli.exe -m ggml-large-v3-turbo-q5_0.bin -f audio.wav --gpu-device 0
```

### Generate subtitles
```
whisper-cli.exe -m ggml-large-v3-turbo-q5_0.bin -f audio.wav -osrt -ovtt
```
Produces `audio.wav.srt` and `audio.wav.vtt` next to the input file.

---

## Common Options

| Flag | Example | Description |
|---|---|---|
| `-m` | `-m ggml-large-v3-turbo-q5_0.bin` | Model file path |
| `-f` | `-f audio.wav` | Input file (`-` = stdin) |
| `--gpu-device` | `--gpu-device 0` | GPU index for Vulkan acceleration |
| `-l` | `-l fr` | Language code (`auto` to detect) |
| `-t` | `-t 8` | CPU threads |
| `--translate` | | Translate output to English |
| `-otxt` | | Save plain text file |
| `-osrt` | | Save SRT subtitle file |
| `-ovtt` | | Save WebVTT subtitle file |
| `-oj` | | Save JSON file |
| `-ocsv` | | Save CSV file |
| `--output-dir` | `--output-dir C:\subs` | Where to write output files |

---

## HTTP API Server

Start the server:
```
whisper-server.exe -m ggml-large-v3-turbo-q5_0.bin --port 8080 --gpu-device 0
```

Send audio:
```
curl -F file=@audio.wav http://localhost:8080/inference
```

Compatible with any OpenAI Whisper API client.

---

## Verify Vulkan Is Working

```
whisper-bench.exe -m ggml-large-v3-turbo-q5_0.bin -t 1 --gpu-device 0
```

The first output line should contain `GGML_VULKAN`. If the GPU isn't found it silently falls back to CPU.

---

## For Video Transcription Workflows

See [HOW_TO_TRANSCRIBE_VIDEO.md](HOW_TO_TRANSCRIBE_VIDEO.md) for:
- Batch processing entire folders of videos
- Subtitle generation (SRT / VTT)
- Language detection and translation
- PowerShell automation scripts
- Quality tips

## Rebuilding from Source

See [HOW_TO_BUILD.md](HOW_TO_BUILD.md).

---

## FFmpeg License

`ffmpeg.exe`, `ffprobe.exe`, and the bundled DLLs are GPL-licensed builds from [BtbN/FFmpeg-Builds](https://github.com/BtbN/FFmpeg-Builds). Source is available there. If you need LGPL-only FFmpeg, replace these files with a build from [gyan.dev](https://www.gyan.dev/ffmpeg/builds/).
