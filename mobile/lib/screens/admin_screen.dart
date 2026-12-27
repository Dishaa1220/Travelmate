import 'package:flutter/material.dart';

import '../services/admin_service.dart';
import 'admin_places_tab.dart';
import 'admin_reviews_tab.dart';
import 'admin_users_tab.dart';

/// Admin panel: dashboard, users, places and review moderation.
/// Only admins can load data; the server refuses everyone else.
class AdminScreen extends StatelessWidget {
  const AdminScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Admin panel'),
          bottom: const TabBar(
            tabs: [
              Tab(icon: Icon(Icons.dashboard), text: 'Stats'),
              Tab(icon: Icon(Icons.people), text: 'Users'),
              Tab(icon: Icon(Icons.place), text: 'Places'),
              Tab(icon: Icon(Icons.rate_review), text: 'Reviews'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            _DashboardTab(),
            AdminUsersTab(),
            AdminPlacesTab(),
            AdminReviewsTab(),
          ],
        ),
      ),
    );
  }
}

class _DashboardTab extends StatefulWidget {
  const _DashboardTab();

  @override
  State<_DashboardTab> createState() => _DashboardTabState();
}

class _DashboardTabState extends State<_DashboardTab>
    with AutomaticKeepAliveClientMixin {
  final _service = AdminService();
  late Future<Map<String, dynamic>> _future = _service.stats();

  @override
  bool get wantKeepAlive => true;

  Future<void> _refresh() async {
    setState(() => _future = _service.stats());
    await _future.catchError((_) => <String, dynamic>{});
  }

  static const _labels = <String, String>{
    'users': 'Users',
    'admins': 'Admins',
    'new_users_7d': 'New users (7 days)',
    'places': 'Places',
    'trips': 'Trips',
    'reviews': 'Reviews',
    'group_expenses': 'Group expenses',
  };

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return FutureBuilder<Map<String, dynamic>>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('${snap.error}'),
                TextButton(onPressed: _refresh, child: const Text('Retry')),
              ],
            ),
          );
        }
        return RefreshIndicator(
          onRefresh: _refresh,
          child: _content(snap.data!),
        );
      },
    );
  }

  Widget _content(Map<String, dynamic> s) {
    final counts = Map<String, dynamic>.from(s['counts'] as Map);
    final histogram = Map<String, dynamic>.from(s['review_histogram'] as Map);
    final reviewTotal = histogram.values.fold<int>(0, (a, b) => a + (b as num).toInt());
    final topPlaces = List<dynamic>.from(s['top_places'] as List);
    final categories = List<dynamic>.from(s['places_by_category'] as List);
    final actions = List<dynamic>.from(s['recent_actions'] as List);
    final average = s['average_review'];

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final e in _labels.entries)
              SizedBox(
                width: 108,
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      children: [
                        Text('${counts[e.key] ?? 0}',
                            style: const TextStyle(
                                fontSize: 22, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 2),
                        Text(e.value,
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 12)),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        _section('Review ratings', [
          Text(average == null
              ? 'No reviews yet.'
              : 'Average $average from $reviewTotal reviews'),
          if (reviewTotal > 0)
            for (var star = 5; star >= 1; star--)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Text('$star'),
                    const SizedBox(width: 6),
                    Expanded(
                      child: LinearProgressIndicator(
                        value: ((histogram['$star'] as num) / reviewTotal)
                            .toDouble(),
                        minHeight: 8,
                      ),
                    ),
                    const SizedBox(width: 6),
                    SizedBox(
                        width: 28,
                        child: Text('${histogram['$star']}',
                            textAlign: TextAlign.end)),
                  ],
                ),
              ),
        ]),
        _section('Most added to trips', [
          if (topPlaces.isEmpty) const Text('No trips yet.'),
          for (final p in topPlaces)
            Text('${p['name']}${p['city'] == null ? '' : ', ${p['city']}'}'
                '  •  ${p['trips']} trip${p['trips'] == 1 ? '' : 's'}'),
        ]),
        _section('Places by category', [
          for (final c in categories) Text('${c['name']}  •  ${c['count']}'),
        ]),
        _section('Recent admin actions', [
          if (actions.isEmpty) const Text('No actions yet.'),
          for (final a in actions)
            Text('${a['admin']}: ${a['action']}'
                '${a['target'] == null ? '' : ' (${a['target']})'}'),
        ]),
      ],
    );
  }

  Widget _section(String title, List<Widget> children) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 6),
            ...children,
          ],
        ),
      ),
    );
  }
}