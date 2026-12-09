import 'package:all_commerce/features/product_upload/data/models/product_input.dart';
import 'package:all_commerce/features/product_upload/data/repositories/product_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const ProductInput input = ProductInput(
    title: 'Vaso',
    description: 'Acero',
    category: 'home',
    price: 150,
    compareAtPrice: 200,
    sku: 'V1',
    stock: 5,
    trackStock: true,
  );

  test('insertRow for CSV import is paused and complete', () {
    final Map<String, dynamic> row = ProductRepository.insertRow(
      input,
      't1',
      isActive: false,
    );
    expect(row['is_active'], isFalse);
    expect(row['tenant_id'], 't1');
    expect(row['title'], 'Vaso');
    expect(row['price'], 150);
    expect(row['compare_at_price'], 200);
    expect(row['track_stock'], isTrue);
    expect(row['stock'], 5);
    expect(row['unit'], 'unidad');
  });

  test('insertRow for the create path is active', () {
    final Map<String, dynamic> row = ProductRepository.insertRow(
      input,
      't1',
      isActive: true,
    );
    expect(row['is_active'], isTrue);
  });
}
