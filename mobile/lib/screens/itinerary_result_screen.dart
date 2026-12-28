import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../utils.dart';
import 'map_screen.dart';
import '../widgets/itinerary_place_card.dart';

class _SaveInfo {
  final String name;
  final DateTime? start;
  _SaveInfo(this.name, this.start);
}

class ItineraryResultScreen extends StatefulWidget {
  final Map<String, dynamic> result;
  final Map<String, dynamic> request;
  const ItineraryResultScreen(
      {super.key, required this.result, required this.request});

  @override
  State<ItineraryResultScreen> createState() => _ItineraryResultScreenState();
}

class _ItineraryResultScreenState extends State<ItineraryResultScreen> {
  late List<Map<String, dynamic>> _days;
  bool _saving = false;

  int get _people => widget.request['people'] as int;
  num? get _budget => widget.request['budget_total'] as num?;

  @override
  void initState() {
    super.initState();
    _days = (widget.result['days'] as List<dynamic>).map((d) {
      final day = Map<String, dynamic>.from(d as Map);
      day['places'] = (day['places'] as List<dynamic>)
          .map((p) => Map<String, dynamic>.from(p as Map))
          .toList();
      return day;
    }).toList();
  }

  List<dynamic> _placesOf(Map<String, dynamic> day) =>
      day['places'] as List<dynamic>;

  double get _perPerson {
    double total = 0;
    for (final d in _days) {
      for (final p in _placesOf(d)) {
        total += (p['fee_per_person'] as num?) ?? 0;
      }
    }
    return total;
  }

  IconData _slotIcon(String? t) {
    switch ((t ?? '').toLowerCase()) {
      case 'morning':
        return Icons.wb_sunny_outlined;
      case 'evening':
        return Icons.wb_twilight;
      case 'night':
        return Icons.nights_stay_outlined;
      default:
        return Icons.light_mode_outlined;
    }
  }

  void _remove(Map<String, dynamic> day, dynamic place) {
    setState(() => _placesOf(day).remove(place));
  }

  Future<_SaveInfo?> _askSaveDetails() async {
    final nameCtrl =
        TextEditingController(text: '${widget.request['destination']} trip');
    DateTime? start;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Save as trip'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Trip name'),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                icon: const Icon(Icons.calendar_today, size: 18),
                label: Text(start == null
                    ? 'Start date (optional)'
                    : isoDate(start!)),
                onPressed: () async {
                  final d = await showDatePicker(
                    context: ctx,
                    initialDate: DateTime.now(),
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2035),
                  );
                  if (d != null) setLocal(() => start = d);
                },
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Save')),
          ],
        ),
      ),
    );
    if (ok != true) return null;
    return _SaveInfo(nameCtrl.text.trim(), start);
  }

  Future<void> _save() async {
    final nonEmpty = _days.where((d) => _placesOf(d).isNotEmpty).toList();
    if (nonEmpty.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Nothing to save.')));
      return;
    }
    final info = await _askSaveDetails();
    if (info == null || !mounted) return;
    if (info.name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Please enter a trip name.')));
      return;
    }

    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      final payload = <String, dynamic>{
        'trip_name': info.name,
        if (info.start != null) 'start_date': isoDate(info.start!),
        'destination': widget.request['destination'],
        'people': widget.request['people'],
        'interests': widget.request['interests'],
        'pace': widget.request['pace'],
        if (_budget != null) 'budget_total': _budget,
        'days': [
          for (var i = 0; i < nonEmpty.length; i++)
            {
              'day': i + 1,
              'places': [
                for (final p in _placesOf(nonEmpty[i]))
                  {'place_id': p['place_id']}
              ],
            }
        ],
      };
      final res = await ApiService.instance.post('/itinerary/save', payload);
      navigator.popUntil((r) => r.isFirst);
      messenger.showSnackBar(
          SnackBar(content: Text(res['message']?.toString() ?? 'Saved')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _summaryCard() {
    final perPerson = _perPerson;
    final group = perPerson * _people;
    final budget = _budget;
    final notes = widget.result['notes'] as List<dynamic>? ?? [];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${widget.request['destination']}',
                style: Theme.of(context).textTheme.titleLarge),
            Text('${_days.length} days  •  $_people people  •  '
                '${widget.request['pace']} pace'),
            const Divider(height: 24),
            Text('Entry fees: ₹${perPerson.toInt()} per person  •  '
                '₹${group.toInt()} for the group'),
            if (budget != null) ...[
              const SizedBox(height: 8),
              Chip(
                avatar: Icon(
                    group <= budget ? Icons.check_circle : Icons.warning_amber,
                    size: 18),
                label: Text(group <= budget
                    ? 'Within your ₹${budget.toInt()} budget'
                    : 'Over budget by ₹${(group - budget).toInt()}'),
              ),
            ],
            if (notes.isNotEmpty) const SizedBox(height: 8),
            for (final n in notes)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.info_outline, size: 16),
                    const SizedBox(width: 6),
                    Expanded(
                        child: Text('$n',
                            style: Theme.of(context).textTheme.bodySmall)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _dayCard(Map<String, dynamic> day) {
    final places = _placesOf(day);
    double hours = 0;
    for (final p in places) {
      hours += (p['hours'] as num).toDouble();
    }

    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              'Day ${day['day']}  •  ${day['city']}  •  ~${hours.toStringAsFixed(1)} h',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          if (places.isEmpty)
            const Padding(
                padding: EdgeInsets.all(16), child: Text('Free day')),
          if (places.isNotEmpty)
            TextButton.icon(
              icon: const Icon(Icons.route),
              label: const Text('View route on map'),
              onPressed: () => openRoute([
                for (final p in places) '${p['name']}, ${day['city']}',
              ]),
            ),
          for (final p in places)
            ItineraryPlaceCard(
              image: p['image'],
              child: ListTile(
              leading: Icon(_slotIcon(p['best_time'] as String?)),
              title: Text(p['name'] as String),
              subtitle: Text(
                '${p['category'] ?? ''}  •  ★ ${ratingText(p['rating'])}\n'
                '~${(p['hours'] as num).toStringAsFixed(1)} h'
                '${p['hours_estimated'] == true ? ' (est.)' : ''}'
                '  •  Entry ${feeText(p['fee_per_person'])}\n'
                'Matches: ${p['matched']}',
              ),
              isThreeLine: true,
              trailing: IconButton(
                icon: const Icon(Icons.close),
                tooltip: 'Remove',
                onPressed: () => _remove(day, p),
              ),
            ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Your itinerary')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
        children: [
          _summaryCard(),
          for (final d in _days) _dayCard(d),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: const Icon(Icons.bookmark_add_outlined),
            label: const Text('Save as trip'),
          ),
        ),
      ),
    );
  }
}