import 'package:flutter/material.dart';
import '../services/companion_service.dart';

class CompanionProfileScreen extends StatefulWidget {
  const CompanionProfileScreen({super.key});
  @override
  State<CompanionProfileScreen> createState() => _CompanionProfileScreenState();
}

class _CompanionProfileScreenState extends State<CompanionProfileScreen> {
  final _name = TextEditingController();
  final _age = TextEditingController();
  final _bio = TextEditingController();
  final _destination = TextEditingController();
  DateTimeRange? _range;
  final Set<String> _interests = {};
  String _style = 'balanced';
  int _budget = 2;
  bool _open = true;
  bool _saving = false;

  static const _allInterests = [
    'beach', 'trekking', 'food', 'culture', 'photography',
    'nightlife', 'adventure', 'temples', 'shopping', 'wildlife',
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await CompanionService.getProfile();
    if (p.isEmpty || !mounted) return;
    setState(() {
      _name.text = p['display_name'] ?? '';
      _age.text = '${p['age'] ?? ''}';
      _bio.text = p['bio'] ?? '';
      _destination.text = p['destination'] ?? '';
      _interests.addAll(List<String>.from(p['interests'] ?? []));
      _style = p['travel_style'] ?? 'balanced';
      _budget = p['budget_level'] ?? 2;
      _open = p['open_to_match'] ?? true;
      if (p['start_date'] != null && p['end_date'] != null) {
        _range = DateTimeRange(
            start: DateTime.parse(p['start_date']), end: DateTime.parse(p['end_date']));
      }
    });
  }

  String _fmt(DateTime d) => d.toIso8601String().substring(0, 10);

  Future<void> _save() async {
    if (_range == null) {
      _toast('Pick your travel dates');
      return;
    }
    setState(() => _saving = true);
    final err = await CompanionService.saveProfile({
      'display_name': _name.text.trim(),
      'age': int.tryParse(_age.text.trim()),
      'bio': _bio.text.trim(),
      'destination': _destination.text.trim(),
      'start_date': _fmt(_range!.start),
      'end_date': _fmt(_range!.end),
      'interests': _interests.toList(),
      'travel_style': _style,
      'budget_level': _budget,
      'open_to_match': _open,
    });
    if (!mounted) return;
    setState(() => _saving = false);
    if (err == null) {
      Navigator.pop(context, true);
    } else {
      _toast(err);
    }
  }

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('My Travel Profile')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(controller: _name, decoration: const InputDecoration(labelText: 'Display name')),
        TextField(
            controller: _age,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Age (18+)')),
        TextField(
            controller: _destination,
            decoration: const InputDecoration(labelText: 'Destination (e.g. Goa)')),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          icon: const Icon(Icons.date_range),
          label: Text(_range == null ? 'Select travel dates' : '${_fmt(_range!.start)}  to  ${_fmt(_range!.end)}'),
          onPressed: () async {
            final r = await showDateRangePicker(
                context: context,
                firstDate: DateTime.now(),
                lastDate: DateTime.now().add(const Duration(days: 730)));
            if (r != null) setState(() => _range = r);
          },
        ),
        const SizedBox(height: 16),
        const Text('Interests'),
        Wrap(
          spacing: 8,
          children: _allInterests
              .map((i) => FilterChip(
                    label: Text(i),
                    selected: _interests.contains(i),
                    onSelected: (v) => setState(() => v ? _interests.add(i) : _interests.remove(i)),
                  ))
              .toList(),
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          key: ValueKey(_style),
          initialValue: _style,
          decoration: const InputDecoration(labelText: 'Travel style'),
          items: const ['relaxed', 'balanced', 'adventurous']
              .map((s) => DropdownMenuItem(value: s, child: Text(s)))
              .toList(),
          onChanged: (v) => setState(() => _style = v!),
        ),
        const SizedBox(height: 16),
        const Text('Budget'),
        SegmentedButton<int>(
          segments: const [
            ButtonSegment(value: 1, label: Text('Low')),
            ButtonSegment(value: 2, label: Text('Medium')),
            ButtonSegment(value: 3, label: Text('High')),
          ],
          selected: {_budget},
          onSelectionChanged: (s) => setState(() => _budget = s.first),
        ),
        TextField(
            controller: _bio,
            maxLength: 300,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Short bio')),
        SwitchListTile(
            title: const Text('Show me to other travellers'),
            value: _open,
            onChanged: (v) => setState(() => _open = v)),
        const SizedBox(height: 8),
        FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(_saving ? 'Saving...' : 'Save profile')),
      ]),
    );
  }
}