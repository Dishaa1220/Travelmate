import 'api_service.dart';

/// Calls the review endpoints in routes/reviews.py (login token handled by ApiService).
class ReviewsService {
  /// Reviews, rating summary and the logged-in user's own review for a place.
  Future<Map<String, dynamic>> list(String placeId, {int page = 1}) async {
    final d = await ApiService.instance
        .get('/places/$placeId/reviews?page=$page') as Map;
    return Map<String, dynamic>.from(d);
  }

  /// Adds or edits the logged-in user's review.
  Future<void> submit(String placeId, int rating, String comment) async {
    await ApiService.instance.post('/places/$placeId/reviews', {
      'rating': rating,
      'comment': comment,
    });
  }

  /// Deletes the logged-in user's review.
  Future<void> delete(String placeId) async {
    await ApiService.instance.delete('/places/$placeId/reviews');
  }
}