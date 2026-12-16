import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:spore_hunt/spore_pack_importer.dart';
import 'package:test/test.dart';

void main() {
  group('SporePackManifest', () {
    test('parses valid bundle metadata and checksums', () {
      final manifest = SporePackManifest.fromJson(_manifestJson());

      expect(manifest.regionId, 'us-midwest');
      expect(manifest.packVersion, 1);
      expect(manifest.h3Resolution, 9);
      expect(manifest.totalCells, 2);
      expect(manifest.bbox, [41.95, -88.25, 42.05, -88.10]);
    });

    test('rejects unsafe region identifiers and malformed bounds', () {
      final unsafeRegion = _manifestJson()..['region_id'] = '../other';
      expect(
        () => SporePackManifest.fromJson(unsafeRegion),
        throwsA(isA<SporePackException>()),
      );

      final invalidBounds = _manifestJson()..['bbox'] = [1, 'bad', 3, 4];
      expect(
        () => SporePackManifest.fromJson(invalidBounds),
        throwsA(isA<SporePackException>()),
      );
    });
  });

  group('SporePackImporter', () {
    late Directory tempDir;
    late Directory packsDir;
    late File packFile;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('spore_pack_test_');
      packsDir = Directory('${tempDir.path}/installed');
      packFile = File('${tempDir.path}/region.sporepack');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('verifies and installs a pack with the expected outer checksum',
        () async {
      final bytes = _archiveBytes();
      await packFile.writeAsBytes(bytes);

      final imported = await SporePackImporter(packsRootDir: packsDir).importPack(
        packFile,
        expectedOuterSha256: sha256.convert(bytes).toString(),
      );

      expect(imported.manifest.regionId, 'us-midwest');
      expect(await File(imported.mapPmtilesPath).readAsString(), 'map data');
      expect(await File(imported.h3GridSqlitePath).readAsString(), 'grid data');
      expect(await File('${imported.directoryPath}/manifest.json').exists(), isTrue);

      final installed =
          await SporePackImporter(packsRootDir: packsDir).listInstalledPacks();
      expect(installed, hasLength(1));
      expect(installed.single.manifest.regionId, 'us-midwest');
    });

    test('rejects a bad outer checksum without installing files', () async {
      await packFile.writeAsBytes(_archiveBytes());

      await expectLater(
        SporePackImporter(packsRootDir: packsDir).importPack(
          packFile,
          expectedOuterSha256: _zeroHash(),
        ),
        throwsA(isA<SporePackException>()),
      );
      expect(await packsDir.exists(), isFalse);
    });

    test('rejects an inner checksum mismatch and removes staging data',
        () async {
      await packFile.writeAsBytes(_archiveBytes(corruptMapHash: true));

      await expectLater(
        SporePackImporter(packsRootDir: packsDir).importPack(packFile),
        throwsA(isA<SporePackException>()),
      );
      expect(await packsDir.list().isEmpty, isTrue);
    });

    test('rejects path traversal entries and removes staging data', () async {
      await packFile.writeAsBytes(_archiveBytes(extraName: '../escape'));

      await expectLater(
        SporePackImporter(packsRootDir: packsDir).importPack(packFile),
        throwsA(isA<SporePackException>()),
      );
      expect(await Directory('${tempDir.path}/escape').exists(), isFalse);
      expect(await packsDir.list().isEmpty, isTrue);
    });
  });
}

Map<String, dynamic> _manifestJson({bool corruptMapHash = false}) {
  final mapBytes = utf8.encode('map data');
  final gridBytes = utf8.encode('grid data');
  return {
    'format_version': 1,
    'region_id': 'us-midwest',
    'pack_version': 1,
    'h3_resolution': 9,
    'total_cells': 2,
    'total_weight': 3.5,
    'bbox': [41.95, -88.25, 42.05, -88.10],
    'files': {
      'map.pmtiles': {
        'sha256': corruptMapHash
            ? _zeroHash()
            : sha256.convert(mapBytes).toString(),
        'size_bytes': mapBytes.length,
      },
      'h3_grid.sqlite': {
        'sha256': sha256.convert(gridBytes).toString(),
        'size_bytes': gridBytes.length,
      },
    },
  };
}

List<int> _archiveBytes({String? extraName}) {
  final mapBytes = utf8.encode('map data');
  final gridBytes = utf8.encode('grid data');
  final manifestBytes = utf8.encode(jsonEncode(_manifestJson()));
  final archive = Archive()
    ..addFile(ArchiveFile('manifest.json', manifestBytes.length, manifestBytes))
    ..addFile(ArchiveFile('map.pmtiles', mapBytes.length, mapBytes))
    ..addFile(ArchiveFile('h3_grid.sqlite', gridBytes.length, gridBytes));
  if (extraName != null) {
    archive.addFile(ArchiveFile(extraName, 1, [0]));
  }
  return ZipEncoder().encode(archive);
}

String _zeroHash() => List.filled(64, '0').join();
