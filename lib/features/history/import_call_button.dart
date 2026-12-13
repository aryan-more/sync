import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../core/draft_gateway.dart';
import '../authentication/guest_identity.dart';
import '../languages/cloud_transcriber.dart';
import '../languages/language_preferences.dart';
import '../offline/privacy_store.dart';

final callFilePickerProvider =
    Provider<Future<XFile?> Function(List<XTypeGroup>)>(
      (_) =>
          (groups) => openFile(acceptedTypeGroups: groups),
    );

const _audioFormats = ['mp3', 'm4a', 'wav'];
const _callFiles = [
  XTypeGroup(
    label: 'Call audio or text transcript',
    extensions: [..._audioFormats, 'txt'],
    uniformTypeIdentifiers: [
      'public.mp3',
      'public.mpeg-4-audio',
      'com.microsoft.waveform-audio',
      'public.plain-text',
    ],
    mimeTypes: [
      'audio/mpeg',
      'audio/mp4',
      'audio/x-m4a',
      'audio/wav',
      'audio/x-wav',
      'text/plain',
    ],
  ),
];

class ImportCallButton extends ConsumerStatefulWidget {
  const ImportCallButton({super.key, this.meeting = false});

  final bool meeting;

  @override
  ConsumerState<ImportCallButton> createState() => _ImportCallButtonState();
}

class _ImportCallButtonState extends ConsumerState<ImportCallButton>
    with AutomaticKeepAliveClientMixin {
  bool busy = false;

  @override
  bool get wantKeepAlive => busy;

  void setBusy(bool value) {
    setState(() => busy = value);
    updateKeepAlive();
  }

  Future<String> readText(XFile file) async {
    if (await file.length() > 1024 * 1024) {
      throw const FormatException('Choose a text transcript up to 1 MB.');
    }
    final text = (await file.readAsString()).trim();
    if (text.isEmpty || text.contains('\u0000')) {
      throw const FormatException('Choose a non-empty UTF-8 text transcript.');
    }
    return text;
  }

  Future<void> importCall() async {
    if (busy) return;
    setBusy(true);
    final owner = ref.read(sessionProvider).owner;
    bool stillInWorkspace() =>
        mounted && owner != null && ref.read(sessionProvider).owner == owner;
    final editor = widget.meeting ? '/edit-meeting' : '/edit';
    try {
      final file = await ref.read(callFilePickerProvider)(_callFiles);
      if (file == null || !stillInWorkspace()) return;
      final suffix = file.name.lastIndexOf('.');
      final format = suffix < 0
          ? ''
          : file.name.substring(suffix + 1).toLowerCase();
      if (format == 'txt') {
        final text = await readText(file);
        if (mounted && stillInWorkspace()) context.push(editor, extra: text);
        return;
      }
      if (!_audioFormats.contains(format)) {
        throw const FormatException('Choose an MP3, M4A, WAV or TXT file.');
      }
      final length = await file.length();
      if (length == 0 || length > meetingAudioLimit) {
        throw const FormatException(
          'Choose a non-empty audio file up to 6 MB.',
        );
      }
      if (!mounted || !stillInWorkspace()) return;
      final session = ref.read(sessionProvider);
      final privacy = await ref.read(privacySettingsProvider.future);
      if (!stillInWorkspace()) return;
      if (session.guest &&
          privacy.canSendAudio &&
          !ref.read(multilingualGatewayProvider).available) {
        await ref.read(guestCredentialProvider(owner!).future);
        if (!stillInWorkspace()) return;
      }
      requireSpeechGateway();

      if (!mounted) return;
      final approved = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Transcribe audio?'),
          content: Text(
            'The configured speech provider will receive ${file.name}. Review the transcript before saving it.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Transcribe'),
            ),
          ],
        ),
      );
      if (approved != true || !stillInWorkspace()) return;
      final language = await ref.read(languagePreferencesProvider.future);
      final bytes = await file.readAsBytes();
      if (!mounted || !stillInWorkspace()) return;
      if (bytes.isEmpty || bytes.length > meetingAudioLimit) {
        throw const FormatException(
          'Choose a non-empty audio file up to 6 MB.',
        );
      }
      final result = await transcribeAudio(
        requireSpeechGateway(),
        base64Encode(bytes),
        meeting: true,
        quality: language.quality,
        preserveMixed: language.preserveMixed,
        format: format,
      );
      if (mounted && stillInWorkspace()) {
        context.push(editor, extra: result.text);
      }
    } catch (error) {
      if (mounted && stillInWorkspace()) {
        notice(context, switch (error) {
          GatewayFailure() => error.message,
          FormatException() => error.message,
          _ => 'Could not import this call file.',
        });
      }
    } finally {
      if (mounted) setBusy(false);
    }
  }

  DraftGateway requireSpeechGateway() {
    final gateway = ref.read(multilingualGatewayProvider);
    if (!gateway.available) {
      throw const GatewayFailure(
        'Audio import needs a configured speech gateway and cloud speech enabled.',
      );
    }
    return gateway;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return OutlinedButton.icon(
      onPressed: busy ? null : importCall,
      icon: const Icon(Icons.file_upload_outlined, size: 18),
      label: Text(
        busy
            ? 'Importing…'
            : widget.meeting
            ? 'Import meeting'
            : 'Import a call',
      ),
    );
  }
}
