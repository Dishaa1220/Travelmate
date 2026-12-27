import 'package:flutter/material.dart';

import '../services/api_service.dart';

class _Msg {
  final String role; // 'user' or 'assistant'
  final String text;
  final bool isError;
  _Msg(this.role, this.text, {this.isError = false});
}

class AssistantScreen extends StatefulWidget {
  const AssistantScreen({super.key});

  @override
  State<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends State<AssistantScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final List<_Msg> _messages = [];
  List<Map<String, dynamic>> _trips = [];
  String? _tripId;
  bool _sending = false;

  static const _suggestions = [
    'What should I pack for my trip?',
    'Will it rain during my trip?',
    'Best places to visit in Goa?',
    'Plan my day 1 order to save time',
  ];

  @override
  void initState() {
    super.initState();
    _loadTrips();
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _loadTrips() async {
    try {
      final data = await ApiService.instance.get('/trips');
      if (!mounted) return;
      setState(() => _trips = List<Map<String, dynamic>>.from(data as List));
    } catch (_) {
      // The trip picker is optional; the chat still works without it.
    }
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      }
    });
  }

  Future<void> _send([String? preset]) async {
    final text = (preset ?? _input.text).trim();
    if (text.isEmpty || _sending) return;

    final okMessages = _messages.where((m) => !m.isError).toList();
    final recent = okMessages.length > 10
        ? okMessages.sublist(okMessages.length - 10)
        : okMessages;
    final history =
        recent.map((m) => {'role': m.role, 'content': m.text}).toList();

    setState(() {
      _messages.add(_Msg('user', text));
      _input.clear();
      _sending = true;
    });
    _scrollToEnd();

    try {
      final data = await ApiService.instance.post('/assistant/chat', {
        'message': text,
        'history': history,
        if (_tripId != null) 'trip_id': _tripId,
      });
      if (!mounted) return;
      setState(() => _messages.add(_Msg('assistant', data['reply'].toString())));
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _messages.add(_Msg('assistant', e.message, isError: true)));
    } catch (_) {
      if (!mounted) return;
      setState(() => _messages.add(
          _Msg('assistant', 'Something went wrong. Please try again.', isError: true)));
    } finally {
      if (mounted) setState(() => _sending = false);
      _scrollToEnd();
    }
  }

  Widget _bubble(_Msg m) {
    final scheme = Theme.of(context).colorScheme;
    final mine = m.role == 'user';
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        constraints:
            BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.82),
        decoration: BoxDecoration(
          color: m.isError
              ? scheme.errorContainer
              : (mine ? scheme.primary : scheme.surfaceContainerHighest),
          borderRadius: BorderRadius.circular(16),
        ),
        child: SelectableText(
          m.text,
          style: TextStyle(
            color: m.isError
                ? scheme.onErrorContainer
                : (mine ? scheme.onPrimary : scheme.onSurface),
          ),
        ),
      ),
    );
  }

  Widget _emptyState() {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const SizedBox(height: 24),
        const Icon(Icons.smart_toy_outlined, size: 56),
        const SizedBox(height: 12),
        Text('Ask me about your trips',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 6),
        const Text(
          'I can use your trips, the weather forecast and places in TravelMate.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 20),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: _suggestions
              .map((s) => ActionChip(label: Text(s), onPressed: () => _send(s)))
              .toList(),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Travel Assistant'),
        actions: [
          if (_messages.isNotEmpty)
            IconButton(
              tooltip: 'New chat',
              icon: const Icon(Icons.refresh),
              onPressed: _sending ? null : () => setState(_messages.clear),
            ),
        ],
      ),
      body: Column(
        children: [
          if (_trips.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: DropdownButtonFormField<String?>(
                initialValue: _tripId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Ask about',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: [
                  const DropdownMenuItem<String?>(
                      value: null, child: Text('All my trips')),
                  ..._trips.map((t) => DropdownMenuItem<String?>(
                        value: t['id'].toString(),
                        child: Text(t['trip_name'].toString(),
                            overflow: TextOverflow.ellipsis),
                      )),
                ],
                onChanged: (v) => setState(() => _tripId = v),
              ),
            ),
          Expanded(
            child: _messages.isEmpty
                ? _emptyState()
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.all(12),
                    itemCount: _messages.length,
                    itemBuilder: (_, i) => _bubble(_messages[i]),
                  ),
          ),
          if (_sending)
            const Padding(
              padding: EdgeInsets.only(bottom: 6),
              child: Text('Thinking...',
                  style: TextStyle(fontStyle: FontStyle.italic)),
            ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _input,
                      maxLength: 500,
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: const InputDecoration(
                        hintText: 'Ask about your trip...',
                        border: OutlineInputBorder(),
                        counterText: '',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: _sending ? null : _send,
                    icon: const Icon(Icons.send),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}