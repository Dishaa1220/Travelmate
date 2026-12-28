import 'dart:async';

import 'package:flutter/material.dart';

import '../services/api_service.dart';
import 'itinerary_result_screen.dart';

class PlanScreen extends StatefulWidget {
  const PlanScreen({super.key});

  @override
  State<PlanScreen> createState() => _PlanScreenState();
}

class _PlanScreenState extends State<PlanScreen> {
  String _destination = '';
  int _days = 3;
  int _people = 2;
  final Set<String> _selected = {};
  String _pace = 'moderate';
  final _budget = TextEditingController();
  final _notes = TextEditingController();
  bool _loading = false;
  String? _error;

  List<Map<String, dynamic>> _offered = [];
  String _interestMessage = 'Choose a destination to see its interests.';
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    _budget.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _typed(String value) {
    if (value == _destination) return;
    _destination = value;
    _timer?.cancel();
    setState(() {
      _offered = [];
      _selected.clear();
      _interestMessage = 'Choose a destination to see its interests.';
    });
    _timer = Timer(const Duration(milliseconds: 700), _loadInterests);
  }

  Future<void> _loadInterests() async {
    _timer?.cancel();
    final asked = _destination;
    if (asked.trim().length < 2) return;
    setState(() => _interestMessage = 'Finding interests...');
    try {
      final data = await ApiService.instance.get('/destination-interests',
          query: {'destination': asked.trim()}) as Map<String, dynamic>;
      if (!mounted || asked != _destination) return;
      setState(() {
        _offered = (data['interests'] as List<dynamic>)
            .map((i) => Map<String, dynamic>.from(i as Map))
            .toList();
        _selected.retainAll(_offered.map((i) => i['key']));
        if (data['found'] != true) {
          _interestMessage = '${data['message']}';
        } else if (_offered.isEmpty) {
          _interestMessage =
              'Few places here, so the plan will use the best ones.';
        } else {
          _interestMessage = '';
        }
      });
    } catch (e) {
      if (mounted && asked == _destination) {
        setState(() => _interestMessage = 'Could not load interests: $e');
      }
    }
  }

  Widget _stepper(String label, int value, int min, int max,
      ValueChanged<int> onChanged) {
    return Expanded(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            children: [
              Text(label),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    icon: const Icon(Icons.remove_circle_outline),
                    onPressed: value > min ? () => onChanged(value - 1) : null,
                  ),
                  Text('$value', style: Theme.of(context).textTheme.titleLarge),
                  IconButton(
                    icon: const Icon(Icons.add_circle_outline),
                    onPressed: value < max ? () => onChanged(value + 1) : null,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _generate() async {
    final dest = _destination.trim();
    if (dest.isEmpty) {
      setState(() => _error = 'Please choose a destination.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = null;
    });

    final budget = double.tryParse(_budget.text.trim());
    final request = <String, dynamic>{
      'destination': dest,
      'days': _days,
      'people': _people,
      'interests': _selected.toList(),
      'pace': _pace,
      'notes': _notes.text.trim(),
      if (budget != null && budget > 0) 'budget_total': budget,
    };

    try {
      final result = await ApiService.instance
          .post('/itinerary/generate', request) as Map<String, dynamic>;
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) =>
              ItineraryResultScreen(result: result, request: request)));
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('Plan your trip', style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 4),
        const Text('Tell us what you like and we will build the itinerary.'),
        const SizedBox(height: 16),
        Autocomplete<String>(
          optionsBuilder: (TextEditingValue v) async {
            final q = v.text.trim();
            if (q.isEmpty) return const Iterable<String>.empty();
            try {
              final data = await ApiService.instance
                  .get('/destinations', query: {'q': q}) as List<dynamic>;
              return data.map((d) => d['name'] as String).toSet();
            } catch (_) {
              return const Iterable<String>.empty();
            }
          },
          onSelected: (s) {
            _destination = s;
            _loadInterests();
          },
          fieldViewBuilder: (context, controller, focusNode, onSubmit) {
            return TextField(
              controller: controller,
              focusNode: focusNode,
              onChanged: _typed,
              decoration: const InputDecoration(
                labelText: 'Where do you want to go?',
                hintText: 'City or state, e.g. Goa, Jaipur, Kerala',
                prefixIcon: Icon(Icons.place),
                border: OutlineInputBorder(),
              ),
            );
          },
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            _stepper('Days', _days, 1, 14, (v) => setState(() => _days = v)),
            _stepper('People', _people, 1, 50,
                (v) => setState(() => _people = v)),
          ],
        ),
        const SizedBox(height: 8),
        Text('What are you interested in?',
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        if (_interestMessage.isNotEmpty) Text(_interestMessage),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final i in _offered)
              FilterChip(
                label: Text('${i['label']} · ${i['places']}'),
                selected: _selected.contains(i['key']),
                onSelected: (on) => setState(() {
                  if (on) {
                    _selected.add(i['key'] as String);
                  } else {
                    _selected.remove(i['key']);
                  }
                }),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Text('Pace', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'relaxed', label: Text('Relaxed')),
            ButtonSegment(value: 'moderate', label: Text('Moderate')),
            ButtonSegment(value: 'packed', label: Text('Packed')),
          ],
          selected: {_pace},
          onSelectionChanged: (s) => setState(() => _pace = s.first),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _budget,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Entry-fee budget for the group (₹), optional',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _notes,
          decoration: const InputDecoration(
            labelText: 'Anything specific? (optional)',
            hintText: 'e.g. sunset views, street food',
            border: OutlineInputBorder(),
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(_error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
        const SizedBox(height: 20),
        SizedBox(
          height: 52,
          child: FilledButton.icon(
            onPressed: _loading ? null : _generate,
            icon: _loading
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.auto_awesome),
            label: Text(
                _loading ? 'Building your itinerary...' : 'Generate itinerary'),
          ),
        ),
      ],
    );
  }
}