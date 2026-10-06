import 'budget_item.dart';

class MonthlyBudget {
  final String? id;
  final String monthName;
  final String? monthSlug;
  final List<BudgetItem> assets;
  final List<BudgetItem> owed;
  /// Ingresos fijos del periodo (sueldo, etc.): dinero que entra, no saldos.
  /// No se suman a los activos; son la base para calcular el ahorro.
  final List<BudgetItem> incomes;
  /// Porcentaje (0-100) de los ingresos fijos que se aparta como ahorro.
  final double savingsPercent;
  /// Metas de ahorro del periodo: dinero apartado que no se debe gastar.
  final List<BudgetItem> savings;
  final List<dynamic> liabilities; // only Liability now
  final List<CreditCard> creditCards;
  final List<MicroExpense> microExpenses;
  final List<String> microExpenseCategories;
  final double totalAssets;
  final double totalLiabilities;
  final double netWorth;
  final double partialNetWorth;
  final String createdAt;
  final String? authorId;
  final String? authorName;
  final String? authorEmail;

  MonthlyBudget({
    this.id,
    required this.monthName,
    this.monthSlug,
    required this.assets,
    required this.owed,
    this.incomes = const [],
    this.savingsPercent = 0,
    this.savings = const [],
    required this.liabilities,
    required this.creditCards,
    required this.microExpenses,
    required this.microExpenseCategories,
    required this.totalAssets,
    required this.totalLiabilities,
    required this.netWorth,
    required this.partialNetWorth,
    required this.createdAt,
    this.authorId,
    this.authorName,
    this.authorEmail,
  });

  double get totalSavings => savings.fold(0.0, (sum, s) => sum + s.amount);

  double get totalIncome => incomes.fold(0.0, (sum, i) => sum + i.amount);

  /// Ahorro que sale del porcentaje elegido sobre los ingresos fijos.
  double get savingsTarget => totalIncome * savingsPercent / 100;

  /// Ahorro del periodo: el porcentaje del ingreso si hay ingresos definidos;
  /// si no, la suma de las metas (presupuestos anteriores a los ingresos).
  double get plannedSavings => totalIncome > 0 ? savingsTarget : totalSavings;

  /// Lo que queda del ingreso tras apartar el ahorro, los gastos fijos, el
  /// pago de tarjetas y los gastos hormiga. Los gastos hormiga pagados con
  /// tarjeta ya están dentro del pago de esa tarjeta, así que no se restan
  /// otra vez.
  double get freeToSpend {
    final fixed = liabilities.fold(
          0.0,
          (sum, l) => l is Liability ? sum + l.amount : sum,
        ) +
        creditCards.fold(0.0, (sum, c) => sum + c.paymentTotal);
    final cardNames = creditCards
        .map((c) => c.name.trim().toLowerCase())
        .where((n) => n.isNotEmpty)
        .toSet();
    final microNotOnCards = microExpenses
        .where((m) => !cardNames.contains(m.paymentMethod.trim().toLowerCase()))
        .fold(0.0, (sum, m) => sum + m.amount);
    return totalIncome - savingsTarget - fixed - microNotOnCards;
  }

  static String? _parseId(dynamic raw) {
    if (raw == null) return null;
    if (raw is String && raw.isNotEmpty) return raw;
    // MongoDB ObjectId serializado como { "$oid": "..." }
    if (raw is Map) {
      final oid = raw['\$oid'] ?? raw['oid'];
      if (oid != null) return oid.toString();
    }
    final s = raw.toString();
    return s.isNotEmpty ? s : null;
  }

  factory MonthlyBudget.fromJson(Map<String, dynamic> json) {
    final rawLiabilities = (json['liabilities'] as List? ?? []);
    // Parsear liabilities (solo Liability, las tarjetas van en creditCards ahora)
    final parsedLiabilities = rawLiabilities
        .whereType<Map>()
        .where((l) => l['type'] != 'credit-card')
        .map((l) => Liability.fromJson(Map<String, dynamic>.from(l)))
        .toList();

    // Parsear creditCards (nueva lista separada)
    var rawCreditCards = (json['creditCards'] as List? ?? []);
    var parsedCreditCards = rawCreditCards
        .whereType<Map>()
        .map((c) => CreditCard.fromJson(Map<String, dynamic>.from(c)))
        .toList();

    // Compatibilidad hacia atrás: si creditCards está vacío, sacar credit-cards de liabilities
    if (parsedCreditCards.isEmpty) {
      final creditCardsFromLiabilities = rawLiabilities
          .whereType<Map>()
          .where((l) => l['type'] == 'credit-card')
          .map((l) => CreditCard.fromJson(Map<String, dynamic>.from(l)))
          .toList();
      parsedCreditCards.addAll(creditCardsFromLiabilities);
    }

    return MonthlyBudget(
      id: _parseId(json['_id']) ?? _parseId(json['id']),
      monthName: json['monthName'] ?? '',
      monthSlug: json['monthSlug']?.toString(),
      assets: (json['assets'] as List? ?? []).map((a) => BudgetItem.fromJson(a)).toList(),
      owed: (json['owed'] as List? ?? []).map((a) => BudgetItem.fromJson(a)).toList(),
      incomes: (json['incomes'] as List? ?? [])
          .whereType<Map>()
          .map((a) => BudgetItem.fromJson(Map<String, dynamic>.from(a)))
          .toList(),
      savingsPercent:
          ((json['savingsPercent'] ?? 0) as num).toDouble().clamp(0, 100).toDouble(),
      savings: (json['savings'] as List? ?? [])
          .whereType<Map>()
          .map((a) => BudgetItem.fromJson(Map<String, dynamic>.from(a)))
          .toList(),
      liabilities: parsedLiabilities,
      creditCards: parsedCreditCards,
      microExpenses:
          (json['microExpenses'] as List? ?? []).map((m) => MicroExpense.fromJson(m)).toList(),
      microExpenseCategories:
          (json['microExpenseCategories'] as List? ?? []).map((c) => c.toString()).toList(),
      totalAssets: (json['totalAssets'] ?? 0).toDouble(),
      totalLiabilities: (json['totalLiabilities'] ?? 0).toDouble(),
      netWorth: (json['netWorth'] ?? 0).toDouble(),
      partialNetWorth: (json['partialNetWorth'] ?? 0).toDouble(),
      createdAt: json['createdAt'] ?? DateTime.now().toIso8601String(),
      authorId: json['authorId'],
      authorName: json['authorName'],
      authorEmail: json['authorEmail'],
    );
  }

  Map<String, dynamic> toJson() => {
        'monthName': monthName,
        'assets': assets.map((a) => a.toJson()).toList(),
        'owed': owed.map((a) => a.toJson()).toList(),
        'incomes': incomes.map((a) => a.toJson()).toList(),
        'savingsPercent': savingsPercent,
        'savings': savings.map((a) => a.toJson()).toList(),
        'liabilities': [
          ...liabilities.map((l) {
            if (l is Liability) return l.toJson();
            return l;
          }),
          ...creditCards.map((c) => {
            'id': c.id,
            'name': c.name,
            'type': 'credit-card',
            // Compatibilidad con APIs que solo persisten amount en liabilities.
            'amount': c.paymentTotal,
            'total': c.paymentTotal,
            'minimum': c.minimum,
            'creditLimit': c.creditLimit,
            'balance': c.balance,
            'paymentTotal': c.paymentTotal,
            'cutoffDay': c.cutoffDay,
            'paymentDay': c.paymentDay,
          }),
        ],
        'creditCards': creditCards.map((c) => c.toJson()).toList(),
        'microExpenses': microExpenses.map((m) => m.toJson()).toList(),
        'microExpenseCategories': microExpenseCategories,
        'totalAssets': totalAssets,
        'totalLiabilities': totalLiabilities,
        'netWorth': netWorth,
        'partialNetWorth': partialNetWorth,
        'totalSavings': totalSavings,
        'createdAt': createdAt,
        'authorId': authorId,
        'authorName': authorName,
        'authorEmail': authorEmail,
      };
}
