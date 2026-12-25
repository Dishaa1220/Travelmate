import 'api_service.dart';

/// Calls routes/interests.py: the user's interests and "places you may like next".
class InterestsService {
  /// {"interests": [...], "options": [{"name", "count"}], "max": 12}
  Future<Map<String, dynamic>> getInterests() async {
    final d = await ApiService.instance.get('/me/interests') as Map;
    return Map<String, dynamic>.from(d);
  }

  Future<void> saveInterests(List<String> interests) async {
    await ApiService.instance.put('/me/interests', {'interests': interests});
  }

  /// Suggestions based on the user's interests and trips.
  /// Pass [tripId] to weigh that trip's places more (e.g. after the trip ended).
  Future<Map<String, dynamic>> recommendations(
      {String? tripId, int limit = 10}) async {
    final trip = tripId == null ? '' : '&trip_id=$tripId';
    final d = await ApiService.instance
        .get('/recommendations/next?limit=$limit$trip') as Map;
    return Map<String, dynamic>.from(d);
  }

  /// Adds a suggested place to a trip (Day 1; the user can drag it later).
  Future<void> addToTrip(String tripId, String placeId) async {
    await ApiService.instance.post('/trips/$tripId/places', {
      'place_id': placeId,
      'day_number': 1,
    });
  }
}