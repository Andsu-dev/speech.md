<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/assets/banner-dark.svg" />
  <img src=".github/assets/banner-light.svg" alt="speech.md: speak, it types" width="100%" />
</picture>

<p align="center">
  <img alt="MIT" src="https://img.shields.io/badge/license-MIT-f0a050?style=flat-square" />
  <img alt="macOS 26+" src="https://img.shields.io/badge/macOS-26%2B-0c0d0f?style=flat-square&logo=apple&logoColor=white" />
  <img alt="on-device" src="https://img.shields.io/badge/on--device-100%25-3fb950?style=flat-square" />
  <img alt="Swift" src="https://img.shields.io/badge/swift-6-F05138?style=flat-square&logo=swift&logoColor=white" />
</p>

<p align="center">
  Hold a key, speak, release. The text lands wherever your cursor is.<br />
  No server, no account, no audio leaving your Mac. Transcribes at <b>75× real time</b>.
</p>

<p align="center">
  <a href="#-install"><b>Install</b></a> ·
  <a href="https://github.com/Andsu-dev/speech.md/releases/latest"><b>Latest release</b></a> ·
  <a href="https://x.com/andersonbrdev"><b>Follow the build</b></a> ·
  <a href="https://github.com/sponsors/Andsu-dev"><b>☕ Sponsor</b></a>
</p>

<br />

## ✨ Why

Most dictation apps send your voice to a server and make you wait for it to come back.

speech.md runs on Apple's own on-device speech stack (`SpeechAnalyzer`, `SpeechTranscriber`), with `ScreenCaptureKit` for the other side of a call and Foundation Models for the optional cleanup passes. Everything stays on your Mac, and it is fast enough that the text is there before you look for it.

## 🎬 Features

<table>
<tr>
<td width="50%">
<h3>🎙️ Dictate anywhere</h3>
<p>One key, in any app. Hold it, speak, release, and the text is pasted at your cursor. Two quick taps keep it recording until the next tap. Recording starts on the press, so the first word is never lost.</p>
</td>
<td width="50%">
<h3>👥 Meetings</h3>
<p>Records your microphone and the system audio on two separate channels, each with its own analyzer. Both transcripts stream in live, side by side.</p>
</td>
</tr>
<tr>
<td>
<h3>📁 Files</h3>
<p>Drop in an audio file and get a transcript, plus how many times faster than real time it ran.</p>
</td>
<td>
<h3>📖 Dictionary</h3>
<p>Voice shortcuts: say "my email" and your full address comes out.</p>
</td>
</tr>
<tr>
<td>
<h3>🔤 Foreign terms, spelled right</h3>
<p>The recognizer gets a vocabulary hint before it listens: the technical English people mix into Portuguese, plus your dictionary. "function" comes out right at no latency cost. An optional on-device pass fixes words it still missed.</p>
</td>
<td>
<h3>📝 Markdown</h3>
<p>Optional. An on-device model turns spoken lists into bullets and fixes punctuation before pasting.</p>
</td>
</tr>
</table>

## ⚡ Performance

Measured on an Apple M5, macOS 26.6, `pt-BR` locale. Transcription in
low-latency mode, 27.7s of audio generated with `say`, three runs; model passes
against the real on-device model.

| Measure | Result |
| --- | ---: |
| File transcription | **75× real time** (27.7s of audio in 0.37s) |
| Vocabulary hint to the recognizer | **0s** (runs inside transcription) |
| Foreign-term pass, 1 word | 0.28s |
| Foreign-term pass, 2 words | 0.89s |
| Markdown, 14 words, model cold | 2.52s |
| Markdown, 14 words, prewarmed | 2.07s |
| Memory, app idle | 42 MB |

Both model passes are optional and off by default. The vocabulary hint is not:
it costs nothing, so "briefing", "deadline" and "function" come out spelled
right without any pass at all.

Every session prewarms the model when recording starts — the first response
carries the model load, and the seconds you spend speaking pay for it.

Formatting only runs when enabled, and it runs *after* transcription — it adds
latency between releasing the hotkey and the text appearing, not while you
speak.

The real-time figure measures file throughput, not the live experience. The
targets for sustained use — first partial under 300 ms, sustained lag under
600 ms — have not been measured over a long real session yet.

## 📦 Install

```sh
brew install Andsu-dev/tap/speech-md
```

Or grab the `.dmg` from the [latest release](https://github.com/Andsu-dev/speech.md/releases/latest)
and drag the app into Applications.

The app is signed with a local certificate, not notarized by Apple. The cask
clears the Gatekeeper quarantine flag on install, so it opens on the first
click. From the dmg macOS blocks the first launch — right click the app and
choose Open, or run `xattr -d com.apple.quarantine /Applications/speech.md.app`.

Runs on Apple Silicon, macOS 26 or later.

## 🔐 Permissions

| Permission | Why |
| --- | --- |
| Microphone | Transcribe your voice |
| Screen Recording | Capture audio from the other participants |
| Accessibility | Paste dictated text into the focused app |

Screen Recording is only needed for the "Others" channel. Turn off "Áudio dos
outros participantes" in Settings and meetings run on the microphone alone,
without that permission.

## 🛠️ Development

Xcode 26 or later.

```sh
./scripts/bundle.sh    # build the .app into dist/
./scripts/install.sh   # build and replace the installed app
./scripts/release.sh   # build, publish the zip and the dmg to a GitHub Release
```

`release.sh` prints the `version` and `sha256` to paste into the cask at
[Andsu-dev/homebrew-tap](https://github.com/Andsu-dev/homebrew-tap). Signing is
local — [docs/signing.md](docs/signing.md) explains why that matters for the
privacy permissions.

### Architecture

```
Sources/SpeechMD/
├── App/          entry point
├── Speech/       SpeechPipeline, system audio capture
├── Dictation/    global dictation and text insertion
├── Meetings/     two-channel meeting recording
├── Files/        file transcription
├── Snippets/     voice shortcut dictionary
├── Formatting/   on-device Markdown and foreign-term passes
├── Island/       floating indicator by the notch
├── Settings/     preferences, global hotkey, permissions
└── Notetaker/    interface shell
```

Partial transcription never waits on formatting, summarization or persistence.
Those consumers receive events and can drop work when they fall behind.

## 🚧 Status

Personal project, work in progress. Meetings and dictations live in memory —
closing the app discards them. Persistence is next.

The interface is in Brazilian Portuguese.

## ☕ Sponsor

speech.md is free, MIT licensed and built by one person. If it saves you time, sponsoring it on GitHub keeps it alive: [github.com/sponsors/Andsu-dev](https://github.com/sponsors/Andsu-dev).

<br />

<p align="center">
  MIT · made by <a href="https://x.com/andersonbrdev"><b>@andersonbrdev</b></a>. Follow the build on X.
</p>
