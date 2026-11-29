# Characterization record

This document preserves observations made while implementing and validating
Slices 2–5 and focused experiments. It is not an API specification,
and it does not make future
design decisions. Approved decisions belong in `DECISIONS.md`; possible future
directions belong in `ROADMAP.md`; procedures for collecting new evidence
belong in `BENCHMARKING.md`.

The results below are measurements under particular conditions. They do not
turn the behavior of one machine, model, backend, or corpus into a portable
guarantee. A measurement should remain associated with its date, technical environment, model,
whisper.cpp version, tclwhisper revision, backend, language configuration, and
audio whenever those facts were preserved. Missing historical details are
identified instead of being reconstructed from the current machine.

Future characterizations, including NVIDIA RTX and Jetson Orin NX results,
should add comparable records rather than overwrite these observations.

## Evidence and provenance

The primary evidence for these records is:

- the original Slice 2 and Slice 3 reports and retained command output;
- the recorded changes that completed Slice 2 and Slice 3;
- the contemporaneous entries in `CHANGELOG.md` and the approved contracts in
  `DECISIONS.md`;
- the preserved upstream source identity and excerpts inspected during those
  sessions.

The measurements in this document are historical evidence recovered from
those sources. They were not reproduced during this documentation pass.
Temporary probe scripts and raw Valgrind logs were removed at the end of the
original slices, as their reports recorded.

### Shared environment

| Field | Preserved value |
|---|---|
| Local measurement date | 2026-09-27 MDT; the Slice 3 session concluded shortly after midnight on 2026-09-28 |
| Architecture / CPU model | Not preserved; the observed `hardware_concurrency` was 4, but that does not establish a CPU model or architecture |
| Model | local `ggml-tiny.bin`, 77,691,713 bytes; the Slice 3 probe confirmed it was multilingual |
| Model checksum | Not preserved |
| whisper.cpp | v1.9.4, commit `927cfce34f31707e17f2bff35c349632fb9e2c3a` |
| Backend | CPU; the characterized build reported no GPU and had `GGML_CUDA=OFF` |
| tclwhisper revisions | Historical Slice 2 and Slice 3 snapshots |
| PCM inputs | mono, 16 kHz, IEEE-754 float32 little-endian |

The model's origin beyond its local name and size, its checksum, the CPU model, RAM/VRAM, Tcl and compiler versions, and the precise
operating-system and scheduler state were not documented for these runs. Current-machine values must not be used to
fill those historical gaps.

## Slice 2 — minimal f32le transcription

### Binding behavior established

Slice 2 established a blocking `whisper::transcribe` operation and the
following PCM contract:

- mono;
- 16 kHz;
- IEEE-754 float32 little-endian;
- samples nominally normalized to `[-1,+1]`.

Empty PCM returned `""` before buffer allocation and without invoking
`whisper_full()`. This also prevented a zero-length call from accidentally
reusing upstream mel state from a prior inference.

For a successful inference, the binding appended upstream segment text in
segment order exactly as returned. It added no separator and performed no
trim. The observed non-empty results began with an upstream-provided space,
which the binding preserved.

The parameters began with
`whisper_full_default_params(WHISPER_SAMPLING_GREEDY)`. The effective values
recorded in the probe were:

```text
strategy=greedy
greedy.best_of=5
hardware_concurrency=4
n_threads=4
language=en
detect_language=false
translate=false
no_context=true
print_progress=true
print_realtime=false
print_timestamps=true
print_special=false
```

The binding changed only the presentation flags `print_progress` and
`print_timestamps` from true to false. Recognition parameters remained at
their upstream defaults. The upstream v1.9.4 source used
`min(4, hardware_concurrency)` for the default `n_threads`; the effective value
on this machine was 4.

### Corpus and measured results

The original comparison also used three local speech inputs. Their audio,
transcripts and per-input records are omitted. The sample below is identified
by its source in whisper.cpp v1.9.4 (`samples/jfk.wav`). This distribution
includes no copy of that recording. The exact historical conversion command
and input checksum were not documented.

The upstream JFK sample was converted outside the binding with ffmpeg 7.1.5
to 704,000 bytes of f32le PCM, exactly 11 seconds. All five runs produced identical text.

| Run | Time | RTF |
|---:|---:|---:|
| 1 | 6.271742 s | 0.570158 |
| 2 | 6.271971 s | 0.570179 |
| 3 | 6.240986 s | 0.567362 |
| 4 | 6.219292 s | 0.565390 |
| 5 | 6.256518 s | 0.568774 |

For runs 2–5, the recorded range was 6.219292–6.271971 s, average
6.247192 s, and median 6.248752 s. All five texts were identical.

### Short, silent, and longer input

- About 50 ms of silence returned `""`; upstream warned that its effective
  mel length was 40 ms and below 100 ms. This is an observed upstream path,
  not a public tclwhisper policy for short audio.
- 500 ms of silence returned ` [BLANK_AUDIO]` in 5.652939 s.
- 10 seconds of silence returned ` [BLANK_AUDIO]` in 5.661736 s.
- JFK repeated to 33 seconds was accepted and returned in 14.251368 s
  (RTF 0.43186).

The 0.5 s and 10 s silence cases had similar timings in this environment.
These observations do not establish a fixed processing cost per 30-second
window. See the duration-scaling procedure in `BENCHMARKING.md`.

### Memory and lifecycle evidence

For the 33-second repeated-JFK probe, the retained process measurements were:

| Point | VmRSS | VmHWM |
|---|---:|---:|
| Loaded context, before transcription | 117,252 KiB | 117,252 KiB |
| Immediately after transcription | 180,580 KiB | 182,360 KiB |
| After `whisper::free` | 25,384 KiB | 182,360 KiB |

The call-local PCM buffer was 2,112,000 bytes. `VmHWM` is the process peak and
therefore did not decrease after `free`. RSS retention or allocator behavior
is not, by itself, evidence of a leak.

The final short-PCM Valgrind lifecycle matrix covered `free`, `rename {}`, and
child-interpreter deletion. It reported zero definitely lost bytes, zero
indirectly lost bytes, and no invalid reads, writes, or frees. It did report
1,841,152 possibly lost bytes in 107 blocks and 565,655 still-reachable bytes;
the retained stack review attributed those records to ActiveTcl and found no
tclwhisper frames. A separate forced error after PCM-buffer allocation also
reported zero definite or indirect loss and no binding frames. Full inference
of a 2.5-second sample under Memcheck did not complete after more than eight
minutes and was aborted, so the completed lifecycle matrix exercised a 50 ms
buffer and upstream's short-input path. The evidence supports no definite or
indirect leak attributable to the binding and no invalid operation in the
completed probes; it is not a claim that RSS must return to its initial value.

## Slice 3 — per-call language selection

Slice 3 tested real inference with each of:

```text
-language es
-language en
-language auto
```

Omitting the option retained the Slice 2 default English behavior. Explicit
language and `auto` applied only to the current call. Automatic selection used
upstream's `params.language = "auto"` path with `detect_language=false`, so
upstream detected a language and then continued transcription.

### Real-inference matrix

In the historical CPU comparison, automatic detection added about 90–92%
over the correct explicit language on three short speech inputs. Forcing
the wrong language degraded one tested result. These observations apply
to that corpus and model under the shared environment above. The local
speech inputs, their contents and verbatim output records are not distributed
and the comparison is not independently reproducible from this tree.

### Extremely short input with language selection

Exact sample contents were not documented for this comparison.

For 20 samples (about 1.25 ms at 16 kHz):

| Mode | Result | Time |
|---|---|---:|
| `en` | `""` | 0.005295 s |
| `es` | `""` | 0.004314 s |
| `auto` | `whisper_full` failure, code `-3` | 0.003364 s |

For about 50 ms:

| Mode | Result | Time |
|---|---|---:|
| `en` | `""` | 0.004177 s |
| `es` | `""` | 0.003527 s |
| `auto` | `""`; detected `en` before the short-input return | 5.423767 s |

These are characterization results, not a promised public response for every
short input. They show that the upstream autodetection path can precede its
short-audio guard.

### UTF-8 and repeated runs

Valid UTF-8 was observed for characters that occurred naturally in the
Spanish outputs:

```text
ñ → c3 b1
á → c3 a1
é → c3 a9
ó → c3 b3
```

Neither `í` nor `ú` appeared naturally, so this corpus does not provide
coverage for them or for unobserved punctuation and scripts.

Three explicit-language runs and three auto runs on the same short input
each returned identical text within their respective conditions. Timing
varied between calls. Audio and exact outputs are not included.

### Full language name `spanish`

Upstream accepted `"spanish"` and resolved it to the same ID 3 / `es` language
as the short code. A focused binding test also accepted `-language spanish`,
but the retained script shows that its PCM contained 20 samples (80 bytes),
not zero bytes. Therefore the requested historical claim of a specifically
empty-PCM parser test cannot be verified. The retained evidence also does not
show a complete real-audio inference using the full name. Both the empty-PCM
focal check and real-audio inference were pending in that historical corpus;
both are now closed by the Slice 4 RTX evidence below. Neither follows from
the extremely short-PCM test.

## What these observations do not establish

- They do not define an API beyond the approved decisions in `DECISIONS.md`.
- They do not predict latency, accuracy, memory use, or optimal thread count
  on another host.
- They do not establish that short audio or silence will always yield the same
  tokens with another model or upstream version.
- They do not establish a fixed 30-second processing cost or a stepped
  30/60/90-second latency curve.
- They do not show that `auto` always has a 90–92% cost.
- They do not provide broad UTF-8, language, accent, or phraseology coverage.

## Evidence still needed

Further work includes language and accent coverage, representative inputs
with known rights, model comparisons, and Jetson Orin NX characterization.
Use `BENCHMARKING.md` to record inputs, settings, toolchain, hardware, effective
backend, execution order and run-level observations.

## Slice 4 — RTX per-call n_threads (2026-09-29 UTC)

This section complements the historical Slice 2/3 records above. It closes
those records' RTX and real-audio `spanish` evidence gaps under the conditions below.

### Host, artifacts and method

The CUDA environment used Fedora kernel `7.2.7-200.fc44.x86_64`, x86_64;
AMD EPYC 9474F guest with **4 online logical CPUs**, allowed CPUs `0-3`;
16,360,788 kB RAM. NVIDIA RTX 4000 Ada Generation, driver 615.71.09,
CUDA toolkit 13.4.92. The GPU reported 20,475 MiB total device memory
in the archived post-matrix snapshot. Runtime logs confirm `using CUDA0 backend` for every
matrix and regression process. Tcl 8.6.14,
tclwhisper package 0.1, GCC 16.2.1. GPU snapshot after the matrix: P0,
49 W / 130 W, no running GPU processes. CPU contention and power/frequency
were not continuously sampled; no affinity or power settings were changed.

The measured binding was the pre-Slice-4 snapshot plus the uncommitted
Slice 4 diff. The build helper already had a parallelism change, which was
preserved. The exact measured binding tree is not distributed here.
whisper.cpp v1.9.4 commit `927cfce34f31707e17f2bff35c349632fb9e2c3a`, using
its existing CUDA installation, without rebuilding upstream.

Model identity (SHA-256):

- `ggml-medium.bin`: `6c14d5adee5f86394037b4e4e8b59f1673b6cee10e3cf0b11bbdbee79c156208`

Matrix: `ggml-medium.bin`, a 210,652-byte mono 16 kHz f32le recording,
`-language es` and thread values
1, 2, 4, 6, 8 in that order. One fresh process/handle per value, five sequential
calls on that handle, no warmup discarded. Model initialization is separate;
PCM file read precedes timing; transcribe timing includes binding PCM copying.
All other parameters remain identical. Audio duration: 3.2914375 seconds. No prompt was supplied.
The recording is unavailable in this distribution.
`init_seconds` brackets only `whisper::init $model`, after reading PCM and
before reading the selected thread count or calling `whisper::transcribe`.
`whisper::init` uses `whisper_context_params`, not `whisper_full_params`;
`-n_threads` is applied only during transcription. The initialization times
are observations of separate processes, not evidence that thread count caused
a change in initialization speed.

The original logs record individual calls, the effective backend and measured
text. The table reproduces timings and aggregates at their recorded display
precision. The input, exact output text and logs are omitted, so reproducing
the exact workload from this source tree is not possible.

### Native API facts and inference

Direct source inspection, before editing, established:

- `include/whisper.h:490`: `whisper_full_params.n_threads` is `int`.
- `src/whisper.cpp:6038`: default is
  `std::min(4, (int32_t) std::thread::hardware_concurrency())`.
- `whisper_full` takes params by value and forwards them to
  `whisper_full_with_state`. Its mel calculation (6931), language detection
  (6948), encoder (7160), decoder (7286/7598), and decoder worker loops
  (7377/7627) use this call's `params.n_threads`. Graph helpers set backend
  thread counts (197–206); this is not a CUDA GPU-thread-count promise.
- No zero/negative auto sentinel or normalization exists along this path.
  Mel creates `std::vector<std::thread>(n_threads - 1)` (3265), with worker
  strides based on `n_threads` (3166/3211).

Inference from those facts: changing the local field suffices for per-call
control; nonpositive counts must not be treated as a safe upstream default
request. No CLI behavior was copied. Omission leaves the native default intact.

### Functional and lifecycle evidence

Strict build `make CFLAGS='-O2 -Wall -Wextra -Werror'` and corresponding
`make test` passed in the existing CUDA build directory. `make test` is only
the repository version/load smoke test. Separately, `tests/options.tcl MODEL`
passed 50 assertions: no options, each option alone, both orders, 1/2/4/8,
INT_MAX on empty PCM, unknown/missing/duplicate options, invalid language,
zero, negative, fractional, noninteger, empty and out-of-range counts.
Invalid counts also precede malformed PCM errors. On this host's Tcl 8.6.14,
`Tcl_GetWideIntFromObj(interp, obj, &value)` with a string object containing
`-18446744073709551615` returned `TCL_OK` and `value=1`. This is an observed
conversion, not a claim about every Tcl 8.6 version. The parser rejects a
minus sign before conversion, then checks a wide integer against `1..INT_MAX`
before casting to `int`. `tests/options.tcl` covers that exact negative value
with both empty and malformed PCM.

An external LD_PRELOAD observer forwarded real calls to libwhisper and logged
`n_threads` plus the live upstream default. Sequences on one real handle were
`1, omitted => 1,4` and `8,2,omitted => 8,2,4`; both option orders and
language-only also passed real inference. No observer was loaded for timings.

Review found only stack-local thread state, no change to `WhisperHandle`, no
new persistent allocation or retained Tcl reference, and all new errors before
PCM allocation. Existing PCM and language cleanup on success/inference failure
is unchanged. No full CUDA Memcheck session was run.

### RTX results

Seconds; RTF is transcription seconds divided by 3.2914375. Every first run
is retained in min/max/mean/median calculations.

| Threads | Init | Runs 1–5 (seconds) | Min | Max | Mean | Median | Median RTF |
|---:|---:|---|---:|---:|---:|---:|---:|
| 1 | 0.470039 | 0.199654, 0.113335, 0.111066, 0.112741, 0.111462 | 0.111066 | 0.199654 | 0.129652 | 0.112741 | 0.034253 |
| 2 | 0.398883 | 0.192168, 0.111732, 0.108590, 0.107797, 0.108046 | 0.107797 | 0.192168 | 0.125667 | 0.108590 | 0.032992 |
| 4 | 0.395404 | 0.192431, 0.109339, 0.107708, 0.108879, 0.107449 | 0.107449 | 0.192431 | 0.125161 | 0.108879 | 0.033079 |
| 6 | 0.392729 | 0.192627, 0.107393, 0.107835, 0.108347, 0.108006 | 0.107393 | 0.192627 | 0.124842 | 0.108006 | 0.032814 |
| 8 | 0.396190 | 0.189555, 0.108508, 0.108026, 0.107323, 0.107682 | 0.107323 | 0.189555 | 0.124219 | 0.108026 | 0.032820 |

All 25 outputs were identical, including the leading space. Per-run RTF
values and exact text were retained in the original logs.

One thread had the highest median. Medians for 2/4/6/8 are close; five ordered
runs on this short input do not establish an optimal count. Every first call
was substantially slower than subsequent calls. There is no evidence here
that more threads monotonically improve latency, especially with only four
guest CPUs exposed. This CUDA matrix does not establish behavior on hardware
with more useful CPU cores than requested threads, nor that 6 or 8 threads
are better than 2 or 4.

### Default-thread regression after the matrix

One fresh-process call per input, `medium`, explicit language, no `-n_threads`.
All three exact texts match the previous RTX medium logs. The input labels
identify the same three recordings across the historical CUDA comparisons.
The recordings and text are omitted.

| Input / language | Init (s) | Transcribe (s) | RTF |
|---|---:|---:|---: |
| audio1 / es | 0.397862 | 0.190764 | 0.057958 |
| audio2 / es | 0.395275 | 0.227037 | 0.041191 |
| audio3 / en | 0.395108 | 0.239494 | 0.033583 |

### Prior RTX evidence retained, not rerun

The archived pre-Slice-4 CUDA runs cover small, medium, large-v3-q5_0,
large-v3-turbo and large-v3 using the same three input labels with explicit
languages (`es`, `es`, `en`). Medium and large-v3-turbo were also run with
`auto`. These observations were not repeated for Slice 4. A five-call
`medium` check on the first input with `-language spanish` had identical text
across calls and a median of **0.109715 s**. The contemporary parser checks
also verified full-name acceptance with empty PCM.

The table gives the recorded median inference seconds from five calls per
model and input. Durations are in the column headings. These are descriptive
comparisons on those inputs and that CUDA environment. The speech and exact
outputs are unavailable here, so the table cannot establish relative accuracy
or be reproduced exactly from this tree.

| Model | audio1 / es (3.2914375 s) | audio2 / es (5.511875 s) | audio3 / en (7.1314375 s) |
|---|---:|---:|---:|
| small | 0.048408 | 0.06448 | 0.071638 |
| medium | 0.107787 | 0.142299 | 0.154676 |
| large-v3-q5_0 | 0.137883 | 0.179252 | 0.193322 |
| large-v3-turbo | 0.088674 | 0.105976 | 0.110043 |
| large-v3 | 0.181394 | 0.244277 | 0.263988 |

Prior median auto versus explicit seconds for audio1/2/3 were:

- medium: 0.149188/0.182826/0.195324 versus 0.107787/0.142299/0.154676;
- large-v3-turbo: 0.154461/0.171820/0.175843 versus
  0.088674/0.105976/0.110043.

Auto added about 40–41 ms for medium and 66 ms for turbo in those measurements.
This is a host/model/corpus observation, not a portable overhead rule, and
must not be conflated with the historical CPU 90–92% observation.

### Remaining uncertainty and Jetson follow-up

No optimal portable count is established. Reproduce the same 1/2/4/6/8 matrix
on Jetson with a single checksummed, shareable input and a fixed explicit
language. Treat it as a new workload unless the original input can be used. Record online CPUs, cpuset/affinity, `nvpmodel`, clocks/frequencies,
temperature, power, backend (CUDA or CPU-only), GPU configuration and competing
load. Counterbalance value order and use
more repetitions to distinguish small differences. Longer representative
inputs and a broader, authorized corpus remain useful for later
measurements; none constitutes approval of another API slice.

## Slice 5 — initial-prompt characterization (2026-09-29 UTC)

The native probe used whisper.cpp v1.9.4 on x86_64, AMD Phenom II X4 965,
four online logical CPUs, Fedora kernel `7.1.7-100.fc43.x86_64` and GCC
15.3.1. It used the CPU backend with `GGML_CPU=ON`, `GGML_CUDA=OFF`,
`GGML_OPENMP=ON` and `GGML_NATIVE=ON`. RAM and VRAM were not documented
for this probe. The model was `ggml-small.bin` (487,601,967 bytes,
SHA-256 `1be3a9b2063867b937e64e2ec7483364a79917e157fa98c5d94b5c1fffea987b`).
The five inputs used greedy defaults, Spanish, four threads, and a common
prompt for the treatment. The native probe loaded a fresh context for every
condition. A separate binding probe on the same CPU model reused a handle.
The CPU association is documented for these prompt probes. The Slice 2/3
environment above has no documented CPU model.

The controls reproduced their prior baselines. Some prompted outputs showed
vocabulary corrections. In the binding probe, an omitted prompt after a
prompted call, followed by an explicitly empty prompt, reproduced the
no-prompt baseline for one input. A separate pair compared `auto` with and
without a prompt and detected the same language on that input. This does not
establish general recognition gains or general invariance of detection.
The original inputs, prompt, transcripts and detailed per-condition results
are outside this distribution. Each input/condition had a single observation.
The [recovered procedure](experiments/initial_prompt/README.md) uses inputs
supplied by the caller and retains the distinction between context lifetimes.

Historical Memcheck on the prompt parser and short input failure path found
no invalid operations or definite/indirect losses. Full inference with
ordinary speech was not run under Memcheck for Slice 5. The separate Slice 2
attempt reported above was aborted. Longer audio with a domain term in a later
window and broader interactions with `auto` remain open.
