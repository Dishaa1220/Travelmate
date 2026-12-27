import 'package:flutter/material.dart';

import '../services/admin_service.dart';

/// Admin: search users, see their activity, make someone an admin or remove it.
class AdminUsersTab extends StatefulWidget {
  const AdminUsersTab({super.key});

  @override
  State<AdminUsersTab> createState() => _AdminUsersTabState();
}

class _AdminUsersTabState extends State<AdminUsersTab>
    with AutomaticKeepAliveClientMixin {
  final _service = AdminService();
  final _search = TextEditingController();
  final List<dynamic> _items = [];

  int _page = 1;
  int _total = 0;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  String _query = '';

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _show(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _load({bool more = false}) async {
    if (more) {
      setState(() => _loadingMore = true);
    } else {
      setState(() {
        _page = 1;
        _items.clear();
        _loading = true;
        _error = null;
      });
    }
    try {
      final d = await _service.users(q: _query, page: _page);
      if (!mounted) return;
      setState(() {
        _items.addAll(d['users'] as List);
        _total = (d['total'] as num).toInt();
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  Future<void> _toggleRole(Map u) async {
    final makeAdmin = u['role'] != 'admin';
    final who = u['name'] ?? u['email'] ?? 'this user';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(makeAdmin
            ? 'Make $who an admin? Admins can edit places and remove reviews.'
            : 'Remove admin rights from $who?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('No')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Yes')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _service.setRole('${u['id']}', makeAdmin ? 'admin' : 'user');
      _show(makeAdmin ? 'Now an admin.' : 'Admin rights removed.');
      await _load();
    } catch (e) {
      _show('$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'Search by name or email',
              prefixIcon: const Icon(Icons.search),
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                icon: const Icon(Icons.clear),
                onPressed: () {
                  _search.clear();
                  _query = '';
                  _load();
                },
              ),
            ),
            onSubmitted: (v) {
              _query = v.trim();
              _load();
            },
          ),
        ),
        Expanded(child: _body()),
      ],
    );
  }

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!),
            TextButton(onPressed: _load, child: const Text('Retry')),
          ],
        ),
      );
    }
    if (_items.isEmpty) return const Center(child: Text('No users found.'));

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Text('$_total user${_total == 1 ? '' : 's'}'),
        for (final u in _items) _tile(u as Map),
        if (_items.length < _total)
          Center(
            child: _loadingMore
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: CircularProgressIndicator())
                : TextButton(
                    onPressed: () {
                      _page++;
                      _load(more: true);
                    },
                    child: const Text('Load more'),
                  ),
          ),
      ],
    );
  }

  Widget _tile(Map u) {
    final isAdmin = u['role'] == 'admin';
    final name = '${u['name'] ?? 'No name'}';
    final created = '${u['created_at'] ?? ''}';
    final joined = created.length >= 10 ? created.substring(0, 10) : '';
    return Card(
      child: ListTile(
        leading: CircleAvatar(
          child: Icon(isAdmin ? Icons.admin_panel_settings : Icons.person),
        ),
        title: Text('$name${isAdmin ? '  (admin)' : ''}'),
        subtitle: Text(
          '${u['email'] ?? 'no email'}\n'
          '${u['trips']} trips  •  ${u['reviews']} reviews'
          '${joined.isEmpty ? '' : '  •  joined $joined'}',
        ),
        isThreeLine: true,
        trailing: PopupMenuButton<String>(
          onSelected: (_) => _toggleRole(u),
          itemBuilder: (_) => [
            PopupMenuItem(
              value: 'role',
              child: Text(isAdmin ? 'Remove admin' : 'Make admin'),
            ),
          ],
        ),
      ),
    );
  }
}