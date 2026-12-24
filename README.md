# Open Spark

[![Build](https://github.com/MEVJ/open-spark/actions/workflows/build.yml/badge.svg?branch=main)](https://github.com/MEVJ/open-spark/actions/workflows/build.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-0F766E.svg)](LICENSE)
![Platforms: Android, iOS, Windows, macOS and Linux](https://img.shields.io/badge/platforms-Android%20%7C%20iOS%20%7C%20Windows%20%7C%20macOS%20%7C%20Linux-0F766E.svg)

A private harness for your own AI models. Works with any OpenAI-compatible
server.

Enter your server's address and start chatting, on Android, iPhone, Windows,
macOS and Linux. [How to connect a server](#connect-a-server).

**[Website](https://mevj.github.io/open-spark/)** · **[Download](#install)**

| Light | Dark |
|:---:|:---:|
| <img src="docs/desktop/chart-light.webp" width="480" alt="Open Spark on a computer in light mode, with a chart"> | <img src="docs/desktop/chart-dark.webp" width="480" alt="The same chart in dark mode"> |

## Supported systems

| System | Version | Tested on |
|---|---|---|
| **Android** | 7.0 or later | A Pixel 10a and the emulator |
| **iOS** | 15 or later | The iPhone simulator, not yet a real iPhone |
| **Windows** | 10 or 11, 64-bit | Automated tests only |
| **macOS** | 12 or later | Automated tests only |
| **Linux** | A 64-bit desktop with GTK 3 | Automated tests only |

On computers the side menu stays open, and settings and other pages open beside
it in a centred column. Enter sends and Shift+Enter starts a new line.

> **Early development.** Not every server has been tried yet. Please
> [tell us](https://github.com/MEVJ/open-spark/issues) how yours works.

**Contents:** [Tour](#tour) · [Features](#features) · [Privacy](#privacy) ·
[Install](#install) · [Connect a server](#connect-a-server) ·
[Build](#build) · [Development](#development) · [License](#license)

## Tour

The pictures follow the light or dark theme of your GitHub page. The
[website](https://mevj.github.io/open-spark/#tour) shows both, for phones and computers.

### 1. Connect your server

| Add your server | Ready to chat | Settings |
|:---:|:---:|:---:|
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/phone/start-dark.webp"><img src="docs/phone/start-light.webp" width="250" alt="Add your server"></picture> | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/phone/welcome-dark.webp"><img src="docs/phone/welcome-light.webp" width="250" alt="Ready to chat"></picture> | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/phone/settings-dark.webp"><img src="docs/phone/settings-light.webp" width="250" alt="Settings"></picture> |

### 2. Ask in your own way

| Code you can copy | Model and effort | Presets |
|:---:|:---:|:---:|
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/phone/chat-dark.webp"><img src="docs/phone/chat-light.webp" width="250" alt="Code you can copy"></picture> | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/phone/models-dark.webp"><img src="docs/phone/models-light.webp" width="250" alt="Model and effort"></picture> | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/phone/presets-dark.webp"><img src="docs/phone/presets-light.webp" width="250" alt="Presets"></picture> |

### 3. Tell it about you once

| Known in every chat | It asks before it remembers |
|:---:|:---:|
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/phone/memory-dark.webp"><img src="docs/phone/memory-light.webp" width="250" alt="Known in every chat"></picture> | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/phone/memory-ask-dark.webp"><img src="docs/phone/memory-ask-light.webp" width="250" alt="It asks before it remembers"></picture> |

### 4. Let your model write a preset

| Say what you want | Adjust the steps | They run one by one |
|:---:|:---:|:---:|
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/phone/preset-wish-dark.webp"><img src="docs/phone/preset-wish-light.webp" width="250" alt="Say what you want"></picture> | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/phone/preset-draft-dark.webp"><img src="docs/phone/preset-draft-light.webp" width="250" alt="Adjust the steps"></picture> | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/phone/preset-steps-dark.webp"><img src="docs/phone/preset-steps-light.webp" width="250" alt="They run one by one"></picture> |

### 5. Add files, get charts

| Ask about a photo | Charts | Weather |
|:---:|:---:|:---:|
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/phone/photo-dark.webp"><img src="docs/phone/photo-light.webp" width="250" alt="Ask about a photo"></picture> | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/phone/chart-dark.webp"><img src="docs/phone/chart-light.webp" width="250" alt="Charts"></picture> | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/phone/weather-dark.webp"><img src="docs/phone/weather-light.webp" width="250" alt="Weather"></picture> |

### 6. Keep work together

| A project with its files | Answers from your files | Projects and chats |
|:---:|:---:|:---:|
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/phone/project-dark.webp"><img src="docs/phone/project-light.webp" width="250" alt="A project with its files"></picture> | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/phone/project-chat-dark.webp"><img src="docs/phone/project-chat-light.webp" width="250" alt="Answers from your files"></picture> | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/phone/history-dark.webp"><img src="docs/phone/history-light.webp" width="250" alt="Projects and chats"></picture> |

### 7. Give it tools, on your terms

| You decide what is sent | Sources you can check | Permission for each tool |
|:---:|:---:|:---:|
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/phone/permission-dark.webp"><img src="docs/phone/permission-light.webp" width="250" alt="You decide what is sent"></picture> | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/phone/sources-dark.webp"><img src="docs/phone/sources-light.webp" width="250" alt="Sources you can check"></picture> | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/phone/tools-dark.webp"><img src="docs/phone/tools-light.webp" width="250" alt="Permission for each tool"></picture> |

### 8. Give it bigger questions

| Research with a report | It asks when it needs to know |
|:---:|:---:|
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/phone/research-dark.webp"><img src="docs/phone/research-light.webp" width="250" alt="Research with a report"></picture> | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/phone/question-dark.webp"><img src="docs/phone/question-light.webp" width="250" alt="It asks when it needs to know"></picture> |

| Tasks at a time of day | Choose what each may use | Changes always ask |
|:---:|:---:|:---:|
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/phone/tasks-dark.webp"><img src="docs/phone/tasks-light.webp" width="250" alt="Tasks at a time of day"></picture> | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/phone/task-dark.webp"><img src="docs/phone/task-light.webp" width="250" alt="Choose what each may use"></picture> | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/phone/change-dark.webp"><img src="docs/phone/change-light.webp" width="250" alt="Changes always ask"></picture> |

### 9. Keep it yours

| Privacy and app lock | Encrypted backup | Usage |
|:---:|:---:|:---:|
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/phone/privacy-dark.webp"><img src="docs/phone/privacy-light.webp" width="250" alt="Privacy and app lock"></picture> | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/phone/backup-dark.webp"><img src="docs/phone/backup-light.webp" width="250" alt="Encrypted backup"></picture> | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/phone/usage-dark.webp"><img src="docs/phone/usage-light.webp" width="250" alt="Usage"></picture> |

## Features

**Chat**
- Streaming replies
- Copy buttons for code and replies, edit and resend, try again
- Searchable chat history in the side menu. Pinned chats stay on top and are
  never cleaned up
- Charts and weather cards, drawn on your device. The app tells the model how to
  write them, so they work with the results of any tool
- A small circle shows how much of the model's context a chat uses. At 90% your
  model sums up the older part by itself, or whenever you choose **Compact now**.
  You still see the whole chat. Some servers don't tell how much fits, so compact
  there yourself
- When the model needs to know something, it asks with buttons. The last one lets
  you type something else, or let the model decide. Works with any model
- Answers come first: thinking, tool calls and web sources stay in boxes that open
  when you tap them
- Share a chat as Markdown, and on Android share text, photos and files from
  other apps into a new chat
- Replies go on while the phone is locked or you use another app. Android shows a
  notification with a stop button and tells you when the answer is ready. iPhones
  allow about half a minute
- Dictate messages and have replies read aloud, on Android, iPhone and Mac. Both
  run on the device, and the buttons appear only if it can do that offline.
  Dictation needs Android 12 or later
- App lock with your face, fingerprint or device code (not on Linux). Turn it on
  right on the first screen, or later in **Settings**
- Light and dark themes that follow the device unless you choose

**Memory**
- Write once where you live, which units and currency you use and how you like
  your answers, in **Settings → Memory**. Every chat, research and scheduled task
  then knows it, with any model
- When you mention something lasting in a chat, your model can suggest to
  remember it. A tap on **Save** keeps it. If you start your message with
  "Remember that…", the app may save it right away, with an **Undo**
- See, change or delete everything on one page, turn memory off, or start a chat
  without it under **+**

**Models**
- Several servers side by side, each with a URL and an optional API key
- One picker for model and thinking effort. The app finds out which
  effort levels a model accepts and offers only those. If the
  server can't tell, it goes by the model's name and may offer no choice
- Presets with instructions, temperature and an optional fixed model. Each one
  applies only to the chat you choose it in. Describe
  what you want and your model writes the preset, or write it yourself
- Presets can have steps, such as plan, draft and check, which run one after
  another with your next message, once in each chat. A step can ask you a question
  and goes on with your answer. If the connection drops, continue from the step
  that failed

**Research**
- Tap **+** and **Research**, then ask a bigger question. Your model plans up to six
  questions, searches for each with the tools you connected, and writes a
  report with its sources
- Each step waits in a closed box, so the report stands out. After a break, it
  goes on from the step it had reached
- Works with any connected tool that can search. It takes a few minutes, and you
  can put the phone away meanwhile

**Scheduled tasks**
- Give your model something to do at a time of day, such as a news summary every
  morning. It can use a preset, tools you allow for it, or research
- The result is a new chat, with a notification on Android. It never says what the
  task was
- On Android, tasks also run while the app is closed, if the phone can reach your
  server then. Allow exact times to start on the minute
- On iPhones and computers, tasks run while the app is open. Everywhere, a missed
  one runs when you open the app

**Projects**
- Group chats that share instructions and files
- Ask about your files. Small ones go along whole. From larger ones, the app
  finds the passages that fit your question, on your device, and shows which
  files it looked in
- Your model reads PDF pages and photos once, when you add them, so scans work
  too. Word and text files are read on the device

**Tools**
- Connects to [MCP](https://modelcontextprotocol.io) servers and gateways that
  have a web address. Enter the address and the app finds the tools
- Every tool is off at first. Set each one to **Ask first** or **Always**. When
  asked, you see in plain words what would be sent, and to whom
- Tools that can change something, such as sending or deleting, are marked. They
  ask every time, and scheduled tasks never use them. This goes by what the tool's
  server says about it
- A calculator and the date and time, which run on your device

**Files**
- Photos, PDFs, Word and text files
- PDF pages are sent as images, up to 30 pages, so photos and PDFs need a
  model that accepts images. Text is read from Word files on the device

**Backup**
- One encrypted file with your chats, projects, memory, presets, settings, servers and
  API keys, to keep or to move to a new device. Only your password opens it
- Restore it in **Settings** or on the app's first screen

**Usage**
- Tokens, speed and waiting time for each model

## Privacy

See the [privacy policy](PRIVACY.md). In short:

- No analytics, accounts or crash reporting.
- The app connects only to model servers and tool servers you add.
  [`network_guard_io.dart`](lib/src/net/network_guard_io.dart) refuses every
  other host for requests made from Dart code, including by packages.
- Images in replies are not loaded. Links show their address first and open in
  your browser only if you agree.
- Chats, attached files and usage are kept in SQLite on the device. Chats that you
  don't pin are deleted after 30 days without activity. Projects and their files
  stay until you delete them.
- Memory holds only what you wrote or agreed to. It stays on the device and goes
  to your model server with your messages.
- Speech is never sent anywhere. The app uses only recognition and voices that
  run on the device.
- Backups are encrypted with your password (Argon2id and ChaCha20-Poly1305).
- API keys are kept in the device's secure storage.

Plain `http` is not encrypted. Outside your home network, use `https` or a
private network such as Tailscale.

## Install

<a href="https://get.microsoft.com/installer/download/9pgfbvdh5tfw?referrer=appbadge"><img src="https://get.microsoft.com/images/en-us%20dark.svg" height="56" alt="Download from the Microsoft Store"></a>
<a href="https://snapcraft.io/openspark"><img src="https://snapcraft.io/en/dark/install.svg" height="56" alt="Get it from the Snap Store"></a>

The Microsoft Store and the Snap Store update the app for you. New versions can
take a few days to arrive in the Microsoft Store.

On Linux you can also run `sudo snap install openspark`. The AUR
(`openspark-bin`) follows.

For other systems, or Linux without a store,
**[download the latest version](https://github.com/MEVJ/open-spark/releases/latest)**
and pick the file for your system:

| System | File ends in | How to install |
|---|---|---|
| **Android** | `.apk` | Open it on the phone and allow your browser to install apps when asked |
| **macOS** | `.dmg` | Open it and drag the app to Applications. After the first try, allow it in **System Settings → Privacy & Security → Open Anyway** |
| **Debian 13, Ubuntu 24.04** or later | `.deb` | `sudo apt install ./openspark-<version>.deb` |
| **Fedora** | `.rpm` | `sudo dnf install ./openspark-<version>.rpm` |
| **Any Linux** | `.AppImage` | Make it executable and start it. It needs GTK 3 and libsecret |
| **Other Linux** | `.tar.gz` | Unpack it and start `open_spark`. It needs GTK 3 and libsecret |
| **iPhone** | `.ipa` | Needs a tool that signs it with your own Apple ID, or [build it yourself](#iphone) |

The Mac and iPhone files are not signed by a registered developer, which is why
those systems warn you. Downloaded files don't update themselves: install a newer
version over the old one, and your chats stay.

On Windows, the Microsoft Store checks and signs the app, so it also works with
**Smart App Control** on.

The Android file is signed with the project's own key. Its certificate has the
SHA-256 fingerprint `9d6957275290dfa3e8efeb7ee6526fcd5cb8628c7a5ec22f870fbbbdd2275128`.
An app you built yourself has another key, so Android refuses to replace it. Make
a backup in the app first, remove it, install the download and restore the backup.

## Connect a server

1. Open the app and enter the server URL, for example
   `http://192.168.1.10:8000`.
2. Add the API key if your server uses one.
3. Tap **Connect**. The app finds the models and their settings.

You can leave out `/v1`, as the app adds it when the address has no path.

Add more servers in **Settings → Servers**.

### Tools

1. Open **Settings → Tools → Add tool server**.
2. Pick one found on your model servers, or enter an address such as
   `http://192.168.1.10:3000`. Add a key if the server needs one.
3. Set the tools you want to **Ask first** or **Always**.

The app uses MCP's Streamable HTTP transport, version 2026-07-28, and also works
with servers back to version 2025-03-26. Servers that only run as a local
program or need you to sign in with a browser are not supported. The model
server may need tool calling turned on, see [Servers](#servers).

Only use tool servers you trust. A web page or file that a tool reads can
contain text that misleads the model, so keep tools that change or send things
on **Ask first**.

### Servers

The app needs two standard addresses: `/v1/models` and `/v1/chat/completions`.
Your server also has to accept connections from other devices, which many don't
at first. Some examples, of which vLLM and Ollama have been tested:

| Server | Usual port | Open it to your network |
|---|---|---|
| [vLLM](https://docs.vllm.ai) | 8000 | `--host 0.0.0.0` |
| [Ollama](https://docs.ollama.com) | 11434 | Set `OLLAMA_HOST=0.0.0.0` |
| [LM Studio](https://lmstudio.ai/docs/developer/core/server/serve-on-network) | 1234 | Turn on **Serve on Local Network** |
| [llama.cpp](https://github.com/ggml-org/llama.cpp/tree/master/tools/server) | 9931, 8080 in older versions | `llama-server --host 0.0.0.0` |
| [SGLang](https://docs.sglang.ai) | 30000 | `--host 0.0.0.0` |
| [Unsloth Studio](https://unsloth.ai/docs/basics/api) | 8888 or 8000 | `unsloth run -H 0.0.0.0 --disable-tools` |

Set an API key if your server supports one, and don't open it to the internet.
Unsloth's own tools can run code on that computer, which is why they are turned
off above.

Photos, thinking and tools depend on the model and on how the server is set up.
Without them, normal chat still works. Some servers need extra options for tools
and thinking:

- **vLLM:** `--enable-auto-tool-choice --tool-call-parser <parser>` for tools and
  `--reasoning-parser <parser>` for thinking.
- **SGLang:** `--tool-call-parser <parser>` and `--reasoning-parser <parser>`.
- **llama.cpp:** nothing now. Older versions need `--jinja` for tools.

The right parser depends on the model, so check the server's documentation.
Thinking inside `<think>` tags works without any option.

## Build

You need [Flutter](https://docs.flutter.dev/get-started/install) 3.50.3 or
later.

### Android

You also need the Android SDK and JDK 21.

```sh
flutter pub get
flutter build apk --release
```

The APK is written to `build/app/outputs/flutter-apk/app-release.apk`. It is
signed with your local debug key, which is fine for your own phone but not for
publishing.

To run it on a connected phone or emulator, use `flutter run`.

### iPhone

You also need a Mac with Xcode and an Apple ID. A free one works, but the
app stops opening after 7 days and must be installed again.

1. Run `flutter pub get`, then `open ios/Runner.xcworkspace`.
2. In Xcode, select **Runner → Signing & Capabilities** and choose your team.
   If the bundle identifier is taken, change it to your own.
3. Connect the iPhone, turn on **Settings → Privacy & Security → Developer
   Mode**, and run `flutter run --release`.

### Windows, macOS and Linux

Build on the system you want to run the app on:

```sh
flutter pub get
flutter build windows --release   # or macos, or linux
```

- **Windows** needs Visual Studio with the C++ desktop tools. For a setup file,
  install [Inno Setup](https://jrsoftware.org/isinfo.php) and run
  `iscc windows\installer.iss`. The app is not signed, so Smart App Control
  blocks it.
- **macOS** needs Xcode.
- **Linux** needs `clang cmake ninja-build pkg-config libgtk-3-dev
  libsecret-1-dev`. Reading PDFs needs `poppler-utils`, and saving API keys
  needs a keyring such as GNOME Keyring.

## Development

```sh
dart format lib test
dart analyze
dart test
flutter test integration_test   # on a connected phone or emulator
```

The last test runs the whole app against a stand-in server. It deletes the
app's data on that device, so don't run it on a phone you chat with.

| Folder | Contents |
|---|---|
| `lib/src/api` | Model and MCP clients, streaming and effort detection |
| `lib/src/data` | App state, SQLite and attachments |
| `lib/src/net` | The guard that blocks other hosts |
| `lib/src/tools` | Tools that run on the device |
| `lib/src/ui` | Screens and theme |

## License

[MIT](LICENSE). The bundled [Inter](https://rsms.me/inter/) font has its own license, the
[SIL Open Font License](assets/fonts/Inter-LICENSE.txt).
