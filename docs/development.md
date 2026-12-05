# Development

## Permissions

| Permission | Why |
| --- | --- |
| Microphone | Transcribe your voice |
| Screen Recording | Capture audio from the other participants |
| Accessibility | Paste dictated text into the focused app |

Screen Recording is only needed for the "Others" channel. Turn off "Áudio dos
outros participantes" in Settings and meetings run on the microphone alone,
without that permission.

## Development

Xcode 26 or later.

```sh
./scripts/bundle.sh    # build the .app into dist/
./scripts/install.sh   # build and replace the installed app
./scripts/release.sh   # tag v<Info.plist version> and push it
```

Every pull request and push to `main` is built by CI (`.github/workflows/build.yml`),
with the zipped app as an artifact. Pushing a `v*` tag runs
`.github/workflows/release.yml`: it sets the version from the tag, builds, signs,
and publishes `speech.md.zip` and `speech.md.dmg` to a GitHub Release. The job
log prints both sha256 for the cask at
[Andsu-dev/homebrew-tap](https://github.com/Andsu-dev/homebrew-tap).

CI signs with the same `speech.md Local` certificate as local builds when two
repository secrets exist, so permissions survive updates (otherwise it signs
ad-hoc). Once, with the `cert.p12` from [docs/signing.md](signing.md)
(or exported from Keychain Access → My Certificates → speech.md Local → Export):

```sh
base64 -i cert.p12 | gh secret set SIGNING_CERT_P12 -R Andsu-dev/speech.md
gh secret set SIGNING_CERT_PASSWORD -R Andsu-dev/speech.md --body 'yourpassword'
```

### Architecture

```
Sources/SpeechMD/
├── App/          entry point
├── Speech/       SpeechPipeline, system audio capture
├── Dictation/    global dictation and text insertion
├── Meetings/     two-channel meeting recording
├── Files/        file transcription
├── Snippets/     voice shortcut dictionary
├── Formatting/   one on-device cleanup pass (terms, tone, Markdown)
├── Island/       floating indicator by the notch
├── Settings/     preferences, global hotkey, permissions
└── Notetaker/    interface shell
```

Partial transcription never waits on formatting, summarization or persistence.
Those consumers receive events and can drop work when they fall behind.

