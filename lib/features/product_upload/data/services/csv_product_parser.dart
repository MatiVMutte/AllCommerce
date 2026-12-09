import 'dart:convert';
import 'dart:typed_data';

import 'package:all_commerce/core/constants/categories.dart';
import 'package:all_commerce/core/utils/text_utils.dart';
import 'package:all_commerce/features/product_upload/data/models/product_input.dart';

/// Maximum data rows accepted in one CSV import.
const int kCsvImportMaxRows = 500;

/// Decodes CSV bytes: UTF-8 (BOM stripped), falling back to Latin-1 for
/// Excel exports saved in Windows-1252.
String decodeCsvBytes(Uint8List bytes) {
  Uint8List data = bytes;
  if (data.length >= 3 &&
      data[0] == 0xEF &&
      data[1] == 0xBB &&
      data[2] == 0xBF) {
    data = Uint8List.sublistView(data, 3);
  }
  try {
    return utf8.decode(data);
  } on FormatException {
    return latin1.decode(data);
  }
}

/// Thrown when the file cannot be interpreted as a products CSV.
class CsvFormatException implements Exception {
  const CsvFormatException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// One parsed record; [line] is the 1-based physical line where it starts
/// (the header is line 1), so errors can read "Fila 7".
class CsvRecord {
  const CsvRecord({required this.line, required this.cells});

  final int line;
  final List<String> cells;
}

class CsvTable {
  const CsvTable({required this.headers, required this.rows});

  final List<String> headers;
  final List<CsvRecord> rows;
}

/// RFC4180-ish CSV parser: quoted fields, `""` escapes, delimiter and
/// newlines inside quotes, `\r\n`/`\n`/`\r` line endings. The delimiter is
/// detected per file among `;`, `,` and `\t` by counting occurrences outside
/// quotes in the first record (ties prefer `;`, then `,`).
CsvTable parseCsv(String text) {
  String input = text;
  if (input.startsWith('\uFEFF')) input = input.substring(1);
  if (input.trim().isEmpty) {
    throw const CsvFormatException('El archivo está vacío');
  }

  final List<_RawRecord> raw = _scanRecords(input);
  // Drop records that are entirely empty (blank lines anywhere).
  final List<_RawRecord> records = raw
      .where((r) => r.cells.any((c) => c.trim().isNotEmpty))
      .toList();
  if (records.isEmpty) {
    throw const CsvFormatException('El archivo está vacío');
  }

  final List<String> headers = records.first.cells
      .map((String c) => c.trim())
      .toList();
  if (headers.isEmpty || headers.every((h) => h.isEmpty)) {
    throw const CsvFormatException('No encontramos una fila de encabezados');
  }

  final List<_RawRecord> data = records.sublist(1);
  if (data.isEmpty) {
    throw const CsvFormatException('El archivo no tiene filas de productos');
  }
  if (data.length > kCsvImportMaxRows) {
    throw const CsvFormatException(
      'El archivo tiene más de $kCsvImportMaxRows filas. Dividilo '
      'en varios archivos e importalos de a uno.',
    );
  }

  final List<CsvRecord> rows = <CsvRecord>[
    for (final _RawRecord r in data)
      CsvRecord(line: r.line, cells: _fitCells(r.cells, headers.length)),
  ];
  return CsvTable(headers: headers, rows: rows);
}

class _RawRecord {
  const _RawRecord(this.line, this.cells);

  final int line;
  final List<String> cells;
}

/// Two passes: first locate the end of the first record (first newline
/// outside quotes) and pick the delimiter by counting outside-quote
/// occurrences of `;`, `,` and `\t` in it; then split every record with
/// that delimiter, tracking physical line numbers (including newlines
/// inside quoted fields) for "Fila N" error messages.
List<_RawRecord> _scanRecords(String input) {
  // Pass 1: raw text of the first record.
  int firstEnd = input.length;
  bool q = false;
  for (int i = 0; i < input.length; i++) {
    final String ch = input[i];
    if (q) {
      if (ch == '"') {
        if (i + 1 < input.length && input[i + 1] == '"') {
          i++;
        } else {
          q = false;
        }
      }
      continue;
    }
    if (ch == '"') {
      q = true;
    } else if (ch == '\r' || ch == '\n') {
      firstEnd = i;
      break;
    }
  }
  final String delimiter = _pickDelimiter(input.substring(0, firstEnd));

  // Pass 2: split records/cells with the chosen delimiter.
  final List<_RawRecord> records = <_RawRecord>[];
  final StringBuffer cell = StringBuffer();
  List<String> cells = <String>[];
  bool inQuotes = false;
  int line = 1;
  int recordLine = 1;
  int i = 0;

  void flushCell() {
    cells.add(cell.toString());
    cell.clear();
  }

  void flushRecord() {
    flushCell();
    records.add(_RawRecord(recordLine, cells));
    cells = <String>[];
  }

  void consumeNewline() {
    if (input[i] == '\r' && i + 1 < input.length && input[i + 1] == '\n') {
      i++;
    }
    line++;
  }

  while (i < input.length) {
    final String ch = input[i];
    if (inQuotes) {
      if (ch == '"') {
        if (i + 1 < input.length && input[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          inQuotes = false;
        }
      } else {
        if (ch == '\r' || ch == '\n') {
          // Newline inside a quoted field: part of the cell text and a
          // physical line for error reporting.
          consumeNewline();
          cell.write('\n');
          i++;
          continue;
        }
        cell.write(ch);
      }
      i++;
      continue;
    }

    if (ch == '"') {
      inQuotes = true;
    } else if (ch == delimiter) {
      flushCell();
    } else if (ch == '\r' || ch == '\n') {
      consumeNewline();
      flushRecord();
      recordLine = line;
    } else {
      cell.write(ch);
    }
    i++;
  }
  flushRecord();
  return records;
}

/// Picks the delimiter for a raw record text (outside-quote counts;
/// ties prefer `;`, then `,`).
String _pickDelimiter(String recordText) {
  int semi = 0, comma = 0, tab = 0;
  bool q = false;
  for (int j = 0; j < recordText.length; j++) {
    final String ch = recordText[j];
    if (q) {
      if (ch == '"') {
        if (j + 1 < recordText.length && recordText[j + 1] == '"') {
          j++;
        } else {
          q = false;
        }
      }
      continue;
    }
    if (ch == '"') {
      q = true;
    } else if (ch == ';') {
      semi++;
    } else if (ch == ',') {
      comma++;
    } else if (ch == '\t') {
      tab++;
    }
  }
  if (semi >= comma && semi >= tab && semi > 0) return ';';
  if (comma >= semi && comma >= tab && comma > 0) return ',';
  if (tab > 0) return '\t';
  return ';';
}

List<String> _fitCells(List<String> cells, int length) {
  final List<String> trimmed = cells.map((c) => c.trim()).toList();
  if (trimmed.length == length) return trimmed;
  if (trimmed.length > length) return trimmed.sublist(0, length);
  return <String>[...trimmed, for (int i = trimmed.length; i < length; i++) ''];
}

/// Mappable product fields for the CSV import.
enum CsvProductField {
  title,
  price,
  category,
  description,
  sku,
  stock,
  compareAtPrice,
}

extension CsvProductFieldInfo on CsvProductField {
  String get label => switch (this) {
    CsvProductField.title => 'Nombre*',
    CsvProductField.price => 'Precio*',
    CsvProductField.category => 'Categoría',
    CsvProductField.description => 'Descripción',
    CsvProductField.sku => 'SKU / código',
    CsvProductField.stock => 'Stock',
    CsvProductField.compareAtPrice => 'Precio anterior (tachado)',
  };

  bool get required =>
      this == CsvProductField.title || this == CsvProductField.price;

  List<String> get aliases => switch (this) {
    CsvProductField.title => const <String>[
      'nombre',
      'titulo',
      'producto',
      'nombre del producto',
      'articulo',
      'title',
      'name',
      'product',
    ],
    CsvProductField.price => const <String>[
      'precio',
      'precio venta',
      'precio de venta',
      'precio unitario',
      'price',
      'importe',
      'valor',
    ],
    CsvProductField.category => const <String>[
      'categoria',
      'rubro',
      'category',
      'tipo',
    ],
    CsvProductField.description => const <String>[
      'descripcion',
      'detalle',
      'description',
    ],
    CsvProductField.sku => const <String>[
      'sku',
      'codigo',
      'cod',
      'codigo de barras',
      'code',
      'barcode',
    ],
    CsvProductField.stock => const <String>[
      'stock',
      'cantidad',
      'existencia',
      'inventario',
      'qty',
      'quantity',
    ],
    CsvProductField.compareAtPrice => const <String>[
      'precio anterior',
      'precio lista',
      'precio tachado',
      'precio original',
      'compare at price',
      'precio sin descuento',
    ],
  };
}

/// Normalizes a header for matching: lowercase, no accents, single spaces.
String normalizeCsvHeader(String raw) {
  final String lower = removeDiacritics(raw.toLowerCase());
  return lower.replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
}

/// Maps each field to a column index by exact normalized alias match.
/// A column is never assigned to two fields.
Map<CsvProductField, int> autoMapColumns(List<String> headers) {
  final Map<CsvProductField, int> mapping = <CsvProductField, int>{};
  final Set<int> used = <int>{};
  for (final CsvProductField field in CsvProductField.values) {
    for (int i = 0; i < headers.length; i++) {
      if (used.contains(i)) continue;
      if (field.aliases.contains(normalizeCsvHeader(headers[i]))) {
        mapping[field] = i;
        used.add(i);
        break;
      }
    }
  }
  return mapping;
}

/// Parses numbers like "$ 1.234,50" (es-AR), "1,500", "12.50" or "abc".
/// When both separators appear, the LAST one is decimal; when only one kind
/// appears, it is decimal unless repeated or followed by exactly 3 digits.
double? parseLocalizedNumber(String raw) {
  String s = raw.trim();
  s = s
      .replaceAll('ARS', '')
      .replaceAll('\$', '')
      .replaceAll(' ', '')
      .replaceAll(' ', '')
      .trim();
  if (s.isEmpty) return null;
  final bool negative = s.startsWith('-');
  if (negative) s = s.substring(1);
  if (s.isEmpty) return null;

  final int lastDot = s.lastIndexOf('.');
  final int lastComma = s.lastIndexOf(',');
  String normalized;
  if (lastDot >= 0 && lastComma >= 0) {
    final String decimalSep = lastDot > lastComma ? '.' : ',';
    final String thousandsSep = decimalSep == '.' ? ',' : '.';
    normalized = s.replaceAll(thousandsSep, '').replaceAll(decimalSep, '.');
  } else if (lastDot >= 0 || lastComma >= 0) {
    final String sep = lastDot >= 0 ? '.' : ',';
    final int occurrences = sep.allMatches(s).length;
    final String fraction = s.substring(s.lastIndexOf(sep) + 1);
    if (occurrences > 1 || fraction.length == 3) {
      normalized = s.replaceAll(sep, ''); // thousands separator
    } else {
      normalized = s.replaceAll(sep, '.');
    }
  } else {
    normalized = s;
  }
  final double? value = double.tryParse(normalized);
  if (value == null) return null;
  return negative ? -value : value;
}

/// One editable preview row of the import.
class CsvImportRow {
  const CsvImportRow({
    required this.id,
    required this.line,
    required this.title,
    required this.price,
    required this.category,
    required this.description,
    required this.sku,
    required this.stock,
    required this.compareAtPrice,
  });

  final String id;
  final int line;
  final String title;
  final String price;
  final String category;
  final String description;
  final String sku;
  final String stock;
  final String compareAtPrice;

  CsvImportRow copyWith({
    String? title,
    String? price,
    String? category,
    String? description,
    String? sku,
    String? stock,
    String? compareAtPrice,
  }) {
    return CsvImportRow(
      id: id,
      line: line,
      title: title ?? this.title,
      price: price ?? this.price,
      category: category ?? this.category,
      description: description ?? this.description,
      sku: sku ?? this.sku,
      stock: stock ?? this.stock,
      compareAtPrice: compareAtPrice ?? this.compareAtPrice,
    );
  }

  List<String> get errors {
    final List<String> errors = <String>[];
    final String name = title.trim();
    if (name.isEmpty) {
      errors.add('Falta el nombre');
    } else if (name.length < 2) {
      errors.add('El nombre es muy corto (mínimo 2 letras)');
    } else if (name.length > 120) {
      errors.add('El nombre supera 120 caracteres');
    }

    final double? parsedPrice = parseLocalizedNumber(price);
    if (price.trim().isEmpty) {
      errors.add('Falta el precio');
    } else if (parsedPrice == null) {
      errors.add('Precio inválido: "$price"');
    } else if (parsedPrice <= 0) {
      errors.add('El precio tiene que ser mayor a 0');
    }

    final String stockRaw = stock.trim();
    double? parsedStock;
    if (stockRaw.isNotEmpty) {
      parsedStock = parseLocalizedNumber(stockRaw);
      if (parsedStock == null) {
        errors.add('Stock inválido: "$stock"');
      } else if (parsedStock < 0) {
        errors.add('El stock no puede ser negativo');
      }
    }

    final String compareRaw = compareAtPrice.trim();
    if (compareRaw.isNotEmpty) {
      final double? parsedCompare = parseLocalizedNumber(compareRaw);
      if (parsedCompare == null) {
        errors.add('Precio anterior inválido');
      } else if (parsedPrice != null &&
          parsedPrice > 0 &&
          parsedCompare <= parsedPrice) {
        errors.add('El precio anterior tiene que ser mayor al precio');
      }
    }

    if (category.trim().length > 60) {
      errors.add('La categoría supera 60 caracteres');
    }
    return errors;
  }

  bool get isValid => errors.isEmpty;

  /// Call only when [isValid]. Category maps to the enum id when it matches
  /// a known id/label (accent/case-insensitive), else the trimmed free text
  /// (the DB allows free-form categories, see ProductCategory.labelOf).
  ProductInput toInput() {
    final double price = parseLocalizedNumber(this.price)!;
    final String stockRaw = stock.trim();
    final double? parsedStock = stockRaw.isEmpty
        ? null
        : parseLocalizedNumber(stockRaw);
    final String compareRaw = compareAtPrice.trim();
    final double? parsedCompare = compareRaw.isEmpty
        ? null
        : parseLocalizedNumber(compareRaw);

    final String cat = category.trim();
    String categoryValue = 'other';
    if (cat.isNotEmpty) {
      final String lower = removeDiacritics(cat.toLowerCase());
      ProductCategory? match;
      for (final ProductCategory c in ProductCategory.values) {
        if (removeDiacritics(c.id.toLowerCase()) == lower ||
            removeDiacritics(c.label.toLowerCase()) == lower) {
          match = c;
          break;
        }
      }
      categoryValue = match?.id ?? cat;
    }

    return ProductInput(
      title: title.trim(),
      description: description.trim().isEmpty ? null : description.trim(),
      category: categoryValue,
      price: double.parse(price.toStringAsFixed(2)),
      compareAtPrice: parsedCompare,
      sku: sku.trim().isEmpty ? null : sku.trim(),
      stock: parsedStock ?? 0,
      trackStock: parsedStock != null,
    );
  }
}

/// Builds preview rows from a parsed table using the column mapping.
List<CsvImportRow> buildImportRows(
  CsvTable table,
  Map<CsvProductField, int> mapping,
) {
  String cell(CsvRecord r, CsvProductField f) {
    final int? col = mapping[f];
    if (col == null || col >= r.cells.length) return '';
    return r.cells[col];
  }

  return <CsvImportRow>[
    for (final CsvRecord r in table.rows)
      CsvImportRow(
        id: 'row-${r.line}',
        line: r.line,
        title: cell(r, CsvProductField.title),
        price: cell(r, CsvProductField.price),
        category: cell(r, CsvProductField.category),
        description: cell(r, CsvProductField.description),
        sku: cell(r, CsvProductField.sku),
        stock: cell(r, CsvProductField.stock),
        compareAtPrice: cell(r, CsvProductField.compareAtPrice),
      ),
  ];
}
