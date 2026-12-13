import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../core/local_store.dart';
import '../history/transcript.dart';
import '../ai_cleanup/rewrite_panel.dart';
import '../personalization/personalization_store.dart';
import '../personalization/writing_profile.dart';
import '../modes/mode_store.dart';
import '../modes/voice_mode.dart';
import '../languages/cloud_transcriber.dart';
import '../languages/language_preferences.dart';
import '../languages/live_cloud_transcriber.dart';
import '../offline/privacy_store.dart';
import 'recording_session.dart';

class Studio extends ConsumerStatefulWidget {
  const Studio({
    super.key,
    this.existing,
    this.imported,
    this.captureOnly = false,
    this.queueOnly = false,
    this.meeting = false,
  });
  final Transcript? existing;
  final String? imported;
  final bool captureOnly;
  final bool queueOnly;
  final bool meeting;
  @override
  ConsumerState<Studio> createState() => _StudioState();
}

class _StudioState extends ConsumerState<Studio> with WidgetsBindingObserver {
  late final recording = RecordingSession(ref.read(speechProvider));
  late final editor = TextEditingController(
    text: widget.existing?.text ?? widget.imported ?? '',
  );
  late final id = widget.existing?.id ?? LocalStore.ids.v4();
  late final undo = widget.existing?.cleanupUndo ?? <CleanupRevision>[];
  bool historyChanged = false;
  String get raw => widget.existing?.raw ?? widget.imported ?? recording.text;
  bool get meeting => widget.meeting || widget.existing?.meeting == true;
  bool saving = false;
  bool leaving = false;
  bool confirming = false;
  bool openingPolish = false;
  String? copiedText;
  VoiceMode? captureMode;
  LanguagePreferences? captureLanguage;
  PrivacySettings? capturePrivacy;
  CloudTranscriber? cloudSpeech;
  LiveCloudTranscriber? liveSpeech;
  VoiceMode get mode =>
      captureMode ??
      (meeting
          ? voiceTemplates.firstWhere((item) => item.id == 'meeting')
          : null) ??
      ref.read(modesProvider).valueOrNull?.current ??
      voiceTemplates.first;
  LanguagePreferences get language =>
      captureLanguage ??
      ref.read(languagePreferencesProvider).valueOrNull ??
      const LanguagePreferences();
  String get locale {
    final selected = language.method == RecognitionMethod.manual
        ? language.locale
        : mode.locale;
    return mode.onDevice && selected == 'hi_Latn_IN' ? 'hi_IN' : selected;
  }

  bool get liveCapture =>
      !widget.queueOnly &&
      !meeting &&
      privacy.canSendAudio &&
      !mode.onDevice &&
      language.method == RecognitionMethod.live;

  bool get cloudCapture =>
      !liveCapture &&
      privacy.canSendAudio &&
      !mode.onDevice &&
      ((meeting && ref.read(multilingualGatewayProvider).available) ||
          language.method == RecognitionMethod.automatic ||
          locale == 'hi_Latn_IN');
  PrivacySettings get privacy =>
      capturePrivacy ??
      ref.read(privacySettingsProvider).valueOrNull ??
      const PrivacySettings(localOnly: true);
  bool get editing =>
      widget.existing != null ||
      widget.imported != null ||
      recording.state == CaptureState.finished;
  bool get dirty =>
      historyChanged ||
      recording.text.isNotEmpty ||
      (editing && editor.text != (widget.existing?.text ?? '')) ||
      recording.state == CaptureState.listening;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Native permission sheets can temporarily make iOS inactive.
    if (state == AppLifecycleState.inactive &&
        recording.state == CaptureState.requesting) {
      return;
    }
    recording.foreground(
      state == AppLifecycleState.resumed,
      discardUnsubmitted: cloudCapture || liveCapture,
      pauseMessage: liveCapture
          ? 'Live recording paused. Your last preview is available.'
          : null,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    recording.dispose();
    final cloud = cloudSpeech;
    if (cloud != null) unawaited(cloud.dispose().catchError((_) {}));
    final live = liveSpeech;
    if (live != null) unawaited(live.dispose().catchError((_) {}));
    editor.dispose();
    super.dispose();
  }

  Future<void> close() async {
    if (saving || recording.busy || confirming || leaving) return;
    confirming = true;
    if (recording.state == CaptureState.listening &&
        (cloudSpeech != null || liveSpeech != null)) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Discard the active segment?'),
          content: liveSpeech == null
              ? null
              : const Text(
                  'Audio already streamed may have reached the recognizer.',
                ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Keep recording'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Discard recording'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) {
        confirming = false;
        return;
      }
      await recording.cancelCapture();
    } else if (recording.state == CaptureState.listening) {
      await recording.stop();
    }
    if (!mounted) return;
    if (dirty) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Discard unsaved changes?'),
          content: const Text('Your saved history will stay as it is.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Keep editing'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Discard'),
            ),
          ],
        ),
      );
      if (discard != true || !mounted) {
        confirming = false;
        return;
      }
    }
    _leave();
  }

  void _leave([String? result]) {
    setState(() => leaving = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        if (context.canPop()) {
          context.pop(result);
        } else {
          context.go('/calls');
        }
      }
    });
  }

  Future<void> rewriteSelection({bool translate = false}) async {
    final before = editor.text;
    final range = editor.selection;
    final hasSelection =
        range.isValid && !range.isCollapsed && range.end <= before.length;
    if (!hasSelection && !translate) return;
    final start = hasSelection ? range.start : 0;
    final end = hasSelection ? range.end : before.length;
    final selected = before.substring(start, end);
    if (selected.trim().isEmpty) return;
    final replacement = await context.push<String>(
      translate ? '/translate' : '/write',
      extra: selected,
    );
    if (!mounted || replacement == null || editor.text != before) {
      return;
    }
    final after = before.replaceRange(start, end, replacement);
    if (before == after) return;
    setState(() {
      undo.add((before: before, after: after));
      historyChanged = true;
      editor.value = TextEditingValue(
        text: after,
        selection: TextSelection.collapsed(offset: start + replacement.length),
      );
    });
  }

  Future<void> insertSnippet() async {
    final draft = editor.text;
    final range = editor.selection;
    final start = range.isValid && range.end <= draft.length
        ? range.start
        : draft.length;
    final end = range.isValid && range.end <= draft.length
        ? range.end
        : draft.length;
    final inserted = await context.push<String>(
      '/insert-snippet',
      extra: draft.substring(start, end),
    );
    if (!mounted || inserted == null || draft != editor.text) return;
    editor.value = TextEditingValue(
      text: draft.replaceRange(start, end, inserted),
      selection: TextSelection.collapsed(offset: start + inserted.length),
    );
  }

  void remember() {
    final draft = editor.text;
    final selection = editor.selection;
    final chosen =
        selection.isValid &&
            !selection.isCollapsed &&
            selection.end <= draft.length
        ? draft.substring(selection.start, selection.end)
        : draft;
    if (chosen.trim().isNotEmpty) context.push('/remember', extra: chosen);
  }

  Future<void> finish() async {
    await recording.stop(finish: !widget.queueOnly);
    if (!mounted) return;
    if (widget.queueOnly && (cloudSpeech?.queuedSegments ?? 0) > 0) {
      ref.invalidate(offlineQueueProvider);
      _leave();
    } else {
      editor.text = language.applyPronunciation(recording.text);
    }
  }

  Future<void> save() async {
    if (saving || editor.text.trim().isEmpty) return;
    setState(() => saving = true);
    try {
      final store = ref.read(storageProvider).requireValue;
      await store.save(
        owner: ref.read(sessionProvider).owner!,
        id: id,
        raw: raw,
        undo: historyChanged ? undo : null,
        text: editor.text,
        meeting: meeting,
        duration: recording.clock.elapsed > Duration.zero
            ? recording.clock.elapsed
            : null,
      );
      if (!mounted) return;
      ref.invalidate(callsProvider);
      _leave();
    } catch (_) {
      if (mounted) {
        setState(() => saving = false);
        notice(
          context,
          'Could not save this transcript. Your draft is still here.',
        );
      }
    }
  }

  Future<void> polish() async {
    if (openingPolish) return;
    openingPolish = true;
    try {
      await _polish();
    } finally {
      openingPolish = false;
    }
  }

  Future<void> _polish() async {
    final draft = editor.text;
    final original = raw.isEmpty ? undo.firstOrNull?.before ?? draft : raw;
    final cloud = ref.read(cleanupProvider);
    var personalization = const Personalization();
    try {
      personalization = await ref.read(personalizationProvider.future);
    } catch (_) {
      if (mounted) {
        notice(
          context,
          'Personalization could not load. Basic cleanup is available.',
        );
      }
    }
    if (!mounted || editor.text != draft) return;
    final result = await showDialog<String>(
      context: context,
      builder: (_) => AIRewritePanel(
        original: original,
        draft: draft,
        cloud: cloud,
        personalization: personalization,
        initialIntensity: mode.intensity,
        vocabulary: mode.words,
      ),
    );
    if (!mounted || result == null || editor.text != draft) return;
    setState(() {
      undo.add((before: draft, after: result));
      historyChanged = true;
      editor.text = result;
    });
  }

  Future<void> start() async {
    final activeMode = captureMode ??= mode;
    final preferences = captureLanguage ??= language;
    final policy = capturePrivacy ??= privacy;
    final data = ref.read(personalizationProvider).valueOrNull;
    final terms = data != null && data.enabled && data.correct
        ? data.words.take(100).toList()
        : const <String>[];
    if (liveCapture) {
      liveSpeech ??= LiveCloudTranscriber(ref.read(liveSpeechProvider));
    } else if (widget.queueOnly || cloudCapture) {
      cloudSpeech ??= CloudTranscriber(
        ref.read(multilingualGatewayProvider),
        preserveMixed: preferences.preserveMixed,
        hinglish: locale == 'hi_Latn_IN',
        meeting: meeting,
        quality: preferences.quality,
        queueAudio: widget.queueOnly
            ? (bytes) async {
                final data = await ref.read(privacyStoreProvider.future);
                if (data == null) throw StateError('No offline workspace.');
                await data.enqueue(bytes);
                if (mounted) ref.invalidate(offlineQueueProvider);
              }
            : null,
      );
    }
    await recording.start(
      contextualPhrases: {
        ...activeMode.words,
        ...terms,
        ...preferences.pronunciation.values,
      }.take(100).toList(),
      localeId: locale.isEmpty ? null : locale,
      onDevice: activeMode.onDevice,
      strictLocal: !policy.canSendAudio,
      preferredEngine: liveCapture ? liveSpeech : cloudSpeech,
    );
  }

  Future<void> undoPolish() async {
    if (undo.isEmpty) return;
    final revision = undo.last;
    if (editor.text.trim() != revision.after.trim()) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Restore the draft before polishing?'),
          content: const Text(
            'This will replace edits made after the last cleanup.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Keep edits'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Restore draft'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
    }
    setState(() {
      undo.removeLast();
      historyChanged = true;
      editor.text = revision.before;
    });
  }

  Future<void> copy() async {
    final draft = editor.text;
    try {
      await Clipboard.setData(ClipboardData(text: draft));
      if (mounted) setState(() => copiedText = draft);
    } catch (_) {
      if (mounted) {
        notice(
          context,
          'Clipboard unavailable. Select and copy the text manually.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(personalizationProvider);
    ref.watch(modesProvider);
    ref.watch(languagePreferencesProvider);
    ref.watch(privacySettingsProvider);
    final liveAvailable = ref.watch(liveSpeechProvider).available;
    return ListenableBuilder(
      listenable: recording,
      builder: (context, _) {
        final state = recording.state;
        final live = state == CaptureState.listening;
        return PopScope(
          canPop: leaving,
          onPopInvokedWithResult: (popped, _) {
            if (!popped) unawaited(close());
          },
          child: Scaffold(
            appBar: AppBar(
              leading: IconButton(
                tooltip: 'Close',
                icon: const Icon(Icons.close),
                onPressed: recording.busy || saving ? null : close,
              ),
              title: Text(
                widget.queueOnly
                    ? 'Offline audio recording'
                    : widget.captureOnly
                    ? 'Dictate instruction'
                    : meeting
                    ? 'Meeting transcript'
                    : editing
                    ? 'Edit transcript'
                    : 'Voice typing',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
              bottom: const PreferredSize(
                preferredSize: Size.fromHeight(1),
                child: Divider(),
              ),
            ),
            body: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (!editing) ...[
                          VoiceRecordingButton(
                            active: live,
                            busy: recording.busy,
                            onPressed: live ? recording.stop : start,
                            label: live
                                ? 'Pause recording'
                                : state == CaptureState.ready
                                ? 'Start microphone'
                                : 'Resume recording',
                          ),
                          const SizedBox(height: 16),
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              switch (state) {
                                CaptureState.ready => 'Ready to record',
                                CaptureState.requesting =>
                                  'Checking microphone access…',
                                CaptureState.starting => 'Starting microphone…',
                                CaptureState.listening => 'Recording',
                                CaptureState.stopping => 'Finishing segment…',
                                CaptureState.paused => 'Paused',
                                CaptureState.finished => 'Finished',
                              },
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 21,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '${widget.queueOnly
                                ? 'Encrypted queue'
                                : liveCapture
                                ? 'Live cloud recognition'
                                : cloudCapture
                                ? cloudSpeech?.detectedLanguage ?? 'Automatic language'
                                : recognitionLanguages[locale] ?? modeLanguages[locale]}  ·  ${formatDuration(recording.clock.elapsed)}',
                            textAlign: TextAlign.center,
                          ),
                          if (cloudCapture)
                            const Text(
                              'Audio goes to the cloud recognizer when you pause or stop.',
                              textAlign: TextAlign.center,
                            ),
                          if (liveCapture)
                            Text(
                              liveAvailable
                                  ? 'Audio streams to the recognizer as you speak.'
                                  : 'Live speech requires a configured gateway and online speech access.',
                              textAlign: TextAlign.center,
                            ),
                          if (cloudSpeech?.mixedScripts == true)
                            const Text(
                              'Mixed writing systems detected',
                              textAlign: TextAlign.center,
                            ),
                          if (state == CaptureState.ready && !widget.queueOnly)
                            Center(
                              child: TextButton.icon(
                                onPressed: () => context.push('/languages'),
                                icon: const Icon(Icons.language, size: 17),
                                label: const Text('Recognition language'),
                              ),
                            ),
                          if (!widget.captureOnly &&
                              !widget.queueOnly &&
                              !meeting)
                            Center(
                              child: TextButton.icon(
                                onPressed: state == CaptureState.ready
                                    ? () => context.push('/modes')
                                    : null,
                                icon: Icon(modeIcons[mode.icon], size: 17),
                                label: Text(mode.name),
                              ),
                            ),
                          const SizedBox(height: 24),
                          if (!widget.queueOnly)
                            LiveTranscriptionCard(text: recording.text)
                          else
                            const Text(
                              'Record a clip to process later. Audio stays encrypted in the queue.',
                              textAlign: TextAlign.center,
                            ),
                          if (recording.message != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: Semantics(
                                liveRegion: true,
                                child: Text(recording.message!),
                              ),
                            ),
                          const SizedBox(height: 16),
                          Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              if (state == CaptureState.listening ||
                                  state == CaptureState.paused)
                                OutlinedButton.icon(
                                  onPressed: live ? recording.stop : start,
                                  icon: Icon(
                                    live ? Icons.pause : Icons.mic_none,
                                  ),
                                  label: Text(live ? 'Pause' : 'Resume'),
                                ),
                              if (!widget.queueOnly ||
                                  state != CaptureState.ready)
                                FilledButton.icon(
                                  onPressed: recording.busy ? null : finish,
                                  icon: Icon(
                                    state == CaptureState.ready
                                        ? Icons.edit_outlined
                                        : Icons.stop_rounded,
                                  ),
                                  label: Text(
                                    widget.queueOnly
                                        ? 'Finish offline recording'
                                        : state == CaptureState.ready
                                        ? 'Type instead'
                                        : 'Stop and edit',
                                  ),
                                ),
                            ],
                          ),
                        ] else ...[
                          TextField(
                            controller: editor,
                            readOnly: saving,
                            minLines: 6,
                            maxLines: 16,
                            decoration: const InputDecoration(
                              labelText: 'Transcript',
                              alignLabelWithHint: true,
                              hintText: 'Write or edit your transcript…',
                            ),
                            textCapitalization: TextCapitalization.sentences,
                          ),
                          const SizedBox(height: 16),
                          ValueListenableBuilder(
                            valueListenable: editor,
                            builder: (context, value, _) => Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Wrap(
                                  alignment: WrapAlignment.end,
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    if (widget.captureOnly)
                                      FilledButton.icon(
                                        onPressed: value.text.trim().isEmpty
                                            ? null
                                            : () => _leave(value.text.trim()),
                                        icon: const Icon(Icons.check),
                                        label: const Text('Use instruction'),
                                      )
                                    else ...[
                                      if (meeting)
                                        for (final actions in [false, true])
                                          OutlinedButton.icon(
                                            icon: Icon(
                                              actions
                                                  ? Icons.checklist
                                                  : Icons.summarize_outlined,
                                            ),
                                            label: Text(
                                              actions
                                                  ? 'Extract action items'
                                                  : 'Summarize meeting',
                                            ),
                                            onPressed: value.text.trim().isEmpty
                                                ? null
                                                : () => context.push(
                                                    '/meeting-notes',
                                                    extra: (
                                                      transcript:
                                                          value
                                                                  .selection
                                                                  .isValid &&
                                                              !value
                                                                  .selection
                                                                  .isCollapsed
                                                          ? value.selection
                                                                .textInside(
                                                                  value.text,
                                                                )
                                                          : value.text,
                                                      actions: actions,
                                                    ),
                                                  ),
                                          ),
                                      OutlinedButton.icon(
                                        onPressed: saving
                                            ? null
                                            : insertSnippet,
                                        icon: const Icon(Icons.short_text),
                                        label: const Text('Insert snippet'),
                                      ),
                                      if (value.selection.isValid &&
                                          !value.selection.isCollapsed)
                                        OutlinedButton.icon(
                                          onPressed: saving ? null : remember,
                                          icon: const Icon(
                                            Icons.bookmark_add_outlined,
                                          ),
                                          label: const Text(
                                            'Remember selection',
                                          ),
                                        ),
                                      OutlinedButton.icon(
                                        onPressed:
                                            saving || value.text.trim().isEmpty
                                            ? null
                                            : () => rewriteSelection(
                                                translate: true,
                                              ),
                                        icon: const Icon(Icons.translate),
                                        label: const Text('Translate'),
                                      ),
                                      if (value.selection.isValid &&
                                          !value.selection.isCollapsed)
                                        OutlinedButton.icon(
                                          onPressed: saving
                                              ? null
                                              : rewriteSelection,
                                          icon: const Icon(Icons.edit_note),
                                          label: const Text(
                                            'Rewrite selection',
                                          ),
                                        ),
                                      if (undo.isNotEmpty)
                                        TextButton.icon(
                                          onPressed: saving ? null : undoPolish,
                                          icon: const Icon(Icons.undo_rounded),
                                          label: const Text('Undo polish'),
                                        ),
                                      OutlinedButton.icon(
                                        onPressed:
                                            saving || value.text.trim().isEmpty
                                            ? null
                                            : polish,
                                        icon: const Icon(
                                          Icons.auto_awesome_outlined,
                                        ),
                                        label: const Text('Polish'),
                                      ),
                                      OutlinedButton.icon(
                                        onPressed: value.text.trim().isEmpty
                                            ? null
                                            : copy,
                                        icon: const Icon(Icons.copy_outlined),
                                        label: const Text('Copy'),
                                      ),
                                      FilledButton.icon(
                                        onPressed:
                                            saving || value.text.trim().isEmpty
                                            ? null
                                            : save,
                                        icon: const Icon(Icons.check),
                                        label: Text(
                                          saving
                                              ? 'Saving…'
                                              : 'Save transcript',
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                if (copiedText == value.text)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 8),
                                    child: Semantics(
                                      liveRegion: true,
                                      child: const Text('Transcript copied'),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

String formatDuration(Duration value) =>
    '${value.inMinutes.toString().padLeft(2, '0')}:${(value.inSeconds % 60).toString().padLeft(2, '0')}';

class VoiceRecordingButton extends StatelessWidget {
  const VoiceRecordingButton({
    super.key,
    required this.active,
    required this.busy,
    required this.onPressed,
    required this.label,
  });
  final bool active, busy;
  final VoidCallback onPressed;
  final String label;
  @override
  Widget build(BuildContext context) => Center(
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: EdgeInsets.all(active ? 10 : 6),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: indigo.withValues(alpha: active ? .19 : .08),
      ),
      child: IconButton.filled(
        tooltip: label,
        onPressed: busy ? null : onPressed,
        style: IconButton.styleFrom(
          backgroundColor: indigo,
          foregroundColor: Colors.white,
          fixedSize: const Size.square(76),
        ),
        icon: Icon(
          active ? Icons.pause_rounded : Icons.mic_none_rounded,
          size: 34,
        ),
      ),
    ),
  );
}

class LiveTranscriptionCard extends StatelessWidget {
  const LiveTranscriptionCard({super.key, required this.text});
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(20),
    constraints: const BoxConstraints(minHeight: 132),
    decoration: BoxDecoration(
      border: Border.all(color: Theme.of(context).dividerColor),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Live transcript',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 10),
        SelectableText(
          text.isEmpty ? 'Your words will appear here.' : text,
          style: TextStyle(
            fontSize: 16,
            height: 1.5,
            color: text.isEmpty
                ? Theme.of(context).colorScheme.onSurfaceVariant
                : null,
          ),
        ),
      ],
    ),
  );
}
