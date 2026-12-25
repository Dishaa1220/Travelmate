import 'api_service.dart';

/// Calls the group expense endpoints in routes/group_expenses.py.
/// Every method returns the full, updated state of the group.
class GroupExpenseService {
  String _base(String tripId) => '/trips/$tripId/group';

  Future<Map<String, dynamic>> load(String tripId) async {
    final d = await ApiService.instance.get(_base(tripId)) as Map;
    return Map<String, dynamic>.from(d);
  }

  Future<void> addMember(String tripId, String name) async {
    await ApiService.instance.post('${_base(tripId)}/members', {'name': name});
  }

  Future<void> removeMember(String tripId, String memberId) async {
    await ApiService.instance.delete('${_base(tripId)}/members/$memberId');
  }

  /// [amount] is sent as the text the user typed, so no decimal rounding happens.
  Future<void> addExpense(
    String tripId, {
    required String description,
    required String amount,
    required String paidBy,
    required List<String> splitAmong,
  }) async {
    await ApiService.instance.post('${_base(tripId)}/expenses', {
      'description': description,
      'amount': amount,
      'paid_by': paidBy,
      'split_among': splitAmong,
    });
  }

  Future<void> deleteExpense(String tripId, String expenseId) async {
    await ApiService.instance.delete('${_base(tripId)}/expenses/$expenseId');
  }

  Future<void> addSettlement(
    String tripId, {
    required String fromId,
    required String toId,
    required double amount,
  }) async {
    await ApiService.instance.post('${_base(tripId)}/settlements', {
      'from_id': fromId,
      'to_id': toId,
      'amount': amount.toStringAsFixed(2),
    });
  }

  Future<void> deleteSettlement(String tripId, String settlementId) async {
    await ApiService.instance
        .delete('${_base(tripId)}/settlements/$settlementId');
  }
}