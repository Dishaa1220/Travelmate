import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config.dart';

class ApiException implements Exception {
  final String message;
  final int? statusCode;
  final String? code;

  ApiException(this.message, {this.statusCode, this.code});

  @override
  String toString() => message;
}

/// Talks to the Flask backend. Login itself is handled by Firebase
/// (see auth_service.dart); this class attaches the Firebase ID token
/// to every request.
class ApiService {
  ApiService._() {
    FirebaseAuth.instance.authStateChanges().listen((user) {
      authState.value = user != null;
    });
  }

  static final ApiService instance = ApiService._();

  final ValueNotifier<bool> authState =
      ValueNotifier<bool>(FirebaseAuth.instance.currentUser != null);

  User? get _user => FirebaseAuth.instance.currentUser;

  bool get isLoggedIn => _user != null;
  String? get userName => _user?.displayName;
  String? get userEmail => _user?.email;
  String? get userId => _user?.uid;

  /// Kept so old code that calls it still compiles. Firebase restores the
  /// session by itself, so there is nothing to load.
  Future<void> loadSession() async {}

  Future<void> logout() async {
    await FirebaseAuth.instance.signOut();
  }

  // ---------------------------------------------------------------- HTTP

  Future<dynamic> get(String path, {Map<String, String>? query}) {
    final uri =
        Uri.parse('${Config.baseUrl}$path').replace(queryParameters: query);
    return _request('GET', uri);
  }

  Future<dynamic> post(String path, Map<String, dynamic> body) =>
      _request('POST', Uri.parse('${Config.baseUrl}$path'), body: body);

  Future<dynamic> put(String path, Map<String, dynamic> body) =>
      _request('PUT', Uri.parse('${Config.baseUrl}$path'), body: body);

  Future<dynamic> delete(String path) =>
      _request('DELETE', Uri.parse('${Config.baseUrl}$path'));

  Future<Map<String, String>> _headers({bool forceRefresh = false}) async {
    final token = await _user?.getIdToken(forceRefresh);
    return {
      'Content-Type': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    };
  }

  Future<http.Response> _once(
    String method,
    Uri uri,
    Map<String, dynamic>? body, {
    bool forceRefresh = false,
  }) async {
    final headers = await _headers(forceRefresh: forceRefresh);
    final encoded = body == null ? null : jsonEncode(body);

    switch (method) {
      case 'POST':
        return http.post(uri, headers: headers, body: encoded);
      case 'PUT':
        return http.put(uri, headers: headers, body: encoded);
      case 'DELETE':
        return http.delete(uri, headers: headers);
      default:
        return http.get(uri, headers: headers);
    }
  }

  Future<dynamic> _request(
    String method,
    Uri uri, {
    Map<String, dynamic>? body,
  }) async {
    try {
      const timeout = Duration(seconds: 30);

      var response = await _once(method, uri, body).timeout(timeout);

      // An expired token returns 401: get a fresh one and retry once.
      if (response.statusCode == 401 && isLoggedIn) {
        response = await _once(method, uri, body, forceRefresh: true)
            .timeout(timeout);
      }

      dynamic data;
      if (response.body.isNotEmpty) {
        try {
          data = jsonDecode(response.body);
        } on FormatException {
          throw ApiException(
            'The server returned an invalid response.',
            statusCode: response.statusCode,
            code: 'invalid_response',
          );
        }
      }

      if (response.statusCode >= 200 && response.statusCode < 300) {
        return data;
      }

      final serverMessage =
          data is Map ? (data['error'] ?? data['message'])?.toString() : null;

      throw ApiException(
        _errorMessage(response.statusCode, serverMessage),
        statusCode: response.statusCode,
        code: 'http_${response.statusCode}',
      );
    } on ApiException {
      rethrow;
    } on FirebaseAuthException {
      throw ApiException(
        'Your session has expired. Please log in again.',
        statusCode: 401,
        code: 'session_expired',
      );
    } on TimeoutException {
      throw ApiException('The request timed out. Please try again.',
          code: 'timeout');
    } on SocketException {
      throw ApiException(
        'Cannot connect to the server. Check your internet connection.',
        code: 'network_error',
      );
    } on http.ClientException {
      throw ApiException('A network error occurred. Please try again.',
          code: 'network_error');
    } catch (_) {
      throw ApiException('Something went wrong. Please try again.',
          code: 'unknown_error');
    }
  }

  String _errorMessage(int statusCode, String? serverMessage) {
    if (serverMessage != null && serverMessage.trim().isNotEmpty) {
      return serverMessage;
    }
    switch (statusCode) {
      case 400:
        return 'Invalid request. Please check your information.';
      case 401:
        return 'You are not authorized. Please log in again.';
      case 403:
        return 'You do not have permission to perform this action.';
      case 404:
        return 'The requested information was not found.';
      case 409:
        return 'This information already exists.';
      case 422:
        return 'Please check the information you entered.';
      case 429:
        return 'Too many requests. Please try again later.';
      case 500:
        return 'A server error occurred. Please try again later.';
      case 502:
      case 503:
      case 504:
        return 'The server is temporarily unavailable.';
      default:
        return 'Request failed ($statusCode). Please try again.';
    }
  }

  // ------------------------------------------------------------- Profile

  /// Read from Firebase, so no backend call is needed.
  Future<Map<String, dynamic>> fetchMyProfile() async {
    final user = _user;
    if (user == null) {
      throw ApiException('Please log in again.', code: 'session_expired');
    }
    await user.reload();
    final fresh = FirebaseAuth.instance.currentUser ?? user;
    return {
      'id': fresh.uid,
      'name': fresh.displayName ?? '',
      'email': fresh.email ?? '',
    };
  }

  /// Only the name can be changed here. Changing a Firebase email needs a
  /// verification step, so the email field is read-only in the profile screen.
  Future<Map<String, dynamic>> updateMyProfile({
    required String name,
    required String email,
  }) async {
    final user = _user;
    if (user == null) {
      throw ApiException('Please log in again.', code: 'session_expired');
    }
    await user.updateDisplayName(name.trim());
    await user.reload();
    return fetchMyProfile();
  }
}