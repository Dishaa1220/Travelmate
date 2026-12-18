
import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:travelmate_app/main.dart';

void main() {
  testWidgets(
    'App starts on the login screen without layout overflow',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1.0;

      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const TravelMateApp());
      await tester.pumpAndSettle();

      expect(find.text('TravelMate'), findsOneWidget);
      expect(find.text('Welcome Back'), findsOneWidget);
      expect(find.text('Sign In'), findsOneWidget);
      expect(find.text('Email address'), findsOneWidget);
      expect(find.text('Password'), findsOneWidget);

      expect(tester.takeException(), isNull);
    },
  );
}
