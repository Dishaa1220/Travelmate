import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../utils.dart';
import 'trip_detail_screen.dart';

/// What the user typed in the trip dialog.
class _TripForm {
  final String name;
  final DateTime? start;
  final DateTime? end;

  const _TripForm(this.name, this.start, this.end);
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

/// Dialog for creating or editing a trip. It owns its text controller,
/// so the controller is deleted only after the dialog is fully gone.
class _TripDialog extends StatefulWidget {
  final String title;
  final String submitLabel;
  final String initialName;
  final DateTime? initialStart;
  final DateTime? initialEnd;
  final bool allowClearDates;

  const _TripDialog({
    required this.title,
    required this.submitLabel,
    this.initialName = '',
    this.initialStart,
    this.initialEnd,
    this.allowClearDates = false,
  });

  @override
  State<_TripDialog> createState() => _TripDialogState();
}

class _TripDialogState extends State<_TripDialog> {
  late final TextEditingController _name;
  DateTime? _start;
  DateTime? _end;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.initialName);
    _start = widget.initialStart;
    _end = widget.initialEnd;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              maxLength: 100,
              decoration: const InputDecoration(labelText: 'Trip name'),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              icon: const Icon(Icons.calendar_today, size: 18),
              label: Text(_start == null ? 'Start date' : isoDate(_start!)),
              onPressed: () async {
                final d = await _pickDate(context, initialDate: _start);
                if (d != null && mounted) {
                  setState(() => _start = d);
                }
              },
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.calendar_today, size: 18),
              label: Text(_end == null ? 'End date' : isoDate(_end!)),
              onPressed: () async {
                final d = await _pickDate(context, initialDate: _end ?? _start);
                if (d != null && mounted) {
                  setState(() => _end = d);
                }
              },
            ),
            if (widget.allowClearDates)
              TextButton.icon(
                onPressed: () => setState(() {
                  _start = null;
                  _end = null;
                }),
                icon: const Icon(Icons.clear),
                label: const Text('Clear dates'),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(
            context,
            _TripForm(_name.text.trim(), _start, _end),
          ),
          child: Text(widget.submitLabel),
        ),
      ],
    );
  }
}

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

  /// Returns an error message, or null if the form is fine.
  String? _validate(_TripForm form) {
    if (form.name.isEmpty) return 'Please enter a trip name.';
    if (form.name.length > 100) {
      return 'Trip name cannot exceed 100 characters.';
    }
    final s = form.start;
    final e = form.end;
    if (s != null && e != null && e.isBefore(s)) {
      return 'End date cannot be before the start date.';
    }
    return null;
  }

  Future<void> _createTrip() async {
    final form = await showDialog<_TripForm>(
      context: context,
      builder: (_) => const _TripDialog(
        title: 'New trip',
        submitLabel: 'Create',
      ),
    );

    if (form == null || !mounted) return;

    final problem = _validate(form);
    if (problem != null) {
      _snack(problem);
      return;
    }

    try {
      await ApiService.instance.post('/trips', {
        'trip_name': form.name,
        'start_date': form.start == null ? null : isoDate(form.start!),
        'end_date': form.end == null ? null : isoDate(form.end!),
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

    final form = await showDialog<_TripForm>(
      context: context,
      builder: (_) => _TripDialog(
        title: 'Edit trip',
        submitLabel: 'Save changes',
        allowClearDates: true,
        initialName: trip['trip_name']?.toString() ?? '',
        initialStart: DateTime.tryParse(trip['start_date']?.toString() ?? ''),
        initialEnd: DateTime.tryParse(trip['end_date']?.toString() ?? ''),
      ),
    );

    if (form == null || !mounted) return;

    final problem = _validate(form);
    if (problem != null) {
      _snack(problem);
      return;
    }

    try {
      await ApiService.instance.put('/trips/$id', {
        'trip_name': form.name,
        'start_date': form.start == null ? null : isoDate(form.start!),
        'end_date': form.end == null ? null : isoDate(form.end!),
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