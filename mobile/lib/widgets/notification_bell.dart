import 'package:flutter/material.dart';

import '../screens/notifications_screen.dart';
import '../services/notification_service.dart';
import '../services/push_service.dart';

/// A bell with an unread badge. Put it in an AppBar:
///   actions: const [NotificationBell()]
/// Showing it also registers this phone for push notifications.
class NotificationBell extends StatefulWidget {
  const NotificationBell({super.key});

  @override
  State<NotificationBell> createState() => _NotificationBellState();
}

class _NotificationBellState extends State<NotificationBell> {
  final _service = NotificationService();
  int _unread = 0;

  @override
  void initState() {
    super.initState();
    _refresh();
    PushService.instance.register();
    PushService.incoming.addListener(_refresh);
  }

  @override
  void dispose() {
    PushService.incoming.removeListener(_refresh);
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final n = await _service.unreadCount();
      if (mounted) setState(() => _unread = n);
    } catch (_) {
      // Offline or not logged in: keep the old number.
    }
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Notifications',
      icon: Badge(
        isLabelVisible: _unread > 0,
        label: Text(_unread > 99 ? '99+' : '$_unread'),
        child: const Icon(Icons.notifications_outlined),
      ),
      onPressed: () async {
        await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const NotificationsScreen()),
        );
        _refresh();
      },
    );
  }
}