import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../utils.dart';
import '../services/trip_tools_service.dart';
import 'trip_tools_screen.dart';
import 'smart_replan_screen.dart';
import 'stay_food_screen.dart';
import 'reviews_screen.dart';
import 'group_expense_screen.dart';
import 'recommendations_screen.dart';
import 'map_screen.dart';
import '../widgets/itinerary_place_card.dart';

class TripDetailScreen extends StatefulWidget {
  final String tripId;
  final String tripName;

  const TripDetailScreen({
    super.key,
    required this.tripId,
    required this.tripName,
  });

  @override
  State<TripDetailScreen> createState() => _TripDetailScreenState();
}

class _TripDetailScreenState extends State<TripDetailScreen> {
  Map<String, dynamic>? _trip;
  bool _loading = true;
  bool _savingOrder = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    try {
      final data =
          await ApiService.instance.get('/trips/${widget.tripId}');

      if (!mounted) return;

      setState(() {
        _trip = Map<String, dynamic>.from(data as Map);
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  // First place in the trip that has coordinates (city-level is fine).
  (double?, double?) _tripCoords(List<dynamic> days) {
    for (final day in days) {
      final dayPlaces = day['places'] as List<dynamic>? ?? [];
      for (final p in dayPlaces) {
        final la = double.tryParse('${p['latitude'] ?? p['lat'] ?? ''}');
        final lo =
            double.tryParse('${p['longitude'] ?? p['lon'] ?? p['lng'] ?? ''}');
        if (la != null && lo != null) return (la, lo);
      }
    }
    return (null, null);
  }

  // City of the first place in the trip (used to search hotels and restaurants).
  String? _tripCity(List<dynamic> days) {
    for (final day in days) {
      final dayPlaces = day['places'] as List<dynamic>? ?? [];
      for (final p in dayPlaces) {
        final city = '${p['city'] ?? ''}'.trim();
        if (city.isNotEmpty) return city;
      }
    }
    return null;
  }

  // Opens hotels and restaurants in the trip's city.
  void _openStayFood(List<dynamic> days) {
    final city = _tripCity(days);
    if (city == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('These places have no city yet.')),
      );
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => StayFoodScreen(city: city)),
    );
  }

  // True once the trip's end date has passed.
  bool _tripFinished(Map<String, dynamic> trip) {
    final end = DateTime.tryParse('${trip['end_date'] ?? ''}');
    return end != null && DateTime.now().isAfter(end.add(const Duration(days: 1)));
  }

  // Opens "places you may like next" for this trip.
  void _openRecommendations() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RecommendationsScreen(
          tripId: widget.tripId,
          tripName: widget.tripName,
        ),
      ),
    );
  }

  // Opens the group expense split for this trip.
  void _openGroupExpenses() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => GroupExpenseScreen(
          tripId: widget.tripId,
          tripName: widget.tripName,
        ),
      ),
    );
  }

  // Opens reviews and ratings for one place.
  void _openReviews(Map<String, dynamic> place) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ReviewsScreen(
          placeId: place['place_id'].toString(),
          placeName: place['name']?.toString() ?? 'Place',
        ),
      ),
    );
  }

  // Opens the Weather / Packing / Budget screen for this trip.
  void _openTripTools(List<dynamic> days) {
    final (lat, lon) = _tripCoords(days);

    // Number of trip days: from the dates if possible, else from the day list.
    int tripDays = days.length;
    final start = DateTime.tryParse('${_trip?['start_date'] ?? ''}');
    final end = DateTime.tryParse('${_trip?['end_date'] ?? ''}');
    if (start != null && end != null) {
      tripDays = end.difference(start).inDays + 1;
    }
    if (tripDays < 1) tripDays = 1;

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TripToolsScreen(
          service: TripToolsService(days: tripDays, lat: lat, lon: lon),
          tripId: widget.tripId,
          lat: lat,
          lon: lon,
          days: tripDays,
        ),
      ),
    );
  }

  // Opens the smart re-plan screen; reloads the trip if changes were applied.
  Future<void> _openReplan() async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => SmartReplanScreen(tripId: widget.tripId),
      ),
    );
    if (changed == true) {
      await _load();
    }
  }

  Future<void> _remove(String tripPlaceId) async {
    if (_savingOrder) return;

    setState(() {
      _savingOrder = true;
    });

    try {
      await ApiService.instance.delete(
        '/trips/${widget.tripId}/places/$tripPlaceId',
      );

      if (!mounted) return;

      await _load();

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Destination removed successfully.'),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    } finally {
      if (mounted) {
        setState(() {
          _savingOrder = false;
        });
      }
    }
  }

  Future<void> _reorder(
    int dayNumber,
    List<dynamic> places,
    int oldIndex,
    int newIndex,
  ) async {
    if (_savingOrder ||
        oldIndex < 0 ||
        oldIndex >= places.length ||
        newIndex < 0 ||
        newIndex >= places.length ||
        oldIndex == newIndex) {
      return;
    }

    final reorderedPlaces = List<dynamic>.from(places);

    final movedPlace = reorderedPlaces.removeAt(oldIndex);
    reorderedPlaces.insert(newIndex, movedPlace);

    final placeIds = reorderedPlaces.map((place) {
      return place['id'].toString();
    }).toList();

    setState(() {
      _savingOrder = true;
    });

    try {
      await ApiService.instance.put(
        '/trips/${widget.tripId}/places/reorder',
        {
          'day_number': dayNumber,
          'place_ids': placeIds,
        },
      );

      if (!mounted) return;

      await _load();

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Destination order updated.'),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    } finally {
      if (mounted) {
        setState(() {
          _savingOrder = false;
        });
      }
    }
  }

  Widget _buildDay(int dayNumber, List<dynamic> places) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 4, 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Day $dayNumber',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              if (places.length > 1)
                const Text(
                  'Drag to reorder',
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.grey,
                  ),
                ),
            ],
          ),
        ),
        if (places.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.route),
              label: Text('Day $dayNumber route on map'),
              onPressed: () => openRoute([
                for (final p in places) '${p['name']}, ${p['city'] ?? ''}',
              ]),
            ),
          ),
        Card(
          clipBehavior: Clip.antiAlias,
          child: ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            itemCount: places.length,
            onReorderItem: _savingOrder
                ? (oldIndex, newIndex) {}
                : (oldIndex, newIndex) {
                    _reorder(
                      dayNumber,
                      places,
                      oldIndex,
                      newIndex,
                    );
                  },
            itemBuilder: (context, index) {
              final place = Map<String, dynamic>.from(
                places[index] as Map,
              );

              final tripPlaceId = place['id'].toString();

              return Material(
                key: ValueKey(tripPlaceId),
                color: Colors.transparent,
                child: ItineraryPlaceCard(
                  image: place['image'],
                  child: ListTile(
                  onTap: () => _openReviews(place),
                  title: Text(
                    place['name']?.toString() ?? 'Unknown place',
                  ),
                  subtitle: Text(
                    '${place['city'] ?? ''}  •  ${place['category'] ?? ''}\n'
                    'Rating ${ratingText(place['rating'])}  •  '
                    'Entry ${feeText(place['entrance_fee_inr'])}',
                  ),
                  isThreeLine: true,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Reviews and ratings',
                        icon: const Icon(Icons.rate_review_outlined),
                        onPressed: () => _openReviews(place),
                      ),
                      IconButton(
                        tooltip: 'Remove destination',
                        icon: const Icon(Icons.close),
                        onPressed: _savingOrder
                            ? null
                            : () => _remove(tripPlaceId),
                      ),
                      ReorderableDragStartListener(
                        index: index,
                        child: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 8),
                          child: Icon(Icons.drag_handle),
                        ),
                      ),
                    ],
                  ),
                ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _body() {
    if (_loading && _trip == null) {
      return const Center(
        child: CircularProgressIndicator(),
      );
    }

    if (_error != null && _trip == null) {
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

    if (_trip == null) {
      return const Center(
        child: Text('Trip information is unavailable.'),
      );
    }

    final trip = _trip!;
    final days = List<dynamic>.from(
      trip['days'] as List<dynamic>? ?? [],
    );

    final count = days.fold<int>(
      0,
      (sum, day) {
        final dayPlaces = day['places'] as List<dynamic>? ?? [];
        return sum + dayPlaces.length;
      },
    );

    return Stack(
      children: [
        ListView(
          padding: const EdgeInsets.all(12),
          children: [
            Card(
              child: ListTile(
                leading: const Icon(Icons.calendar_month),
                title: Text(
                  dateRange(
                    trip['start_date'] as String?,
                    trip['end_date'] as String?,
                  ),
                ),
                subtitle: Text(
                  '$count places  •  '
                  'Entry fees: ₹${trip['total_entry_fees']} per person',
                ),
              ),
            ),
            if (_tripFinished(trip) && count > 0)
              Card(
                color: Theme.of(context).colorScheme.primaryContainer,
                child: ListTile(
                  leading: const Icon(Icons.explore),
                  title: const Text('Trip finished: where next?'),
                  subtitle: const Text(
                    'See places you may like, based on this trip and your interests.',
                  ),
                  onTap: _openRecommendations,
                ),
              ),
            // NEW: opens Weather / Packing / Budget
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: FilledButton.icon(
                icon: const Icon(Icons.build),
                label: const Text('Trip tools: weather, packing, budget'),
                onPressed: () => _openTripTools(days),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton.icon(
                icon: const Icon(Icons.auto_fix_high),
                label: const Text('Smart re-plan: weather, time, distance'),
                onPressed: count == 0 ? null : _openReplan,
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton.icon(
                icon: const Icon(Icons.hotel),
                label: const Text('Hotels & restaurants nearby'),
                onPressed: count == 0 ? null : () => _openStayFood(days),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton.icon(
                icon: const Icon(Icons.groups),
                label: const Text('Group expenses: split the bill'),
                onPressed: _openGroupExpenses,
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton.icon(
                icon: const Icon(Icons.explore),
                label: const Text('Places you may like next'),
                onPressed: _openRecommendations,
              ),
            ),
            if (days.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'No places yet.\n'
                  'Go to Discover, search, and tap "Add to trip".',
                  textAlign: TextAlign.center,
                ),
              ),
            for (final day in days)
              _buildDay(
                int.tryParse(day['day'].toString()) ?? 1,
                List<dynamic>.from(
                  day['places'] as List<dynamic>? ?? [],
                ),
              ),
          ],
        ),
        if (_savingOrder)
          const Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: LinearProgressIndicator(),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.tripName),
      ),
      body: _body(),
    );
  }
}