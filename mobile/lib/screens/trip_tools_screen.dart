import 'package:flutter/material.dart';
import '../services/trip_tools_service.dart';

/// Opened from trip_detail_screen.dart with the "Trip tools" button.
class TripToolsScreen extends StatelessWidget {
  final TripToolsService service;
  final String tripId;
  final double? lat;
  final double? lon;
  final int days;

  const TripToolsScreen({
    super.key,
    required this.service,
    required this.tripId,
    required this.lat,
    required this.lon,
    required this.days,
  });

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Trip tools'),
          bottom: const TabBar(tabs: [
            Tab(icon: Icon(Icons.wb_sunny), text: 'Weather'),
            Tab(icon: Icon(Icons.luggage), text: 'Packing'),
            Tab(icon: Icon(Icons.account_balance_wallet), text: 'Budget'),
          ]),
        ),
        body: TabBarView(children: [
          _WeatherTab(service: service, lat: lat, lon: lon),
          _PackingTab(service: service, tripId: tripId),
          _BudgetTab(service: service, tripId: tripId, days: days),
        ]),
      ),
    );
  }
}

// ------------------------------------------------------------- WEATHER
class _WeatherTab extends StatefulWidget {
  final TripToolsService service;
  final double? lat, lon;
  const _WeatherTab({required this.service, this.lat, this.lon});
  @override
  State<_WeatherTab> createState() => _WeatherTabState();
}

class _WeatherTabState extends State<_WeatherTab> {
  Future<List<dynamic>>? _future;

  @override
  void initState() {
    super.initState();
    if (widget.lat != null && widget.lon != null) {
      _future = widget.service.weather(widget.lat!, widget.lon!);
    }
  }

  IconData _icon(String s) {
    switch (s) {
      case 'Rain':
      case 'Drizzle':
      case 'Thunderstorm':
        return Icons.umbrella;
      case 'Clouds':
        return Icons.cloud;
      case 'Snow':
        return Icons.ac_unit;
      default:
        return Icons.wb_sunny;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_future == null) {
      return const Center(child: Text('This trip has no location yet.'));
    }
    return FutureBuilder<List<dynamic>>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return Center(child: Text('${snap.error}'));
        }
        final days = snap.data!;
        return ListView.builder(
          itemCount: days.length,
          itemBuilder: (_, i) {
            final d = days[i];
            final rain = ((d['rain_chance'] as num) * 100).round();
            return ListTile(
              leading: Icon(_icon(d['summary']), size: 32),
              title: Text('${d['date']}  -  ${d['summary']}'),
              subtitle: Text(
                  '${d['min']}° to ${d['max']}°C   |   Rain chance $rain%'),
            );
          },
        );
      },
    );
  }
}

// ------------------------------------------------------------- PACKING
class _PackingTab extends StatefulWidget {
  final TripToolsService service;
  final String tripId;
  const _PackingTab({required this.service, required this.tripId});
  @override
  State<_PackingTab> createState() => _PackingTabState();
}

class _PackingTabState extends State<_PackingTab> {
  late final Future<List<String>> _future =
      widget.service.packing(widget.tripId);
  final Set<String> _packed = {};

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<String>>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) return Center(child: Text('${snap.error}'));
        final items = snap.data!;
        return ListView(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text('${_packed.length} of ${items.length} packed'),
            ),
            for (final item in items)
              CheckboxListTile(
                title: Text(item),
                value: _packed.contains(item),
                onChanged: (v) => setState(
                    () => v == true ? _packed.add(item) : _packed.remove(item)),
              ),
          ],
        );
      },
    );
  }
}

// ------------------------------------------------------------- BUDGET
class _BudgetTab extends StatefulWidget {
  final TripToolsService service;
  final String tripId;
  final int days;
  const _BudgetTab(
      {required this.service, required this.tripId, required this.days});
  @override
  State<_BudgetTab> createState() => _BudgetTabState();
}

class _BudgetTabState extends State<_BudgetTab> {
  final _people = TextEditingController(text: '1');
  final _budget = TextEditingController();
  final _amount = TextEditingController();
  final _note = TextEditingController();
  String _tier = 'standard';
  String _category = 'food';
  Map<String, dynamic>? _estimate;
  Map<String, dynamic>? _status;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadStatus();
  }

  void _show(String msg) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  Future<void> _loadStatus() async {
    try {
      final s = await widget.service.budgetStatus(widget.tripId);
      if (mounted) setState(() => _status = s);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _estimateBudget() async {
    try {
      final e = await widget.service.estimateBudget(
        days: widget.days,
        people: int.tryParse(_people.text) ?? 1,
        tier: _tier,
        budget: double.tryParse(_budget.text),
      );
      setState(() => _estimate = e);
    } catch (e) {
      _show('$e');
    }
  }

  Future<void> _addExpense() async {
    final amt = double.tryParse(_amount.text);
    if (amt == null) {
      _show('Enter a valid amount');
      return;
    }
    try {
      await widget.service
          .addExpense(widget.tripId, _category, amt, _note.text);
      _amount.clear();
      _note.clear();
      await _loadStatus();
      _show('Expense added');
    } catch (e) {
      _show('$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text('Estimate (${widget.days} days)',
          style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      DropdownButtonFormField<String>(
        initialValue: _tier,
        decoration: const InputDecoration(labelText: 'Travel style'),
        items: const ['budget', 'standard', 'luxury']
            .map((t) => DropdownMenuItem(value: t, child: Text(t)))
            .toList(),
        onChanged: (v) => setState(() => _tier = v!),
      ),
      TextField(
        controller: _people,
        keyboardType: TextInputType.number,
        decoration: const InputDecoration(labelText: 'People'),
      ),
      TextField(
        controller: _budget,
        keyboardType: TextInputType.number,
        decoration: const InputDecoration(labelText: 'Your budget (optional)'),
      ),
      const SizedBox(height: 8),
      FilledButton(onPressed: _estimateBudget, child: const Text('Estimate')),
      if (_estimate != null) _estimateCard(),
      const Divider(height: 32),
      Text('Track spending', style: Theme.of(context).textTheme.titleMedium),
      DropdownButtonFormField<String>(
        initialValue: _category,
        decoration: const InputDecoration(labelText: 'Category'),
        items: const ['stay', 'food', 'transport', 'activities']
            .map((t) => DropdownMenuItem(value: t, child: Text(t)))
            .toList(),
        onChanged: (v) => setState(() => _category = v!),
      ),
      TextField(
        controller: _amount,
        keyboardType: TextInputType.number,
        decoration: const InputDecoration(labelText: 'Amount'),
      ),
      TextField(
        controller: _note,
        decoration: const InputDecoration(labelText: 'Note (optional)'),
      ),
      const SizedBox(height: 8),
      OutlinedButton(onPressed: _addExpense, child: const Text('Add expense')),
      if (_error != null) Text(_error!),
      if (_status != null) _statusCard(),
    ]);
  }

  Widget _estimateCard() {
    final b = _estimate!['breakdown'] as Map<String, dynamic>;
    final plan = _estimate!['plan'] as Map<String, dynamic>?;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          margin: const EdgeInsets.only(top: 12),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Normal cost at "${_estimate!['tier']}" level',
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                for (final e in b.entries) Text('${e.key}: ₹${e.value}'),
                const Divider(),
                Text('Total: ₹${_estimate!['total']}  '
                    '(₹${_estimate!['per_person']} per person)'),
              ],
            ),
          ),
        ),
        if (plan != null) _planCard(plan),
      ],
    );
  }

  // Plan that is fitted to the user's own budget.
  Widget _planCard(Map<String, dynamic> plan) {
    final status = plan['status'] as String;
    final alloc = plan['allocation'] as Map<String, dynamic>;
    final tips = List<String>.from(plan['suggestions'] as List);
    final color = status == 'comfortable'
        ? Colors.green
        : status == 'tight'
            ? Colors.orange
            : Colors.red;
    final title = status == 'comfortable'
        ? 'Plan that fits your budget'
        : status == 'tight'
            ? 'Tight plan: adjusted to your budget'
            : 'Very tight budget';
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style: TextStyle(
                    fontWeight: FontWeight.bold, color: color, fontSize: 16)),
            const SizedBox(height: 6),
            for (final e in alloc.entries) Text('${e.key}: ₹${e.value}'),
            const Divider(),
            Text('Planned total: ₹${plan['planned_total']}  '
                '(about ₹${plan['per_person_per_day']} per person per day)'),
            Text('Kept as buffer: ₹${plan['buffer']}'),
            const SizedBox(height: 8),
            for (final t in tips)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text('• $t'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _statusCard() {
    final by = _status!['spent_by_category'] as Map<String, dynamic>;
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Spent so far'),
          for (final e in by.entries) Text('${e.key}: ₹${e.value}'),
          const Divider(),
          Text('Total spent: ₹${_status!['total_spent']}'),
        ]),
      ),
    );
  }
}
