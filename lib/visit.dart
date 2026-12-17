import 'dart:math';

enum Outcome {
  orderPlaced('Order placed'),
  noOrder('No order'),
  shopClosed('Shop closed'),
  followUp('Follow up');

  const Outcome(this.label);
  final String label;
}

// A truncated preview must never be passed to the API as a complete visit.
typedef VisitPreview = ({
  String shopName,
  String outcomeLabel,
  String note,
  DateTime createdAt,
  bool synced,
  String? lastError,
});

class Visit {
  Visit({
    required this.shopName,
    required this.outcome,
    this.note = '',
    String? id,
    DateTime? createdAt,
    this.syncedAt,
    this.attempts = 0,
    this.lastError,
  }) : id = id ?? _newId(),
       createdAt = (createdAt ?? DateTime.now()).toUtc();

  final String id;
  final String shopName;
  final Outcome outcome;
  final String note;
  final DateTime createdAt;
  final DateTime? syncedAt;
  final int attempts;
  final String? lastError;

  static String _newId() {
    final random = Random.secure();
    return List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  Map<String, Object?> toRow() => {
    'id': id,
    'shopName': shopName,
    'outcome': outcome.name,
    'note': note,
    'createdAt': createdAt.microsecondsSinceEpoch,
    'syncedAt': syncedAt?.microsecondsSinceEpoch,
    'attempts': attempts,
    'lastError': lastError,
  };

  factory Visit.fromRow(Map<String, Object?> row) {
    DateTime utc(Object? value) =>
        DateTime.fromMicrosecondsSinceEpoch(value as int, isUtc: true);

    return Visit(
      id: row['id'] as String,
      shopName: row['shopName'] as String,
      outcome: Outcome.values.byName(row['outcome'] as String),
      note: row['note'] as String,
      createdAt: utc(row['createdAt']),
      syncedAt: row['syncedAt'] == null ? null : utc(row['syncedAt']),
      attempts: row['attempts'] as int,
      lastError: row['lastError'] as String?,
    );
  }
}
