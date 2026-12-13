import 'dart:convert';
import 'package:http/http.dart' as http;
import 'gateway_config.dart';

class GatewayFailure implements Exception {
  const GatewayFailure(this.message);
  final String message;
}

class DraftGateway {
  const DraftGateway(
    this.endpoint,
    this.token, {
    this.label = 'writing service',
    this.timeout = const Duration(seconds: 30),
  });
  final Uri? endpoint;
  final String? token;
  final String label;
  final Duration timeout;

  bool get available =>
      (endpoint?.scheme == 'https' || isTestEndpoint(endpoint)) &&
      endpoint!.host.isNotEmpty &&
      token?.isNotEmpty == true;

  Future<Object?> post(Map<String, Object?> payload) async {
    if (!available) {
      throw GatewayFailure(
        'Check the gateway configuration and cloud access for the $label.',
      );
    }
    final client = http.Client();
    try {
      final response = await (() async {
        final request = http.Request('POST', endpoint!)
          ..followRedirects = false
          ..headers.addAll({
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          })
          ..body = jsonEncode(payload);
        return http.Response.fromStream(await client.send(request));
      })().timeout(timeout);
      if (response.statusCode == 401) {
        throw GatewayFailure(
          'The $label could not verify this workspace. Reopen the workspace and try again.',
        );
      }
      if (response.statusCode == 403) {
        throw GatewayFailure(
          'This workspace does not have access to that resource.',
        );
      }
      if (response.statusCode == 429) {
        if (response.headers['x-sypha-quota'] == 'monthly') {
          throw const GatewayFailure(
            'The workspace reached its monthly cloud request limit.',
          );
        }
        throw GatewayFailure('The $label is busy. Try again shortly.');
      }
      if (response.statusCode == 409) {
        throw const GatewayFailure(
          'Cloud data changed on another device. Review the latest version before uploading.',
        );
      }
      if (response.statusCode != 200) {
        throw GatewayFailure('The $label could not complete the request.');
      }
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on GatewayFailure {
      rethrow;
    } catch (_) {
      throw GatewayFailure(
        'Could not reach the $label. Your draft is still here.',
      );
    } finally {
      client.close();
    }
  }
}
