import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api/openai_client.dart';
import '../data/app_state.dart';
import '../data/attachments.dart';
import '../data/models.dart';
import 'app.dart';
import 'pages.dart';
import 'widgets.dart';

/// Asks for a name. Returns null if the user cancels or leaves it empty.
Future<String?> askForName(
  BuildContext context, {
  required String title,
  String name = '',
  String hint = '',
}) async {
  final saved = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text(title),
      content: TextFormField(
        initialValue: name,
        autofocus: true,
        decoration: InputDecoration(hintText: hint),
        onChanged: (value) => name = value,
        onFieldSubmitted: (_) => Navigator.pop(dialog, true),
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
  return (saved ?? false) && name.trim().isNotEmpty ? name.trim() : null;
}

/// [onCreated] runs before the new project opens.
Future<void> createProject(
  BuildContext context, {
  required VoidCallback onCreated,
}) async {
  final state = AppScope.of(context, listen: false);
  final navigator = Navigator.of(context);
  final name = await askForName(
    context,
    title: 'New project',
    hint: 'House move',
  );
  if (name == null) return;
  final project = Project(id: newId(), name: name);
  await state.saveProject(project);
  onCreated();
  await navigator.push(pageRoute<void>(ProjectPage(id: project.id)));
}

/// Lets the user move [chat] into a project, or out of it.
void chooseProject(BuildContext context, Chat chat) =>
    showModalBottomSheet<void>(
      // Over the whole window, menu included.
      useRootNavigator: true,
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) {
        final state = AppScope.of(sheet);
        ListTile option(String name, IconData icon, Project? project) =>
            ListTile(
              leading: Icon(icon),
              title: Text(name),
              trailing: chat.projectId == project?.id
                  ? const Icon(Icons.check_rounded)
                  : null,
              onTap: () {
                Navigator.pop(sheet);
                state.moveChat(chat, project);
              },
            );
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheet).height * 0.7,
            ),
            child: ListView(
              shrinkWrap: true,
              children: [
                option('No project', Icons.chat_bubble_outline, null),
                for (final p in state.projects)
                  option(p.name, Icons.folder_outlined, p),
              ],
            ),
          ),
        );
      },
    );

/// A project's instructions, files and chats.
class ProjectPage extends StatefulWidget {
  const ProjectPage({super.key, required this.id});

  final String id;

  @override
  State<ProjectPage> createState() => _ProjectPageState();
}

class _ProjectPageState extends State<ProjectPage> {
  late final _instructions = TextEditingController(
    text: AppScope.of(
      context,
      listen: false,
    ).projectOf(widget.id)?.instructions,
  );
  List<ProjectFile>? _files;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load();
  }

  Future<void> _load() async {
    final state = AppScope.of(context);
    final project = state.projectOf(widget.id);
    if (project == null) return;
    final files = await state.projectFiles(project);
    if (mounted) setState(() => _files = files);
  }

  @override
  void dispose() {
    _instructions.dispose();
    super.dispose();
  }

  Future<void> _add(
    Project project,
    Future<List<XFile>> Function() pick, {
    bool isPhoto = false,
  }) async {
    final state = AppScope.of(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    void say(String text) =>
        messenger.showSnackBar(SnackBar(content: Text(text)));
    final List<XFile> files;
    try {
      files = await pick();
    } on PlatformException {
      say("The file couldn't be opened.");
      return;
    }
    for (final file in files) {
      try {
        final read = await readAttachment(
          file,
          isPhoto: isPhoto,
          forProject: true,
        );
        await state.addProjectFile(project, read);
        if (read.pageCount case final count? when count > read.images.length) {
          say(
            'Only the first ${read.images.length} of $count pages were read.',
          );
        }
      } on AttachmentException catch (e) {
        say(e.message);
      } on ApiException catch (e) {
        say("${file.name} couldn't be added: ${e.message}");
      }
    }
  }

  Future<void> _delete(AppState state, Project project) async {
    final navigator = Navigator.of(context);
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('Delete ${project.name}?'),
        content: const Text(
          'Its instructions and files are deleted from the app. Its chats '
          'stay in your history.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (!(sure ?? false)) return;
    navigator.pop();
    await state.deleteProject(project);
  }

  static String _describe(ProjectFile file) {
    final words = file.length ~/ 6;
    final size = words < 1000
        ? 'About $words words'
        : 'About ${words ~/ 1000},000 words';
    return file.pages == null
        ? size
        : '${file.pages == 1 ? '1 page' : '${file.pages} pages'} · $size';
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final project = state.projectOf(widget.id);
    if (project == null) return const Scaffold();
    final files = _files ?? const <ProjectFile>[];
    final chats = [
      for (final c in state.chats)
        if (c.projectId == project.id) c,
    ];
    final reading = state.reading?.projectId == project.id
        ? state.reading
        : null;

    void open(VoidCallback show) {
      backToChat(context);
      show();
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(project.name, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'Rename project',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () async {
              final name = await askForName(
                context,
                title: 'Rename project',
                name: project.name,
              );
              final now = state.projectOf(project.id);
              if (name == null || now == null) return;
              await state.saveProject(
                Project(id: now.id, name: name, instructions: now.instructions),
              );
            },
          ),
          IconButton(
            tooltip: 'Delete project',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _delete(state, project),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            FilledButton.icon(
              icon: const Icon(Icons.add_rounded, size: 20),
              label: const Text('New chat in this project'),
              onPressed: () => open(() => state.newChat(project: project)),
            ),
            const SizedBox(height: 24),
            Labeled(
              'Instructions',
              note: 'For every chat in the project',
              child: TextField(
                controller: _instructions,
                minLines: 3,
                maxLines: 10,
                decoration: const InputDecoration(
                  hintText: 'We are moving in March. Keep answers short.',
                ),
                onChanged: (text) => state.saveProject(
                  Project(
                    id: project.id,
                    name: project.name,
                    instructions: text.trim(),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Section(
              title: 'Files',
              children: [
                for (final file in files)
                  ListTile(
                    leading: const Icon(Icons.description_outlined),
                    title: Text(
                      file.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(_describe(file)),
                    trailing: IconButton(
                      tooltip: 'Remove file',
                      icon: const Icon(Icons.close_rounded, size: 20),
                      onPressed: () => state.deleteProjectFile(file),
                    ),
                  ),
                if (reading != null)
                  ListTile(
                    leading: const SizedBox.square(
                      dimension: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    title: Text(
                      reading.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      'Your model is reading page ${reading.page} of '
                      '${reading.pages}',
                    ),
                    trailing: TextButton(
                      onPressed: reading.cancel.cancel,
                      child: const Text('Stop'),
                    ),
                  ),
                ListTile(
                  leading: const Icon(Icons.note_add_outlined),
                  title: const Text('Add files'),
                  subtitle: const Text(
                    'PDF, Word or text. Your model reads PDF pages once, the '
                    'first 30 of each file.',
                  ),
                  enabled: state.reading == null,
                  onTap: () => _add(project, pickDocuments),
                ),
                ListTile(
                  leading: const Icon(Icons.add_photo_alternate_outlined),
                  title: const Text('Add photos of pages'),
                  enabled: state.reading == null,
                  onTap: () => _add(project, pickPhotos, isPhoto: true),
                ),
              ],
            ),
            if (chats.isNotEmpty)
              Section(
                title: 'Chats',
                children: [
                  for (final chat in chats)
                    ListTile(
                      title: Text(
                        chat.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => open(() => state.openChat(chat)),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
