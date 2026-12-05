import 'package:all_commerce/core/constants/app_config.dart';
import 'package:all_commerce/core/constants/delivery_method.dart';
import 'package:all_commerce/core/constants/payment_method.dart';
import 'package:all_commerce/core/constants/plans.dart';
import 'package:all_commerce/core/router/customer_mode.dart';
import 'package:all_commerce/core/tenant/tenant_model.dart';
import 'package:all_commerce/core/tenant/tenant_resolver.dart';
import 'package:all_commerce/core/theme/app_brand.dart';
import 'package:all_commerce/core/theme/app_tokens.dart';
import 'package:all_commerce/core/utils/app_motion.dart';
import 'package:all_commerce/core/utils/formatters.dart';
import 'package:all_commerce/core/utils/share_service.dart';
import 'package:all_commerce/core/widgets/page_center.dart';
import 'package:all_commerce/core/widgets/adaptive_nav_shell.dart';
import 'package:all_commerce/core/widgets/app_avatar.dart';
import 'package:all_commerce/core/widgets/app_card.dart';
import 'package:all_commerce/core/widgets/app_confirm_sheet.dart';
import 'package:all_commerce/core/widgets/app_refresh_button.dart';
import 'package:all_commerce/core/widgets/app_snackbar.dart';
import 'package:all_commerce/core/widgets/app_skeleton.dart';
import 'package:all_commerce/core/widgets/app_states.dart';
import 'package:all_commerce/core/widgets/floating_nav_bar.dart';
import 'package:all_commerce/core/widgets/order_status_chip.dart';
import 'package:all_commerce/core/constants/order_status.dart';

import 'dart:convert';

import 'package:all_commerce/features/auth/data/models/user_model.dart';
import 'package:all_commerce/features/auth/presentation/view_models/auth_providers.dart';
import 'package:all_commerce/features/billing/data/repositories/ai_usage_repository.dart';
import 'package:all_commerce/features/catalog/data/models/product_model.dart';
import 'package:all_commerce/features/catalog/data/repositories/catalog_visits_repository.dart';
import 'package:all_commerce/features/orders/data/models/order_item_model.dart';
import 'package:all_commerce/features/orders/data/models/order_model.dart';
import 'package:all_commerce/features/orders/data/models/sales_metrics.dart';
import 'package:all_commerce/features/orders/data/repositories/order_repository.dart';
import 'package:all_commerce/features/orders/data/services/sales_csv.dart';
import 'package:all_commerce/features/orders/presentation/view_models/owner_orders_providers.dart';
import 'package:all_commerce/features/store/presentation/view_models/owner_products_providers.dart';
import 'package:all_commerce/features/store/presentation/view_models/tenant_settings_controller.dart';
import 'package:all_commerce/features/store/presentation/widgets/store_qr_sheet.dart';
import 'package:all_commerce/core/utils/file_download/file_download.dart';
import 'package:animate_do/animate_do.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart' hide ShareResult;
import 'package:url_launcher/url_launcher.dart';

class OwnerHomeView extends ConsumerStatefulWidget {
  const OwnerHomeView({super.key});

  @override
  ConsumerState<OwnerHomeView> createState() => _OwnerHomeViewState();
}

class _OwnerHomeViewState extends ConsumerState<OwnerHomeView> {
  /// Tenant providers are kept alive for the whole session; refresh the
  /// tenant row once per visit so plan changes made elsewhere are seen.
  String? _refreshedTenantId;

  @override
  Widget build(BuildContext context) {
    final AsyncValue<UserModel?> profileAsync = ref.watch(
      currentProfileProvider,
    );
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: profileAsync.when(
          loading: () => const AppSkeletonList(itemCount: 3, itemHeight: 96),
          error: (Object error, StackTrace stack) => AppErrorState(
            onRetry: () => ref.invalidate(currentProfileProvider),
          ),
          data: (UserModel? profile) {
            final String? tenantId = profile?.tenantId;
            if (tenantId != null && tenantId != _refreshedTenantId) {
              _refreshedTenantId = tenantId;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) {
                  ref.invalidate(tenantByIdProvider(tenantId));
                }
              });
            }
            if (tenantId == null) {
              return const AppEmptyState(
                icon: Icons.storefront_outlined,
                title: 'No encontramos tu local',
              );
            }
            final AsyncValue<TenantModel?> tenantAsync = ref.watch(
              tenantByIdProvider(tenantId),
            );
            return tenantAsync.when(
              loading: () =>
                  const AppSkeletonList(itemCount: 3, itemHeight: 96),
              error: (Object error, StackTrace stack) => AppErrorState(
                onRetry: () => ref.invalidate(tenantByIdProvider(tenantId)),
              ),
              data: (TenantModel? tenant) {
                if (tenant == null) {
                  return const AppEmptyState(
                    icon: Icons.storefront_outlined,
                    title: 'No encontramos tu local',
                  );
                }
                return _OwnerPanel(tenant: tenant);
              },
            );
          },
        ),
      ),
    );
  }
}

/// Section title in the "Linear" style: small caps, tertiary color.
class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text.toUpperCase(),
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.6,
        color: context.tokens.textTertiary,
      ),
    );
  }
}

class _OwnerPanel extends ConsumerWidget {
  const _OwnerPanel({required this.tenant});

  final TenantModel tenant;

  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    final bool? confirm = await showAppConfirmSheet(
      context,
      title: 'Cerrar sesión',
      message: 'Vas a salir de tu cuenta en este dispositivo.',
      confirmLabel: 'Cerrar sesión',
    );
    if (confirm == true) {
      await ref.read(authControllerProvider.notifier).signOut();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppTokens tokens = context.tokens;
    final List<ProductModel>? products = ref
        .watch(ownerProductsProvider(tenant.id))
        .value;
    final List<OrderModel>? orders = ref
        .watch(ownerOrdersProvider(tenant.id))
        .value;
    final AiUsage? aiUsage = ref.watch(aiUsageProvider).value;
    final int pending = orders == null ? 0 : pendingCount(orders);
    final bool expiring = tenant.canPublish && tenant.daysLeft <= 3;
    final String planLine = tenant.plan == PlanType.free
        ? 'Plan Gratis · ${tenant.plan.maxProducts} productos'
        : (tenant.canPublish
              ? 'Plan ${tenant.plan.label} · ${tenant.daysLeft} días restantes'
              : 'Plan vencido');
    final bool wide = AdaptiveNavShell.isWide(context);

    /// One column on phones; two columns on wide screens (status/metrics/
    /// checklist left, sales/orders/catalog right) so the dashboard uses
    /// the desktop space instead of centering a narrow column.
    Widget twoCols(List<Widget> left, List<Widget> right) => wide
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(child: Column(children: left)),
              const SizedBox(width: 28),
              Expanded(child: Column(children: right)),
            ],
          )
        : Column(children: <Widget>[...left, ...right]);

    return PageCenter(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: wide ? 1100 : 720),
        child: RefreshIndicator(
          onRefresh: () => _refresh(ref),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              24,
              16,
              24,
              24 + (wide ? 0 : FloatingNavBar.height),
            ),
            children: <Widget>[
              _FadeInStep(
                step: 0,
                child: _OwnerHero(
                  tenant: tenant,
                  planLine: planLine,
                  planWarning: !tenant.canPublish || expiring,
                  metrics: <({String value, String label, bool highlight})>[
                    (
                      value: '$pending',
                      label: 'Pedidos nuevos',
                      highlight: pending > 0,
                    ),
                    (
                      value: products == null
                          ? '—'
                          : '${products.length}/${tenant.plan.maxProducts}',
                      label: 'Productos',
                      highlight: false,
                    ),
                    (
                      value: tenant.plan == PlanType.free
                          ? 'Gratis'
                          : (tenant.canPublish
                                ? '${tenant.daysLeft} días'
                                : 'Vencido'),
                      label: 'Plan',
                      highlight: false,
                    ),
                    (
                      value: aiUsage == null
                          ? '—'
                          : '${aiUsage.used}/${aiUsage.limit ?? '∞'}',
                      label: 'Análisis IA',
                      highlight: false,
                    ),
                  ],
                  onToggleOpen: () async {
                    final bool ok = await ref
                        .read(tenantSettingsControllerProvider.notifier)
                        .toggleOpen(tenant);
                    if (ok && context.mounted) {
                      showAppSnackBar(
                        context,
                        !tenant.isOpen
                            ? 'Tu local figura como Abierto'
                            : 'Tu local figura como Cerrado',
                      );
                    }
                  },
                  actions: <Widget>[
                    const SizedBox(width: 8),
                    AppRefreshButton(
                      onDark: true,
                      onRefresh: () => _refresh(ref),
                    ),
                    const SizedBox(width: 6),
                    _CircleIcon(
                      onDark: true,
                      icon: Icons.travel_explore_rounded,
                      tooltip: 'Explorar locales (modo cliente)',
                      onTap: () {
                        ref
                            .read(customerModeProvider.notifier)
                            .enterCustomerMode();
                        context.go('/');
                      },
                    ),
                    const SizedBox(width: 6),
                    PopupMenuButton<String>(
                      tooltip: 'Más opciones',
                      icon: const Icon(
                        Icons.more_horiz_rounded,
                        color: Colors.white,
                      ),
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.white.withValues(alpha: 0.16),
                        shape: const CircleBorder(),
                        fixedSize: const Size(40, 40),
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      onSelected: (String v) {
                        switch (v) {
                          case 'admin':
                            context.push('/admin');
                          case 'logout':
                            _signOut(context, ref);
                        }
                      },
                      itemBuilder: (BuildContext context) =>
                          <PopupMenuEntry<String>>[
                            if (ref
                                    .read(currentProfileProvider)
                                    .value
                                    ?.isAdmin ??
                                false)
                              const PopupMenuItem<String>(
                                value: 'admin',
                                child: ListTile(
                                  leading: Icon(
                                    Icons.admin_panel_settings_outlined,
                                  ),
                                  title: Text('Administración'),
                                  contentPadding: EdgeInsets.zero,
                                ),
                              ),
                            const PopupMenuItem<String>(
                              value: 'logout',
                              child: ListTile(
                                leading: Icon(Icons.logout_rounded),
                                title: Text('Cerrar sesión'),
                                contentPadding: EdgeInsets.zero,
                              ),
                            ),
                          ],
                    ),
                  ],
                ),
              ),
              if (!tenant.canPublish) ...<Widget>[
                const SizedBox(height: 16),
                _PlanBanner(tenant: tenant),
              ],
              const SizedBox(height: 16),
              twoCols(
                <Widget>[
                  if (products != null)
                    _FadeInStep(
                      step: 2,
                      child: _ActivationChecklistCard(
                        tenant: tenant,
                        products: products,
                      ),
                    ),
                  _FadeInStep(
                    step: 3,
                    child: Column(
                      children: <Widget>[
                        const SizedBox(height: 16),
                        _QuickActionsCard(tenant: tenant),
                        const SizedBox(height: 16),
                        _TipsCard(
                          tips: <({IconData icon, String text, Color color})>[
                            if (pending > 0)
                              (
                                icon: Icons.notifications_active_outlined,
                                text:
                                    'Tenés $pending pedidos nuevos esperando respuesta',
                                color: Theme.of(context).colorScheme.primary,
                              ),
                            if (products != null)
                              if (products.any(
                                (ProductModel p) =>
                                    p.isActive &&
                                    (p.imageUrl == null || p.imageUrl!.isEmpty),
                              ))
                                (
                                  icon: Icons.photo_library_outlined,
                                  text: 'Hay productos sin foto: la foto vende el doble',
                                  color: tokens.warning,
                                ),
                            if (products != null)
                              if (products.any(
                                (ProductModel p) =>
                                    p.isActive && p.trackStock && p.stock <= 3,
                              ))
                                (
                                  icon: Icons.inventory_2_outlined,
                                  text: 'Stock bajo en algunos productos: actualizá las cantidades',
                                  color: tokens.warning,
                                ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 28),
                ],
                <Widget>[
                  const _SectionTitle('Ventas del mes'),
                  const SizedBox(height: 8),
                  _FadeInStep(
                    step: 4,
                    child: _SalesCard(
                      metricsAsync: ref.watch(
                        ownerSalesMetricsProvider(tenant.id),
                      ),
                      orders: orders ?? const <OrderModel>[],
                    ),
                  ),
                  const SizedBox(height: 16),
                  _WeeklySalesCard(orders: orders ?? const <OrderModel>[]),
                  const SizedBox(height: 16),
                  _StoreInsightsCard(
                    orders: orders ?? const <OrderModel>[],
                    visitsAsync: ref.watch(
                      catalogVisitCountsProvider(tenant.id),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: _ExportCsvButton(tenant: tenant),
                  ),
                  if (pending > 0) ...<Widget>[
                    const SizedBox(height: 28),
                    const _SectionTitle('Pedidos nuevos'),
                    const SizedBox(height: 8),
                    for (final OrderModel o
                        in (orders ?? const <OrderModel>[])
                            .where(
                              (OrderModel o) =>
                                  o.status == OrderStatus.requested,
                            )
                            .take(3))
                      _OrderRow(order: o),
                  ],
                  const SizedBox(height: 28),
                  const _SectionTitle('Últimos pedidos'),
                  const SizedBox(height: 8),
                  if (orders == null)
                    const AppSkeleton(height: 120)
                  else if (orders.isEmpty)
                    const AppEmptyState(
                      icon: Icons.receipt_long_outlined,
                      title: 'Todavía no llegaron pedidos',
                    )
                  else ...<Widget>[
                    for (final (int i, OrderModel order)
                        in orders.take(5).indexed)
                      _FadeInStep(
                        step: 4 + i,
                        child: _OrderRow(order: order),
                      ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () => context.go('/owner/orders'),
                        child: const Text('Ver todos'),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  const _SectionTitle('Tu catálogo'),
                  const SizedBox(height: 8),
                  _FadeInStep(
                    step: 9,
                    child: AppCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              '${ShareService.linkBase}/s/${tenant.slug}',
                              style: TextStyle(color: tokens.textSecondary),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          IconButton(
                            icon: Icon(
                              Icons.copy_outlined,
                              size: 18,
                              color: tokens.textSecondary,
                            ),
                            tooltip: 'Copiar link',
                            onPressed: () async {
                              await Clipboard.setData(
                                ClipboardData(
                                  text:
                                      'https://${ShareService.linkBase}/s/${tenant.slug}',
                                ),
                              );
                              if (context.mounted) {
                                showAppSnackBar(context, 'Link copiado');
                              }
                            },
                          ),
                          IconButton(
                            icon: Icon(
                              Icons.qr_code_2,
                              size: 20,
                              color: tokens.textSecondary,
                            ),
                            tooltip: 'QR del local',
                            onPressed: () => showStoreQrSheet(context, tenant),
                          ),
                          IconButton(
                            icon: Icon(
                              Icons.ios_share_outlined,
                              size: 18,
                              color: tokens.textSecondary,
                            ),
                            tooltip: 'Compartir',
                            onPressed: () async {
                              final ShareResult
                              result = await const ShareService().shareLink(
                                url: ShareService.catalogUrl(tenant.slug),
                                text:
                                    'Mirá el catálogo de ${tenant.name}: precios actualizados y pedidos directo por WhatsApp',
                              );
                              if (context.mounted &&
                                  result == ShareResult.copied) {
                                showAppSnackBar(context, 'Link copiado');
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  _VisitsStats(tenantId: tenant.id),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.storefront_outlined, size: 18),
                      label: const Text('Ver catálogo'),
                      onPressed: () => context.push('/s/${tenant.slug}'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _refresh(WidgetRef ref) async {
    ref.invalidate(tenantByIdProvider(tenant.id));
    ref.invalidate(ownerProductsProvider(tenant.id));
    ref.invalidate(ownerOrdersProvider(tenant.id));
    ref.invalidate(ownerSalesMetricsProvider(tenant.id));
    ref.invalidate(catalogVisitCountsProvider(tenant.id));
    ref.invalidate(aiUsageProvider);
    await ref
        .read(tenantByIdProvider(tenant.id).future)
        .catchError((Object _) => null);
  }
}

class _CircleIcon extends StatelessWidget {
  const _CircleIcon({
    required this.icon,
    required this.onTap,
    this.tooltip,
    this.onDark = false,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final AppTokens tokens = context.tokens;
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: onDark ? Colors.white.withValues(alpha: 0.16) : tokens.surface,
        border: onDark ? null : Border.all(color: tokens.border),
        shape: BoxShape.circle,
      ),
      child: IconButton(
        padding: EdgeInsets.zero,
        tooltip: tooltip,
        icon: Icon(
          icon,
          size: 18,
          color: onDark ? Colors.white : tokens.textPrimary,
        ),
        onPressed: onTap,
      ),
    );
  }
}

/// Dashboard hero: the store's own brand gradient with name, plan, the
/// open/closed toggle and the four key numbers, all in one glance.
class _OwnerHero extends StatelessWidget {
  const _OwnerHero({
    required this.tenant,
    required this.planLine,
    required this.planWarning,
    required this.metrics,
    required this.actions,
    required this.onToggleOpen,
  });

  final TenantModel tenant;
  final String planLine;
  final bool planWarning;
  final List<({String value, String label, bool highlight})> metrics;
  final List<Widget> actions;
  final VoidCallback onToggleOpen;

  @override
  Widget build(BuildContext context) {
    final Color brand = tenant.primaryColorValue;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: AppBrand.tenantGradient(brand),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: brand.withValues(alpha: 0.28),
            blurRadius: 30,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: <Widget>[
          Positioned(
            right: -50,
            top: -70,
            child: Container(
              width: 220,
              height: 220,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.1),
                  width: 28,
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2),
                      ),
                      child: AppAvatar(tenant: tenant, size: 44),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            tenant.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.4,
                            ),
                          ),
                          InkWell(
                            onTap: () => context.push('/owner/plans'),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                if (planWarning) ...const <Widget>[
                                  Icon(
                                    Icons.warning_amber_rounded,
                                    size: 14,
                                    color: Color(0xFFFDE68A),
                                  ),
                                  SizedBox(width: 4),
                                ],
                                Flexible(
                                  child: Text(
                                    planLine,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: planWarning
                                          ? const Color(0xFFFDE68A)
                                          : Colors.white.withValues(
                                              alpha: 0.85,
                                            ),
                                    ),
                                  ),
                                ),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  size: 16,
                                  color: Colors.white.withValues(alpha: 0.85),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    ...actions,
                  ],
                ),
                const SizedBox(height: 18),
                Material(
                  color: Colors.white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(16),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: onToggleOpen,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
                      child: Row(
                        children: <Widget>[
                          Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              color: tenant.isOpen
                                  ? const Color(0xFF4ADE80)
                                  : Colors.white54,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              tenant.openingHours != null &&
                                      tenant.openingHours!.trim().isNotEmpty
                                  ? '${tenant.isOpen ? 'Abierto' : 'Cerrado'}'
                                        ' · ${tenant.openingHours}'
                                  : (tenant.isOpen
                                        ? 'Local abierto'
                                        : 'Local cerrado'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Switch.adaptive(
                            value: tenant.isOpen,
                            activeTrackColor: const Color(0xFF22C55E),
                            onChanged: (_) => onToggleOpen(),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                LayoutBuilder(
                  builder: (BuildContext context, BoxConstraints c) {
                    final int perRow = c.maxWidth < 380 ? 2 : 4;
                    final List<Widget> cells = <Widget>[
                      for (final m in metrics)
                        _HeroMetric(
                          value: m.value,
                          label: m.label,
                          highlight: m.highlight,
                        ),
                    ];
                    return Column(
                      children: <Widget>[
                        for (int i = 0; i < cells.length; i += perRow)
                          Padding(
                            padding: EdgeInsets.only(top: i == 0 ? 0 : 10),
                            child: Row(
                              children: <Widget>[
                                for (
                                  int j = i;
                                  j < i + perRow;
                                  j++
                                ) ...<Widget>[
                                  if (j > i) const SizedBox(width: 10),
                                  Expanded(
                                    child: j < cells.length
                                        ? cells[j]
                                        : const SizedBox(),
                                  ),
                                ],
                              ],
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroMetric extends StatelessWidget {
  const _HeroMetric({
    required this.value,
    required this.label,
    required this.highlight,
  });

  final String value;
  final String label;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: highlight ? Colors.white : Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.6,
                color: highlight ? const Color(0xFF0B0F19) : Colors.white,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: highlight
                  ? const Color(0xFF5B6472)
                  : Colors.white.withValues(alpha: 0.8),
            ),
          ),
        ],
      ),
    );
  }
}

/// Staggered [FadeInUp] entrance used across the owner dashboard sections.
class _FadeInStep extends StatelessWidget {
  const _FadeInStep({required this.step, required this.child});

  final int step;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!AppMotion.enabled(context)) return child;
    return FadeInUp(
      duration: const Duration(milliseconds: 300),
      delay: Duration(milliseconds: step * 60),
      from: 16,
      child: child,
    );
  }
}

class _OrderRow extends StatelessWidget {
  const _OrderRow({required this.order});

  final OrderModel order;

  @override
  Widget build(BuildContext context) {
    final AppTokens tokens = context.tokens;
    return InkWell(
      onTap: () => context.push('/owner/orders/${order.id}', extra: order),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    '#${order.orderNumber} · '
                    '${order.customerNameSnapshot}',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: tokens.textPrimary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  OrderStatusChip(status: order.status),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                Text(
                  Formatters.price(order.total),
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: tokens.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  Formatters.dateTime(order.createdAt),
                  style: TextStyle(fontSize: 12, color: tokens.textTertiary),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Compact warning banner shown when the plan no longer allows publishing.
class _PlanBanner extends StatelessWidget {
  const _PlanBanner({required this.tenant});

  final TenantModel tenant;

  @override
  Widget build(BuildContext context) {
    final AppTokens tokens = context.tokens;
    final String whatsapp = AppConfig.supportWhatsapp;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.warning.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.warning.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: <Widget>[
          Icon(Icons.lock_clock_outlined, color: tokens.warning),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Tu prueba terminó. Activá un plan para seguir '
              'publicando.',
              style: TextStyle(fontSize: 13, color: tokens.textPrimary),
            ),
          ),
          TextButton(
            onPressed: () => context.push('/owner/plans'),
            child: const Text('Ver planes'),
          ),
          TextButton(
            onPressed: whatsapp.isEmpty
                ? null
                : () => launchUrl(
                    Uri.parse(
                      'https://wa.me/$whatsapp?text='
                      '${Uri.encodeComponent('Hola! Quiero activar un plan de AllCommerce para mi local ${tenant.name} (${tenant.slug}).')}',
                    ),
                    mode: LaunchMode.externalApplication,
                  ),
            child: const Text('WhatsApp'),
          ),
        ],
      ),
    );
  }
}

const List<String> _monthNames = <String>[
  'enero',
  'febrero',
  'marzo',
  'abril',
  'mayo',
  'junio',
  'julio',
  'agosto',
  'septiembre',
  'octubre',
  'noviembre',
  'diciembre',
];

/// "Ventas del mes": total del mes, comparativa con el mes anterior,
/// desglose rápido (hoy, compra promedio, mes anterior) y top productos.
class _SalesCard extends StatelessWidget {
  const _SalesCard({required this.metricsAsync, required this.orders});

  final AsyncValue<SalesMetrics> metricsAsync;
  final List<OrderModel> orders;

  @override
  Widget build(BuildContext context) {
    final AppTokens tokens = context.tokens;
    final DateTime now = DateTime.now();
    double todayTotal = 0;
    int todayCount = 0;
    for (final OrderModel o in orders) {
      if (o.status == OrderStatus.rejected) continue;
      final DateTime d = o.createdAt.toLocal();
      if (d.year == now.year && d.month == now.month && d.day == now.day) {
        todayTotal += o.total;
        todayCount++;
      }
    }

    return metricsAsync.when(
      loading: () => const AppSkeleton(height: 120),
      error: (Object e, StackTrace s) => const SizedBox.shrink(),
      data: (SalesMetrics m) {
        final double? delta = m.monthOverMonthDelta;
        final double avgTicket = m.monthCount > 0
            ? m.monthTotal / m.monthCount
            : 0;
        final double maxProductRev = m.topProducts.isEmpty
            ? 0
            : m.topProducts
                  .map((SalesTopProduct p) => p.revenue)
                  .reduce((double a, double b) => a > b ? a : b);
        return AppCard(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          Formatters.price(m.monthTotal),
                          style: Theme.of(context).textTheme.headlineMedium
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${m.monthCount} pedidos en '
                          '${_monthNames[DateTime.now().month - 1]}',
                          style: TextStyle(
                            fontSize: 13,
                            color: tokens.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (delta != null)
                    _DeltaPill(delta: delta)
                  else if (m.monthCount > 0 && m.prevCount == 0)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.surfaceMuted,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        'Primer mes',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: tokens.textSecondary,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: <Widget>[
                  Expanded(
                    child: _MiniStatBox(
                      label: 'Vendido hoy',
                      value: Formatters.price(todayTotal),
                      helper: todayCount == 1
                          ? '1 pedido hoy'
                          : '$todayCount pedidos hoy',
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _MiniStatBox(
                      label: 'Compra prom.',
                      value: Formatters.price(avgTicket),
                      helper: 'gasto por pedido',
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _MiniStatBox(
                      label: 'Mes pasado',
                      value: Formatters.price(m.prevTotal),
                      helper: '${m.prevCount} pedidos',
                    ),
                  ),
                ],
              ),
              if (m.topProducts.isNotEmpty) ...<Widget>[
                const SizedBox(height: 14),
                Divider(height: 1, color: tokens.border),
                const SizedBox(height: 10),
                Text(
                  'MÁS VENDIDOS DEL MES',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.6,
                    color: tokens.textTertiary,
                  ),
                ),
                for (final (int i, SalesTopProduct p) in m.topProducts.indexed)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Container(
                              width: 22,
                              height: 22,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: tokens.surfaceMuted,
                                shape: BoxShape.circle,
                              ),
                              child: Text(
                                '${i + 1}',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: tokens.textSecondary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                p.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: tokens.textPrimary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              Formatters.qtyLabel(p.quantity, p.unit),
                              style: TextStyle(
                                fontSize: 12,
                                color: tokens.textTertiary,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              Formatters.price(p.revenue),
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: tokens.textPrimary,
                              ),
                            ),
                          ],
                        ),
                        if (maxProductRev > 0) ...<Widget>[
                          const SizedBox(height: 4),
                          Padding(
                            padding: const EdgeInsets.only(left: 32),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(999),
                              child: LinearProgressIndicator(
                                value: (p.revenue / maxProductRev).clamp(
                                  0.06,
                                  1.0,
                                ),
                                minHeight: 4,
                                backgroundColor: tokens.surfaceMuted,
                              ),
                            ),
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
    );
  }
}

class _MiniStatBox extends StatelessWidget {
  const _MiniStatBox({
    required this.label,
    required this.value,
    required this.helper,
  });

  final String label;
  final String value;
  final String helper;

  @override
  Widget build(BuildContext context) {
    final AppTokens tokens = context.tokens;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: tokens.surfaceMuted.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tokens.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: tokens.textSecondary,
            ),
          ),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: tokens.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            helper,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 10.5, color: tokens.textTertiary),
          ),
        ],
      ),
    );
  }
}

/// Desglose claro del mes: conversión de visitas en pedidos, estados de los
/// pedidos y preferencias de pago/entrega de los clientes.
class _StoreInsightsCard extends StatelessWidget {
  const _StoreInsightsCard({required this.orders, required this.visitsAsync});

  final List<OrderModel> orders;
  final AsyncValue<CatalogVisitCounts> visitsAsync;

  @override
  Widget build(BuildContext context) {
    final AppTokens tokens = context.tokens;
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final DateTime now = DateTime.now();

    final List<OrderModel> monthOrders = orders.where((OrderModel o) {
      final DateTime d = o.createdAt.toLocal();
      return d.year == now.year && d.month == now.month;
    }).toList();

    final DateTime today = DateTime(now.year, now.month, now.day);
    int weekOrdersCount = 0;
    for (final OrderModel o in orders) {
      if (o.status == OrderStatus.rejected) continue;
      final DateTime d = o.createdAt.toLocal();
      final int daysAgo = today
          .difference(DateTime(d.year, d.month, d.day))
          .inDays;
      if (daysAgo >= 0 && daysAgo < 7) weekOrdersCount++;
    }

    int requestedCount = 0;
    int inProgressCount = 0;
    int deliveredCount = 0;
    int rejectedCount = 0;

    int cashCount = 0;
    int transferCount = 0;
    int mpCount = 0;
    int pickupCount = 0;
    int deliveryCount = 0;

    for (final OrderModel o in monthOrders) {
      switch (o.status) {
        case OrderStatus.requested:
          requestedCount++;
        case OrderStatus.preparing:
        case OrderStatus.ready:
          inProgressCount++;
        case OrderStatus.delivered:
          deliveredCount++;
        case OrderStatus.rejected:
          rejectedCount++;
      }
      if (o.status == OrderStatus.rejected) continue;
      switch (o.paymentMethod) {
        case PaymentMethod.cash:
          cashCount++;
        case PaymentMethod.transfer:
          transferCount++;
        case PaymentMethod.mercadoPago:
          mpCount++;
      }
      switch (o.deliveryMethod) {
        case DeliveryMethod.pickup:
          pickupCount++;
        case DeliveryMethod.delivery:
          deliveryCount++;
      }
    }

    final int validMonthCount = cashCount + transferCount + mpCount;
    final CatalogVisitCounts? visits = visitsAsync.value;
    final int weekVisits = visits?.week ?? 0;
    final double? conversionPct = weekVisits > 0
        ? (weekOrdersCount / weekVisits * 100).clamp(0.0, 100.0)
        : null;

    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.insights_rounded, size: 18, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Resumen de actividad del mes',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: tokens.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // 1. Conversión de visitas -> pedidos
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.07),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: scheme.primary.withValues(alpha: 0.18)),
            ),
            child: Row(
              children: <Widget>[
                Icon(
                  Icons.visibility_outlined,
                  size: 20,
                  color: scheme.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '$weekVisits ${weekVisits == 1 ? 'visita' : 'visitas'} '
                        'al catálogo → $weekOrdersCount '
                        '${weekOrdersCount == 1 ? 'pedido' : 'pedidos'} (7 días)',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: tokens.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        conversionPct == null
                            ? 'Compartí tu link o QR para sumar visitas'
                            : 'El ${conversionPct.toStringAsFixed(0)}% de las visitas de la semana terminó en pedido',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: tokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // 2. Estados de pedidos del mes
          Text(
            'ESTADOS DE PEDIDOS ESTE MES',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.6,
              color: tokens.textTertiary,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              Expanded(
                child: _StatusCountChip(
                  label: 'Nuevos',
                  count: requestedCount,
                  color: scheme.primary,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _StatusCountChip(
                  label: 'En curso',
                  count: inProgressCount,
                  color: tokens.warning,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _StatusCountChip(
                  label: 'Entregados',
                  count: deliveredCount,
                  color: tokens.success,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _StatusCountChip(
                  label: 'Rechazados',
                  count: rejectedCount,
                  color: tokens.danger,
                ),
              ),
            ],
          ),
          if (validMonthCount > 0) ...<Widget>[
            const SizedBox(height: 14),
            Divider(height: 1, color: tokens.border),
            const SizedBox(height: 10),
            Text(
              'CÓMO TE PAGAN Y CÓMO RECIBEN',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.6,
                color: tokens.textTertiary,
              ),
            ),
            const SizedBox(height: 8),
            _PreferenceLine(
              icon: Icons.payments_outlined,
              items: <({String label, int count})>[
                (label: 'Efectivo', count: cashCount),
                (label: 'Transferencia', count: transferCount),
                (label: 'Mercado Pago', count: mpCount),
              ],
              total: validMonthCount,
            ),
            const SizedBox(height: 6),
            _PreferenceLine(
              icon: Icons.local_shipping_outlined,
              items: <({String label, int count})>[
                (label: 'Retiro en local', count: pickupCount),
                (label: 'Envío a domicilio', count: deliveryCount),
              ],
              total: validMonthCount,
            ),
          ],
        ],
      ),
    );
  }
}

class _StatusCountChip extends StatelessWidget {
  const _StatusCountChip({
    required this.label,
    required this.count,
    required this.color,
  });

  final String label;
  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final AppTokens tokens = context.tokens;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
      decoration: BoxDecoration(
        color: count > 0 ? color.withValues(alpha: 0.1) : tokens.surfaceMuted,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        children: <Widget>[
          Text(
            '$count',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: count > 0 ? color : tokens.textSecondary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 10.5, color: tokens.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _PreferenceLine extends StatelessWidget {
  const _PreferenceLine({
    required this.icon,
    required this.items,
    required this.total,
  });

  final IconData icon;
  final List<({String label, int count})> items;
  final int total;

  @override
  Widget build(BuildContext context) {
    final AppTokens tokens = context.tokens;
    final List<String> parts = <String>[
      for (final item in items)
        if (item.count > 0)
          '${item.label} ${(item.count / total * 100).round()}% (${item.count})',
    ];
    return Row(
      children: <Widget>[
        Icon(icon, size: 15, color: tokens.textTertiary),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            parts.isEmpty ? 'Sin datos todavía' : parts.join(' · '),
            style: TextStyle(fontSize: 12, color: tokens.textSecondary),
          ),
        ),
      ],
    );
  }
}

/// Green/red pill with the month-over-month percent change.
class _DeltaPill extends StatelessWidget {
  const _DeltaPill({required this.delta});

  final double delta;

  @override
  Widget build(BuildContext context) {
    final AppTokens tokens = context.tokens;
    final bool up = delta >= 0;
    final Color color = up ? tokens.success : tokens.danger;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            up ? Icons.trending_up_rounded : Icons.trending_down_rounded,
            size: 14,
            color: color,
          ),
          const SizedBox(width: 4),
          Text(
            '${delta > 0 ? '+' : ''}${delta.toStringAsFixed(0)}%',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _ActivationStep {
  const _ActivationStep({
    required this.title,
    required this.subtitle,
    required this.done,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool done;
  final VoidCallback onTap;
}

class _ActivationChecklistCard extends StatelessWidget {
  const _ActivationChecklistCard({
    required this.tenant,
    required this.products,
  });

  final TenantModel tenant;
  final List<ProductModel> products;

  @override
  Widget build(BuildContext context) {
    final AppTokens tokens = context.tokens;
    final Color primary = Theme.of(context).colorScheme.primary;
    final int activeProducts = products
        .where((ProductModel p) => p.isActive)
        .length;
    final bool hasLogo =
        tenant.logoUrl != null && tenant.logoUrl!.trim().isNotEmpty;
    final bool hasLocation = tenant.lat != null && tenant.lng != null;
    final bool hasHoursOrPayments =
        (tenant.openingHours?.trim().isNotEmpty ?? false) ||
        (tenant.transferAlias?.trim().isNotEmpty ?? false) ||
        (tenant.mercadoPagoLink?.trim().isNotEmpty ?? false);
    final bool hasThreeProducts = activeProducts >= 3;

    final List<_ActivationStep> steps = <_ActivationStep>[
      _ActivationStep(
        title: 'Subí el logo de tu local',
        subtitle: 'Le da identidad a tu catálogo y tarjeta del directorio',
        done: hasLogo,
        onTap: () => context.go('/owner/settings'),
      ),
      _ActivationStep(
        title: 'Marcá tu ubicación en el mapa',
        subtitle: 'Para que los vecinos te encuentren en el mapa',
        done: hasLocation,
        onTap: () => context.go('/owner/settings'),
      ),
      _ActivationStep(
        title: 'Cargá horarios o alias de cobro',
        subtitle: 'Ahorrá preguntas repetidas por WhatsApp',
        done: hasHoursOrPayments,
        onTap: () => context.go('/owner/settings'),
      ),
      _ActivationStep(
        title: 'Publicá al menos 3 productos ($activeProducts/3)',
        subtitle: 'Usá la cámara con IA para cargarlos en segundos',
        done: hasThreeProducts,
        onTap: () => context.push('/owner/products/new'),
      ),
    ];

    final int completed = steps.where((_ActivationStep s) => s.done).length;
    if (completed == steps.length) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: AppCard(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(Icons.rocket_launch_outlined, size: 18, color: primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Dejá tu catálogo listo para vender',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: tokens.textPrimary,
                    ),
                  ),
                ),
                Text(
                  '$completed/${steps.length}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: primary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: completed / steps.length,
                minHeight: 6,
                backgroundColor: tokens.surfaceMuted,
              ),
            ),
            const SizedBox(height: 8),
            for (final _ActivationStep step in steps)
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: step.done ? null : step.onTap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: <Widget>[
                      Icon(
                        step.done
                            ? Icons.check_circle_rounded
                            : Icons.radio_button_unchecked_rounded,
                        size: 20,
                        color: step.done ? tokens.success : tokens.textTertiary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              step.title,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: step.done
                                    ? tokens.textSecondary
                                    : tokens.textPrimary,
                                decoration: step.done
                                    ? TextDecoration.lineThrough
                                    : null,
                              ),
                            ),
                            if (!step.done)
                              Text(
                                step.subtitle,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: tokens.textSecondary,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (!step.done)
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 18,
                          color: tokens.textTertiary,
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Quick action shortcuts for the most common owner tasks.
class _QuickActionsCard extends StatelessWidget {
  const _QuickActionsCard({required this.tenant});

  final TenantModel tenant;

  @override
  Widget build(BuildContext context) {
    final AppTokens tokens = context.tokens;
    Widget action(IconData icon, String label, VoidCallback onTap) {
      return Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Column(
              children: <Widget>[
                Icon(icon, size: 22, color: tokens.textPrimary),
                const SizedBox(height: 4),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11, color: tokens.textSecondary),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Row(
        children: <Widget>[
          action(
            Icons.add_a_photo_outlined,
            'Subir\nproducto',
            () => context.push('/owner/products/new'),
          ),
          action(
            Icons.ios_share_outlined,
            'Compartir\ncatálogo',
            () => const ShareService().shareLink(
              url: ShareService.catalogUrl(tenant.slug),
              text: 'Mirá el catálogo de ${tenant.name}',
            ),
          ),
          action(Icons.link_rounded, 'Copiar\nlink', () async {
            await Clipboard.setData(
              ClipboardData(
                text: 'https://${ShareService.linkBase}/s/${tenant.slug}',
              ),
            );
            if (context.mounted) showAppSnackBar(context, 'Link copiado');
          }),
          action(
            Icons.storefront_outlined,
            'Ver como\ncliente',
            () => context.push('/s/${tenant.slug}'),
          ),
        ],
      ),
    );
  }
}

/// Contextual tips computed from live data (pending orders, missing
/// photos, low stock, plan status).
class _TipsCard extends StatelessWidget {
  const _TipsCard({required this.tips});

  final List<({IconData icon, String text, Color color})> tips;

  @override
  Widget build(BuildContext context) {
    if (tips.isEmpty) return const SizedBox.shrink();
    final AppTokens tokens = context.tokens;
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          for (final ({IconData icon, String text, Color color}) tip in tips)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: <Widget>[
                  Icon(tip.icon, size: 18, color: tip.color),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      tip.text,
                      style: TextStyle(fontSize: 13, color: tokens.textPrimary),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Mini bar chart of sales totals for the last 7 days (built from the
/// already-loaded orders list, no extra queries).
class _WeeklySalesCard extends StatelessWidget {
  const _WeeklySalesCard({required this.orders});

  final List<OrderModel> orders;

  @override
  Widget build(BuildContext context) {
    final AppTokens tokens = context.tokens;
    final DateTime now = DateTime.now();
    final List<double> totals = List<double>.filled(7, 0);
    final List<String> labels = <String>[];
    const List<String> dow = <String>['Lu', 'Ma', 'Mi', 'Ju', 'Vi', 'Sa', 'Do'];
    for (int i = 0; i < 7; i++) {
      final DateTime day = DateTime(
        now.year,
        now.month,
        now.day,
      ).subtract(Duration(days: 6 - i));
      labels.add(dow[day.weekday - 1]);
      for (final OrderModel o in orders) {
        final DateTime d = o.createdAt.toLocal();
        if (d.year == day.year && d.month == day.month && d.day == day.day) {
          totals[i] += o.total;
        }
      }
    }
    final double maxV = totals.fold<double>(
      0,
      (double a, double b) => a > b ? a : b,
    );
    final double week = totals.fold<double>(0, (double a, double b) => a + b);
    // Same window one week earlier (days 7–13 ago) for the delta chip.
    final DateTime today = DateTime(now.year, now.month, now.day);
    double prevWeek = 0;
    for (final OrderModel o in orders) {
      final DateTime d = o.createdAt.toLocal();
      final int daysAgo = today
          .difference(DateTime(d.year, d.month, d.day))
          .inDays;
      if (daysAgo >= 7 && daysAgo < 14) prevWeek += o.total;
    }
    final double? deltaPct = prevWeek > 0
        ? (week - prevWeek) / prevWeek * 100
        : null;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'Esta semana: ${Formatters.price(week)}',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: tokens.textPrimary,
                  ),
                ),
              ),
              if (deltaPct != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: (deltaPct >= 0 ? tokens.success : tokens.danger)
                        .withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${deltaPct >= 0 ? '+' : ''}'
                    '${deltaPct.toStringAsFixed(0)}% vs sem. anterior',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: deltaPct >= 0 ? tokens.success : tokens.danger,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 84,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                for (int i = 0; i < 7; i++)
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: <Widget>[
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 400),
                          curve: Curves.easeOutCubic,
                          height: maxV <= 0
                              ? 4
                              : (totals[i] / maxV * 56).clamp(4.0, 56.0),
                          margin: const EdgeInsets.symmetric(horizontal: 4),
                          decoration: BoxDecoration(
                            color: totals[i] > 0
                                ? Theme.of(context).colorScheme.primary
                                : tokens.surfaceMuted,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          labels[i],
                          style: TextStyle(
                            fontSize: 10,
                            color: tokens.textTertiary,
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
    );
  }
}

/// Visit counters for the owner's catalog (week + all-time).
class _VisitsStats extends ConsumerWidget {
  const _VisitsStats({required this.tenantId});

  final String tenantId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppTokens tokens = context.tokens;
    final AsyncValue<CatalogVisitCounts> counts = ref.watch(
      catalogVisitCountsProvider(tenantId),
    );
    return counts.when(
      loading: () => const SizedBox.shrink(),
      error: (_, _) => const SizedBox.shrink(),
      data: (CatalogVisitCounts c) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(
          children: <Widget>[
            Icon(
              Icons.visibility_outlined,
              size: 16,
              color: tokens.textTertiary,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                '${c.week} ${c.week == 1 ? 'visita' : 'visitas'} esta '
                'semana · ${c.total} en total',
                style: TextStyle(fontSize: 12, color: tokens.textTertiary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Downloads the current month's orders as an Excel-friendly CSV.
class _ExportCsvButton extends ConsumerStatefulWidget {
  const _ExportCsvButton({required this.tenant});

  final TenantModel tenant;

  @override
  ConsumerState<_ExportCsvButton> createState() => _ExportCsvButtonState();
}

class _ExportCsvButtonState extends ConsumerState<_ExportCsvButton> {
  bool _busy = false;

  Future<void> _export() async {
    setState(() => _busy = true);
    try {
      final OrderRepository repo = ref.read(orderRepositoryProvider);
      final List<OrderModel> orders = await repo.listByTenant(widget.tenant.id);
      final DateTime now = DateTime.now();
      final List<OrderModel> month = orders
          .where(
            (OrderModel o) =>
                o.createdAt.year == now.year && o.createdAt.month == now.month,
          )
          .toList();
      if (!mounted) return;
      if (month.isEmpty) {
        showAppSnackBar(context, 'No hay pedidos este mes todavía');
        return;
      }
      final List<OrderItemModel> items = await repo.listItemsByTenant(
        widget.tenant.id,
      );
      final Set<String> ids = month.map((OrderModel o) => o.id).toSet();
      final Map<String, List<OrderItemModel>> byOrder =
          <String, List<OrderItemModel>>{};
      for (final OrderItemModel item in items) {
        if (ids.contains(item.orderId)) {
          byOrder.putIfAbsent(item.orderId, () => <OrderItemModel>[]).add(item);
        }
      }
      final String csv = SalesCsv.build(month, byOrder);
      final Uint8List bytes = Uint8List.fromList(utf8.encode('﻿$csv'));
      final String name =
          'ventas-'
          '${DateFormat('yyyy-MM').format(now)}.csv';
      final bool downloaded = await downloadFile(
        filename: name,
        bytes: bytes,
        mimeType: 'text/csv',
      );
      if (!downloaded) {
        await SharePlus.instance.share(
          ShareParams(
            files: <XFile>[
              XFile.fromData(bytes, mimeType: 'text/csv', name: name),
            ],
            subject: 'Ventas ${DateFormat('MM/yyyy').format(now)}',
          ),
        );
      }
      if (mounted) {
        showAppSnackBar(context, 'CSV con ${month.length} pedidos exportado');
      }
    } catch (_) {
      if (mounted) {
        showAppSnackBar(context, 'No se pudo exportar el CSV', isError: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      onPressed: _busy ? null : _export,
      icon: _busy
          ? const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.download_outlined, size: 16),
      label: Text(_busy ? 'Exportando…' : 'Exportar CSV del mes'),
    );
  }
}
