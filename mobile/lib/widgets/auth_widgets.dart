import 'package:flutter/material.dart';

import '../theme.dart';

/// App logo: rounded blue square with an icon, and the app name below.
class AppLogo extends StatelessWidget {
  final double size;
  final bool showName;
  const AppLogo({super.key, this.size = 72, this.showName = true});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: kPrimary,
            borderRadius: BorderRadius.circular(size * 0.28),
            boxShadow: const [
              BoxShadow(
                color: Color(0x401D4ED8),
                blurRadius: 20,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: Icon(Icons.travel_explore, color: Colors.white, size: size * 0.55),
        ),
        if (showName) ...[
          const SizedBox(height: 12),
          const Text(
            'TravelMate',
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w800,
              color: kNavy,
            ),
          ),
        ],
      ],
    );
  }
}

/// Page layout for login and sign-up: soft blue gradient at the top,
/// centered content that scrolls on small screens.
class AuthLayout extends StatelessWidget {
  final Widget child;
  final bool showBack;
  const AuthLayout({super.key, required this.child, this.showBack = false});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.center,
            colors: [Color(0xFFE3ECFF), Colors.white],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              if (showBack)
                Align(
                  alignment: Alignment.centerLeft,
                  child: IconButton(
                    icon: const Icon(Icons.arrow_back, color: kNavy),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                ),
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: child,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Small label shown above an input field.
class FieldLabel extends StatelessWidget {
  final String text;
  const FieldLabel(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(
          text,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: kNavy,
          ),
        ),
      ),
    );
  }
}

/// "or continue with" divider and the Google / Apple / Facebook buttons.
/// These are not connected to a backend yet, so [onTap] receives the name of
/// the provider and the screen shows a "coming soon" message.
class SocialLoginRow extends StatelessWidget {
  final void Function(String provider) onTap;
  const SocialLoginRow({super.key, required this.onTap});

  Widget _circle(IconData icon, Color color, String provider) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: InkResponse(
        onTap: () => onTap(provider),
        radius: 30,
        child: Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white,
            border: Border.all(color: const Color(0xFFE3E7EF)),
          ),
          child: Icon(icon, color: color, size: 28),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          children: [
            const Expanded(child: Divider()),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                'or continue with',
                style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
              ),
            ),
            const Expanded(child: Divider()),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _circle(Icons.g_mobiledata, const Color(0xFFEA4335), 'Google sign-in'),
            
          ],
        ),
      ],
    );
  }
}