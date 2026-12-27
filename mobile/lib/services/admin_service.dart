import 'api_service.dart';

/// Calls the admin endpoints in routes/admin.py.
/// Every call except isAdmin() fails with 403 for a normal user.
class AdminService {
  Future<bool> isAdmin() async {
    final d = await ApiService.instance.get('/admin/me') as Map;
    return d['is_admin'] == true;
  }

  Future<Map<String, dynamic>> stats() async {
    final d = await ApiService.instance.get('/admin/stats') as Map;
    return Map<String, dynamic>.from(d);
  }

  Future<Map<String, dynamic>> users({String q = '', int page = 1}) async {
    final d = await ApiService.instance.get(
        '/admin/users?page=$page&q=${Uri.encodeQueryComponent(q)}') as Map;
    return Map<String, dynamic>.from(d);
  }

  Future<void> setRole(String userId, String role) async {
    await ApiService.instance.put('/admin/users/$userId/role', {'role': role});
  }

  Future<Map<String, dynamic>> places({String q = '', int page = 1}) async {
    final d = await ApiService.instance.get(
        '/admin/places?page=$page&q=${Uri.encodeQueryComponent(q)}') as Map;
    return Map<String, dynamic>.from(d);
  }

  Future<void> createPlace(Map<String, dynamic> body) async {
    await ApiService.instance.post('/admin/places', body);
  }

  Future<void> updatePlace(String id, Map<String, dynamic> body) async {
    await ApiService.instance.put('/admin/places/$id', body);
  }

  Future<void> deletePlace(String id) async {
    await ApiService.instance.delete('/admin/places/$id');
  }

  Future<Map<String, dynamic>> reviews({int page = 1}) async {
    final d = await ApiService.instance.get('/admin/reviews?page=$page') as Map;
    return Map<String, dynamic>.from(d);
  }

  Future<void> deleteReview(String id) async {
    await ApiService.instance.delete('/admin/reviews/$id');
  }
}