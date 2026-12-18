import 'package:flutter/material.dart';

import '../services/api_service.dart';

Future<void> showAddToTripSheet(
    BuildContext context, String placeId, String placeName) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => Padding(
      padding:
          EdgeInsets.only(bottom: MediaQuery.of(sheetContext).viewInsets.bottom),
      child: _AddToTripSheet(placeId: placeId, placeName: placeName),
    ),
  );
}

class _AddToTripSheet extends StatefulWidget {
  final String placeId;
  final String placeName;
  const _AddToTripSheet({required this.placeId, required this.placeName});

  @override
  State<_AddToTripSheet> createState() => _AddToTripSheetState();
}

class _AddToTripSheetState extends State<_AddToTripSheet> {
  List<dynamic> _trips = [];
  String? _tripId;
  int _day = 1;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  final _newTrip = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadTrips();
  }

  @override
  void dispose() {
    _newTrip.dispose();
    super.dispose();
  }

  Future<void> _loadTrips({String? select}) async {
    try {
      final data = await ApiService.instance.get('/trips') as List<dynamic>;
      if (!mounted) return;
      setState(() {
        _trips = data;
        _tripId = select ??
            _tripId ??
            (data.isNotEmpty ? data.first['id'] as String : null);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _createTrip() async {
    final name = _newTrip.text.trim();
    if (name.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res =
          await ApiService.instance.post('/trips', {'trip_name': name});
      _newTrip.clear();
      await _loadTrips(select: res['id'] as String);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _add() async {
    if (_tripId == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await ApiService.instance.post(
          '/trips/$_tripId/places',
          {'place_id': widget.placeId, 'day_number': _day});
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.showSnackBar(
          SnackBar(content: Text(res['message']?.toString() ?? 'Added')));
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Add to trip',
                style: Theme.of(context).textTheme.titleLarge),
            Text(widget.placeName),
            const SizedBox(height: 16),
            if (_loading)
              const Center(child: CircularProgressIndicator())
            else ...[
              if (_trips.isEmpty)
                const Text('You have no trips yet. Create one below.')
              else ...[
                const Text('Choose a trip'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: _trips.map<Widget>((t) {
                    final id = t['id'] as String;
                    return ChoiceChip(
                      label: Text(t['trip_name'] as String),
                      selected: id == _tripId,
                      onSelected: (_) => setState(() => _tripId = id),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    const Text('Day'),
                    IconButton(
                      icon: const Icon(Icons.remove_circle_outline),
                      onPressed:
                          _day > 1 ? () => setState(() => _day--) : null,
                    ),
                    Text('$_day',
                        style: Theme.of(context).textTheme.titleMedium),
                    IconButton(
                      icon: const Icon(Icons.add_circle_outline),
                      onPressed: () => setState(() => _day++),
                    ),
                    const Spacer(),
                    FilledButton(
                      onPressed: _busy ? null : _add,
                      child: const Text('Add'),
                    ),
                  ],
                ),
              ],
              const Divider(height: 32),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _newTrip,
                      decoration: const InputDecoration(
                          labelText: 'New trip name',
                          border: OutlineInputBorder()),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonal(
                    onPressed: _busy ? null : _createTrip,
                    child: const Text('Create'),
                  ),
                ],
              ),
            ],
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_error!,
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.error)),
              ),
          ],
        ),
      ),
    );
  }
}