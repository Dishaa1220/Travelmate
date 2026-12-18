import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../utils.dart';
import 'trip_detail_screen.dart';

class TripsScreen extends StatefulWidget {
  const TripsScreen({super.key});

  @override
  State<TripsScreen> createState() => _TripsScreenState();
}

class _TripsScreenState extends State<TripsScreen> {
  List<dynamic> _trips = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg)),
    );
  }

  Future<void> _load() async {
    if (!mounted) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final data = await ApiService.instance.get('/trips');

      if (!mounted) return;

      setState(() {
        _trips = data as List<dynamic>;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString());
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<DateTime?> _pickDate(
    BuildContext context, {
    DateTime? initialDate,
  }) {
    final now = DateTime.now();
    final firstDate = DateTime(2020);
    final lastDate = DateTime(2035);

    DateTime initial = initialDate ?? now;

    if (initial.isBefore(firstDate)) initial = firstDate;
    if (initial.isAfter(lastDate)) initial = lastDate;

    return showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: firstDate,
      lastDate: lastDate,
    );
  }

  Future<void> _createTrip() async {
    final nameCtrl = TextEditingController();
    DateTime? start;
    DateTime? end;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('New trip'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                maxLength: 100,
                decoration: const InputDecoration(
                  labelText: 'Trip name',
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                icon: const Icon(Icons.calendar_today, size: 18),
                label: Text(
                  start == null ? 'Start date' : isoDate(start!),
                ),
                onPressed: () async {
                  final d = await _pickDate(ctx, initialDate: start);
                  if (d != null) {
                    setLocal(() => start = d);
                  }
                },
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.calendar_today, size: 18),
                label: Text(
                  end == null ? 'End date' : isoDate(end!),
                ),
                onPressed: () async {
                  final d = await _pickDate(ctx, initialDate: end ?? start);
                  if (d != null) {
                    setLocal(() => end = d);
                  }
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );

    final name = nameCtrl.text.trim();
    nameCtrl.dispose();

    if (ok != true || !mounted) return;

    if (name.isEmpty) {
      _snack('Please enter a trip name.');
      return;
    }

    if (name.length > 100) {
      _snack('Trip name cannot exceed 100 characters.');
      return;
    }

    if (start != null && end != null && end!.isBefore(start!)) {
      _snack('End date cannot be before the start date.');
      return;
    }

    try {
      await ApiService.instance.post('/trips', {
        'trip_name': name,
        'start_date': start == null ? null : isoDate(start!),
        'end_date': end == null ? null : isoDate(end!),
      });

      await _load();
      _snack('Trip created successfully.');
    } catch (e) {
      _snack(e.toString());
    }
  }

  Future<void> _editTrip(Map<String, dynamic> trip) async {
    final id = trip['id']?.toString();

    if (id == null || id.isEmpty) {
      _snack('Invalid trip ID.');
      return;
    }

    final nameCtrl = TextEditingController(
      text: trip['trip_name']?.toString() ?? '',
    );

    DateTime? start = DateTime.tryParse(
      trip['start_date']?.toString() ?? '',
    );

    DateTime? end = DateTime.tryParse(
      trip['end_date']?.toString() ?? '',
    );

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Edit trip'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  maxLength: 100,
                  decoration: const InputDecoration(
                    labelText: 'Trip name',
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  icon: const Icon(Icons.calendar_today, size: 18),
                  label: Text(
                    start == null ? 'Start date' : isoDate(start!),
                  ),
                  onPressed: () async {
                    final d = await _pickDate(
                      ctx,
                      initialDate: start,
                    );

                    if (d != null) {
                      setLocal(() => start = d);
                    }
                  },
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.calendar_today, size: 18),
                  label: Text(
                    end == null ? 'End date' : isoDate(end!),
                  ),
                  onPressed: () async {
                    final d = await _pickDate(
                      ctx,
                      initialDate: end ?? start,
                    );

                    if (d != null) {
                      setLocal(() => end = d);
                    }
                  },
                ),
                TextButton.icon(
                  onPressed: () {
                    setLocal(() {
                      start = null;
                      end = null;
                    });
                  },
                  icon: const Icon(Icons.clear),
                  label: const Text('Clear dates'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save changes'),
            ),
          ],
        ),
      ),
    );

    final name = nameCtrl.text.trim();
    nameCtrl.dispose();

    if (ok != true || !mounted) return;

    if (name.isEmpty) {
      _snack('Please enter a trip name.');
      return;
    }

    if (name.length > 100) {
      _snack('Trip name cannot exceed 100 characters.');
      return;
    }

    if (start != null && end != null && end!.isBefore(start!)) {
      _snack('End date cannot be before the start date.');
      return;
    }

    try {
      await ApiService.instance.put('/trips/$id', {
        'trip_name': name,
        'start_date': start == null ? null : isoDate(start!),
        'end_date': end == null ? null : isoDate(end!),
      });

      await _load();
      _snack('Trip updated successfully.');
    } catch (e) {
      _snack(e.toString());
    }
  }

  Future<void> _deleteTrip(String id, String name) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete trip?'),
        content: Text('"$name" and its places will be removed.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (sure != true) return;

    try {
      await ApiService.instance.delete('/trips/$id');
      await _load();
      _snack('Trip deleted successfully.');
    } catch (e) {
      _snack(e.toString());
    }
  }

  Widget _body() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!),
            TextButton(
              onPressed: _load,
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    if (_trips.isEmpty) {
      return const Center(
        child: Text(
          'No trips yet.\nTap "New trip" to create one.',
          textAlign: TextAlign.center,
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        padding: const EdgeInsets.all(12),
        itemCount: _trips.length,
        itemBuilder: (_, i) {
          final t = _trips[i] as Map<String, dynamic>;
          final id = t['id']?.toString() ?? '';
          final name = t['trip_name']?.toString() ?? 'Untitled trip';

          return Card(
            child: ListTile(
              leading: const Icon(Icons.luggage),
              title: Text(name),
              subtitle: Text(
                '${dateRange(t['start_date'] as String?, t['end_date'] as String?)}'
                '\n${t['place_count'] ?? 0} places',
              ),
              isThreeLine: true,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Edit trip',
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () => _editTrip(t),
                  ),
                  IconButton(
                    tooltip: 'Delete trip',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => _deleteTrip(id, name),
                  ),
                ],
              ),
              onTap: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => TripDetailScreen(
                      tripId: id,
                      tripName: name,
                    ),
                  ),
                );

                if (mounted) {
                  await _load();
                }
              },
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _body(),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _createTrip,
        icon: const Icon(Icons.add),
        label: const Text('New trip'),
      ),
    );
  }
}