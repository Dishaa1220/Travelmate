import 'package:flutter/material.dart';
import '../services/companion_service.dart';
import 'companion_profile_screen.dart';
import 'companion_requests_screen.dart';
import 'map_screen.dart';

class CompanionFinderScreen extends StatefulWidget {
  const CompanionFinderScreen({super.key});
  @override
  State<CompanionFinderScreen> createState() => _CompanionFinderScreenState();
}

class _CompanionFinderScreenState extends State<CompanionFinderScreen> {
  late Future<List<Map<String, dynamic>>> _future;

  @override
  void initState() {
    super.initState();
    _future = CompanionService.getMatches();
  }

  void _reload() => setState(() => _future = CompanionService.getMatches());

  Future<void> _connect(String userId) async {
    final err = await CompanionService.sendRequest(userId);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(err ?? 'Request sent')));
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Find Companions'), actions: [
        IconButton(
          icon: const Icon(Icons.place_outlined),
          tooltip: 'Find a meeting place',
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) =>
                  const MapScreen(initialQuery: 'popular cafes in Ahmedabad'),
            ),
          ),
        ),
        IconButton(
          icon: const Icon(Icons.inbox),
          tooltip: 'Requests',
          onPressed: () => Navigator.push(context,
              MaterialPageRoute(builder: (_) => const CompanionRequestsScreen())),
        ),
        IconButton(
          icon: const Icon(Icons.person),
          tooltip: 'My profile',
          onPressed: () async {
            await Navigator.push(context,
                MaterialPageRoute(builder: (_) => const CompanionProfileScreen()));
            _reload();
          },
        ),
      ]),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('${snap.error}'.replaceFirst('Exception: ', '')),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () async {
                      await Navigator.push(context,
                          MaterialPageRoute(builder: (_) => const CompanionProfileScreen()));
                      _reload();
                    },
                    child: const Text('Set up my profile'),
                  ),
                ]),
              ),
            );
          }
          final list = snap.data!;
          if (list.isEmpty) {
            return const Center(child: Text('No travellers found for your destination yet.'));
          }
          return ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: list.length,
            itemBuilder: (_, i) {
              final p = list[i];
              final status = p['request_status'];
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(
                        child: Text('${p['display_name']}${p['age'] != null ? ', ${p['age']}' : ''}',
                            style: Theme.of(context).textTheme.titleMedium),
                      ),
                      Chip(label: Text('${p['score']}% match')),
                    ]),
                    Text('${p['start_date']} to ${p['end_date']}'),
                    if ((p['bio'] ?? '').isNotEmpty) Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Text(p['bio']),
                    ),
                    Wrap(
                      spacing: 6,
                      children: List<String>.from(p['interests'])
                          .map((x) => Chip(label: Text(x)))
                          .toList(),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: status == null
                          ? FilledButton(
                              onPressed: () => _connect(p['user_id']),
                              child: const Text('Connect'))
                          : Text(status.toString().toUpperCase()),
                    ),
                  ]),
                ),
              );
            },
          );
        },
      ),
    );
  }
}