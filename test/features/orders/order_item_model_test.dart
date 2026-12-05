import 'package:all_commerce/features/orders/data/models/order_item_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final Map<String, dynamic> base = <String, dynamic>{
    'id': 'i1',
    'order_id': 'o1',
    'product_id': 'p1',
    'title_snapshot': 'Chocolate',
    'unit_price': 3520,
    'quantity': 1,
  };

  test('reads the product photo from the embedded product', () {
    final OrderItemModel item = OrderItemModel.fromJson(<String, dynamic>{
      ...base,
      'products': <String, dynamic>{'image_url': 'https://x/y.jpg'},
    });
    expect(item.imageUrl, 'https://x/y.jpg');
  });

  test('photo is null when the product was deleted or not embedded', () {
    expect(OrderItemModel.fromJson(base).imageUrl, isNull);
    expect(
      OrderItemModel.fromJson(<String, dynamic>{...base, 'products': null})
          .imageUrl,
      isNull,
    );
  });
}
