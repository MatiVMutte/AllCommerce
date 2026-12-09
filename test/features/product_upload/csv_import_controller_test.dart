import 'package:all_commerce/features/product_upload/data/models/product_input.dart';
import 'package:all_commerce/features/product_upload/data/repositories/product_repository.dart';
import 'package:all_commerce/features/product_upload/data/services/csv_product_parser.dart';
import 'package:all_commerce/features/product_upload/presentation/view_models/csv_import_controller.dart';
import 'package:all_commerce/features/product_upload/presentation/view_models/product_upload_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class MockProductRepository extends Mock implements ProductRepository {}

class FakeCsvFileService implements CsvFileService {
  FakeCsvFileService(this.result);

  final PickedCsv? result;

  @override
  Future<PickedCsv?> pick() async => result;
}

void main() {
  late MockProductRepository products;
  late ProviderContainer container;

  const String csv =
      'nombre;precio;stock\n'
      'Vaso;100;5\n'
      ';99;2\n'
      'Mate;250;3';

  CsvImportState readState() => container.read(csvImportControllerProvider);
  CsvImportController controller() =>
      container.read(csvImportControllerProvider.notifier);

  setUpAll(() {
    registerFallbackValue(<ProductInput>[]);
  });

  ProviderContainer makeContainer({PickedCsv? picked}) {
    return ProviderContainer(
      overrides: [
        productRepositoryProvider.overrideWithValue(products),
        csvFileServiceProvider.overrideWithValue(FakeCsvFileService(picked)),
      ],
    );
  }

  setUp(() {
    products = MockProductRepository();
    container = makeContainer(
      picked: const PickedCsv(name: 'catalogo.csv', text: csv),
    );
    addTearDown(container.dispose);
  });

  test('pickFile loads table, auto-maps and builds rows', () async {
    await controller().pickFile();

    expect(readState().fileName, 'catalogo.csv');
    expect(readState().mapping[CsvProductField.title], 0);
    expect(readState().mapping[CsvProductField.price], 1);
    expect(readState().mapping[CsvProductField.stock], 2);
    expect(readState().rows.length, 3);
    expect(readState().rows[1].line, 3);
    expect(readState().validRows.length, 2);
    expect(readState().invalidCount, 1);
  });

  test('picker cancel does nothing and never touches the repo', () async {
    container.dispose();
    container = makeContainer();
    addTearDown(container.dispose);
    await controller().pickFile();

    expect(readState().table, isNull);
    verifyNoMoreInteractions(products);
  });

  test('setMapping rebuilds rows and reassigns columns', () async {
    await controller().pickFile();

    // Move column 0 (nombre) to sku: title is unmapped, sku gets it.
    controller().setMapping(CsvProductField.sku, 0);

    expect(readState().mapping[CsvProductField.sku], 0);
    expect(readState().mapping.containsKey(CsvProductField.title), isFalse);
    expect(readState().rows[0].title, '');
    expect(readState().rows[0].sku, 'Vaso');
    // No column is assigned to two fields.
    final List<int> cols = readState().mapping.values.toList();
    expect(cols.toSet().length, cols.length);
  });

  test('updateRow fixes an invalid row', () async {
    await controller().pickFile();
    final CsvImportRow broken = readState().rows[1];
    expect(broken.isValid, isFalse);

    controller().updateRow(broken.id, broken.copyWith(title: 'Cubitera'));

    expect(readState().rows[1].isValid, isTrue);
    expect(readState().validRows.length, 3);
  });

  test('importValid creates only the valid rows, once', () async {
    when(() => products.createMany(any(), any())).thenAnswer(
      (inv) async => (inv.positionalArguments[0] as List<ProductInput>).length,
    );
    await controller().pickFile();

    final bool ok = await controller().importValid(
      tenantId: 't1',
      remainingSlots: 10,
    );

    expect(ok, isTrue);
    expect(readState().importedCount, 2);
    final List<dynamic> captured = verify(
      () => products.createMany(captureAny(), 't1'),
    ).captured;
    final List<ProductInput> inputs = captured.single as List<ProductInput>;
    expect(inputs.length, 2);
    expect(inputs.map((i) => i.title), <String>['Vaso', 'Mate']);
    verifyNoMoreInteractions(products);
  });

  test('importValid failure keeps rows and prefixes the error', () async {
    when(() => products.createMany(any(), any()))
        .thenThrow(const PostgrestException(message: 'PRODUCT_LIMIT_REACHED'));
    await controller().pickFile();

    final bool ok = await controller().importValid(
      tenantId: 't1',
      remainingSlots: 10,
    );

    expect(ok, isFalse);
    expect(readState().error, contains('No se importó ningún producto'));
    expect(readState().rows.length, 3); // untouched
    verify(() => products.createMany(any(), 't1')).called(1);
    verifyNoMoreInteractions(products);
  });

  test('importValid refuses when the plan has no slots left', () async {
    await controller().pickFile();

    final bool ok = await controller().importValid(
      tenantId: 't1',
      remainingSlots: 1,
    );

    expect(ok, isFalse);
    expect(
      readState().error,
      contains('Tu plan permite 1 productos más y querés importar 2'),
    );
    verifyNoMoreInteractions(products);
  });

  test('importValid with no valid rows does not call the repo', () async {
    container.dispose();
    container = makeContainer(
      picked: const PickedCsv(name: 'x.csv', text: 'nombre;precio\n;99'),
    );
    addTearDown(container.dispose);
    await controller().pickFile();

    final bool ok = await controller().importValid(
      tenantId: 't1',
      remainingSlots: 10,
    );

    expect(ok, isFalse);
    expect(readState().error, 'No hay filas válidas para importar');
    verifyNoMoreInteractions(products);
  });

  test('reset clears state without repo calls', () async {
    await controller().pickFile();
    controller().reset();

    expect(readState().table, isNull);
    expect(readState().rows, isEmpty);
    verifyNoMoreInteractions(products);
  });
}
