import 'package:flutter/material.dart';

import '../services/interests_service.dart';

/// Lets the user pick the kinds of places they like. Pops with `true` when saved.
class InterestsScreen extends StatefulWidget {
  const InterestsScreen({super.key});

  @override
  State<InterestsScreen> createState() => _InterestsScreenState();
}

class _InterestsScreenState extends State<InterestsScreen> {
  final _service = InterestsService();

  List<dynamic> _options = [];
  final Set<String> _chosen = {};
  int _max = 12;
  bool _loading = true;
  bool _saving = false;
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
      final d = await _service.getInterests();
      if (!mounted) return;
      setState(() {
        _options = List<dynamic>.from(d['options'] as List? ?? []);
        _chosen
          ..clear()
          ..addAll(List<String>.from(d['interests'] as List? ?? []));
        _max = (d['max'] as num?)?.toInt() ?? 12;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await _service.saveInterests(_chosen.toList());
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _toggle(String name, bool selected) {
    if (selected && _chosen.length >= _max) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('You can choose up to $_max interests.')),
      );
      return;
    }
    setState(() => selected ? _chosen.add(name) : _chosen.remove(name));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Your interests')),
      body: _body(),
      bottomNavigationBar: _loading || _error != null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: FilledButton(
                  onPressed: _saving ? null : _save,
                  child: Text('Save (${_chosen.length} chosen)'),
                ),
              ),
            ),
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
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'Pick the kinds of places you enjoy. We use this, and the places '
          'from your trips, to suggest where to go next.',
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final o in _options)
              FilterChip(
                label: Text('${o['name']}'),
                selected: _chosen.contains('${o['name']}'),
                onSelected: (v) => _toggle('${o['name']}', v),
              ),
          ],
        ),
      ],
    );
  }
}