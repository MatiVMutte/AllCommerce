import 'dart:typed_data';

import 'package:all_commerce/core/constants/plans.dart';
import 'package:all_commerce/core/tenant/tenant_model.dart';
import 'package:all_commerce/core/tenant/tenant_resolver.dart';
import 'package:all_commerce/features/auth/data/models/user_model.dart';
import 'package:all_commerce/features/auth/presentation/view_models/auth_providers.dart';
import 'package:all_commerce/features/billing/data/repositories/ai_usage_repository.dart';
import 'package:all_commerce/features/catalog/data/models/product_model.dart';
import 'package:all_commerce/features/product_upload/data/models/ai_product_suggestion.dart';
import 'package:all_commerce/features/product_upload/data/repositories/product_repository.dart';
import 'package:all_commerce/features/product_upload/data/services/ai_analyze_service.dart';
import 'package:all_commerce/features/product_upload/data/services/image_service.dart';
import 'package:all_commerce/features/product_upload/presentation/view_models/product_upload_controller.dart';
import 'package:all_commerce/features/product_upload/presentation/views/product_upload_view.dart';
import 'package:all_commerce/features/store/presentation/view_models/owner_products_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mocktail/mocktail.dart';

class _MockImageService extends Mock implements ImageService {}

class _MockAiAnalyzeService extends Mock implements AiAnalyzeService {}

class _MockProductRepository extends Mock implements ProductRepository {}

class _FakeOwnerProducts extends OwnerProductsNotifier {
  _FakeOwnerProducts() : super('t1');

  @override
  Future<List<ProductModel>> build() async => <ProductModel>[];
}

void main() {
  // Valid 1x1 transparent PNG so Image.memory can decode in tests.
  final Uint8List png = Uint8List.fromList(const <int>[
    0x89,
    0x50,
    0x4E,
    0x47,
    0x0D,
    0x0A,
    0x1A,
    0x0A,
    0x00,
    0x00,
    0x00,
    0x0D,
    0x49,
    0x48,
    0x44,
    0x52,
    0x00,
    0x00,
    0x00,
    0x01,
    0x00,
    0x00,
    0x00,
    0x01,
    0x08,
    0x06,
    0x00,
    0x00,
    0x00,
    0x1F,
    0x15,
    0xC4,
    0x89,
    0x00,
    0x00,
    0x00,
    0x0A,
    0x49,
    0x44,
    0x41,
    0x54,
    0x78,
    0x9C,
    0x63,
    0x00,
    0x01,
    0x00,
    0x00,
    0x05,
    0x00,
    0x01,
    0x0D,
    0x0A,
    0x2D,
    0xB4,
    0x00,
    0x00,
    0x00,
    0x00,
    0x49,
    0x45,
    0x4E,
    0x44,
    0xAE,
    0x42,
    0x60,
    0x82,
  ]);

  const AiProductSuggestion suggestion = AiProductSuggestion(
    title: 'Vaso térmico IA',
    description: 'Descripción escrita por la IA',
    category: 'home',
    tags: <String>['vaso', 'térmico'],
    suggestedPriceArs: 7500,
  );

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

  late _MockImageService images;
  late _MockAiAnalyzeService ai;
  late _MockProductRepository products;

  setUpAll(() {
    registerFallbackValue(ImageSource.gallery);
    registerFallbackValue(Uint8List(0));
  });

  setUp(() {
    images = _MockImageService();
    ai = _MockAiAnalyzeService();
    products = _MockProductRepository();
    when(() => images.pick(any()))
        .thenAnswer((_) async => PickedImage(bytes: png, name: 'a.png'));
    when(() => images.compress(any())).thenAnswer((_) async => png);
    when(() => ai.analyze(any())).thenAnswer((_) async => suggestion);
  });

  Widget app({
    required ProductModel product,
    AiUsage usage = const AiUsage(used: 1, limit: 60),
  }) {
    return ProviderScope(
      overrides: [
        currentProfileProvider.overrideWith((Ref ref) async => owner),
        tenantByIdProvider('t1').overrideWith((Ref ref) async => tenant),
        ownerProductsProvider('t1').overrideWith(_FakeOwnerProducts.new),
        productRepositoryProvider.overrideWithValue(products),
        imageServiceProvider.overrideWithValue(images),
        aiAnalyzeServiceProvider.overrideWithValue(ai),
        aiUsageProvider.overrideWith((Ref ref) async => usage),
      ],
      child: MaterialApp(home: ProductUploadView(existing: product)),
    );
  }

  ProductModel product({String? description}) => ProductModel(
    id: 'p1',
    tenantId: 't1',
    title: 'Vaso térmico',
    description: description,
    category: 'home',
    price: 5000,
    isActive: true,
    imageUrl: 'https://img.test/1.jpg',
    createdAt: DateTime(2025),
    updatedAt: DateTime(2025),
  );

  Finder fieldWithText(String text) => find.byWidgetPredicate(
    (Widget w) => w is TextFormField && w.controller?.text == text,
  );

  Future<void> tapAnalyzeButton(WidgetTester tester) async {
    await tester.ensureVisible(find.text('Analizar con IA'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Analizar con IA'));
    await tester.pumpAndSettle();
  }

  testWidgets('complete product: pick main photo never calls the AI', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(app(product: product(description: 'Desc')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Cambiar'));
    await tester.pumpAndSettle();

    verifyNever(() => ai.analyze(any()));
    expect(find.text('Analizar con IA'), findsOneWidget);
  });

  testWidgets('product missing description: pick triggers one analysis', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(app(product: product()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Cambiar'));
    await tester.pumpAndSettle();

    verify(() => ai.analyze(any())).called(1);
  });

  testWidgets('Analizar con IA asks to overwrite and replaces the fields', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(app(product: product(description: 'Desc')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cambiar'));
    await tester.pumpAndSettle();
    verifyNever(() => ai.analyze(any()));

    await tapAnalyzeButton(tester);
    expect(find.text('¿Reemplazar los datos con la IA?'), findsOneWidget);

    await tester.tap(find.text('Analizar y reemplazar'));
    await tester.pumpAndSettle();

    verify(() => ai.analyze(any())).called(1);
    expect(fieldWithText('Vaso térmico IA'), findsOneWidget);
    expect(fieldWithText('Descripción escrita por la IA'), findsOneWidget);
    expect(fieldWithText('7500'), findsOneWidget);
  });

  testWidgets('cancelling the overwrite sheet never analyzes', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(app(product: product(description: 'Desc')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cambiar'));
    await tester.pumpAndSettle();

    await tapAnalyzeButton(tester);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();

    verifyNever(() => ai.analyze(any()));
    expect(fieldWithText('Vaso térmico'), findsOneWidget);
  });

  testWidgets('AI limit reached: photo still loads, analysis is skipped', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      app(
        product: product(description: 'Desc'),
        usage: const AiUsage(used: 60, limit: 60),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Cambiar'));
    await tester.pumpAndSettle();

    verifyNever(() => ai.analyze(any()));
    expect(find.textContaining('límite de análisis'), findsNothing);
    expect(find.text('Analizar con IA'), findsOneWidget);

    // The explicit button shows the limit message instead of analyzing.
    await tapAnalyzeButton(tester);
    expect(find.textContaining('límite de análisis'), findsOneWidget);
    verifyNever(() => ai.analyze(any()));
  });
}
