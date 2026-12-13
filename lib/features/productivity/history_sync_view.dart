import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/providers.dart';
import '../../core/draft_gateway.dart';
import '../offline/privacy_store.dart';
import 'history_sync.dart';
import 'productivity_gateway.dart';

class HistorySyncView extends ConsumerStatefulWidget {
  const HistorySyncView({super.key});

  @override
  ConsumerState<HistorySyncView> createState() => _HistorySyncViewState();
}

class _HistorySyncViewState extends ConsumerState<HistorySyncView> {
  bool busy = false;
  String? message;

  Future<void> run(Future<String> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final result = await action();
      if (mounted) setState(() => message = result);
    } catch (error) {
      if (mounted) {
        setState(
          () => message = switch (error) {
            HistoryConflict() =>
              'History changed on this device and in the cloud. Export a copy before resolving the conflict.',
            GatewayFailure() => error.message,
            _ => 'History sync could not finish.',
          },
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<bool> approve(String title, String detail, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(title),
          content: Text(detail),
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

  Future<void> change(PrivacySettings settings, bool enabled) async {
    if (enabled &&
        !await approve(
          'Automatically sync history?',
          'Sypha Sync will send raw and edited transcript text to encrypted account storage on app startup and resume.',
          'Enable sync',
        )) {
      return;
    }
    if (!mounted) return;
    await run(() async {
      final store = await ref.read(privacyStoreProvider.future);
      if (store == null) throw StateError('No workspace.');
      await store.storeSettings(settings.copyWith(syncHistory: enabled));
      ref.invalidate(privacySettingsProvider);
      return enabled
          ? 'Automatic history sync enabled.'
          : 'Automatic history sync paused.';
    });
  }

  Future<void> sync({bool upload = false, bool download = false}) async {
    final title = upload
        ? 'Replace cloud history?'
        : download
        ? 'Replace device history?'
        : 'Sync saved transcripts?';
    final detail = upload
        ? 'Replace the account snapshot with this device’s raw and edited transcript text.'
        : download
        ? 'Replace local transcripts with the latest account snapshot. Existing local edits can be lost.'
        : 'Send or receive raw and edited transcript text. Conflicting edits will prompt you to choose a copy.';
    if (!await approve(title, detail, 'Continue') || !mounted) return;
    await run(
      () => ref
          .read(historySyncProvider)
          .sync(upload: upload, download: download),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(privacySettingsProvider).valueOrNull;
    final online = ref.watch(productivityGatewayProvider('history')).available;
    final owner = ref.watch(sessionProvider.select((session) => session.owner));
    final status = owner == null
        ? null
        : ref.watch(historySyncStatusProvider(owner));
    return Scaffold(
      appBar: AppBar(title: const Text('History sync')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                const Text(
                  'Sync up to 1,000 transcripts and 3.8 MB of text. The snapshot includes original text, edits and recording time. Audio stays on this device.',
                ),
                const SizedBox(height: 12),
                if (settings != null)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: settings.syncHistory,
                    title: const Text('Sync when the app resumes'),
                    onChanged: busy || (!online && !settings.syncHistory)
                        ? null
                        : (value) => change(settings, value),
                  ),
                if (!online)
                  const Text(
                    'History sync needs a configured gateway and cloud access enabled.',
                  ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: online && !busy ? () => sync() : null,
                      icon: const Icon(Icons.sync),
                      label: const Text('Sync now'),
                    ),
                    OutlinedButton(
                      onPressed: online && !busy
                          ? () => sync(upload: true)
                          : null,
                      child: const Text('Use device copy'),
                    ),
                    OutlinedButton(
                      onPressed: online && !busy
                          ? () => sync(download: true)
                          : null,
                      child: const Text('Use cloud copy'),
                    ),
                  ],
                ),
                if (busy)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: LinearProgressIndicator(),
                  ),
                if (message ?? status case final notice?)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Semantics(liveRegion: true, child: Text(notice)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
