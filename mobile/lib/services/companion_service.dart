import 'dart:convert';

import 'package:http/http.dart' as http;

import 'auth_service.dart';

class CompanionService {
  // Use the same host as the rest of the app. On the Android emulator,
  // 10.0.2.2 is your PC; on a real phone, use your PC's IP address.
  static const String baseUrl = 'http://10.0.2.2:5000/api/companions';

  static Future<Map<String, String>> _headers() => AuthService.authHeaders();

  static String _error(http.Response r) {
    try {
      return (jsonDecode(r.body)['error'] ?? 'Something went wrong.').toString();
    } catch (_) {
      return 'Something went wrong (${r.statusCode}).';
    }
  }

  static Future<Map<String, dynamic>> getProfile() async {
    final r = await http.get(Uri.parse('$baseUrl/profile'), headers: await _headers());
    if (r.statusCode != 200) throw Exception(_error(r));
    return jsonDecode(r.body) as Map<String, dynamic>;
  }

  /// Returns null on success, or an error message.
  static Future<String?> saveProfile(Map<String, dynamic> data) async {
    final r = await http.put(Uri.parse('$baseUrl/profile'),
        headers: await _headers(), body: jsonEncode(data));
    return r.statusCode == 200 ? null : _error(r);
  }

  static Future<List<Map<String, dynamic>>> getMatches() async {
    final r = await http.get(Uri.parse('$baseUrl/matches'), headers: await _headers());
    if (r.statusCode != 200) throw Exception(_error(r));
    return List<Map<String, dynamic>>.from(jsonDecode(r.body));
  }

  static Future<String?> sendRequest(String toUser) async {
    final r = await http.post(Uri.parse('$baseUrl/requests'),
        headers: await _headers(), body: jsonEncode({'to_user': toUser}));
    return r.statusCode == 201 ? null : _error(r);
  }

  static Future<Map<String, dynamic>> getRequests() async {
    final r = await http.get(Uri.parse('$baseUrl/requests'), headers: await _headers());
    if (r.statusCode != 200) throw Exception(_error(r));
    return jsonDecode(r.body) as Map<String, dynamic>;
  }

  static Future<void> respond(String requestId, String action) async {
    await http.patch(Uri.parse('$baseUrl/requests/$requestId'),
        headers: await _headers(), body: jsonEncode({'action': action}));
  }
}