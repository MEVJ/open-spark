import 'package:material_ui/material_ui.dart';

import '../api/model_card.dart';
import '../api/openai_client.dart';
import '../data/models.dart';
import 'app.dart';
import 'pages.dart';
import 'provider_form.dart';
import 'widgets.dart';

void showModelSheet(BuildContext context) {
  // In the background, in case a server now runs something else.
  AppScope.of(context, listen: false).refreshModels();
  showModalBottomSheet<void>(
    // Over the whole window, menu included.
    useRootNavigator: true,
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => const _ModelSheet(),
  );
}

/// Model and effort together, since one decides the other's options.
class _ModelSheet extends StatelessWidget {
  const _ModelSheet();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final colors = Theme.of(context).colorScheme;
    final chosen = state.selection;
    final efforts = state.card.efforts;
    final effort = efforts.contains(chosen.effort)
        ? chosen.effort
        : Effort.auto;
    final theme = Theme.of(context);

    void choose({String? providerId, String? model, Effort? effort}) =>
        state.select(
          Selection(
            providerId: providerId ?? chosen.providerId,
            model: model ?? chosen.model,
            effort: effort ?? chosen.effort,
          ),
        );

    Widget modelTile(ProviderConfig provider, RemoteModel model) {
      final selected =
          chosen.providerId == provider.id && chosen.model == model.id;
      final sameName = state.models[provider.id]!.where(
        (m) => m.shortName == model.shortName,
      );
      final details = [
        // The full name, if the short one is ambiguous.
        if (sameName.length > 1) model.displayName,
        if (model.contextLength case final length?)
          '${(length / 1024).round()}K context',
      ].join(' · ');
      return ListTile(
        title: Text(model.shortName),
        subtitle: details.isEmpty
            ? null
            : Text(details, style: theme.textTheme.bodySmall),
        selected: selected,
        trailing: Icon(
          selected ? Icons.check_circle_rounded : Icons.circle_outlined,
          color: selected ? colors.primary : colors.outlineVariant,
        ),
        onTap: () => choose(providerId: provider.id, model: model.id),
      );
    }

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          children: [
            for (final provider in state.providers)
              Section(
                title: provider.name,
                children: [
                  if (state.modelErrors[provider.id] case final error?)
                    ListTile(
                      title: Text(error, style: TextStyle(color: colors.error)),
                      trailing: const Icon(Icons.refresh_rounded),
                      onTap: state.refreshModels,
                    )
                  else if (state.models[provider.id] == null)
                    const ListTile(title: Text('Connecting…')),
                  for (final model
                      in state.models[provider.id] ?? const <RemoteModel>[])
                    modelTile(provider, model),
                ],
              ),
            if (state.isDetecting)
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 20),
                child: Text(
                  'Checking available settings…',
                  style: theme.textTheme.bodySmall,
                ),
              ),
            if (efforts.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 8),
                child: Text('Effort', style: theme.textTheme.labelMedium),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final value in efforts)
                    ChoiceChip(
                      label: Text(value.label),
                      selected: value == effort,
                      onSelected: (_) => choose(effort: value),
                    ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 12),
                child: Text(
                  effort.description,
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ],
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                icon: const Icon(Icons.add_rounded, size: 20),
                label: const Text('Add server'),
                onPressed: () =>
                    openPageInstead<void>(context, const ProviderPage()),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
