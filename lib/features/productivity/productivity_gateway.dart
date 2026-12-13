import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/draft_gateway.dart';
import '../../core/gateway_config.dart';
import '../offline/privacy_store.dart';

final productivityGatewayProvider = Provider.family<DraftGateway, String>((
  ref,
  service,
) {
  final host = gatewayEndpoint(
    const String.fromEnvironment('SYPHA_PRODUCTIVITY_URL'),
    '/v1/productivity',
  );
  return DraftGateway(
    host?.replace(
      path: '${host.path.replaceFirst(RegExp(r'/$'), '')}/$service',
      query: null,
      fragment: null,
    ),
    ref.watch(cloudAccessTokenProvider),
    label: switch (service) {
      'history' => 'history sync service',
      'catalog' => 'shared library',
      'meetings' => 'calendar service',
      _ => 'subscription service',
    },
  );
});
