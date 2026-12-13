import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../app/theme.dart';
import '../../core/draft_gateway.dart';
import '../../core/local_store.dart';
import '../context/context_store.dart';
import '../context/context_view.dart';
import 'memory_store.dart';

class MemoryView extends ConsumerStatefulWidget {
  const MemoryView({super.key, this.picker, this.seed});
  final ContextPickerArgs? picker;
  final String? seed;
  @override
  ConsumerState<MemoryView> createState() => _MemoryViewState();
}

class _MemoryViewState extends ConsumerState<MemoryView> {
  late final query = TextEditingController(text: widget.picker?.query ?? '');
  List<ContextWorkspace> workspaces = [];
  List<MemoryEntry> entries = [];
  MemorySettings settings = (enabled: false, retention: 30);
  ({String model, List<double> vector})? cloudQuery;
  String? workspace;
  bool loading = true;
  bool busy = false;
  bool failed = false;
  bool get selecting => widget.picker != null;
  bool get standalone => selecting || widget.seed != null;

  @override
  void initState() {
    super.initState();
    Future.microtask(refresh);
  }

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  Future<MemoryStore> store() async {
    final result = await ref.read(memoryStoreProvider.future);
    if (result == null) throw StateError('No memory workspace');
    return result;
  }

  Future<void> refresh() async {
    if (!mounted) return;
    setState(() {
      loading = true;
      failed = false;
      cloudQuery = null;
    });
    try {
      final (data, contexts) = (
        await store(),
        (await ref.read(contextStoreProvider.future))!,
      );
      final scopes = await contexts.workspaces();
      final active = widget.picker?.workspace ?? workspace ?? scopes.first.id;
      if (scopes.every((scope) => scope.id != active)) {
        throw StateError('Unknown workspace');
      }
      final preferences = await data.settings();
      final records = selecting && !preferences.enabled
          ? <MemoryEntry>[]
          : await data.load(active, current: selecting);
      if (mounted) {
        setState(() {
          workspaces = scopes;
          workspace = active;
          settings = preferences;
          entries = records;
        });
      }
    } catch (_) {
      if (mounted) setState(() => failed = true);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<bool> perform(
    Future<void> Function(MemoryStore) action, {
    bool reload = true,
  }) async {
    if (busy || !mounted) return false;
    setState(() => busy = true);
    try {
      await action(await store());
      if (mounted && reload) await refresh();
      return true;
    } catch (error) {
      if (mounted) {
        notice(context, switch (error) {
          FormatException() => error.message,
          GatewayFailure() => error.message,
          _ => 'Could not update memory. Try again.',
        });
      }
      return false;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<bool> review(String title, String text, String button) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          title: Text(title),
          content: SizedBox(width: 490, child: SelectableText(text)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(button),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> edit([MemoryEntry? entry, String? seed]) async {
    final scope = workspace!;
    final initial =
        entry ??
        MemoryEntry(
          ContextEntry(
            LocalStore.ids.v4(),
            '',
            String.fromCharCodes((seed ?? '').runes.take(3900)),
            kind: ContextKind.memory,
            source: seed == null ? 'Manual entry' : 'Transcript draft',
            expiresAt: settings.retention == 0
                ? null
                : DateTime.now().add(Duration(days: settings.retention)),
          ),
          MemoryCategory.reference,
        );
    final result = await showDialog<MemoryEntry>(
      context: context,
      builder: (_) => _MemoryForm(initial),
    );
    if (result == null || !mounted) return;
    final saved = await perform((data) => data.save(scope, [result]));
    if (saved && seed != null && mounted && context.canPop()) context.pop();
  }

  Future<void> select(MemoryEntry entry) async {
    final item = entry.context;
    if (item.expiredAt(DateTime.now())) return;
    if (await review(
          item.title,
          '${item.source}\n\n${item.body}',
          'Use this memory',
        ) &&
        mounted &&
        settings.enabled &&
        !item.expiredAt(DateTime.now())) {
      context.pop<ContextChoice>((workspace: workspace!, item: item));
    }
  }

  Future<void> change(MemorySettings newSettings) async {
    await perform((data) async {
      await data.setSettings(newSettings);
      if (mounted) ref.invalidate(memorySettingsProvider);
    });
  }

  Future<void> importRecords() async {
    final scope = workspace!;
    try {
      final contents = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
      if (!mounted) return;
      if (contents == null || contents.length > 1000000) {
        throw const FormatException('Copy a valid memory export first.');
      }
      final value = jsonDecode(contents);
      if (value is! Map ||
          value['version'] != 1 ||
          value['memories'] is! List ||
          (value['memories'] as List).length > 10000) {
        throw const FormatException('Choose a Sypha Sync memory export.');
      }
      final records = [
        for (final item in value['memories'] as List)
          MemoryEntry.parse(item, LocalStore.ids.v4()),
      ];
      if (!await review(
            'Import memories?',
            'Add ${records.length} memories to this workspace?',
            'Import',
          ) ||
          !mounted) {
        return;
      }
      await perform((data) => data.save(scope, records));
    } catch (error) {
      if (mounted) {
        notice(
          context,
          error is FormatException
              ? error.message
              : 'Could not import the memory export.',
        );
      }
    }
  }

  Future<void> exportRecords() async {
    if (!await review(
          'Copy memory export?',
          'The JSON contains private memory text, expiration and source labels from this workspace.',
          'Copy export',
        ) ||
        !mounted) {
      return;
    }
    await perform((_) async {
      final encoded = jsonEncode({
        'version': 1,
        'memories': entries.map((item) => item.toJson()).toList(),
      });
      if (utf8.encode(encoded).length > 700000) {
        throw const FormatException(
          'This workspace is too large for a clipboard export.',
        );
      }
      await Clipboard.setData(ClipboardData(text: encoded));
      if (mounted) notice(context, 'Memory export copied');
    }, reload: false);
  }

  Future<void> index(MemoryEntry item) async {
    final gateway = ref.read(embeddingGatewayProvider);
    final scope = workspace!;
    if (!await review(
          'Create a cloud embedding?',
          'This sends the following text to the embedding provider.\n\n${item.indexText}',
          'Create embedding',
        ) ||
        !mounted) {
      return;
    }
    await perform((data) async {
      final result = await embedMemory(gateway, item.indexText);
      await data.index(scope, item, result);
    });
  }

  Future<void> searchCloud() async {
    final gateway = ref.read(embeddingGatewayProvider);
    final value = query.text.trim();
    if (value.isEmpty) return;
    if (!await review(
          'Search with cloud embeddings?',
          'This sends the search phrase to the embedding provider.\n\n$value',
          'Search',
        ) ||
        !mounted) {
      return;
    }
    await perform((_) async {
      final result = await embedMemory(gateway, value);
      if (mounted && query.text.trim() == value) {
        setState(() => cloudQuery = result);
      }
    }, reload: false);
  }

  Future<void> remove(MemoryEntry item) async {
    final scope = workspace!;
    if (await review('Delete memory?', item.context.title, 'Delete')) {
      await perform((data) => data.remove(scope, item.context.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final gateway = ref.watch(embeddingGatewayProvider);
    final now = DateTime.now();
    final results = searchMemories(
      selecting
          ? entries.where((item) => !item.context.expiredAt(now)).toList()
          : entries,
      query.text,
      cloudQuery: cloudQuery,
    );
    final content = loading
        ? const Center(child: CircularProgressIndicator())
        : failed
        ? Center(
            child: OutlinedButton(
              onPressed: refresh,
              child: const Text('Retry loading memory'),
            ),
          )
        : selecting && !settings.enabled
        ? const Center(child: Text('Memory suggestions are turned off.'))
        : Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  if (!selecting) ...[
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: settings.enabled,
                      title: const Text('Allow memory suggestions'),
                      subtitle: const Text(
                        'Approved memories can be found in the writing assistant. Nothing is saved automatically.',
                      ),
                      onChanged: busy
                          ? null
                          : (value) => change((
                              enabled: value,
                              retention: settings.retention,
                            )),
                    ),
                    DropdownButtonFormField<int>(
                      key: ValueKey(settings.retention),
                      initialValue: settings.retention,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Expiration for new memories',
                      ),
                      items: [
                        for (final days in [7, 30, 90, 0])
                          DropdownMenuItem(
                            value: days,
                            child: Text(
                              days == 0 ? 'Keep until deleted' : '$days days',
                            ),
                          ),
                      ],
                      onChanged: busy
                          ? null
                          : (value) => change((
                              enabled: settings.enabled,
                              retention: value!,
                            )),
                    ),
                    const SizedBox(height: 12),
                  ],
                  DropdownButtonFormField<String>(
                    key: ValueKey(workspace),
                    initialValue: workspace,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Memory workspace',
                    ),
                    items: [
                      for (final item in workspaces)
                        DropdownMenuItem(
                          value: item.id,
                          child: Text(
                            item.name,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: busy || widget.picker?.workspace != null
                        ? null
                        : (value) {
                            workspace = value;
                            refresh();
                          },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: query,
                    decoration: const InputDecoration(
                      labelText: 'Search memories',
                      prefixIcon: Icon(Icons.search),
                    ),
                    onChanged: (_) => setState(() => cloudQuery = null),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (!selecting)
                        FilledButton.icon(
                          onPressed: busy
                              ? null
                              : () => edit(null, widget.seed),
                          icon: const Icon(Icons.add),
                          label: Text(
                            widget.seed == null
                                ? 'New memory'
                                : 'Review text to remember',
                          ),
                        ),
                      if (!selecting)
                        OutlinedButton(
                          onPressed: busy ? null : importRecords,
                          child: const Text('Import memories'),
                        ),
                      if (!selecting)
                        OutlinedButton(
                          onPressed: busy || entries.isEmpty
                              ? null
                              : exportRecords,
                          child: const Text('Copy export'),
                        ),
                      if (gateway.available &&
                          entries.any((item) => item.cloud.isNotEmpty))
                        OutlinedButton(
                          onPressed: busy || query.text.trim().isEmpty
                              ? null
                              : searchCloud,
                          child: const Text('Cloud semantic search'),
                        ),
                      if (!selecting &&
                          entries.any((entry) => entry.context.expiredAt(now)))
                        TextButton(
                          onPressed: busy
                              ? null
                              : () async {
                                  final scope = workspace!;
                                  if (await review(
                                    'Delete expired memories?',
                                    'This deletes expired records only from the selected workspace.',
                                    'Delete expired',
                                  )) {
                                    await perform((data) async {
                                      await data.purgeExpired(scope);
                                    });
                                  }
                                },
                          child: const Text('Delete expired'),
                        ),
                    ],
                  ),
                  if (busy) const LinearProgressIndicator(),
                  const SizedBox(height: 16),
                  if (results.isEmpty)
                    Text(
                      entries.isEmpty
                          ? 'No memories have been saved here.'
                          : 'No memories match your search.',
                    ),
                  for (final entry in results)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.bookmark_border),
                      title: Text(entry.context.title),
                      subtitle: Text(
                        [
                          entry.category.label,
                          if (entry.context.expiredAt(now)) 'Expired',
                          if (entry.cloud.isNotEmpty) 'Cloud indexed',
                        ].join(' · '),
                      ),
                      onTap: busy
                          ? null
                          : selecting
                          ? () => select(entry)
                          : () => edit(entry),
                      trailing: selecting
                          ? null
                          : PopupMenuButton<String>(
                              enabled: !busy,
                              tooltip: 'Actions for ${entry.context.title}',
                              onSelected: (action) => action == 'index'
                                  ? index(entry)
                                  : remove(entry),
                              itemBuilder: (_) => [
                                if (gateway.available &&
                                    !entry.context.expiredAt(now))
                                  const PopupMenuItem(
                                    value: 'index',
                                    child: Text('Create cloud embedding'),
                                  ),
                                const PopupMenuItem(
                                  value: 'delete',
                                  child: Text('Delete memory'),
                                ),
                              ],
                            ),
                    ),
                ],
              ),
            ),
          );
    return standalone
        ? Scaffold(
            appBar: AppBar(
              title: Text(selecting ? 'Find memory' : 'Remember text'),
            ),
            body: SafeArea(child: content),
          )
        : content;
  }
}

class _MemoryForm extends StatefulWidget {
  const _MemoryForm(this.item);
  final MemoryEntry item;
  @override
  State<_MemoryForm> createState() => _MemoryFormState();
}

class _MemoryFormState extends State<_MemoryForm> {
  late String title = widget.item.context.title,
      body = widget.item.context.body,
      source = widget.item.context.source;
  late MemoryCategory category = widget.item.category;
  late DateTime? expiry = widget.item.context.expiresAt;
  String? error;

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Review memory'),
    content: SizedBox(
      width: 500,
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
          DropdownButtonFormField<MemoryCategory>(
            initialValue: category,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Category'),
            items: [
              for (final item in MemoryCategory.values)
                DropdownMenuItem(
                  value: item,
                  child: Text(item.label, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (value) => setState(() => category = value!),
          ),
          const SizedBox(height: 8),
          TextFormField(
            initialValue: body,
            minLines: 4,
            maxLines: 10,
            maxLength: 4000,
            decoration: const InputDecoration(
              labelText: 'Memory text',
              alignLabelWithHint: true,
            ),
            onChanged: (value) => body = value,
          ),
          TextFormField(
            initialValue: source,
            maxLength: 180,
            decoration: const InputDecoration(
              labelText: 'Source reference',
              counterText: '',
            ),
            onChanged: (value) => source = value,
          ),
          TextButton.icon(
            onPressed: () async {
              final now = DateTime.now();
              final date = await showDatePicker(
                context: context,
                firstDate: now,
                lastDate: now.add(const Duration(days: 3650)),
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
              child: const Text('Keep until deleted'),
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
            setState(() => error = 'Enter a title and the text to remember.');
            return;
          }
          Navigator.pop(
            context,
            MemoryEntry(
              ContextEntry(
                widget.item.context.id,
                title,
                body,
                kind: ContextKind.memory,
                source: source,
                expiresAt: expiry,
              ),
              category,
            ),
          );
        },
        child: const Text('Save memory'),
      ),
    ],
  );
}
