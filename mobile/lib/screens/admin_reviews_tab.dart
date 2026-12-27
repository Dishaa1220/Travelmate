import 'package:flutter/material.dart';

import '../services/admin_service.dart';

/// Admin: read the newest reviews and remove inappropriate ones.
class AdminReviewsTab extends StatefulWidget {
  const AdminReviewsTab({super.key});

  @override
  State<AdminReviewsTab> createState() => _AdminReviewsTabState();
}

class _AdminReviewsTabState extends State<AdminReviewsTab>
    with AutomaticKeepAliveClientMixin {
  final _service = AdminService();
  final List<dynamic> _items = [];

  int _page = 1;
  int _total = 0;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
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
      final d = await _service.reviews(page: _page);
      if (!mounted) return;
      setState(() {
        _items.addAll(d['reviews'] as List);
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

  Future<void> _delete(Map r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text('Remove this review of ${r['place_name']}?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('No')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Remove')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _service.deleteReview('${r['id']}');
      _show('Review removed.');
      await _load();
    } catch (e) {
      _show('$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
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
    if (_items.isEmpty) return const Center(child: Text('No reviews yet.'));

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Text('$_total review${_total == 1 ? '' : 's'}, newest first'),
          for (final r in _items) _tile(r as Map),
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
      ),
    );
  }

  Widget _tile(Map r) {
    final comment = '${r['comment'] ?? ''}'.trim();
    final created = '${r['created_at'] ?? ''}';
    final date = created.length >= 10 ? created.substring(0, 10) : '';
    final stars = (r['rating'] as num).toInt();
    return Card(
      child: ListTile(
        title: Text('${r['place_name']}'),
        subtitle: Text(
          '${'★' * stars}${'☆' * (5 - stars)}  by ${r['user_name']}  $date'
          '${comment.isEmpty ? '' : '\n$comment'}',
        ),
        isThreeLine: comment.isNotEmpty,
        trailing: IconButton(
          tooltip: 'Remove review',
          icon: const Icon(Icons.delete_outline),
          onPressed: () => _delete(r),
        ),
      ),
    );
  }
}