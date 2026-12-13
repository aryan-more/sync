import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/theme.dart';
import '../../core/draft_gateway.dart';
import '../../core/local_store.dart';
import '../ai_cleanup/cleanup.dart';
import '../writing_assistant/writer.dart';
import 'mode_store.dart';
import 'voice_mode.dart';

Future<void> selectMode(WidgetRef ref, String id) async {
  final store = await ref.read(modeStoreProvider.future);
  await store?.update((data) => ModeLibrary(active: id, custom: data.custom));
  ref.invalidate(modesProvider);
}

class ModesView extends ConsumerStatefulWidget {
  const ModesView({super.key});
  @override
  ConsumerState<ModesView> createState() => _ModesViewState();
}

class _ModesViewState extends ConsumerState<ModesView> {
  bool busy = false;

  Future<void> run(Future<void> Function(ModeStore) action) async {
    if (busy || !mounted) return;
    setState(() => busy = true);
    try {
      final store = await ref.read(modeStoreProvider.future);
      if (store == null) return;
      await action(store);
      if (mounted) ref.invalidate(modesProvider);
    } on FormatException catch (error) {
      if (mounted) notice(context, error.message);
    } on GatewayFailure catch (error) {
      if (mounted) notice(context, error.message);
    } catch (_) {
      if (mounted) notice(context, 'Could not update modes. Try again.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> edit(VoiceMode template, {bool duplicate = false}) async {
    final mode = duplicate
        ? template.duplicate(LocalStore.ids.v4(), name: '${template.name} copy')
        : template;
    final changed = await showDialog<VoiceMode>(
      context: context,
      builder: (_) => _ModeEditor(mode),
    );
    if (changed == null) return;
    await run(
      (store) => store.update(
        (data) => ModeLibrary(
          active: data.active,
          custom: [
            ...data.custom.where((item) => item.id != changed.id),
            changed,
          ],
        ),
      ),
    );
  }

  Future<void> importMode() async {
    try {
      final value = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
      if (value == null || value.length > 12000 || !mounted) return;
      await edit(
        VoiceMode.fromJson(
          jsonDecode(value),
        ).duplicate(LocalStore.ids.v4(), keepShortcut: true),
      );
    } catch (_) {
      if (mounted) {
        notice(context, 'Copy a valid exported mode to the clipboard first.');
      }
    }
  }

  Future<void> modeMenu(
    VoiceMode mode,
    bool template,
    String action,
    BuildContext anchor,
  ) async {
    if (action == 'edit' || action == 'duplicate') {
      await edit(mode, duplicate: action == 'duplicate');
    } else if (action == 'export' || action == 'share') {
      final data = jsonEncode(mode.toJson());
      try {
        if (action == 'share') {
          final box = anchor.findRenderObject();
          await SharePlus.instance.share(
            ShareParams(
              text: data,
              sharePositionOrigin: box is RenderBox
                  ? box.localToGlobal(Offset.zero) & box.size
                  : null,
            ),
          );
        } else {
          await Clipboard.setData(ClipboardData(text: data));
          if (mounted) notice(context, 'Mode JSON copied');
        }
      } catch (_) {
        if (mounted) notice(context, 'Could not export this mode.');
      }
    } else if (!template &&
        await confirm(
          'Delete ${mode.name}?',
          'This removes the mode from this workspace.',
        )) {
      await run(
        (store) => store.update(
          (data) => ModeLibrary(
            active: data.active == mode.id ? 'dictation' : data.active,
            custom: data.custom.where((item) => item.id != mode.id).toList(),
          ),
        ),
      );
    }
  }

  Future<bool> confirm(String title, String detail) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(detail),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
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

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(modesProvider);
    final gateway = ref.watch(modeSyncProvider);
    return state.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, _) => Center(
        child: OutlinedButton(
          onPressed: () => ref.invalidate(modesProvider),
          child: const Text('Retry loading modes'),
        ),
      ),
      data: (library) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: busy || library.custom.length >= 30
                        ? null
                        : () => edit(
                            VoiceMode(LocalStore.ids.v4(), '', '', 'mic'),
                          ),
                    icon: const Icon(Icons.add),
                    label: const Text('New mode'),
                  ),
                  OutlinedButton(
                    onPressed: busy ? null : importMode,
                    child: const Text('Import mode'),
                  ),
                  if (gateway.available) ...[
                    OutlinedButton(
                      onPressed: busy
                          ? null
                          : () => run((store) async {
                              await store.push(gateway);
                              if (context.mounted) {
                                notice(context, 'Modes uploaded');
                              }
                            }),
                      child: const Text('Upload modes'),
                    ),
                    OutlinedButton(
                      onPressed: busy
                          ? null
                          : () async {
                              if (await confirm(
                                'Download cloud modes?',
                                'This replaces the local mode library and its active mode.',
                              )) {
                                await run((store) async {
                                  final remote = await store.pull(gateway);
                                  await store.update(
                                    (_) => remote.library,
                                    revision: remote.revision,
                                    synced: remote.library.encode(),
                                  );
                                  if (context.mounted) {
                                    notice(context, 'Cloud modes downloaded');
                                  }
                                });
                              }
                            },
                      child: const Text('Download modes'),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 16),
              for (final mode in library.modes)
                Builder(
                  builder: (anchor) {
                    final template = voiceTemplates.any(
                      (value) => value.id == mode.id,
                    );
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      selected: library.active == mode.id,
                      leading: Icon(modeIcons[mode.icon]),
                      title: Text(mode.name),
                      subtitle: Text(
                        mode.shortcut.isEmpty
                            ? mode.description
                            : '${mode.description}\nShortcut: ${mode.shortcut}',
                      ),
                      onTap: busy
                          ? null
                          : () => run(
                              (store) => store.update(
                                (data) => ModeLibrary(
                                  active: mode.id,
                                  custom: data.custom,
                                ),
                              ),
                            ),
                      trailing: PopupMenuButton<String>(
                        tooltip: 'Actions for ${mode.name}',
                        enabled: !busy,
                        onSelected: (action) =>
                            modeMenu(mode, template, action, anchor),
                        itemBuilder: (_) => [
                          if (!template)
                            const PopupMenuItem(
                              value: 'edit',
                              child: Text('Edit'),
                            ),
                          const PopupMenuItem(
                            value: 'duplicate',
                            child: Text('Duplicate'),
                          ),
                          const PopupMenuItem(
                            value: 'export',
                            child: Text('Copy mode JSON'),
                          ),
                          const PopupMenuItem(
                            value: 'share',
                            child: Text('Share mode'),
                          ),
                          if (!template)
                            const PopupMenuItem(
                              value: 'delete',
                              child: Text('Delete'),
                            ),
                        ],
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ModeEditor extends StatefulWidget {
  const _ModeEditor(this.mode);
  final VoiceMode mode;
  @override
  State<_ModeEditor> createState() => _ModeEditorState();
}

class _ModeEditorState extends State<_ModeEditor> {
  final form = GlobalKey<FormState>();
  late String name = widget.mode.name,
      description = widget.mode.description,
      icon = widget.mode.icon,
      locale = widget.mode.locale,
      model = widget.mode.model,
      instructions = widget.mode.instructions,
      shortcut = widget.mode.shortcut,
      words = widget.mode.words.join('\n');
  late bool onDevice = widget.mode.onDevice;
  late CleanupIntensity intensity = widget.mode.intensity;
  late DraftFormat format = widget.mode.format;
  late WritingAction action = widget.mode.action;

  Widget drop<T>(
    String label,
    T value,
    Map<T, String> choices,
    ValueChanged<T> update,
  ) => DropdownButtonFormField<T>(
    initialValue: value,
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: [
      for (final item in choices.entries)
        DropdownMenuItem(value: item.key, child: Text(item.value)),
    ],
    onChanged: (value) {
      if (value != null) setState(() => update(value));
    },
  );

  Widget field(
    String label,
    String value,
    ValueChanged<String> update,
    int length, {
    int lines = 1,
    bool required = false,
  }) => TextFormField(
    initialValue: value,
    minLines: lines,
    maxLines: lines + 2,
    maxLength: length,
    decoration: InputDecoration(labelText: label, counterText: ''),
    onSaved: (value) => update(value!.trim()),
    validator: required
        ? (value) =>
              value == null || value.trim().isEmpty ? 'Enter a name.' : null
        : null,
  );

  void done() {
    if (!form.currentState!.validate()) return;
    form.currentState!.save();
    final vocabulary = words
        .split('\n')
        .map((term) => term.trim())
        .where((term) => term.isNotEmpty)
        .toList();
    Navigator.pop(
      context,
      VoiceMode(
        widget.mode.id,
        name,
        description,
        icon,
        locale: locale,
        onDevice: onDevice,
        model: model,
        instructions: instructions,
        intensity: intensity,
        format: format,
        action: action,
        words: vocabulary,
        shortcut: shortcut,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Voice mode'),
    content: SizedBox(
      width: 580,
      child: Form(
        key: form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children:
              [
                    field(
                      'Name',
                      name,
                      (value) => name = value,
                      60,
                      required: true,
                    ),
                    field(
                      'Description',
                      description,
                      (value) => description = value,
                      180,
                    ),
                    drop('Icon', icon, {
                      for (final key in modeIcons.keys) key: key,
                    }, (value) => icon = value),
                    drop(
                      'Recognition language',
                      locale,
                      modeLanguages,
                      (value) => locale = value,
                    ),
                    drop('Transcription provider', onDevice, const {
                      false: 'System service',
                      true: 'Prefer on-device',
                    }, (value) => onDevice = value),
                    field(
                      'AI model profile (optional)',
                      model,
                      (value) => model = value,
                      48,
                    ),
                    field(
                      'AI writing instructions',
                      instructions,
                      (value) => instructions = value,
                      1200,
                      lines: 2,
                    ),
                    drop('Cleanup intensity', intensity, {
                      for (final level in CleanupIntensity.values)
                        level: level.name,
                    }, (value) => intensity = value),
                    drop('Output format', format, {
                      for (final item in DraftFormat.values) item: item.label,
                    }, (value) => format = value),
                    drop('Writing action', action, {
                      for (final item in WritingAction.values) item: item.label,
                    }, (value) => action = value),
                    field(
                      'Vocabulary, one term per line',
                      words,
                      (value) => words = value,
                      4040,
                      lines: 2,
                    ),
                    field(
                      'Workspace command shortcut (optional)',
                      shortcut,
                      (value) => shortcut = value,
                      42,
                    ),
                  ]
                  .map(
                    (widget) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: widget,
                    ),
                  )
                  .toList(),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: done, child: const Text('Save mode')),
    ],
  );
}
