import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/app_state.dart';
import '../data/background.dart';
import '../data/voice.dart';
import 'app_lock.dart';
import 'chat_page.dart';
import 'provider_form.dart';
import 'theme.dart';

/// Makes [AppState] available to every screen.
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child})
    : super(notifier: state);

  static AppState of(BuildContext context, {bool listen = true}) =>
      (listen
              ? context.dependOnInheritedWidgetOfExactType<AppScope>()
              : context.getInheritedWidgetOfExactType<AppScope>())!
          .notifier!;
}

class ChatApp extends StatefulWidget {
  const ChatApp({super.key, required this.state});

  final AppState state;

  @override
  State<ChatApp> createState() => _ChatAppState();
}

class _ChatAppState extends State<ChatApp> {
  late final AppLifecycleListener _lifecycle;
  late final BackgroundRunner _background;

  @override
  void initState() {
    super.initState();
    voice.load();
    _background = BackgroundRunner(widget.state);
    _lifecycle = AppLifecycleListener(
      // The microphone is never on unless the user sees it.
      onHide: voice.cancelListening,
      onResume: () {
        widget.state.cleanUp();
        widget.state.refreshModels();
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _background.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppScope(
    state: widget.state,
    child: Builder(
      builder: (context) => MaterialApp(
        title: 'Open Spark',
        debugShowCheckedModeBanner: false,
        theme: appTheme(Brightness.light),
        darkTheme: appTheme(Brightness.dark),
        themeMode: AppScope.of(context).themeMode,
        // For screens without an app bar, which otherwise sets this.
        builder: (context, child) => AnnotatedRegion(
          value: Theme.of(context).brightness == Brightness.light
              ? SystemUiOverlayStyle.dark
              : SystemUiOverlayStyle.light,
          child: LockGate(child: child!),
        ),
        home: Builder(
          builder: (context) => AppScope.of(context).providers.isEmpty
              ? const OnboardingPage()
              : const ChatPage(),
        ),
      ),
    ),
  );
}
