import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

class SporePackException implements Exception {
  final String message;
  const SporePackException(this.message);

  @override
  String toString() => 'SporePackException: $message';
}

class SporePackFileEntry {
  final String sha256;
  final int sizeBytes;

  const SporePackFileEntry({
    required this.sha256,
    required this.sizeBytes,
  });

  factory SporePackFileEntry.fromJson(Map<String, dynamic> json) {
    final hash = json['sha256'];
    final size = json['size_bytes'];
    if (hash is! String || size is! int) {
      throw const SporePackException('Malformed file entry in manifest.json.');
    }
    return SporePackFileEntry(
      sha256: hash.toLowerCase(),
      sizeBytes: size,
    );
  }
}

class SporePackManifest {
  final int formatVersion;
  final String regionId;
  final int packVersion;
  final int h3Resolution;
  final int totalCells;
  final double totalWeight;
  final List<double>? bbox;
  final SporePackFileEntry mapFile;
  final SporePackFileEntry h3GridFile;

  const SporePackManifest({
    required this.formatVersion,
    required this.regionId,
    required this.packVersion,
    required this.h3Resolution,
    required this.totalCells,
    required this.totalWeight,
    required this.bbox,
    required this.mapFile,
    required this.h3GridFile,
  });

  factory SporePackManifest.fromJson(Map<String, dynamic> json) {
    final formatVersion = json['format_version'];
    final regionId = json['region_id'];
    final packVersion = json['pack_version'];
    final h3Resolution = json['h3_resolution'];
    final totalCells = json['total_cells'];
    final totalWeight = json['total_weight'];
    final files = json['files'];

    if (formatVersion != 1 ||
        regionId is! String ||
        regionId.isEmpty ||
        packVersion is! int ||
        h3Resolution is! int ||
        totalCells is! int ||
        totalCells <= 0 ||
        totalWeight is! num ||
        files is! Map<String, dynamic>) {
      throw const SporePackException('Invalid or unsupported manifest.json.');
    }

    if (!RegExp(r'^[a-z0-9][a-z0-9\-_]{0,63}$').hasMatch(regionId)) {
      throw SporePackException('Invalid region_id slug: $regionId');
    }

    final mapJson = files['map.pmtiles'];
    final h3Json = files['h3_grid.sqlite'];
    if (mapJson is! Map<String, dynamic> || h3Json is! Map<String, dynamic>) {
      throw const SporePackException(
        'manifest.json missing map.pmtiles or h3_grid.sqlite entries.',
      );
    }

    List<double>? parsedBbox;
    final bbox = json['bbox'];
    if (bbox != null) {
      if (bbox is! List || bbox.length != 4 || bbox.any((e) => e is! num)) {
        throw const SporePackException('Invalid bbox in manifest.json.');
      }
      parsedBbox = bbox.map((e) => (e as num).toDouble()).toList(growable: false);
    }

    return SporePackManifest(
      formatVersion: formatVersion,
      regionId: regionId,
      packVersion: packVersion,
      h3Resolution: h3Resolution,
      totalCells: totalCells,
      totalWeight: totalWeight.toDouble(),
      bbox: parsedBbox,
      mapFile: SporePackFileEntry.fromJson(mapJson),
      h3GridFile: SporePackFileEntry.fromJson(h3Json),
    );
  }
}

class ImportedSporePack {
  final SporePackManifest manifest;
  final String directoryPath;
  final String mapPmtilesPath;
  final String h3GridSqlitePath;

  const ImportedSporePack({
    required this.manifest,
    required this.directoryPath,
    required this.mapPmtilesPath,
    required this.h3GridSqlitePath,
  });
}

/// Offline `.sporepack` verifier and extractor.
class SporePackImporter {
  final Directory packsRootDir;

  SporePackImporter({required this.packsRootDir});

  /// Imports [sporepackFile], optionally verifying its outer archive SHA-256
  /// against [expectedOuterSha256], then verifies inner digests before install.
  Future<ImportedSporePack> importPack(
    File sporepackFile, {
    String? expectedOuterSha256,
  }) async {
    if (!await sporepackFile.exists()) {
      throw SporePackException('File not found: ${sporepackFile.path}');
    }

    if (expectedOuterSha256 != null && expectedOuterSha256.trim().isNotEmpty) {
      final actualOuter = await _sha256File(sporepackFile);
      final normalizedExpected =
          expectedOuterSha256.trim().split(RegExp(r'\s+')).first.toLowerCase();
      if (actualOuter != normalizedExpected) {
        throw SporePackException(
          'Outer .sporepack SHA-256 mismatch (expected $normalizedExpected, got $actualOuter).',
        );
      }
    }

    await packsRootDir.create(recursive: true);
    final stagingDir = await packsRootDir.createTemp('.staging_');

    final inputStream = InputFileStream(sporepackFile.path);
    try {
      final archive = ZipDecoder().decodeBuffer(inputStream);

      ArchiveFile? manifestEntry;
      ArchiveFile? mapEntry;
      ArchiveFile? h3Entry;

      for (final entry in archive.files) {
        if (!entry.isFile) continue;
        if (entry.name.contains('/') ||
            entry.name.contains('\\') ||
            entry.name.contains('..')) {
          throw SporePackException('Unsafe archive entry path: ${entry.name}');
        }
        switch (entry.name) {
          case 'manifest.json':
            if (manifestEntry != null) {
              throw const SporePackException('Duplicate manifest.json entry.');
            }
            manifestEntry = entry;
            break;
          case 'map.pmtiles':
            if (mapEntry != null) {
              throw const SporePackException('Duplicate map.pmtiles entry.');
            }
            mapEntry = entry;
            break;
          case 'h3_grid.sqlite':
            if (h3Entry != null) {
              throw const SporePackException('Duplicate h3_grid.sqlite entry.');
            }
            h3Entry = entry;
            break;
        }
      }

      if (manifestEntry == null || mapEntry == null || h3Entry == null) {
        throw const SporePackException(
          'Archive must contain manifest.json, map.pmtiles, and h3_grid.sqlite.',
        );
      }

      final manifestRaw = utf8.decode(manifestEntry.content as List<int>);
      final dynamic decodedJson = jsonDecode(manifestRaw);
      if (decodedJson is! Map<String, dynamic>) {
        throw const SporePackException('manifest.json root must be a JSON object.');
      }
      final manifest = SporePackManifest.fromJson(decodedJson);

      final stagedMap = File(p.join(stagingDir.path, 'map.pmtiles'));
      await _extractAndVerify(
        entry: mapEntry,
        destFile: stagedMap,
        expected: manifest.mapFile,
        label: 'map.pmtiles',
      );

      final stagedH3 = File(p.join(stagingDir.path, 'h3_grid.sqlite'));
      await _extractAndVerify(
        entry: h3Entry,
        destFile: stagedH3,
        expected: manifest.h3GridFile,
        label: 'h3_grid.sqlite',
      );

      final stagedManifest = File(p.join(stagingDir.path, 'manifest.json'));
      await stagedManifest.writeAsString(manifestRaw, flush: true);

      final targetDir = Directory(p.join(packsRootDir.path, manifest.regionId));
      if (await targetDir.exists()) {
        await targetDir.delete(recursive: true);
      }
      await stagingDir.rename(targetDir.path);

      return ImportedSporePack(
        manifest: manifest,
        directoryPath: targetDir.path,
        mapPmtilesPath: p.join(targetDir.path, 'map.pmtiles'),
        h3GridSqlitePath: p.join(targetDir.path, 'h3_grid.sqlite'),
      );
    } catch (e) {
      if (await stagingDir.exists()) {
        await stagingDir.delete(recursive: true);
      }
      if (e is SporePackException) rethrow;
      throw SporePackException('Failed to import .sporepack: $e');
    } finally {
      await inputStream.close();
    }
  }

  /// Lists installed regional packs with the expected files and valid manifests.
  Future<List<ImportedSporePack>> listInstalledPacks() async {
    if (!await packsRootDir.exists()) return const [];
    final results = <ImportedSporePack>[];

    await for (final entity in packsRootDir.list(followLinks: false)) {
      if (entity is! Directory) continue;
      final name = p.basename(entity.path);
      if (name.startsWith('.')) continue;

      final manifestFile = File(p.join(entity.path, 'manifest.json'));
      final mapFile = File(p.join(entity.path, 'map.pmtiles'));
      final h3File = File(p.join(entity.path, 'h3_grid.sqlite'));

      if (await manifestFile.exists() &&
          await mapFile.exists() &&
          await h3File.exists()) {
        try {
          final jsonMap =
              jsonDecode(await manifestFile.readAsString()) as Map<String, dynamic>;
          final manifest = SporePackManifest.fromJson(jsonMap);
          results.add(
            ImportedSporePack(
              manifest: manifest,
              directoryPath: entity.path,
              mapPmtilesPath: mapFile.path,
              h3GridSqlitePath: h3File.path,
            ),
          );
        } catch (_) {
          // Skip corrupted pack directories.
        }
      }
    }

    return results;
  }

  Future<void> _extractAndVerify({
    required ArchiveFile entry,
    required File destFile,
    required SporePackFileEntry expected,
    required String label,
  }) async {
    final outStream = OutputFileStream(destFile.path);
    try {
      entry.writeContent(outStream);
    } finally {
      await outStream.close();
    }

    final actualSize = await destFile.length();
    if (actualSize != expected.sizeBytes) {
      throw SporePackException(
        '$label size mismatch (expected ${expected.sizeBytes}B, got ${actualSize}B).',
      );
    }

    final actualHash = await _sha256File(destFile);
    if (actualHash != expected.sha256) {
      throw SporePackException(
        '$label SHA-256 mismatch (expected ${expected.sha256}, got $actualHash).',
      );
    }
  }

  static Future<String> _sha256File(File file) async {
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString().toLowerCase();
  }
}
