import 'package:all_commerce/core/theme/app_tokens.dart';
import 'package:all_commerce/core/widgets/page_center.dart';
import 'package:all_commerce/core/widgets/adaptive_nav_shell.dart';
import 'package:all_commerce/core/widgets/app_back_button.dart';
import 'package:all_commerce/core/widgets/app_card.dart';
import 'package:all_commerce/core/widgets/app_confirm_sheet.dart';
import 'package:all_commerce/core/widgets/app_refresh_button.dart';
import 'package:all_commerce/core/widgets/app_skeleton.dart';
import 'package:all_commerce/core/widgets/app_snackbar.dart';
import 'package:all_commerce/core/widgets/app_states.dart';
import 'package:all_commerce/core/utils/snackbar.dart';
import 'package:all_commerce/features/auth/presentation/view_models/auth_providers.dart';
import 'package:all_commerce/features/store/data/models/coupon_model.dart';
import 'package:all_commerce/features/store/presentation/view_models/coupon_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Owner screen to create/activate/delete discount coupons
/// (code + discount percent). Customers apply the code at checkout.
class CouponsView extends ConsumerWidget {
  const CouponsView({super.key});

  static final RegExp _codeRe = RegExp(r'^[A-Z0-9]{3,20}$');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppTokens tokens = context.tokens;
    final String? tenantId = ref.watch(currentProfileProvider).value?.tenantId;
    if (tenantId == null) {
      return const Scaffold(
        body: AppEmptyState(
          icon: Icons.storefront_outlined,
          title: 'No encontramos tu local',
        ),
      );
    }
    final AsyncValue<List<CouponModel>> couponsAsync = ref.watch(
      ownerCouponsProvider(tenantId),
    );
    return Scaffold(
      appBar: AppBar(
        leading: const AppBackButton(fallback: '/owner'),
        title: const Text('Cupones'),
        actions: <Widget>[
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: AppRefreshButton(
              onRefresh: () async =>
                  ref.invalidate(ownerCouponsProvider(tenantId)),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: PageCenter(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Text(
                        'Creá códigos de descuento para tus clientes. '
                        'Los aplican al confirmar el pedido.',
                        style: TextStyle(
                          fontSize: 13,
                          color: tokens.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('Nuevo cupón'),
                        onPressed: () =>
                            _showCreateSheet(context, ref, tenantId),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: couponsAsync.when(
                    loading: () =>
                        const AppSkeletonList(itemCount: 4, itemHeight: 64),
                    error: (Object e, StackTrace s) => AppErrorState(
                      onRetry: () =>
                          ref.invalidate(ownerCouponsProvider(tenantId)),
                    ),
                    data: (List<CouponModel> coupons) {
                      if (coupons.isEmpty) {
                        return const AppEmptyState(
                          icon: Icons.local_offer_outlined,
                          title: 'Todavía no tenés cupones',
                          subtitle: 'Creá uno como PROMO10 y compartilo con tus clientes.',
                        );
                      }
                      return ListView.separated(
                        padding: EdgeInsets.fromLTRB(
                          16,
                          4,
                          16,
                          AdaptiveNavShell.isWide(context) ? 24 : 96,
                        ),
                        itemCount: coupons.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (BuildContext context, int i) =>
                            _CouponTile(coupon: coupons[i]),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showCreateSheet(BuildContext context, WidgetRef ref, String tenantId) {
    final TextEditingController codeCtrl = TextEditingController();
    final TextEditingController valueCtrl = TextEditingController();
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (BuildContext sheetContext) {
        bool busy = false;
        String type = 'percent';
        String? error;
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setState) {
            Future<void> save() async {
              final String code = codeCtrl.text.trim().toUpperCase();
              final double? value = double.tryParse(
                valueCtrl.text.trim().replaceAll(',', '.'),
              );
              if (!_codeRe.hasMatch(code)) {
                setState(
                  () => error = 'El código debe tener 3 a 20 letras/números (sin espacios).',
                );
                return;
              }
              if (type == 'percent' &&
                  (value == null || value < 1 || value > 100)) {
                setState(() => error = 'El descuento debe ser entre 1 y 100%.');
                return;
              }
              if (type == 'fixed' && (value == null || value <= 0)) {
                setState(() => error = 'Ingresá un monto mayor a 0.');
                return;
              }
              setState(() {
                busy = true;
                error = null;
              });
              try {
                await ref
                    .read(couponRepositoryProvider)
                    .create(
                      tenantId: tenantId,
                      code: code,
                      discountType: type,
                      discountPercent: type == 'percent'
                          ? value!.round()
                          : null,
                      discountAmount: type == 'fixed' ? value : null,
                    );
                ref.invalidate(ownerCouponsProvider(tenantId));
                if (context.mounted) {
                  Navigator.of(context).pop();
                  showAppSnackBar(context, 'Cupón $code creado');
                }
              } catch (_) {
                setState(() {
                  busy = false;
                  error =
                      'No se pudo crear: el código ya existe o '
                      'hubo un error de red.';
                });
              }
            }

            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                20,
                20,
                MediaQuery.viewInsetsOf(context).bottom + 20,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    'Nuevo cupón',
                    style: Theme.of(context).textTheme.titleLarge
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: codeCtrl,
                    textCapitalization: TextCapitalization.characters,
                    inputFormatters: <TextInputFormatter>[
                      FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9]')),
                      LengthLimitingTextInputFormatter(20),
                    ],
                    decoration: const InputDecoration(
                      labelText: 'Código',
                      hintText: 'PROMO10',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 12),
                  SegmentedButton<String>(
                    segments: const <ButtonSegment<String>>[
                      ButtonSegment<String>(
                        value: 'percent',
                        label: Text('Porcentaje'),
                        icon: Icon(Icons.percent_rounded, size: 16),
                      ),
                      ButtonSegment<String>(
                        value: 'fixed',
                        label: Text('Monto fijo'),
                        icon: Icon(Icons.payments_outlined, size: 16),
                      ),
                    ],
                    selected: <String>{type},
                    onSelectionChanged: (Set<String> v) =>
                        setState(() => type = v.first),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: valueCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: <TextInputFormatter>[
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                      LengthLimitingTextInputFormatter(9),
                    ],
                    decoration: InputDecoration(
                      labelText: type == 'percent'
                          ? 'Descuento %'
                          : 'Descuento \$',
                      hintText: type == 'percent' ? '10' : '500',
                      suffixText: type == 'percent' ? '%' : null,
                      prefixText: type == 'fixed' ? r'$ ' : null,
                    ),
                  ),
                  if (error != null) ...<Widget>[
                    const SizedBox(height: 10),
                    Text(
                      error!,
                      style: TextStyle(
                        fontSize: 13,
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: busy ? null : save,
                    child: Text(busy ? 'Creando...' : 'Crear cupón'),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _CouponTile extends ConsumerWidget {
  const _CouponTile({required this.coupon});

  final CouponModel coupon;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppTokens tokens = context.tokens;
    final String? tenantId = ref.watch(currentProfileProvider).value?.tenantId;
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
      child: Row(
        children: <Widget>[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: scheme.primary.withValues(alpha: 0.25)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  Icons.confirmation_num_outlined,
                  size: 16,
                  color: scheme.primary,
                ),
                const SizedBox(width: 6),
                Text(
                  coupon.code,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1,
                    color: scheme.primary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            coupon.discountLabel,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 16,
              color: tokens.success,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              coupon.isActive ? 'Activo' : 'Pausado',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: coupon.isActive ? tokens.success : tokens.textTertiary,
              ),
            ),
          ),
          Switch.adaptive(
            value: coupon.isActive,
            onChanged: (bool v) async {
              try {
                await ref
                    .read(couponRepositoryProvider)
                    .setActive(coupon.id, active: v);
                if (tenantId != null) {
                  ref.invalidate(ownerCouponsProvider(tenantId));
                }
              } catch (e) {
                if (context.mounted) showErrorSnackBar(context, e);
              }
            },
          ),
          IconButton(
            icon: Icon(Icons.delete_outline_rounded, color: tokens.danger),
            tooltip: 'Eliminar cupón',
            onPressed: () async {
              final bool? ok = await showAppConfirmSheet(
                context,
                title: '¿Eliminar el cupón ${coupon.code}?',
                message: 'Los clientes no van a poder usarlo más.',
                confirmLabel: 'Eliminar',
                destructive: true,
              );
              if (ok != true || !context.mounted) return;
              try {
                await ref.read(couponRepositoryProvider).delete(coupon.id);
                if (tenantId != null) {
                  ref.invalidate(ownerCouponsProvider(tenantId));
                }
                if (context.mounted) {
                  showAppSnackBar(context, 'Cupón eliminado');
                }
              } catch (e) {
                if (context.mounted) showErrorSnackBar(context, e);
              }
            },
          ),
        ],
      ),
    );
  }
}
