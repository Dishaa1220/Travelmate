import 'dart:async';

import 'package:flutter/material.dart';

import '../services/chat_service.dart';

class CompanionChatScreen extends StatefulWidget {
  final String requestId;
  final String name;

  const CompanionChatScreen(
      {super.key, required this.requestId, required this.name});

  @override
  State<CompanionChatScreen> createState() => _CompanionChatScreenState();
}

class _CompanionChatScreenState extends State<CompanionChatScreen> {
  final _input = TextEditingController();
  final List<Map<String, dynamic>> _messages = [];
  Timer? _timer;
  bool _fetching = false;
  bool _sending = false;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _fetch();
    // Check for new messages every 3 seconds while this screen is open.
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _fetch());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _input.dispose();
    super.dispose();
  }

  Future<void> _fetch() async {
    if (_fetching) return; // never run two fetches together
    _fetching = true;
    try {
      final newer = await ChatService.getMessages(widget.requestId,
          after: _messages.isEmpty ? null : _messages.last['id']);
      if (!mounted) return;
      setState(() {
        _messages.addAll(newer);
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e'.replaceFirst('Exception: ', '');
      });
    } finally {
      _fetching = false;
    }
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await ChatService.send(widget.requestId, text);
      if (!mounted) return;
      _input.clear();
      await _fetch();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e'.replaceFirst('Exception: ', ''))));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  String _time(String iso) =>
      TimeOfDay.fromDateTime(DateTime.parse(iso).toLocal()).format(context);

  Widget _bubble(Map<String, dynamic> m) {
    final mine = m['mine'] == true;
    final colors = Theme.of(context).colorScheme;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        constraints:
            BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.75),
        decoration: BoxDecoration(
          color: mine
              ? colors.primaryContainer
              : colors.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(m['text'],
                style: TextStyle(
                    color: mine ? colors.onPrimaryContainer : colors.onSurface)),
            const SizedBox(height: 2),
            Text(_time(m['sent_at']),
                style: Theme.of(context).textTheme.labelSmall),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.name)),
      body: SafeArea(
        child: Column(children: [
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(_error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _messages.isEmpty
                    ? const Center(child: Text('Say hello and plan your trip!'))
                    : ListView.builder(
                        reverse: true, // newest message stays at the bottom
                        padding: const EdgeInsets.all(12),
                        itemCount: _messages.length,
                        itemBuilder: (_, i) =>
                            _bubble(_messages[_messages.length - 1 - i]),
                      ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 8, 8),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: _input,
                  maxLength: 1000,
                  minLines: 1,
                  maxLines: 4,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                      hintText: 'Type a message', counterText: ''),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.send),
                onPressed: _sending ? null : _send,
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}