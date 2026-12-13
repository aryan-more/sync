import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/draft_gateway.dart';
import '../../core/local_store.dart';
import '../modes/mode_store.dart';
import '../modes/voice_mode.dart';
import '../personalization/personalization_store.dart';
import '../snippets/snippet.dart';
import '../snippets/snippet_store.dart';
import '../workflows/workflow_store.dart';
import 'productivity_gateway.dart';

typedef _Entry = ({
  String id,
  String name,
  String kind,
  Map<String, Object?> content,
  bool owned,
});

class CatalogView extends ConsumerStatefulWidget {
  const CatalogView({super.key});

  @override
  ConsumerState<CatalogView> createState() => _CatalogViewState();
}

class _CatalogViewState extends ConsumerState<CatalogView> {
  String scope = 'Community';
  String query = '';
  String? status;
  bool busy = false;
  List<String> scopes = const ['Community'];
  List<_Entry> entries = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          ref.read(productivityGatewayProvider('catalog')).available) {
        run(load);
      }
    });
  }

  DraftGateway get gateway => ref.read(productivityGatewayProvider('catalog'));

  Future<void> run(Future<void> Function() action) async {
    if (busy || !mounted) return;
    setState(() {
      busy = true;
      status = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) {
        setState(
          () => status = switch (error) {
            GatewayFailure() => error.message,
            FormatException() => error.message,
            _ => 'Could not complete this library action.',
          },
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> load() async {
    final result = await gateway.post({'operation': 'list', 'scope': scope});
    if (!mounted) return;
    if (result is! Map) {
      throw const FormatException('The library returned an invalid list.');
    }
    setState(() {
      scopes = (result['scopes'] as List).cast<String>();
      entries = [
        for (final item in result['entries'] as List)
          (
            id: item['id'] as String,
            name: item['name'] as String,
            kind: item['kind'] as String,
            content: Map<String, Object?>.from(item['content'] as Map),
            owned: item['owned'] == true,
          ),
      ];
    });
  }

  String label(String kind) => switch (kind) {
    'mode' => 'Voice mode',
    'automation' => 'Workflow template',
    'template' => 'Text template',
    _ => 'Vocabulary',
  };

  String preview(_Entry entry) => switch (entry.kind) {
    'mode' => [
      entry.content['description'],
      entry.content['instructions'],
      ...entry.content['words'] as List,
    ].whereType<String>().where((line) => line.isNotEmpty).join('\n'),
    'automation' => [
      for (final item in entry.content['steps'] as List)
        [
          item['kind'],
          item['title'],
          item['body'],
        ].whereType<String>().where((line) => line.isNotEmpty).join(' · '),
    ].join('\n'),
    'template' => entry.content['body'] as String,
    _ => (entry.content['words'] as List).join('\n'),
  };

  Future<bool> review(
    _Entry entry,
    String title,
    String detail,
    String action,
  ) async =>
      await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(title),
          scrollable: true,
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(detail),
              const SizedBox(height: 12),
              SelectableText(preview(entry)),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> publish() async {
    final modes = (await ref.read(modeStoreProvider.future));
    final workflows = (await ref.read(workflowStoreProvider.future));
    final savedModes = (await modes?.read())?.library.custom ?? [];
    final templates = await workflows?.templates() ?? [];
    final phrases =
        await (await ref.read(snippetStoreProvider.future))?.load() ?? [];
    final words =
        (await (await ref.read(
          personalizationStoreProvider.future,
        ))?.load())?.words ??
        [];
    if (!mounted) return;
    final choices = <_Entry>[
      for (final mode in savedModes)
        (
          id: LocalStore.ids.v4(),
          kind: 'mode',
          name: mode.name,
          content: mode.toJson(),
          owned: true,
        ),
      for (final item in templates)
        (
          id: LocalStore.ids.v4(),
          kind: 'automation',
          name: item.name,
          owned: true,
          content: {
            'steps': [
              for (final step in item.actions)
                {
                  'kind': step.kind.name,
                  'title': step.title,
                  'body': step.body,
                },
            ],
          },
        ),
      if (scope != 'Community') ...[
        for (final item in phrases)
          (
            id: LocalStore.ids.v4(),
            kind: 'template',
            name: item.title,
            content: item.toJson(),
            owned: true,
          ),
        if (words.isNotEmpty)
          (
            id: LocalStore.ids.v4(),
            kind: 'vocabulary',
            name: 'Workspace vocabulary',
            content: {'words': words},
            owned: true,
          ),
      ],
    ];
    if (choices.isEmpty) {
      throw const FormatException(
        'Save a mode or workflow template to publish. Team libraries also support vocabulary and text snippets.',
      );
    }
    final chosen = await showDialog<_Entry>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: const Text('Choose a saved template'),
        children: [
          for (final entry in choices)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialog, entry),
              child: Text('${entry.name} · ${label(entry.kind)}'),
            ),
        ],
      ),
    );
    if (chosen == null || !mounted) return;
    final approved = await review(
      chosen,
      'Publish ${chosen.name}?',
      scope == 'Community'
          ? 'People browsing this community can copy the template. Review its content for private details.'
          : 'Members of $scope can browse and copy these details.',
      'Publish',
    );
    if (!approved || !mounted) return;
    await gateway.post({
      'operation': 'publish',
      'scope': scope,
      'id': chosen.id,
      'kind': chosen.kind,
      'name': chosen.name,
      'content': chosen.content,
    });
    await load();
    if (mounted) setState(() => status = 'Template published.');
  }

  Future<void> install(_Entry entry) async {
    if (!await review(
          entry,
          entry.name,
          'Save a local copy of this ${label(entry.kind).toLowerCase()}? Review and edit it before use.',
          'Save a copy',
        ) ||
        !mounted) {
      return;
    }
    switch (entry.kind) {
      case 'mode':
        final mode = VoiceMode.fromJson(
          entry.content,
        ).duplicate(LocalStore.ids.v4());
        final store = await ref.read(modeStoreProvider.future);
        if (store == null) return;
        await store.update(
          (library) => ModeLibrary(
            active: library.active,
            custom: [...library.custom, mode],
          ),
        );
        ref.invalidate(modesProvider);
      case 'automation':
        final actions = [
          for (final step in entry.content['steps'] as List)
            WorkflowAction.parse({
              'kind': step['kind'],
              'title': step['title'],
              'body': step['body'],
            }),
        ];
        await (await ref.read(
          workflowStoreProvider.future,
        ))?.saveTemplate(entry.name, actions);
      case 'template':
        final snippet = Snippet.parse({
          ...entry.content,
          'shortcut': '',
        }, LocalStore.ids.v4());
        await (await ref.read(snippetStoreProvider.future))?.save(snippet);
        ref.invalidate(snippetsProvider);
      case 'vocabulary':
        final words = (entry.content['words'] as List).cast<String>();
        if (words.length > 250 ||
            words.any((word) => word.trim().isEmpty || word.length > 100)) {
          throw const FormatException('This vocabulary list is invalid.');
        }
        final store = await ref.read(personalizationStoreProvider.future);
        await store?.update((current) {
          final merged = {
            for (final word in current.words) word.toLowerCase(): word,
          };
          for (final word in words) {
            merged.putIfAbsent(word.toLowerCase(), () => word);
          }
          if (merged.length > 250) {
            throw const FormatException(
              'Your dictionary can hold up to 250 terms.',
            );
          }
          return current.copyWith(words: merged.values.toList(), enabled: true);
        });
        ref.invalidate(personalizationProvider);
    }
    if (mounted) setState(() => status = 'Saved to this workspace.');
  }

  Future<void> remove(_Entry entry) async {
    if (!await review(
          entry,
          'Remove ${entry.name} from the library?',
          'Members who saved a copy can keep using it.',
          'Remove',
        ) ||
        !mounted) {
      return;
    }
    await gateway.post({'operation': 'remove', 'id': entry.id, 'scope': scope});
    await load();
  }

  @override
  Widget build(BuildContext context) {
    final available = ref
        .watch(productivityGatewayProvider('catalog'))
        .available;
    ref.listen(productivityGatewayProvider('catalog'), (previous, next) {
      if (previous?.available != true && next.available) run(load);
    });
    final filtered = entries.where(
      (entry) => entry.name.toLowerCase().contains(query),
    );
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        if (!available)
          const Text(
            'Shared templates need a configured gateway and cloud access enabled.',
          ),
        if (available) ...[
          DropdownButtonFormField<String>(
            key: ValueKey(scope),
            initialValue: scope,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Library'),
            items: [
              for (final name in scopes)
                DropdownMenuItem(value: name, child: Text(name)),
            ],
            onChanged: busy
                ? null
                : (name) {
                    if (name == null || name == scope) return;
                    setState(() {
                      scope = name;
                      entries = [];
                    });
                    run(load);
                  },
          ),
          const SizedBox(height: 12),
          TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              labelText: 'Search templates',
            ),
            onChanged: (value) =>
                setState(() => query = value.trim().toLowerCase()),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: busy ? null : () => run(publish),
                icon: const Icon(Icons.publish_outlined),
                label: const Text('Publish a template'),
              ),
              OutlinedButton(
                onPressed: busy ? null : () => run(load),
                child: const Text('Refresh library'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (busy) const LinearProgressIndicator(),
          if (status != null) Semantics(liveRegion: true, child: Text(status!)),
          if (filtered.isEmpty && !busy && status == null)
            const Text('No templates match.'),
          for (final entry in filtered)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                entry.kind == 'automation'
                    ? Icons.checklist
                    : Icons.description_outlined,
              ),
              title: Text(entry.name),
              subtitle: Text(label(entry.kind)),
              onTap: busy ? null : () => run(() => install(entry)),
              trailing: entry.owned
                  ? IconButton(
                      tooltip: 'Remove published template',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: busy ? null : () => run(() => remove(entry)),
                    )
                  : const Icon(Icons.chevron_right),
            ),
        ],
      ],
    );
  }
}
