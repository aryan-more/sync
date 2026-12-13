import 'dart:async';
import 'dart:io';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/providers.dart';
import '../../core/draft_gateway.dart';
import '../authentication/guest_identity.dart';
import '../languages/cloud_transcriber.dart';
import '../languages/language_preferences.dart';
import '../modes/mode_store.dart';
import '../productivity/history_sync.dart';
import '../productivity/productivity_gateway.dart';
import 'privacy_store.dart';

final offlineSyncProvider = Provider((ref) => OfflineSync(ref));
final modeSyncStatusProvider = StateProvider.autoDispose
    .family<String?, String>((ref, owner) => null);

class OfflineSync {
  OfflineSync(this.ref);
  final Ref ref;
  bool _processing = false;

  Future<void> run({bool manual = false}) async {
    if (_processing) return;
    _processing = true;
    try {
      final store = await ref.read(privacyStoreProvider.future);
      if (store == null) return;
      final settings = await ref.read(privacySettingsProvider.future);
      await store.purge(settings);
      final session = ref.read(sessionProvider);
      if (session.owner != store.owner || settings.localOnly) return;
      if (session.guest &&
          (settings.syncModes ||
              settings.syncHistory ||
              settings.autoSync ||
              manual)) {
        await ref.read(guestCredentialProvider(store.owner).future);
        if (session.owner != store.owner) return;
      }
      final modeGateway = ref.read(modeSyncProvider);
      if (settings.syncModes && modeGateway.available) {
        final modes = await ref.read(modeStoreProvider.future);
        if (modes?.owner == store.owner &&
            ref.read(sessionProvider).owner == store.owner) {
          String? error;
          try {
            await modes!.sync(modeGateway);
            ref.invalidate(modesProvider);
          } catch (failure) {
            error = failure is GatewayFailure
                ? failure.message
                : 'Could not sync modes. Try again when connected.';
          }
          ref.read(modeSyncStatusProvider(store.owner).notifier).state = error;
        }
      }
      if (settings.syncHistory &&
          ref.read(sessionProvider).owner == store.owner &&
          ref.read(productivityGatewayProvider('history')).available) {
        final status = ref.read(
          historySyncStatusProvider(store.owner).notifier,
        );
        try {
          status.state = await ref.read(historySyncProvider).sync();
        } on HistoryConflict {
          status.state =
              'History changed on this device and in the cloud. Choose which copy to use.';
        } catch (failure) {
          status.state = failure is GatewayFailure
              ? failure.message
              : 'History sync could not finish.';
        }
      }
      if (!settings.canSendAudio || !(settings.autoSync || manual)) return;
      for (final row in (await store.queued()).take(4)) {
        if (ref.read(sessionProvider).owner != store.owner) break;
        final gateway = ref.read(multilingualGatewayProvider);
        if (!gateway.available) break;
        final audio = await store.claim(row.id, manual: manual);
        if (audio == null) continue;
        try {
          final result = await transcribeAudio(gateway, audio);
          if (ref.read(sessionProvider).owner != store.owner) break;
          await store.saveResult(row.id, result.text);
        } catch (error) {
          await store.fail(
            row.id,
            error is GatewayFailure
                ? error.message
                : 'Could not process this audio segment.',
          );
          break;
        }
      }
    } finally {
      _processing = false;
      ref.invalidate(offlineQueueProvider);
      ref.invalidate(callsProvider);
    }
  }

  Future<void> clearOldStaging() async {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    try {
      final earliest = DateTime.now().subtract(const Duration(hours: 2));
      await for (final item in Directory.systemTemp.list(followLinks: false)) {
        if (item is Directory &&
            item.uri.pathSegments
                    .where((part) => part.isNotEmpty)
                    .lastOrNull
                    ?.startsWith('sypha-audio-') ==
                true &&
            (await item.stat()).modified.isBefore(earliest)) {
          await item.delete(recursive: true);
        }
      }
    } on FileSystemException {
      // The operating system can remove its temporary files at any time.
    }
  }
}

class OfflineSyncObserver extends ConsumerStatefulWidget {
  const OfflineSyncObserver({super.key, required this.child});
  final Widget child;
  @override
  ConsumerState<OfflineSyncObserver> createState() =>
      _OfflineSyncObserverState();
}

class _OfflineSyncObserverState extends ConsumerState<OfflineSyncObserver>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final service = ref.read(offlineSyncProvider);
      unawaited(service.clearOldStaging());
      refresh();
    });
  }

  void refresh() =>
      unawaited(ref.read(offlineSyncProvider).run().catchError((_) {}));

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
      sessionProvider.select((session) => session.owner),
      (_, _) => refresh(),
    );
    ref.listen(privacySettingsProvider, (_, state) {
      if (state.hasValue) refresh();
    });
    return widget.child;
  }
}
