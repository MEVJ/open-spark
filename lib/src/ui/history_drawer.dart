import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../data/models.dart';
import '../platform.dart';
import 'app.dart';
import 'settings_page.dart';
import 'share.dart';
import 'widgets.dart';

/// The menu. It slides in on phones and is always open on computers.
class HistoryDrawer extends StatefulWidget {
  const HistoryDrawer({super.key});

  @override
  State<HistoryDrawer> createState() => _HistoryDrawerState();
}

class _HistoryDrawerState extends State<HistoryDrawer> {
  String _query = '';
  Set<String>? _matches;

  Future<void> _search(String text) async {
    final query = _query = text.trim();
    final found = query.isEmpty
        ? null
        : await AppScope.of(context).search(query);
    // A slower, older search must not overwrite a newer one.
    if (mounted && query == _query) setState(() => _matches = found);
  }

  void _close() {
    if (!isDesktop) Navigator.pop(context);
  }

  static String _section(Chat chat) {
    if (chat.isPinned) return 'Pinned';
    final date = chat.updatedAt;
    final now = DateTime.now();
    final today = DateTime.utc(now.year, now.month, now.day);
    final days = today
        .difference(DateTime.utc(date.year, date.month, date.day))
        .inDays;
    if (days <= 0) return 'Today';
    if (days == 1) return 'Yesterday';
    return days < 7 ? 'Last 7 days' : 'Last 30 days';
  }

  void _actions(Chat chat) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: Icon(
              chat.isPinned ? Icons.push_pin : Icons.push_pin_outlined,
            ),
            title: Text(chat.isPinned ? 'Unpin' : 'Pin'),
            subtitle: chat.isPinned
                ? null
                : Text(
                    'Stays on top and is kept longer than '
                    '${AppDatabase.retention.inDays} days',
                  ),
            onTap: () {
              Navigator.pop(sheet);
              AppScope.of(context).pinChat(chat, !chat.isPinned);
            },
          ),
          ListTile(
            leading: Icon(
              isDesktop ? Icons.save_alt_rounded : Icons.ios_share_rounded,
            ),
            title: Text(isDesktop ? 'Save as Markdown' : 'Share chat'),
            onTap: () {
              Navigator.pop(sheet);
              shareChat(context, chat);
            },
          ),
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: const Text('Rename'),
            onTap: () {
              Navigator.pop(sheet);
              _rename(chat);
            },
          ),
          ListTile(
            leading: const Icon(Icons.delete_outline),
            title: const Text('Delete'),
            onTap: () {
              Navigator.pop(sheet);
              AppScope.of(context).deleteChat(chat);
            },
          ),
        ],
      ),
    ),
  );

  Future<void> _rename(Chat chat) async {
    final state = AppScope.of(context);
    var title = chat.title;
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Rename chat'),
        content: TextFormField(
          initialValue: title,
          autofocus: true,
          onChanged: (value) => title = value,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (saved ?? false) await state.renameChat(chat, title);
  }

  Widget _tile(Chat chat) {
    final state = AppScope.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 1),
      child: ListTile(
        dense: true,
        visualDensity: const VisualDensity(vertical: -2),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        contentPadding: const EdgeInsets.only(left: 12),
        title: Text(
          chat.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w400),
        ),
        selected: identical(chat, state.current),
        selectedTileColor: Theme.of(context).colorScheme.surfaceContainerHigh,
        trailing: IconButton(
          tooltip: 'Chat options',
          icon: const Icon(Icons.more_horiz, size: 20),
          onPressed: () => _actions(chat),
        ),
        onTap: () {
          state.openChat(chat);
          _close();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final grey = Theme.of(context).colorScheme.onSurfaceVariant;
    final matches = _matches;
    final found = state.chats.where(
      (c) => matches == null || matches.contains(c.id),
    );
    final chats = [
      ...found.where((c) => c.isPinned),
      ...found.where((c) => !c.isPinned),
    ];

    final menu = SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 16, 16),
            child: Row(
              spacing: 10,
              children: [
                const AppMark(),
                Text(
                  'Open Spark',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(46),
              ),
              icon: const Icon(Icons.add_rounded, size: 20),
              label: const Text('New chat'),
              onPressed: () {
                state.newChat();
                _close();
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
            child: TextField(
              onChanged: _search,
              decoration: const InputDecoration(
                hintText: 'Search chats',
                prefixIcon: Icon(Icons.search_rounded, size: 20),
                isDense: true,
              ),
            ),
          ),
          Expanded(
            child: chats.isEmpty
                ? Center(
                    child: Text(
                      matches == null ? 'No chats yet' : 'Nothing found',
                      style: TextStyle(color: grey),
                    ),
                  )
                : ListView.builder(
                    itemCount: chats.length,
                    itemBuilder: (context, i) {
                      final section = _section(chats[i]);
                      if (i > 0 && section == _section(chats[i - 1])) {
                        return _tile(chats[i]);
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(
                              left: 22,
                              top: 18,
                              bottom: 6,
                            ),
                            child: Text(
                              section,
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          ),
                          _tile(chats[i]),
                        ],
                      );
                    },
                  ),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.settings_outlined),
            title: const Text('Settings'),
            onTap: () {
              _close();
              Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => const SettingsPage()),
              );
            },
          ),
        ],
      ),
    );
    return isDesktop ? SizedBox(width: 280, child: menu) : Drawer(child: menu);
  }
}
