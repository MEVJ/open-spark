import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:material_ui/material_ui.dart';

import '../data/cards.dart';
import 'cards.dart';
import 'copy_button.dart';
import 'link.dart';

/// Renders a model's Markdown. Nothing in it can trigger a network request by
/// itself: images show as their address, and links ask before they open.
class MarkdownView extends StatelessWidget {
  const MarkdownView(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final body = theme.textTheme.bodyLarge!;
    TextStyle heading(double size) => body.copyWith(
      fontSize: size,
      height: 1.35,
      letterSpacing: -0.2,
      fontWeight: FontWeight.w600,
    );
    return GptMarkdownTheme(
      gptThemeData: GptMarkdownThemeData(
        brightness: theme.brightness,
        h1: heading(22),
        h2: heading(20),
        h3: heading(18),
        h4: heading(17),
        h5: heading(16),
        h6: heading(16),
        linkColor: colors.primary,
        hrLineColor: colors.outlineVariant,
        autoAddDividerLineAfterH1: false,
      ),
      child: GptMarkdown(
        fenceCards(text),
        style: body,
        styleSheet: GptMarkdownStyleSheet(
          inlineCode: InlineCodeStyle(
            backgroundColor: colors.surfaceContainerHigh,
            borderColor: Colors.transparent,
            fontSizeFactor: 0.9,
          ),
          list: ListStyle(
            bulletSize: 5,
            bulletColor: colors.onSurfaceVariant,
            markerTextStyle: body.copyWith(color: colors.onSurfaceVariant),
          ),
          table: TableStyle(
            borderColor: colors.outlineVariant,
            borderRadius: const Radius.circular(10),
            // A colour here would show outside the rounded corners.
            headerBackground: Colors.transparent,
            headerTextStyle: body.copyWith(fontWeight: FontWeight.w600),
            cellPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 8,
            ),
          ),
        ),
        // Raw HTML could also reference remote content.
        html: false,
        imageBuilder: (context, url, width, height) => _BlockedImage(url),
        codeBuilder: (context, language, code, closed) {
          if (closed) {
            final cards = CardData.parseAll(language, code);
            if (cards.isNotEmpty) {
              return Column(children: [for (final c in cards) DataCard(c)]);
            }
            if (const {'chart', 'weather'}.contains(language.trim())) {
              return UnreadableCard(language.trim(), code);
            }
          } else if (const {'chart', 'weather'}.contains(language.trim())) {
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text('Drawing…'),
            );
          }
          return CodeBlock(language: language, code: code);
        },
        onLinkTap: (url, title) => showLink(context, url),
      ),
    );
  }
}

class _BlockedImage extends StatelessWidget {
  const _BlockedImage(this.url);

  final String url;

  @override
  Widget build(BuildContext context) => Text(
    'Image not loaded: $url',
    maxLines: 2,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      fontSize: 13,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );
}

/// Stands for a chart that the model got wrong. Its data shows when tapped.
class UnreadableCard extends StatefulWidget {
  const UnreadableCard(this.kind, this.code, {super.key});

  final String kind;
  final String code;

  @override
  State<UnreadableCard> createState() => _UnreadableCardState();
}

class _UnreadableCardState extends State<UnreadableCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final grey = Theme.of(context).colorScheme.onSurfaceVariant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => setState(() => _open = !_open),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              spacing: 10,
              children: [
                Icon(Icons.bar_chart_rounded, size: 18, color: grey),
                Expanded(
                  child: Text(
                    'The model made a mistake in this ${widget.kind}',
                    style: TextStyle(fontSize: 14, color: grey),
                  ),
                ),
                Icon(
                  _open ? Icons.expand_less : Icons.expand_more,
                  size: 18,
                  color: grey,
                ),
              ],
            ),
          ),
        ),
        if (_open) CodeBlock(language: widget.kind, code: widget.code),
      ],
    );
  }
}

class CodeBlock extends StatelessWidget {
  const CodeBlock({super.key, required this.language, required this.code});

  final String language;
  final String code;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = code.trimRight();
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 8),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.only(left: 14, right: 4),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: colors.outlineVariant)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    language.isEmpty ? 'text' : language,
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                ),
                CopyButton(text, label: 'Copy'),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(14),
            child: Text(
              text,
              style: TextStyle(
                fontFamily: 'JetBrainsMono',
                package: 'gpt_markdown',
                fontSize: 13.5,
                height: 1.5,
                color: colors.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
