import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../app/providers.dart';
import '../../app/theme.dart';
import '../authentication/guest_identity.dart';

Future<void> updateTheme(
  BuildContext context,
  WidgetRef ref,
  ThemeMode next,
) async {
  try {
    await ref
        .read(sessionProvider)
        .changeTheme(ref.read(storageProvider).requireValue, next);
  } catch (_) {
    if (context.mounted) {
      notice(context, 'Could not save the theme. Please retry.');
    }
  }
}

class SettingsView extends ConsumerWidget {
  const SettingsView({super.key});

  Future<void> copyGuestSyncCode(
    BuildContext context,
    WidgetRef ref,
    String owner,
  ) async {
    final copy = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Copy guest sync code?'),
        content: const Text(
          'Anyone with this code can access the cloud data and connections for this guest workspace. Use it to link a device you control.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Copy code'),
          ),
        ],
      ),
    );
    if (copy != true || !context.mounted) return;
    try {
      final token = await ref.read(guestCredentialProvider(owner).future);
      await Clipboard.setData(ClipboardData(text: token));
      if (context.mounted) notice(context, 'Guest sync code copied.');
    } catch (_) {
      if (context.mounted) {
        notice(context, 'Could not copy the guest sync code.');
      }
    }
  }

  Future<void> copyGuestId(
    BuildContext context,
    WidgetRef ref,
    String owner,
  ) async {
    try {
      final token = await ref.read(guestCredentialProvider(owner).future);
      await Clipboard.setData(
        ClipboardData(text: await guestWorkspaceId(token)),
      );
      if (context.mounted) notice(context, 'Guest workspace ID copied.');
    } catch (_) {
      if (context.mounted) notice(context, 'Could not copy the workspace ID.');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const Text(
          'Appearance',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 18),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final mode in ThemeMode.values)
              ChoiceChip(
                label: Text(switch (mode) {
                  ThemeMode.light => 'Light',
                  ThemeMode.dark => 'Dark',
                  ThemeMode.system => 'System',
                }),
                selected: session.theme == mode,
                onSelected: (_) => updateTheme(context, ref, mode),
              ),
          ],
        ),
        const SizedBox(height: 24),
        const Divider(),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.tune),
          title: const Text('Personalization'),
          subtitle: const Text('Vocabulary, replacements and writing profiles'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push('/personalization'),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.language),
          title: const Text('Languages'),
          subtitle: const Text('Recognition and translation'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push('/languages'),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.shield_outlined),
          title: const Text('Privacy & offline'),
          subtitle: const Text('Local-only mode and data controls'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push('/privacy'),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.sync_outlined),
          title: const Text('History sync'),
          subtitle: const Text('Sync saved transcripts across your devices'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push('/history-sync'),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.receipt_long_outlined),
          title: const Text('Subscription & usage'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push('/subscription'),
        ),
        const Divider(),
        const SizedBox(height: 24),
        const Text(
          'Recording & storage',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 18),
        ),
        const SizedBox(height: 8),
        const Text(
          'History is available offline on this device. Speech recognition uses the device language and may require a connection. Recording pauses when you leave the app.',
        ),
        const SizedBox(height: 24),
        const Divider(),
        const SizedBox(height: 24),
        Text(
          session.guest ? 'Guest workspace' : 'Personal workspace',
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 18),
        ),
        const SizedBox(height: 8),
        Text(
          session.guest
              ? 'Anyone using guest mode on this device can access this history.'
              : 'Sign in again to access your history after restarting.',
        ),
        const SizedBox(height: 12),
        if (session.guest && session.owner != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => copyGuestId(context, ref, session.owner!),
              child: const Text('Copy workspace ID for team access'),
            ),
          ),
        if (session.guest && session.owner != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => copyGuestSyncCode(context, ref, session.owner!),
              child: const Text('Copy guest sync code'),
            ),
          ),
        if (session.guest)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => context.push('/welcome?from=guest'),
              child: const Text('Sign in to an account'),
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton(
            onPressed: () async {
              try {
                await session.leave(ref.read(storageProvider).requireValue);
              } catch (_) {
                if (context.mounted) {
                  notice(context, 'Could not leave the workspace. Try again.');
                }
              }
            },
            child: Text(session.guest ? 'Leave guest mode' : 'Sign out'),
          ),
        ),
      ],
    );
  }
}
