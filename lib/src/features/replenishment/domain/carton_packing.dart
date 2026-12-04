// Carton packing guide for a van load. Count only: cartons are never
// stock-moved or posted anywhere.
//
// Pure Dart on purpose (no Flutter imports) so the rules are unit-tested
// without a widget tree.

enum CartonType { b2b, large }

/// Jars of one size that fill a carton on their own.
///
/// B2B carton: 8 large, 12 medium or 20 small.
/// Large carton: 11 large, 20 medium or 33 small (the 33-small figure is an
/// ASSUMPTION, not measured).
int fullCount(String size, CartonType type) {
  final large = type == CartonType.large;
  switch (size) {
    case 'small':
      return large ? 33 : 20;
    case 'medium':
      return large ? 20 : 12;
    case 'large':
      return large ? 11 : 8;
    default:
      return 0;
  }
}

/// Medium jars that fit beside [larges] large jars in a carton of [type].
///
/// Owner rule (2026-12-04): taking large jars out frees more room than their
/// plain share, because medium jars sit in the gaps. 1 large out makes room
/// for 2 medium, 2 large for 3, 3 large for 4; beyond that the plain ratio
/// (8 large = 12 medium in a B2B carton) already gives at least that much.
/// So: the plain ratio rounded down, but never less than one more medium
/// than the large jars taken out.
int mediumRoomBesideLarges(CartonType type, int larges) {
  final fullL = fullCount('large', type);
  final fullM = fullCount('medium', type);
  if (larges <= 0) return fullM;
  final out = fullL - larges;
  if (out <= 0) return 0;
  final plain = out * fullM ~/ fullL;
  final room = plain > out + 1 ? plain : out + 1;
  return room < fullM ? room : fullM;
}

/// Whether [large] large, [medium] medium and [small] small jars fit one
/// carton of [type]. Small jars share the medium room at the plain ratio
/// (20 small = 12 medium in a B2B carton).
bool cartonFits(CartonType type, int large, int medium, int small) {
  if (large < 0 || medium < 0 || small < 0) return false;
  if (large > fullCount('large', type)) return false;
  final fullM = fullCount('medium', type);
  final fullS = fullCount('small', type);
  final room = mediumRoomBesideLarges(type, large);
  return medium * fullS + small * fullM <= room * fullS;
}

/// One line of the load to pack.
class PackLine {
  const PackLine({
    required this.itemCode,
    required this.name,
    required this.size,
    required this.qty,
  });

  final String itemCode;
  final String name;

  /// "small" | "medium" | "large" | "" (unknown, packed by hand).
  final String size;
  final int qty;
}

class CartonLine {
  const CartonLine({
    required this.itemCode,
    required this.name,
    required this.size,
    required this.qty,
  });

  final String itemCode;
  final String name;
  final String size;
  final int qty;
}

class Carton {
  Carton({required this.number, required this.type});

  final int number;
  CartonType type;
  final List<CartonLine> lines = [];

  /// Jars of [size] in this carton.
  int countOf(String size) =>
      lines.where((l) => l.size == size).fold(0, (sum, l) => sum + l.qty);

  /// Whether the contents fit a carton of type [t].
  bool fitsAs(CartonType t) =>
      cartonFits(t, countOf('large'), countOf('medium'), countOf('small'));

  /// How many more jars of [size] still fit.
  int roomFor(String size) {
    final l = countOf('large');
    final m = countOf('medium');
    final s = countOf('small');
    var n = 0;
    while (cartonFits(
      type,
      l + (size == 'large' ? n + 1 : 0),
      m + (size == 'medium' ? n + 1 : 0),
      s + (size == 'small' ? n + 1 : 0),
    )) {
      n += 1;
    }
    return n;
  }

  int get jars => lines.fold(0, (sum, l) => sum + l.qty);

  /// 0..100, rounded: the space still free, counted in medium jars.
  int get fillPercent {
    final fullM = fullCount('medium', type);
    final fullS = fullCount('small', type);
    final free =
        mediumRoomBesideLarges(type, countOf('large')) -
        countOf('medium') -
        countOf('small') * fullM / fullS;
    final pct = (100 * (1 - free / fullM)).round();
    return pct.clamp(0, 100);
  }

  bool get isFull =>
      roomFor('large') == 0 && roomFor('medium') == 0 && roomFor('small') == 0;
}

/// Identity of a carton for the packing check-off: its number, type and exact
/// contents. When a quantity changes, the cartons it reshuffles get a new key,
/// so a tick never stays on a carton whose contents are no longer what was
/// packed.
String cartonPackKey(Carton carton) {
  final lines = carton.lines.map((l) => '${l.itemCode}x${l.qty}').join(',');
  return '${carton.number}|${carton.type.name}|$lines';
}

class PackingResult {
  const PackingResult({
    required this.cartons,
    required this.unpacked,
    required this.totalJars,
  });

  final List<Carton> cartons;

  /// Lines with no known jar size: pack by hand.
  final List<PackLine> unpacked;
  final int totalJars;

  int get largeUsed => cartons.where((c) => c.type == CartonType.large).length;
  int get b2bUsed => cartons.where((c) => c.type == CartonType.b2b).length;
  bool get isEmpty => cartons.isEmpty && unpacked.isEmpty;
}

const List<String> _sizesBigFirst = ['large', 'medium', 'small'];

int _sizeRank(String size) {
  switch (size) {
    case 'large':
      return 0;
    case 'medium':
      return 1;
    default:
      return 2;
  }
}

int _byName(PackLine a, PackLine b) =>
    a.name.toLowerCase().compareTo(b.name.toLowerCase());

/// Packs [lines] into cartons: as few cartons as possible, then as few
/// cartons mixing jar sizes, then as few flavours split across cartons.
///
/// Owner rules:
/// * 2026-12-01: full single-flavour cartons first, the mixes at the end.
///   Every item first fills as many whole cartons of its own as it can.
/// * 2026-12-04: in the mixes, keep the large jars together and the medium
///   jars together, so at most one carton holds both; a size shares a carton
///   only when that saves a carton. Room beside large jars follows
///   [mediumRoomBesideLarges] (1 large out = 2 medium in).
///
/// Cartons open as Large while [largeInHand] lasts, else B2B; a mixed Large
/// carton whose contents fit a B2B one is switched, saving a Large carton.
PackingResult packCartons(List<PackLine> lines, {int largeInHand = 0}) {
  final packable = <PackLine>[];
  final unpacked = <PackLine>[];
  var totalJars = 0;
  for (final line in lines) {
    if (line.qty <= 0) continue;
    if (fullCount(line.size, CartonType.b2b) == 0) {
      unpacked.add(line);
    } else {
      packable.add(line);
      totalJars += line.qty;
    }
  }
  final sizes = packable.map((l) => l.size).toSet();

  // The leftovers can be laid out a few ways; try each and keep the best.
  // At most 3 sizes, so at most 8 tries on a handful of lines.
  _Packer? best;
  for (var mask = 0; mask < 8; mask++) {
    final concentrate = <String>{
      for (var i = 0; i < 3; i++)
        if (mask & (1 << i) != 0) _sizesBigFirst[i],
    };
    // A flag for a size that is not in the load changes nothing.
    if (!concentrate.every(sizes.contains)) continue;
    final packer = _Packer(largeInHand)..pack(packable, concentrate);
    if (best == null || packer.score.isBetterThan(best.score)) best = packer;
  }

  return PackingResult(
    cartons: best?.cartons ?? const [],
    unpacked: unpacked,
    totalJars: totalJars,
  );
}

class _Score {
  const _Score(this.cartons, this.sizeMixes, this.splits, this.largeUsed);

  final int cartons;

  /// Cartons holding more than one jar size.
  final int sizeMixes;

  /// Items found in more than one carton.
  final int splits;
  final int largeUsed;

  bool isBetterThan(_Score o) {
    if (cartons != o.cartons) return cartons < o.cartons;
    if (sizeMixes != o.sizeMixes) return sizeMixes < o.sizeMixes;
    if (splits != o.splits) return splits < o.splits;
    return largeUsed < o.largeUsed;
  }
}

class _Packer {
  _Packer(this.largeInHand);

  final int largeInHand;
  final List<Carton> cartons = [];
  int _largeUsed = 0;

  CartonType _nextType([int extra = 0]) =>
      _largeUsed + extra < largeInHand ? CartonType.large : CartonType.b2b;

  Carton _open() {
    final type = _nextType();
    if (type == CartonType.large) _largeUsed += 1;
    final carton = Carton(number: cartons.length + 1, type: type);
    cartons.add(carton);
    return carton;
  }

  /// Types of the new cartons [amount] jars of [size] need on their own.
  List<CartonType> _plan(int amount, String size) {
    final types = <CartonType>[];
    var left = amount;
    var largeTaken = 0;
    while (left > 0) {
      final type = _nextType(largeTaken);
      if (type == CartonType.large) largeTaken += 1;
      types.add(type);
      left -= fullCount(size, type);
    }
    return types;
  }

  static int _capacity(List<CartonType> types, String size) =>
      types.fold(0, (sum, t) => sum + fullCount(size, t));

  static void _put(Carton carton, PackLine line, int qty) {
    if (qty <= 0) return;
    carton.lines.add(
      CartonLine(
        itemCode: line.itemCode,
        name: line.name,
        size: line.size,
        qty: qty,
      ),
    );
  }

  void pack(List<PackLine> packable, Set<String> concentrate) {
    final sorted = [...packable]
      ..sort((a, b) {
        final bySize = _sizeRank(a.size).compareTo(_sizeRank(b.size));
        return bySize != 0 ? bySize : _byName(a, b);
      });

    // 1. Whole cartons of one item.
    final leftovers = <PackLine>[];
    for (final line in sorted) {
      var remaining = line.qty;
      while (true) {
        final perCarton = fullCount(line.size, _nextType());
        if (perCarton <= 0 || remaining < perCarton) break;
        _put(_open(), line, perCarton);
        remaining -= perCarton;
      }
      if (remaining > 0) {
        leftovers.add(
          PackLine(
            itemCode: line.itemCode,
            name: line.name,
            size: line.size,
            qty: remaining,
          ),
        );
      }
    }

    // 2. The mixes: one size at a time, large first.
    final mixedFrom = cartons.length;
    for (final size in _sizesBigFirst) {
      final items = leftovers.where((l) => l.size == size).toList()
        ..sort((a, b) {
          final byQty = b.qty.compareTo(a.qty);
          return byQty != 0 ? byQty : _byName(a, b);
        });
      if (items.isEmpty) continue;
      final total = items.fold(0, (sum, l) => sum + l.qty);

      // The mixed carton with the most room for this size.
      Carton? host;
      var room = 0;
      for (var i = mixedFrom; i < cartons.length; i++) {
        final r = cartons[i].roomFor(size);
        if (r > room) {
          host = cartons[i];
          room = r;
        }
      }

      // Share the host only when that saves a carton; otherwise this size
      // stays in cartons of its own.
      var rest = items;
      if (host != null) {
        final hi = room < total ? room : total;
        final shared = _plan(total - hi, size);
        if (shared.length < _plan(total, size).length) {
          final lo = total - _capacity(shared, size);
          rest = _fillHost(host, items, lo < 0 ? 0 : lo, hi);
        }
      }
      final restTotal = rest.fold(0, (sum, l) => sum + l.qty);
      if (restTotal == 0) continue;
      final types = _plan(restTotal, size);
      final bins = [for (var i = 0; i < types.length; i++) _open()];
      if (concentrate.contains(size)) {
        _concentrate(bins, rest, size);
      } else {
        _firstFit(bins, rest, size);
      }
    }

    for (var i = mixedFrom; i < cartons.length; i++) {
      final c = cartons[i];
      c.lines.sort((a, b) {
        final bySize = _sizeRank(a.size).compareTo(_sizeRank(b.size));
        if (bySize != 0) return bySize;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
      if (c.type == CartonType.large && c.fitsAs(CartonType.b2b)) {
        c.type = CartonType.b2b;
      }
    }
  }

  /// Puts between [lo] and [hi] jars of [items] into [host], whole items when
  /// some set of them lands in that range (fewest items, then fewest jars),
  /// else exactly [lo] with one item split. Returns what is left to pack.
  List<PackLine> _fillHost(Carton host, List<PackLine> items, int lo, int hi) {
    // best[s] = fewest items summing to exactly s jars.
    final best = List<List<int>?>.filled(hi + 1, null);
    best[0] = [];
    for (var i = 0; i < items.length; i++) {
      for (var s = hi; s >= items[i].qty; s--) {
        final prev = best[s - items[i].qty];
        if (prev == null) continue;
        if (best[s] == null || prev.length + 1 < best[s]!.length) {
          best[s] = [...prev, i];
        }
      }
    }
    List<int>? pick;
    for (var s = lo; s <= hi; s++) {
      final set = best[s];
      if (set == null || (s == 0 && lo > 0)) continue;
      if (pick == null || set.length < pick.length) pick = set;
    }

    final rest = <PackLine>[];
    if (pick != null) {
      for (var i = 0; i < items.length; i++) {
        if (pick.contains(i)) {
          _put(host, items[i], items[i].qty);
        } else {
          rest.add(items[i]);
        }
      }
      return rest;
    }
    // No whole set fits: smallest items first, the last one split.
    var need = lo;
    for (final line in items.reversed) {
      final take = need < line.qty ? need : line.qty;
      _put(host, line, take);
      need -= take;
      if (line.qty > take) {
        rest.add(
          PackLine(
            itemCode: line.itemCode,
            name: line.name,
            size: line.size,
            qty: line.qty - take,
          ),
        );
      }
    }
    return rest.reversed.toList();
  }

  /// Fills [bins] in order so only the last is part-full (the most room
  /// left for the next size); whole items make up the last bin when some set
  /// of them is exactly its share.
  void _concentrate(List<Carton> bins, List<PackLine> items, String size) {
    final total = items.fold(0, (sum, l) => sum + l.qty);
    final head = bins.sublist(0, bins.length - 1);
    final lastShare = total - _capacity([for (final b in head) b.type], size);
    final last = bins.last;

    // Fewest whole items summing to exactly the last bin's share.
    final best = List<List<int>?>.filled(lastShare + 1, null);
    best[0] = [];
    for (var i = 0; i < items.length; i++) {
      for (var s = lastShare; s >= items[i].qty; s--) {
        final prev = best[s - items[i].qty];
        if (prev == null) continue;
        if (best[s] == null || prev.length + 1 < best[s]!.length) {
          best[s] = [...prev, i];
        }
      }
    }
    final pick = best[lastShare];
    if (pick != null) {
      for (final i in pick) {
        _put(last, items[i], items[i].qty);
      }
      _firstFit(head, [
        for (var i = 0; i < items.length; i++)
          if (!pick.contains(i)) items[i],
      ], size);
      return;
    }
    // Stream, biggest first: each bin full before the next.
    var bin = 0;
    for (final line in items) {
      var remaining = line.qty;
      while (remaining > 0) {
        final room = bins[bin].roomFor(size);
        if (room == 0) {
          bin += 1;
          continue;
        }
        final n = remaining < room ? remaining : room;
        _put(bins[bin], line, n);
        remaining -= n;
      }
    }
  }

  /// Biggest first, each item whole into the first bin it fits; what fits
  /// no bin whole is split into the free space, bins in order.
  void _firstFit(List<Carton> bins, List<PackLine> items, String size) {
    final split = <PackLine>[];
    for (final line in items) {
      Carton? home;
      for (final b in bins) {
        if (b.roomFor(size) >= line.qty) {
          home = b;
          break;
        }
      }
      if (home != null) {
        _put(home, line, line.qty);
      } else {
        split.add(line);
      }
    }
    for (final line in split) {
      var remaining = line.qty;
      for (final b in bins) {
        if (remaining == 0) break;
        final room = b.roomFor(size);
        final n = remaining < room ? remaining : room;
        _put(b, line, n);
        remaining -= n;
      }
      // Bins were sized for the total, so nothing is left; guard anyway.
      while (remaining > 0) {
        final b = _open();
        final n = remaining < b.roomFor(size) ? remaining : b.roomFor(size);
        _put(b, line, n);
        remaining -= n;
      }
    }
  }

  _Score get score {
    final seen = <String, int>{};
    for (final c in cartons) {
      for (final code in c.lines.map((l) => l.itemCode).toSet()) {
        seen[code] = (seen[code] ?? 0) + 1;
      }
    }
    return _Score(
      cartons.length,
      cartons
          .where((c) => c.lines.map((l) => l.size).toSet().length > 1)
          .length,
      seen.values.where((n) => n > 1).length,
      cartons.where((c) => c.type == CartonType.large).length,
    );
  }
}

/// The packing plan as the `carton_plan` object `submit_transfer` takes (the
/// caller JSON-encodes it), so the receiving branch sees exactly the cartons
/// the packer saw. Shape: version, totals, `cartons[]` (number, type, jars,
/// lines) and the `unpacked` hand-packed lines.
Map<String, dynamic> cartonPlanToJson(PackingResult result) {
  Map<String, dynamic> lineJson(String code, String name, int qty) => {
    'item_code': code,
    'item_name': name,
    'qty': qty,
  };
  return {
    'version': 1,
    'total_cartons': result.cartons.length,
    'total_jars': result.totalJars,
    'large': result.largeUsed,
    'b2b': result.b2bUsed,
    'cartons': [
      for (final c in result.cartons)
        {
          'number': c.number,
          'type': c.type.name,
          'jars': c.jars,
          'lines': [
            for (final l in c.lines) lineJson(l.itemCode, l.name, l.qty),
          ],
        },
    ],
    'unpacked': [
      for (final l in result.unpacked) lineJson(l.itemCode, l.name, l.qty),
    ],
  };
}
