# Third-party notices

Open Dictation uses the following third-party code and model artifacts. Parakeet weights download separately when the user requests a model. Builds bundle Whisper Tiny and Silero VAD; the app can download other Whisper models.

## FluidAudio

- Project: [FluidAudio](https://github.com/FluidInference/FluidAudio)
- Version: 0.15.6
- Publisher: FluidInference
- License: [Apache License 2.0](https://github.com/FluidInference/FluidAudio/blob/v0.15.6/LICENSE)

Open Dictation uses FluidAudio to load and run the Parakeet Core ML models.

## NVIDIA Parakeet TDT 0.6B v2

- Original model: [NVIDIA Parakeet TDT 0.6B v2](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v2)
- Creator: NVIDIA
- License: [Creative Commons Attribution 4.0 International](https://creativecommons.org/licenses/by/4.0/)
- Core ML conversion: [FluidInference/parakeet-tdt-0.6b-v2-coreml](https://huggingface.co/FluidInference/parakeet-tdt-0.6b-v2-coreml)
- Changes: FluidInference converted the original model for Core ML. Open Dictation downloads and uses that converted artifact without modifying its weights.

## NVIDIA Parakeet TDT 0.6B v3

- Original model: [NVIDIA Parakeet TDT 0.6B v3](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3)
- Creator: NVIDIA
- License: [Creative Commons Attribution 4.0 International](https://creativecommons.org/licenses/by/4.0/)
- Core ML conversion: [FluidInference/parakeet-tdt-0.6b-v3-coreml](https://huggingface.co/FluidInference/parakeet-tdt-0.6b-v3-coreml)
- Changes: FluidInference converted the original model for Core ML. Open Dictation downloads and uses that converted artifact without modifying its weights.

## whisper.cpp and Whisper

- Runtime: [whisper.cpp](https://github.com/ggml-org/whisper.cpp)
- Runtime copyright: Georgi Gerganov and whisper.cpp contributors
- Runtime license: [MIT License](https://github.com/ggml-org/whisper.cpp/blob/master/LICENSE)
- Original model and code: [OpenAI Whisper](https://github.com/openai/whisper)
- Original copyright: OpenAI
- Original license: [MIT License](https://github.com/openai/whisper/blob/main/LICENSE)
- Converted model artifacts: [ggerganov/whisper.cpp](https://huggingface.co/ggerganov/whisper.cpp)

Open Dictation uses the MIT-licensed whisper.cpp library and converted Whisper weights.

## Silero VAD

- Original model: [Silero VAD](https://github.com/snakers4/silero-vad)
- Version: 5.1.2
- Copyright: Copyright (c) 2020-present Silero Team
- License: [MIT License](https://github.com/snakers4/silero-vad/blob/v5.1.2/LICENSE)
- Converted model artifact: [ggml-org/whisper-vad](https://huggingface.co/ggml-org/whisper-vad)

Open Dictation bundles the converted Silero VAD model to detect speech before Whisper transcription.

## Sparkle

- Project: [Sparkle](https://github.com/sparkle-project/Sparkle)
- Version: 2.8.1
- Copyright: Copyright (c) 2006-2013 Andy Matuschak, 2009-2013 Elgato Systems GmbH, 2011-2014 Kornel Lesiński, 2015-2017 Mayur Pawashe, 2014 C.W. Betts, 2014 Petroules Corporation, 2014 Big Nerd Ranch
- License: [MIT License, with separate licenses for some components](https://github.com/sparkle-project/Sparkle/blob/2.8.1/LICENSE)

Open Dictation uses Sparkle to install updates.

## KeyboardShortcuts

- Project: [KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts)
- Version: 2.4.0
- Copyright: Copyright (c) Sindre Sorhus
- License: [MIT License](https://github.com/sindresorhus/KeyboardShortcuts/blob/2.4.0/license)

Open Dictation uses KeyboardShortcuts for the dictation shortcut.

## LaunchAtLogin-Modern

- Project: [LaunchAtLogin-Modern](https://github.com/sindresorhus/LaunchAtLogin-Modern)
- Version: 1.1.0
- Copyright: Copyright (c) Sindre Sorhus
- License: [MIT License](https://github.com/sindresorhus/LaunchAtLogin-Modern/blob/v1.1.0/license)

Open Dictation uses LaunchAtLogin-Modern for the Launch at Login setting.

## License texts

### MIT License

This text applies to whisper.cpp, Whisper, Silero VAD, Sparkle, KeyboardShortcuts, and LaunchAtLogin-Modern, each under its own copyright notice above.

> Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
>
> The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
>
> THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

### Sparkle components

Sparkle 2.8.1 includes code under these licenses:

```text
bspatch.c and bsdiff.c, from bsdiff 4.3 <http://www.daemonology.net/bsdiff/>:

Copyright 2003-2005 Colin Percival
All rights reserved

Redistribution and use in source and binary forms, with or without
modification, are permitted providing that the following conditions
are met:
1. Redistributions of source code must retain the above copyright
   notice, this list of conditions and the following disclaimer.
2. Redistributions in binary form must reproduce the above copyright
   notice, this list of conditions and the following disclaimer in the
   documentation and/or other materials provided with the distribution.

THIS SOFTWARE IS PROVIDED BY THE AUTHOR ``AS IS'' AND ANY EXPRESS OR
IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE
ARE DISCLAIMED.  IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR ANY
DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS
OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION)
HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT,
STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING
IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE
POSSIBILITY OF SUCH DAMAGE.

--

sais.c and sais.h, from sais-lite (2010/08/07) <https://sites.google.com/site/yuta256/sais>:

The sais-lite copyright is as follows:

Copyright (c) 2008-2010 Yuta Mori All Rights Reserved.

Permission is hereby granted, free of charge, to any person
obtaining a copy of this software and associated documentation
files (the "Software"), to deal in the Software without
restriction, including without limitation the rights to use,
copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the
Software is furnished to do so, subject to the following
conditions:

The above copyright notice and this permission notice shall be
included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES
OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT
HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR
OTHER DEALINGS IN THE SOFTWARE.

--

Portable C implementation of Ed25519, from https://github.com/orlp/ed25519

Copyright (c) 2015 Orson Peters <orsonpeters@gmail.com>

This software is provided 'as-is', without any express or implied warranty. In no event will the
authors be held liable for any damages arising from the use of this software.

Permission is granted to anyone to use this software for any purpose, including commercial
applications, and to alter it and redistribute it freely, subject to the following restrictions:

1. The origin of this software must not be misrepresented; you must not claim that you wrote the
   original software. If you use this software in a product, an acknowledgment in the product
   documentation would be appreciated but is not required.

2. Altered source versions must be plainly marked as such, and must not be misrepresented as
   being the original software.

3. This notice may not be removed or altered from any source distribution.

--

SUSignatureVerifier.m:

Copyright (c) 2011 Mark Hamlin.

All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted providing that the following conditions
are met:
1. Redistributions of source code must retain the above copyright
   notice, this list of conditions and the following disclaimer.
2. Redistributions in binary form must reproduce the above copyright
   notice, this list of conditions and the following disclaimer in the
   documentation and/or other materials provided with the distribution.

THIS SOFTWARE IS PROVIDED BY THE AUTHOR ``AS IS'' AND ANY EXPRESS OR
IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE
ARE DISCLAIMED.  IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR ANY
DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS
OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION)
HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT,
STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING
IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE
POSSIBILITY OF SUCH DAMAGE.
```
