import 'package:material_ui/material_ui.dart';

import '../data/context.dart';
import 'app.dart';
import '../data/cards.dart';

/// A small circle that fills up with the chat. Tapping it shows the numbers.
class ContextRing extends StatelessWidget {
  const ContextRing({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final used = state.contextUsed;
    if (used == null) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    final share = state.contextShare;
    return IconButton(
      tooltip: share == null
          ? 'Context'
          : 'Context: ${(share * 100).round()}% used',
      onPressed: () => showModalBottomSheet<void>(
        // Over the whole window, menu included.
        useRootNavigator: true,
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (_) => const _ContextSheet(),
      ),
      icon: SizedBox.square(
        dimension: 18,
        child: CircularProgressIndicator(
          value: state.isCompacting ? null : share ?? 0,
          strokeWidth: 3,
          color: (share ?? 0) >= 0.75 ? colors.error : colors.primary,
          backgroundColor: colors.outlineVariant,
        ),
      ),
    );
  }
}

class _ContextSheet extends StatelessWidget {
  const _ContextSheet();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final used = state.contextUsed ?? 0;
    final limit = state.contextLength;
    final share = state.contextShare;
    String count(int n) => formatNumber(n.toDouble(), compact: true);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Context', style: theme.textTheme.titleLarge),
            const SizedBox(height: 12),
            Text(
              limit == null
                  ? 'About ${count(used)} tokens used'
                  : 'About ${count(used)} of ${count(limit)} tokens used '
                        '(${(share! * 100).round()}%)',
              style: theme.textTheme.bodyLarge,
            ),
            if (share != null) ...[
              const SizedBox(height: 10),
              LinearProgressIndicator(
                value: share,
                minHeight: 6,
                borderRadius: BorderRadius.circular(3),
                color: share >= 0.75 ? colors.error : colors.primary,
                backgroundColor: colors.outlineVariant,
              ),
            ],
            const SizedBox(height: 14),
            Text(
              'This is how much of the chat the model can keep in view. '
              'Compacting lets the model sum up the messages so far. You still '
              'see the whole chat, but the model works from the summary, so '
              'small details can get lost.\n\n'
              '${limit == null ? "Your server doesn't say how much fits, so "
                        'compact long chats yourself.' : 'It happens by itself at ${(compactAt * 100).round()}%.'}',
              style: TextStyle(color: colors.onSurfaceVariant, height: 1.45),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: state.canCompact
                  ? () {
                      final messenger = ScaffoldMessenger.of(context);
                      Navigator.pop(context);
                      state.compact().then((error) {
                        if (error != null) {
                          messenger.showSnackBar(
                            SnackBar(content: Text(error)),
                          );
                        }
                      });
                    }
                  : null,
              child: const Text('Compact now'),
            ),
          ],
        ),
      ),
    );
  }
}
