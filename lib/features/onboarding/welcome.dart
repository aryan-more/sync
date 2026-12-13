import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../app/providers.dart';
import '../../app/theme.dart';
import '../authentication/guest_identity.dart';
import '../authentication/password_identity.dart';
import '../authentication/password_sign_in.dart';

class Welcome extends ConsumerStatefulWidget {
  const Welcome({super.key, this.fromGuest = false});
  final bool fromGuest;
  @override
  ConsumerState<Welcome> createState() => _WelcomeState();
}

class _WelcomeState extends ConsumerState<Welcome> {
  bool busy = false;
  Future<void> enterWithPassword() async {
    final identity = ref.read(passwordIdentityProvider);
    final result = await showDialog<PasswordSession>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PasswordSignIn(identity: identity),
    );
    if (!mounted || result == null) return;
    await enter(
      guest: false,
      passwordSession: result,
      revoke: () => identity.signOut(result.accessToken),
    );
  }

  Future<void> enter({
    required bool guest,
    String? guestCode,
    PasswordSession? passwordSession,
    Future<void> Function()? revoke,
  }) async {
    final hosted = ref.read(identityProvider);
    if (!guest && passwordSession == null && !hosted.configured) {
      notice(
        context,
        'Configure a hosted sign-in provider to open its sign-in page.',
      );
      return;
    }
    setState(() => busy = true);
    try {
      final identity =
          passwordSession ?? (guest ? null : await hosted.signIn());
      if (!mounted) return;
      final store = await ref.read(storageProvider.future);
      final id = await store.enter(identity?.key ?? 'guest');
      if (guestCode != null) {
        final linked = await linkGuestCredential(id, guestCode);
        if (!mounted) return;
        if (!linked) {
          notice(context, 'This device already has a guest workspace.');
          return;
        }
        ref.invalidate(guestCredentialProvider(id));
      }
      if (!mounted) return;
      await ref
          .read(sessionProvider)
          .open(
            store,
            id,
            asGuest: guest,
            token: identity?.accessToken,
            revoke: revoke,
          );
    } catch (_) {
      if (mounted) {
        notice(
          context,
          guest
              ? 'Could not open local storage. Please try again.'
              : 'Sign-in was canceled or unavailable. Retry or continue as guest.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> linkGuest() async {
    final form = GlobalKey<FormState>();
    var code = '';
    final result = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Link a guest workspace'),
        content: Form(
          key: form,
          child: TextFormField(
            autofocus: true,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(
              labelText: 'Guest sync code',
              helperText: 'Copy the code from Settings on your other device.',
              helperMaxLines: 2,
            ),
            onChanged: (value) => code = value.trim(),
            validator: (_) =>
                validGuestCode(code) ? null : 'Paste a valid guest sync code.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(dialog, code);
            },
            child: const Text('Link workspace'),
          ),
        ],
      ),
    );
    if (mounted && result != null) {
      await enter(guest: true, guestCode: result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.all(20),
              child: Row(
                children: [
                  BrandTile(size: 36),
                  SizedBox(width: 10),
                  Text(
                    'Sypha Sync',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
            const Divider(),
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(28),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 410),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.graphic_eq, size: 42, color: colors.primary),
                        const SizedBox(height: 24),
                        const Text(
                          'Speak naturally.\nKeep your words.',
                          style: TextStyle(
                            fontFamily: 'serif',
                            fontSize: 36,
                            height: 1.14,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Turn speech into editable transcripts and keep a searchable history on this device.',
                          style: TextStyle(
                            color: colors.onSurfaceVariant,
                            fontSize: 16,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 24),
                        FilledButton.icon(
                          onPressed: busy
                              ? null
                              : widget.fromGuest
                              ? () {
                                  if (context.canPop()) {
                                    context.pop();
                                  } else {
                                    context.go('/calls');
                                  }
                                }
                              : () => enter(guest: true),
                          icon: const Icon(Icons.arrow_forward, size: 18),
                          label: Text(
                            widget.fromGuest
                                ? 'Back to guest workspace'
                                : 'Continue as guest',
                          ),
                        ),
                        TextButton(
                          onPressed: busy ? null : enterWithPassword,
                          child: const Text('Sign in with email and password'),
                        ),
                        TextButton(
                          onPressed: busy ? null : () => enter(guest: false),
                          child: const Text(
                            'Sign in with email or social account',
                          ),
                        ),
                        if (!widget.fromGuest)
                          TextButton(
                            onPressed: busy ? null : linkGuest,
                            child: const Text('Link a guest workspace'),
                          ),
                        if (busy)
                          const Padding(
                            padding: EdgeInsets.only(top: 16),
                            child: LinearProgressIndicator(),
                          ),
                        const SizedBox(height: 20),
                        const Divider(),
                        const SizedBox(height: 16),
                        const Text(
                          'Microphone & privacy',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Recording begins when you tap the microphone. Your system speech service may process audio online. Sypha Sync saves only the transcripts you choose to keep.',
                          style: TextStyle(
                            color: colors.onSurfaceVariant,
                            height: 1.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
