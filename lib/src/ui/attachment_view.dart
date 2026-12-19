import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../data/models.dart';

/// A photo thumbnail, or a card for a document.
class AttachmentView extends StatelessWidget {
  const AttachmentView(
    this.attachment, {
    super.key,
    this.photoSize = 74,
    this.crop = true,
    this.onRemove,
  });

  final Attachment attachment;
  final double photoSize;

  /// Whether a photo is cut to a square of [photoSize].
  final bool crop;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final a = attachment;

    Widget picture(Uint8List bytes, double width, double height) =>
        Image.memory(
          bytes,
          width: width,
          height: height,
          fit: BoxFit.cover,
          alignment: Alignment.topCenter,
          cacheWidth: (width * 2 * MediaQuery.devicePixelRatioOf(context))
              .round(),
          gaplessPlayback: true,
          semanticLabel: a.name,
        );

    final content = a.isPhoto
        ? crop
              ? picture(a.images.first, photoSize, photoSize)
              : ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: photoSize,
                    maxHeight: photoSize,
                  ),
                  child: Image.memory(
                    a.images.first,
                    gaplessPlayback: true,
                    semanticLabel: a.name,
                  ),
                )
        : Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: a.images.isEmpty
                      ? Container(
                          width: 40,
                          height: 52,
                          color: colors.surfaceContainerHighest,
                          child: Icon(
                            Icons.description_outlined,
                            color: colors.onSurfaceVariant,
                          ),
                        )
                      : picture(a.images.first, 40, 52),
                ),
                const SizedBox(width: 12),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 170),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        a.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall,
                      ),
                      Text(a.description, style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
                SizedBox(width: onRemove == null ? 8 : 24),
              ],
            ),
          );

    final card = Material(
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: colors.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute<void>(builder: (_) => _Viewer(a)),
        ),
        child: content,
      ),
    );
    if (onRemove == null) return card;
    return Stack(
      children: [
        card,
        Positioned(
          top: 0,
          right: 0,
          child: IconButton(
            tooltip: 'Remove ${a.name}',
            style: IconButton.styleFrom(
              minimumSize: const Size.square(36),
              padding: EdgeInsets.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: onRemove,
            icon: CircleAvatar(
              radius: 10,
              backgroundColor: colors.inverseSurface,
              child: Icon(
                Icons.close_rounded,
                size: 14,
                color: colors.onInverseSurface,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Shows exactly what the model was given.
class _Viewer extends StatelessWidget {
  const _Viewer(this.attachment);

  final Attachment attachment;

  @override
  Widget build(BuildContext context) {
    final lines = attachment.text?.split('\n');
    return Scaffold(
      appBar: AppBar(
        title: Text(attachment.name, overflow: TextOverflow.ellipsis),
      ),
      body: lines != null
          ? ListView.builder(
              padding: const EdgeInsets.all(20),
              itemCount: lines.length,
              itemBuilder: (context, i) =>
                  Text(lines[i], style: Theme.of(context).textTheme.bodyMedium),
            )
          : PageView(
              children: [
                for (final image in attachment.images)
                  InteractiveViewer(
                    maxScale: 5,
                    child: Center(child: Image.memory(image)),
                  ),
              ],
            ),
    );
  }
}
