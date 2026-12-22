import 'package:material_ui/material_ui.dart';

import '../platform.dart';

/// On computers, pages open beside the menu, which stays.
final bodyNavigator = GlobalKey<NavigatorState>();

/// How wide pages are on computers, like a Mac's settings.
const pageWidth = 720.0;

NavigatorState _navigator(BuildContext context) =>
    (isDesktop ? bodyNavigator.currentState : null) ?? Navigator.of(context);

Route<T> pageRoute<T>(Widget page) => MaterialPageRoute<T>(
  builder: (_) => isDesktop ? PageColumn(child: page) : page,
);

/// Opens [page] over the current one, or beside the menu on computers.
Future<T?> openPage<T>(BuildContext context, Widget page) =>
    _navigator(context).push(pageRoute<T>(page));

/// Closes a sheet or page that [context] belongs to and opens [page] instead.
Future<T?> openPageInstead<T>(BuildContext context, Widget page) {
  if (!isDesktop || bodyNavigator.currentState == null) {
    return Navigator.pushReplacement(context, pageRoute<T>(page));
  }
  Navigator.pop(context);
  return openPage<T>(context, page);
}

/// Closes every page above the chat.
void backToChat(BuildContext context) {
  final body = isDesktop ? bodyNavigator.currentState : null;
  body?.popUntil((route) => route.isFirst);
  Navigator.of(context, rootNavigator: true).popUntil((route) => route.isFirst);
}

/// A page centred in a column of [pageWidth], on the page's own background.
class PageColumn extends StatelessWidget {
  const PageColumn({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Theme.of(context).scaffoldBackgroundColor,
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: pageWidth),
        child: child,
      ),
    ),
  );
}
