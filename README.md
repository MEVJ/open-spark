# Spark Chat

A clean, private mobile chat app for AI models you run yourself. Give it your
server's address and start chatting. It works with [vLLM](https://docs.vllm.ai)
and is built for any server that offers the OpenAI Chat Completions API, such
as Ollama.

<p>
  <img src="docs/chat.png" width="30%" alt="A chat with a thinking box and code blocks with copy buttons">
  <img src="docs/models.png" width="30%" alt="The model and effort picker">
  <img src="docs/photo-dark.png" width="30%" alt="A photo of a chart being summarized, in dark mode">
</p>

> **Early development.** Works on Android with two vLLM servers. The iPhone
> version is tested in the simulator, but not yet on a real iPhone. Ollama and
> other servers are untested. The name is a working title.

## Features

**Chat**
- Streaming replies, with thinking in a collapsible grey box
- Copy buttons for code and replies, edit and resend, try again
- Searchable chat history in the side menu
- Light and dark themes that follow the phone unless you choose

**Models**
- Several servers side by side, each with a URL and an optional API key
- One picker for model and thinking effort. The app asks vLLM which effort
  levels each model accepts and offers only those
- Presets with instructions, temperature and an optional fixed model
- Tool calling, with a calculator and date and time that run on the phone

**Files**
- Photos, PDFs, Word and text files
- PDF pages are sent as images, up to 30 pages, so photos and PDFs need a
  model that accepts images. Text is read from Word files on the phone

**Usage**
- Tokens, speed and waiting time for each model

## Privacy

- No analytics, accounts or crash reporting.
- The app connects only to servers you add.
  [`network_guard_io.dart`](lib/src/net/network_guard_io.dart) refuses every
  other host for requests made from Dart code, including by packages.
- Images in replies are not loaded, and links are copied, not opened.
- Chats, attached files and usage are kept in SQLite on the phone and deleted
  after 30 days without activity.
- API keys are kept in the phone's secure storage.

Plain `http` is not encrypted. Outside your home network, use `https` or a
private network such as Tailscale.

## Install

There is no ready-made download yet, so [build it](#build) and copy the APK to
your phone. Android 7 or later is required.

## Connect a server

1. Open the app and enter the server URL, for example
   `http://192.168.1.10:8000`.
2. Add the API key if your server uses one.
3. Tap **Connect**. The app finds the models and their settings.

Add more servers in **Settings → Servers**.

### vLLM flags

```sh
vllm serve <model> \
  --host 0.0.0.0 \
  --api-key <key> \
  --enable-auto-tool-choice --tool-call-parser <parser> \
  --reasoning-parser <parser>
```

- The tool flags turn on tool calling. Without them the app carries on
  without tools.
- `--reasoning-parser` is for models that think. Inline `<think>` tags also
  work without it.

## Build

You need [Flutter](https://docs.flutter.dev/get-started/install) 3.50.3 or
later, the Android SDK and JDK 21.

```sh
flutter pub get
flutter build apk --release --target-platform android-arm64
```

The APK is written to `build/app/outputs/flutter-apk/app-release.apk`. It is
signed with your local debug key, which is fine for your own phone but not for
publishing.

To run it on a connected phone or emulator, use `flutter run`.

### iPhone

You need a Mac with Xcode, Flutter and an Apple ID. A free one works, but the
app stops opening after 7 days and must be installed again.

1. Run `flutter pub get`, then `open ios/Runner.xcworkspace`.
2. In Xcode, select **Runner → Signing & Capabilities** and choose your team.
   If the bundle identifier is taken, change it to your own.
3. Connect the iPhone, turn on **Settings → Privacy & Security → Developer
   Mode**, and run `flutter run --release`.

## Development

```sh
dart format lib test
dart analyze
dart test
```

| Folder | Contents |
|---|---|
| `lib/src/api` | Server client, streaming and effort detection |
| `lib/src/data` | App state, SQLite and attachments |
| `lib/src/net` | The guard that blocks other hosts |
| `lib/src/tools` | Tools that run on the phone |
| `lib/src/ui` | Screens and theme |

## License

[MIT](LICENSE). The bundled [Inter](https://rsms.me/inter/) font has its own license, the
[SIL Open Font License](assets/fonts/Inter-LICENSE.txt).
