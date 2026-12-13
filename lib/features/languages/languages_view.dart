import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/theme.dart';
import 'language_preferences.dart';
import 'live_cloud_transcriber.dart';

class LanguagesView extends ConsumerStatefulWidget {
  const LanguagesView({super.key});
  @override
  ConsumerState<LanguagesView> createState() => _LanguagesViewState();
}

class _LanguagesViewState extends ConsumerState<LanguagesView> {
  bool busy = false;

  Future<void> save(LanguagePreferences data) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await saveLanguagePreferences(ref, data);
      if (mounted) await ref.read(languagePreferencesProvider.future);
    } catch (_) {
      if (mounted) notice(context, 'Could not save language settings.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> editTerms(LanguagePreferences language) async {
    final values = language.pronunciation.entries
        .map((entry) => '${entry.key} → ${entry.value}')
        .join('\n');
    var draft = values;
    final result = await showDialog<String>(
      context: context,
      builder: (_) => Builder(
        builder: (dialog) => AlertDialog(
          scrollable: true,
          title: const Text('Pronunciation dictionary'),
          content: TextFormField(
            initialValue: values,
            minLines: 4,
            maxLines: 10,
            maxLength: 8400,
            decoration: const InputDecoration(
              helperText: 'One alias per line, such as sypha sink → Sypha Sync',
              helperMaxLines: 3,
            ),
            onChanged: (value) => draft = value,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, draft),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (result == null || !mounted) return;
    final terms = <String, String>{};
    for (final line
        in result.split('\n').where((line) => line.trim().isNotEmpty)) {
      final arrow = line.indexOf('→');
      if (arrow < 1 ||
          line.substring(0, arrow).trim().isEmpty ||
          line.substring(arrow + 1).trim().isEmpty ||
          arrow > 100 ||
          line.substring(arrow + 1).trim().length > 100 ||
          line.contains('\u0000') ||
          terms.length >= 40) {
        notice(
          context,
          'Use up to 40 aliases with spelling on both sides of the arrow.',
        );
        return;
      }
      terms[line.substring(0, arrow).trim().toLowerCase()] = line
          .substring(arrow + 1)
          .trim();
    }
    await save(language.copyWith(pronunciation: terms));
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(languagePreferencesProvider);
    final cloud = ref.watch(multilingualGatewayProvider).available;
    final live = ref.watch(liveSpeechProvider).available;
    return Scaffold(
      appBar: AppBar(title: const Text('Languages')),
      body: SafeArea(
        child: config.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => Center(
            child: OutlinedButton(
              onPressed: () => ref.invalidate(languagePreferencesProvider),
              child: const Text('Retry loading languages'),
            ),
          ),
          data: (data) => Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 660),
              child: ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  if (cloud) ...[
                    DropdownButtonFormField<SpeechQuality>(
                      initialValue: data.quality,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Cloud transcription quality',
                      ),
                      items: [
                        for (final quality in SpeechQuality.values)
                          DropdownMenuItem(
                            value: quality,
                            child: Text(quality.label),
                          ),
                      ],
                      onChanged: busy
                          ? null
                          : (quality) => save(data.copyWith(quality: quality)),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Model and speaker-label availability depend on the speech provider.',
                    ),
                    const SizedBox(height: 16),
                  ],
                  DropdownButtonFormField<RecognitionMethod>(
                    initialValue: data.method,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Speech recognition',
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: RecognitionMethod.system,
                        child: Text('Use system language'),
                      ),
                      const DropdownMenuItem(
                        value: RecognitionMethod.manual,
                        child: Text('Choose a language'),
                      ),
                      DropdownMenuItem(
                        value: RecognitionMethod.automatic,
                        enabled:
                            cloud || data.method == RecognitionMethod.automatic,
                        child: const Text(
                          'Detect language with cloud recognition',
                        ),
                      ),
                      if (live || data.method == RecognitionMethod.live)
                        DropdownMenuItem(
                          value: RecognitionMethod.live,
                          enabled: live,
                          child: const Text('Live cloud transcription'),
                        ),
                    ],
                    onChanged: busy
                        ? null
                        : (value) => save(data.copyWith(method: value)),
                  ),
                  const SizedBox(height: 12),
                  if (data.method == RecognitionMethod.live)
                    Text(
                      live
                          ? 'Live transcription sends audio as you speak. Meetings and imported audio use the clip recognizer.'
                          : 'Live transcription requires a configured gateway and online speech access.',
                    ),
                  if (!cloud)
                    const Text(
                      'Automatic detection and Hinglish require a configured cloud recognizer.',
                    ),
                  if (data.method != RecognitionMethod.system) ...[
                    if (data.method == RecognitionMethod.manual) ...[
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        initialValue: data.locale,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Recognition language',
                        ),
                        items: [
                          for (final entry
                              in recognitionLanguages.entries.where(
                                (entry) =>
                                    entry.key.isNotEmpty ||
                                    entry.key == data.locale,
                              ))
                            DropdownMenuItem(
                              value: entry.key,
                              enabled: entry.key != 'hi_Latn_IN' || cloud,
                              child: Text(entry.value),
                            ),
                        ],
                        onChanged: busy
                            ? null
                            : (value) => save(data.copyWith(locale: value)),
                      ),
                    ],
                    if (data.method == RecognitionMethod.automatic ||
                        (data.method == RecognitionMethod.manual &&
                            data.locale == 'hi_Latn_IN')) ...[
                      const SizedBox(height: 10),
                      const Text(
                        'Cloud recognition uploads audio segments when you pause or stop.',
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: data.preserveMixed,
                        title: const Text('Preserve mixed-language speech'),
                        onChanged: busy
                            ? null
                            : (value) =>
                                  save(data.copyWith(preserveMixed: value)),
                      ),
                    ],
                  ],
                  const SizedBox(height: 20),
                  DropdownButtonFormField<TranslationOutput>(
                    initialValue: data.output,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Translation after dictation',
                    ),
                    items: [
                      for (final output in TranslationOutput.values)
                        DropdownMenuItem(
                          value: output,
                          child: Text(output.label),
                        ),
                    ],
                    onChanged: busy
                        ? null
                        : (value) => save(data.copyWith(output: value)),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'This preference opens the chosen output when you select Translate in the editor.',
                  ),
                  const SizedBox(height: 16),
                  const Divider(),
                  const SizedBox(height: 12),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Pronunciation dictionary'),
                    subtitle: Text(
                      data.pronunciation.isEmpty
                          ? 'Set how domain terms and names should appear.'
                          : '${data.pronunciation.length} aliases',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: busy ? null : () => editTerms(data),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
