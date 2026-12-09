import 'package:all_commerce/core/constants/plans.dart';
import 'package:all_commerce/core/tenant/tenant_model.dart';
import 'package:all_commerce/core/tenant/tenant_resolver.dart';
import 'package:all_commerce/features/auth/data/models/user_model.dart';
import 'package:all_commerce/features/auth/presentation/view_models/auth_providers.dart';
import 'package:all_commerce/features/catalog/data/models/product_model.dart';
import 'package:all_commerce/features/product_upload/data/repositories/product_repository.dart';
import 'package:all_commerce/features/product_upload/presentation/view_models/csv_import_controller.dart';
import 'package:all_commerce/features/product_upload/presentation/view_models/product_upload_controller.dart';
import 'package:all_commerce/features/product_upload/presentation/views/csv_import_view.dart';
import 'package:all_commerce/features/store/presentation/view_models/owner_products_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockProductRepository extends Mock implements ProductRepository {}

class _FakeCsvFileService implements CsvFileService {
  _FakeCsvFileService(this.result);

  final PickedCsv? result;

  @override
  Future<PickedCsv?> pick() async => result;
}

class _FakeOwnerProducts extends OwnerProductsNotifier {
  _FakeOwnerProducts() : super('t1');

  @override
  Future<List<ProductModel>> build() async => <ProductModel>[];
}

void main() {
  const String csv =
      'nombre;precio;stock\n'
      'Vaso;100;5\n'
      ';99;2\n'
      'Mate;250;3';

  final TenantModel tenant = TenantModel(
    id: 't1',
    slug: 'demo',
    name: 'Demo Store',
    whatsapp: '5491122334455',
    primaryColor: '#0052FF',
    plan: PlanType.trial,
    trialStartedAt: DateTime(2025),
    planExpiresAt: DateTime.now().add(const Duration(days: 10)),
    isActive: true,
    isClaimed: true,
    createdAt: DateTime(2025),
  );

  final UserModel owner = UserModel(
    id: 'u1',
    tenantId: 't1',
    role: UserRole.owner,
    fullName: 'Dueño Demo',
    createdAt: DateTime(2025),
  );

  late _MockProductRepository products;

  setUpAll(() {
    registerFallbackValue(<Object>[]);
  });

  setUp(() {
    products = _MockProductRepository();
  });

  Widget app() {
    return ProviderScope(
      overrides: [
        currentProfileProvider.overrideWith((Ref ref) async => owner),
        tenantByIdProvider('t1').overrideWith((Ref ref) async => tenant),
        ownerProductsProvider('t1').overrideWith(_FakeOwnerProducts.new),
        productRepositoryProvider.overrideWithValue(products),
        csvFileServiceProvider.overrideWithValue(
          _FakeCsvFileService(const PickedCsv(name: 'catalogo.csv', text: csv)),
        ),
      ],
      child: const MaterialApp(home: CsvImportView()),
    );
  }

  testWidgets('pick, mapping card and preview (phone size)', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Elegir archivo CSV'));
    await tester.pumpAndSettle();

    expect(find.text('Columnas detectadas'), findsOneWidget);
    expect(find.text('Nombre*'), findsOneWidget);
    expect(find.text('3 filas · 2 listas · 1 con errores'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Fila 3'),
      60,
      scrollable: find.byWidgetPredicate(
        (Widget w) =>
            w is Scrollable &&
            w.axisDirection == AxisDirection.down &&
            w.physics != null,
      ),
    );
    expect(find.text('Fila 3'), findsOneWidget);
    expect(find.text('Falta el nombre'), findsOneWidget);
    expect(find.text('Importar 2 productos (pausados)'), findsOneWidget);
  });

  testWidgets('desktop size renders without overflow', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Elegir archivo CSV'));
    await tester.pumpAndSettle();

    expect(find.text('Columnas detectadas'), findsOneWidget);
    expect(find.text('Fila 3'), findsOneWidget);
  });
}
