import 'package:flutter/material.dart';

import '../services/notification_service.dart';
import 'trip_detail_screen.dart';

/// The notification inbox: trip reminders, rain alerts, "how was your trip?"
/// and unsettled group payments. Tap to open the trip, swipe to delete.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  final _service = NotificationService();
  final List<Map<String, dynamic>> _items = [];

  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _show(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _load({bool refresh = false}) async {
    try {
      final d = await _service.list(refresh: refresh);
      if (!mounted) return;
      setState(() {
        _items
          ..clear()
          ..addAll((d['notifications'] as List)
              .map((e) => Map<String, dynamic>.from(e as Map)));
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _markAll() async {
    try {
      await _service.markAllRead();
      await _load();
    } catch (e) {
      _show('$e');
    }
  }

  Future<void> _test() async {
    try {
      final pushed = await _service.sendTest();
      _show(pushed > 0
          ? 'Test sent to $pushed phone(s).'
          : 'Test added to your inbox. Push is not set up on the server or this phone.');
      await _load();
    } catch (e) {
      _show('$e');
    }
  }

  Future<void> _open(Map<String, dynamic> n) async {
    if (n['read'] != true) {
      setState(() => n['read'] = true);
      _service.markRead(['${n['id']}']).catchError((_) {});
    }
    final data = Map<String, dynamic>.from(n['data'] as Map? ?? {});
    final tripId = data['trip_id'];
    if (tripId != null && mounted) {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => TripDetailScreen(
            tripId: '$tripId',
            tripName: '${data['trip_name'] ?? 'Trip'}',
          ),
        ),
      );
    }
  }

  Future<void> _remove(Map<String, dynamic> n) async {
    setState(() => _items.removeWhere((e) => e['id'] == n['id']));
    try {
      await _service.delete('${n['id']}');
    } catch (e) {
      _show('$e');
      await _load();
    }
  }

  IconData _icon(String kind) {
    switch (kind) {
      case 'trip_soon':
        return Icons.flight_takeoff;
      case 'weather':
        return Icons.umbrella;
      case 'finished':
        return Icons.rate_review_outlined;
      case 'settle':
        return Icons.payments_outlined;
      case 'companion':
        return Icons.people_outline;
      default:
        return Icons.notifications_active_outlined;
    }
  }

  String _when(String? iso) {
    final t = DateTime.tryParse(iso ?? '')?.toLocal();
    if (t == null) return '';
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    final hh = t.hour.toString().padLeft(2, '0');
    final mm = t.minute.toString().padLeft(2, '0');
    return '${t.day} ${months[t.month - 1]}, $hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [
          IconButton(
            tooltip: 'Mark all as read',
            icon: const Icon(Icons.done_all),
            onPressed: _markAll,
          ),
          PopupMenuButton<String>(
            onSelected: (_) => _test(),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'test', child: Text('Send me a test notification')),
            ],
          ),
        ],
      ),
      body: _body(),
    );
  }

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null && _items.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!),
            TextButton(
              onPressed: () {
                setState(() => _loading = true);
                _load(refresh: true);
              },
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: () => _load(refresh: true),
      child: _items.isEmpty
          ? ListView(
              children: const [
                SizedBox(height: 120),
                Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'No notifications yet.\nPull down to check for new alerts.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ],
            )
          : ListView.builder(
              itemCount: _items.length,
              itemBuilder: (_, i) => _tile(_items[i]),
            ),
    );
  }

  Widget _tile(Map<String, dynamic> n) {
    final unread = n['read'] != true;
    return Dismissible(
      key: ValueKey('${n['id']}'),
      direction: DismissDirection.endToStart,
      background: Container(
        color: Colors.red,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        child: const Icon(Icons.delete, color: Colors.white),
      ),
      onDismissed: (_) => _remove(n),
      child: ListTile(
        onTap: () => _open(n),
        leading: CircleAvatar(child: Icon(_icon('${n['kind']}'))),
        title: Text(
          '${n['title']}',
          style: TextStyle(fontWeight: unread ? FontWeight.bold : FontWeight.normal),
        ),
        subtitle: Text('${n['body']}\n${_when(n['created_at'] as String?)}'),
        isThreeLine: true,
        trailing: unread
            ? const Icon(Icons.circle, size: 10, color: Colors.blue)
            : null,
      ),
    );
  }
}