import 'package:flutter/material.dart';

import '../services/reviews_service.dart';

/// Ratings and reviews for one place: average, star breakdown,
/// the user's own review (add / edit / delete) and everyone else's reviews.
class ReviewsScreen extends StatefulWidget {
  final String placeId;
  final String placeName;

  const ReviewsScreen({
    super.key,
    required this.placeId,
    required this.placeName,
  });

  @override
  State<ReviewsScreen> createState() => _ReviewsScreenState();
}

class _ReviewsScreenState extends State<ReviewsScreen> {
  final _service = ReviewsService();
  final _comment = TextEditingController();

  Map<String, dynamic>? _data;
  bool _loading = true;
  bool _saving = false;
  String? _error;
  int _myRating = 0;
  bool _hasMine = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  void _show(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final d = await _service.list(widget.placeId);
      if (!mounted) return;
      final mine = d['my_review'] as Map?;
      setState(() {
        _data = d;
        _hasMine = mine != null;
        if (mine != null) {
          _myRating = (mine['rating'] as num).toInt();
          _comment.text = '${mine['comment'] ?? ''}';
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    if (_myRating < 1) {
      _show('Tap the stars to choose a rating from 1 to 5.');
      return;
    }
    setState(() => _saving = true);
    try {
      await _service.submit(widget.placeId, _myRating, _comment.text.trim());
      await _load();
      _show('Review saved.');
    } catch (e) {
      _show('$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    setState(() => _saving = true);
    try {
      await _service.delete(widget.placeId);
      _comment.clear();
      _myRating = 0;
      await _load();
      _show('Review deleted.');
    } catch (e) {
      _show('$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _stars(num rating, {double size = 18}) {
    final filled = rating.round();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 1; i <= 5; i++)
          Icon(i <= filled ? Icons.star : Icons.star_border,
              size: size, color: Colors.amber),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.placeName, overflow: TextOverflow.ellipsis)),
      body: _body(),
    );
  }

  Widget _body() {
    if (_loading && _data == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _data == null) {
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

    final summary = Map<String, dynamic>.from(_data!['summary'] as Map);
    final reviews = List<dynamic>.from(_data!['reviews'] as List);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _summaryCard(summary),
        const SizedBox(height: 16),
        _formCard(),
        const SizedBox(height: 16),
        Text('Traveller reviews',
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        if (reviews.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Text('No reviews yet. Be the first to review this place.'),
          ),
        for (final r in reviews) _reviewTile(r as Map),
      ],
    );
  }

  Widget _summaryCard(Map<String, dynamic> summary) {
    final count = (summary['count'] as num).toInt();
    final average = summary['average'] as num?;
    final histogram = Map<String, dynamic>.from(summary['histogram'] as Map);

    if (count == 0) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text('No ratings from travellers yet.'),
        ),
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Column(
              children: [
                Text('$average',
                    style: const TextStyle(
                        fontSize: 36, fontWeight: FontWeight.bold)),
                _stars(average ?? 0),
                const SizedBox(height: 4),
                Text('$count review${count == 1 ? '' : 's'}'),
              ],
            ),
            const SizedBox(width: 24),
            Expanded(
              child: Column(
                children: [
                  for (var star = 5; star >= 1; star--)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        children: [
                          Text('$star'),
                          const SizedBox(width: 6),
                          Expanded(
                            child: LinearProgressIndicator(
                              value: ((histogram['$star'] as num) / count)
                                  .toDouble(),
                              minHeight: 8,
                            ),
                          ),
                          const SizedBox(width: 6),
                          SizedBox(
                            width: 24,
                            child: Text('${histogram['$star']}',
                                textAlign: TextAlign.end),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _formCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_hasMine ? 'Your review' : 'Rate this place',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Row(
              children: [
                for (var i = 1; i <= 5; i++)
                  IconButton(
                    tooltip: '$i star${i == 1 ? '' : 's'}',
                    iconSize: 34,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                    icon: Icon(
                      i <= _myRating ? Icons.star : Icons.star_border,
                      color: Colors.amber,
                    ),
                    onPressed:
                        _saving ? null : () => setState(() => _myRating = i),
                  ),
              ],
            ),
            TextField(
              controller: _comment,
              maxLength: 500,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Write a comment (optional)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    onPressed: _saving ? null : _save,
                    child: Text(_hasMine ? 'Update review' : 'Submit review'),
                  ),
                ),
                if (_hasMine) ...[
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: _saving ? null : _delete,
                    child: const Text('Delete'),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _reviewTile(Map r) {
    final comment = '${r['comment'] ?? ''}'.trim();
    final created = '${r['created_at'] ?? ''}';
    final date = created.length >= 10 ? created.substring(0, 10) : '';
    final mine = r['mine'] == true;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${r['user_name']}${mine ? ' (you)' : ''}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                Text(date, style: const TextStyle(color: Colors.grey)),
              ],
            ),
            const SizedBox(height: 4),
            _stars(r['rating'] as num),
            if (comment.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(comment),
            ],
          ],
        ),
      ),
    );
  }
}