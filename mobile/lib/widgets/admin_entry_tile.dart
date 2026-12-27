import 'package:flutter/material.dart';

import '../screens/admin_screen.dart';
import '../services/admin_service.dart';

/// A list tile that opens the admin panel. It shows up only for admin
/// accounts (and nothing at all for everyone else). Put it in a list,
/// for example in the profile screen:   const AdminEntryTile()
class AdminEntryTile extends StatefulWidget {
  const AdminEntryTile({super.key});

  @override
  State<AdminEntryTile> createState() => _AdminEntryTileState();
}

class _AdminEntryTileState extends State<AdminEntryTile> {
  bool _isAdmin = false;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    try {
      final ok = await AdminService().isAdmin();
      if (mounted) setState(() => _isAdmin = ok);
    } catch (_) {
      // Not logged in, offline, or an older server: just stay hidden.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_isAdmin) return const SizedBox.shrink();
    return ListTile(
      leading: const Icon(Icons.admin_panel_settings),
      title: const Text('Admin panel'),
      subtitle: const Text('Statistics, users, places and reviews'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const AdminScreen()),
      ),
    );
  }
}