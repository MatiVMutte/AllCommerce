import 'package:all_commerce/core/constants/delivery_method.dart';
import 'package:all_commerce/core/constants/order_status.dart';
import 'package:all_commerce/core/constants/payment_method.dart';
import 'package:all_commerce/core/tenant/tenant_model.dart';
import 'package:all_commerce/core/utils/formatters.dart';
import 'package:all_commerce/features/cart/data/models/cart_item.dart';
import 'package:all_commerce/features/orders/data/models/order_model.dart';

/// Builds the WhatsApp order message. Keep the format stable — it's what
/// the store owner reads.
String buildOrderMessage({
  required TenantModel tenant,
  required OrderModel order,
  required List<CartItem> items,
  required String customerName,
  required String customerPhone,
  String? couponCode,
}) {
  final StringBuffer buffer = StringBuffer()
    ..writeln(
      'Hola ${tenant.name}! Quiero hacer un pedido (#${order.orderNumber}):',
    );
  for (final CartItem item in items) {
    buffer.writeln(
      '• ${Formatters.qtyLabel(item.quantity, item.unit)} x ${item.title}'
      '${item.variant != null ? ' (${item.variant})' : ''}'
      ' — ${Formatters.price(item.lineTotal)}'
      '${item.isWholesaleApplied ? ' (precio mayorista)' : ''}',
    );
  }
  buffer.writeln('Subtotal: ${Formatters.price(order.subtotal)}');
  if (order.couponDiscount > 0) {
    buffer.writeln(
      'Cupón (${order.couponCode ?? couponCode ?? ''}): '
      '-${Formatters.price(order.couponDiscount)}',
    );
  }
  if (order.bulkDiscount > 0) {
    buffer.writeln(
      'Descuento por volumen (${order.bulkDiscountPct.round()}%): '
      '-${Formatters.price(order.bulkDiscount)}',
    );
  }
  if (order.paymentDiscount > 0) {
    buffer.writeln(
      'Descuento por pago (${order.paymentMethod.label} · '
      '${order.paymentDiscountPct.round()}%): '
      '-${Formatters.price(order.paymentDiscount)}',
    );
  }
  if (order.discount > 0 &&
      order.couponDiscount <= 0 &&
      order.bulkDiscount <= 0 &&
      order.paymentDiscount <= 0) {
    buffer.writeln(
      'Descuento (${couponCode ?? ''}): -${Formatters.price(order.discount)}',
    );
  }
  buffer.writeln('Total: ${Formatters.price(order.total)}');
  final String? notes = order.notes;
  if (notes != null && notes.trim().isNotEmpty) {
    buffer.writeln('Notas: ${notes.trim()}');
  }
  buffer.writeln(
    'Entrega: ${order.deliveryMethod.label}${order.deliveryAddress != null && order.deliveryAddress!.trim().isNotEmpty ? ' · ${order.deliveryAddress!.trim()}' : ''}',
  );
  buffer.writeln('Pago: ${order.paymentMethod.label}');
  final String? paymentNotes = order.paymentNotes;
  if (paymentNotes != null && paymentNotes.trim().isNotEmpty) {
    buffer.writeln('Notas de pago: ${paymentNotes.trim()}');
  }
  buffer.write('Nombre: $customerName · Tel: $customerPhone');
  return buffer.toString();
}

Uri buildWhatsAppUri(String phone, String message) {
  return Uri.parse('https://wa.me/$phone?text=${Uri.encodeComponent(message)}');
}

/// Pre-filled WhatsApp message from the store owner to the customer, tailored
/// to the order's current status and payment/delivery method.
String buildOwnerOrderWhatsAppMessage({
  required OrderModel order,
  required TenantModel tenant,
}) {
  final String name = order.customerNameSnapshot.trim();
  final String store = tenant.name.trim();
  final String num = '#${order.orderNumber}';
  final String total = Formatters.price(order.total);
  final String? alias = tenant.transferAlias?.trim();
  final String? mpLink = tenant.mercadoPagoLink?.trim();

  String paymentHint() {
    if (order.paymentMethod == PaymentMethod.transfer &&
        alias != null &&
        alias.isNotEmpty) {
      return ' Podés transferir $total al alias $alias y enviarnos el comprobante por acá.';
    }
    if (order.paymentMethod == PaymentMethod.mercadoPago &&
        mpLink != null &&
        mpLink.isNotEmpty) {
      return ' Podés abonar $total desde este link: $mpLink';
    }
    return '';
  }

  switch (order.status) {
    case OrderStatus.requested:
      return 'Hola $name! Te escribo de $store, recibimos tu pedido $num por $total.${paymentHint()}';
    case OrderStatus.preparing:
      return 'Hola $name! Te escribo de $store: ya estamos preparando tu pedido $num.${paymentHint()}';
    case OrderStatus.ready:
      if (order.deliveryMethod == DeliveryMethod.delivery) {
        return 'Hola $name! Tu pedido $num de $store ya está listo para salir a tu domicilio.';
      }
      return 'Hola $name! Tu pedido $num de $store ya está listo para retirar.';
    case OrderStatus.delivered:
      return 'Hola $name! Te escribo de $store por tu pedido $num. ¡Gracias por tu compra!';
    case OrderStatus.rejected:
      return 'Hola $name! Te escribo de $store sobre tu pedido $num.';
  }
}
