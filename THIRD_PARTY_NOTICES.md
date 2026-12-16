# Third-party notices

Bu dosya Fisli'nin uyarladığı ya da içinde dağıttığı üçüncü taraf çalışmaları ve lisanslarını listeler.

This file lists third-party work that Fisli adapts or redistributes, with the license of each.

## TapWisper

- Source: https://github.com/zeyadelosherey/tapwisper-desktop
- License: MIT, Copyright (c) 2025 TapWisper

Adapted from TapWisper (no files copied verbatim):

- Hotkey listening: a listen-only CGEvent tap, and the way the fn key is detected, follow TapWisper's `native/fn-monitor/main.swift` (`app/Sources/Fisli/HotkeyMonitor.swift`).
- Pasting: put the text on the pasteboard, send Cmd+V, then restore the previous pasteboard contents, as in TapWisper's `src/main/clipboard.ts` (`app/Sources/Fisli/Paster.swift`).
- The code-switching sample sentence given to Whisper as part of the prompt (`Config.codeSwitchSample` in `app/Sources/Fisli/Config.swift`; also used by the accuracy bench in `tr-en-bench/`).

```
MIT License

Copyright (c) 2025 TapWisper

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## whisper.cpp

- Source: https://github.com/ggml-org/whisper.cpp (tag v1.9.5)
- License: MIT, Copyright (c) 2023-2026 The ggml authors

`bin/whisper-server` is built from whisper.cpp with `scripts/build-whisper-server.sh` and is bundled into Fisli.app as `Contents/Resources/whisper-server`. Fisli runs it as a local process and talks to it over `127.0.0.1`.

```
MIT License

Copyright (c) 2023-2026 The ggml authors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

### Libraries vendored in whisper.cpp and compiled into whisper-server

These come with the whisper.cpp source tree at v1.9.5. The two MIT-licensed ones carry the same permission text as above, with their own copyright line:

- cpp-httplib 0.20.0 (`examples/server/httplib.h`): MIT, Copyright (c) 2025 Yuji Hirose. https://github.com/yhirose/cpp-httplib
- JSON for Modern C++ 3.11.2 (`examples/json.hpp`): MIT, Copyright (c) 2013-2022 Niels Lohmann. https://github.com/nlohmann/json
- miniaudio (`examples/miniaudio.h`): public domain or MIT No Attribution, David Reid. https://miniaud.io
- stb_vorbis (`examples/stb_vorbis.c`): public domain or MIT, Sean Barrett. https://github.com/nothings/stb

## Whisper model

Multilingual Whisper model weights (MIT, Copyright (c) 2022 OpenAI, https://github.com/openai/whisper) are available from https://huggingface.co/ggerganov/whisper.cpp in GGML format.

## transcribe.cpp

Fisli bundles the pinned transcribe.cpp 0.2.3 CTranscribe framework (https://github.com/handy-computer/transcribe.cpp/releases/tag/v0.2.3). It includes ggml and miniz. Their copyright notices and license texts are included with the framework in the application's Resources directory.

## Qwen3-ASR models

The optional Qwen3-ASR 0.6B and 1.7B model weights are from Qwen and licensed under Apache-2.0 (https://huggingface.co/Qwen/Qwen3-ASR-0.6B and https://huggingface.co/Qwen/Qwen3-ASR-1.7B). Fisli downloads pinned GGUF conversions from the handy-computer Hugging Face organization.
