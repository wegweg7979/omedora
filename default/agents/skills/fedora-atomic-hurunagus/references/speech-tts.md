# Desktop speech (TTS) on hurunagus: what exists, what to try, what to ship

Asked for "the best, most natural voice I can use on hurunagus", the answer is a
short list, because Fedora's packaging is much thinner than the TTS ecosystem.
Decide in this order: does the user need it **offline** (image, no key, works in
a page at 2 a.m.) or is **network acceptable** (a page read over the internet is
fine)? Only then pick an engine.

## What Fedora actually packages (check, do not assume)

| name in repos | what it really is | usable? |
|---|---|---|
| `espeak-ng` | formant synth — the current `spd-say` voice | installed, robotic |
| `flite`, `festival` | dated | worse than espeak |
| `piper` | **the libratbag gaming-mouse configurator, NOT TTS** | never |
| `onnxruntime`, `python3-onnxruntime` | inference runtime (1.26 on F45) | the enabling piece for Kokoro |
| speech-dispatcher modules | `espeak-ng`, `festival`, `flite`, `llia_phon`, `mary`, `swift`, `cicero`, `mimic3` (conf only; no mimic package) | everything natural is missing |

`piper-tts` and `kokoro` are **not** in Fedora or any COPR `repoquery` reaches
(`copr` search for them returns only PyPI-mirror noise). RHVoice has third-party
COPRs only (`destructatron/rhvoice`, `cuintle/RHVoice`, `lostmemorys/RHVoice`).
So a natural voice means: static binary from GitHub, or a pip/uv package, plus a
speech-dispatcher module — never a plain `dnf install`.

## Offline candidates, measured on this hardware (Iris Xe + CPU)

| engine | voice | size | RTF | verdict |
|---|---|---|---|---|
| Kokoro-82M (`kokoro-onnx`, fp16) | `af_heart`, `af_bella`, `am_onyx`, `bf_emma` | 163 MB onnx + 28 MB voices | ~0.22 | best offline prosody |
| Piper high | `en_US-lessac-high`, `en_US-ryan-high` | 26 MB binary + 63–120 MB/voice | 0.215 | close, flatter on long clauses |
| espeak-ng | `en` | installed | instant | the current sound; robotic |

Easiest reproducible Pi**p**er run (no install, nothing added to the image):

```bash
cd <scratch>/tts && curl -sL -o piper.tgz \
  https://github.com/rhasspy/piper/releases/download/2023.11.14-2/piper_linux_x86_64.tar.gz
tar xzf piper.tgz
curl -sL -O https://huggingface.co/rhasspy/piper-voices/resolve/main/en/en_US/lessac/high/en_US-lessac-high.onnx{,.json}
echo "text" | ./piper/piper -m en_US-lessac-high.onnx -f out.wav
```

Kokoro (uv gives a throwaway python 3.12 env with an onnxruntime wheel; the
system python is too new for wheels):

```bash
uv run --python 3.12 --with kokoro-onnx --with soundfile python synth.py
# models: github.com/thewh1teagle/kokoro-onnx releases/model-files-v1.1
#   kokoro-v1.0.fp16.onnx (163 MB) + voices-v1.0.bin (28 MB)
# kokoro = Kokoro(model, voices); samples, sr = kokoro.create(text, voice="af_heart", speed=1.0, lang="en-us")
```

Ignore `Could not find a CPU kernel … constant fold Reciprocal` — fp16 folding
notice, not an error.

## The tier above offline: network voices

`uv run --with edge-tts edge-tts --voice <v> --text "…" --write-media out.mp3`
needs no key and gives Microsoft's Azure neural voices — `en-US-AvaMultilingualNeural`,
`en-US-AndrewMultilingualNeural`, `en-GB-SoniaNeural` — noticeably above any local
model this hardware can run. Above that only paid APIs sit (ElevenLabs, OpenAI
`gpt-4o-mini-tts`). Do not propose XTTS-v2 / Chatterbox / F5 / StyleTTS2 for this
box: 1–4 GB models at several times slower than realtime on an iGPU are worse for
a pager than the Azure voices.

**He picked `en-GB-SoniaNeural`** after hearing the offline pair — that is the
voice to wire in; do not re-litigate Kokoro/Piper unless he asks. edge-tts 7.x
**dropped stdin**: `-t TEXT` (or `-f FILE`) is mandatory, and a `printf … | edge-tts`
pipeline exits 2 with `one of the arguments -t/--text -f/--file is required`.
`--write-media` sends it to a file instead of stdout, which is what you want when
caching a line to disk.

## How to pick — with the user, not for him

Voice quality is a taste call; adjectives are worthless. Render the **same
sentence** through every candidate (use a real line he would hear, e.g. a
`fleetmsg` page), deliver them as media, and let him judge. Do not narrow to one
"best" and argue for it. Keep each sample 5–10 s.

Deliver them from a non-pruned path — `~/.hermes/audio_cache/tts-samples/` —
because `<scratch>` is pruned after a day idle.

## Wiring a voice into speech-dispatcher (measured)

**Integration point is speech-dispatcher**, not the app: one `sd_generic` module
makes `spd-say`, `fleetmsg send -u` and Orca inherit the voice with no change to
any of them. Two files at user level are enough to try it on a bootc box — no
root, nothing baked, instantly revertable:

- `~/.config/speech-dispatcher/speechd.conf` **replaces**
  `/etc/speech-dispatcher/speechd.conf` for anything started in the session, so
  it has to carry the packaged keys it still needs — `LogLevel`, `LogDir
  "default"`, `Include "clients/*.conf"` — and then name **every** module:
  `AddModule "edge" "sd_generic" "edge-tts.conf"`, `AddModule "espeak-ng"
  "sd_espeak-ng" "espeak-ng.conf"` (the offline fallback), `DefaultModule
  "edge"`, `DefaultVoiceType "FEMALE1"`. Copy `/etc/speech-dispatcher/speechd.conf`
  first rather than writing from memory: dropping an `Include` silently loses
  client settings. Do **not** copy its `SymbolsPreprocFile` lines — those names
  resolve relative to the config directory, so in a user-level copy they only
  produce `Failed to open file …/locale/…` noise on every start.
- `~/.config/speech-dispatcher/modules/edge-tts.conf` — the synth line that
  works, and the only shape that does:

```
Debug 0
GenericExecuteSynth "d=$(mktemp -d) && <abs path>/edge-tts -t '$DATA' --voice '$VOICE' --write-media \"$d/a.mp3\" --no-progress 2>/dev/null && ffmpeg -loglevel quiet -y -i \"$d/a.mp3\" -ac 1 -ar 24000 \"$d/a.wav\" && $PLAY_COMMAND \"$d/a.wav\"; rm -rf \"$d\""
GenericCmdDependency "<abs path>/edge-tts"
DefaultVoice "en-GB-SoniaNeural"
AddVoice "en" "FEMALE1" "en-GB-SoniaNeural"
```

  `$DATA`, `$VOICE` and `$PLAY_COMMAND` are real substitutions — prove any doubt
  with `strings /usr/lib64/speech-dispatcher-modules/sd_generic | grep -E "DATA|VOICE|PLAY_COMMAND"`.
  Under the pulse backend `$PLAY_COMMAND` expands to `paplay -n
  speech-dispatcher-generic`.

  **`DefaultVoice` is not optional.** A client that names no voice (`spd-say -o
  edge "text"`, and therefore `fleetmsg send -u`) sends the literal sentinel
  `no_voice`; `sd_generic` substitutes it verbatim, edge-tts exits 1 on an
  unknown voice, and the run is **silent with no error** in speech-dispatcher's
  log. `AddVoice` lines only cover clients that *ask* for a voice; `DefaultVoice`
  covers the rest.

  **Play a file, not a stream.** edge-tts emits MP3, so an ffmpeg stage is
  mandatory, and its WAV must land on disk before `$PLAY_COMMAND` runs it:
  handing `paplay` a WAV over a pipe yields silence (unknown data length),
  which is indistinguishable from a broken module. `-ar 24000` matches the
  source so nothing is resampled twice.

  **Omit the `GenericPunct*` keys entirely** rather than setting them to `""`:
  the config parser rejects an empty argument with `Missing argument to option
  'GenericPunctNone'` (and one line per level), filling the module log with
  errors that look fatal and are not.

### Verifying it without an audio device

An agent shell starts out with no PulseAudio/PipeWire link into the user's
session, so speech-dispatcher there answers `Opening sound device failed. Reason:
server audio is not supported` and `spd-say` blocks. That error says nothing
about the config — and the shell can be given the link, which turns this from a
blocked check into a real one:

```bash
export XDG_RUNTIME_DIR=/run/user/<uid> PULSE_SERVER=unix:/run/user/<uid>/pulse/native
pactl info | head -3        # proves the socket is reachable before blaming sd
```

With that exported, `spd-say -o edge -w "…"` genuinely plays in his session, and
the spoken line doubles as the audible test he would otherwise have to run.
Verify the two halves that are checkable without it first:

```bash
# 1. the synth chain, exactly as the module runs it (silent, writes a file)
edge-tts -t "pipeline check" --voice en-GB-SoniaNeural --no-progress 2>/dev/null \
  | ffmpeg -loglevel quiet -i pipe:0 -f wav -ac 1 -ar 24000 pipe:1 > chain.wav
ffprobe -v error -show_entries stream=sample_rate -show_entries format=duration \
  -of default=nw=1 chain.wav

# 2. that the module loads at all, in speech-dispatcher's own words
timeout 25 speech-dispatcher -d -l 5 -D -C ~/.config/speech-dispatcher
grep -E "Module name=edge|Module edge loaded" "${TMPDIR:-/tmp}/speechd-debug/speech-dispatcher.log"
```

`-D` writes the debug tree to `$TMPDIR/speechd-debug` when TMPDIR is exported —
look there, not in `/tmp`. Then hand the audible step to the user: `spd-say -o
edge "…"` from **his** session. Never report "the voice works" from a module
load: loading and speaking are different facts.

**The decisive diagnostic is `Debug 1` in the module file.** It makes the module
write the exact shell string it ran, with `$DATA`/`$VOICE`/`$PLAY_COMMAND`
already substituted, to `<log dir>/<module>.log`:

```
child: synth command = |set -o pipefail ; d=$(mktemp -d) && … --voice 'no_voice' …|
subchild terminated -: exit?:1 status:0 …
```

A wrong `$VOICE`, a quoting bug or a non-zero subchild is visible in one line —
read it before theorising about audio backends. Turn it back to `Debug 0` after.

### Never touch the user's speech-dispatcher from an agent shell

Killing it "to reload config" is what breaks his speech: the socket at
`/run/user/<uid>/speech-dispatcher/speechd.sock` survives the process, every
later `spd-say` reports `Speech Dispatcher already running`, connects to nothing
and is **silently mute** — including `fleetmsg send -u`. And an instance started
from the agent shell carries no audio, so any client that connects to it is mute
too. Rules: change config only between utterances (a fresh instance reads it at
module load); if a restart is truly needed, find the holder with `fuser
/run/user/<uid>/speech-dispatcher/speechd.sock`, kill that **PID** (never
`pkill -f speech-dispatcher`, which matches your own command line and kills your
shell), and let the user's next call autospawn it.

## Reading pages and lessons aloud (the command that ships)

`omarchy read <url|file|->` — `bin/omarchy-read` in the omedora fork, group
`audio`, bound to `SUPER + SHIFT + R` — is the user-facing wrapper around the same
voice, because "read this page to me" is the request behind picking a voice. What
the implementation encodes:

- **Extraction**: `html2text --body-width=0`, then strip the markdown html2text
  itself emits (`## `, list bullets, backticks) or the voice reads punctuation.
  Strip asterisks but NOT underscores — `_` lives inside real tokens (`.local`,
  `en_GB`).
- **Chunk, never request the whole page.** edge-tts synthesises at roughly half
  real time over the network (3m45 measured for 8m20 of audio), so one big request
  is minutes of silence before the first word. Split on sentence boundaries at
  ~420 chars and play each chunk as it lands: ~5 s to first audio, after which
  synthesis stays ahead of playback.
- **Player**: `paplay` at tempo 1.0 (no UI, blocks per chunk); `mpv --speed=` only
  when a speed was asked for — paplay cannot change tempo.
- **Silent flags**: `--out <mp3>` synthesises without playing, `--text-only` prints
  exactly what will be spoken, `--no-play` synthesises every chunk for a timing
  check. Use those rather than firing audio at his speakers.
- A per-user `~/.local/bin/say-page` with the same body is the pre-image version;
  the fork's `omarchy read` is what reaches every box.

**Narrated lessons.** `lessons-render.py` embeds the narration in the page as a
data-URI `<audio controls preload='none'>`, so the lesson is self-contained and the
audio rides the fleetmsg payload the page already uses. Numbers: ~4 MB per
8-minute lesson (base64 costs a third) against fleetmsg's 12 MiB cap; `--no-audio`
stays for a text-only render. Choose the reader by *trying* candidates — `say-page`,
then `omarchy read` — because a box can carry an omedora too old to know `read`:
installed is not the same fact as "has the subcommand".

## Shipping it into the image (what actually got built)

- **No rpm layering.** edge-tts has no Fedora package, so it is vendored in a venv
  at `/usr/lib/hurunagus/edge-tts` during the base phase (`python3 -m venv` +
  `pip install edge-tts`) with a two-line `/usr/bin/edge-tts` wrapper in
  `system_files/usr/bin`. Never pip-install into `/usr/lib/python3/...` — the next
  python bump strands it.
- **Do not add an offline fallback.** He was offered `timeout 6 edge-tts … ||
  espeak-ng …` and chose to accept the current behaviour instead: offline means
  silence until it can speak properly. The shipped module is the plain chain
  (edge-tts → ffmpeg → `$PLAY_COMMAND`), with no timeout and no espeak-ng branch —
  rewriting it to "robustly" fall back undoes a decision he made.
- **speech-dispatcher has no drop-in directory for modules**, so the module file
  itself is package-owned by `omedora-settings` (`%config(noreplace)` at
  `/etc/speech-dispatcher/modules/edge-tts.conf`, a new unowned path), and the
  `AddModule "edge" "sd_generic" "edge-tts.conf"` / `DefaultModule "edge"`
  registration is what the image bakes — because `speechd.conf` belongs to the
  speech-dispatcher package and omedora's own rule is that its packages never
  scriptlet-touch an `/etc` file another package owns. The image greps for both
  lines after the sed so a miss fails the build instead of shipping a silent
  default. Module config in the RPM also means the socket-level fix reaches boxes
  through the COPR, not only through a rebase.
- `python3-html2text` has to be named on the image's package lines
  (`omarchy-base.packages` and the lean host list) once `omarchy read` depends on
  it — a dependency of the desktop runtime today is not a guarantee tomorrow.
- An image build is still his call: say what it costs, then wait.

## Pitfalls

- **Piper 2023.11.14 cannot load voices with multi-codepoint phonemes** — any
  `*-medium` voice may abort with `"aɪ" is not a single codepoint (phonemes must
  be one codepoint)`. Use `*-high` voices with that binary, or `piper1-gpl` for
  the newer voice set.
- **Do not answer the question with a package name only.** "Install `piper`" is
  wrong twice over on Fedora (wrong package, wrong assertion about quality).
- **`spd-say` run from an agent shell hangs instead of failing** — wrap every
  agent-side call in `timeout`, and export `PULSE_SERVER` (see above) when you
  actually want audio; without a device it blocks, which reads like a broken
  module config.
- **"Silent" is the default failure mode of this stack**, never an error: a
  wrong `$VOICE` (`no_voice`), a streamed WAV into `paplay`, or a module whose
  `GenericCmdDependency` path is wrong all produce quiet. Bisect by halves — run
  the module's own synth command by hand, then read `Debug 1`'s logged command —
  instead of re-reading the config.
- **Diagnose before swapping engines.** A direct-play file that sounds great
  (`edge-tts … --write-media x.mp3 && mpv --no-video x.mp3`) plus silence through
  `spd-say` means the module wiring is wrong, not the voice. Give the user both
  commands so the two facts are separated in one reply.
- **A `sd_generic` module that "works" in one host/client does not prove it** —
  sd's user-mode module binary is `/usr/lib64/speech-dispatcher-modules/sd_generic`
  regardless, but the audio method is per-session: module-load evidence and
  playback evidence are separate checks (see above).
- **Two build scripts, one image line each.** `Containerfile` runs
  `build_files/build.sh`; `Containerfile.lean` runs `build_files/lean/build.sh`.
  A build-time step added to the flagship's script reaches `:latest` only: the
  lean build still copies the payload from `system_files/`, so it ships
  `/usr/bin/edge-tts` with no venv behind it — a wrapper pointing at nothing, and
  a green build that says nothing about it. Mirror every build-time step (venv,
  download, config registration) in **both** files and note the pairing in a
  comment, the way the bgutil-pot block does.
- **A package the flagship gets transitively is not on lean.** `speech-dispatcher`
  arrives on `:latest` only because `orca` requires it; lean ships neither, so a
  `sed` against `/etc/speech-dispatcher/speechd.conf` took the whole build down
  with it. Name the package in `build_files/lean/packages/*.txt` *and* guard the
  edit — a missing config must be a warning, never a failed build.
- **Read the step's own output in the build log, not the run status.** Grep for
  the group's text (`edge-tts: edge-tts 7.4.2`, `Registering the edge-tts …`); a
  successful run of a script that never executed those lines is exactly how the
  lean gap shipped. Then confirm the tag moved (`skopeo inspect --format`) before
  telling him a box can rebase.
