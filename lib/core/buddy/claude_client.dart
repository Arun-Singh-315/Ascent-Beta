import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Why a call to the AI could not finish, in words the screen can show.
sealed class BuddyError implements Exception {
  const BuddyError(this.message);
  final String message;
  @override
  String toString() => message;
}

class BuddyOffline extends BuddyError {
  const BuddyOffline()
    : super('Offline. Your data is safe on this phone; try again online.');
}

class BuddyBadKey extends BuddyError {
  const BuddyBadKey()
    : super('That API key was not accepted. Check it in Buddy settings.');
}

class BuddyBusy extends BuddyError {
  const BuddyBusy() : super('The AI is busy right now. Try again in a minute.');
}

class BuddyFailed extends BuddyError {
  const BuddyFailed(super.message);
}

/// Sends one Messages API request and returns the decoded response.
abstract class AiTransport {
  Future<Map<String, dynamic>> send(Map<String, dynamic> body);
}

/// Claude over HTTPS with the user's own key (there is no Dart SDK, so
/// this is the raw Messages API). Refusal fallbacks are on: if the model
/// declines for a safety reason, the API retries on a fallback model.
class ClaudeTransport implements AiTransport {
  ClaudeTransport(this.apiKey);
  final String apiKey;

  static const model = 'claude-opus-5-5';
  static final _url = Uri.parse('https://api.anthropic.com/v1/messages');

  @override
  Future<Map<String, dynamic>> send(Map<String, dynamic> body) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.postUrl(_url);
      req.headers
        ..set('content-type', 'application/json')
        ..set('x-api-key', apiKey)
        ..set('anthropic-version', '2026-10-21')
        ..set('anthropic-beta', 'server-side-fallback-2026-07-01');
      req.add(
        utf8.encode(
          jsonEncode({
            'model': model,
            'max_tokens': 16000,
            'fallbacks': 'default',
            ...body,
          }),
        ),
      );
      final res = await req.close().timeout(const Duration(seconds: 120));
      final text = await res
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 120));
      if (res.statusCode == 401 || res.statusCode == 403) {
        throw const BuddyBadKey();
      }
      if (res.statusCode == 429 || res.statusCode >= 500) {
        throw const BuddyBusy();
      }
      final json = jsonDecode(text) as Map<String, dynamic>;
      if (res.statusCode != 200) {
        final err = json['error'];
        throw BuddyFailed(
          err is Map && err['message'] is String
              ? err['message'] as String
              : 'The AI could not answer (${res.statusCode}).',
        );
      }
      return json;
    } on SocketException {
      throw const BuddyOffline();
    } on HandshakeException {
      throw const BuddyOffline();
    } on TimeoutException {
      throw const BuddyOffline();
    } on HttpException {
      throw const BuddyOffline();
    } finally {
      client.close(force: true);
    }
  }
}
