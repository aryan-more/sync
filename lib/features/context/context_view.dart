import 'dart:math' as math;
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../core/local_store.dart';
import 'context_store.dart';

typedef ContextChoice = ({String workspace, ContextEntry item});
typedef ContextPickerArgs = ({String? workspace, String query});

class KnowledgeView extends ConsumerStatefulWidget {
  const KnowledgeView({super.key, this.picker});
  final ContextPickerArgs? picker;

  @override
  ConsumerState<KnowledgeView> createState() => _KnowledgeState();
}

class _KnowledgeState extends ConsumerState<KnowledgeView> {
  List<ContextWorkspace> scopes = [];
  List<ContextEntry> entries = [];
  String? selected;
  late String query = widget.picker?.query ?? '';
  bool loading = true;
  bool failed = false;
  bool get choosing => widget.picker != null;

  @override
  void initState() {
    super.initState();
    Future.microtask(refresh);
  }

  Future<void> refresh() async {
    if (!mounted) return;
    setState(() {
      loading = true;
      failed = false;
    });
    try {
      final store = await ref.read(contextStoreProvider.future);
      if (store == null) throw StateError('No workspace');
      final workspaces = await store.workspaces();
      final id = widget.picker?.workspace ?? selected ?? workspaces.first.id;
      if (!workspaces.any((scope) => scope.id == id)) {
        throw StateError('Unknown context workspace');
      }
      final items = await store.entries(id, hideExpired: choosing);
      if (mounted) {
        setState(() {
          scopes = workspaces;
          selected = id;
          entries = items;
        });
      }
    } catch (_) {
      if (mounted) setState(() => failed = true);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<String?> ask(String title, String label) {
    var value = '';
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          maxLength: 60,
          decoration: InputDecoration(labelText: label),
          onChanged: (text) => value = text,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, value.trim()),
            child: const Text('Create'),
          ),
        ],
      ),
    );
  }

  Future<void> addWorkspace() async {
    final name = await ask('New context workspace', 'Name');
    if (name == null || name.isEmpty || !mounted) return;
    try {
      selected = await (await ref.read(
        contextStoreProvider.future,
      ))?.addWorkspace(name);
      await refresh();
    } catch (_) {
      if (mounted) notice(context, 'Could not create the workspace.');
    }
  }

  Future<void> save(ContextEntry item) async {
    final scope = selected;
    if (scope == null) return;
    final result = await showDialog<ContextEntry>(
      context: context,
      builder: (_) => _ContextForm(item),
    );
    if (result == null || !mounted) return;
    try {
      await (await ref.read(contextStoreProvider.future))?.save(scope, result);
      await refresh();
    } catch (_) {
      if (mounted) notice(context, 'Could not save this context.');
    }
  }

  Future<void> remove(ContextEntry item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete ${item.title}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await (await ref.read(
        contextStoreProvider.future,
      ))?.remove(selected!, item.id);
      await refresh();
    } catch (_) {
      if (mounted) notice(context, 'Could not delete this context.');
    }
  }

  Future<void> attach(ContextEntry item) async {
    if (item.expiredAt(DateTime.now())) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(item.title),
        scrollable: true,
        content: SizedBox(
          width: 520,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(item.source),
              const SizedBox(height: 12),
              SelectableText(item.body),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Use this context'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted && !item.expiredAt(DateTime.now())) {
      context.pop<ContextChoice>((workspace: selected!, item: item));
    }
  }

  Future<void> input(ContextEntry item) => choosing ? attach(item) : save(item);

  Future<void> readClipboard() async {
    try {
      final text = (await Clipboard.getData(
        Clipboard.kTextPlain,
      ))?.text?.trim();
      if (!mounted) return;
      if (text == null || text.isEmpty) throw const FormatException();
      await input(
        ContextEntry(
          LocalStore.ids.v4(),
          'Clipboard text',
          _clip(text),
          kind: ContextKind.clipboard,
          source: 'Clipboard',
        ),
      );
    } catch (_) {
      if (mounted) {
        notice(context, 'The clipboard does not contain usable text.');
      }
    }
  }

  static String _clip(String text) {
    final cap = math.min(4000, text.length);
    if (cap == text.length) return text;
    // Avoid splitting a supplementary character at the boundary.
    final last = text.codeUnitAt(cap - 1);
    return text.substring(0, last >= 0xd800 && last <= 0xdbff ? cap - 1 : cap);
  }

  Future<void> importFile({required bool image}) async {
    try {
      final file = await openFile(
        acceptedTypeGroups: image
            ? [
                const XTypeGroup(
                  label: 'Images',
                  extensions: ['png', 'jpg', 'jpeg'],
                  mimeTypes: ['image/png', 'image/jpeg'],
                  uniformTypeIdentifiers: ['public.png', 'public.jpeg'],
                ),
              ]
            : [
                const XTypeGroup(
                  label: 'Text documents',
                  extensions: ['txt', 'md'],
                  mimeTypes: ['text/plain', 'text/markdown'],
                  uniformTypeIdentifiers: ['public.plain-text'],
                ),
              ],
      );
      if (file == null || !mounted) return;
      if (await file.length() > (image ? 6000000 : 256000)) {
        throw const FormatException('This file exceeds the import size limit.');
      }
      final text = image
          ? await const MethodChannel(
              'app.syphasync/image_text',
            ).invokeMethod<String>(
              'recognizeSelectedImage',
              await file.readAsBytes(),
            )
          : await file.readAsString();
      if (!mounted) return;
      if (text == null || text.trim().isEmpty || text.contains('\u0000')) {
        throw const FormatException('No readable text was found.');
      }
      final name = file.name.length > 100
          ? file.name.substring(0, 100)
          : file.name;
      await input(
        ContextEntry(
          LocalStore.ids.v4(),
          name,
          _clip(text.trim()),
          kind: image ? ContextKind.screenshot : ContextKind.document,
          source: name,
        ),
      );
    } catch (error) {
      if (mounted) {
        notice(
          context,
          error is FormatException
              ? error.message
              : 'Could not read text from the selected file.',
        );
      }
    }
  }

  Future<void> transcript() async {
    final calls = await ref.read(callsProvider.future);
    if (!mounted) return;
    final candidates = rankContext([
      for (final call in calls)
        ContextEntry(
          call.id,
          'Transcript ${MaterialLocalizations.of(context).formatShortDate(call.updated)}',
          _clip(call.text),
          kind: ContextKind.transcript,
          source: 'Saved transcript',
        ),
    ], query);
    final result = await showDialog<ContextEntry>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Select a transcript'),
        children: [
          if (candidates.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('No saved transcripts match.'),
            ),
          for (final item in candidates.take(30))
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, item),
              child: ListTile(
                title: Text(item.title),
                subtitle: Text(
                  item.body,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
        ],
      ),
    );
    if (result == null || !mounted) return;
    await input(
      ContextEntry(
        LocalStore.ids.v4(),
        result.title,
        result.body,
        kind: result.kind,
        source: result.source,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final found = rankContext(entries, query);
    final content = loading
        ? const Center(child: CircularProgressIndicator())
        : failed
        ? Center(
            child: OutlinedButton(
              onPressed: refresh,
              child: const Text('Retry loading context'),
            ),
          )
        : Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  DropdownButtonFormField<String>(
                    key: ValueKey(selected),
                    initialValue: selected,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Context workspace',
                    ),
                    items: [
                      for (final scope in scopes)
                        DropdownMenuItem(
                          value: scope.id,
                          child: Text(scope.name),
                        ),
                    ],
                    onChanged: widget.picker?.workspace != null
                        ? null
                        : (value) {
                            selected = value;
                            refresh();
                          },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    initialValue: query,
                    decoration: const InputDecoration(
                      labelText: 'Find context or project',
                      prefixIcon: Icon(Icons.search),
                    ),
                    onChanged: (value) => setState(() => query = value),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (!choosing)
                        FilledButton.icon(
                          onPressed: () => save(
                            ContextEntry(
                              LocalStore.ids.v4(),
                              '',
                              '',
                              kind: ContextKind.note,
                              source: 'Personal note',
                            ),
                          ),
                          icon: const Icon(Icons.add),
                          label: const Text('Add note'),
                        ),
                      if (!choosing)
                        OutlinedButton(
                          onPressed: addWorkspace,
                          child: const Text('New workspace'),
                        ),
                      OutlinedButton(
                        onPressed: readClipboard,
                        child: const Text('Read clipboard'),
                      ),
                      OutlinedButton(
                        onPressed: () => importFile(image: false),
                        child: const Text('Import text document'),
                      ),
                      OutlinedButton(
                        onPressed: () => importFile(image: true),
                        child: const Text('Read selected image'),
                      ),
                      OutlinedButton(
                        onPressed: () async {
                          try {
                            await transcript();
                          } catch (_) {
                            if (context.mounted) {
                              notice(context, 'Could not load transcripts.');
                            }
                          }
                        },
                        child: const Text('Find transcript'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (found.isEmpty)
                    Text(
                      entries.isEmpty
                          ? 'There is no saved context in this workspace.'
                          : 'No context matches your search.',
                    ),
                  for (final item in found)
                    ListTile(
                      title: Text(item.title),
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.article_outlined),
                      subtitle: Text(
                        [
                          item.kind.label,
                          if (item.project.isNotEmpty) item.project,
                          if (item.expiredAt(DateTime.now())) 'Expired',
                        ].join(' · '),
                      ),
                      onTap: () => input(item),
                      trailing: choosing
                          ? null
                          : IconButton(
                              tooltip: 'Delete context',
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () => remove(item),
                            ),
                    ),
                ],
              ),
            ),
          );
    return choosing
        ? Scaffold(
            appBar: AppBar(title: const Text('Find context')),
            body: SafeArea(child: content),
          )
        : content;
  }
}

class _ContextForm extends StatefulWidget {
  const _ContextForm(this.item);
  final ContextEntry item;
  @override
  State<_ContextForm> createState() => _ContextFormState();
}

class _ContextFormState extends State<_ContextForm> {
  late String title = widget.item.title,
      body = widget.item.body,
      project = widget.item.project;
  late ContextKind kind = widget.item.kind;
  late DateTime? expiry = widget.item.expiresAt;
  String? error;

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Context note'),
    content: SizedBox(
      width: 520,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextFormField(
            initialValue: title,
            maxLength: 100,
            decoration: const InputDecoration(
              labelText: 'Title',
              counterText: '',
            ),
            onChanged: (value) => title = value,
          ),
          const SizedBox(height: 8),
          TextFormField(
            initialValue: project,
            maxLength: 80,
            decoration: const InputDecoration(
              labelText: 'Project (optional)',
              counterText: '',
            ),
            onChanged: (value) => project = value,
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<ContextKind>(
            initialValue: kind,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Type'),
            items: [
              for (final type in {
                kind,
                ContextKind.note,
                ContextKind.vocabulary,
              })
                DropdownMenuItem(value: type, child: Text(type.label)),
            ],
            onChanged: (value) => setState(() => kind = value!),
          ),
          const SizedBox(height: 8),
          TextFormField(
            initialValue: body,
            minLines: 4,
            maxLines: 12,
            maxLength: 4000,
            decoration: const InputDecoration(
              labelText: 'Context text',
              alignLabelWithHint: true,
            ),
            onChanged: (value) => body = value,
          ),
          TextButton.icon(
            onPressed: () async {
              final now = DateTime.now();
              final date = await showDatePicker(
                context: context,
                firstDate: now,
                lastDate: now.add(const Duration(days: 3650)),
                initialDate: expiry != null && expiry!.isAfter(now)
                    ? expiry!
                    : now,
              );
              if (mounted && date != null) {
                setState(
                  () => expiry = DateTime(date.year, date.month, date.day + 1),
                );
              }
            },
            icon: const Icon(Icons.event_outlined),
            label: Text(
              expiry == null
                  ? 'Set expiration'
                  : 'Expires ${MaterialLocalizations.of(context).formatShortDate(expiry!)}',
            ),
          ),
          if (expiry != null)
            TextButton(
              onPressed: () => setState(() => expiry = null),
              child: const Text('Clear expiration'),
            ),
          if (error != null)
            Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          if (title.trim().isEmpty || body.trim().isEmpty) {
            setState(() => error = 'Enter a title and some context.');
            return;
          }
          Navigator.pop(
            context,
            ContextEntry(
              widget.item.id,
              title,
              body,
              kind: kind,
              source: widget.item.source,
              project: project,
              expiresAt: expiry,
            ),
          );
        },
        child: const Text('Save context'),
      ),
    ],
  );
}
