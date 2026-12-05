import 'package:all_commerce/core/constants/order_status.dart';
import 'package:all_commerce/core/tenant/tenant_model.dart';
import 'package:all_commerce/core/tenant/tenant_resolver.dart';
import 'package:all_commerce/core/theme/app_tokens.dart';
import 'package:all_commerce/core/utils/app_haptics.dart';
import 'package:all_commerce/core/utils/formatters.dart';
import 'package:all_commerce/core/utils/snackbar.dart';
import 'package:all_commerce/core/widgets/image_preview.dart';
import 'package:all_commerce/core/widgets/page_center.dart';
import 'package:all_commerce/core/widgets/app_back_button.dart';
import 'package:all_commerce/core/widgets/app_card.dart';
import 'package:all_commerce/core/widgets/app_confirm_sheet.dart';
import 'package:all_commerce/core/widgets/app_snackbar.dart';
import 'package:all_commerce/core/widgets/app_skeleton.dart';
import 'package:all_commerce/core/widgets/order_status_chip.dart';
import 'package:all_commerce/features/auth/data/models/user_model.dart';
import 'package:all_commerce/features/auth/presentation/view_models/auth_providers.dart';
import 'package:all_commerce/features/orders/data/models/order_item_model.dart';
import 'package:all_commerce/features/orders/data/models/order_model.dart';
import 'package:all_commerce/features/orders/data/services/order_ticket_pdf.dart';
import 'package:all_commerce/features/orders/data/services/whatsapp_message_builder.dart';
import 'package:all_commerce/features/orders/presentation/view_models/owner_orders_providers.dart';
import 'package:all_commerce/features/orders/presentation/widgets/order_discount_rows.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:printing/printing.dart';
import 'package:url_launcher/url_launcher.dart';

class OwnerOrderDetailView extends ConsumerStatefulWidget {
  const OwnerOrderDetailView({
    required this.orderId,
    this.order,
    this.embedded = false,
    this.onClose,
    super.key,
  });

  final String orderId;
  final OrderModel? order;

  /// Renders without Scaffold/AppBar inside the master–detail pane.
  final bool embedded;

  /// Close callback shown in the embedded header (master–detail deselect).
  final VoidCallback? onClose;

  @override
  ConsumerState<OwnerOrderDetailView> createState() =>
      _OwnerOrderDetailViewState();
}

class _OwnerOrderDetailViewState extends ConsumerState<OwnerOrderDetailView> {
  OrderModel? _order;

  @override
  void initState() {
    super.initState();
    _order = widget.order;
  }

  /// Generates the ticket PDF and opens the system share/print sheet.
  Future<void> _shareTicket() async {
    final OrderModel order = _order!;
    try {
      final List<OrderItemModel> items = await ref.read(
        orderItemsProvider(order.id).future,
      );
      // Usar el tenant DEL PEDIDO (no el del perfil): cubre admin y vistas
      // ajenas, y espera el Future en vez de leer el snapshot.
      final TenantModel? tenant = await ref.read(
        tenantByIdProvider(order.tenantId).future,
      );
      if (!mounted) return;
      final bytes = await buildOrderTicketPdf(
        order: order,
        items: items,
        tenantName: tenant?.name ?? '',
        primaryColorHex: tenant?.primaryColor,
      );
      await Printing.sharePdf(
        bytes: bytes,
        filename: 'pedido-${order.orderNumber}.pdf',
      );
    } catch (_) {
      if (mounted) {
        showAppSnackBar(
          context,
          'No se pudo generar el ticket',
          isError: true,
          clearNavBar: false,
        );
      }
    }
  }

  Future<void> _toggleArchived(OrderModel order) async {
    final bool next = !order.isArchived;
    final bool ok = await ref
        .read(ownerOrdersControllerProvider.notifier)
        .setArchived(order, next);
    if (!mounted) return;
    if (ok) {
      AppHaptics.success();
      setState(() {
        _order = order.copyWith(archivedAt: () => next ? DateTime.now() : null);
      });
      showAppSnackBar(
        context,
        next ? 'Pedido archivado' : 'Pedido restaurado',
        clearNavBar: false,
      );
    } else {
      showErrorSnackBar(
        context,
        ref.read(ownerOrdersControllerProvider).error ?? Exception('unknown'),
        clearNavBar: false,
      );
    }
  }

  Future<void> _changeStatus(OrderStatus next) async {
    final OrderModel order = _order!;
    if (next == OrderStatus.rejected) {
      final bool? confirm = await showAppConfirmSheet(
        context,
        title: '¿Rechazar el pedido #${order.orderNumber}?',
        message: 'El cliente no va a poder seguir con este pedido.',
        confirmLabel: 'Rechazar',
        destructive: true,
      );
      if (confirm != true) return;
    }
    if (!mounted) return;
    final OrderModel? updated = await ref
        .read(ownerOrdersControllerProvider.notifier)
        .changeStatus(order, next);
    if (!mounted) return;
    if (updated != null) {
      AppHaptics.success();
      setState(() => _order = updated);
      showAppSnackBar(
        context,
        'Pedido marcado como ${next.label}',
        clearNavBar: false,
      );
    } else {
      showErrorSnackBar(
        context,
        ref.read(ownerOrdersControllerProvider).error ?? Exception('unknown'),
        clearNavBar: false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppTokens tokens = context.tokens;
    final UserModel? profile = ref.watch(currentProfileProvider).value;
    final String? tenantId = profile?.tenantId;

    OrderModel? resolved = _order;
    if (resolved == null && tenantId != null) {
      final List<OrderModel>? orders = ref
          .watch(ownerOrdersProvider(tenantId))
          .value;
      for (final OrderModel o in orders ?? <OrderModel>[]) {
        if (o.id == widget.orderId) {
          resolved = o;
          _order = o;
          break;
        }
      }
    }

    if (resolved == null) {
      if (widget.embedded) {
        return const Center(child: CircularProgressIndicator());
      }
      return Scaffold(
        appBar: AppBar(
          title: const Text('Pedido'),
          leading: const AppBackButton(fallback: '/owner/orders'),
        ),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final OrderModel order = resolved;

    final AsyncValue<TenantModel?> tenantAsync = tenantId == null
        ? const AsyncValue<TenantModel?>.data(null)
        : ref.watch(tenantByIdProvider(tenantId));
    final AsyncValue<List<OrderItemModel>> itemsAsync = ref.watch(
      orderItemsProvider(order.id),
    );
    final bool busy =
        ref.watch(ownerOrdersControllerProvider).busyOrderId == order.id;
    final List<OrderStatus> forward = order.status.nextOptions
        .where((OrderStatus s) => s != OrderStatus.rejected)
        .toList();
    final bool canReject = order.status.nextOptions.contains(
      OrderStatus.rejected,
    );

    final Widget detailBody = PageCenter(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: widget.embedded ? 680 : 720),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: <Widget>[
            Text(
              Formatters.dateTime(order.createdAt),
              style: TextStyle(fontSize: 13, color: tokens.textTertiary),
            ),
            const SizedBox(height: 16),
            AppCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const _Section('CLIENTE'),
                  const SizedBox(height: 12),
                  Row(
                    children: <Widget>[
                      CircleAvatar(
                        radius: 20,
                        backgroundColor: order.status
                            .color(Theme.of(context).colorScheme)
                            .withValues(alpha: 0.14),
                        child: Text(
                          order.customerNameSnapshot.characters.first
                              .toUpperCase(),
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: order.status.color(
                              Theme.of(context).colorScheme,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              order.customerNameSnapshot,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 16,
                                color: tokens.textPrimary,
                              ),
                            ),
                            Row(
                              children: <Widget>[
                                Flexible(
                                  child: Text(
                                    Formatters.phone(
                                      order.customerPhoneSnapshot,
                                    ),
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: tokens.textSecondary,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  constraints: const BoxConstraints(
                                    minWidth: 28,
                                    minHeight: 28,
                                  ),
                                  padding: EdgeInsets.zero,
                                  tooltip: 'Copiar teléfono',
                                  icon: Icon(
                                    Icons.copy_rounded,
                                    size: 14,
                                    color: tokens.textTertiary,
                                  ),
                                  onPressed: () {
                                    Clipboard.setData(
                                      ClipboardData(
                                        text: order.customerPhoneSnapshot,
                                      ),
                                    );
                                    showAppSnackBar(
                                      context,
                                      'Teléfono copiado',
                                      clearNavBar: false,
                                    );
                                  },
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  tenantAsync.when(
                    loading: () => const SizedBox.shrink(),
                    error: (Object e, StackTrace s) => const SizedBox.shrink(),
                    data: (TenantModel? tenant) => tenant == null
                        ? const SizedBox.shrink()
                        : SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              icon: const Icon(
                                Icons.chat_bubble_outline_rounded,
                                size: 18,
                              ),
                              label: Text(_whatsAppButtonLabel(order.status)),
                              onPressed: () => launchUrl(
                                buildWhatsAppUri(
                                  order.customerPhoneSnapshot,
                                  buildOwnerOrderWhatsAppMessage(
                                    order: order,
                                    tenant: tenant,
                                  ),
                                ),
                                mode: LaunchMode.externalApplication,
                              ),
                            ),
                          ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            AppCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const Expanded(child: _Section('ÍTEMS')),
                      if (itemsAsync.hasValue)
                        Text(
                          _itemsSummaryLabel(itemsAsync.value!),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: tokens.textTertiary,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  itemsAsync.when(
                    loading: () => const AppSkeleton(height: 80),
                    error: (Object e, StackTrace s) =>
                        const Text('No se pudieron cargar los items.'),
                    data: (List<OrderItemModel> items) => Column(
                      children: <Widget>[
                        for (final OrderItemModel item in items)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Row(
                              children: <Widget>[
                                ProductThumb(
                                  imageUrl: item.imageUrl,
                                  title: item.titleSnapshot,
                                ),
                                const SizedBox(width: 10),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: tokens.surfaceMuted,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    Formatters.qtyLabel(
                                      item.quantity,
                                      item.unit,
                                    ),
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: tokens.textSecondary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Text(
                                        item.variant == null
                                            ? item.titleSnapshot
                                            : '${item.titleSnapshot} '
                                                  '(${item.variant})',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                          color: tokens.textPrimary,
                                        ),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      Row(
                                        children: <Widget>[
                                          Text(
                                            Formatters.price(item.unitPrice),
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: tokens.textTertiary,
                                            ),
                                          ),
                                          if (item.isWholesale) ...<Widget>[
                                            const SizedBox(width: 6),
                                            Text(
                                              Formatters.price(item.listPrice),
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: tokens.textTertiary,
                                                decoration:
                                                    TextDecoration.lineThrough,
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            Text(
                                              'mayor.',
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w700,
                                                color: tokens.success,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                Text(
                                  Formatters.price(item.lineTotal),
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: tokens.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            AppCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const _Section('RESUMEN'),
                  const SizedBox(height: 8),
                  _SummaryRow(
                    label: 'Subtotal',
                    value: Formatters.price(order.subtotal),
                  ),
                  OrderCostRows(order: order),
                  const SizedBox(height: 4),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          'Total',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: tokens.textPrimary,
                          ),
                        ),
                      ),
                      Text(
                        Formatters.price(order.total),
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: tokens.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            AppCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const _Section('ENTREGA Y PAGO'),
                  const SizedBox(height: 8),
                  _SummaryRow(
                    label: 'Entrega',
                    value: order.deliveryMethod.label,
                  ),
                  if (order.deliveryAddress != null &&
                      order.deliveryAddress!.trim().isNotEmpty)
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(top: 6, bottom: 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: tokens.surfaceMuted,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Icon(
                                Icons.place_outlined,
                                size: 18,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  order.deliveryAddress!.trim(),
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: tokens.textPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: <Widget>[
                              TextButton.icon(
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                  minimumSize: Size.zero,
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                icon: const Icon(Icons.copy_rounded, size: 15),
                                label: const Text('Copiar dirección'),
                                onPressed: () {
                                  Clipboard.setData(
                                    ClipboardData(
                                      text: order.deliveryAddress!.trim(),
                                    ),
                                  );
                                  showAppSnackBar(
                                    context,
                                    'Dirección copiada',
                                    clearNavBar: false,
                                  );
                                },
                              ),
                              TextButton.icon(
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                  minimumSize: Size.zero,
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                icon: const Icon(Icons.map_outlined, size: 15),
                                label: const Text('Abrir en Maps'),
                                onPressed: () => launchUrl(
                                  Uri.parse(
                                    'https://www.google.com/maps/search/?api=1&query='
                                    '${Uri.encodeComponent(order.deliveryAddress!.trim())}',
                                  ),
                                  mode: LaunchMode.externalApplication,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  _SummaryRow(label: 'Pago', value: order.paymentMethod.label),
                  if (order.paymentNotes != null &&
                      order.paymentNotes!.trim().isNotEmpty)
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: tokens.surfaceMuted,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        order.paymentNotes!,
                        style: TextStyle(color: tokens.textSecondary),
                      ),
                    ),
                ],
              ),
            ),
            if (order.notes != null &&
                order.notes!.trim().isNotEmpty) ...<Widget>[
              const SizedBox(height: 16),
              AppCard(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const _Section('NOTAS'),
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: tokens.surfaceMuted,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        order.notes!,
                        style: TextStyle(color: tokens.textSecondary),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (order.status.isFinal)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Center(
                  child: Text(
                    order.status == OrderStatus.delivered
                        ? 'Pedido entregado'
                        : 'Pedido rechazado',
                    style: TextStyle(color: tokens.textSecondary),
                  ),
                ),
              ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
    final Widget? actionBar = order.status.isFinal
        ? null
        : SafeArea(
            child: Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              decoration: BoxDecoration(
                color: tokens.surface,
                border: Border(top: BorderSide(color: tokens.border)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  for (int i = 0; i < forward.length; i++)
                    i == 0
                        ? FilledButton(
                            onPressed: busy
                                ? null
                                : () => _changeStatus(forward[i]),
                            child: Text(
                              'Marcar '
                              '${forward[i].label.toLowerCase()}',
                            ),
                          )
                        : TextButton(
                            onPressed: busy
                                ? null
                                : () => _changeStatus(forward[i]),
                            child: Text(
                              'Marcar '
                              '${forward[i].label.toLowerCase()}',
                            ),
                          ),
                  if (canReject)
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => _changeStatus(OrderStatus.rejected),
                      child: Text(
                        'Rechazar pedido',
                        style: TextStyle(color: tokens.danger),
                      ),
                    ),
                ],
              ),
            ),
          );

    if (widget.embedded) {
      return Column(
        children: <Widget>[
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: tokens.border)),
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Row(
                    children: <Widget>[
                      Flexible(
                        child: Text(
                          'Pedido #${order.orderNumber}',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 10),
                      OrderStatusChip(status: order.status),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.print_outlined),
                  tooltip: 'Ticket PDF',
                  onPressed: _shareTicket,
                ),
                IconButton(
                  icon: Icon(
                    order.isArchived
                        ? Icons.unarchive_outlined
                        : Icons.archive_outlined,
                  ),
                  tooltip: order.isArchived ? 'Desarchivar' : 'Archivar',
                  onPressed: () => _toggleArchived(order),
                ),
                if (widget.onClose != null)
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    tooltip: 'Cerrar detalle',
                    onPressed: widget.onClose,
                  ),
              ],
            ),
          ),
          Expanded(child: detailBody),
          ?actionBar,
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(
        leading: const AppBackButton(fallback: '/owner/orders'),
        title: Row(
          children: <Widget>[
            Text('Pedido #${order.orderNumber}'),
            const SizedBox(width: 10),
            OrderStatusChip(status: order.status),
          ],
        ),
        actions: <Widget>[
          IconButton(
            icon: const Icon(Icons.print_outlined),
            tooltip: 'Ticket PDF',
            onPressed: _shareTicket,
          ),
          IconButton(
            icon: Icon(
              order.isArchived
                  ? Icons.unarchive_outlined
                  : Icons.archive_outlined,
            ),
            tooltip: order.isArchived ? 'Desarchivar' : 'Archivar',
            onPressed: () => _toggleArchived(order),
          ),
        ],
      ),
      body: detailBody,
      bottomNavigationBar: actionBar,
    );
  }
}

String _whatsAppButtonLabel(OrderStatus status) => switch (status) {
  OrderStatus.ready => 'Avisar que está listo por WhatsApp',
  _ => 'Escribir por WhatsApp',
};

String _itemsSummaryLabel(List<OrderItemModel> items) {
  if (items.isEmpty) return '';
  final String linesLabel = items.length == 1
      ? '1 producto'
      : '${items.length} productos';
  final Set<String> units = items.map((OrderItemModel i) => i.unit).toSet();
  if (units.length == 1 && units.first == 'unidad') {
    final double totalQty = items.fold<double>(
      0,
      (double sum, OrderItemModel i) => sum + i.quantity,
    );
    return '$linesLabel · ${Formatters.qtyLabel(totalQty, 'unidad')}';
  }
  return linesLabel;
}

class _Section extends StatelessWidget {
  const _Section(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.6,
        color: context.tokens.textTertiary,
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final AppTokens tokens = context.tokens;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(label, style: TextStyle(color: tokens.textSecondary)),
          ),
          Text(value),
        ],
      ),
    );
  }
}
