import 'package:flutter/material.dart';

import '../services/group_expense_service.dart';

/// Split trip expenses between friends: members, who owes what,
/// who should pay whom, and the list of expenses.
class GroupExpenseScreen extends StatefulWidget {
  final String tripId;
  final String tripName;

  const GroupExpenseScreen({
    super.key,
    required this.tripId,
    required this.tripName,
  });

  @override
  State<GroupExpenseScreen> createState() => _GroupExpenseScreenState();
}

class _GroupExpenseScreenState extends State<GroupExpenseScreen> {
  final _service = GroupExpenseService();

  Map<String, dynamic>? _state;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  List<dynamic> _list(String key) =>
      List<dynamic>.from(_state?[key] as List? ?? []);

  String _rs(dynamic v) => '₹${(v as num).toStringAsFixed(2)}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _show(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _load() async {
    try {
      final s = await _service.load(widget.tripId);
      if (!mounted) return;
      setState(() {
        _state = s;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Runs one change, then reloads the group so the screen is always current.
  Future<void> _act(Future<void> Function() action, {String? done}) async {
    setState(() => _busy = true);
    try {
      await action();
      await _load();
      if (done != null) _show(done);
    } catch (e) {
      _show('$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ------------------------------------------------------------ actions
  Future<void> _addMember() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add a person'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 30,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    await _act(() => _service.addMember(widget.tripId, name),
        done: '$name added.');
  }

  Future<void> _removeMember(Map m) async {
    final ok = await _confirm('Remove ${m['name']} from the group?');
    if (ok != true) return;
    await _act(() => _service.removeMember(widget.tripId, '${m['id']}'),
        done: '${m['name']} removed.');
  }

  Future<void> _addExpense() async {
    final members = _list('members');
    if (members.length < 2) {
      _show('Add at least one more person first.');
      return;
    }
    final result = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _AddExpenseSheet(members: members),
    );
    if (result == null) return;
    await _act(
      () => _service.addExpense(
        widget.tripId,
        description: result['description'] as String,
        amount: result['amount'] as String,
        paidBy: result['paid_by'] as String,
        splitAmong: List<String>.from(result['split_among'] as List),
      ),
      done: 'Expense added.',
    );
  }

  Future<void> _deleteExpense(Map e) async {
    final ok = await _confirm('Delete "${e['description']}"?');
    if (ok != true) return;
    await _act(() => _service.deleteExpense(widget.tripId, '${e['id']}'),
        done: 'Expense deleted.');
  }

  Future<void> _markPaid(Map t) async {
    final ok = await _confirm(
        '${t['from_name']} paid ${t['to_name']} ${_rs(t['amount'])}?');
    if (ok != true) return;
    await _act(
      () => _service.addSettlement(
        widget.tripId,
        fromId: '${t['from_id']}',
        toId: '${t['to_id']}',
        amount: (t['amount'] as num).toDouble(),
      ),
      done: 'Payment recorded.',
    );
  }

  Future<void> _deleteSettlement(Map s) async {
    final ok = await _confirm('Undo this payment?');
    if (ok != true) return;
    await _act(() => _service.deleteSettlement(widget.tripId, '${s['id']}'),
        done: 'Payment removed.');
  }

  Future<bool?> _confirm(String message) => showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('No'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Yes'),
            ),
          ],
        ),
      );

  // ------------------------------------------------------------ screen
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Group expenses: ${widget.tripName}',
            overflow: TextOverflow.ellipsis),
      ),
      floatingActionButton: _state == null
          ? null
          : FloatingActionButton.extended(
              onPressed: _busy ? null : _addExpense,
              icon: const Icon(Icons.add),
              label: const Text('Add expense'),
            ),
      body: _body(),
    );
  }

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_state == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error ?? 'Could not load.'),
            TextButton(
              onPressed: () {
                setState(() => _loading = true);
                _load();
              },
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    final expenses = _list('expenses').reversed.toList();
    final settlements = _list('settlements');

    return Stack(
      children: [
        ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
          children: [
            _totalCard(),
            const SizedBox(height: 12),
            _membersCard(),
            const SizedBox(height: 12),
            _balancesCard(),
            const SizedBox(height: 12),
            _transfersCard(),
            const SizedBox(height: 12),
            Text('Expenses', style: Theme.of(context).textTheme.titleMedium),
            if (expenses.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('No expenses yet. Tap "Add expense".'),
              ),
            for (final e in expenses) _expenseTile(e as Map),
            if (settlements.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('Payments made',
                  style: Theme.of(context).textTheme.titleMedium),
              for (final s in settlements) _settlementTile(s as Map),
            ],
          ],
        ),
        if (_busy)
          const Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: LinearProgressIndicator(),
          ),
      ],
    );
  }

  Widget _totalCard() {
    final n = _list('members').length;
    return Card(
      child: ListTile(
        leading: const Icon(Icons.receipt_long),
        title: Text('Total spent: ${_rs(_state!['total_spent'])}'),
        subtitle: Text('$n people in the group'),
      ),
    );
  }

  Widget _membersCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('People',
                      style: Theme.of(context).textTheme.titleMedium),
                ),
                TextButton.icon(
                  onPressed: _busy ? null : _addMember,
                  icon: const Icon(Icons.person_add),
                  label: const Text('Add'),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final m in _list('members'))
                  InputChip(
                    label: Text('${m['name']}${m['is_owner'] == true ? ' (you)' : ''}'),
                    onDeleted: (m['is_owner'] == true || _busy)
                        ? null
                        : () => _removeMember(m as Map),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _balancesCard() {
    final balances = _list('balances');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Who owes what',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            for (final b in balances) _balanceRow(b as Map),
          ],
        ),
      ),
    );
  }

  Widget _balanceRow(Map b) {
    final net = (b['net'] as num).toDouble();
    final String text;
    final Color color;
    if (net.abs() < 0.005) {
      text = 'settled up';
      color = Colors.grey;
    } else if (net > 0) {
      text = 'gets back ${_rs(net)}';
      color = Colors.green;
    } else {
      text = 'owes ${_rs(-net)}';
      color = Colors.red;
    }
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text('${b['name']}'),
      subtitle: Text('paid ${_rs(b['paid'])}  •  share ${_rs(b['share'])}'),
      trailing: Text(text,
          style: TextStyle(color: color, fontWeight: FontWeight.bold)),
    );
  }

  Widget _transfersCard() {
    final transfers = _list('transfers');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Who pays whom',
                style: Theme.of(context).textTheme.titleMedium),
            if (transfers.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('Everyone is settled up.'),
              ),
            for (final t in transfers)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.arrow_forward),
                title: Text('${t['from_name']} pays ${t['to_name']}'),
                subtitle: Text(_rs(t['amount'])),
                trailing: TextButton(
                  onPressed: _busy ? null : () => _markPaid(t as Map),
                  child: const Text('Mark paid'),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _expenseTile(Map e) {
    final split = List<dynamic>.from(e['split_names'] as List? ?? []);
    final everyone = split.length == _list('members').length;
    return Card(
      child: ListTile(
        title: Text('${e['description']}'),
        subtitle: Text(
          'Paid by ${e['paid_by_name']}  •  '
          '${everyone ? 'split between all' : 'split: ${split.join(', ')}'}',
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_rs(e['amount']),
                style: const TextStyle(fontWeight: FontWeight.bold)),
            IconButton(
              tooltip: 'Delete expense',
              icon: const Icon(Icons.delete_outline),
              onPressed: _busy ? null : () => _deleteExpense(e),
            ),
          ],
        ),
      ),
    );
  }

  Widget _settlementTile(Map s) {
    return Card(
      child: ListTile(
        dense: true,
        leading: const Icon(Icons.check_circle_outline, color: Colors.green),
        title: Text('${s['from_name']} paid ${s['to_name']} ${_rs(s['amount'])}'),
        trailing: IconButton(
          tooltip: 'Undo payment',
          icon: const Icon(Icons.undo),
          onPressed: _busy ? null : () => _deleteSettlement(s),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Bottom sheet for a new expense. Pops with a map, or null if cancelled.
class _AddExpenseSheet extends StatefulWidget {
  final List<dynamic> members;

  const _AddExpenseSheet({required this.members});

  @override
  State<_AddExpenseSheet> createState() => _AddExpenseSheetState();
}

class _AddExpenseSheetState extends State<_AddExpenseSheet> {
  final _description = TextEditingController();
  final _amount = TextEditingController();
  late String _paidBy = '${widget.members.first['id']}';
  late final Set<String> _split =
      widget.members.map((m) => '${m['id']}').toSet();
  String? _error;

  @override
  void dispose() {
    _description.dispose();
    _amount.dispose();
    super.dispose();
  }

  String? get _perPerson {
    final value = double.tryParse(_amount.text.trim());
    if (value == null || value <= 0 || _split.isEmpty) return null;
    return (value / _split.length).toStringAsFixed(2);
  }

  void _submit() {
    final description = _description.text.trim();
    final amountText = _amount.text.trim();
    final value = double.tryParse(amountText);
    String? problem;
    if (description.isEmpty) {
      problem = 'Enter what the money was spent on.';
    } else if (value == null || value <= 0) {
      problem = 'Enter an amount greater than 0.';
    } else if (RegExp(r'\.\d{3,}').hasMatch(amountText)) {
      problem = 'Use at most 2 decimals.';
    } else if (_split.isEmpty) {
      problem = 'Choose at least one person to split between.';
    }
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    Navigator.pop(context, {
      'description': description,
      'amount': amountText,
      'paid_by': _paidBy,
      'split_among': _split.toList(),
    });
  }

  @override
  Widget build(BuildContext context) {
    final hint = _perPerson;
    return Padding(
      padding: EdgeInsets.fromLTRB(
          16, 16, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('New expense', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            TextField(
              controller: _description,
              maxLength: 80,
              textCapitalization: TextCapitalization.sentences,
              decoration:
                  const InputDecoration(labelText: 'What was it for? (e.g. Dinner)'),
            ),
            TextField(
              controller: _amount,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Amount in ₹'),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: _paidBy,
              decoration: const InputDecoration(labelText: 'Paid by'),
              items: [
                for (final m in widget.members)
                  DropdownMenuItem(
                      value: '${m['id']}', child: Text('${m['name']}')),
              ],
              onChanged: (v) => setState(() => _paidBy = v!),
            ),
            const SizedBox(height: 8),
            Text('Split between', style: Theme.of(context).textTheme.titleSmall),
            for (final m in widget.members)
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text('${m['name']}'),
                value: _split.contains('${m['id']}'),
                onChanged: (v) => setState(() {
                  final id = '${m['id']}';
                  v == true ? _split.add(id) : _split.remove(id);
                }),
              ),
            if (hint != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text('About ₹$hint each'),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(_error!, style: const TextStyle(color: Colors.red)),
              ),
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
                    child: const Text('Save expense'),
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