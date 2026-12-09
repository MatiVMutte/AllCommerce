import 'package:all_commerce/core/constants/app_strings.dart';
import 'package:all_commerce/core/tenant/tenant_model.dart';
import 'package:all_commerce/core/tenant/tenant_resolver.dart';
import 'package:all_commerce/core/theme/app_tokens.dart';
import 'package:all_commerce/core/utils/app_haptics.dart';
import 'package:all_commerce/core/widgets/app_back_button.dart';
import 'package:all_commerce/core/widgets/app_card.dart';
import 'package:all_commerce/core/widgets/app_confirm_sheet.dart';
import 'package:all_commerce/core/widgets/app_states.dart';
import 'package:all_commerce/core/widgets/page_center.dart';
import 'package:all_commerce/features/auth/data/models/user_model.dart';
import 'package:all_commerce/features/auth/presentation/view_models/auth_providers.dart';
import 'package:all_commerce/features/product_upload/data/services/csv_product_parser.dart';
import 'package:all_commerce/features/product_upload/presentation/view_models/csv_import_controller.dart';
import 'package:all_commerce/features/store/presentation/view_models/owner_products_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class CsvImportView extends ConsumerWidget {
  const CsvImportView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final CsvImportState state = ref.watch(csvImportControllerProvider);
    final UserModel? profile = ref.watch(currentProfileProvider).value;
    final String? tenantId = profile?.tenantId;
    final TenantModel? tenant = tenantId == null
        ? null
        : ref.watch(tenantByIdProvider(tenantId)).value;
    final int? productCount = tenantId == null
        ? null
        : ref.watch(ownerProductsProvider(tenantId)).value?.length;

    if (tenantId == null) {
      return const Scaffold(
        body: AppEmptyState(
          icon: Icons.storefront_outlined,
          title: AppStrings.storeNotFound,
        ),
      );
    }

    final bool loaded = state.table != null;
    final bool done = state.importedCount != null;

    return Scaffold(
      appBar: AppBar(
        leading: const AppBackButton(fallback: '/owner/products'),
        title: const Text('Importar desde CSV'),
      ),
      body: SafeArea(
        bottom: false,
        child: done
            ? _SuccessBody(count: state.importedCount!)
            : loaded
            ? _LoadedBody(state: state)
            : _PickBody(error: state.error),
      ),
      bottomNavigationBar: loaded && !done
          ? _BottomBar(
              state: state,
              remainingSlots: _remainingSlots(tenant, productCount),
              tenantId: tenantId,
            )
          : null,
    );
  }

  int _remainingSlots(TenantModel? tenant, int? productCount) {
    if (tenant == null || productCount == null) {
      // Let the DB trigger decide when counts aren't loaded yet.
      return kCsvImportMaxRows;
    }
    final int slots = tenant.plan.maxProducts - productCount;
    return slots < 0 ? 0 : slots;
  }
}

class _PickBody extends ConsumerWidget {
  const _PickBody({this.error});

  final String? error;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppTokens tokens = context.tokens;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.upload_file_outlined,
              size: 64,
              color: tokens.textTertiary,
            ),
            const SizedBox(height: 20),
            Text(
              'Importá tu catálogo desde CSV',
              style: Theme.of(context).textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Traé tu catálogo actual desde Excel o Google Sheets '
              'guardado como CSV. Los productos se crean pausados y sin '
              'foto: tu catálogo actual no se modifica.',
              style: TextStyle(color: tokens.textSecondary),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: tokens.surfaceMuted,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                'nombre;precio;categoria;descripcion;sku;stock',
                style: TextStyle(
                  fontSize: 12,
                  fontFamily: 'monospace',
                  color: tokens.textSecondary,
                ),
              ),
            ),
            if (error != null) ...<Widget>[
              const SizedBox(height: 16),
              Text(
                error!,
                style: TextStyle(color: tokens.danger),
                textAlign: TextAlign.center,
              ),
            ],
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: () =>
                  ref.read(csvImportControllerProvider.notifier).pickFile(),
              icon: const Icon(Icons.upload_file_outlined),
              label: const Text('Elegir archivo CSV'),
            ),
          ],
        ),
      ),
    );
  }
}

class _LoadedBody extends ConsumerWidget {
  const _LoadedBody({required this.state});

  final CsvImportState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppTokens tokens = context.tokens;
    final CsvTable table = state.table!;
    final List<CsvImportRow> visible = state.showOnlyErrors
        ? state.rows.where((CsvImportRow r) => !r.isValid).toList()
        : state.rows;

    return PageCenter(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 860),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: <Widget>[
            AppCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Columnas detectadas',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: tokens.textPrimary,
                    ),
                  ),
                  if (!state.mappingComplete) ...<Widget>[
                    const SizedBox(height: 8),
                    Text(
                      'Asigná al menos las columnas Nombre y Precio '
                      'para poder importar.',
                      style: TextStyle(fontSize: 12, color: tokens.warning),
                    ),
                  ],
                  const SizedBox(height: 8),
                  for (final CsvProductField field in CsvProductField.values)
                    _MappingRow(
                      field: field,
                      headers: table.headers,
                      sample: _sample(field),
                      selected: state.mapping[field],
                      onChanged: (int? col) => ref
                          .read(csvImportControllerProvider.notifier)
                          .setMapping(field, col),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '${state.rows.length} filas · '
                    '${state.validRows.length} listas · '
                    '${state.invalidCount} con errores',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: tokens.textSecondary,
                    ),
                  ),
                ),
                FilterChip(
                  label: const Text('Ver solo con errores'),
                  selected: state.showOnlyErrors,
                  showCheckmark: false,
                  onSelected: (_) => ref
                      .read(csvImportControllerProvider.notifier)
                      .toggleShowOnlyErrors(),
                ),
              ],
            ),
            if (state.error != null) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                state.error!,
                style: TextStyle(fontSize: 13, color: tokens.danger),
              ),
            ],
            const SizedBox(height: 12),
            if (visible.isEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Center(
                  child: Text(
                    'No hay filas con errores',
                    style: TextStyle(color: tokens.textSecondary),
                  ),
                ),
              )
            else
              for (final CsvImportRow row in visible)
                _RowCard(key: ValueKey<String>(row.id), row: row),
          ],
        ),
      ),
    );
  }

  /// Sample value from the first row of the currently mapped column.
  String _sample(CsvProductField field) {
    final CsvTable? table = state.table;
    final int? col = state.mapping[field];
    if (table == null || col == null || table.rows.isEmpty) return '';
    final CsvRecord first = table.rows.first;
    return col < first.cells.length ? first.cells[col] : '';
  }
}

class _MappingRow extends StatelessWidget {
  const _MappingRow({
    required this.field,
    required this.headers,
    required this.sample,
    required this.selected,
    required this.onChanged,
  });

  final CsvProductField field;
  final List<String> headers;
  final String sample;
  final int? selected;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context) {
    final AppTokens tokens = context.tokens;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 150,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  field.label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: field.required && selected == null
                        ? tokens.warning
                        : tokens.textPrimary,
                  ),
                ),
                if (sample.isNotEmpty)
                  Text(
                    sample,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: tokens.textTertiary),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: DropdownButtonFormField<int?>(
              initialValue: selected,
              isExpanded: true,
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
              ),
              items: <DropdownMenuItem<int?>>[
                const DropdownMenuItem<int?>(
                  value: null,
                  child: Text('No usar'),
                ),
                for (int i = 0; i < headers.length; i++)
                  DropdownMenuItem<int?>(
                    value: i,
                    child: Text(
                      headers[i],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }
}

class _RowCard extends ConsumerStatefulWidget {
  const _RowCard({required this.row, super.key});

  final CsvImportRow row;

  @override
  ConsumerState<_RowCard> createState() => _RowCardState();
}

class _RowCardState extends ConsumerState<_RowCard> {
  late final TextEditingController _title;
  late final TextEditingController _price;
  late final TextEditingController _category;
  late final TextEditingController _stock;
  late final TextEditingController _sku;
  late final TextEditingController _compareAt;
  late final TextEditingController _description;

  @override
  void initState() {
    super.initState();
    _title = TextEditingController(text: widget.row.title);
    _price = TextEditingController(text: widget.row.price);
    _category = TextEditingController(text: widget.row.category);
    _stock = TextEditingController(text: widget.row.stock);
    _sku = TextEditingController(text: widget.row.sku);
    _compareAt = TextEditingController(text: widget.row.compareAtPrice);
    _description = TextEditingController(text: widget.row.description);
  }

  @override
  void dispose() {
    _title.dispose();
    _price.dispose();
    _category.dispose();
    _stock.dispose();
    _sku.dispose();
    _compareAt.dispose();
    _description.dispose();
    super.dispose();
  }

  void _push() {
    ref
        .read(csvImportControllerProvider.notifier)
        .updateRow(
          widget.row.id,
          widget.row.copyWith(
            title: _title.text,
            price: _price.text,
            category: _category.text,
            stock: _stock.text,
            sku: _sku.text,
            compareAtPrice: _compareAt.text,
            description: _description.text,
          ),
        );
  }

  @override
  Widget build(BuildContext context) {
    final AppTokens tokens = context.tokens;
    final CsvImportRow row = widget.row;
    final List<String> errors = row.errors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    'Fila ${row.line}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: errors.isEmpty
                          ? tokens.textTertiary
                          : tokens.danger,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Quitar fila',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    Icons.close_rounded,
                    size: 18,
                    color: tokens.textSecondary,
                  ),
                  onPressed: () => ref
                      .read(csvImportControllerProvider.notifier)
                      .removeRow(row.id),
                ),
              ],
            ),
            TextField(
              controller: _title,
              decoration: const InputDecoration(labelText: 'Nombre'),
              onChanged: (_) => _push(),
            ),
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    controller: _price,
                    decoration: const InputDecoration(labelText: 'Precio'),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: (_) => _push(),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _stock,
                    decoration: const InputDecoration(labelText: 'Stock'),
                    keyboardType: TextInputType.number,
                    onChanged: (_) => _push(),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    controller: _category,
                    decoration: const InputDecoration(labelText: 'Categoría'),
                    onChanged: (_) => _push(),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _sku,
                    decoration: const InputDecoration(
                      labelText: 'SKU / código',
                    ),
                    onChanged: (_) => _push(),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _compareAt,
              decoration: const InputDecoration(
                labelText: 'Precio anterior (tachado)',
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (_) => _push(),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _description,
              decoration: const InputDecoration(labelText: 'Descripción'),
              minLines: 1,
              maxLines: 3,
              onChanged: (_) => _push(),
            ),
            if (errors.isNotEmpty) ...<Widget>[
              const SizedBox(height: 8),
              for (final String e in errors)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    e,
                    style: TextStyle(fontSize: 12, color: tokens.danger),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _BottomBar extends ConsumerWidget {
  const _BottomBar({
    required this.state,
    required this.remainingSlots,
    required this.tenantId,
  });

  final CsvImportState state;
  final int remainingSlots;
  final String tenantId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppTokens tokens = context.tokens;
    final int valid = state.validRows.length;
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
        decoration: BoxDecoration(
          color: tokens.surface,
          border: Border(top: BorderSide(color: tokens.border)),
        ),
        child: Row(
          children: <Widget>[
            Expanded(
              child: OutlinedButton(
                onPressed: state.importing ? null : () => _cancel(context, ref),
                child: const Text('Cancelar'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: FilledButton(
                onPressed: valid == 0 || state.importing
                    ? null
                    : () => _import(context, ref),
                child: state.importing
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text('Importar $valid productos (pausados)'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _cancel(BuildContext context, WidgetRef ref) async {
    final bool? ok = await showAppConfirmSheet(
      context,
      title: 'Descartar la importación',
      message: 'Se pierde el archivo y los cambios que hayas hecho.',
      confirmLabel: 'Descartar',
      destructive: true,
    );
    if (ok != true) return;
    ref.read(csvImportControllerProvider.notifier).reset();
    if (context.mounted) context.pop();
  }

  Future<void> _import(BuildContext context, WidgetRef ref) async {
    final bool ok = await ref
        .read(csvImportControllerProvider.notifier)
        .importValid(tenantId: tenantId, remainingSlots: remainingSlots);
    if (ok && context.mounted) AppHaptics.success();
  }
}

class _SuccessBody extends ConsumerWidget {
  const _SuccessBody({required this.count});

  final int count;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppTokens tokens = context.tokens;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(
                color: tokens.success.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.check_rounded, size: 48, color: tokens.success),
            ),
            const SizedBox(height: 20),
            Text(
              'Se crearon $count productos pausados. Agregales foto y '
              'activalos desde Productos.',
              style: Theme.of(context).textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: () {
                ref.read(csvImportControllerProvider.notifier).reset();
                context.go('/owner/products');
              },
              child: const Text('Ver productos'),
            ),
          ],
        ),
      ),
    );
  }
}
