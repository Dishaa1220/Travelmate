import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// A rounded card: Wikimedia photo and credit on top, place details below.
class ItineraryPlaceCard extends StatelessWidget {
  final Object? image; // the "image" object from the server, or null
  final Widget child;

  const ItineraryPlaceCard({super.key, this.image, required this.child});

  void _open(Object? url) {
    final uri = Uri.tryParse('${url ?? ''}');
    if (uri != null && uri.hasScheme) {
      launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Widget _placeholder(IconData icon, String text) => Container(
        color: Colors.grey.shade200,
        alignment: Alignment.center,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 36, color: Colors.grey),
          Text(text, style: const TextStyle(color: Colors.grey)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final data = image is Map ? image as Map : null;
    final url = '${data?['image_url'] ?? ''}';
    final small = Theme.of(context).textTheme.bodySmall;

    return Card(
      clipBehavior: Clip.antiAlias,
      margin: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: url.isEmpty
                ? _placeholder(Icons.landscape, 'No photo available')
                : Image.network(
                    url,
                    width: double.infinity,
                    fit: BoxFit.cover,
                    headers: const {
                      'User-Agent':
                          'TravelMate/1.0 (https://github.com/Dishaa1220/Travelmate)',
                    },
                    loadingBuilder: (_, picture, progress) => progress == null
                        ? picture
                        : const Center(child: CircularProgressIndicator()),
                    errorBuilder: (_, _, _) => _placeholder(
                        Icons.cloud_off, 'Photo could not load'),
                  ),
          ),
          if (url.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
              child: Wrap(spacing: 12, children: [
                Text('${data!['attribution']}', style: small),
                InkWell(
                    onTap: () => _open(data['source_url']),
                    child: const Text('Source')),
                if ('${data['license_url'] ?? ''}'.isNotEmpty)
                  InkWell(
                      onTap: () => _open(data['license_url']),
                      child: const Text('License')),
              ]),
            ),
          child,
        ],
      ),
    );
  }
}
