import 'package:flutter/foundation.dart';

const _testUrl = String.fromEnvironment('SYPHA_TEST_GATEWAY_URL');
const _gatewayUrl = String.fromEnvironment('SYPHA_GATEWAY_URL');

Uri? get testGateway {
  if (!kDebugMode) return null;
  final uri = Uri.tryParse(_testUrl);
  return uri?.scheme == 'http' &&
          uri!.host == '127.0.0.1' &&
          uri.userInfo.isEmpty &&
          !uri.hasQuery &&
          !uri.hasFragment
      ? uri
      : null;
}

Uri? gatewayEndpoint(String configured, String path, {bool websocket = false}) {
  final local = testGateway;
  if (local != null) {
    final uri = local.resolve(path);
    return websocket ? uri.replace(scheme: 'ws', port: local.port) : uri;
  }
  if (configured.isNotEmpty) return Uri.tryParse(configured);
  final base = Uri.tryParse(_gatewayUrl);
  if (base == null || base.scheme != 'https' || base.host.isEmpty) return null;
  final uri = base.resolve(path);
  return websocket ? uri.replace(scheme: 'wss', port: base.port) : uri;
}

bool isTestEndpoint(Uri? uri) {
  final local = testGateway;
  return local != null &&
      uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'ws') &&
      uri.host == local.host &&
      uri.port == local.port &&
      uri.userInfo.isEmpty;
}
