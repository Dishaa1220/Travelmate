import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../utils.dart';
import '../widgets/add_to_trip_sheet.dart';
import 'map_screen.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  static const _categories = [
    'Any', 'Beach', 'Temple', 'Fort', 'Palace', 'Hill Station', 'Waterfall',
    'Lake', 'Museum', 'Park/Garden', 'Wildlife Sanctuary', 'Religious Site',
  ];

  final _query = TextEditingController();
  final _city = TextEditingController();
  String _category = 'Any';
  double _minRating = 0;
  bool _loading = false;
  bool _searched = false;
  String? _error;
  List<dynamic> _results = [];

  @override
  void dispose() {
    _query.dispose();
    _city.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final q = _query.text.trim();
    if (q.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final params = <String, String>{'q': q, 'top_n': '10'};
      final city = _city.text.trim();
      if (city.isNotEmpty) params['city'] = city;
      if (_category != 'Any') params['category'] = _category;
      if (_minRating > 0) params['min_rating'] = _minRating.toStringAsFixed(1);

      final data =
          await ApiService.instance.get('/recommend', query: params);
      if (!mounted) return;
      setState(() {
        _results = data as List<dynamic>;
        _searched = true;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Widget _resultCard(Map<String, dynamic> p) {
    final city = p['city'] ?? '';
    final state = p['state'];
    final place = state != null ? '$city, $state' : '$city';
    final bestTime = p['best_time_to_visit'];

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(p['name'] as String,
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 2),
            Text('$place  •  ${p['category'] ?? ''}'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                Chip(
                  avatar: const Icon(Icons.star, size: 16),
                  label: Text(ratingText(p['rating'])),
                ),
                Chip(label: Text('Entry: ${feeText(p['entrance_fee_inr'])}')),
                if (bestTime != null) Chip(label: Text('$bestTime')),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton.icon(
                  icon: const Icon(Icons.map_outlined),
                  label: const Text('Map'),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          MapScreen(initialQuery: '${p['name']}, $place'),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.add),
                  label: const Text('Add to trip'),
                  onPressed: () => showAddToTripSheet(
                      context, p['_id'] as String, p['name'] as String),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _results_() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
          child: Padding(
              padding: const EdgeInsets.all(24), child: Text(_error!)));
    }
    if (!_searched) {
      return const Center(
          child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                  'Describe the trip you want, for example\n"peaceful beach with good food"',
                  textAlign: TextAlign.center)));
    }
    if (_results.isEmpty) {
      return const Center(child: Text('No places found. Try different words.'));
    }
    return ListView.builder(
      itemCount: _results.length,
      itemBuilder: (_, i) => _resultCard(_results[i] as Map<String, dynamic>),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          child: TextField(
            controller: _query,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _search(),
            decoration: InputDecoration(
              hintText: 'What kind of place are you looking for?',
              border: const OutlineInputBorder(),
              prefixIcon: const Icon(Icons.search),
              suffixIcon: IconButton(
                  icon: const Icon(Icons.arrow_forward), onPressed: _search),
            ),
          ),
        ),
        ExpansionTile(
          title: const Text('Filters'),
          childrenPadding: const EdgeInsets.symmetric(horizontal: 12),
          children: [
            TextField(
              controller: _city,
              decoration: const InputDecoration(
                  labelText: 'City (optional)', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            DropdownButton<String>(
              isExpanded: true,
              value: _category,
              items: _categories
                  .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                  .toList(),
              onChanged: (v) => setState(() => _category = v ?? 'Any'),
            ),
            Row(
              children: [
                const Text('Min rating'),
                Expanded(
                  child: Slider(
                    value: _minRating,
                    min: 0,
                    max: 5,
                    divisions: 10,
                    label: _minRating.toStringAsFixed(1),
                    onChanged: (v) => setState(() => _minRating = v),
                  ),
                ),
                Text(_minRating.toStringAsFixed(1)),
              ],
            ),
          ],
        ),
        Expanded(child: _results_()),
      ],
    );
  }
}