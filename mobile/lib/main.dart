
import 'package:flutter/material.dart';

import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'services/api_service.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await ApiService.instance.loadSession();

  runApp(const TravelMateApp());
}

class TravelMateApp extends StatefulWidget {
  const TravelMateApp({super.key});

  @override
  State<TravelMateApp> createState() => _TravelMateAppState();
}

class _TravelMateAppState extends State<TravelMateApp> {
  final ApiService _apiService = ApiService.instance;

  @override
  void initState() {
    super.initState();
    _apiService.authState.addListener(_handleAuthChange);
  }

  @override
  void dispose() {
    _apiService.authState.removeListener(_handleAuthChange);
    super.dispose();
  }

  void _handleAuthChange() {
    if (!mounted) return;

    if (!_apiService.authState.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;

        final navigator = Navigator.of(context);

        navigator.pushAndRemoveUntil(
          MaterialPageRoute(
            builder: (_) => const LoginScreen(),
          ),
          (route) => false,
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TravelMate',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: _apiService.isLoggedIn
          ? const HomeScreen()
          : const LoginScreen(),
    );
  }
}
