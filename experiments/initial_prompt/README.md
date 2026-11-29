# Initial prompt characterization procedure

The standalone C++ harness compares one supplied contextual prompt against an
unprompted control directly through whisper.cpp. Use a multilingual model and
authorized mono 16 kHz f32le audio in Spanish. Supply the exact nonempty prompt
and one or more PCM paths. This procedure retains the original explicit
`spanish` setting and four inference threads.

Each file is decoded once from raw mono 16 kHz IEEE-754 f32le into aligned
floats. Both conditions use that same sample vector. For each file, the
harness runs a no-prompt control followed by one prompted call, with a fresh
context for each condition. The no-prompt control uses `initial_prompt=nullptr`.
The prompted condition differs only in the `initial_prompt` pointer.

Both conditions start from `whisper_full_default_params(WHISPER_SAMPLING_GREEDY)`
and retain recognition defaults, including `no_context=true`,
`carry_initial_prompt=false`, `detect_language=false`, `translate=false`, and
`greedy.best_of=5`. The language and thread count are set as specified above.
The four `print_*` flags are false, as in the current binding. Context creation
uses the unchanged upstream defaults, as does `whisper::init`.

Timing brackets only `whisper_full()`. It excludes model initialization, file
reading, f32le decoding and final segment concatenation. Initialization is
recorded separately. Text concatenates upstream segments without trimming or
added separators. There is one run per condition and file, no discarded warmup,
and no performance or repeatability claim.

## Source inspection

Upstream: whisper.cpp v1.9.4, commit
`927cfce34f31707e17f2bff35c349632fb9e2c3a`; source working tree was clean.

- `include/whisper.h:527`: `initial_prompt` is a `const char *` field in
  `whisper_full_params`; the caller assigns a pointer to its prompt text.
- `src/whisper.cpp:6044,6066–6069`: defaults are `no_context=true`,
  `initial_prompt=nullptr`, `carry_initial_prompt=false`, `prompt_tokens=nullptr`
  and `prompt_n_tokens=0`.
- `src/whisper.cpp:7040–7083`: `no_context` clears prior static and dynamic
  token history before preparing the supplied prompt. It therefore does not
  disable a newly supplied `initial_prompt`. Explicit `prompt_tokens`, when
  supplied, take precedence over tokenizing `initial_prompt`.
- With carry disabled, the tokenized prompt is prepended to dynamic history.
  With carry enabled, upstream puts it in static history to prepend to each
  decode window. The dynamic history can evolve within one call even with
  `no_context=true`; that flag clears history at call entry.
- `src/whisper.cpp:7230–7249`: prompt history is bounded by the context budget
  and used only when the current decoding temperature is below 0.5. A prompt
  does not force exact output vocabulary.
- `whisper_full()` receives the parameter struct by value and forwards it to
  `whisper_full_with_state()`. Copying the struct does not copy the string.
  The inspected path reads the string while tokenizing and retains token
  values for decoding, not ownership of the caller's text. This harness keeps
  the prompt in argument storage, valid throughout the complete blocking call.

`whisper-cli` was absent from PATH and the local build/install tree; the build
has `WHISPER_BUILD_EXAMPLES=OFF`. The CLI supports `--prompt` but uses the
example audio decoding path and overrides additional inference defaults. A
direct harness avoids converting the supplied headerless PCM or inheriting
CLI-specific defaults. Upstream was not rebuilt.

## Running the native comparison

Build from this source directory. Choose the directory containing the
installed whisper.cpp shared libraries as `WHISPER_LIBDIR`. Use a fresh output
directory outside the source tree.

```sh
WHISPER_INSTALL=/path/to/whisper-install-v1.9.4
WHISPER_LIBDIR="$WHISPER_INSTALL/lib64"
OUTPUT_DIR=$(mktemp -d)

g++ -std=c++17 -O2 -Wall -Wextra -Werror \
  -I"$WHISPER_INSTALL/include" initial_prompt.cpp \
  -L"$WHISPER_LIBDIR" -Wl,-rpath-link,"$WHISPER_LIBDIR" \
  -Wl,--disable-new-dtags,-rpath,"$WHISPER_LIBDIR" \
  -lwhisper -o "$OUTPUT_DIR/initial_prompt"

"$OUTPUT_DIR/initial_prompt" /path/to/model.bin "$OUTPUT_DIR" \
  'guitarra, melodía' /path/to/audio.f32
```

The harness writes `results.jsonl` and `upstream.log`. Logs can contain
paths, prompts, backend diagnostics and text. Keep them outside the source
tree and review them before sharing. Record input and model checksums,
parameter values and the effective backend with results. One pair per input,
with the control first, cannot establish a general accuracy gain or isolate
order effects. Assess speech against an authorized reference, keeping the
spoken reference, recognized text and timing distinct. The sample prompt is
illustrative and implies no expected result.

## Running the Tcl checks

From the project root, set `TCLLIBPATH` to the configured build directory
or to the parent Tcl library directory of an installation.

```sh
TCLLIBPATH=/path/to/build tclsh tests/initial_prompt.tcl \
  /path/to/model.bin /path/to/audio.f32 'guitarra, melodía'
```

This script uses one handle. It records the baseline, a prompted call, a
second omitted-prompt call, and an empty-prompt call. It checks equality of
the three unprompted outputs on the supplied input. This is a probe for a
controlled setup with repeatable inference on the same input. It does not
expect a particular transcript or require the prompt to change recognition.
Tcl timing covers the complete blocking call, including the binding's PCM
conversion and concatenation. The native harness instead times whisper_full
directly and creates a new context for every condition.

Optional modes retain the existing focused checks:

- `--short-error` uses the first 20 samples to check a whisper.cpp v1.9.4
  autodetection failure with a nonempty prompt and the binding error code.
  Supply at least 80 bytes of PCM.
- `--auto` records the unprompted and prompted results with autodetection
  enabled on the same handle.
- `--compat` exercises the four pre-prompt call forms on a single handle.
  It records their outputs without prescribing a transcript.

Silence can exercise the smoke and failure paths with the pinned version.
For recognition characterization, use representative speech with known
rights and a suitable prompt. This tree contains no corpus or result files.
See [CHARACTERIZATION.md](../../CHARACTERIZATION.md) for historical scope.
