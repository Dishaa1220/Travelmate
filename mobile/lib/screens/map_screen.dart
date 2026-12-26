import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

const _mapsKey = String.fromEnvironment('MAPS_KEY');

/// Opens the visit order as a route in Google Maps.
Future<void> openRoute(List<String> stops) async {
  if (stops.isEmpty) return;
  final list = stops.take(11).toList(); // start, 9 stops, end
  final url = Uri.https('www.google.com', '/maps/dir/', {
    'api': '1',
    if (list.length > 1) 'origin': list.first,
    'destination': list.last,
    if (list.length > 2)
      'waypoints': list.sublist(1, list.length - 1).join('|'),
  });
  await launchUrl(url, mode: LaunchMode.externalApplication);
}

class MapScreen extends StatefulWidget {
  final String initialQuery;
  const MapScreen({super.key, this.initialQuery = 'hotels in Ahmedabad'});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  late final WebViewController _web;
  late final _query = TextEditingController(text: widget.initialQuery);
  bool _ready = false;
  Map<String, dynamic>? _place;

  @override
  void initState() {
    super.initState();
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel('Bridge', onMessageReceived: _onMessage)
      ..loadHtmlString(
        _html.replaceFirst('__KEY__', _mapsKey),
        baseUrl: 'http://localhost',
      );
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _onMessage(JavaScriptMessage message) {
    if (!mounted) return;
    final data = jsonDecode(message.message) as Map<String, dynamic>;
    switch (data['type']) {
      case 'ready':
        setState(() => _ready = true);
        _search();
      case 'place':
        setState(() => _place = data);
      case 'error':
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('${data['text']}')));
    }
  }

  void _search() {
    final text = _query.text.trim();
    if (!_ready || text.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() => _place = null);
    _web.runJavaScript('search(${jsonEncode(text)})');
  }

  Future<void> _navigate() async {
    final p = _place!;
    final url = Uri.https('www.google.com', '/maps/dir/', {
      'api': '1',
      'destination': '${p['lat']},${p['lng']}',
      'destination_place_id': '${p['id']}',
    });
    final opened =
        await launchUrl(url, mode: LaunchMode.externalApplication);
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open Google Maps')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Maps & Navigation')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: TextField(
              controller: _query,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _search(),
              decoration: InputDecoration(
                hintText: 'Search hotels, restaurants, places',
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.search),
                  onPressed: _search,
                ),
              ),
            ),
          ),
          Expanded(child: WebViewWidget(controller: _web)),
          if (_place != null)
            SafeArea(
              top: false,
              child: ListTile(
                title: Text('${_place!['name']}'),
                subtitle: Text('${_place!['address']}'),
                trailing: FilledButton.icon(
                  onPressed: _navigate,
                  icon: const Icon(Icons.directions),
                  label: const Text('Navigate'),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

const _html = r'''
<!DOCTYPE html>
<html>
<head>
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <style>html, body, #map { height: 100%; margin: 0; }</style>
</head>
<body>
  <div id="map"></div>
  <script>
    let map, markers = [];
    const send = d => Bridge.postMessage(JSON.stringify(d));
    const fail = text => send({ type: "error", text });
    window.gm_authFailure = () => fail("Google rejected the Maps key");

    async function init() {
      const { Map } = await google.maps.importLibrary("maps");
      map = new Map(document.getElementById("map"), {
        center: { lat: 23.0225, lng: 72.5714 },
        zoom: 12,
        mapId: "DEMO_MAP_ID",
        disableDefaultUI: true,
        zoomControl: true
      });
      send({ type: "ready" });
    }

    async function search(text) {
      try {
        const { Place } = await google.maps.importLibrary("places");
        const { AdvancedMarkerElement } =
          await google.maps.importLibrary("marker");
        const { places } = await Place.searchByText({
          textQuery: text,
          fields: ["id", "displayName", "location", "formattedAddress"],
          maxResultCount: 10
        });

        markers.forEach(m => m.map = null);
        markers = [];
        if (!places.length) return fail("No results found");

        const bounds = new google.maps.LatLngBounds();
        places.forEach(p => {
          const marker = new AdvancedMarkerElement({
            map, position: p.location,
            title: p.displayName, gmpClickable: true
          });
          marker.addListener("click", () => send({
            type: "place", id: p.id, name: p.displayName,
            address: p.formattedAddress,
            lat: p.location.lat(), lng: p.location.lng()
          }));
          markers.push(marker);
          bounds.extend(p.location);
        });
        map.fitBounds(bounds);
      } catch (e) {
        fail("Search failed: " + e.message);
      }
    }
  </script>
  <script async onerror="fail('Could not load Google Maps')"
    src="https://maps.googleapis.com/maps/api/js?key=__KEY__&loading=async&callback=init"></script>
</body>
</html>
''';