import 'package:material_ui/material_ui.dart';

import 'chat_page.dart';
import 'history_drawer.dart';
import 'pages.dart';

/// On computers the menu stays on the left, and the chat and other pages open
/// beside it.
class DesktopShell extends StatelessWidget {
  const DesktopShell({super.key});

  @override
  Widget build(BuildContext context) => Material(
    child: Row(
      children: [
        const HistoryDrawer(),
        const VerticalDivider(width: 1),
        Expanded(
          // Back goes to the chat, and only then leaves the app.
          child: NavigatorPopHandler(
            onPopWithResult: (_) => bodyNavigator.currentState?.maybePop(),
            child: Navigator(
              key: bodyNavigator,
              onGenerateInitialRoutes: (_, _) => [
                MaterialPageRoute<void>(builder: (_) => const ChatPage()),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
