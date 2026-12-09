import 'package:all_commerce/core/utils/auth_error_mapper.dart';
import 'package:all_commerce/features/catalog/presentation/view_models/catalog_providers.dart';
import 'package:all_commerce/features/product_upload/data/models/product_input.dart';
import 'package:all_commerce/features/product_upload/data/services/csv_product_parser.dart';
import 'package:all_commerce/features/product_upload/presentation/view_models/product_upload_controller.dart';
import 'package:all_commerce/features/store/presentation/view_models/owner_products_providers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A picked CSV file already decoded to text.
class PickedCsv {
  const PickedCsv({required this.name, required this.text});

  final String name;
  final String text;
}

/// The picked file isn't a supported CSV/TXT file.
class CsvPickException implements Exception {
  const CsvPickException(this.message);

  final String message;
}

/// Accepts only names ending in `.csv` or `.txt` (case-insensitive).
bool isSupportedCsvFileName(String name) {
  final String lower = name.toLowerCase();
  return lower.endsWith('.csv') || lower.endsWith('.txt');
}

/// File-picking seam (fakeable in tests).
abstract class CsvFileService {
  Future<PickedCsv?> pick();
}

class FilePickerCsvFileService implements CsvFileService {
  FilePickerCsvFileService({bool? isWeb, TargetPlatform? platform})
    : isWeb = isWeb ?? kIsWeb,
      platform = platform ?? defaultTargetPlatform;

  final bool isWeb;
  final TargetPlatform platform;

  /// On Android/iOS (web or native) the picker filters by MIME type and
  /// `.csv` maps to `text/comma-separated-values`, which the OS pickers
  /// don't match — files show greyed out. On mobile we pick unfiltered
  /// and validate the extension ourselves.
  @visibleForTesting
  static bool usesUnfilteredPicker({
    required bool isWeb,
    required TargetPlatform platform,
  }) => platform == TargetPlatform.android || platform == TargetPlatform.iOS;

  @override
  Future<PickedCsv?> pick() async {
    final bool unfiltered = usesUnfilteredPicker(
      isWeb: isWeb,
      platform: platform,
    );
    final PlatformFile? file = await FilePicker.pickFile(
      type: unfiltered ? FileType.any : FileType.custom,
      allowedExtensions: unfiltered ? null : const <String>['csv', 'txt'],
    );
    if (file == null) return null;
    if (!isSupportedCsvFileName(file.name)) {
      throw const CsvPickException(
        'Elegí un archivo .csv o .txt '
        '(exportado desde Excel o Google Sheets)',
      );
    }
    final Uint8List bytes = await file.readAsBytes();
    return PickedCsv(name: file.name, text: decodeCsvBytes(bytes));
  }
}

final Provider<CsvFileService> csvFileServiceProvider =
    Provider<CsvFileService>((Ref ref) => FilePickerCsvFileService());

class CsvImportState {
  const CsvImportState({
    this.fileName,
    this.table,
    this.mapping = const <CsvProductField, int>{},
    this.rows = const <CsvImportRow>[],
    this.showOnlyErrors = false,
    this.importing = false,
    this.error,
    this.importedCount,
  });

  final String? fileName;
  final CsvTable? table;
  final Map<CsvProductField, int> mapping;
  final List<CsvImportRow> rows;
  final bool showOnlyErrors;
  final bool importing;
  final String? error;
  final int? importedCount;

  List<CsvImportRow> get validRows =>
      rows.where((CsvImportRow r) => r.isValid).toList();

  int get invalidCount => rows.length - validRows.length;

  bool get mappingComplete =>
      mapping.containsKey(CsvProductField.title) &&
      mapping.containsKey(CsvProductField.price);

  CsvImportState copyWith({
    String? Function()? fileName,
    CsvTable? Function()? table,
    Map<CsvProductField, int>? mapping,
    List<CsvImportRow>? rows,
    bool? showOnlyErrors,
    bool? importing,
    String? Function()? error,
    int? Function()? importedCount,
  }) {
    return CsvImportState(
      fileName: fileName != null ? fileName() : this.fileName,
      table: table != null ? table() : this.table,
      mapping: mapping ?? this.mapping,
      rows: rows ?? this.rows,
      showOnlyErrors: showOnlyErrors ?? this.showOnlyErrors,
      importing: importing ?? this.importing,
      error: error != null ? error() : this.error,
      importedCount: importedCount != null
          ? importedCount()
          : this.importedCount,
    );
  }
}

final csvImportControllerProvider =
    NotifierProvider.autoDispose<CsvImportController, CsvImportState>(
      CsvImportController.new,
    );

class CsvImportController extends Notifier<CsvImportState> {
  @override
  CsvImportState build() => const CsvImportState();

  Future<void> pickFile() async {
    try {
      final PickedCsv? picked = await ref.read(csvFileServiceProvider).pick();
      if (picked == null || !ref.mounted) return;
      loadText(picked.name, picked.text);
    } on CsvPickException catch (e) {
      if (ref.mounted) {
        state = state.copyWith(error: () => e.message);
      }
    }
  }

  void loadText(String name, String text) {
    try {
      final CsvTable table = parseCsv(text);
      final Map<CsvProductField, int> mapping = autoMapColumns(table.headers);
      state = CsvImportState(
        fileName: name,
        table: table,
        mapping: mapping,
        rows: buildImportRows(table, mapping),
      );
    } on CsvFormatException catch (e) {
      state = CsvImportState(fileName: name, error: e.message);
    }
  }

  /// Assigns a column to [field] (or clears it with null) and rebuilds the
  /// preview rows. A column already used by another field is moved, so two
  /// fields never share a column.
  void setMapping(CsvProductField field, int? column) {
    final CsvTable? table = state.table;
    if (table == null) return;
    final Map<CsvProductField, int> mapping = Map<CsvProductField, int>.of(
      state.mapping,
    );
    if (column == null) {
      mapping.remove(field);
    } else {
      mapping.removeWhere((CsvProductField f, int c) => c == column);
      mapping[field] = column;
    }
    state = state.copyWith(
      mapping: mapping,
      rows: buildImportRows(table, mapping),
      error: () => null,
    );
  }

  void updateRow(String id, CsvImportRow updated) {
    state = state.copyWith(
      rows: <CsvImportRow>[
        for (final CsvImportRow r in state.rows)
          if (r.id == id) updated else r,
      ],
    );
  }

  void removeRow(String id) {
    state = state.copyWith(
      rows: state.rows.where((CsvImportRow r) => r.id != id).toList(),
    );
  }

  void toggleShowOnlyErrors() {
    state = state.copyWith(showOnlyErrors: !state.showOnlyErrors);
  }

  /// Clears the whole import (no repository calls).
  void reset() => state = const CsvImportState();

  /// Imports every valid row as a paused product in one atomic insert.
  /// Returns true when the products were created.
  Future<bool> importValid({
    required String tenantId,
    required int remainingSlots,
  }) async {
    final List<CsvImportRow> valid = state.validRows;
    if (valid.isEmpty) {
      state = state.copyWith(error: () => 'No hay filas válidas para importar');
      return false;
    }
    if (valid.length > remainingSlots) {
      state = state.copyWith(
        error: () =>
            'Tu plan permite $remainingSlots productos más y '
            'querés importar ${valid.length}. Quitá filas o mejorá tu plan.',
      );
      return false;
    }

    // KeepAlive + ref.mounted: the import runs while the view may unmount
    // (autoDispose provider), same pattern as OwnerInventoryController._run.
    final link = ref.keepAlive();
    state = state.copyWith(importing: true, error: () => null);
    try {
      final List<ProductInput> inputs = <ProductInput>[
        for (final CsvImportRow r in valid) r.toInput(),
      ];
      final int created = await ref
          .read(productRepositoryProvider)
          .createMany(inputs, tenantId);
      if (!ref.mounted) return true;
      state = state.copyWith(importing: false, importedCount: () => created);
      ref.invalidate(ownerProductsProvider(tenantId));
      ref.invalidate(catalogProductsProvider(tenantId));
      return true;
    } catch (e) {
      if (ref.mounted) {
        state = state.copyWith(
          importing: false,
          error: () =>
              'No se importó ningún producto. ${AuthErrorMapper.toMessage(e)}',
        );
      }
      return false;
    } finally {
      link.close();
    }
  }
}
