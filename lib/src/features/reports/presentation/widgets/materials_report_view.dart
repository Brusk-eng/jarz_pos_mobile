import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../../../core/localization/localized_formatters.dart';
import '../../data/models/report_json.dart';
import '../../state/reports_providers.dart';
import 'final_products_reserved.dart' show formatStockQty, shortWarehouseName;
import 'report_states.dart';

// The Materials & Consumables report: every material in the system, by
// location, with search, category / stock-status filters and sorting.
//
// Only the location is fetched from the server; everything else filters the
// rows already on screen. An older server sends no `categories`, `locations`,
// `usage`, `category` or `status`: the category then comes from the legacy
// bucket, the status from the quantity alone, and the usage chips and the
// location chips (other than "All locations") stay hidden.

// ── Model ──────────────────────────────────────────────────────────────

/// The categories the server knows, in display order.
const kMaterialCategoryOrder = <String>[
  'Raw Material',
  'Packaging',
  'Labels',
  'Sub Assemblies',
  'Consumable',
];

/// Legacy bucket → category, for a server that sends no `category`.
const _bucketCategory = <String, String>{
  'raw_materials': 'Raw Material',
  'sub_assemblies': 'Sub Assemblies',
  'consumables': 'Consumable',
};

enum MaterialStatus { ok, low, out }

enum MaterialsStatusFilter { inStock, low, out, all }

enum MaterialsSort { name, value, qty, daysLeft }

/// The localised name of a category key; an unknown key is shown as sent.
String materialCategoryLabel(AppLocalizations l10n, String key) =>
    switch (key) {
      'Raw Material' => l10n.rptMatCatRawMaterial,
      'Packaging' => l10n.rptMatCatPackaging,
      'Labels' => l10n.rptMatCatLabels,
      'Sub Assemblies' => l10n.rptMatCatSubAssemblies,
      'Consumable' => l10n.rptMatCatConsumables,
      _ => key,
    };

/// Lower-case, Arabic-tolerant search text: drops the diacritics and the
/// tatweel and folds the alef / yaa / taa-marbuta variants, so "اناناس"
/// finds "أناناس".
String normalizeMaterialSearch(String s) => s
    .toLowerCase()
    .replaceAll(RegExp('[ً-ْـ]'), '')
    .replaceAll(RegExp('[أإآٱ]'), 'ا')
    .replaceAll('ى', 'ي')
    .replaceAll('ة', 'ه')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

class MaterialRow {
  final String itemCode;
  final String itemName;
  final String itemGroup;
  final String category;
  final String uom;
  final Map<String, double> warehouseQty;
  final Map<String, double> warehouseValue;
  final double totalQty;
  final double? stockValue;
  final double? valuationRate;
  final double? usageQty;
  final double? usagePerDay;
  final double? daysLeft;
  final MaterialStatus status;

  /// Normalised "name code" for the search box.
  final String searchKey;

  MaterialRow({
    required this.itemCode,
    required this.itemName,
    required this.itemGroup,
    required this.category,
    required this.uom,
    required this.warehouseQty,
    required this.warehouseValue,
    required this.totalQty,
    required this.stockValue,
    required this.valuationRate,
    required this.usageQty,
    required this.usagePerDay,
    required this.daysLeft,
    required this.status,
  }) : searchKey = normalizeMaterialSearch('$itemName $itemCode');

  factory MaterialRow.fromJson(JsonMap j, {required String fallbackCategory}) {
    Map<String, double> numbers(Object? v) => {
      for (final e in ReportJson.map(v).entries) e.key: ReportJson.dbl(e.value),
    };
    final code = ReportJson.str(j['item_code']);
    final totalQty = ReportJson.dbl(j['total_qty']);
    final status = switch (ReportJson.strOrNull(j['status'])) {
      'out' => MaterialStatus.out,
      'low' => MaterialStatus.low,
      'ok' => MaterialStatus.ok,
      // Older server: only the quantity says anything.
      _ => totalQty <= 0 ? MaterialStatus.out : MaterialStatus.ok,
    };
    return MaterialRow(
      itemCode: code,
      itemName: ReportJson.str(j['item_name'], code),
      itemGroup: ReportJson.str(j['item_group']),
      category: ReportJson.str(j['category'], fallbackCategory),
      uom: ReportJson.str(j['stock_uom']),
      warehouseQty: numbers(j['warehouse_qty']),
      warehouseValue: numbers(j['warehouse_value']),
      totalQty: totalQty,
      stockValue: ReportJson.dblOrNull(j['stock_value']),
      valuationRate: ReportJson.dblOrNull(j['valuation_rate']),
      usageQty: ReportJson.dblOrNull(j['usage_qty']),
      usagePerDay: ReportJson.dblOrNull(j['usage_per_day']),
      daysLeft: ReportJson.dblOrNull(j['days_left']),
      status: status,
    );
  }
}

class MaterialLocation {
  final String warehouse;
  final String? branch;
  final int itemCount;
  final double stockValue;

  const MaterialLocation({
    required this.warehouse,
    this.branch,
    this.itemCount = 0,
    this.stockValue = 0,
  });

  factory MaterialLocation.fromJson(JsonMap j) => MaterialLocation(
    warehouse: ReportJson.str(j['warehouse']),
    branch: ReportJson.strOrNull(j['branch']),
    itemCount: ReportJson.integer(j['item_count']),
    stockValue: ReportJson.dbl(j['stock_value']),
  );

  bool get isBranch => branch != null;
  String get label => branch ?? shortWarehouseName(warehouse);
}

class MaterialsUsage {
  final int days;
  final int lowDays;
  final bool failed;
  const MaterialsUsage({this.days = 30, this.lowDays = 7, this.failed = false});

  static MaterialsUsage? fromJson(Object? v) {
    if (v is! Map) return null;
    final m = ReportJson.map(v);
    return MaterialsUsage(
      days: ReportJson.integer(m['days'], 30),
      lowDays: ReportJson.integer(m['low_days'], 7),
      failed: ReportJson.boolean(m['failed']),
    );
  }
}

class MaterialsReportData {
  final List<MaterialRow> rows;

  /// Category keys in display order.
  final List<String> categories;

  /// Company-wide locations; empty from an older server.
  final List<MaterialLocation> locations;

  /// Null from an older server.
  final MaterialsUsage? usage;

  const MaterialsReportData({
    required this.rows,
    required this.categories,
    required this.locations,
    required this.usage,
  });

  factory MaterialsReportData.fromJson(JsonMap data) {
    final rows = <MaterialRow>[
      for (final bucket in _bucketCategory.entries)
        for (final j in ReportJson.list(data[bucket.key]))
          MaterialRow.fromJson(j, fallbackCategory: bucket.value),
    ];
    final present = {for (final r in rows) r.category};
    final sent = ReportJson.list(
      data['categories'],
    ).map((c) => ReportJson.str(c['key'])).where((k) => k.isNotEmpty).toList();
    final order = sent.isNotEmpty
        ? sent
        : kMaterialCategoryOrder.where(present.contains).toList();
    final categories = [...order, ...present.where((k) => !order.contains(k))];
    return MaterialsReportData(
      rows: rows,
      categories: categories,
      locations: ReportJson.listOf(
        data['locations'],
        MaterialLocation.fromJson,
      ).where((l) => l.warehouse.isNotEmpty).toList(),
      usage: MaterialsUsage.fromJson(data['usage']),
    );
  }

  /// Usage numbers are only shown when the server read them.
  bool get hasUsage => usage != null && !usage!.failed;
}

bool _statusMatches(MaterialStatus s, MaterialsStatusFilter f) => switch (f) {
  MaterialsStatusFilter.inStock => s != MaterialStatus.out,
  MaterialsStatusFilter.low => s == MaterialStatus.low,
  MaterialsStatusFilter.out => s == MaterialStatus.out,
  MaterialsStatusFilter.all => true,
};

int _compareRows(MaterialsSort sort, MaterialRow a, MaterialRow b) {
  int byName() => normalizeMaterialSearch(
    a.itemName,
  ).compareTo(normalizeMaterialSearch(b.itemName));
  final c = switch (sort) {
    MaterialsSort.name => 0,
    MaterialsSort.value => (b.stockValue ?? 0).compareTo(a.stockValue ?? 0),
    MaterialsSort.qty => b.totalQty.compareTo(a.totalQty),
    MaterialsSort.daysLeft => switch ((a.daysLeft, b.daysLeft)) {
      (null, null) => 0,
      (null, _) => 1,
      (_, null) => -1,
      (final x?, final y?) => x.compareTo(y),
    },
  };
  return c != 0 ? c : byName();
}

// ── View ───────────────────────────────────────────────────────────────

/// The Materials & Consumables report body (no Scaffold).
class MaterialsReportView extends ConsumerStatefulWidget {
  const MaterialsReportView({super.key});

  @override
  ConsumerState<MaterialsReportView> createState() =>
      _MaterialsReportViewState();
}

class _MaterialsReportViewState extends ConsumerState<MaterialsReportView>
    with AutomaticKeepAliveClientMixin {
  final _searchController = TextEditingController();
  String _query = '';
  String? _category;
  MaterialsStatusFilter _status = MaterialsStatusFilter.inStock;
  MaterialsSort _sort = MaterialsSort.name;
  final Set<String> _collapsed = {};
  final Set<String> _expandedRows = {};

  JsonMap? _lastJson;
  MaterialsReportData? _parsed;

  /// The last locations received, so the chip row stays while another
  /// location loads.
  List<MaterialLocation> _locations = const [];

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() => _query = '');
  }

  void _clearFilters() {
    _searchController.clear();
    setState(() {
      _query = '';
      _category = null;
      _status = MaterialsStatusFilter.all;
    });
  }

  MaterialsReportData _parse(JsonMap json) {
    if (!identical(json, _lastJson) || _parsed == null) {
      _lastJson = json;
      _parsed = MaterialsReportData.fromJson(json);
      if (_parsed!.locations.isNotEmpty) _locations = _parsed!.locations;
    }
    return _parsed!;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final l10n = context.l10n;
    final query = ref.watch(materialsReportQueryProvider);
    final provider = materialsReportProvider(query);
    final reportAsync = ref.watch(provider);
    final json = reportAsync.valueOrNull;
    if (json != null) _parse(json);

    return Column(
      children: [
        _LocationChips(
          locations: _locations,
          selected: query.warehouse,
          onSelected: (wh) =>
              ref.read(materialsWarehouseProvider.notifier).state = wh,
        ),
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(12, 4, 4, 4),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('materials-search'),
                  controller: _searchController,
                  onChanged: (v) => setState(() => _query = v),
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: l10n.rptMatSearchHint,
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.clear),
                            tooltip: l10n.rptMatClearSearch,
                            onPressed: _clearSearch,
                          ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              PopupMenuButton<MaterialsSort>(
                key: const ValueKey('materials-sort'),
                icon: const Icon(Icons.sort),
                tooltip: l10n.rptMatSort,
                initialValue: _sort,
                onSelected: (s) => setState(() => _sort = s),
                itemBuilder: (context) => [
                  for (final s in MaterialsSort.values)
                    CheckedPopupMenuItem<MaterialsSort>(
                      key: ValueKey('materials-sort-${s.name}'),
                      value: s,
                      checked: s == _sort,
                      child: Text(switch (s) {
                        MaterialsSort.name => l10n.rptMatSortName,
                        MaterialsSort.value => l10n.rptMatSortValue,
                        MaterialsSort.qty => l10n.rptMatSortQty,
                        MaterialsSort.daysLeft => l10n.rptMatSortDaysLeft,
                      }),
                    ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(provider);
              try {
                await ref.read(provider.future);
              } catch (_) {
                // The error view shows it.
              }
            },
            child: reportAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => ReportErrorView(
                error: error,
                onRetry: () => ref.invalidate(provider),
              ),
              data: (json) => _buildBody(context, _parse(json)),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBody(BuildContext context, MaterialsReportData data) {
    final l10n = context.l10n;
    if (data.rows.isEmpty) {
      return ReportEmptyView(message: l10n.reportsNoData);
    }

    // Faceted filtering: each chip row counts the rows the OTHER filters
    // leave, so its numbers say what tapping a chip would show.
    final tokens = normalizeMaterialSearch(
      _query,
    ).split(' ').where((t) => t.isNotEmpty).toList();
    final searched = tokens.isEmpty
        ? data.rows
        : data.rows.where((r) => tokens.every(r.searchKey.contains)).toList();
    final inCategory = _category == null
        ? searched
        : searched.where((r) => r.category == _category).toList();
    final inStatus = searched
        .where((r) => _statusMatches(r.status, _status))
        .toList();
    final filtered =
        inCategory.where((r) => _statusMatches(r.status, _status)).toList()
          ..sort((a, b) => _compareRows(_sort, a, b));

    final categoryCounts = <String, int>{};
    for (final r in inStatus) {
      categoryCounts[r.category] = (categoryCounts[r.category] ?? 0) + 1;
    }
    final statusCounts = {
      for (final f in MaterialsStatusFilter.values)
        f: inCategory.where((r) => _statusMatches(r.status, f)).length,
    };

    // A category picked at another location stays on the chip row (with a
    // 0) so an empty list never has an invisible cause.
    final categoryKeys = [
      ...data.categories,
      if (_category != null && !data.categories.contains(_category))
        _category!,
    ];

    final mq = MediaQuery.sizeOf(context);
    final side = mq.width > 984 ? (mq.width - 960) / 2 : 12.0;

    final children = <Widget>[
      _ChipRow(
        children: [
          _CountChip(
            key: const ValueKey('materials-category-all'),
            label: l10n.rptMatCategoryAll,
            count: inStatus.length,
            selected: _category == null,
            onTap: () => setState(() => _category = null),
          ),
          for (final key in categoryKeys)
            _CountChip(
              key: ValueKey('materials-category-$key'),
              label: materialCategoryLabel(l10n, key),
              count: categoryCounts[key] ?? 0,
              selected: _category == key,
              onTap: () =>
                  setState(() => _category = _category == key ? null : key),
            ),
        ],
      ),
      _ChipRow(
        children: [
          for (final f in MaterialsStatusFilter.values)
            _CountChip(
              key: ValueKey('materials-status-${f.name}'),
              label: switch (f) {
                MaterialsStatusFilter.inStock => l10n.rptMatStatusInStock,
                MaterialsStatusFilter.low => l10n.rptMatStatusLow,
                MaterialsStatusFilter.out => l10n.rptMatStatusOut,
                MaterialsStatusFilter.all => l10n.rptMatStatusAll,
              },
              count: statusCounts[f] ?? 0,
              selected: _status == f,
              onTap: () => setState(() => _status = f),
            ),
        ],
      ),
      const SizedBox(height: 4),
      _SummaryCard(
        stockValue: filtered.fold<double>(
          0,
          (sum, r) => sum + (r.stockValue ?? 0),
        ),
        itemCount: filtered.length,
        lowCount: statusCounts[MaterialsStatusFilter.low] ?? 0,
        outCount: statusCounts[MaterialsStatusFilter.out] ?? 0,
        usage: data.hasUsage ? data.usage : null,
        onLow: () => setState(() => _status = MaterialsStatusFilter.low),
        onOut: () => setState(() => _status = MaterialsStatusFilter.out),
      ),
      const SizedBox(height: 12),
    ];

    if (filtered.isEmpty) {
      children.add(_NoMatch(onClear: _clearFilters));
    } else {
      final byCategory = <String, List<MaterialRow>>{};
      for (final r in filtered) {
        (byCategory[r.category] ??= []).add(r);
      }
      for (final key in data.categories) {
        final rows = byCategory[key];
        if (rows == null || rows.isEmpty) continue;
        final collapsed = _collapsed.contains(key);
        final label = materialCategoryLabel(l10n, key);
        children.add(
          Card(
            key: ValueKey('materials-section-$key'),
            margin: const EdgeInsetsDirectional.only(bottom: 12),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _SectionHeader(
                  title: label,
                  count: rows.length,
                  value: rows.fold<double>(
                    0,
                    (sum, r) => sum + (r.stockValue ?? 0),
                  ),
                  expanded: !collapsed,
                  onTap: () => setState(() {
                    if (!_collapsed.remove(key)) _collapsed.add(key);
                  }),
                ),
                if (!collapsed)
                  for (final r in rows) ...[
                    const Divider(height: 1),
                    _MaterialTile(
                      row: r,
                      categoryLabel: label,
                      usage: data.hasUsage ? data.usage : null,
                      expanded: _expandedRows.contains(r.itemCode),
                      onTap: () => setState(() {
                        if (!_expandedRows.remove(r.itemCode)) {
                          _expandedRows.add(r.itemCode);
                        }
                      }),
                    ),
                  ],
              ],
            ),
          ),
        );
      }
    }
    children.add(const SizedBox(height: 24));

    return ListView(
      key: const ValueKey('materials-list'),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsetsDirectional.fromSTEB(side, 0, side, 8),
      children: children,
    );
  }
}

// ── Pieces ─────────────────────────────────────────────────────────────

class _LocationChips extends StatelessWidget {
  final List<MaterialLocation> locations;
  final String? selected;
  final ValueChanged<String?> onSelected;

  const _LocationChips({
    required this.locations,
    required this.selected,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final small = theme.textTheme.labelSmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final all = [
      ...locations,
      // A location picked before the list changed stays reachable.
      if (selected != null && !locations.any((l) => l.warehouse == selected))
        MaterialLocation(warehouse: selected!),
    ];
    // A handful of chips: built eagerly so the row never re-lays out while
    // it scrolls.
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 12, 4),
      child: Row(
        children: [
          ChoiceChip(
            key: const ValueKey('materials-location-all'),
            showCheckmark: false,
            avatar: const Icon(Icons.layers_outlined, size: 18),
            label: Text(l10n.rptMatAllLocations),
            selected: selected == null,
            onSelected: (_) => onSelected(null),
          ),
          for (final loc in all) ...[
            const SizedBox(width: 8),
            ChoiceChip(
              key: ValueKey('materials-location-${loc.warehouse}'),
              showCheckmark: false,
              tooltip: loc.warehouse,
              avatar: Icon(
                loc.isBranch
                    ? Icons.storefront_outlined
                    : Icons.warehouse_outlined,
                size: 18,
              ),
              label: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: loc.label),
                    if (loc.stockValue != 0)
                      TextSpan(
                        text:
                            '  ${formatCompactCurrency(context, loc.stockValue)}',
                        style: small,
                      ),
                  ],
                ),
              ),
              selected: selected == loc.warehouse,
              onSelected: (_) => onSelected(loc.warehouse),
            ),
          ],
        ],
      ),
    );
  }
}

/// A horizontally scrolling row of chips.
class _ChipRow extends StatelessWidget {
  final List<Widget> children;
  const _ChipRow({required this.children});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsetsDirectional.symmetric(vertical: 4),
      child: Row(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            children[i],
          ],
        ],
      ),
    );
  }
}

class _CountChip extends StatelessWidget {
  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  const _CountChip({
    super.key,
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ChoiceChip(
      showCheckmark: false,
      selected: selected,
      onSelected: (_) => onTap(),
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label),
          const SizedBox(width: 6),
          Text(
            formatCount(context, count),
            style: theme.textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.bold,
              color: selected
                  ? theme.colorScheme.onSecondaryContainer
                  : theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  final double stockValue;
  final int itemCount;
  final int lowCount;
  final int outCount;
  final MaterialsUsage? usage;
  final VoidCallback onLow;
  final VoidCallback onOut;

  const _SummaryCard({
    required this.stockValue,
    required this.itemCount,
    required this.lowCount,
    required this.outCount,
    required this.usage,
    required this.onLow,
    required this.onOut,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Card(
      key: const ValueKey('materials-summary'),
      margin: EdgeInsets.zero,
      color: theme.colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsetsDirectional.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.rptG2StockValue,
                        style: theme.textTheme.labelMedium,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        formatCurrency(context, stockValue),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  l10n.rptMatItemCount(formatCount(context, itemCount)),
                  style: theme.textTheme.labelLarge,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                ActionChip(
                  key: const ValueKey('materials-summary-low'),
                  avatar: const Icon(
                    Icons.trending_down,
                    size: 18,
                    color: _amber,
                  ),
                  label: Text(
                    l10n.rptMatLowCount(formatCount(context, lowCount)),
                  ),
                  onPressed: lowCount > 0 ? onLow : null,
                ),
                ActionChip(
                  key: const ValueKey('materials-summary-out'),
                  avatar: Icon(
                    Icons.remove_shopping_cart_outlined,
                    size: 18,
                    color: theme.colorScheme.error,
                  ),
                  label: Text(
                    l10n.rptMatOutCount(formatCount(context, outCount)),
                  ),
                  onPressed: outCount > 0 ? onOut : null,
                ),
              ],
            ),
            if (usage != null) ...[
              const SizedBox(height: 6),
              Text(
                l10n.rptMatUsageHint(formatCount(context, usage!.days)),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

const _amber = Color(0xFFFFA000);
const _green = Color(0xFF43A047);
const _red = Color(0xFFE53935);

class _SectionHeader extends StatelessWidget {
  final String title;
  final int count;
  final double value;
  final bool expanded;
  final VoidCallback onTap;

  const _SectionHeader({
    required this.title,
    required this.count,
    required this.value,
    required this.expanded,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 8, 10),
        child: Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsetsDirectional.symmetric(
                      horizontal: 7,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      formatCount(context, count),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              formatCompactCurrency(context, value),
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            Icon(expanded ? Icons.expand_less : Icons.expand_more),
          ],
        ),
      ),
    );
  }
}

class _MaterialTile extends StatelessWidget {
  final MaterialRow row;
  final String categoryLabel;
  final MaterialsUsage? usage;
  final bool expanded;
  final VoidCallback onTap;

  const _MaterialTile({
    required this.row,
    required this.categoryLabel,
    required this.usage,
    required this.expanded,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final muted = theme.textTheme.labelSmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final group = row.itemGroup;
    final subtitle = [
      if (group.isNotEmpty && group != row.category && group != categoryLabel)
        group,
      if (row.itemCode.isNotEmpty && row.itemCode != row.itemName) row.itemCode,
    ].join(' · ');
    final empty = row.totalQty <= 0;
    final qtyText = row.uom.isEmpty
        ? formatStockQty(context, row.totalQty)
        : '${formatStockQty(context, row.totalQty)} ${row.uom}';

    final chips = <Widget>[
      if (usage != null && (row.usagePerDay ?? 0) > 0)
        _Pill(
          text: l10n.rptMatUsagePerDay(
            formatStockQty(context, row.usagePerDay!),
          ),
          color: theme.colorScheme.onSurfaceVariant,
        ),
      if (usage != null && row.daysLeft != null)
        _Pill(
          key: ValueKey('materials-days-left-${row.itemCode}'),
          text: l10n.rptMatDaysLeft(
            // Under 10 days the decimal matters: 0.7 days is not "0 days".
            row.daysLeft! < 10
                ? formatStockQty(context, (row.daysLeft! * 10).floor() / 10)
                : formatCount(context, row.daysLeft!.floor()),
          ),
          color:
              row.status == MaterialStatus.out || row.daysLeft! < usage!.lowDays
              ? _red
              : row.daysLeft! < 2 * usage!.lowDays
              ? _amber
              : _green,
        ),
    ];

    return InkWell(
      key: ValueKey('materials-row-${row.itemCode}'),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        row.itemName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (subtitle.isNotEmpty)
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: muted,
                        ),
                      if (chips.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Wrap(spacing: 6, runSpacing: 4, children: chips),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 140),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          qtyText,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: empty ? theme.colorScheme.error : null,
                          ),
                        ),
                      ),
                      if (row.stockValue != null)
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            formatCurrency(context, row.stockValue!),
                            style: muted,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            if (expanded) _Breakdown(row: row, usage: usage),
          ],
        ),
      ),
    );
  }
}

/// Per-location quantities and values, the valuation rate and the usage.
class _Breakdown extends StatelessWidget {
  final MaterialRow row;
  final MaterialsUsage? usage;
  const _Breakdown({required this.row, required this.usage});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall;
    final muted = theme.textTheme.labelSmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final entries = row.warehouseQty.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    String qty(double q) => row.uom.isEmpty
        ? formatStockQty(context, q)
        : '${formatStockQty(context, q)} ${row.uom}';

    return Container(
      key: ValueKey('materials-breakdown-${row.itemCode}'),
      margin: const EdgeInsetsDirectional.only(top: 8),
      padding: const EdgeInsetsDirectional.all(8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.rptMatByLocation, style: theme.textTheme.labelMedium),
          const SizedBox(height: 4),
          if (entries.isEmpty)
            Text(l10n.rptMatNoStockAnywhere, style: muted)
          else
            for (final e in entries)
              Padding(
                padding: const EdgeInsetsDirectional.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        shortWarehouseName(e.key),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: small,
                      ),
                    ),
                    Text(
                      qty(e.value),
                      style: small?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: e.value < 0 ? theme.colorScheme.error : null,
                      ),
                    ),
                    if (row.warehouseValue[e.key] != null) ...[
                      const SizedBox(width: 12),
                      Text(
                        formatCompactCurrency(
                          context,
                          row.warehouseValue[e.key]!,
                        ),
                        style: muted,
                      ),
                    ],
                  ],
                ),
              ),
          if (row.valuationRate != null) ...[
            const SizedBox(height: 4),
            Text(
              l10n.rptMatValuationRate(
                formatCurrency(context, row.valuationRate!),
              ),
              style: muted,
            ),
          ],
          if (usage != null && (row.usageQty ?? 0) > 0)
            Text(
              l10n.rptMatUsedInDays(
                qty(row.usageQty!),
                formatCount(context, usage!.days),
              ),
              style: muted,
            ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  final String text;
  final Color color;
  const _Pill({super.key, required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsetsDirectional.symmetric(
        horizontal: 6,
        vertical: 1,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: color,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _NoMatch extends StatelessWidget {
  final VoidCallback onClear;
  const _NoMatch({required this.onClear});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(vertical: 32),
      child: Column(
        children: [
          Icon(
            Icons.filter_alt_off_outlined,
            size: 40,
            color: theme.colorScheme.outline,
          ),
          const SizedBox(height: 8),
          Text(
            l10n.rptMatNoMatch,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          TextButton(
            key: const ValueKey('materials-clear-filters'),
            onPressed: onClear,
            child: Text(l10n.rptMatClearFilters),
          ),
        ],
      ),
    );
  }
}
