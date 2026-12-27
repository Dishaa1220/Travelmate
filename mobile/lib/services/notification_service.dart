import 'api_service.dart';

/// Calls routes/notifications.py (login token is handled by ApiService).
class NotificationService {
  /// {"notifications": [...], "unread": n, "total": n}.
  /// [refresh] forces the server to look for new alerts right now.
  Future<Map<String, dynamic>> list({int page = 1, bool refresh = false}) async {
    final d = await ApiService.instance
        .get('/notifications?page=$page${refresh ? '&refresh=1' : ''}') as Map;
    return Map<String, dynamic>.from(d);
  }

  Future<int> unreadCount() async {
    final d = await ApiService.instance.get('/notifications/unread-count') as Map;
    return (d['unread'] as num).toInt();
  }

  Future<void> markRead(List<String> ids) async {
    await ApiService.instance.post('/notifications/read', {'ids': ids});
  }

  Future<void> markAllRead() async {
    await ApiService.instance.post('/notifications/read', {'all': true});
  }

  Future<void> delete(String id) async {
    await ApiService.instance.delete('/notifications/$id');
  }

  /// Tells the server which phone to push to.
  Future<void> registerToken(String token) async {
    await ApiService.instance.post(
        '/notifications/device-token', {'token': token, 'platform': 'android'});
  }

  /// Sends the user a test notification. Returns how many phones got a push.
  Future<int> sendTest() async {
    final d = await ApiService.instance.post('/notifications/test', {}) as Map;
    return (d['pushed_to_devices'] as num?)?.toInt() ?? 0;
  }
}