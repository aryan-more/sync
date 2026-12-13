import 'dart:convert';

import 'package:http/http.dart' as http;
import '../../core/gateway_config.dart';

typedef PasswordSession = ({String key, String accessToken});

class PasswordSignInFailure implements Exception {
  const PasswordSignInFailure(this.message);
  final String message;
}

class PasswordIdentity {
  const PasswordIdentity({
    this.loginUrl = const String.fromEnvironment('SYPHA_PASSWORD_AUTH_URL'),
  });

  final String loginUrl;
  Uri? get _uri => Uri.tryParse(loginUrl);
  bool get configured {
    final uri = _uri;
    return uri != null &&
        (uri.scheme == 'https' || isTestEndpoint(uri)) &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty &&
        !uri.hasFragment &&
        !uri.hasQuery &&
        uri.path.endsWith('/v1/auth/login');
  }

  Future<PasswordSession> signIn(String email, String password) async {
    final response = await _post(
      _uri,
      fields: {'email': email, 'password': password},
    );
    switch (response.statusCode) {
      case 200:
        final data = jsonDecode(response.body);
        if (data case {
          'subject': final String subject,
          'access_token': final String token,
        } when subject.isNotEmpty && token.startsWith('sypha_password_')) {
          return (
            key: jsonEncode(['sypha:password', subject]),
            accessToken: token,
          );
        }
        throw const PasswordSignInFailure(
          'Sign-in returned an invalid session.',
        );
      case 401:
        throw const PasswordSignInFailure('Email or password is incorrect.');
      case 429:
        throw const PasswordSignInFailure(
          'Too many sign-in attempts. Try again later.',
        );
      default:
        throw const PasswordSignInFailure(
          'Email sign-in is unavailable. Try again.',
        );
    }
  }

  Future<void> signOut(String token) async {
    final uri = _uri;
    await _post(
      uri?.replace(
        pathSegments: [
          ...uri.pathSegments.take(uri.pathSegments.length - 1),
          'logout',
        ],
      ),
      token: token,
    );
  }

  Future<http.Response> _post(
    Uri? uri, {
    Map<String, String>? fields,
    String? token,
  }) async {
    if (!configured || uri == null) {
      throw const PasswordSignInFailure(
        'Configure a gateway to sign in with email, or continue as guest.',
      );
    }
    final client = http.Client();
    try {
      final request = http.Request('POST', uri)..followRedirects = false;
      if (fields != null) {
        request.headers['Content-Type'] = 'application/json';
        request.body = jsonEncode(fields);
      }
      if (token != null) request.headers['Authorization'] = 'Bearer $token';
      return await client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 12));
    } finally {
      client.close();
    }
  }
}
