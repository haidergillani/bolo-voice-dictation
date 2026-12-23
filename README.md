<p align="center"><img src="Resources/AppIcon.png" width="128" alt="Bolo icon"></p>

# Bolo

A free, open-source dictation app for Mac.

Hold **fn**, talk, let go, and your words appear wherever your cursor is: Slack, email, docs, your code editor, anywhere you can type.

- Removes the "um"s and "so"s, and handles "Tuesday... no wait, Wednesday"
- Adds punctuation, makes lists, and sends on "press enter"
- Learns the names you actually use (fix "Ina" to "Ena" once and it remembers)
- Writes casually in chats and properly in email
- Runs 100% on your Mac. No account, no cloud, no credits to run out of

Two open speech models run side by side on your Mac: NVIDIA's [Parakeet](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v2) for English and OpenAI's [Whisper](https://github.com/openai/whisper) large-v3 turbo for Urdu and everything else. Bolo picks the right one by itself. Your voice never leaves your laptop.

## Install

Requires a Mac with Apple Silicon (M1 or newer) and macOS 14 Sonoma or later.

**Download:** grab `Bolo.zip` from the [latest release](../../releases/latest), unzip it, and drag **Bolo.app** to Applications.

Bolo isn't notarized by Apple yet, so the first time you open it macOS says it "could not verify Bolo is free of malware". Click **Done** (not Move to Trash), then either:

- open **System Settings → Privacy & Security**, scroll down, click **Open Anyway** next to the Bolo message, and confirm; or
- run `xattr -dr com.apple.quarantine /Applications/Bolo.app` in Terminal, then open Bolo normally.

You only need to do this once.

**Build it yourself** (Xcode 26 or newer):

```sh
git clone https://github.com/haidergillani/bolo-voice-dictation && cd bolo-voice-dictation
./scripts/build-app.sh
open build/Bolo.app
```

## First run

Bolo lives in the menu bar (the waveform icon) and, unless you turn it off, the Dock. On first launch it walks you through:

1. **Microphone**: to hear you while you hold the key.
2. **Accessibility** (called "Device Control and Data Access" on newer macOS): to notice your talk key and type the text into the app you're using. Bolo doesn't need Input Monitoring.
3. **fn key setting**: in System Settings → Keyboard, set **"Press 🌐 key to"** to **"Do Nothing"**, so macOS doesn't open the emoji picker when you hold fn. (Or choose a different talk key, below.)

**Choose any talk key.** In Settings → Talk Key, click **Change…** and press the key you want: a single modifier like Left Control or Left Option, a key like F5, or a combo like ⌃⌥Space. Quick picks for fn and each left/right modifier are there too. With Accessibility allowed, a normal key used as the talk key doesn't also type into your app.

It then downloads the speech models once: English first (~450 MB), then Urdu (~630 MB). You can dictate in English as soon as the first one is in. After that it works offline.

## Using it

| Say | You get |
|---|---|
| "um so I think we should, uh, ship Friday" | I think we should ship Friday. |
| "let's meet Tuesday... no wait, Wednesday" | Let's meet Wednesday. |
| "send it to John, sorry, Jane" | Send it to Jane. |
| "three things: first milk, second eggs, third bread" | Three things: 1. Milk 2. Eggs 3. Bread (as a real list) |
| "sounds good see you there press enter" | Sounds good see you there ⏎ (sent) |
| "hey team new line are we still on question mark" | Hey team / Are we still on? |
| "scratch that" | Deletes the sentence before it |

**Styles by app.** Bolo looks at the app (and, in browsers, the tab title) you're typing into:

- **Casual**: Slack, Messages, WhatsApp, Discord, Telegram, Teams… No stiff period at the end of a one-liner.
- **Formal**: Mail, Outlook, Gmail, Superhuman… Greeting and sign-off on their own lines, full sentences.
- **Code**: VS Code, Cursor, Xcode, Zed, JetBrains, Terminal, iTerm, Ghostty… Cleaned up, nothing added.
- **Standard**: everything else.

You can override any app in Settings → Writing.

**Vocabulary.** Add names and terms in Settings → Vocabulary. Bolo fixes near-misses to match them ("Enna" → "Ena", "day young" → "Dayoung"). If you correct a name right after Bolo types it, Bolo notices and learns the fix. It only reads the field it just typed into, only for a short while, and only keeps the corrected word.

**Apple Intelligence polish (off by default).** On macOS 26 with Apple Intelligence turned on, Bolo can run a second, on-device cleanup pass for smoother grammar and tone. It can add a few seconds to each dictation. If the model is unavailable, slow, or changes what you said, Bolo keeps its rule-based result.

**English and Roman Urdu.** Speak English or Urdu and Bolo works out which, sentence by sentence in longer dictations. Urdu comes out in Roman letters, the way you'd type it in a chat: "آپ کیسے ہیں" is typed as *Ap kaise hain*. English words mixed into Urdu keep their English spelling most of the time ("میٹنگ" → *meeting*). A few Urdu words inside an otherwise English sentence are often missed; if you mix like that a lot, choose Roman Urdu only in Settings → Speech. You can also pick English only, or another language.

**Fast, even when you talk for a while.** While you hold the key, Bolo transcribes finished sentences in the background, so only the last few seconds are left when you let go. You can start the next dictation before the last one is typed.

**History.** Every dictation is saved on your Mac (text only, never audio) in `~/Library/Application Support/Bolo/history.jsonl`, so it survives quitting, updates and reinstalls. Search it, copy from it, or delete entries in Settings → History.

**Menu bar.** Paste Last Dictation, recent dictations, Settings.

**Updating Bolo.** Quit Bolo from the menu bar, replace the app, and open the new one. Because Bolo isn't signed by a registered Apple developer, macOS treats each update as a new app: if Settings still says *Allow…* for Accessibility even though Bolo looks switched on in System Settings, click **Reset and Ask Again** on Bolo's Home page and switch it on again.

## Privacy

- Audio is recorded only while you hold the key, transcribed on-device, and thrown away.
- No account, no analytics, no network calls except downloading the two speech models once from Hugging Face.
- Everything Bolo stores is in `~/Library/Application Support/Bolo/`: the speech models, your vocabulary (`vocabulary.json`) and your dictation history (`history.jsonl`, text only). Deleting the app leaves this folder; delete it too to remove everything.
- The keyboard listener only compares key codes against your talk key; it never records what you type.
- To paste, Bolo puts the text on the clipboard for a moment and then restores what was there.
- The source is short and readable, and the release zip is built by GitHub Actions from this repo, so you can check what you run.

## How it works

```
fn down ─► microphone (16 kHz mono) ─► cut at pauses ─► each part:
             Parakeet (English) ─► sure? ─► yes: done
                                     └► no: Whisper hears it once ─► English after all, or Urdu ─► Roman letters
fn up   ─► BoloCore cleanup: fillers → self-corrections → spoken punctuation → vocabulary → lists → style
        ─► paste at the cursor (clipboard restored) ─► ⏎ if asked
```

| Path | What's there |
|---|---|
| `Sources/BoloCore/` | The text cleanup engine. Plain Foundation, no Apple-only APIs, fully unit-tested. |
| `Sources/BoloSpeech/` | The two speech engines and choosing between them. |
| `Sources/Bolo/` | The macOS app: hotkey, recording, pasting, overlay, settings. |
| `Sources/UrduWords/` | Word lists for Roman Urdu spelling (separate licence, see below). |
| `Sources/bolo-bench/` | Runs the speech engines on recordings and shows the text and the wait. |
| `Sources/bolo-clean/` | A tiny CLI to try the cleanup without a mic. |
| `Tests/BoloCoreTests/` | Tests for the cleanup engine. |
| `scripts/build-app.sh` | Builds, signs and zips `Bolo.app`. |

Try the cleanup engine from a terminal (works on Linux too):

```sh
swift run bolo-clean --style casual "um so let's meet tuesday no wait wednesday press enter"
# Let's meet Wednesday  ⏎
```

Run the tests with `swift test`.

## Contributing

Grab it, fork it, break it. Issues and PRs welcome. The most useful contributions are new cleanup rules with tests in `Tests/BoloCoreTests`, and bundle IDs for apps that should be casual, formal or code in `Sources/BoloCore/Style.swift`.

## License

MIT. See [LICENSE](LICENSE). The word lists in `Sources/UrduWords/` are CC BY-SA 4.0, built from Google's [Dakshina](https://github.com/google-research-datasets/dakshina) dataset and [FrequencyWords](https://github.com/hermitdave/FrequencyWords), with CMUdict; see [their licence](Sources/UrduWords/LICENSE.md).

Speech engines: [FluidAudio](https://github.com/FluidInference/FluidAudio) (Apache 2.0) running Parakeet TDT 0.6B v2 (CC BY 4.0, NVIDIA), and [WhisperKit](https://github.com/argmaxinc/WhisperKit) (MIT) running Whisper large-v3 turbo (MIT, OpenAI).
