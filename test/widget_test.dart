import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morow/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('App shows loading indicator on startup', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MorowApp());
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('App navigates to consent screen when no consent recorded', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MorowApp());
    await tester.pumpAndSettle();
    expect(find.text('Before you start'), findsOneWidget);
  });
}
