# How to Transcribe Video with Whisper

Step-by-step guide for extracting text, subtitles, and timestamps from video files using `whisper-cli.exe` and the bundled `ffmpeg.exe`. All commands assume you are in the `output\` folder (where the `.exe` files live) or have added it to your `PATH`.

---

## Step 0 — Download a Model

Whisper models live at `https://huggingface.co/ggerganov/whisper.cpp/tree/main`

| Model | File size | Recommended for |
|---|---|---|
| `ggml-tiny.bin` | 75 MB | Quick tests, real-time on weak hardware |
| `ggml-base.bin` | 142 MB | Fast drafts |
| `ggml-small.bin` | 466 MB | Good balance on short clips |
| `ggml-large-v3-turbo-q5_0.bin` | 574 MB | **Best overall** — high accuracy, reasonable speed |
| `ggml-large-v3.bin` | 3.1 GB | Maximum accuracy, slow |

Download once and point every command at the same file.

---

## Step 1 — Extract Audio from the Video

Whisper reads audio, not video. Use `ffmpeg.exe` (bundled) to extract a 16 kHz mono WAV — the format whisper expects.

```powershell
.\ffmpeg.exe -i "C:\Videos\myvideo.mp4" -ar 16000 -ac 1 "audio.wav"
```

| Flag | Meaning |
|---|---|
| `-i "file"` | Input video (any format ffmpeg supports: mp4, mkv, avi, mov, webm, …) |
| `-ar 16000` | Resample to 16 000 Hz (whisper's native rate) |
| `-ac 1` | Mono channel |

---

## Step 2 — Run Whisper

### Basic transcription (prints to console)
```powershell
.\whisper-cli.exe -m ggml-large-v3-turbo-q5_0.bin -f audio.wav
```

### With GPU acceleration (AMD Radeon 780M)
```powershell
.\whisper-cli.exe -m ggml-large-v3-turbo-q5_0.bin -f audio.wav --gpu-device 0
```
`--gpu-device 0` selects the first Vulkan device. If you have only the iGPU it will always be `0`.

---

## Output Formats

Add one or more output flags to get files written alongside the input:

| Flag | Output file | Use case |
|---|---|---|
| `-otxt` | `audio.wav.txt` | Plain transcript |
| `-osrt` | `audio.wav.srt` | Subtitles for VLC, DaVinci Resolve, Premiere |
| `-ovtt` | `audio.wav.vtt` | WebVTT for browsers / HTML5 video |
| `-oj` | `audio.wav.json` | Full JSON with tokens and timestamps |
| `-ocsv` | `audio.wav.csv` | Spreadsheet-friendly timestamps |
| `-olrc` | `audio.wav.lrc` | LRC lyrics format |

### Example — generate SRT + plain text
```powershell
.\whisper-cli.exe -m ggml-large-v3-turbo-q5_0.bin -f audio.wav -osrt -otxt --gpu-device 0
```

### Write output files to a specific folder
```powershell
.\whisper-cli.exe -m ggml-large-v3-turbo-q5_0.bin -f audio.wav -osrt --output-dir "C:\Subtitles"
```

---

## Language Options

### Auto-detect the spoken language (default)
```powershell
.\whisper-cli.exe -m ggml-large-v3-turbo-q5_0.bin -f audio.wav -l auto
```

### Specify a language (faster + more accurate when you know it)
```powershell
.\whisper-cli.exe -m ggml-large-v3-turbo-q5_0.bin -f audio.wav -l fr    # French
.\whisper-cli.exe -m ggml-large-v3-turbo-q5_0.bin -f audio.wav -l en    # English
.\whisper-cli.exe -m ggml-large-v3-turbo-q5_0.bin -f audio.wav -l de    # German
.\whisper-cli.exe -m ggml-large-v3-turbo-q5_0.bin -f audio.wav -l ja    # Japanese
```

### Translate any language to English
```powershell
.\whisper-cli.exe -m ggml-large-v3-turbo-q5_0.bin -f audio.wav -l fr --translate
```

---

## One-Liner: Video → SRT (No Intermediate File)

Pipe ffmpeg's output directly into whisper via stdin:

**PowerShell:**
```powershell
.\ffmpeg.exe -i "video.mp4" -ar 16000 -ac 1 -f wav pipe:1 |
    .\whisper-cli.exe -m ggml-large-v3-turbo-q5_0.bin -f - -osrt --output-dir "." --gpu-device 0
```

> Note: `-f -` tells whisper to read from stdin. The output SRT will be named `-.srt` — rename it afterwards.

---

## Batch Processing a Folder of Videos

### PowerShell script — transcribe every `.mp4` in a folder

```powershell
# Set these paths
$VideoDir  = "C:\Videos"
$OutputDir = "C:\Subtitles"
$WhisperDir = "C:\code\whisper-vulkan\output"
$Model     = "$WhisperDir\ggml-large-v3-turbo-q5_0.bin"

New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null

Get-ChildItem -Path $VideoDir -Include "*.mp4","*.mkv","*.avi","*.mov" -Recurse | ForEach-Object {
    $video = $_.FullName
    $stem  = $_.BaseName
    $wav   = "$env:TEMP\$stem.wav"

    Write-Host "Processing: $($_.Name)"

    # Extract audio
    & "$WhisperDir\ffmpeg.exe" -y -i $video -ar 16000 -ac 1 $wav 2>$null

    # Transcribe
    & "$WhisperDir\whisper-cli.exe" `
        -m $Model `
        -f $wav `
        -osrt -otxt `
        --output-dir $OutputDir `
        --gpu-device 0 `
        -l auto

    # Rename outputs to match video name
    $srt = "$OutputDir\$(Split-Path $wav -Leaf).srt"
    $txt = "$OutputDir\$(Split-Path $wav -Leaf).txt"
    if (Test-Path $srt) { Move-Item $srt "$OutputDir\$stem.srt" -Force }
    if (Test-Path $txt) { Move-Item $txt "$OutputDir\$stem.txt" -Force }

    Remove-Item $wav -ErrorAction SilentlyContinue
}

Write-Host "Done. Subtitles in $OutputDir"
```

---

## Long Video Tips

Whisper processes audio in 30-second chunks internally. For very long files (> 1 hour) the default context can accumulate drift. Use `--split-on-word` and limit chunk size:

```powershell
.\whisper-cli.exe -m ggml-large-v3-turbo-q5_0.bin -f audio.wav `
    --split-on-word --max-len 1 -osrt --gpu-device 0
```

Or split the audio first:
```powershell
# Split into 10-minute segments
.\ffmpeg.exe -i "long_video.mp4" -ar 16000 -ac 1 -f segment `
    -segment_time 600 -reset_timestamps 1 "chunk_%03d.wav"
```
Then transcribe each chunk and concatenate the SRT files.

---

## Checking Audio Quality Before Transcription

Use `ffprobe.exe` to inspect the audio track of a video:

```powershell
.\ffprobe.exe -v quiet -print_format json -show_streams "video.mp4" |
    Select-String "sample_rate","channels","codec_name"
```

If the video has no audio track, whisper will produce an empty transcript.

---

## Performance Reference (Radeon 780M)

| Model | File length | Approx. time (GPU) | Approx. time (CPU) |
|---|---|---|---|
| `ggml-large-v3-turbo-q5_0` | 5 min | ~30 s | ~3 min |
| `ggml-large-v3-turbo-q5_0` | 60 min | ~6 min | ~35 min |
| `ggml-small` | 5 min | ~10 s | ~45 s |

Times are approximate and depend on audio complexity and system load.

---

## Troubleshooting

**Whisper produces garbled output or wrong language**
Add `-l <code>` to force the correct language. Auto-detect sometimes fails on short clips or heavy accents.

**`vulkan-1.dll` not found / GPU not used**
Install or update your AMD GPU driver. Without the driver's Vulkan runtime, whisper falls back to CPU silently — check the first line of output for `GGML_VULKAN`.

**FFmpeg DLL error when running `ffmpeg.exe`**
Keep all `.dll` files (avcodec-62.dll, avformat-62.dll, etc.) in the same folder as `ffmpeg.exe`. Do not move `ffmpeg.exe` to a different location without the DLLs.

**Empty or very short transcript**
The audio may be silent, too quiet, or in an unsupported codec. Run `ffprobe.exe -i video.mp4` to verify there is an audio stream. Re-encode with `ffmpeg.exe -i video.mp4 -ar 16000 -ac 1 -acodec pcm_s16le audio.wav`.

**Timestamps drift on long videos**
Split the video into segments (see "Long Video Tips" above) or use `--max-context 0` to disable cross-chunk context.

**Out of GPU memory**
Use a smaller model (`ggml-small.bin` or `ggml-base.bin`) or omit `--gpu-device 0` to run on CPU.
