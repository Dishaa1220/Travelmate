import 'package:flutter/material.dart';

import '../services/interests_service.dart';
import 'interests_screen.dart';

/// "Places you may like next", based on the user's interests and this trip.
class RecommendationsScreen extends StatefulWidget {
  final String tripId;
  final String tripName;

  const RecommendationsScreen({
    super.key,
    required this.tripId,
    required this.tripName,
  });

  @override
  State<RecommendationsScreen> createState() => _RecommendationsScreenState();
}

class _RecommendationsScreenState extends State<RecommendationsScreen> {
  final _service = InterestsService();

  Map<String, dynamic>? _data;
  final Set<String> _added = {};
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final d = await _service.recommendations(tripId: widget.tripId);
      if (mounted) setState(() => _data = d);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _editInterests() async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const InterestsScreen()),
    );
    if (changed == true) await _load();
  }

  Future<void> _add(Map p) async {
    try {
      await _service.addToTrip(widget.tripId, '${p['id']}');
      if (!mounted) return;
      setState(() => _added.add('${p['id']}'));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${p['name']} added to ${widget.tripName}.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('You may also like'),
        actions: [
          IconButton(
            tooltip: 'Edit my interests',
            icon: const Icon(Icons.tune),
            onPressed: _editInterests,
          ),
        ],
      ),
      body: _body(),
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

    final data = _data!;
    final places = List<dynamic>.from(data['places'] as List? ?? []);

    if (data['needs_interests'] == true) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.favorite_border, size: 48),
              const SizedBox(height: 12),
              const Text(
                'Tell us what you like and we will suggest places to visit next.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _editInterests,
                child: const Text('Choose my interests'),
              ),
            ],
          ),
        ),
      );
    }

    final basedOn = Map<String, dynamic>.from(data['based_on'] as Map? ?? {});
    final visited = List<dynamic>.from(basedOn['visited'] as List? ?? []);
    final interests = List<dynamic>.from(basedOn['interests'] as List? ?? []);
    final parts = <String>[
      if (visited.isNotEmpty) 'You visited ${visited.take(3).join(', ')}',
      if (interests.isNotEmpty) 'you like ${interests.take(4).join(', ')}',
    ];

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        if (parts.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Text(
              '${parts.join(' and ')}. Here is where you could go next:',
            ),
          ),
        if (places.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text('No new suggestions right now.'),
          ),
        for (final p in places) _placeCard(p as Map),
      ],
    );
  }

  Widget _placeCard(Map p) {
    final added = _added.contains('${p['id']}');
    final rating = p['rating'] == null ? 'N/A' : '${p['rating']}';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${p['name']}',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 2),
            Text('${p['city'] ?? ''}  •  ${p['category'] ?? ''}  •  ★ $rating'),
            const SizedBox(height: 6),
            Row(
              children: [
                const Icon(Icons.lightbulb_outline, size: 16),
                const SizedBox(width: 6),
                Expanded(child: Text('${p['reason']}')),
              ],
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: added ? null : () => _add(p),
                icon: Icon(added ? Icons.check : Icons.add),
                label: Text(added ? 'Added' : 'Add to ${widget.tripName}'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}