import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/app_state.dart';
import '../data/background.dart';
import '../data/database.dart';
import '../data/task_scheduler.dart';
import '../data/voice.dart';
import '../platform.dart';
import 'app_lock.dart';
import 'chat_page.dart';
import 'desktop_shell.dart';
import 'pages.dart';
import 'provider_form.dart';
import 'theme.dart';

/// Makes [AppState] available to every screen.
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({
    super.key,
    required AppState state,
    required this.scheduler,
    required super.child,
  }) : super(notifier: state);

  final TaskScheduler scheduler;

  static TaskScheduler schedulerOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>()!.scheduler;

  static AppState of(BuildContext context, {bool listen = true}) =>
      (listen
              ? context.dependOnInheritedWidgetOfExactType<AppScope>()
              : context.getInheritedWidgetOfExactType<AppScope>())!
          .notifier!;
}

class ChatApp extends StatefulWidget {
  const ChatApp({super.key, required this.state, required this.database});

  final AppState state;
  final AppDatabase database;

  @override
  State<ChatApp> createState() => _ChatAppState();
}

class _ChatAppState extends State<ChatApp> {
  late final AppLifecycleListener _lifecycle;
  late final BackgroundRunner _background;
  late final TaskScheduler _scheduler;
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  final _navigator = GlobalKey<NavigatorState>();
  Brightness? _titleBar;

  /// On Linux the system draws the title bar and has to be told.
  void _matchTitleBar(Brightness brightness) {
    if (!Platform.isLinux || brightness == _titleBar) return;
    _titleBar = brightness;
    const MethodChannel('open_spark/window')
        .invokeMethod<void>('setDark', brightness == Brightness.dark);
  }

  @override
  void initState() {
    super.initState();
    voice.load();
    _background = BackgroundRunner(widget.state);
    _scheduler = TaskScheduler(
      widget.state,
      widget.database,
      onReady: (id, text) => _messenger.currentState?.showSnackBar(
        SnackBar(
          content: Text(text),
          duration: const Duration(seconds: 10),
          // Otherwise a banner with a button stays until it is tapped.
          persist: false,
          action: SnackBarAction(
            label: 'Open',
            onPressed: () {
              _navigator.currentState?.popUntil((route) => route.isFirst);
              bodyNavigator.currentState?.popUntil((route) => route.isFirst);
              widget.state.openChatById(id);
            },
          ),
        ),
      ),
    );
    _background.onStop = _scheduler.stop;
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
    _scheduler.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppScope(
    state: widget.state,
    scheduler: _scheduler,
    child: Builder(
      builder: (context) => MaterialApp(
        title: 'Open Spark',
        scaffoldMessengerKey: _messenger,
        navigatorKey: _navigator,
        debugShowCheckedModeBanner: false,
        theme: appTheme(Brightness.light),
        darkTheme: appTheme(Brightness.dark),
        themeMode: AppScope.of(context).themeMode,
        // For screens without an app bar, which otherwise sets this.
        builder: (context, child) {
          final brightness = Theme.of(context).brightness;
          _matchTitleBar(brightness);
          return AnnotatedRegion(
            value: brightness == Brightness.light
                ? SystemUiOverlayStyle.dark
                : SystemUiOverlayStyle.light,
            child: LockGate(child: child!),
          );
        },
        home: Builder(
          builder: (context) => AppScope.of(context).providers.isEmpty
              ? const OnboardingPage()
              : isDesktop
              ? const DesktopShell()
              : const ChatPage(),
        ),
      ),
    ),
  );
}
