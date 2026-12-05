import 'package:all_commerce/core/constants/order_status.dart';
import 'package:all_commerce/core/theme/app_tokens.dart';
import 'package:all_commerce/core/utils/app_motion.dart';
import 'package:all_commerce/core/utils/formatters.dart';
import 'package:all_commerce/core/widgets/adaptive_nav_shell.dart';
import 'package:all_commerce/core/widgets/app_card.dart';
import 'package:all_commerce/core/widgets/app_refresh_button.dart';
import 'package:all_commerce/core/widgets/app_skeleton.dart';
import 'package:all_commerce/core/widgets/app_states.dart';
import 'package:all_commerce/core/widgets/floating_nav_bar.dart';
import 'package:all_commerce/core/widgets/horizontal_wheel_area.dart';
import 'package:all_commerce/core/widgets/order_status_chip.dart';
import 'package:all_commerce/core/widgets/page_center.dart';
import 'package:all_commerce/features/auth/data/models/user_model.dart';
import 'package:all_commerce/features/auth/presentation/view_models/auth_providers.dart';
import 'package:all_commerce/features/orders/data/models/order_item_model.dart';
import 'package:all_commerce/features/orders/data/models/order_model.dart';
import 'package:all_commerce/features/orders/presentation/view_models/order_grouping.dart';
import 'package:all_commerce/features/orders/presentation/view_models/owner_orders_providers.dart';
import 'package:all_commerce/features/orders/presentation/views/owner_order_detail_view.dart';
import 'package:animate_do/animate_do.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

class OwnerOrdersView extends ConsumerStatefulWidget {
  const OwnerOrdersView({super.key});

  @override
  ConsumerState<OwnerOrdersView> createState() => _OwnerOrdersViewState();
}

class _OwnerOrdersViewState extends ConsumerState<OwnerOrdersView> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final AppTokens tokens = context.tokens;
    final UserModel? profile = ref.watch(currentProfileProvider).value;
    final String? tenantId = profile?.tenantId;
    if (tenantId == null) {
      return const Scaffold(
        body: AppEmptyState(
          icon: Icons.storefront_outlined,
          title: 'No encontramos tu local',
        ),
      );
    }
    final AsyncValue<List<OrderModel>> ordersAsync = ref.watch(
      ownerOrdersProvider(tenantId),
    );
    final OrderStatus? statusFilter = ref.watch(ownerOrderStatusFilterProvider);
    final bool showArchived = ref.watch(ownerShowArchivedProvider);
    final int pending = ordersAsync.value == null
        ? 0
        : pendingCount(
            ordersAsync.value!.where((OrderModel o) => !o.isArchived).toList(),
          );

    final bool wide = AdaptiveNavShell.isWide(context);
    final String? selectedId = ref.watch(selectedOwnerOrderProvider);
    final Widget listPane = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'Pedidos',
                  style: Theme.of(context).textTheme.headlineSmall
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              AppRefreshButton(
                onRefresh: () async {
                  ref.invalidate(ownerOrdersProvider(tenantId));
                  await ref
                      .read(ownerOrdersProvider(tenantId).future)
                      .catchError((Object _) => const <OrderModel>[]);
                },
              ),
              const SizedBox(width: 8),
              if (pending > 0)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: OrderStatus.requested.color(
                      Theme.of(context).colorScheme,
                    ),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '$pending nuevos',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            decoration: const InputDecoration(
              hintText: 'Buscar por nombre, teléfono o #número',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (String value) => setState(() => _query = value),
          ),
        ),
        const SizedBox(height: 12),
        if (wide)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: <Widget>[
                  _StatusChip(
                    label: 'Todos',
                    compact: true,
                    selected: statusFilter == null,
                    onTap: () => ref
                        .read(ownerOrderStatusFilterProvider.notifier)
                        .select(null),
                  ),
                  for (final OrderStatus status in OrderStatus.values)
                    _StatusChip(
                      label: status.label,
                      compact: true,
                      selected: statusFilter == status,
                      onTap: () => ref
                          .read(ownerOrderStatusFilterProvider.notifier)
                          .select(status),
                    ),
                  _StatusChip(
                    label: 'Archivados',
                    compact: true,
                    selected: showArchived,
                    onTap: () =>
                        ref.read(ownerShowArchivedProvider.notifier).toggle(),
                  ),
                ],
              ),
            ),
          )
        else
          SizedBox(
            height: 40,
            child: HorizontalWheelArea(
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: <Widget>[
                  _StatusChip(
                    label: 'Todos',
                    selected: statusFilter == null,
                    onTap: () => ref
                        .read(ownerOrderStatusFilterProvider.notifier)
                        .select(null),
                  ),
                  for (final OrderStatus status in OrderStatus.values)
                    _StatusChip(
                      label: status.label,
                      selected: statusFilter == status,
                      onTap: () => ref
                          .read(ownerOrderStatusFilterProvider.notifier)
                          .select(status),
                    ),
                  _StatusChip(
                    label: 'Archivados',
                    selected: showArchived,
                    onTap: () =>
                        ref.read(ownerShowArchivedProvider.notifier).toggle(),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 4),
        Expanded(
          child: ordersAsync.when(
            loading: () => const AppSkeletonList(itemCount: 6, itemHeight: 64),
            error: (Object error, StackTrace stack) => AppErrorState(
              onRetry: () => ref.invalidate(ownerOrdersProvider(tenantId)),
            ),
            data: (List<OrderModel> orders) {
              final List<OrderModel> filtered = filterOrders(
                orders,
                status: statusFilter,
                query: _query,
                showArchived: showArchived,
              );
              if (orders.isEmpty) {
                return const AppEmptyState(
                  icon: Icons.receipt_long_outlined,
                  title: 'Todavía no recibiste pedidos',
                );
              }
              if (filtered.isEmpty && showArchived && statusFilter == null) {
                return const AppEmptyState(
                  icon: Icons.archive_outlined,
                  title: 'No hay pedidos archivados',
                );
              }
              if (filtered.isEmpty) {
                return AppEmptyState(
                  icon: Icons.search_off_rounded,
                  title: 'Sin resultados',
                  actionLabel: 'Limpiar filtros',
                  onAction: () {
                    setState(() => _query = '');
                    ref
                        .read(ownerOrderStatusFilterProvider.notifier)
                        .select(null);
                  },
                );
              }
              final List<OrderDayGroup> groups = groupOrdersByDay(filtered);
              return RefreshIndicator(
                onRefresh: () async =>
                    ref.invalidate(ownerOrdersProvider(tenantId)),
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    8,
                    16,
                    AdaptiveNavShell.isWide(context)
                        ? 24
                        : FloatingNavBar.height,
                  ),
                  children: <Widget>[
                    for (final OrderDayGroup group in groups) ...<Widget>[
                      Padding(
                        padding: const EdgeInsets.only(top: 12, bottom: 8),
                        child: Text(
                          group.label.toUpperCase(),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                            color: tokens.textTertiary,
                          ),
                        ),
                      ),
                      AppCard(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Column(
                          children: <Widget>[
                            for (
                              int i = 0;
                              i < group.orders.length;
                              i++
                            ) ...<Widget>[
                              AppMotion.enabled(context) && i < 8
                                  ? FadeInUp(
                                      duration: const Duration(
                                        milliseconds: 240,
                                      ),
                                      delay: Duration(
                                        milliseconds: (i % 8) * 40,
                                      ),
                                      from: 12,
                                      child: _OrderRow(order: group.orders[i]),
                                    )
                                  : _OrderRow(order: group.orders[i]),
                              if (i < group.orders.length - 1)
                                Divider(
                                  height: 1,
                                  indent: 64,
                                  color: tokens.border,
                                ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
    if (wide) {
      return Scaffold(
        body: SafeArea(
          bottom: false,
          child: Row(
            children: <Widget>[
              SizedBox(width: 420, child: listPane),
              const VerticalDivider(width: 1, thickness: 1),
              Expanded(
                child: selectedId == null
                    ? const AppEmptyState(
                        icon: Icons.receipt_long_outlined,
                        title: 'Seleccioná un pedido',
                        subtitle:
                            'Elegí uno de la lista para ver el detalle acá.',
                      )
                    : OwnerOrderDetailView(
                        key: ValueKey<String>(selectedId),
                        orderId: selectedId,
                        embedded: true,
                        onClose: () => ref
                            .read(selectedOwnerOrderProvider.notifier)
                            .select(null),
                      ),
              ),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: PageCenter(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1080),
            child: listPane,
          ),
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.compact = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final AppTokens tokens = context.tokens;
    final Widget chip = InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 12 : 16,
          vertical: compact ? 6 : 9,
        ),
        decoration: BoxDecoration(
          color: selected
              ? Theme.of(context).colorScheme.primary
              : tokens.surfaceMuted,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: compact ? 12.5 : 13,
            fontWeight: FontWeight.w600,
            color: selected
                ? Theme.of(context).colorScheme.onPrimary
                : tokens.textPrimary,
          ),
        ),
      ),
    );
    if (compact) return chip;
    return Padding(padding: const EdgeInsets.only(right: 8), child: chip);
  }
}

class _OrderRow extends ConsumerWidget {
  const _OrderRow({required this.order});

  final OrderModel order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppTokens tokens = context.tokens;
    final List<OrderItemModel>? items = ref
        .watch(orderItemsProvider(order.id))
        .value;
    final String time = DateFormat('HH:mm').format(order.createdAt.toLocal());
    final bool wide = AdaptiveNavShell.isWide(context);
    final bool selected = ref.watch(selectedOwnerOrderProvider) == order.id;
    return Material(
      color: selected
          ? Theme.of(context).colorScheme.primaryContainer
                .withValues(alpha: 0.5)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          if (wide) {
            ref.read(selectedOwnerOrderProvider.notifier).select(order.id);
          } else {
            context.push('/owner/orders/${order.id}', extra: order);
          }
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
          child: Row(
            children: <Widget>[
              CircleAvatar(
                radius: 19,
                backgroundColor: order.status
                    .color(Theme.of(context).colorScheme)
                    .withValues(alpha: 0.14),
                child: Text(
                  order.customerNameSnapshot.characters.first.toUpperCase(),
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                    color: order.status.color(Theme.of(context).colorScheme),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Text(
                          '#${order.orderNumber}',
                          style: TextStyle(
                            fontSize: 13,
                            color: tokens.textTertiary,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            order.customerNameSnapshot,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                              color: tokens.textPrimary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      items == null ? time : '${items.length} ítems · $time',
                      style: TextStyle(
                        fontSize: 12,
                        color: tokens.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  Text(
                    Formatters.price(order.total),
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                      color: tokens.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  OrderStatusChip(status: order.status),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
