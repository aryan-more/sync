import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../app/providers.dart';
import '../../core/draft_gateway.dart';
import 'productivity_gateway.dart';

class SubscriptionView extends ConsumerStatefulWidget {
  const SubscriptionView({super.key});

  @override
  ConsumerState<SubscriptionView> createState() => _SubscriptionViewState();
}

class _SubscriptionViewState extends ConsumerState<SubscriptionView> {
  String? error;
  bool busy = false;
  bool premium = false;
  String? customer, period;
  int used = 0, limit = 0;
  List<Package> plans = const [];
  String? get publicKey {
    if (Platform.isIOS) {
      return const String.fromEnvironment('SYPHA_REVENUECAT_IOS_KEY');
    }
    if (Platform.isAndroid) {
      return const String.fromEnvironment('SYPHA_REVENUECAT_ANDROID_KEY');
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          ref.read(productivityGatewayProvider('subscription')).available) {
        run(() => load(refresh: false));
      }
    });
  }

  Future<void> run(Future<void> Function() task) async {
    if (busy || !mounted) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await task();
    } on PlatformException catch (problem) {
      if (mounted &&
          PurchasesErrorHelper.getErrorCode(problem) !=
              PurchasesErrorCode.purchaseCancelledError) {
        setState(
          () => error = 'The app store could not complete this request.',
        );
      }
    } catch (problem) {
      if (mounted) {
        setState(
          () => error = problem is GatewayFailure
              ? problem.message
              : 'Could not load subscription details.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> load({required bool refresh, bool offerings = true}) async {
    final owner = ref.read(sessionProvider).owner;
    final result = await ref
        .read(productivityGatewayProvider('subscription'))
        .post({'refresh': refresh});
    if (!mounted || owner != ref.read(sessionProvider).owner) return;
    if (result is! Map) throw const FormatException();
    final id = result['customer'] as String;
    final key = publicKey;
    final storeEnabled =
        result['billing'] == true && key != null && key.isNotEmpty;
    setState(() {
      customer = storeEnabled ? id : null;
      premium = result['premium'] == true;
      used = result['used'] as int;
      limit = result['limit'] as int;
      period = result['period'] as String;
    });
    if (storeEnabled && offerings) {
      await configure(key, id);
      final items =
          (await Purchases.getOfferings()).current?.availablePackages ??
          const <Package>[];
      if (mounted && owner == ref.read(sessionProvider).owner) {
        setState(() => plans = items);
      }
    }
  }

  Future<void> configure(String key, String id) async {
    if (!await Purchases.isConfigured) {
      await Purchases.configure(PurchasesConfiguration(key)..appUserID = id);
    } else if (await Purchases.appUserID != id) {
      await Purchases.logIn(id);
    }
  }

  Future<void> storeAction(Package? plan) async {
    final id = customer;
    final key = publicKey;
    if (id == null ||
        key == null ||
        !ref.read(productivityGatewayProvider('subscription')).available) {
      return;
    }
    final owner = ref.read(sessionProvider).owner;
    await run(() async {
      await configure(key, id);
      if (!mounted ||
          owner != ref.read(sessionProvider).owner ||
          !ref.read(productivityGatewayProvider('subscription')).available) {
        return;
      }
      if (plan == null) {
        await Purchases.restorePurchases();
      } else {
        await Purchases.purchase(PurchaseParams.package(plan));
      }
      if (mounted && owner == ref.read(sessionProvider).owner) {
        await load(refresh: true, offerings: false);
      }
    });
  }

  Future<void> manage() async {
    final store = Platform.isIOS
        ? Uri.https('apps.apple.com', '/account/subscriptions')
        : Uri.https('play.google.com', '/store/account/subscriptions');
    if (!await launchUrl(store, mode: LaunchMode.externalApplication) &&
        mounted) {
      setState(
        () => error = 'Could not open your app store’s subscription settings.',
      );
    }
  }

  String durationLabel(String? value) => switch (value) {
    'P1W' => 'per week',
    'P1M' => 'per month',
    'P2M' => 'every 2 months',
    'P3M' => 'every 3 months',
    'P6M' => 'every 6 months',
    'P1Y' => 'per year',
    null => 'one-time purchase',
    _ => 'per $value billing period',
  };

  @override
  Widget build(BuildContext context) {
    final gateway = productivityGatewayProvider('subscription');
    final online = ref.watch(gateway).available;
    ref.listen(gateway, (previous, next) {
      if (previous?.available != true && next.available) {
        run(() => load(refresh: false));
      }
    });
    final platform = Platform.isIOS || Platform.isAndroid;
    return Scaffold(
      appBar: AppBar(title: const Text('Subscription & usage')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                if (!online)
                  const Text(
                    'Usage details need a configured gateway and cloud access enabled.',
                  ),
                if (online && period != null) ...[
                  Text(
                    premium ? 'Sypha Pro' : 'Sypha Free',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  Text('$used of $limit cloud requests used in $period (UTC).'),
                  const SizedBox(height: 8),
                  LinearProgressIndicator(
                    value: limit == 0 ? 0 : (used / limit).clamp(0.0, 1.0),
                    semanticsLabel: 'Monthly cloud requests',
                    semanticsValue: '$used of $limit',
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Cloud writing, workflow planning, speech and memory embeddings count toward this limit.',
                  ),
                  const SizedBox(height: 16),
                ],
                if (online && !premium && customer != null) ...[
                  for (final plan in plans)
                    Card(
                      child: ListTile(
                        title: Text(plan.storeProduct.title),
                        subtitle: Text(
                          '${plan.storeProduct.description}\n${plan.storeProduct.priceString} ${durationLabel(plan.storeProduct.subscriptionPeriod)}',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: busy ? null : () => storeAction(plan),
                      ),
                    ),
                  if (plans.isNotEmpty)
                    const Text(
                      'Recurring subscriptions renew unless canceled in your app store. Review the price and terms in the store before purchase.',
                    ),
                  if (plans.isEmpty && !busy)
                    const Text('The app store has no offers for this account.'),
                ],
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (online)
                      OutlinedButton(
                        onPressed: busy
                            ? null
                            : () => run(() => load(refresh: true)),
                        child: const Text('Refresh usage'),
                      ),
                    if (online && customer != null)
                      OutlinedButton(
                        onPressed: busy ? null : () => storeAction(null),
                        child: const Text('Restore purchases'),
                      ),
                    if (platform)
                      TextButton(
                        onPressed: busy ? null : manage,
                        child: const Text('Manage in app store'),
                      ),
                  ],
                ),
                if (busy)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: LinearProgressIndicator(),
                  ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Semantics(liveRegion: true, child: Text(error!)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
