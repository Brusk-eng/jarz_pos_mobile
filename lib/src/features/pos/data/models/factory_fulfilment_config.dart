/// One store a manager may pick as the factory finished-goods store.
class FactoryWarehouseOption {
  final String name;
  final String warehouseName;

  const FactoryWarehouseOption({required this.name, required this.warehouseName});

  /// What to show: the warehouse's own name, else its ID.
  String get label => warehouseName.isNotEmpty ? warehouseName : name;

  factory FactoryWarehouseOption.fromJson(Map<String, dynamic> json) {
    final name = json['name']?.toString().trim() ?? '';
    return FactoryWarehouseOption(
      name: name,
      warehouseName: json['warehouse_name']?.toString().trim() ?? '',
    );
  }
}

/// The server's answer to `get_factory_fulfilment_config`: whether a B2B
/// Supply order may draw its stock from the factory finished-goods store.
///
/// [enabled] means the factory store is configured and valid; [allowed] means
/// the signed-in user's role may use it. The "Ship from factory" switch is
/// shown only when both hold ([isAvailable]). [canConfigure] means this user
/// may change the store itself, picking from [warehouseOptions].
class FactoryFulfilmentConfig {
  final bool enabled;
  final String? warehouse;
  final bool allowed;
  final bool canConfigure;
  final List<FactoryWarehouseOption> warehouseOptions;

  const FactoryFulfilmentConfig({
    this.enabled = false,
    this.warehouse,
    this.allowed = false,
    this.canConfigure = false,
    this.warehouseOptions = const [],
  });

  /// Nothing configured, or a server that predates the feature.
  static const unavailable = FactoryFulfilmentConfig();

  bool get isAvailable => enabled && allowed;

  /// The display label of the current store, or null when none is set.
  String? get warehouseLabel {
    final current = warehouse;
    if (current == null) return null;
    for (final option in warehouseOptions) {
      if (option.name == current) return option.label;
    }
    return current;
  }

  factory FactoryFulfilmentConfig.fromJson(Map<String, dynamic> json) {
    final warehouse = json['warehouse']?.toString().trim() ?? '';
    final rawOptions = json['warehouse_options'];
    return FactoryFulfilmentConfig(
      enabled: parseFlag(json['enabled']),
      warehouse: warehouse.isEmpty ? null : warehouse,
      allowed: parseFlag(json['allowed']),
      canConfigure: parseFlag(json['can_configure']),
      warehouseOptions: rawOptions is List
          ? [
              for (final raw in rawOptions.whereType<Map>())
                FactoryWarehouseOption.fromJson(Map<String, dynamic>.from(raw)),
            ].where((option) => option.name.isNotEmpty).toList()
          : const [],
    );
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'warehouse': warehouse,
    'allowed': allowed,
    'can_configure': canConfigure,
    'warehouse_options': [
      for (final option in warehouseOptions)
        {'name': option.name, 'warehouse_name': option.warehouseName},
    ],
  };

  /// Frappe sends booleans as `true`, `1` or `"1"` depending on the path.
  static bool parseFlag(dynamic value) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    final text = value?.toString().trim().toLowerCase() ?? '';
    return text == '1' || text == 'true' || text == 'yes';
  }
}
