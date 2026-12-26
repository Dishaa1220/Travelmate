import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config.dart';
import 'auth_service.dart';

class ChatService {
  static const Duration _timeout = Duration(seconds: 15);

  static String _url(String requestId) =>
      '${Config.baseUrl}/chat/$requestId/messages';

  static String _error(http.Response r) {
    try {
      return (jsonDecode(r.body)['error'] ?? 'Something went wrong.').toString();
    } catch (_) {
      return 'Something went wrong (${r.statusCode}).';
    }
  }

  static Future<List<Map<String, dynamic>>> getMessages(String requestId,
      {String? after}) async {
    final uri = Uri.parse(_url(requestId))
        .replace(queryParameters: after == null ? null : {'after': after});
    final r = await http
        .get(uri, headers: await AuthService.authHeaders())
        .timeout(_timeout);
    if (r.statusCode != 200) throw Exception(_error(r));
    return List<Map<String, dynamic>>.from(jsonDecode(r.body));
  }

  static Future<void> send(String requestId, String text) async {
    final r = await http
        .post(Uri.parse(_url(requestId)),
            headers: await AuthService.authHeaders(),
            body: jsonEncode({'text': text}))
        .timeout(_timeout);
    if (r.statusCode != 201) throw Exception(_error(r));
  }
}