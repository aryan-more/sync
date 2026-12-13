import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/theme.dart';
import 'personalization_store.dart';
import 'writing_profile.dart';

class PersonalizationView extends ConsumerStatefulWidget {
  const PersonalizationView({super.key});

  @override
  ConsumerState<PersonalizationView> createState() =>
      _PersonalizationViewState();
}

class _PersonalizationViewState extends ConsumerState<PersonalizationView> {
  WritingProfile profile = WritingProfile.professional;
  bool busy = false;

  Future<void> save(Personalization Function(Personalization) change) async {
    if (busy || !mounted) return;
    setState(() => busy = true);
    try {
      final store = await ref.read(personalizationStoreProvider.future);
      if (store == null) return;
      await store.update(change);
      if (mounted) {
        ref.invalidate(personalizationProvider);
        await ref.read(personalizationProvider.future);
      }
    } on FormatException catch (error) {
      if (mounted) notice(context, error.message);
    } catch (_) {
      if (mounted) {
        notice(context, 'Could not save personalization. Please try again.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> editWords(Personalization current) async {
    final value = await entryDialog(
      'Personal vocabulary',
      'One name or term per line',
      current.words.join('\n'),
    );
    if (value == null) return;
    await save((data) => data.copyWith(words: _lines(value)));
  }

  Future<void> editRules(Personalization current) async {
    final source = current.replacements.entries
        .map((item) => '${item.key} → ${item.value}')
        .join('\n');
    final value = await entryDialog(
      'Replacement rules',
      'One rule per line, for example sypha sink → Sypha Sync',
      source,
    );
    if (value == null) return;
    await save((data) {
      final rules = <String, String>{};
      for (final line in _lines(value)) {
        final separator = line.indexOf('→');
        if (separator < 1 || line.substring(separator + 1).trim().isEmpty) {
          throw const FormatException(
            'Use a source, an arrow and a replacement on each line.',
          );
        }
        rules[line.substring(0, separator).trim().toLowerCase()] = line
            .substring(separator + 1)
            .trim();
      }
      return data.copyWith(replacements: rules);
    });
  }

  Future<String?> entryDialog(
    String title,
    String label,
    String initial, {
    int? maxLength,
  }) => showDialog<String>(
    context: context,
    builder: (ctx) => _EntryDialog(title, label, initial, maxLength),
  );

  Future<void> addSample([int? index, String initial = '']) async {
    final selected = profile;
    final value = await entryDialog(
      index == null ? 'Add writing sample' : 'Edit writing sample',
      'Example writing for the ${selected.label.toLowerCase()} profile',
      initial,
      maxLength: 1200,
    );
    if (value == null || value.trim().isEmpty) return;
    await save((data) {
      final samples = [...?data.samples[selected]];
      if (index == null) {
        samples.add(value.trim());
      } else {
        samples[index] = value.trim();
      }
      return data.copyWith(samples: {...data.samples, selected: samples});
    });
  }

  Future<void> importVocabulary() async {
    try {
      final value = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
      if (!mounted) return;
      if (value == null || value.length > 160000 || value.trim().isEmpty) {
        notice(
          context,
          'Copy a vocabulary list or a Sypha Sync export to the clipboard first.',
        );
        return;
      }
      if (value.trimLeft().startsWith('{')) {
        final imported = Personalization.decode(value);
        final confirmed = await confirm(
          'Replace personalization?',
          'Import will replace this workspace’s vocabulary, rules and writing profiles.',
        );
        if (confirmed) await save((_) => imported);
      } else {
        await save(
          (data) =>
              data.copyWith(words: {...data.words, ..._lines(value)}.toList()),
        );
      }
    } on FormatException catch (error) {
      if (mounted) notice(context, error.message);
    } catch (_) {
      if (mounted) {
        notice(context, 'Could not read the personalization import.');
      }
    }
  }

  Future<void> export(Personalization data) async {
    final confirmed = await confirm(
      'Copy personalization export?',
      'The JSON includes vocabulary, rules and the writing samples you saved.',
    );
    if (!confirmed || !mounted) return;
    try {
      await Clipboard.setData(ClipboardData(text: data.encode()));
      if (mounted) notice(context, 'Personalization JSON copied');
    } catch (_) {
      if (mounted) notice(context, 'Could not copy the export.');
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

  static List<String> _lines(String value) => value
      .split('\n')
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList();

  @override
  Widget build(BuildContext context) {
    final model = ref.watch(personalizationProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Personalization')),
      body: SafeArea(
        child: model.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => Center(
            child: OutlinedButton(
              onPressed: () => ref.invalidate(personalizationProvider),
              child: const Text('Retry loading personalization'),
            ),
          ),
          data: (data) {
            final samples = data.samples[profile] ?? const [];
            final hints = data.hints(profile);
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: ListView(
                  padding: const EdgeInsets.all(24),
                  children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Use personalization'),
                      subtitle: const Text(
                        'Apply your vocabulary and optionally use writing preferences when polishing.',
                      ),
                      value: data.enabled,
                      onChanged: busy
                          ? null
                          : (value) => save(
                              (current) => current.copyWith(enabled: value),
                            ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Automatic vocabulary corrections'),
                      subtitle: const Text(
                        'Use saved spelling in clean previews. Your device speech service can also use saved terms during recognition.',
                      ),
                      value: data.correct,
                      onChanged: busy || !data.enabled
                          ? null
                          : (value) => save(
                              (current) => current.copyWith(correct: value),
                            ),
                    ),
                    const Divider(),
                    const SizedBox(height: 16),
                    const Text(
                      'Vocabulary',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Custom words and names'),
                      subtitle: Text(
                        data.words.isEmpty
                            ? 'Add names, products or company terms.'
                            : '${data.words.length} saved terms',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: busy ? null : () => editWords(data),
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Replacement rules'),
                      subtitle: Text(
                        data.replacements.isEmpty
                            ? 'Correct repeated transcription mistakes.'
                            : '${data.replacements.length} saved rules',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: busy ? null : () => editRules(data),
                    ),
                    const Divider(),
                    const SizedBox(height: 16),
                    const Text(
                      'Writing profiles',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Add your own examples to learn sentence length, punctuation and repeated openings. Samples stay on this device.',
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final item in WritingProfile.values)
                          ChoiceChip(
                            label: Text(item.label),
                            selected: item == profile,
                            onSelected: busy
                                ? null
                                : (_) => setState(() => profile = item),
                          ),
                      ],
                    ),
                    for (final hint in hints)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(hint),
                      ),
                    if (samples.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 10),
                        child: Text('No samples saved for this profile.'),
                      ),
                    for (final (index, sample) in samples.indexed)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          sample,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: busy ? null : () => addSample(index, sample),
                        trailing: IconButton(
                          tooltip: 'Delete sample',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: busy
                              ? null
                              : () => save(
                                  (current) => current.copyWith(
                                    samples: {
                                      ...current.samples,
                                      profile: [...?current.samples[profile]]
                                        ..removeAt(index),
                                    },
                                  ),
                                ),
                        ),
                      ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: busy || samples.length >= 12
                              ? null
                              : () => addSample(),
                          icon: const Icon(Icons.add),
                          label: const Text('Add sample'),
                        ),
                        if (data.samples.values.any(
                          (items) => items.isNotEmpty,
                        ))
                          TextButton(
                            onPressed: busy
                                ? null
                                : () async {
                                    if (await confirm(
                                      'Reset learned preferences?',
                                      'Delete all writing samples and their learned preferences.',
                                    )) {
                                      await save(
                                        (current) =>
                                            current.copyWith(samples: {}),
                                      );
                                    }
                                  },
                            child: const Text('Reset learned preferences'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    const Divider(),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: busy ? null : importVocabulary,
                          child: const Text('Import from clipboard'),
                        ),
                        OutlinedButton(
                          onPressed: busy ? null : () => export(data),
                          child: const Text('Copy export'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _EntryDialog extends StatefulWidget {
  const _EntryDialog(this.title, this.label, this.initial, this.maxLength);
  final String title, label, initial;
  final int? maxLength;

  @override
  State<_EntryDialog> createState() => _EntryDialogState();
}

class _EntryDialogState extends State<_EntryDialog> {
  late final controller = TextEditingController(text: widget.initial);
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    scrollable: true,
    content: SizedBox(
      width: 480,
      child: TextField(
        controller: controller,
        minLines: 4,
        maxLines: 9,
        maxLength: widget.maxLength,
        decoration: InputDecoration(
          helperText: widget.label,
          helperMaxLines: 3,
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, controller.text),
        child: const Text('Save'),
      ),
    ],
  );
}
