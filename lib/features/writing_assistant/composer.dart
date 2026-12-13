import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../core/draft_gateway.dart';
import '../personalization/personalization_store.dart';
import '../personalization/writing_profile.dart';
import '../modes/mode_store.dart';
import '../modes/voice_mode.dart';
import '../languages/language_preferences.dart';
import '../context/context_store.dart';
import '../context/context_view.dart';
import '../memory/memory_store.dart';
import 'writer.dart';

class Composer extends ConsumerStatefulWidget {
  const Composer({
    super.key,
    this.selection,
    this.translation = false,
    this.meeting = false,
    this.actionItems = false,
  });
  final String? selection;
  final bool translation;
  final bool meeting, actionItems;

  @override
  ConsumerState<Composer> createState() => _ComposerState();
}

class _ComposerState extends ConsumerState<Composer> {
  final modelChoices = const String.fromEnvironment('SYPHA_MODEL_CHOICES')
      .split(',')
      .where((item) => RegExp(r'^[a-zA-Z0-9_-]{1,48}$').hasMatch(item))
      .toSet();
  late final source = TextEditingController(text: widget.selection);
  final title = TextEditingController();
  final body = TextEditingController();
  final review = GlobalKey();
  late final editingRequest = TextEditingController(
    text: widget.meeting
        ? widget.actionItems
              ? 'Extract only agreed actions. List the owner and due date only when stated. Mark unassigned actions as unassigned. Never infer commitments.'
              : 'Summarize the discussion, decisions, and open questions. Keep uncertainties and decisions distinct.'
        : '',
  );
  late final output =
      ref.read(languagePreferencesProvider).valueOrNull?.output ??
      TranslationOutput.original;
  late final language = TextEditingController(
    text: widget.translation
        ? switch (output) {
            TranslationOutput.english ||
            TranslationOutput.bilingual => 'English',
            TranslationOutput.hindi => 'Hindi',
            TranslationOutput.original => '',
          }
        : '',
  );
  late final mode =
      ref.read(modesProvider).valueOrNull?.current ?? voiceTemplates.first;
  late WritingAction action = widget.translation
      ? WritingAction.translate
      : widget.meeting
      ? WritingAction.summarize
      : widget.selection == null
      ? mode.action
      : WritingAction.rewrite;
  late DraftFormat format = widget.meeting
      ? (widget.actionItems ? DraftFormat.task : DraftFormat.meeting)
      : mode.format;
  late String modelProfile = widget.meeting ? '' : mode.model;
  WritingProfile? profile;
  int versions = 1;
  bool creative = false;
  late bool includeOriginal =
      widget.translation && output == TranslationOutput.bilingual;
  bool busy = false;
  int selected = 0;
  List<Draft> drafts = [];
  final attachments = <ContextChoice>[];
  String? problem;

  @override
  void dispose() {
    source.dispose();
    title.dispose();
    body.dispose();
    language.dispose();
    editingRequest.dispose();
    super.dispose();
  }

  Future<void> dictate() async {
    final words = await context.push<String>('/dictate-intent');
    if (!mounted || words == null || words.trim().isEmpty) return;
    final target = widget.selection == null ? source : editingRequest;
    target.text = target.text.trim().isEmpty
        ? words
        : '${target.text.trim()} $words';
    setState(() {});
  }

  Future<void> generate(Writer writer, Personalization personalization) async {
    if (busy) return;
    if (attachments.any((source) => source.item.expiredAt(DateTime.now()))) {
      setState(() {
        attachments.removeWhere(
          (source) => source.item.expiredAt(DateTime.now()),
        );
        problem =
            'Expired context was removed. Review the sources and try again.';
      });
      return;
    }
    final requestedLanguage = language.text.trim();
    if (action == WritingAction.translate && requestedLanguage.isEmpty) {
      setState(() => problem = 'Choose a target language.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      problem = null;
    });
    try {
      final result = await writer.write(
        WritingRequest(
          source: source.text.trim(),
          action: action,
          format: format,
          versions: versions,
          creative: creative,
          includeOriginal: includeOriginal && requestedLanguage.isNotEmpty,
          instruction: mode.instructions,
          editingRequest: String.fromCharCodes(
            editingRequest.text.trim().runes.take(1000),
          ),
          modelProfile: modelProfile,
          context: [
            for (final attachment in attachments)
              (source: attachment.item.title, text: attachment.item.body),
          ],
          language: requestedLanguage.isEmpty ? null : requestedLanguage,
          preferences: profile == null
              ? const []
              : personalization.hints(profile!),
        ),
      );
      if (!mounted) return;
      final vocabulary = Personalization(enabled: true, words: mode.words);
      String styleText(String text) =>
          includeOriginal && requestedLanguage.isNotEmpty
          ? text
          : vocabulary.applyVocabulary(personalization.applyVocabulary(text));
      setState(() {
        drafts = result
            .map(
              (draft) =>
                  (title: styleText(draft.title), body: styleText(draft.body)),
            )
            .toList();
        select(0, keepEdits: false);
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final target = review.currentContext;
        if (target != null) {
          Scrollable.ensureVisible(
            target,
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOut,
          );
        }
      });
    } catch (error) {
      if (mounted) {
        setState(
          () => problem = error is GatewayFailure
              ? error.message
              : 'Could not generate drafts. Your text is still here.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> addContext({bool memory = false}) async {
    final text = source.text.trim();
    final chosen = await context.push<ContextChoice>(
      memory ? '/select-memory' : '/select-context',
      extra: (
        workspace: attachments.firstOrNull?.workspace,
        query: text.runes.take(120).map(String.fromCharCode).join(),
      ),
    );
    if (!mounted ||
        chosen == null ||
        attachments.any((item) => item.item.id == chosen.item.id)) {
      return;
    }
    setState(() => attachments.add(chosen));
  }

  Future<void> showContext(ContextEntry item) => showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(item.title),
      scrollable: true,
      content: SelectableText(item.body),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Done'),
        ),
      ],
    ),
  );

  void select(int index, {bool keepEdits = true}) {
    if (keepEdits) drafts[selected] = (title: title.text, body: body.text);
    selected = index;
    title.text = drafts[index].title;
    body.text = drafts[index].body;
  }

  Future<void> share(BuildContext buttonContext) async {
    final render = buttonContext.findRenderObject();
    final origin = render is RenderBox
        ? render.localToGlobal(Offset.zero) & render.size
        : null;
    try {
      await SharePlus.instance.share(
        ShareParams(
          subject: title.text.trim().isEmpty ? null : title.text.trim(),
          text: body.text,
          sharePositionOrigin: origin,
        ),
      );
    } catch (_) {
      if (mounted) {
        notice(context, 'Could not open sharing. You can copy the draft.');
      }
    }
  }

  Future<void> copy() async {
    try {
      await Clipboard.setData(
        ClipboardData(
          text: [
            if (title.text.trim().isNotEmpty) title.text,
            body.text,
          ].join('\n\n'),
        ),
      );
      if (mounted) notice(context, 'Draft copied');
    } catch (_) {
      if (mounted) notice(context, 'Could not copy the draft.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final writer = ref.watch(writerProvider);
    final personalization =
        ref.watch(personalizationProvider).valueOrNull ??
        const Personalization();
    final profiles = WritingProfile.values.where(
      (item) => personalization.hints(item).isNotEmpty,
    );
    final memoriesEnabled =
        ref.watch(memorySettingsProvider).valueOrNull?.enabled == true;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.translation
              ? 'Translate transcript'
              : widget.selection == null
              ? 'Writing assistant'
              : 'Rewrite selection',
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DropdownButtonFormField<WritingAction>(
                    initialValue: action,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Action'),
                    items: [
                      for (final item in WritingAction.values)
                        if (widget.selection == null ||
                            item != WritingAction.compose)
                          DropdownMenuItem(
                            value: item,
                            child: Text(item.label),
                          ),
                    ],
                    onChanged: busy
                        ? null
                        : (value) => setState(() => action = value!),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: source,
                    minLines: 3,
                    maxLines: 8,
                    readOnly: busy,
                    decoration: InputDecoration(
                      labelText: action == WritingAction.compose
                          ? 'What should the draft say?'
                          : 'Source text',
                      alignLabelWithHint: true,
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  if (widget.selection == null)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: busy ? null : dictate,
                        icon: const Icon(Icons.mic_none),
                        label: const Text('Dictate instruction'),
                      ),
                    ),
                  if (widget.selection != null && !widget.translation) ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: editingRequest,
                      readOnly: busy,
                      maxLength: 1000,
                      decoration: const InputDecoration(
                        labelText: 'Editing instruction (optional)',
                        counterText: '',
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: busy ? null : dictate,
                        icon: const Icon(Icons.mic_none),
                        label: const Text('Dictate editing instruction'),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  DropdownButtonFormField<DraftFormat>(
                    initialValue: format,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Format'),
                    items: [
                      for (final item in DraftFormat.values)
                        DropdownMenuItem(value: item, child: Text(item.label)),
                    ],
                    onChanged: busy
                        ? null
                        : (value) => setState(() => format = value!),
                  ),
                  if (modelChoices.isNotEmpty || modelProfile.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: modelProfile,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Writing model',
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: '',
                          child: Text('Auto · choose by task'),
                        ),
                        for (final name in {
                          ...modelChoices,
                          if (mode.model.isNotEmpty) mode.model,
                        })
                          DropdownMenuItem(value: name, child: Text(name)),
                      ],
                      onChanged: busy
                          ? null
                          : (value) => setState(() => modelProfile = value!),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    controller: language,
                    readOnly: busy,
                    maxLength: 80,
                    decoration: InputDecoration(
                      labelText: action == WritingAction.translate
                          ? 'Target language'
                          : 'Output language (optional)',
                      counterText: '',
                    ),
                    textCapitalization: TextCapitalization.sentences,
                  ),
                  const SizedBox(height: 12),
                  if (action == WritingAction.translate)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Include original text'),
                      value: includeOriginal,
                      onChanged: busy
                          ? null
                          : (value) => setState(() => includeOriginal = value),
                    ),
                  if (personalization.enabled && profiles.isNotEmpty) ...[
                    DropdownButtonFormField<WritingProfile>(
                      hint: const Text('No profile'),
                      initialValue: profile,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Writing profile',
                      ),
                      items: [
                        const DropdownMenuItem(child: Text('No profile')),
                        for (final item in profiles)
                          DropdownMenuItem(
                            value: item,
                            child: Text(item.label),
                          ),
                      ],
                      onChanged: busy
                          ? null
                          : (value) => setState(() => profile = value),
                    ),
                    if (profile != null) ...[
                      const SizedBox(height: 8),
                      for (final hint in personalization.hints(profile!))
                        Text(hint),
                    ],
                    const SizedBox(height: 12),
                  ],
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Allow creative rephrasing'),
                    subtitle: Text(
                      action.needsCreative
                          ? 'Enable this to expand or continue the draft.'
                          : 'Allow new phrasing and suggestions beyond the supplied text.',
                    ),
                    value: creative,
                    onChanged: busy
                        ? null
                        : (value) => setState(() => creative = value),
                  ),
                  DropdownButtonFormField<int>(
                    initialValue: versions,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Versions'),
                    items: [
                      for (final value in [1, 2, 3])
                        DropdownMenuItem(value: value, child: Text('$value')),
                    ],
                    onChanged: busy
                        ? null
                        : (value) => setState(() => versions = value!),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: busy || attachments.length >= 3
                            ? null
                            : addContext,
                        icon: const Icon(Icons.add_link),
                        label: const Text('Add context'),
                      ),
                      if (memoriesEnabled)
                        OutlinedButton.icon(
                          onPressed: busy || attachments.length >= 3
                              ? null
                              : () => addContext(memory: true),
                          icon: const Icon(Icons.bookmark_outline),
                          label: const Text('Find memory'),
                        ),
                      for (final item in attachments)
                        InputChip(
                          label: Text(
                            item.item.title,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onPressed: () => showContext(item.item),
                          onDeleted: busy
                              ? null
                              : () => setState(() => attachments.remove(item)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    writer.available
                        ? 'Generate drafts sends the source text, attached context, mode instructions and selected writing preferences to the configured AI provider.'
                        : 'Generation requires cloud access and a configured writing service.',
                  ),
                  if (mode.id != 'dictation')
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text('${mode.name} · ${mode.description}'),
                    ),
                  if (problem != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          problem!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(height: 12),
                  if (busy) const LinearProgressIndicator(),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.icon(
                      onPressed:
                          !writer.available ||
                              busy ||
                              source.text.trim().isEmpty ||
                              (action.needsCreative && !creative)
                          ? null
                          : () => generate(writer, personalization),
                      icon: const Icon(Icons.auto_awesome_outlined),
                      label: Text(busy ? 'Generating…' : 'Generate drafts'),
                    ),
                  ),
                  if (drafts.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    const Divider(),
                    const SizedBox(height: 16),
                    Text(
                      'Review draft',
                      key: review,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (drafts.length > 1)
                      Wrap(
                        spacing: 8,
                        children: [
                          for (var index = 0; index < drafts.length; index++)
                            ChoiceChip(
                              label: Text('Version ${index + 1}'),
                              selected: index == selected,
                              onSelected: busy
                                  ? null
                                  : (_) => setState(() => select(index)),
                            ),
                        ],
                      ),
                    if (title.text.isNotEmpty || format == DraftFormat.email)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: TextField(
                          controller: title,
                          readOnly: busy,
                          decoration: InputDecoration(
                            labelText: format == DraftFormat.email
                                ? 'Subject'
                                : 'Title',
                          ),
                        ),
                      ),
                    TextField(
                      controller: body,
                      minLines: 5,
                      maxLines: 12,
                      readOnly: busy,
                      decoration: const InputDecoration(
                        labelText: 'Draft',
                        alignLabelWithHint: true,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: body.text.trim().isEmpty ? null : copy,
                          icon: const Icon(Icons.copy_outlined),
                          label: const Text('Copy draft'),
                        ),
                        Builder(
                          builder: (buttonContext) => OutlinedButton.icon(
                            onPressed: body.text.trim().isEmpty
                                ? null
                                : () => share(buttonContext),
                            icon: const Icon(Icons.ios_share_outlined),
                            label: const Text('Share draft'),
                          ),
                        ),
                        if (widget.actionItems)
                          FilledButton(
                            onPressed: body.text.trim().isEmpty
                                ? null
                                : () => context.push(
                                    '/workflows',
                                    extra: body.text.trim(),
                                  ),
                            child: const Text('Review as workflow'),
                          ),
                        if (widget.selection != null && !widget.meeting)
                          FilledButton(
                            onPressed: body.text.trim().isEmpty
                                ? null
                                : () => context.pop(body.text),
                            child: const Text('Replace selection'),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
