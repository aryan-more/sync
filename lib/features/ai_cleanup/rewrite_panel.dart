import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'cleanup.dart';
import 'local_cleanup.dart';
import '../personalization/writing_profile.dart';

class AIRewritePanel extends StatefulWidget {
  const AIRewritePanel({
    super.key,
    required this.original,
    required this.draft,
    required this.cloud,
    this.personalization = const Personalization(),
    this.initialIntensity = CleanupIntensity.standard,
    this.vocabulary = const [],
  });
  final String original, draft;
  final CloudCleanup cloud;
  final Personalization personalization;
  final CleanupIntensity initialIntensity;
  final List<String> vocabulary;

  @override
  State<AIRewritePanel> createState() => _AIRewritePanelState();
}

class _AIRewritePanelState extends State<AIRewritePanel> {
  static const privacy = MethodChannel('app.syphasync/privacy');
  OutputStyle style = OutputStyle.clean;
  late CleanupIntensity intensity = widget.initialIntensity;
  bool cloudClean = false;
  bool deviceModel = false, deviceClean = false;
  WritingProfile? profile;
  bool busy = false;
  String? error, preview;
  bool get online => switch (style) {
    OutputStyle.raw => false,
    OutputStyle.clean => cloudClean,
    _ => true,
  };

  @override
  void initState() {
    super.initState();
    if (widget.draft.length <= 4000) checkDeviceModel();
  }

  Future<void> checkDeviceModel() async {
    try {
      final available = await privacy.invokeMethod<bool>(
        'onDeviceCleanupAvailable',
      );
      if (mounted && available == true) setState(() => deviceModel = true);
    } on MissingPluginException {
      // Rule-based cleanup is available without the native model.
    } on PlatformException {
      // Keep rule-based cleanup when the operating system cannot start its model.
    }
  }

  Future<void> generate() async {
    setState(() {
      error = null;
      preview = null;
      busy = true;
    });
    try {
      final result = switch (style) {
        OutputStyle.raw => widget.original,
        _ when online => await widget.cloud.rewrite(
          widget.draft,
          style,
          intensity,
          preferences: profile == null
              ? const []
              : widget.personalization.hints(profile!),
        ),
        _ when deviceClean =>
          await privacy.invokeMethod<String>('cleanOnDevice', widget.draft) ??
              cleanLocally(widget.draft, intensity),
        _ => cleanLocally(widget.draft, intensity),
      };
      if (mounted) {
        setState(
          () => preview = style == OutputStyle.raw
              ? result
              : Personalization(
                  enabled: true,
                  words: widget.vocabulary,
                ).applyVocabulary(
                  widget.personalization.applyVocabulary(result),
                ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is CleanupFailure
              ? e.message
              : 'Cleanup failed. Your draft is still here.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void update(VoidCallback change) => setState(() {
    change();
    preview = null;
    error = null;
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('Polish transcript'),
      scrollable: true,
      content: SizedBox(
        width: 640,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<OutputStyle>(
              initialValue: style,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Output style'),
              items: [
                for (final option in OutputStyle.values)
                  DropdownMenuItem(value: option, child: Text(option.label)),
              ],
              onChanged: busy ? null : (value) => update(() => style = value!),
            ),
            if (style != OutputStyle.raw) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<CleanupIntensity>(
                initialValue: intensity,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Cleanup intensity',
                ),
                items: [
                  for (final level in CleanupIntensity.values)
                    DropdownMenuItem(
                      value: level,
                      child: Text(switch (level) {
                        CleanupIntensity.light => 'Light',
                        CleanupIntensity.standard => 'Standard',
                        CleanupIntensity.strong => 'Strong',
                      }),
                    ),
                ],
                onChanged: busy
                    ? null
                    : (value) => update(() => intensity = value!),
              ),
            ],
            if (style == OutputStyle.clean && widget.cloud.available)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Use cloud AI'),
                value: cloudClean,
                onChanged: busy
                    ? null
                    : (value) => update(() {
                        cloudClean = value;
                        if (value) deviceClean = false;
                      }),
              ),
            if (style == OutputStyle.clean && deviceModel)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Use on-device AI'),
                subtitle: const Text(
                  'Review the model’s copyedit before applying it.',
                ),
                value: deviceClean,
                onChanged: busy
                    ? null
                    : (value) => update(() {
                        deviceClean = value;
                        if (value) cloudClean = false;
                      }),
              ),
            if (online || style == OutputStyle.clean)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  online
                      ? widget.cloud.available
                            ? 'Generate preview sends this draft to the configured AI provider. Review the result before applying it.'
                            : 'Cloud styles require cloud access and a configured cleanup service.'
                      : deviceClean
                      ? 'The system model processes this draft on your device.'
                      : 'English cleanup runs on this device.',
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
              ),
            if (online &&
                widget.cloud.available &&
                widget.personalization.enabled &&
                WritingProfile.values.any(
                  (item) => widget.personalization.hints(item).isNotEmpty,
                )) ...[
              DropdownButtonFormField<WritingProfile>(
                initialValue: profile,
                decoration: const InputDecoration(labelText: 'Writing profile'),
                hint: const Text('No profile'),
                items: [
                  const DropdownMenuItem(child: Text('No profile')),
                  for (final item in WritingProfile.values)
                    if (widget.personalization.hints(item).isNotEmpty)
                      DropdownMenuItem(value: item, child: Text(item.label)),
                ],
                onChanged: busy
                    ? null
                    : (value) => update(() => profile = value),
              ),
              if (profile != null) ...[
                const SizedBox(height: 8),
                const Text('These preferences accompany the draft:'),
                for (final hint in widget.personalization.hints(profile!))
                  Text(hint),
              ],
            ],
            if (busy) const LinearProgressIndicator(),
            if (error != null)
              Semantics(
                liveRegion: true,
                child: Text(error!, style: TextStyle(color: colors.error)),
              ),
            const SizedBox(height: 16),
            _Comparison(label: 'Raw transcript', text: widget.original),
            if (widget.original != widget.draft)
              _Comparison(label: 'Current draft', text: widget.draft),
            if (preview != null)
              _Comparison(
                label: preview == widget.draft
                    ? 'Preview · no changes'
                    : 'Preview',
                text: preview!,
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
        OutlinedButton(
          onPressed: busy || (online && !widget.cloud.available)
              ? null
              : generate,
          child: const Text('Generate preview'),
        ),
        FilledButton(
          onPressed:
              busy ||
                  preview == null ||
                  preview == widget.draft ||
                  preview!.trim().isEmpty
              ? null
              : () => Navigator.pop(context, preview),
          child: const Text('Apply'),
        ),
      ],
    );
  }
}

class _Comparison extends StatelessWidget {
  const _Comparison({required this.label, required this.text});
  final String label, text;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      border: Border.all(color: Theme.of(context).dividerColor),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        SelectableText(text.isEmpty ? 'No raw dictation' : text),
      ],
    ),
  );
}
