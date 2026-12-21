import 'package:material_ui/material_ui.dart';

import '../data/question.dart';

/// The model's question with an answer on each button, and a last one for
/// everything else.
class QuestionCard extends StatelessWidget {
  const QuestionCard(
    this.question, {
    super.key,
    required this.onAnswer,
    required this.onType,
  });

  final Question question;
  final ValueChanged<String> onAnswer;
  final VoidCallback onType;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    Widget choice(String text, VoidCallback onTap, {IconData? icon}) => Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Material(
        color: icon == null ? colors.surface : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: colors.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            child: Row(
              spacing: 10,
              children: [
                Expanded(
                  child: Text(
                    text,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: icon == null ? FontWeight.w500 : null,
                      color: icon == null ? null : colors.onSurfaceVariant,
                    ),
                  ),
                ),
                Icon(
                  icon ?? Icons.chevron_right_rounded,
                  size: 18,
                  color: colors.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return Container(
      margin: const EdgeInsets.only(top: 8, bottom: 4),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.primary),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(question.text, style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          for (final option in question.options)
            choice(option, () => onAnswer(option)),
          choice('Type something else…', onType, icon: Icons.edit_outlined),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => onAnswer(decideForMe),
              child: const Text('Decide for me'),
            ),
          ),
        ],
      ),
    );
  }
}
