# Spark Chat

A clean mobile chat app for models you run yourself. It works with vLLM,
Ollama and other servers that offer the OpenAI Chat Completions API.

> Working title. Early development: tested on an Android emulator only.

## Features

- Add several servers with just a URL and an optional API key
- Pick the model and thinking effort together. The app asks vLLM in the
  background which effort levels each model accepts and offers only those
- Attach photos, PDFs, Word and text files. PDF pages are sent as images, so
  photos and PDFs need a model that can see
- Light and dark themes; follows the phone unless you choose
- Thinking shown in a collapsible box, with inline `<think>` tags supported
- Presets with instructions, temperature and an optional fixed model
- Tool calling with on-device tools (calculator, date and time)
- Copy buttons for code and replies, edit and resend, try again
- Searchable chat history, and token and speed metrics for each model

## Privacy

- No analytics, accounts or crash reporting.
- The app connects only to servers you add. `lib/src/net/network_guard_io.dart`
  refuses every other host, including requests made by packages.
- Images in replies are not loaded, and links are copied, not opened.
- Chats, attached files and metrics are stored in SQLite on the phone and deleted after 30 days
  without activity. API keys are kept in the phone's secure storage.

Use `https`, or a private network such as Tailscale, for servers outside your
home network. Plain `http` is not encrypted.

## vLLM

Tool calling needs these flags. Without them the app carries on without tools.

    vllm serve <model> --enable-auto-tool-choice --tool-call-parser <parser>

Add `--reasoning-parser <parser>` for models that think.

## Development

    flutter pub get
    dart test
    flutter run
