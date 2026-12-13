import 'dart:convert';

import 'package:flutter_appauth/flutter_appauth.dart';
import 'package:http/http.dart' as http;

/// Email and social providers are configured on the issuer's hosted login page.
abstract interface class IdentityProvider {
  bool get configured;
  Future<({String key, String accessToken})> signIn();
}

class HostedIdentity implements IdentityProvider {
  const HostedIdentity({
    this.issuer = const String.fromEnvironment('OIDC_ISSUER'),
    this.client = const String.fromEnvironment('OIDC_CLIENT_ID'),
    this.userInfo = const String.fromEnvironment('OIDC_USERINFO_URL'),
  });
  final String issuer, client, userInfo;

  @override
  bool get configured =>
      client.isNotEmpty && _secure(issuer) && _secure(userInfo);

  static bool _secure(String value) {
    final uri = Uri.tryParse(value);
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty;
  }

  @override
  Future<({String key, String accessToken})> signIn() async {
    if (!configured) throw StateError('Sign-in is not configured.');
    final tokens = await const FlutterAppAuth().authorizeAndExchangeCode(
      AuthorizationTokenRequest(
        client,
        'app.syphasync.mobile:/callback',
        issuer: issuer,
        scopes: ['openid', 'profile', 'email'],
        promptValues: ['select_account'],
      ),
    );
    final token = tokens.accessToken;
    if (token == null || token.isEmpty) throw StateError('No access token.');
    final response = await http
        .get(Uri.parse(userInfo), headers: {'Authorization': 'Bearer $token'})
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw StateError('Sign-in could not be verified.');
    }
    final subject = jsonDecode(response.body)['sub'];
    if (subject is! String || subject.isEmpty) {
      throw const FormatException('Missing subject.');
    }
    return (key: jsonEncode([issuer, subject]), accessToken: token);
  }
}
