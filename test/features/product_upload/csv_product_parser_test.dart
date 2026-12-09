import 'dart:convert';
import 'dart:typed_data';

import 'package:all_commerce/features/product_upload/data/services/csv_product_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('decodeCsvBytes', () {
    test('strips UTF-8 BOM', () {
      final Uint8List bytes = Uint8List.fromList(<int>[
        0xEF,
        0xBB,
        0xBF,
        ...utf8.encode('a;b'),
      ]);
      expect(decodeCsvBytes(bytes), 'a;b');
    });

    test('falls back to latin1 for Windows-1252', () {
      // 'Categoría' encoded in latin1 (í = 0xED, invalid UTF-8).
      final Uint8List bytes = Uint8List.fromList(
        latin1.encode('nombre;precio;Categoría'),
      );
      expect(decodeCsvBytes(bytes), contains('Categoría'));
    });
  });

  group('parseCsv delimiters', () {
    test('semicolon', () {
      final CsvTable t = parseCsv('nombre;precio\nVaso;100');
      expect(t.headers, <String>['nombre', 'precio']);
      expect(t.rows.single.cells, <String>['Vaso', '100']);
    });

    test('comma', () {
      final CsvTable t = parseCsv('name,price\nVaso,100');
      expect(t.headers, <String>['name', 'price']);
      expect(t.rows.single.cells, <String>['Vaso', '100']);
    });

    test('tab', () {
      final CsvTable t = parseCsv('nombre\tprecio\nVaso\t100');
      expect(t.rows.single.cells, <String>['Vaso', '100']);
    });

    test('comma delimiter with semicolons inside cells', () {
      final CsvTable t = parseCsv('name,price\na;b,100');
      expect(t.rows.single.cells, <String>['a;b', '100']);
    });
  });

  group('parseCsv quoting and lines', () {
    test('quoted field with delimiter, newline and escaped quote', () {
      final CsvTable t = parseCsv(
        'nombre;descripcion;precio\n'
        '"Va;so";"linea1\nlinea2 ""con comillas""";100',
      );
      expect(t.rows.single.cells[0], 'Va;so');
      expect(t.rows.single.cells[1], 'linea1\nlinea2 "con comillas"');
      expect(t.rows.single.cells[2], '100');
    });

    test('CRLF and lone CR endings', () {
      final CsvTable t = parseCsv('a;b\r\n1;2\r3;4');
      expect(t.rows.length, 2);
      expect(t.rows[0].line, 2);
      expect(t.rows[1].line, 3);
    });

    test('blank lines skipped, line numbers preserved', () {
      final CsvTable t = parseCsv('a;b\n\n\n1;2\n\n3;4\n');
      expect(t.rows.map((r) => r.line).toList(), <int>[4, 6]);
    });

    test('line after a multiline quoted field is correct', () {
      final CsvTable t = parseCsv(
        'nombre;descripcion;precio\n'
        'Vaso;"uno\ndos\ntres";100\n'
        'Mate;;200',
      );
      expect(t.rows[1].line, 5);
    });

    test('header-only throws', () {
      expect(
        () => parseCsv('nombre;precio\n'),
        throwsA(isA<CsvFormatException>()),
      );
    });

    test('empty file throws', () {
      expect(() => parseCsv(''), throwsA(isA<CsvFormatException>()));
    });

    test('more than 500 data rows throws', () {
      final String big = 'a;b\n${List<String>.filled(501, 'x;1').join('\n')}';
      expect(() => parseCsv(big), throwsA(isA<CsvFormatException>()));
    });

    test('cells are padded to header length', () {
      final CsvTable t = parseCsv('a;b;c\n1;2');
      expect(t.rows.single.cells, <String>['1', '2', '']);
    });
  });

  group('autoMapColumns', () {
    test('accents, case and aliases', () {
      final Map<CsvProductField, int> m = autoMapColumns(<String>[
        'Título',
        'PRECIO VENTA',
        'Código',
        'Descripción',
      ]);
      expect(m[CsvProductField.title], 0);
      expect(m[CsvProductField.price], 1);
      expect(m[CsvProductField.sku], 2);
      expect(m[CsvProductField.description], 3);
    });

    test('unknown columns unmapped, no double mapping', () {
      final Map<CsvProductField, int> m = autoMapColumns(<String>[
        'nombre',
        'precio',
        'precio',
        'zzz',
      ]);
      expect(m[CsvProductField.price], 1); // first match wins
      expect(m.values.toSet().length, m.values.length);
      expect(m.containsKey(CsvProductField.stock), isFalse);
    });
  });

  group('parseLocalizedNumber', () {
    test('localized formats', () {
      expect(parseLocalizedNumber('\$ 1.234,50'), 1234.5);
      expect(parseLocalizedNumber('1.500'), 1500);
      expect(parseLocalizedNumber('1,500'), 1500);
      expect(parseLocalizedNumber('12,5'), 12.5);
      expect(parseLocalizedNumber('12.50'), 12.5);
      expect(parseLocalizedNumber('1,234.56'), 1234.56);
      expect(parseLocalizedNumber('1.234.567'), 1234567);
      expect(parseLocalizedNumber('abc'), isNull);
      expect(parseLocalizedNumber(''), isNull);
    });
  });

  CsvImportRow row({
    String title = 'Vaso',
    String price = '100',
    String category = '',
    String description = '',
    String sku = '',
    String stock = '',
    String compareAtPrice = '',
  }) {
    return CsvImportRow(
      id: 'r1',
      line: 2,
      title: title,
      price: price,
      category: category,
      description: description,
      sku: sku,
      stock: stock,
      compareAtPrice: compareAtPrice,
    );
  }

  group('CsvImportRow errors', () {
    test('all messages', () {
      expect(row(title: ' ').errors, contains('Falta el nombre'));
      expect(
        row(title: 'a').errors,
        contains('El nombre es muy corto (mínimo 2 letras)'),
      );
      expect(
        row(title: 'x' * 121).errors,
        contains('El nombre supera 120 caracteres'),
      );
      expect(row(price: '').errors, contains('Falta el precio'));
      expect(row(price: 'abc').errors, contains('Precio inválido: "abc"'));
      expect(
        row(price: '0').errors,
        contains('El precio tiene que ser mayor a 0'),
      );
      expect(row(stock: 'abc').errors, contains('Stock inválido: "abc"'));
      expect(
        row(stock: '-3').errors,
        contains('El stock no puede ser negativo'),
      );
      expect(
        row(compareAtPrice: 'abc').errors,
        contains('Precio anterior inválido'),
      );
      expect(
        row(price: '100', compareAtPrice: '90').errors,
        contains('El precio anterior tiene que ser mayor al precio'),
      );
      expect(
        row(category: 'x' * 61).errors,
        contains('La categoría supera 60 caracteres'),
      );
      expect(row().errors, isEmpty);
      expect(row().isValid, isTrue);
    });
  });

  group('CsvImportRow.toInput', () {
    test('category mapping', () {
      expect(row(category: 'Indumentaria').toInput().category, 'clothing');
      expect(row().toInput().category, 'other');
      expect(row(category: 'Sahumerios').toInput().category, 'Sahumerios');
    });

    test('stock empty -> trackStock false; given -> tracked', () {
      expect(row().toInput().trackStock, isFalse);
      expect(row().toInput().stock, 0);
      final stocked = row(stock: '7').toInput();
      expect(stocked.stock, 7);
      expect(stocked.trackStock, isTrue);
    });

    test('fields trimmed, empties null', () {
      final input = row(
        title: '  Vaso  ',
        sku: ' ',
        description: ' ',
      ).toInput();
      expect(input.title, 'Vaso');
      expect(input.sku, isNull);
      expect(input.description, isNull);
      expect(input.unit, 'unidad');
      expect(input.tags, isEmpty);
    });
  });
}
