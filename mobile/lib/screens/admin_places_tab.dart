import 'package:flutter/material.dart';

import '../services/admin_service.dart';

/// Admin: search, add, edit and delete places (destinations and attractions).
class AdminPlacesTab extends StatefulWidget {
  const AdminPlacesTab({super.key});

  @override
  State<AdminPlacesTab> createState() => _AdminPlacesTabState();
}

class _AdminPlacesTabState extends State<AdminPlacesTab>
    with AutomaticKeepAliveClientMixin {
  final _service = AdminService();
  final _search = TextEditingController();
  final List<dynamic> _items = [];

  int _page = 1;
  int _total = 0;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  String _query = '';

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _show(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _load({bool more = false}) async {
    if (more) {
      setState(() => _loadingMore = true);
    } else {
      setState(() {
        _page = 1;
        _items.clear();
        _loading = true;
        _error = null;
      });
    }
    try {
      final d = await _service.places(q: _query, page: _page);
      if (!mounted) return;
      setState(() {
        _items.addAll(d['places'] as List);
        _total = (d['total'] as num).toInt();
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  /// [place] is null when adding a new one.
  Future<void> _openForm([Map? place]) async {
    final body = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _PlaceForm(initial: place),
    );
    if (body == null) return;
    try {
      if (place == null) {
        await _service.createPlace(body);
        _show('Place added.');
      } else {
        await _service.updatePlace('${place['id']}', body);
        _show('Place updated.');
      }
      await _load();
    } catch (e) {
      _show('$e');
    }
  }

  Future<void> _delete(Map p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text('Delete ${p['name']}? Its reviews are deleted too.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('No')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _service.deletePlace('${p['id']}');
      _show('Place deleted.');
      await _load();
    } catch (e) {
      _show('$e'); // for example "This place is in 2 trip(s)"
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(),
        icon: const Icon(Icons.add_location_alt),
        label: const Text('Add place'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: TextField(
              controller: _search,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Search places by name',
                prefixIcon: const Icon(Icons.search),
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.clear),
                  onPressed: () {
                    _search.clear();
                    _query = '';
                    _load();
                  },
                ),
              ),
              onSubmitted: (v) {
                _query = v.trim();
                _load();
              },
            ),
          ),
          Expanded(child: _body()),
        ],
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
    if (_items.isEmpty) return const Center(child: Text('No places found.'));

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
      children: [
        Text('$_total place${_total == 1 ? '' : 's'}'),
        for (final p in _items) _tile(p as Map),
        if (_items.length < _total)
          Center(
            child: _loadingMore
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: CircularProgressIndicator())
                : TextButton(
                    onPressed: () {
                      _page++;
                      _load(more: true);
                    },
                    child: const Text('Load more'),
                  ),
          ),
      ],
    );
  }

  Widget _tile(Map p) {
    final fee = p['entrance_fee_inr'] == null ? 'N/A' : '₹${p['entrance_fee_inr']}';
    final inTrips = (p['in_trips'] as num).toInt();
    return Card(
      child: ListTile(
        onTap: () => _openForm(p),
        title: Text('${p['name']}'),
        subtitle: Text(
          '${p['city'] ?? 'No city'}  •  ${p['category'] ?? 'No category'}\n'
          'Rating ${p['rating'] ?? 'N/A'}  •  Entry $fee'
          '${inTrips > 0 ? '  •  in $inTrips trip${inTrips == 1 ? '' : 's'}' : ''}',
        ),
        isThreeLine: true,
        trailing: IconButton(
          tooltip: 'Delete place',
          icon: const Icon(Icons.delete_outline),
          onPressed: () => _delete(p),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
/// Add / edit form. Pops with the fields to send, or null when cancelled.
class _PlaceForm extends StatefulWidget {
  final Map? initial;

  const _PlaceForm({this.initial});

  @override
  State<_PlaceForm> createState() => _PlaceFormState();
}

class _PlaceFormState extends State<_PlaceForm> {
  late final _name = TextEditingController(text: _start('name'));
  late final _city = TextEditingController(text: _start('city'));
  late final _category = TextEditingController(text: _start('category'));
  late final _fee = TextEditingController(text: _start('entrance_fee_inr'));
  late final _hours = TextEditingController(text: _start('time_needed_hrs'));
  late final _rating = TextEditingController(text: _start('rating'));
  String? _error;

  String _start(String key) => '${widget.initial?[key] ?? ''}';

  @override
  void dispose() {
    for (final c in [_name, _city, _category, _fee, _hours, _rating]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Empty box -> null (clears the value). Not a number -> throws.
  double? _number(TextEditingController c, String label) {
    final text = c.text.trim();
    if (text.isEmpty) return null;
    final value = double.tryParse(text);
    if (value == null) throw FormatException('$label must be a number.');
    return value;
  }

  void _submit() {
    try {
      final name = _name.text.trim();
      if (name.isEmpty) throw const FormatException('Enter the place name.');
      Navigator.pop(context, <String, dynamic>{
        'name': name,
        'city': _city.text.trim().isEmpty ? null : _city.text.trim(),
        'category': _category.text.trim().isEmpty ? null : _category.text.trim(),
        'entrance_fee_inr': _number(_fee, 'Entrance fee'),
        'time_needed_hrs': _number(_hours, 'Time needed'),
        'rating': _number(_rating, 'Rating'),
      });
    } on FormatException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.initial != null;
    return Padding(
      padding: EdgeInsets.fromLTRB(
          16, 16, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(editing ? 'Edit place' : 'Add place',
                style: Theme.of(context).textTheme.titleLarge),
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Name'),
            ),
            TextField(
              controller: _city,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'City'),
            ),
            TextField(
              controller: _category,
              textCapitalization: TextCapitalization.words,
              decoration:
                  const InputDecoration(labelText: 'Category (e.g. Beach)'),
            ),
            TextField(
              controller: _fee,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration:
                  const InputDecoration(labelText: 'Entrance fee in ₹ (optional)'),
            ),
            TextField(
              controller: _hours,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration:
                  const InputDecoration(labelText: 'Hours needed (optional)'),
            ),
            TextField(
              controller: _rating,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration:
                  const InputDecoration(labelText: 'Rating 0 to 5 (optional)'),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!, style: const TextStyle(color: Colors.red)),
              ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    onPressed: _submit,
                    child: Text(editing ? 'Save changes' : 'Add place'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}