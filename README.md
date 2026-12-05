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
  <a href="#-download"><b>Download</b></a> ·
  <a href="https://x.com/andersonbrdev"><b>Follow the build</b></a> ·
  <a href="https://github.com/sponsors/Andsu-dev"><b>☕ Sponsor</b></a>
</p>

<br />

## ✨ Why

Most dictation apps send your voice to a server and make you wait for it to come back.

speech.md runs on Apple's own on-device speech stack. Everything stays on your Mac, and it is fast enough that the text is there before you look for it.

## 🎬 Demo

<table>
<tr>
<td width="45%">
<h3>Dictate anywhere</h3>
<p>Hold <code>fn</code> in any app, speak, release: the text is pasted at your cursor. Two quick taps keep it recording until the next tap.</p>
</td>
<td><img src=".github/assets/features/dictate.webp" alt="Holding fn in a text field, speaking, and the text appearing at the cursor" width="100%" /></td>
</tr>
<tr>
<td width="45%">
<h3>Meetings</h3>
<p>Your microphone and the other side of the call on two channels, both transcribed live, side by side.</p>
</td>
<td><img src=".github/assets/features/meetings.webp" alt="A meeting transcript streaming in with the two channels side by side" width="100%" /></td>
</tr>
<tr>
<td width="45%">
<h3>Files</h3>
<p>Drop in an audio file, WhatsApp voice notes included, and get the transcript in seconds.</p>
</td>
<td><img src=".github/assets/features/files.webp" alt="Dropping an audio file and the transcript appearing" width="100%" /></td>
</tr>
<tr>
<td width="45%">
<h3>Dictionary</h3>
<p>Voice shortcuts: say "my email" and your full address comes out. Imports your Wispr Flow dictionary.</p>
</td>
<td><img src=".github/assets/features/dictionary.webp" alt="Adding a voice shortcut and dictating it" width="100%" /></td>
</tr>
<tr>
<td width="45%">
<h3>Clean text, optional</h3>
<p>One on-device pass fixes foreign terms, softens the language and turns spoken lists into Markdown before pasting.</p>
</td>
<td><img src=".github/assets/features/polish.webp" alt="A spoken list pasted as Markdown bullets" width="100%" /></td>
</tr>
</table>

## 📦 Download

**[speech.md.dmg](https://github.com/Andsu-dev/speech.md/releases/latest/download/speech.md.dmg)**: always the latest version. Drag the app into Applications. Or with Homebrew:

```sh
brew install Andsu-dev/tap/speech-md
```

Apple Silicon, macOS 26 or later. The app updates itself. It is not notarized yet, so on the first launch from the dmg, right click the app and choose Open.

Building from source: [docs/development.md](docs/development.md).

## ☕ Sponsor

speech.md is free and built by one person. If it saves you time, sponsoring it on GitHub keeps it alive: [github.com/sponsors/Andsu-dev](https://github.com/sponsors/Andsu-dev).

## 📄 License

MIT. See [LICENSE](LICENSE).

<br />

<p align="center">
  made by <a href="https://x.com/andersonbrdev"><b>@andersonbrdev</b></a>. Follow the build on X.
</p>
