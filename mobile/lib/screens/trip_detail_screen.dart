
import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../utils.dart';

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
                child: ListTile(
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
