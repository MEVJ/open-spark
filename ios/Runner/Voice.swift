import AVFoundation
import NaturalLanguage
import Speech

#if os(iOS)
  import Flutter
#else
  import FlutterMacOS
#endif

/// Dictation and reading aloud on iPhones, iPads and Macs. Both run only on the device: a
/// language without offline recognition gives an error instead of using Apple's servers.
final class Voice: NSObject, AVSpeechSynthesizerDelegate {
  private static var shared: Voice?

  static func register(with messenger: FlutterBinaryMessenger) {
    shared = Voice(messenger)
  }

  private let channel: FlutterMethodChannel
  private let synthesizer = AVSpeechSynthesizer()
  private var last: AVSpeechUtterance?

  private var engine: AVAudioEngine?
  private var request: SFSpeechAudioBufferRecognitionRequest?
  private var task: SFSpeechRecognitionTask?
  private var isWaiting = false

  /// The recogniser can start again after a pause, so finished parts are kept here.
  private var earlier = ""
  private var latest = ""

  private init(_ messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "open_spark/voice", binaryMessenger: messenger)
    super.init()
    synthesizer.delegate = self
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      switch call.method {
      case "abilities":
        result(["listen": self.recognizer() != nil, "speak": true])
        return
      case "listen": self.askToListen()
      case "stopListening": self.finish()
      case "cancelListening": self.cancel()
      case "downloadLanguage": break
      case "speak": self.speak(call.arguments as? [String] ?? [])
      case "stopSpeaking":
        self.last = nil
        self.synthesizer.stopSpeaking(at: .immediate)
      default:
        result(FlutterMethodNotImplemented)
        return
      }
      result(nil)
    }
  }

  // MARK: Dictation

  private func recognizer() -> SFSpeechRecognizer? {
    let device = Locale.preferredLanguages.first.map { Locale(identifier: $0) } ?? Locale.current
    for locale in [device, Locale.current, Locale(identifier: device.languageCode ?? "en")] {
      if let found = SFSpeechRecognizer(locale: locale), found.supportsOnDeviceRecognition {
        return found
      }
    }
    return nil
  }

  private func ended(_ error: String? = nil) {
    cancel()
    channel.invokeMethod("ended", arguments: error)
  }

  private func askToListen() {
    cancel()
    isWaiting = true
    SFSpeechRecognizer.requestAuthorization { status in
      guard status == .authorized else {
        DispatchQueue.main.async { if self.isWaiting { self.ended("denied") } }
        return
      }
      AVCaptureDevice.requestAccess(for: .audio) { granted in
        DispatchQueue.main.async {
          // The user may have cancelled while the question was open.
          guard self.isWaiting else { return }
          if granted { self.listen() } else { self.ended("denied") }
        }
      }
    }
  }

  private func listen() {
    guard let recognizer = recognizer(), recognizer.isAvailable else { return ended("language") }
    let engine = AVAudioEngine()
    let request = SFSpeechAudioBufferRecognitionRequest()
    request.requiresOnDeviceRecognition = true
    request.shouldReportPartialResults = true
    if #available(iOS 16, macOS 13, *) { request.addsPunctuation = true }
    self.engine = engine
    self.request = request
    do {
      #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement, options: .duckOthers)
        try session.setActive(true, options: .notifyOthersOnDeactivation)
      #endif
      let input = engine.inputNode
      let format = input.outputFormat(forBus: 0)
      // Without a microphone, the next call would end the app.
      guard format.sampleRate > 0, format.channelCount > 0 else { return ended("failed") }
      input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
        request.append(buffer)
      }
      engine.prepare()
      try engine.start()
    } catch {
      return ended("failed")
    }
    task = recognizer.recognitionTask(with: request) { [weak self] result, error in
      DispatchQueue.main.async {
        guard let self = self, self.request === request else { return }
        if let result = result { self.heard(result.bestTranscription.formattedString) }
        // Silence is also reported as an error, so what was heard simply stays.
        if error != nil || result?.isFinal == true { self.ended() }
      }
    }
  }

  private func heard(_ text: String) {
    guard !text.isEmpty else { return }
    if text.count < latest.count / 2, !latest.hasPrefix(text) {
      earlier += latest + " "
    }
    latest = text
    channel.invokeMethod("heard", arguments: earlier + latest)
  }

  /// Stops the microphone and waits for the last words.
  private func finish() {
    guard let request = request, engine?.isRunning == true else { return ended() }
    stopMicrophone()
    request.endAudio()
    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
      if self?.request === request { self?.ended() }
    }
  }

  private func stopMicrophone() {
    engine?.inputNode.removeTap(onBus: 0)
    engine?.stop()
    engine = nil
    #if os(iOS)
      try? AVAudioSession.sharedInstance().setActive(
        false, options: .notifyOthersOnDeactivation)
    #endif
  }

  private func cancel() {
    isWaiting = false
    if engine != nil { stopMicrophone() }
    request = nil
    task?.cancel()
    task = nil
    earlier = ""
    latest = ""
  }

  // MARK: Reading aloud

  private func speak(_ parts: [String]) {
    last = nil
    synthesizer.stopSpeaking(at: .immediate)
    guard let first = parts.first else { return }
    #if os(iOS)
      try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
      try? AVAudioSession.sharedInstance().setActive(true)
    #endif
    let voice = self.voice(for: first)
    let utterances = parts.map { part -> AVSpeechUtterance in
      let utterance = AVSpeechUtterance(string: part)
      utterance.voice = voice
      return utterance
    }
    last = utterances.last
    for utterance in utterances { synthesizer.speak(utterance) }
  }

  /// These voices are all on the device.
  private func voice(for text: String) -> AVSpeechSynthesisVoice? {
    let device = AVSpeechSynthesisVoice.currentLanguageCode()
    guard let language = NLLanguageRecognizer.dominantLanguage(for: text)?.rawValue,
      !device.hasPrefix(language.prefix(2))
    else { return AVSpeechSynthesisVoice(language: device) }
    return AVSpeechSynthesisVoice(language: language)
      ?? AVSpeechSynthesisVoice.speechVoices().first {
        $0.language.hasPrefix(language.prefix(2))
      }
  }

  func speechSynthesizer(
    _ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance
  ) {
    DispatchQueue.main.async {
      guard utterance === self.last else { return }
      self.last = nil
      self.channel.invokeMethod("spoken", arguments: nil)
    }
  }
}
