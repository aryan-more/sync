import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';
import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../core/draft_gateway.dart';
import '../authentication/guest_identity.dart';
import '../languages/language_preferences.dart';
import '../modes/mode_store.dart';
import 'offline_sync.dart';
import 'privacy_store.dart';

class PrivacyView extends ConsumerStatefulWidget {
  const PrivacyView({super.key});
  @override
  ConsumerState<PrivacyView> createState() => _PrivacyViewState();
}

class _PrivacyViewState extends ConsumerState<PrivacyView> {
  bool busy = false;

  Future<PrivacyStore> store() async {
    final value = await ref.read(privacyStoreProvider.future);
    if (value == null) throw StateError('No workspace.');
    return value;
  }

  Future<void> perform(Future<void> Function() action) async {
    if (busy || !mounted) return;
    setState(() => busy = true);
    try {
      await action();
    } catch (error) {
      if (mounted) {
        notice(
          context,
          error is GatewayFailure
              ? error.message
              : 'Could not complete the privacy action. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<bool> confirm(String title, String text, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> update(PrivacySettings data, {bool purges = false}) async {
    if (purges &&
        !await confirm(
          'Change retention?',
          'Existing items older than the new limit will be deleted from this device.',
          'Apply retention',
        )) {
      return;
    }
    if (!mounted) return;
    await perform(() async {
      final local = await store();
      await local.storeSettings(data);
      await local.purge(data);
      if (mounted) {
        ref.invalidate(privacySettingsProvider);
        ref.invalidate(offlineQueueProvider);
        ref.invalidate(callsProvider);
      }
    });
  }

  Future<void> export(BuildContext button) async {
    final box = button.findRenderObject();
    final origin = box is RenderBox
        ? box.localToGlobal(Offset.zero) & box.size
        : null;
    if (!await confirm(
          'Export workspace data?',
          'The JSON contains your transcripts, settings, memories and related records. Queued audio bytes stay encrypted on this device.',
          'Export',
        ) ||
        !mounted) {
      return;
    }
    await perform(() async {
      final json = await (await store()).export();
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              Uint8List.fromList(utf8.encode(json)),
              mimeType: 'application/json',
            ),
          ],
          fileNameOverrides: const ['sypha-export.json'],
          sharePositionOrigin: origin,
        ),
      );
    });
  }

  Future<void> deleteAll() async {
    final session = ref.read(sessionProvider);
    final owner = session.owner;
    final guest = session.guest;
    final gateway = ref.read(privacyGatewayProvider);
    var remote = gateway.available;
    final approvals = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dialog, setDialog) => AlertDialog(
          title: const Text('Delete all workspace data?'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'This permanently removes local transcripts, reminders, modes, audio and personal data for this workspace.',
              ),
              if (gateway.available)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: remote,
                  title: const Text('Also delete gateway data'),
                  onChanged: (value) => setDialog(() => remote = value == true),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Delete workspace data'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || approvals != true) return;
    await perform(() async {
      final local = await store();
      if (local.owner != owner) return;
      if (remote) await gateway.post({'confirmed': true});
      for (final id in await local.reminders()) {
        await const MethodChannel(
          'app.syphasync/reminders',
        ).invokeMethod<bool>('cancel', {'id': id});
      }
      await local.deleteWorkspace();
      if (session.owner == local.owner) await session.end();
      if (guest) {
        await forgetGuestCredential(local.owner);
        ref.invalidate(guestCredentialProvider(local.owner));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final policy = ref.watch(privacySettingsProvider);
    final queue = ref.watch(offlineQueueProvider);
    final gateway = ref.watch(multilingualGatewayProvider);
    ref.watch(privacyGatewayProvider);
    final modeGateway = ref.watch(modeSyncProvider);
    final owner = ref.watch(sessionProvider.select((session) => session.owner));
    final modeStatus = owner == null
        ? null
        : ref.watch(modeSyncStatusProvider(owner));
    return Scaffold(
      appBar: AppBar(title: const Text('Privacy & offline')),
      body: SafeArea(
        child: policy.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => Center(
            child: OutlinedButton(
              onPressed: () => ref.invalidate(privacySettingsProvider),
              child: const Text('Retry loading privacy settings'),
            ),
          ),
          data: (data) => Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: data.localOnly,
                    title: const Text('Local-only mode'),
                    subtitle: const Text(
                      'Use a supported offline speech model and disable cloud writing, speech and sync.',
                    ),
                    onChanged: busy
                        ? null
                        : (value) => update(data.copyWith(localOnly: value)),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: data.cloudSpeech,
                    title: const Text('Allow online speech recognition'),
                    subtitle: const Text(
                      'When off, the recorder requires an installed on-device recognizer.',
                    ),
                    onChanged: busy || data.localOnly
                        ? null
                        : (value) => update(data.copyWith(cloudSpeech: value)),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: data.autoSync,
                    title: const Text('Process queue automatically'),
                    subtitle: const Text(
                      'When the app resumes, send queued clips to the configured speech provider.',
                    ),
                    onChanged: busy || !data.canSendAudio
                        ? null
                        : (value) => update(data.copyWith(autoSync: value)),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: data.syncModes,
                    title: const Text('Sync custom modes'),
                    subtitle: Text(
                      data.syncModes && modeStatus != null
                          ? modeStatus
                          : 'Sync the workspace mode library when the app resumes.',
                    ),
                    onChanged:
                        busy || (!data.syncModes && !modeGateway.available)
                        ? null
                        : (value) => update(data.copyWith(syncModes: value)),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int>(
                    key: ValueKey('audio-${data.audioDays}'),
                    initialValue: data.audioDays,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Keep queued audio',
                    ),
                    items: [
                      for (final days in [1, 7, 30])
                        DropdownMenuItem(
                          value: days,
                          child: Text('$days ${days == 1 ? 'day' : 'days'}'),
                        ),
                    ],
                    onChanged: busy
                        ? null
                        : (days) => update(
                            data.copyWith(audioDays: days),
                            purges: days! < data.audioDays,
                          ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int>(
                    key: ValueKey('transcript-${data.transcriptDays}'),
                    initialValue: data.transcriptDays,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Keep transcripts',
                    ),
                    items: [
                      for (final days in [0, 7, 30, 90])
                        DropdownMenuItem(
                          value: days,
                          child: Text(
                            days == 0 ? 'Keep until deleted' : '$days days',
                          ),
                        ),
                    ],
                    onChanged: busy
                        ? null
                        : (value) => update(
                            data.copyWith(transcriptDays: value),
                            purges:
                                value! > 0 &&
                                (data.transcriptDays == 0 ||
                                    value < data.transcriptDays),
                          ),
                  ),
                  const SizedBox(height: 20),
                  const Divider(),
                  const SizedBox(height: 16),
                  const Text(
                    'Encrypted audio queue',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: busy
                            ? null
                            : () => context.push('/offline-record'),
                        icon: const Icon(Icons.mic_none),
                        label: const Text('Record offline'),
                      ),
                      if (gateway.available)
                        OutlinedButton(
                          onPressed:
                              busy || queue.valueOrNull?.isNotEmpty != true
                              ? null
                              : () async {
                                  if (await confirm(
                                        'Transcribe queued audio?',
                                        'The configured speech provider will receive your recordings.',
                                        'Send recordings',
                                      ) &&
                                      mounted) {
                                    await perform(
                                      () => ref
                                          .read(offlineSyncProvider)
                                          .run(manual: true),
                                    );
                                  }
                                },
                          child: const Text('Transcribe now'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  queue.when(
                    loading: () => const LinearProgressIndicator(),
                    error: (_, _) => TextButton(
                      onPressed: () => ref.invalidate(offlineQueueProvider),
                      child: const Text('Retry loading audio'),
                    ),
                    data: (items) => Column(
                      children: [
                        if (items.isEmpty)
                          const ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text('No audio is queued.'),
                          ),
                        for (final row in items)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              MaterialLocalizations.of(
                                context,
                              ).formatMediumDate(row.created),
                            ),
                            subtitle: Text(
                              row.error ?? 'Waiting for transcription',
                            ),
                            trailing: IconButton(
                              tooltip: 'Delete queued audio',
                              icon: const Icon(Icons.delete_outline),
                              onPressed: busy
                                  ? null
                                  : () async {
                                      if (await confirm(
                                            'Delete this recording?',
                                            'The queued audio will be removed from this device.',
                                            'Delete',
                                          ) &&
                                          mounted) {
                                        await perform(() async {
                                          await (await store()).remove(row.id);
                                          if (mounted) {
                                            ref.invalidate(
                                              offlineQueueProvider,
                                            );
                                          }
                                        });
                                      }
                                    },
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (!gateway.available)
                    const Text(
                      'Queue processing requires online speech access and a configured speech gateway.',
                    ),
                  const SizedBox(height: 20),
                  const Divider(),
                  const SizedBox(height: 16),
                  const Text(
                    'Workspace data',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Builder(
                        builder: (button) => OutlinedButton(
                          onPressed: busy ? null : () => export(button),
                          child: const Text('Export workspace'),
                        ),
                      ),
                      OutlinedButton(
                        onPressed: busy ? null : deleteAll,
                        child: const Text('Delete workspace data'),
                      ),
                    ],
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
