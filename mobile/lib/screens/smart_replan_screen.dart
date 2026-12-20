import 'package:flutter/material.dart';

import '../services/trip_tools_service.dart';

/// Shows what the smart re-plan would change, then lets the user apply it.
/// Pops with `true` when changes were saved, so the trip screen can reload.
class SmartReplanScreen extends StatefulWidget {
  final String tripId;

  const SmartReplanScreen({super.key, required this.tripId});

  @override
  State<SmartReplanScreen> createState() => _SmartReplanScreenState();
}

class _SmartReplanScreenState extends State<SmartReplanScreen> {
  final _service = TripToolsService();
  final _budget = TextEditingController();
  final _people = TextEditingController(text: '1');

  Map<String, dynamic>? _result;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _budget.dispose();
    _people.dispose();
    super.dispose();
  }

  Future<void> _run({required bool apply}) async {
    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final r = await _service.optimizeTrip(
        widget.tripId,
        apply: apply,
        budget: double.tryParse(_budget.text),
        people: int.tryParse(_people.text) ?? 1,
      );

      if (!mounted) return;

      if (apply) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Your trip was updated.')),
        );
        Navigator.pop(context, true);
        return;
      }

      setState(() => _result = r);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  IconData _icon(String type) {
    switch (type) {
      case 'weather':
        return Icons.umbrella;
      case 'time':
        return Icons.schedule;
      case 'distance':
        return Icons.route;
      case 'budget':
        return Icons.account_balance_wallet;
      default:
        return Icons.info_outline;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Smart re-plan')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Checks your trip against the weather forecast, the hours in each '
            'day and the travel distance, then suggests a better plan. '
            'Nothing changes until you tap Apply.',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _people,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'People travelling'),
          ),
          TextField(
            controller: _budget,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Total budget in ₹ (optional, for fee advice)',
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            icon: const Icon(Icons.auto_fix_high),
            label: const Text('Analyse my plan'),
            onPressed: _busy ? null : () => _run(apply: false),
          ),
          if (_busy)
            const Padding(
              padding: EdgeInsets.only(top: 16),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(_error!, style: const TextStyle(color: Colors.red)),
            ),
          if (_result != null) ..._resultWidgets(),
        ],
      ),
    );
  }

  List<Widget> _resultWidgets() {
    final r = _result!;
    final changes = List<dynamic>.from(r['changes'] as List? ?? []);
    final days = List<dynamic>.from(r['days'] as List? ?? []);
    final summary = Map<String, dynamic>.from(r['summary'] as Map? ?? {});
    final canApply = r['can_apply'] == true;

    return [
      const SizedBox(height: 16),
      Text(r['message']?.toString() ?? '',
          style: Theme.of(context).textTheme.titleMedium),
      if (summary['distance_before_km'] != null)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            'Travel distance: ${summary['distance_before_km']} km '
            '→ ${summary['distance_after_km']} km',
          ),
        ),
      const SizedBox(height: 8),
      for (final c in changes)
        Card(
          child: ListTile(
            leading: Icon(_icon(c['type'].toString())),
            title: Text(c['message'].toString()),
          ),
        ),
      if (days.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text('Plan after changes',
            style: Theme.of(context).textTheme.titleSmall),
        for (final d in days) _dayCard(d),
      ],
      if (canApply)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: FilledButton(
            onPressed: _busy ? null : () => _run(apply: true),
            child: const Text('Apply these changes'),
          ),
        ),
    ];
  }

  Widget _dayCard(dynamic d) {
    final places = List<dynamic>.from(d['places'] as List? ?? []);
    final rain = d['rain_chance'];
    final rainText =
        rain == null ? '' : '  •  rain ${((rain as num) * 100).round()}%';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Day ${d['day']}  •  ${d['hours']} hrs$rainText',
                style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            if (places.isEmpty) const Text('Free day'),
            for (final p in places) Text('• ${p['name']}'),
          ],
        ),
      ),
    );
  }
}