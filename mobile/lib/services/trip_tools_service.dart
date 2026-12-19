import 'api_service.dart';

/// Calls the Flask endpoints from routes/trip_tools.py
/// Uses your existing ApiService, so base URL and login token are handled there.
class TripToolsService {
  final int? days;
  final double? lat;
  final double? lon;

  TripToolsService({this.days, this.lat, this.lon});

  Future<List<dynamic>> weather(double lat, double lon) async {
    final d = await ApiService.instance.get('/weather?lat=$lat&lon=$lon')
        as Map;
    return List<dynamic>.from(d['forecast'] as List);
  }

  Future<List<String>> packing(String tripId) async {
    final query = <String, String>{
      if (days != null) 'days': '$days',
      if (lat != null) 'lat': '$lat',
      if (lon != null) 'lon': '$lon',
    };
    final qs = query.isEmpty ? '' : '?${Uri(queryParameters: query).query}';
    final d = await ApiService.instance.get('/trips/$tripId/packing$qs')
        as Map;
    return List<String>.from(d['items'] as List);
  }

  Future<Map<String, dynamic>> estimateBudget({
    required int days,
    required int people,
    required String tier,
    double? budget,
  }) async {
    final d = await ApiService.instance.post('/budget/estimate', {
      'days': days,
      'people': people,
      'tier': tier,
      'budget': ?budget,
    }) as Map;
    return Map<String, dynamic>.from(d);
  }

  Future<void> addExpense(
      String tripId, String category, double amount, String note) async {
    await ApiService.instance.post('/trips/$tripId/expenses', {
      'category': category,
      'amount': amount,
      'note': note,
    });
  }

  Future<Map<String, dynamic>> budgetStatus(String tripId) async {
    final d = await ApiService.instance.get('/trips/$tripId/budget-status')
        as Map;
    return Map<String, dynamic>.from(d);
  }
}