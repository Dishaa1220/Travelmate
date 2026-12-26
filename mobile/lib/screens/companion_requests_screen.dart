import 'package:flutter/material.dart';
import '../services/companion_service.dart';
import 'companion_chat_screen.dart';

class CompanionRequestsScreen extends StatefulWidget {
  const CompanionRequestsScreen({super.key});
  @override
  State<CompanionRequestsScreen> createState() => _CompanionRequestsScreenState();
}

class _CompanionRequestsScreenState extends State<CompanionRequestsScreen> {
  late Future<Map<String, dynamic>> _future;

  @override
  void initState() {
    super.initState();
    _future = CompanionService.getRequests();
  }

  void _reload() => setState(() => _future = CompanionService.getRequests());

  void _openChat(Map<String, dynamic> r) {
    Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => CompanionChatScreen(
                requestId: r['request_id'], name: r['display_name'])));
  }

  Widget _chatButton(Map<String, dynamic> r) => FilledButton.icon(
      onPressed: () => _openChat(r),
      icon: const Icon(Icons.chat),
      label: const Text('Chat'));

  Future<void> _respond(String id, String action) async {
    await CompanionService.respond(id, action);
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Connection Requests'), actions: [
        IconButton(icon: const Icon(Icons.refresh), onPressed: _reload),
      ]),
      body: FutureBuilder<Map<String, dynamic>>(
        future: _future,
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final incoming = List<Map<String, dynamic>>.from(snap.data!['incoming']);
          final outgoing = List<Map<String, dynamic>>.from(snap.data!['outgoing']);
          return ListView(padding: const EdgeInsets.all(12), children: [
            const Text('Received', style: TextStyle(fontWeight: FontWeight.bold)),
            if (incoming.isEmpty) const Padding(padding: EdgeInsets.all(8), child: Text('None')),
            ...incoming.map((r) => Card(
                  child: ListTile(
                    title: Text(r['display_name']),
                    subtitle: Text('${r['destination']}  ${r['start_date']} to ${r['end_date']}'),
                    trailing: r['request_status'] == 'pending'
                        ? Row(mainAxisSize: MainAxisSize.min, children: [
                            IconButton(
                                icon: const Icon(Icons.check, color: Colors.green),
                                onPressed: () => _respond(r['request_id'], 'accept')),
                            IconButton(
                                icon: const Icon(Icons.close, color: Colors.red),
                                onPressed: () => _respond(r['request_id'], 'reject')),
                          ])
                        : r['request_status'] == 'accepted'
                            ? _chatButton(r)
                            : Text(r['request_status'].toString().toUpperCase()),
                  ),
                )),
            const SizedBox(height: 16),
            const Text('Sent', style: TextStyle(fontWeight: FontWeight.bold)),
            if (outgoing.isEmpty) const Padding(padding: EdgeInsets.all(8), child: Text('None')),
            ...outgoing.map((r) => Card(
                  child: ListTile(
                    title: Text(r['display_name']),
                    subtitle: Text(r['destination'] ?? ''),
                    trailing: r['request_status'] == 'accepted'
                        ? _chatButton(r)
                        : Text(r['request_status'].toString().toUpperCase()),
                  ),
                )),
          ]);
        },
      ),
    );
  }
}