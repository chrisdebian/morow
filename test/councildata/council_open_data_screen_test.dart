import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morow/councildata/council_open_data_screen.dart';
import 'package:morow/councildata/council_open_data_service.dart';

class _FakeService implements CouncilOpenDataService {
  _FakeService(this._entries);

  final List<CouncilOpenDataEntry> _entries;

  @override
  Future<List<CouncilOpenDataEntry>> fetchEntries() async => _entries;
}

class _FailingService implements CouncilOpenDataService {
  @override
  Future<List<CouncilOpenDataEntry>> fetchEntries() async => [];
}

const _wiltshire = CouncilOpenDataEntry(
  name: 'Wiltshire',
  type: 'UTA',
  isOpen: true,
  statusNote: 'Data available under an open licence',
);
const _barnet = CouncilOpenDataEntry(
  name: 'Barnet',
  type: 'LBO',
  isOpen: false,
  statusNote: 'Not yet publicly available',
);

void main() {
  group('CouncilOpenDataScreen', () {
    testWidgets('shows all councils once loaded', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: CouncilOpenDataScreen(
            service: _FakeService([_wiltshire, _barnet]),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Wiltshire'), findsOneWidget);
      expect(find.text('Barnet'), findsOneWidget);
    });

    testWidgets('shows the open/closed count summary', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: CouncilOpenDataScreen(
            service: _FakeService([_wiltshire, _barnet]),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('1 of 2 authorities open'), findsOneWidget);
    });

    testWidgets('distinguishes open and closed councils by icon', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: CouncilOpenDataScreen(
            service: _FakeService([_wiltshire, _barnet]),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      expect(find.byIcon(Icons.radio_button_unchecked), findsOneWidget);
    });

    testWidgets('search filters the list by council name', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: CouncilOpenDataScreen(
            service: _FakeService([_wiltshire, _barnet]),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('council_search_field')),
        'wilt',
      );
      await tester.pumpAndSettle();

      expect(find.text('Wiltshire'), findsOneWidget);
      expect(find.text('Barnet'), findsNothing);
    });

    testWidgets('shows a message when search matches nothing', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: CouncilOpenDataScreen(
            service: _FakeService([_wiltshire, _barnet]),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('council_search_field')),
        'zzz',
      );
      await tester.pumpAndSettle();

      expect(find.text('No councils match your search.'), findsOneWidget);
    });

    testWidgets('shows an error state when no data loads', (tester) async {
      await tester.pumpWidget(
        MaterialApp(home: CouncilOpenDataScreen(service: _FailingService())),
      );
      await tester.pumpAndSettle();

      expect(find.text('Could not load council data.'), findsOneWidget);
    });
  });
}
