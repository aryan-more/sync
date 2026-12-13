import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../app/theme.dart';
import '../../core/draft_gateway.dart';
import '../../core/local_store.dart';
import 'snippet.dart';
import 'snippet_store.dart';

class SnippetsView extends ConsumerStatefulWidget {
  const SnippetsView({
    super.key,
    this.insertion = false,
    this.selection = '',
    this.initialCommand = '',
  });
  final bool insertion;
  final String selection, initialCommand;
  @override
  ConsumerState<SnippetsView> createState() => _SnippetsState();
}

class _SnippetsState extends ConsumerState<SnippetsView> {
  late String query = widget.initialCommand;
  bool voiceMatch = false;
  bool busy = false;
  List<String> teams = [];
  List<TeamSnippet> shared = [];

  Future<void> perform(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
    } catch (error) {
      if (mounted) {
        notice(context, switch (error) {
          FormatException() => error.message,
          GatewayFailure() => error.message,
          _ => 'Could not update snippets. Try again.',
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> edit(Snippet initial) async {
    final result = await showDialog<Snippet>(
      context: context,
      builder: (_) => _SnippetForm(initial),
    );
    if (result == null || !mounted) return;
    await perform(() async {
      await (await ref.read(snippetStoreProvider.future))?.save(result);
      if (mounted) ref.invalidate(snippetsProvider);
    });
  }

  Future<void> remove(Snippet snippet) async {
    if (!await confirm(
      'Delete ${snippet.title}?',
      'The snippet will be removed from this device.',
    )) {
      return;
    }
    if (!mounted) return;
    await perform(() async {
      await (await ref.read(snippetStoreProvider.future))?.delete(snippet.id);
      if (mounted) ref.invalidate(snippetsProvider);
    });
  }

  Future<void> importSnippet() async {
    try {
      final data = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
      if (data == null || data.length > 16000) throw const FormatException();
      if (mounted) {
        await edit(Snippet.parse(jsonDecode(data), LocalStore.ids.v4()));
      }
    } catch (_) {
      if (mounted) {
        notice(context, 'Copy a valid snippet export to the clipboard first.');
      }
    }
  }

  Future<void> copy(String text, String message) async {
    await perform(() async {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) notice(context, message);
    });
  }

  Future<bool> confirm(String title, String message) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Continue'),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> dictate() async {
    final command = await context.push<String>('/dictate-intent');
    if (!mounted || command == null) return;
    setState(() {
      query = command;
      voiceMatch = true;
    });
  }

  Future<void> preview(Snippet snippet) async {
    final now = DateTime.now();
    final local = MaterialLocalizations.of(context);
    final values = {
      'date': local.formatShortDate(now),
      'time': TimeOfDay.fromDateTime(now).format(context),
      if (widget.selection.trim().isNotEmpty) 'selection': widget.selection,
    };
    final expanded = await showDialog<String>(
      context: context,
      builder: (_) => _Expansion(snippet, values),
    );
    if (expanded == null || !mounted) return;
    if (widget.insertion) {
      context.pop(expanded);
    } else {
      await copy(expanded, 'Snippet copied');
    }
  }

  Future<void> loadTeam() async {
    final api = TeamSnippets(ref.read(teamSnippetGatewayProvider));
    await perform(() async {
      final result = await api.load();
      if (mounted) {
        setState(() {
          teams = result.teams;
          shared = result.snippets;
        });
      }
    });
  }

  Future<void> publish(Snippet snippet) async {
    final api = TeamSnippets(ref.read(teamSnippetGatewayProvider));
    final team = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Publish to which team?'),
        children: [
          for (final item in teams)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, item),
              child: Text(item),
            ),
        ],
      ),
    );
    if (!mounted ||
        team == null ||
        !await confirm(
          'Publish to $team?',
          'Members will see the snippet text and placeholders.',
        )) {
      return;
    }
    if (!mounted) return;
    await perform(() => api.publish(team, snippet));
    if (mounted) await loadTeam();
  }

  @override
  Widget build(BuildContext context) {
    final personal = ref.watch(snippetsProvider);
    final teamEnabled = ref.watch(teamSnippetGatewayProvider).available;
    final content = personal.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, _) => Center(
        child: OutlinedButton(
          onPressed: () => ref.invalidate(snippetsProvider),
          child: const Text('Retry loading snippets'),
        ),
      ),
      data: (items) {
        final all = [...items, ...shared.map((item) => item.snippet)];
        final exact = voiceMatch ? Snippet.matching(all, query) : <Snippet>[];
        bool matches(Snippet item) => voiceMatch
            ? exact.contains(item)
            : [item.title, item.shortcut, item.category, item.body].any(
                (value) =>
                    value.toLowerCase().contains(query.trim().toLowerCase()),
              );
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                TextFormField(
                  key: ValueKey(voiceMatch ? 'voice-$query' : 'search'),
                  initialValue: query,
                  decoration: InputDecoration(
                    labelText: 'Search snippets',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: IconButton(
                      onPressed: busy ? null : dictate,
                      tooltip: 'Speak shortcut',
                      icon: const Icon(Icons.mic_none),
                    ),
                  ),
                  onChanged: (value) => setState(() {
                    query = value;
                    voiceMatch = false;
                  }),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (!widget.insertion)
                      FilledButton.icon(
                        onPressed: busy
                            ? null
                            : () => edit(
                                Snippet(LocalStore.ids.v4(), '', '', '', ''),
                              ),
                        icon: const Icon(Icons.add),
                        label: const Text('New snippet'),
                      ),
                    if (!widget.insertion)
                      OutlinedButton(
                        onPressed: busy ? null : importSnippet,
                        child: const Text('Import snippet'),
                      ),
                    if (teamEnabled)
                      OutlinedButton(
                        onPressed: busy ? null : loadTeam,
                        child: const Text('Load team snippets'),
                      ),
                    if (voiceMatch)
                      TextButton(
                        onPressed: () => setState(() {
                          query = '';
                          voiceMatch = false;
                        }),
                        child: const Text('Show all'),
                      ),
                  ],
                ),
                if (busy) const LinearProgressIndicator(),
                if (!all.any(matches))
                  Padding(
                    padding: const EdgeInsets.only(top: 18),
                    child: Text(
                      all.isEmpty
                          ? 'Add reusable phrases and templates.'
                          : 'No snippets match this search.',
                    ),
                  ),
                if (exact.length > 1)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      'More than one snippet uses this shortcut. Select the one you want.',
                    ),
                  ),
                for (final item in items.where(matches))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.short_text),
                    title: Text(item.title),
                    subtitle: Text(
                      [
                        if (item.category.isNotEmpty) item.category,
                        if (item.shortcut.isNotEmpty) item.shortcut,
                      ].join(' · '),
                    ),
                    onTap: busy ? null : () => preview(item),
                    trailing: widget.insertion
                        ? null
                        : PopupMenuButton<String>(
                            tooltip: 'Actions for ${item.title}',
                            enabled: !busy,
                            onSelected: (action) {
                              switch (action) {
                                case 'edit':
                                  edit(item);
                                case 'export':
                                  copy(
                                    jsonEncode(item.toJson()),
                                    'Snippet JSON copied',
                                  );
                                case 'publish':
                                  publish(item);
                                case 'delete':
                                  remove(item);
                              }
                            },
                            itemBuilder: (_) => [
                              const PopupMenuItem(
                                value: 'edit',
                                child: Text('Edit'),
                              ),
                              const PopupMenuItem(
                                value: 'export',
                                child: Text('Copy snippet JSON'),
                              ),
                              if (teams.isNotEmpty)
                                const PopupMenuItem(
                                  value: 'publish',
                                  child: Text('Publish to team'),
                                ),
                              const PopupMenuItem(
                                value: 'delete',
                                child: Text('Delete'),
                              ),
                            ],
                          ),
                  ),
                for (final item in shared.where(
                  (item) => matches(item.snippet),
                ))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.group_outlined),
                    title: Text(item.snippet.title),
                    subtitle: Text(item.team),
                    onTap: busy ? null : () => preview(item.snippet),
                    trailing: item.owned && !widget.insertion
                        ? IconButton(
                            tooltip: 'Remove from team',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: busy
                                ? null
                                : () async {
                                    final api = TeamSnippets(
                                      ref.read(teamSnippetGatewayProvider),
                                    );
                                    if (await confirm(
                                      'Remove from ${item.team}?',
                                      'This removes the shared copy from the team.',
                                    )) {
                                      if (!mounted) return;
                                      await perform(() => api.delete(item));
                                      if (mounted) await loadTeam();
                                    }
                                  },
                          )
                        : null,
                  ),
              ],
            ),
          ),
        );
      },
    );
    return widget.insertion
        ? Scaffold(
            appBar: AppBar(title: const Text('Insert snippet')),
            body: SafeArea(child: content),
          )
        : content;
  }
}

class _SnippetForm extends StatefulWidget {
  const _SnippetForm(this.snippet);
  final Snippet snippet;
  @override
  State<_SnippetForm> createState() => _SnippetFormState();
}

class _SnippetFormState extends State<_SnippetForm> {
  late final values = widget.snippet.toJson();
  String? error;

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Snippet'),
    content: SizedBox(
      width: 480,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (key, label, size) in [
            ('title', 'Name', 80),
            ('shortcut', 'Voice shortcut (optional)', 80),
            ('category', 'Category (optional)', 60),
            ('body', 'Template text', 4000),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: TextFormField(
                initialValue: values[key],
                maxLength: size,
                minLines: key == 'body' ? 4 : 1,
                maxLines: key == 'body' ? 10 : 1,
                decoration: InputDecoration(labelText: label, counterText: ''),
                onChanged: (value) => values[key] = value,
              ),
            ),
          const Text(
            'Use {{date}}, {{time}}, {{selection}} or a field like {{company_name}}.',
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
          try {
            Navigator.pop(context, Snippet.parse(values, widget.snippet.id));
          } on FormatException catch (failure) {
            setState(() => error = failure.message);
          }
        },
        child: const Text('Save snippet'),
      ),
    ],
  );
}

class _Expansion extends StatefulWidget {
  const _Expansion(this.snippet, this.values);
  final Snippet snippet;
  final Map<String, String> values;
  @override
  State<_Expansion> createState() => _ExpansionState();
}

class _ExpansionState extends State<_Expansion> {
  late final values = {...widget.values};
  late final missing = widget.snippet.fields
      .where((field) => !values.containsKey(field))
      .toList();

  @override
  Widget build(BuildContext context) {
    final complete = missing.every(
      (field) => values[field]?.trim().isNotEmpty == true,
    );
    final result = complete
        ? widget.snippet.expand(values)
        : widget.snippet.body;
    return AlertDialog(
      scrollable: true,
      title: Text(widget.snippet.title),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final field in missing)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: TextField(
                  maxLength: 500,
                  decoration: InputDecoration(
                    labelText: field.replaceAll('_', ' '),
                    counterText: '',
                  ),
                  onChanged: (value) => setState(() => values[field] = value),
                ),
              ),
            SelectableText(result),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: complete ? () => Navigator.pop(context, result) : null,
          child: const Text('Use snippet'),
        ),
      ],
    );
  }
}
