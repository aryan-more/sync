import 'dart:convert';
import 'package:flutter/material.dart';
import '../ai_cleanup/cleanup.dart';
import '../writing_assistant/writer.dart';

const modeIcons = {
  'mic': Icons.mic_none,
  'mail': Icons.mail_outline,
  'chat': Icons.chat_bubble_outline,
  'code': Icons.code,
  'notes': Icons.description_outlined,
  'idea': Icons.lightbulb_outline,
  'school': Icons.school_outlined,
  'social': Icons.campaign_outlined,
  'translate': Icons.translate,
  'task': Icons.task_alt,
};

const modeLanguages = {
  '': 'System language',
  'en_US': 'English (US)',
  'en_IN': 'English (India)',
  'hi_IN': 'Hindi',
  'es_ES': 'Spanish',
  'fr_FR': 'French',
  'de_DE': 'German',
  'pt_BR': 'Portuguese (Brazil)',
  'ar_SA': 'Arabic',
  'ja_JP': 'Japanese',
};

class VoiceMode {
  const VoiceMode(
    this.id,
    this.name,
    this.description,
    this.icon, {
    this.locale = '',
    this.onDevice = false,
    this.model = '',
    this.instructions = '',
    this.intensity = CleanupIntensity.standard,
    this.format = DraftFormat.message,
    this.action = WritingAction.compose,
    this.words = const [],
    this.shortcut = '',
  });

  final String id,
      name,
      description,
      icon,
      locale,
      model,
      instructions,
      shortcut;
  final bool onDevice;
  final CleanupIntensity intensity;
  final DraftFormat format;
  final WritingAction action;
  final List<String> words;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'description': description,
    'icon': icon,
    'locale': locale,
    'onDevice': onDevice,
    'model': model,
    'instructions': instructions,
    'intensity': intensity.name,
    'format': format.name,
    'action': action.name,
    'words': words,
    'shortcut': shortcut,
  };

  factory VoiceMode.fromJson(Object? source) {
    if (source is! Map) throw const FormatException('Invalid voice mode.');
    String text(String key, int max) {
      final value = source[key];
      if (value is! String || value.length > max || value.contains('\u0000')) {
        throw const FormatException('Invalid voice mode fields.');
      }
      return value.trim();
    }

    final id = text('id', 36);
    final name = text('name', 60);
    final icon = text('icon', 16);
    final locale = text('locale', 12);
    final model = text('model', 48);
    final words = source['words'];
    final onDevice = source['onDevice'];
    if (id.isEmpty ||
        name.isEmpty ||
        !modeIcons.containsKey(icon) ||
        !modeLanguages.containsKey(locale) ||
        onDevice is! bool ||
        words is! List ||
        words.length > 40 ||
        words.any(
          (word) => word is! String || word.trim().isEmpty || word.length > 100,
        ) ||
        !RegExp(r'^[a-zA-Z0-9_-]*$').hasMatch(model)) {
      throw const FormatException('Invalid voice mode fields.');
    }
    return VoiceMode(
      id,
      name,
      text('description', 180),
      icon,
      locale: locale,
      onDevice: onDevice,
      model: model,
      instructions: text('instructions', 1200),
      intensity: CleanupIntensity.values.byName(text('intensity', 16)),
      format: DraftFormat.values.byName(text('format', 20)),
      action: WritingAction.values.byName(text('action', 20)),
      words: words.cast<String>().toSet().toList(),
      shortcut: text('shortcut', 42),
    );
  }

  VoiceMode duplicate(
    String newId, {
    String? name,
    bool keepShortcut = false,
  }) => VoiceMode(
    newId,
    name ?? this.name,
    description,
    icon,
    locale: locale,
    onDevice: onDevice,
    model: model,
    instructions: instructions,
    intensity: intensity,
    format: format,
    action: action,
    words: words,
    shortcut: keepShortcut ? shortcut : '',
  );
}

const voiceTemplates = [
  VoiceMode(
    'dictation',
    'General Dictation',
    'Clean up everyday speech.',
    'mic',
  ),
  VoiceMode(
    'email',
    'Professional Email',
    'Structure a professional email.',
    'mail',
    format: DraftFormat.email,
    instructions: 'Use a clear subject and a direct, professional tone.',
  ),
  VoiceMode(
    'chat',
    'Casual Chat',
    'Draft an informal message.',
    'chat',
    format: DraftFormat.whatsapp,
    instructions: 'Use conversational language appropriate for a quick chat.',
  ),
  VoiceMode(
    'coding',
    'Coding',
    'Keep identifiers and technical terms intact.',
    'code',
    format: DraftFormat.document,
    action: WritingAction.clarity,
    intensity: CleanupIntensity.light,
    instructions:
        'Preserve code identifiers verbatim and format code separately from prose.',
  ),
  VoiceMode(
    'meeting',
    'Meeting Notes',
    'Organize decisions and action items.',
    'notes',
    format: DraftFormat.meeting,
    action: WritingAction.summarize,
    instructions:
        'Separate decisions, actions and open questions. Attribute owners only when supplied.',
  ),
  VoiceMode(
    'brainstorm',
    'Brainstorming',
    'Group ideas and open questions.',
    'idea',
    format: DraftFormat.document,
    instructions: 'Group ideas by theme and preserve tentative wording.',
  ),
  VoiceMode(
    'academic',
    'Academic Writing',
    'Clarify academic prose.',
    'school',
    format: DraftFormat.document,
    action: WritingAction.clarity,
    instructions:
        'Use a precise academic tone and preserve existing citations.',
  ),
  VoiceMode(
    'social',
    'Social Media',
    'Turn an idea into a short post.',
    'social',
    format: DraftFormat.social,
    instructions: 'Keep the opening direct and the post easy to skim.',
  ),
  VoiceMode(
    'translation',
    'Translation',
    'Translate source text in the composer.',
    'translate',
    action: WritingAction.translate,
    instructions: 'Keep names and domain terminology intact.',
  ),
  VoiceMode(
    'assistant',
    'Personal Assistant',
    'Turn requests into task descriptions.',
    'task',
    format: DraftFormat.task,
    instructions: 'Show tasks and deadlines explicitly when supplied.',
  ),
];

class ModeLibrary {
  const ModeLibrary({this.active = 'dictation', this.custom = const []});
  final String active;
  final List<VoiceMode> custom;
  List<VoiceMode> get modes => [...voiceTemplates, ...custom];
  VoiceMode get current => modes.firstWhere(
    (mode) => mode.id == active,
    orElse: () => voiceTemplates.first,
  );

  String encode() => jsonEncode({
    'version': 1,
    'active': active,
    'custom': custom.map((mode) => mode.toJson()).toList(),
  });
  factory ModeLibrary.decode(String source) {
    final data = jsonDecode(source);
    if (data is! Map ||
        data['version'] != 1 ||
        data['active'] is! String ||
        data['custom'] is! List ||
        (data['custom'] as List).length > 30) {
      throw const FormatException('Invalid mode library.');
    }
    final modes = (data['custom'] as List).map(VoiceMode.fromJson).toList();
    final ids = modes.map((mode) => mode.id).toSet();
    final shortcuts = modes
        .map((mode) => mode.shortcut.toLowerCase())
        .where((shortcut) => shortcut.isNotEmpty)
        .toList();
    if (ids.length != modes.length ||
        ids.any((id) => voiceTemplates.any((mode) => mode.id == id)) ||
        shortcuts.length != shortcuts.toSet().length) {
      throw const FormatException(
        'Mode IDs and non-empty shortcuts must be unique.',
      );
    }
    final library = ModeLibrary(
      active: data['active'] as String,
      custom: modes,
    );
    if (!library.modes.any((mode) => mode.id == library.active)) {
      throw const FormatException('The active voice mode was not found.');
    }
    return library;
  }
}
