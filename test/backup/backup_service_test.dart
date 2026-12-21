import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:mocktail/mocktail.dart';
import 'package:morow/backup/backup_service.dart';
import 'package:morow/backup/backup_storage.dart';
import 'package:morow/onboarding/activity_profile_screen.dart';
import 'package:morow/walk/walk.dart';
import 'package:morow/walk/walk_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockWalkRepository extends Mock implements WalkRepository {}

class _MockBackupStorage extends Mock implements BackupStorage {}

Walk _walk({String id = '1', List<WalkPoint>? points, int? ownerId}) => Walk(
  id: id,
  ownerId: ownerId,
  activityType: ActivityType.walker,
  startedAt: DateTime(2026, 5, 28, 9),
  endedAt: DateTime(2026, 5, 28, 10, 30),
  points: points,
);

void main() {
  late _MockWalkRepository walkRepository;
  late _MockBackupStorage storage;
  late BackupService service;

  setUpAll(() {
    registerFallbackValue(_walk());
    registerFallbackValue(Uint8List(0));
    registerFallbackValue(<int>{});
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    walkRepository = _MockWalkRepository();
    storage = _MockBackupStorage();
    service = BackupService(walkRepository: walkRepository, storage: storage);
  });

  group('isConfigured', () {
    test('false when no folder has ever been configured', () async {
      expect(await service.isConfigured(), isFalse);
      // Storage should never even be asked — nothing stored yet.
      verifyNever(() => storage.hasConfiguredFolder(any()));
    });

    test("checks the stored folder's live grant, not just presence", () async {
      when(storage.pickFolder).thenAnswer((_) async => 'content://tree/abc');
      await service.configureFolder();

      when(
        () => storage.hasConfiguredFolder('content://tree/abc'),
      ).thenAnswer((_) async => true);
      expect(await service.isConfigured(), isTrue);
    });

    test(
      'false if the grant has been revoked even though a folder was '
      "previously configured (the reinstall case — see BackupService's "
      'class doc)',
      () async {
        when(storage.pickFolder).thenAnswer((_) async => 'content://tree/abc');
        await service.configureFolder();

        when(
          () => storage.hasConfiguredFolder('content://tree/abc'),
        ).thenAnswer((_) async => false);
        expect(await service.isConfigured(), isFalse);
      },
    );
  });

  group('configureFolder', () {
    test('stores the picked URI and returns true', () async {
      when(storage.pickFolder).thenAnswer((_) async => 'content://tree/abc');

      final result = await service.configureFolder();

      expect(result, isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('backup_folder_uri'), 'content://tree/abc');
    });

    test(
      'returns false and stores nothing if the user cancels the picker',
      () async {
        when(storage.pickFolder).thenAnswer((_) async => null);

        final result = await service.configureFolder();

        expect(result, isFalse);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString('backup_folder_uri'), isNull);
      },
    );
  });

  test('disconnectFolder forgets the stored URI', () async {
    when(storage.pickFolder).thenAnswer((_) async => 'content://tree/abc');
    await service.configureFolder();

    await service.disconnectFolder();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('backup_folder_uri'), isNull);
  });

  group('writeBackupIfConfigured', () {
    test(
      'does nothing if no folder is configured — no error, no storage call',
      () async {
        await service.writeBackupIfConfigured();
        verifyNever(() => storage.writeFile(any(), any(), any()));
      },
    );

    test(
      'writes an encoded snapshot of every local walk when configured',
      () async {
        when(storage.pickFolder).thenAnswer((_) async => 'content://tree/abc');
        await service.configureFolder();

        final walk = _walk(
          ownerId: 42,
          points: [
            WalkPoint(
              position: const LatLng(51.46, -2.10),
              timestamp: DateTime(2026, 5, 28, 9, 5),
            ),
          ],
        );
        when(
          () => walkRepository.listAllWalks(),
        ).thenAnswer((_) async => [walk]);
        when(() => walkRepository.loadWalkedWaysByOwner()).thenAnswer(
          (_) async => {
            42: {111, 222},
            Walk.unknownOwner: {222, 333},
          },
        );
        when(
          () => storage.writeFile(
            'content://tree/abc',
            BackupService.backupFileName,
            any(),
          ),
        ).thenAnswer((_) async {});

        await service.writeBackupIfConfigured();

        final captured =
            verify(
                  () => storage.writeFile(
                    'content://tree/abc',
                    BackupService.backupFileName,
                    captureAny(),
                  ),
                ).captured.single
                as Uint8List;
        final decoded =
            jsonDecode(utf8.decode(captured)) as Map<String, dynamic>;
        final walks = decoded['walks'] as List<dynamic>;
        expect(decoded['schema'], 3);
        expect(walks, hasLength(1));
        expect((walks.single as Map<String, dynamic>)['id'], '1');
        expect((walks.single as Map<String, dynamic>)['owner_id'], 42);
        // Still written, so an older MOROW can restore this file.
        expect(decoded['walked_way_ids'], unorderedEquals([111, 222, 333]));
        expect(decoded['walked_ways_by_owner'], {
          '42': [111, 222],
          '0': [222, 333],
        });
      },
    );
  });

  group('readBackupFrom', () {
    test('returns null if no backup file exists in the given folder', () async {
      when(
        () => storage.readFile(
          'content://tree/xyz',
          BackupService.backupFileName,
        ),
      ).thenAnswer((_) async => null);

      expect(await service.readBackupFrom('content://tree/xyz'), isNull);
    });

    test(
      'decodes walks from a real backup file, independent of the '
      'configured folder',
      () async {
        final bytes = Uint8List.fromList(
          utf8.encode(
            jsonEncode({
              'schema': 2,
              'exported_at': '2026-07-14T12:00:00.000',
              'walks': [_walk().toJson()],
              'walked_way_ids': <int>[],
            }),
          ),
        );
        when(
          () => storage.readFile(
            'content://tree/xyz',
            BackupService.backupFileName,
          ),
        ).thenAnswer((_) async => bytes);

        final backup = await service.readBackupFrom('content://tree/xyz');

        expect(backup!.walks, hasLength(1));
        expect(backup.walks.single.id, '1');
      },
    );

    test('an older backup has paths with no owner recorded', () async {
      final bytes = Uint8List.fromList(
        utf8.encode(
          jsonEncode({
            'schema': 2,
            'walks': <dynamic>[],
            'walked_way_ids': [111, 222, 333],
          }),
        ),
      );
      when(
        () => storage.readFile(
          'content://tree/xyz',
          BackupService.backupFileName,
        ),
      ).thenAnswer((_) async => bytes);

      final backup = await service.readBackupFrom('content://tree/xyz');

      expect(backup!.walkedWays, {
        null: {111, 222, 333},
      });
    });

    test('decodes who each walk and path belongs to', () async {
      final bytes = Uint8List.fromList(
        utf8.encode(
          jsonEncode({
            'schema': 3,
            'walks': [
              _walk(ownerId: 42).toJson(),
              _walk(id: '2').toJson(),
              _walk(id: '3').toJson()..remove('owner_id'),
            ],
            'walked_way_ids': [111, 222],
            'walked_ways_by_owner': {
              '42': [111],
              '0': [222],
            },
          }),
        ),
      );
      when(
        () => storage.readFile(
          'content://tree/xyz',
          BackupService.backupFileName,
        ),
      ).thenAnswer((_) async => bytes);

      final backup = await service.readBackupFrom('content://tree/xyz');

      expect(
        backup!.walks.map((w) => w.ownerId),
        [42, Walk.unknownOwner, null],
        reason: 'known, known to be unknown, and an older backup',
      );
      expect(backup.walkedWays, {
        42: {111},
        Walk.unknownOwner: {222},
      });
    });

    test(
      'defaults walked_way_ids to empty for a schema-1 backup written '
      'before that field existed — old backups still restore cleanly',
      () async {
        final bytes = Uint8List.fromList(
          utf8.encode(
            jsonEncode({
              'schema': 1,
              'walks': [_walk().toJson()],
              // deliberately no 'walked_way_ids' key
            }),
          ),
        );
        when(
          () => storage.readFile(
            'content://tree/xyz',
            BackupService.backupFileName,
          ),
        ).thenAnswer((_) async => bytes);

        final backup = await service.readBackupFrom('content://tree/xyz');

        expect(backup!.walks, hasLength(1));
        expect(backup.walkedWays, isEmpty);
      },
    );
  });

  group('readBackupFromConfiguredFolder', () {
    test('returns null if no folder is configured at all', () async {
      expect(await service.readBackupFromConfiguredFolder(), isNull);
      verifyNever(() => storage.readFile(any(), any()));
    });

    test(
      "reads from the configured folder's URI without the caller "
      'needing to know it',
      () async {
        when(
          storage.pickFolder,
        ).thenAnswer((_) async => 'content://tree/abc');
        await service.configureFolder();

        final bytes = Uint8List.fromList(
          utf8.encode(
            jsonEncode({
              'schema': 2,
              'walks': [_walk().toJson()],
              'walked_way_ids': <int>[],
            }),
          ),
        );
        when(
          () => storage.readFile(
            'content://tree/abc',
            BackupService.backupFileName,
          ),
        ).thenAnswer((_) async => bytes);

        final backup = await service.readBackupFromConfiguredFolder();

        expect(backup!.walks, hasLength(1));
      },
    );
  });

  group('pickFolderAndCheckForBackup', () {
    test(
      'pickedFolder is false, walks is null, if the user cancels the picker',
      () async {
        when(storage.pickFolder).thenAnswer((_) async => null);

        final result = await service.pickFolderAndCheckForBackup();

        expect(result.pickedFolder, isFalse);
        expect(result.walks, isNull);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString('backup_folder_uri'), isNull);
      },
    );

    test(
      'pickedFolder is true but walks is null when the folder has no '
      'backup file — distinct from cancelling, per the class doc on '
      'this method',
      () async {
        when(storage.pickFolder).thenAnswer((_) async => 'content://tree/new');
        when(
          () => storage.readFile(
            'content://tree/new',
            BackupService.backupFileName,
          ),
        ).thenAnswer((_) async => null);

        final result = await service.pickFolderAndCheckForBackup();

        expect(result.pickedFolder, isTrue);
        expect(result.walks, isNull);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString('backup_folder_uri'), 'content://tree/new');
      },
    );

    test(
      'persists the folder and returns decoded walks when a backup '
      'exists there',
      () async {
        when(storage.pickFolder).thenAnswer((_) async => 'content://tree/new');
        final bytes = Uint8List.fromList(
          utf8.encode(
            jsonEncode({
              'schema': 1,
              'walks': [_walk().toJson()],
            }),
          ),
        );
        when(
          () => storage.readFile(
            'content://tree/new',
            BackupService.backupFileName,
          ),
        ).thenAnswer((_) async => bytes);

        final result = await service.pickFolderAndCheckForBackup();

        expect(result.pickedFolder, isTrue);
        expect(result.walks, hasLength(1));
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString('backup_folder_uri'), 'content://tree/new');
      },
    );
  });

  group('shouldCheckForRestorableBackup', () {
    test('true when the local walk database is empty', () async {
      when(() => walkRepository.listAllWalks()).thenAnswer((_) async => []);
      expect(await service.shouldCheckForRestorableBackup(), isTrue);
    });

    test('false when local walks already exist', () async {
      when(
        () => walkRepository.listAllWalks(),
      ).thenAnswer((_) async => [_walk()]);
      expect(await service.shouldCheckForRestorableBackup(), isFalse);
    });
  });

  group('restoreWalks', () {
    setUp(() {
      when(
        () => walkRepository.addWalkedWayIds(
          any(),
          ownerId: any(named: 'ownerId'),
        ),
      ).thenAnswer((_) async {});
    });

    test('saves every walk when the local database is empty', () async {
      when(() => walkRepository.listAllWalks()).thenAnswer((_) async => []);
      when(() => walkRepository.saveWalk(any())).thenAnswer((_) async {});

      final restored = await service.restoreWalks([_walk(), _walk(id: '2')]);

      expect(restored, 2);
      verify(() => walkRepository.saveWalk(any())).called(2);
    });

    test(
      'skips walks whose id already exists locally, and is safe to call twice '
      '(idempotent restore, matching the PillarPoint full-backup precedent)',
      () async {
        when(
          () => walkRepository.listAllWalks(),
        ).thenAnswer((_) async => [_walk()]);
        when(() => walkRepository.saveWalk(any())).thenAnswer((_) async {});

        final restored = await service.restoreWalks([
          _walk(),
          _walk(id: '2'),
        ]);

        expect(restored, 1);
        final saved = verify(
          () => walkRepository.saveWalk(captureAny()),
        ).captured;
        expect(saved, hasLength(1));
        expect((saved.single as Walk).id, '2');
      },
    );

    test(
      "passes each owner's paths through to WalkRepository.addWalkedWayIds, "
      'unconditionally (no existence check — recording an already-known '
      'way id is a no-op by design)',
      () async {
        when(() => walkRepository.listAllWalks()).thenAnswer((_) async => []);
        when(() => walkRepository.saveWalk(any())).thenAnswer((_) async {});

        await service.restoreWalks(
          [],
          walkedWays: {
            42: {111, 222},
            null: {333},
          },
        );

        verify(
          () => walkRepository.addWalkedWayIds({111, 222}, ownerId: 42),
        ).called(1);
        verify(() => walkRepository.addWalkedWayIds({333})).called(1);
      },
    );

    test('records no paths when not provided', () async {
      when(() => walkRepository.listAllWalks()).thenAnswer((_) async => []);

      await service.restoreWalks([]);

      verifyNever(
        () => walkRepository.addWalkedWayIds(
          any(),
          ownerId: any(named: 'ownerId'),
        ),
      );
    });
  });
}
