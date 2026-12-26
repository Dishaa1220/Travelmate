import 'package:flutter/material.dart';

import '../services/trip_tools_service.dart';
import 'map_screen.dart';

/// Hotels and restaurants in a city, ranked by our server.
/// Opened from the trip detail screen.
class StayFoodScreen extends StatefulWidget {
  final String city;

  const StayFoodScreen({super.key, required this.city});

  @override
  State<StayFoodScreen> createState() => _StayFoodScreenState();
}

class _StayFoodScreenState extends State<StayFoodScreen> {
  String? _tier; // null = all prices

  static const _tiers = <String?, String>{
    null: 'All',
    'budget': 'Budget',
    'standard': 'Standard',
    'luxury': 'Luxury',
  };

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text('Stay & food: ${widget.city}'),
          bottom: const TabBar(tabs: [
            Tab(icon: Icon(Icons.hotel), text: 'Stay'),
            Tab(icon: Icon(Icons.restaurant), text: 'Food'),
          ]),
        ),
        body: Column(
          children: [
            SizedBox(
              height: 52,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  for (final e in _tiers.entries)
                    Padding(
                      padding: const EdgeInsets.only(right: 8, top: 8),
                      child: ChoiceChip(
                        label: Text(e.value),
                        selected: _tier == e.key,
                        onSelected: (_) => setState(() => _tier = e.key),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: TabBarView(children: [
                _PlaceList(
                  key: ValueKey('hotels-$_tier'),
                  hotels: true,
                  city: widget.city,
                  tier: _tier,
                ),
                _PlaceList(
                  key: ValueKey('restaurants-$_tier'),
                  hotels: false,
                  city: widget.city,
                  tier: _tier,
                ),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlaceList extends StatefulWidget {
  final bool hotels;
  final String city;
  final String? tier;

  const _PlaceList({
    super.key,
    required this.hotels,
    required this.city,
    required this.tier,
  });

  @override
  State<_PlaceList> createState() => _PlaceListState();
}

class _PlaceListState extends State<_PlaceList>
    with AutomaticKeepAliveClientMixin {
  final _service = TripToolsService();
  late Future<List<Map<String, dynamic>>> _future = _fetch();

  @override
  bool get wantKeepAlive => true;

  Future<List<Map<String, dynamic>>> _fetch() => widget.hotels
      ? _service.hotelsInCity(widget.city, tier: widget.tier)
      : _service.restaurantsInCity(widget.city, tier: widget.tier);

  String _price(dynamic level) {
    if (level is! num) return '';
    final n = level.toInt();
    return n <= 0 ? 'Free' : '₹' * n;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('${snap.error}', textAlign: TextAlign.center),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () => setState(() => _future = _fetch()),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          );
        }
        final places = snap.data!;
        if (places.isEmpty) {
          return const Center(child: Text('Nothing found nearby.'));
        }
        return ListView.builder(
          itemCount: places.length,
          itemBuilder: (_, i) {
            final p = places[i];
            final rating = p['rating'];
            final count = p['rating_count'];
            final price = _price(p['price_level']);
            final line = [
              if (rating != null) '★ $rating',
              if (count != null && count != 0) '($count reviews)',
              if (price.isNotEmpty) price,
            ].join('  ');
            return Card(
              margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: ListTile(
                leading: CircleAvatar(
                  child: Icon(widget.hotels ? Icons.hotel : Icons.restaurant),
                ),
                title: Text(p['name']?.toString() ?? 'Unknown'),
                subtitle: Text(
                  '${line.isEmpty ? '' : '$line\n'}${p['address'] ?? ''}',
                ),
                isThreeLine: line.isNotEmpty,
                trailing: IconButton(
                  icon: const Icon(Icons.map_outlined),
                  tooltip: 'Show on map',
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => MapScreen(
                        initialQuery:
                            '${p['name']}, ${p['address'] ?? widget.city}',
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}