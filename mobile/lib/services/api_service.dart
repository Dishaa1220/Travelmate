
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';

class ApiException implements Exception {
  final String message;
  final int? statusCode;
  final String? code;

  ApiException(
    this.message, {
    this.statusCode,
    this.code,
  });

  @override
  String toString() => message;
}

class ApiService {
  ApiService._();

  static final ApiService instance = ApiService._();

  static const String _tokenStorageKey = 'auth_token';

  final FlutterSecureStorage _secureStorage =
      const FlutterSecureStorage();

  final ValueNotifier<bool> authState = ValueNotifier<bool>(false);

  String? _token;
  String? userName;
  String? userEmail;
  String? userId;

  bool get isLoggedIn => _token != null && _token!.isNotEmpty;

  Future<void> loadSession() async {
    final prefs = await SharedPreferences.getInstance();

    var savedToken =
        await _secureStorage.read(key: _tokenStorageKey);

    final legacyToken = prefs.getString('token');

    if ((savedToken == null || savedToken.isEmpty) &&
        legacyToken != null &&
        legacyToken.isNotEmpty) {
      await _secureStorage.write(
        key: _tokenStorageKey,
        value: legacyToken,
      );
      savedToken = legacyToken;
    }

    await prefs.remove('token');

    _token = savedToken;
    userName = prefs.getString('user_name');
    userEmail = prefs.getString('user_email');
    userId = prefs.getString('user_id');

    authState.value = isLoggedIn;
  }

  Future<void> _saveSession(
    String token,
    Map<String, dynamic> user, {
    bool remember = true,
  }) async {
    _token = token;
    _setUser(user);

    final prefs = await SharedPreferences.getInstance();

    if (remember) {
      await _secureStorage.write(
        key: _tokenStorageKey,
        value: token,
      );

      if (userName != null) {
        await prefs.setString('user_name', userName!);
      }

      if (userEmail != null) {
        await prefs.setString('user_email', userEmail!);
      }

      if (userId != null) {
        await prefs.setString('user_id', userId!);
      }
    } else {
      await _secureStorage.delete(key: _tokenStorageKey);
      await prefs.remove('user_name');
      await prefs.remove('user_email');
      await prefs.remove('user_id');
    }

    authState.value = isLoggedIn;
  }

  void _setUser(Map<String, dynamic> user) {
    userName = user['name']?.toString();
    userEmail = user['email']?.toString();
    userId = user['id']?.toString();
  }

  Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();

    await _secureStorage.delete(key: _tokenStorageKey);
    await prefs.remove('token');
    await prefs.remove('user_name');
    await prefs.remove('user_email');
    await prefs.remove('user_id');

    _token = null;
    userName = null;
    userEmail = null;
    userId = null;

    authState.value = false;
  }

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        if (_token != null) 'Authorization': 'Bearer $_token',
      };

  Future<dynamic> get(
    String path, {
    Map<String, String>? query,
  }) {
    final uri = Uri.parse('${Config.baseUrl}$path')
        .replace(queryParameters: query);

    return _send(() => http.get(uri, headers: _headers));
  }

  Future<dynamic> post(
    String path,
    Map<String, dynamic> body,
  ) {
    final uri = Uri.parse('${Config.baseUrl}$path');

    return _send(
      () => http.post(
        uri,
        headers: _headers,
        body: jsonEncode(body),
      ),
    );
  }

  Future<dynamic> put(
    String path,
    Map<String, dynamic> body,
  ) {
    final uri = Uri.parse('${Config.baseUrl}$path');

    return _send(
      () => http.put(
        uri,
        headers: _headers,
        body: jsonEncode(body),
      ),
    );
  }

  Future<dynamic> delete(String path) {
    final uri = Uri.parse('${Config.baseUrl}$path');

    return _send(
      () => http.delete(uri, headers: _headers),
    );
  }

  Future<dynamic> _send(
    Future<http.Response> Function() call,
  ) async {
    try {
      final response = await call().timeout(
        const Duration(seconds: 30),
      );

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

      if (response.statusCode == 401 && isLoggedIn) {
        await logout();

        throw ApiException(
          'Your session has expired. Please log in again.',
          statusCode: 401,
          code: 'session_expired',
        );
      }

      if (response.statusCode >= 200 &&
          response.statusCode < 300) {
        return data;
      }

      final serverMessage = data is Map
          ? (data['error'] ?? data['message'])?.toString()
          : null;

      throw ApiException(
        _getErrorMessage(
          response.statusCode,
          serverMessage,
        ),
        statusCode: response.statusCode,
        code: 'http_${response.statusCode}',
      );
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw ApiException(
        'The request timed out. Please try again.',
        code: 'timeout',
      );
    } on SocketException {
      throw ApiException(
        'Cannot connect to the server. Check your internet connection.',
        code: 'network_error',
      );
    } on http.ClientException {
      throw ApiException(
        'A network error occurred. Please try again.',
        code: 'network_error',
      );
    } catch (e) {
      throw ApiException(
        'Something went wrong. Please try again.',
        code: 'unknown_error',
      );
    }
  }

  String _getErrorMessage(
    int statusCode,
    String? serverMessage,
  ) {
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

  // Authentication

  Future<void> register(
    String name,
    String email,
    String password,
  ) async {
    final data = await post('/auth/register', {
      'name': name.trim(),
      'email': email.trim(),
      'password': password,
    });

    await _saveSession(
      data['token'].toString(),
      Map<String, dynamic>.from(data['user'] as Map),
    );
  }

  Future<void> login(
    String email,
    String password, {
    bool remember = true,
  }) async {
    final data = await post('/auth/login', {
      'email': email.trim(),
      'password': password,
    });

    await _saveSession(
      data['token'].toString(),
      Map<String, dynamic>.from(data['user'] as Map),
      remember: remember,
    );
  }

  // Profile

  Future<Map<String, dynamic>> fetchMyProfile() async {
    final data = await get('/auth/me');

    final user = Map<String, dynamic>.from(data as Map);

    _setUser(user);
    await _persistProfileCache(user);

    return user;
  }

  Future<Map<String, dynamic>> updateMyProfile({
    required String name,
    required String email,
  }) async {
    final data = await put('/auth/me', {
      'name': name.trim(),
      'email': email.trim(),
    });

    final user = Map<String, dynamic>.from(data as Map);

    _setUser(user);
    await _persistProfileCache(user);

    return user;
  }

  Future<void> _persistProfileCache(
    Map<String, dynamic> user,
  ) async {
    final prefs = await SharedPreferences.getInstance();

    if (userName != null) {
      await prefs.setString('user_name', userName!);
    }

    if (userEmail != null) {
      await prefs.setString('user_email', userEmail!);
    }

    if (userId != null) {
      await prefs.setString('user_id', userId!);
    }
  }
}
