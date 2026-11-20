import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import '../models/budget_item.dart';
import '../models/monthly_budget.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../services/budget_codec.dart';
import '../services/budget_repository.dart';
import 'budget_defaults.dart';

export 'budget_defaults.dart' show kDefaultCategories;

class AppState extends ChangeNotifier {
  final AuthService authService;
  late final ApiService apiService;
  late final BudgetRepository _repo;

  // Form state
  bool _syncingPendingOps = false;
  int _pendingOpsCount = 0;
  bool _hasUnsavedBudgetChanges = false;

  String monthName = '';
  DateTime selectedBudgetDate = DateTime.now();
  List<BudgetItem> assets = [];
  List<BudgetItem> owed = [];
  List<BudgetItem> incomes = []; // ingresos fijos (sueldo, etc.)
  double savingsPercent = 0; // % de los ingresos que se aparta como ahorro
  List<BudgetItem> savings = []; // metas de ahorro apartadas del periodo
  List<dynamic> liabilities = []; // only Liability
  List<CreditCard> creditCards = defaultCreditCards();
  List<MicroExpense> microExpenses = [];
  List<String> microExpenseCategories = List.from(kDefaultCategories);

  // Saved budgets
  List<MonthlyBudget> savedBudgets = [];
  bool loadingBudgets = false;
  bool isLoadingMonth = false; // Indicador para el cargamento inicial del mes
  bool _reportedServerMisconfiguration = false;

  bool get isSyncingPendingOps => _syncingPendingOps;
  bool get hasPendingSync => _pendingOpsCount > 0;
  int get pendingOpsCount => _pendingOpsCount;
  bool get hasUnsavedBudgetChanges => _hasUnsavedBudgetChanges;

  String get _userCacheKey {
    final uid = authService.currentUser?.uid;
    return uid == null || uid.isEmpty ? 'anonymous' : uid;
  }

  // Auto-save state
  bool isSaving = false;
  bool lastSaveOk = true;
  String? lastSaveError;
  Timer? _saveDebounce;

  AppState({required this.authService}) {
    apiService = ApiService(
      getIdToken: () => authService.getIdToken(forceRefresh: true),
    );
    _repo = BudgetRepository(
      api: apiService,
      userKey: () => _userCacheKey,
      onPendingCountChanged: (count) {
        _pendingOpsCount = count;
        notifyListeners();
      },
    );
    _resetForm();
    _initPendingOpsState();
  }

  Future<void> _initPendingOpsState() async {
    _pendingOpsCount = await _repo.pendingCount();
    notifyListeners();
  }

  // ── Calculated totals ──────────────────────────────────────────────────────
  double get _baseAssets => assets.fold(0, (sum, i) => sum + i.amount);

  String _normalizePaymentMethod(String value) => value.trim().toLowerCase();

  CreditCard? _findCreditCardByPaymentMethod(String paymentMethod) {
    final key = _normalizePaymentMethod(paymentMethod);
    if (key.isEmpty) return null;
    for (final card in creditCards) {
      if (_normalizePaymentMethod(card.name) == key) return card;
    }
    return null;
  }

  void _applyCreditCardChargeDelta({
    required String paymentMethod,
    required double deltaAmount,
  }) {
    if (deltaAmount == 0) return;
    final card = _findCreditCardByPaymentMethod(paymentMethod);
    if (card == null) return;

    final nextTotal = card.paymentTotal + deltaAmount;
    card.paymentTotal = nextTotal > 0 ? nextTotal : 0;
    final nextBalance = card.creditLimit - card.paymentTotal;
    card.balance = nextBalance > 0 ? nextBalance : 0;
  }

  Map<String, double> get availableAmountByItemId {
    final remainingById = <String, double>{};
    final itemsByMethod = <String, List<BudgetItem>>{};

    for (final item in assets) {
      remainingById[item.id] = item.amount;
      final key = _normalizePaymentMethod(item.name);
      if (key.isEmpty) continue;
      itemsByMethod.putIfAbsent(key, () => <BudgetItem>[]).add(item);
    }

    for (final expense in microExpenses) {
      final key = _normalizePaymentMethod(expense.paymentMethod);
      if (key.isEmpty) continue;
      final bucket = itemsByMethod[key];
      if (bucket == null || bucket.isEmpty) continue;

      var remainingExpense = expense.amount;
      for (final item in bucket) {
        if (remainingExpense <= 0) break;
        final available = remainingById[item.id] ?? 0;
        if (available <= 0) continue;
        final applied = remainingExpense <= available
            ? remainingExpense
            : available;
        remainingById[item.id] = available - applied;
        remainingExpense -= applied;
      }
      // Si el gasto supera lo disponible, el excedente se refleja como saldo
      // negativo en el último activo con ese nombre (p. ej. efectivo de 50,000
      // y gasto de 51,000 → -1,000) en vez de quedarse en 0. Así el excedente
      // ya está descontado de los activos y no se cuenta otra vez como pasivo
      // en _uncoveredMicroExpenses.
      if (remainingExpense > 0) {
        final last = bucket.last;
        remainingById[last.id] =
            (remainingById[last.id] ?? 0) - remainingExpense;
      }
    }

    return remainingById;
  }

  double get _microExpensesCoveredByAssets {
    final remainingTotal = availableAmountByItemId.values.fold(
      0.0,
      (sum, value) => sum + value,
    );
    final covered = _baseAssets - remainingTotal;
    return covered > 0 ? covered : 0;
  }

  double get _totalOwed => owed.fold(0.0, (sum, item) => sum + item.amount);

  double get _microExpensesCoveredByCreditCards {
    double total = 0;
    for (final expense in microExpenses) {
      if (_findCreditCardByPaymentMethod(expense.paymentMethod) != null) {
        total += expense.amount;
      }
    }
    return total;
  }

  double get _uncoveredMicroExpenses {
    final remaining =
        totalMicroExpenses -
        _microExpensesCoveredByAssets -
        _microExpensesCoveredByCreditCards;
    return remaining > 0 ? remaining : 0;
  }

  double get totalAssets =>
      availableAmountByItemId.values.fold(0.0, (sum, value) => sum + value) +
      _totalOwed;

  double get totalMicroExpenses =>
      microExpenses.fold(0, (sum, m) => sum + m.amount);

  double get totalLiabilitiesWithoutMicro =>
      liabilities.fold(0.0, (sum, l) {
        if (l is Liability) return sum + l.amount;
        return sum;
      }) +
      creditCards.fold(0.0, (sum, c) => sum + c.paymentTotal);
  double get partialLiabilitiesWithoutMicro =>
      liabilities.fold(0.0, (sum, l) {
        if (l is Liability) return sum + l.amount;
        return sum;
      }) +
      creditCards.fold(0.0, (sum, c) => sum + c.minimum);

  double get totalLiabilities =>
      totalLiabilitiesWithoutMicro + _uncoveredMicroExpenses;
  double get partialLiabilities =>
      partialLiabilitiesWithoutMicro + _uncoveredMicroExpenses;
  double get netWorth => totalAssets - totalLiabilities;
  double get partialNetWorth => totalAssets - partialLiabilities;
  double get savingsGoal => totalAssets - partialLiabilities;

  /// Total apartado en metas de ahorro. No se descuenta del balance neto
  /// (el dinero sigue siendo tuyo), solo de lo disponible para gastar.
  double get totalSavings => savings.fold(0.0, (sum, s) => sum + s.amount);

  /// Lo que queda para gastar sin tocar el ahorro: balance neto menos metas.
  double get availableToSpend => netWorth - totalSavings;

  // ── Plan de ahorro sobre ingresos fijos ────────────────────────────────────
  double get totalIncome => incomes.fold(0.0, (sum, i) => sum + i.amount);

  /// Con ingresos definidos, el ahorro se calcula como porcentaje del ingreso
  /// y lo libre para gastar sale del ingreso, no del saldo de las cuentas.
  bool get hasIncomePlan => totalIncome > 0;

  double get savingsTarget => totalIncome * savingsPercent / 100;

  /// Ingreso menos ahorro, gastos fijos, pago de tarjetas y gastos hormiga.
  /// Los gastos hormiga pagados con tarjeta ya suman al pago de esa tarjeta,
  /// así que solo se restan los que no pasaron por una.
  double get freeToSpend =>
      totalIncome -
      savingsTarget -
      totalLiabilitiesWithoutMicro -
      (totalMicroExpenses - _microExpensesCoveredByCreditCards);

  /// Mayor porcentaje de ahorro que cabe tras los gastos fijos y las tarjetas.
  double get maxSavingsPercent {
    if (totalIncome <= 0) return 0;
    final percent =
        (totalIncome - totalLiabilitiesWithoutMicro) / totalIncome * 100;
    return percent.clamp(0, 100).toDouble();
  }

  bool get savingsExceedsCapacity =>
      hasIncomePlan && savingsPercent > maxSavingsPercent + 0.001;
  double get budgetUsagePercent {
    if (totalAssets <= 0) return 0;
    final percent = (totalLiabilities / totalAssets) * 100;
    if (!percent.isFinite) return 0;
    return percent.clamp(0, 999).toDouble();
  }

  MapEntry<String, double>? get topMicroExpenseCategory {
    if (microExpenses.isEmpty) return null;
    final byCategory = <String, double>{};
    for (final m in microExpenses) {
      final key = m.category.trim().isEmpty ? 'General' : m.category.trim();
      byCategory[key] = (byCategory[key] ?? 0) + m.amount;
    }

    final sorted = byCategory.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return sorted.first;
  }

  MapEntry<String, int>? get mostActiveMicroExpenseDay {
    if (microExpenses.isEmpty) return null;

    final countsByDay = <DateTime, int>{};
    for (final expense in microExpenses) {
      final day = DateTime(
        expense.createdAt.year,
        expense.createdAt.month,
        expense.createdAt.day,
      );
      countsByDay[day] = (countsByDay[day] ?? 0) + 1;
    }

    final sortedDays = countsByDay.entries.toList()
      ..sort((a, b) {
        final byCount = b.value.compareTo(a.value);
        if (byCount != 0) return byCount;
        return b.key.compareTo(a.key);
      });

    final topDay = sortedDays.first;
    return MapEntry(_formatMicroExpenseDay(topDay.key), topDay.value);
  }

  MapEntry<String, double>? get highestSpendingDay {
    if (microExpenses.isEmpty) return null;

    final totalsByDay = <DateTime, double>{};
    for (final expense in microExpenses) {
      final day = DateTime(
        expense.createdAt.year,
        expense.createdAt.month,
        expense.createdAt.day,
      );
      totalsByDay[day] = (totalsByDay[day] ?? 0) + expense.amount;
    }

    final sortedDays = totalsByDay.entries.toList()
      ..sort((a, b) {
        final byAmount = b.value.compareTo(a.value);
        if (byAmount != 0) return byAmount;
        return b.key.compareTo(a.key);
      });

    final topDay = sortedDays.first;
    return MapEntry(_formatMicroExpenseDay(topDay.key), topDay.value);
  }

  String _formatMicroExpenseDay(DateTime date) {
    const weekdays = [
      'Lunes',
      'Martes',
      'Miércoles',
      'Jueves',
      'Viernes',
      'Sábado',
      'Domingo',
    ];
    return '${weekdays[date.weekday - 1]} ${date.day}';
  }

  List<String> get assetNames =>
      assets.map((a) => a.name.trim()).where((n) => n.isNotEmpty).toList();

  List<String> get paymentMethodNames {
    final names = <String>[];
    for (final n in assetNames) {
      if (!names.contains(n)) names.add(n);
    }
    for (final c in creditCards) {
      final cardName = c.name.trim();
      if (cardName.isEmpty) continue;
      if (!names.contains(cardName)) names.add(cardName);
    }
    return names;
  }

  // ── Form actions ───────────────────────────────────────────────────────────
  bool _monthNameTaken(String name) {
    final key = name.trim().toLowerCase();
    if (key.isEmpty) return false;
    return savedBudgets.any((b) => b.monthName.trim().toLowerCase() == key);
  }

  /// Devuelve la primera fecha (a partir de hoy) cuyo nombre todavía no tiene
  /// un presupuesto guardado. El nombre incluye el día, así que solo hay
  /// colisión si ya se creó otro presupuesto el mismo día; en ese caso se
  /// avanza al día siguiente para no sobrescribirlo al autoguardar.
  DateTime _nextAvailableDate() {
    final now = DateTime.now();
    var candidate = DateTime(now.year, now.month, now.day);
    var guard = 0;
    while (_monthNameTaken(formatMonthName(candidate)) && guard < 366) {
      candidate = DateTime(candidate.year, candidate.month, candidate.day + 1);
      guard++;
    }
    return candidate;
  }

  void _resetForm() {
    final targetDate = _nextAvailableDate();
    selectedBudgetDate = targetDate;
    monthName = formatMonthName(targetDate);
    _hasUnsavedBudgetChanges = false;
    microExpenseCategories = List.from(kDefaultCategories);
    assets = defaultAssets();
    owed = defaultOwed();
    incomes = defaultIncomes();
    savingsPercent = 0;
    savings = [];
    liabilities = defaultLiabilities();
    creditCards = defaultCreditCards();
    microExpenses = [];
  }

  List<BudgetItem> _cloneItems(List<BudgetItem> items) =>
      items.map((a) => BudgetItem.fromJson(a.toJson())).toList();

  /// Empieza un periodo nuevo partiendo del actual en vez de un formulario
  /// vacío. Cada cuenta arranca con lo que le quedaba disponible (saldo menos
  /// los gastos hormiga pagados con ella). Se conservan lo que me deben, los
  /// ingresos fijos, los gastos fijos, las tarjetas, el ahorro (porcentaje y
  /// metas) y las categorías. Solo se vacían los gastos hormiga, que
  /// pertenecen al periodo anterior.
  ///
  /// Llamar después de guardar el presupuesto actual, para que
  /// [_nextAvailableDate] no le asigne su mismo nombre.
  void startNewPeriod() {
    final available = availableAmountByItemId;
    final targetDate = _nextAvailableDate();
    selectedBudgetDate = targetDate;
    monthName = formatMonthName(targetDate);
    assets = assets
        .map(
          (a) => BudgetItem(
            id: a.id,
            name: a.name,
            amount: available[a.id] ?? a.amount,
          ),
        )
        .toList();
    owed = _cloneItems(owed);
    incomes = _cloneItems(incomes);
    savings = _cloneItems(savings);
    liabilities = liabilities
        .whereType<Liability>()
        .map((l) => Liability.fromJson(l.toJson()))
        .toList();
    creditCards = creditCards
        .map((c) => CreditCard.fromJson(c.toJson()))
        .toList();
    microExpenses = [];
    markBudgetDirty();
  }

  void resetForm() {
    _resetForm();
    _repo.clearDraft();
    notifyListeners();
  }

  static const _monthNamesEs = [
    'Enero',
    'Febrero',
    'Marzo',
    'Abril',
    'Mayo',
    'Junio',
    'Julio',
    'Agosto',
    'Septiembre',
    'Octubre',
    'Noviembre',
    'Diciembre',
  ];

  /// Formatea [date] como "d Mes yyyy" en español (incluye el día para que dos
  /// presupuestos del mismo mes no compartan nombre). Si los datos de locale de
  /// `intl` no están inicializados (p. ej. en tests o muy al inicio del
  /// arranque de la app) recurre a una tabla local en vez de lanzar.
  String formatMonthName(DateTime date) {
    String month;
    try {
      final raw = _monthFormatter.format(DateTime(date.year, date.month));
      month = raw[0].toUpperCase() + raw.substring(1);
    } catch (_) {
      month = _monthNamesEs[date.month - 1];
    }
    return '${date.day} $month ${date.year}';
  }

  void setMonthFromDate(DateTime date) {
    selectedBudgetDate = date;
    monthName = formatMonthName(date);
    markBudgetDirty();
  }

  String get selectedDayLabel {
    try {
      return DateFormat('d', 'es_CO').format(selectedBudgetDate);
    } catch (_) {
      return selectedBudgetDate.day.toString();
    }
  }

  void ensureCurrentMonthLoaded({bool notify = true}) {
    if (monthName.trim().isNotEmpty) return;
    selectedBudgetDate = DateTime.now();
    monthName = _currentMonthName;
    if (notify) notifyListeners();
  }

  Future<bool> duplicateFromLatestBudget({String? targetMonthName}) async {
    final target = (targetMonthName ?? monthName).trim();

    if (savedBudgets.isEmpty) {
      await loadBudgets();
    }
    if (savedBudgets.isEmpty) return false;

    final targetKey = target.toLowerCase();
    final sorted = List<MonthlyBudget>.from(savedBudgets)
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    MonthlyBudget? source;
    for (final budget in sorted) {
      if (budget.monthName.trim().toLowerCase() != targetKey) {
        source = budget;
        break;
      }
    }

    if (source == null) return false;

    _loadDeepCopyOf(
      source,
      monthName: target.isEmpty ? _currentMonthName : target,
    );
    return true;
  }

  /// Carga en el formulario una copia profunda de [source] (editarla no toca
  /// el presupuesto guardado) con el nombre [monthName], y la marca como
  /// cambio sin guardar.
  void _loadDeepCopyOf(MonthlyBudget source, {required String monthName}) {
    this.monthName = monthName;
    assets = _cloneItems(source.assets);
    owed = _cloneItems(source.owed);
    incomes = _cloneItems(source.incomes);
    savingsPercent = source.savingsPercent;
    savings = _cloneItems(source.savings);
    final clonedLiabilities = <dynamic>[];
    for (final l in source.liabilities) {
      if (l is Liability) {
        clonedLiabilities.add(Liability.fromJson(l.toJson()));
        continue;
      }
      if (l is Map) {
        final raw = Map<String, dynamic>.from(l);
        if ((raw['type'] ?? '').toString() == 'credit-card') {
          continue;
        }
        try {
          clonedLiabilities.add(Liability.fromJson(raw));
        } catch (_) {
          // Ignorar liabilities invalidas heredadas de datos antiguos.
        }
      }
    }
    liabilities = clonedLiabilities;
    creditCards = [
      for (final c in source.creditCards)
        _tryClone(
          () => CreditCard.fromJson(c.toJson()),
          () => CreditCard(
            id: c.id,
            name: c.name,
            creditLimit: c.creditLimit,
            balance: c.balance,
            minimum: c.minimum,
            paymentTotal: c.paymentTotal,
            cutoffDay: c.cutoffDay,
            paymentDay: c.paymentDay,
            type: c.type,
          ),
        ),
    ];
    microExpenses = [
      for (final m in source.microExpenses)
        _tryClone(
          () => MicroExpense.fromJson(m.toJson()),
          () => MicroExpense(
            id: m.id,
            amount: m.amount,
            category: m.category,
            paymentMethod: m.paymentMethod,
            createdAt: m.createdAt,
          ),
        ),
    ];
    microExpenseCategories = source.microExpenseCategories.isNotEmpty
        ? List<String>.from(source.microExpenseCategories)
        : List.from(kDefaultCategories);

    _hasUnsavedBudgetChanges = true;
    _writeDraftCache();
    notifyListeners();
  }

  /// Clona vía JSON; si el dato heredado no pasa por fromJson, copia campo a
  /// campo.
  static T _tryClone<T>(T Function() viaJson, T Function() fallback) {
    try {
      return viaJson();
    } catch (_) {
      return fallback();
    }
  }

  void markBudgetDirty({bool notify = true}) {
    _hasUnsavedBudgetChanges = true;
    _writeDraftCache();
    if (notify) notifyListeners();
  }

  void clearBudgetDirty({bool notify = true}) {
    _hasUnsavedBudgetChanges = false;
    if (notify) notifyListeners();
  }

  void updateAsset(int index, {String? name, double? amount}) {
    if (name != null) assets[index].name = name;
    if (amount != null) assets[index].amount = amount;
    markBudgetDirty();
  }

  void addAsset() {
    assets.add(
      BudgetItem(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        name: '',
        amount: 0,
      ),
    );
    markBudgetDirty();
  }

  void removeAsset(int index) {
    assets.removeAt(index);
    markBudgetDirty();
  }

  void updateOwed(int index, {String? name, double? amount}) {
    if (name != null) owed[index].name = name;
    if (amount != null) owed[index].amount = amount;
    markBudgetDirty();
  }

  void addOwed() {
    owed.add(
      BudgetItem(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        name: '',
        amount: 0,
      ),
    );
    markBudgetDirty();
  }

  void removeOwed(int index) {
    owed.removeAt(index);
    markBudgetDirty();
  }

  void updateIncome(int index, {String? name, double? amount}) {
    if (name != null) incomes[index].name = name;
    if (amount != null) incomes[index].amount = amount;
    markBudgetDirty();
  }

  void addIncome() {
    incomes.add(
      BudgetItem(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        name: '',
        amount: 0,
      ),
    );
    markBudgetDirty();
  }

  void removeIncome(int index) {
    incomes.removeAt(index);
    markBudgetDirty();
  }

  void setSavingsPercent(double percent) {
    savingsPercent = percent.clamp(0, 100).toDouble();
    markBudgetDirty();
  }

  void updateSaving(int index, {String? name, double? amount}) {
    if (name != null) savings[index].name = name;
    if (amount != null) savings[index].amount = amount;
    markBudgetDirty();
  }

  void addSaving() {
    savings.add(
      BudgetItem(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        name: '',
        amount: 0,
      ),
    );
    markBudgetDirty();
  }

  void removeSaving(int index) {
    savings.removeAt(index);
    markBudgetDirty();
  }

  void addLiability() {
    liabilities.add(
      Liability(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        name: '',
        amount: 0,
      ),
    );
    markBudgetDirty();
  }

  void addCreditCard() {
    creditCards.add(
      CreditCard(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        name: '',
        creditLimit: 0,
        balance: 0,
        minimum: 0,
        paymentTotal: 0,
      ),
    );
    markBudgetDirty();
  }

  void removeCreditCard(int index) {
    creditCards.removeAt(index);
    markBudgetDirty();
  }

  String? applyCreditCardPayment({
    required String cardId,
    required String assetName,
    required double amount,
  }) {
    if (amount <= 0) return 'Ingresa un monto valido';

    final cardIndex = creditCards.indexWhere((c) => c.id == cardId);
    if (cardIndex < 0) return 'No se encontro la tarjeta';

    final assetIndex = assets.indexWhere(
      (a) =>
          _normalizePaymentMethod(a.name) == _normalizePaymentMethod(assetName),
    );
    if (assetIndex < 0) return 'No se encontro el activo de pago';

    final card = creditCards[cardIndex];
    if (card.paymentTotal <= 0) return 'La tarjeta no tiene saldo pendiente';
    if (amount > card.paymentTotal) return 'El abono supera el saldo pendiente';

    final asset = assets[assetIndex];
    if (amount > asset.amount) return 'Fondos insuficientes en $assetName';

    asset.amount -= amount;
    card.paymentTotal -= amount;
    if (card.paymentTotal < 0) card.paymentTotal = 0;

    final nextBalance = card.creditLimit - card.paymentTotal;
    card.balance = nextBalance > 0 ? nextBalance : 0;

    markBudgetDirty();
    _scheduleSave();
    return null;
  }

  void removeLiability(int index) {
    liabilities.removeAt(index);
    markBudgetDirty();
  }

  void addMicroExpense() {
    final defaultPayment = assetNames.isNotEmpty ? assetNames.first : '';
    microExpenses.add(
      MicroExpense(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        amount: 0,
        category: microExpenseCategories.isNotEmpty
            ? microExpenseCategories.first
            : 'General',
        paymentMethod: defaultPayment,
        createdAt: DateTime.now(),
      ),
    );
    notifyListeners();
  }

  void addMicroExpenseDirect({
    required double amount,
    required String category,
    required String paymentMethod,
  }) {
    microExpenses.insert(
      0,
      MicroExpense(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        amount: amount,
        category: category,
        paymentMethod: paymentMethod,
        createdAt: DateTime.now(),
      ),
    );
    _applyCreditCardChargeDelta(
      paymentMethod: paymentMethod,
      deltaAmount: amount,
    );
    notifyListeners();
    _scheduleSave();
  }

  void updateMicroExpenseDirect(
    int index, {
    required double amount,
    required String category,
    required String paymentMethod,
  }) {
    final old = microExpenses[index];
    _applyCreditCardChargeDelta(
      paymentMethod: old.paymentMethod,
      deltaAmount: -old.amount,
    );

    microExpenses[index].amount = amount;
    microExpenses[index].category = category;
    microExpenses[index].paymentMethod = paymentMethod;

    _applyCreditCardChargeDelta(
      paymentMethod: paymentMethod,
      deltaAmount: amount,
    );
    notifyListeners();
    _scheduleSave();
  }

  void updateMicroExpense(
    int index, {
    double? amount,
    String? category,
    String? paymentMethod,
  }) {
    final old = microExpenses[index];
    final oldAmount = old.amount;
    final oldMethod = old.paymentMethod;

    if (amount != null) microExpenses[index].amount = amount;
    if (category != null) microExpenses[index].category = category;
    if (paymentMethod != null) {
      microExpenses[index].paymentMethod = paymentMethod;
    }

    final next = microExpenses[index];
    _applyCreditCardChargeDelta(
      paymentMethod: oldMethod,
      deltaAmount: -oldAmount,
    );
    _applyCreditCardChargeDelta(
      paymentMethod: next.paymentMethod,
      deltaAmount: next.amount,
    );

    notifyListeners();
  }

  void removeMicroExpense(int index) {
    final removed = microExpenses[index];
    _applyCreditCardChargeDelta(
      paymentMethod: removed.paymentMethod,
      deltaAmount: -removed.amount,
    );
    microExpenses.removeAt(index);
    notifyListeners();
    _scheduleSave();
  }

  // ── Auto-save helpers ─────────────────────────────────────────────────────
  static final _monthFormatter = DateFormat('MMMM', 'es_CO');

  String get _currentMonthName => formatMonthName(DateTime.now());

  void _ensureMonthName() {
    ensureCurrentMonthLoaded();
  }

  void _scheduleSave() {
    _writeDraftCache();
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(seconds: 2), _autoSave);
  }

  Future<void> _autoSave() async {
    _ensureMonthName();
    final budget = _currentFormSnapshot();

    isSaving = true;
    notifyListeners();
    try {
      await apiService.saveBudget(budget);
      lastSaveOk = true;
      lastSaveError = null;
      await _repo.clearDraft();
      await _syncPendingOperations(refreshBudgets: true);
    } catch (e) {
      debugPrint('Auto-save error: $e');
      lastSaveOk = false;
      lastSaveError = e.toString();
      await _repo.enqueueSave(budget);
      _upsertLocalBudget(budget);
      await _repo.writeBudgetsCache(savedBudgets);
      await _repo.clearDraft();
      notifyListeners();
    } finally {
      isSaving = false;
      notifyListeners();
    }
  }

  void addCategory(String name) {
    final trimmed = name.trim();
    if (trimmed.isNotEmpty && !microExpenseCategories.contains(trimmed)) {
      microExpenseCategories.add(trimmed);
      notifyListeners();
    }
  }

  bool removeCategory(String name) {
    if (microExpenseCategories.length <= 1) return false;
    final removed = microExpenseCategories.remove(name);
    if (removed) {
      notifyListeners();
    }
    return removed;
  }

  // ── Apply a saved budget into the active form ─────────────────────────────
  void applyBudget(MonthlyBudget budget) {
    _loadShallowCopyOf(budget, dirty: false);
    _repo.clearDraft();
    notifyListeners();
  }

  /// Carga [budget] en el formulario copiando solo las listas (los items
  /// siguen siendo los mismos objetos).
  void _loadShallowCopyOf(MonthlyBudget budget, {required bool dirty}) {
    selectedBudgetDate = DateTime.now();
    monthName = budget.monthName;
    assets = List.from(budget.assets);
    owed = List.from(budget.owed);
    incomes = List.from(budget.incomes);
    savingsPercent = budget.savingsPercent;
    savings = List.from(budget.savings);
    liabilities = List.from(budget.liabilities);
    creditCards = List.from(budget.creditCards);
    microExpenses = List.from(budget.microExpenses);
    if (budget.microExpenseCategories.isNotEmpty) {
      microExpenseCategories = List.from(budget.microExpenseCategories);
    }
    _hasUnsavedBudgetChanges = dirty;
  }

  void duplicateBudgetToCurrentMonth(
    MonthlyBudget budget, {
    String? targetMonthName,
  }) {
    final target = (targetMonthName ?? _currentMonthName).trim();
    selectedBudgetDate = DateTime.now();
    _loadDeepCopyOf(
      budget,
      monthName: target.isEmpty ? _currentMonthName : target,
    );
  }

  // ── API ───────────────────────────────────────────────────────────────────
  Future<void> loadBudgets() async {
    loadingBudgets = true;
    notifyListeners();
    try {
      await _syncPendingOperations(refreshBudgets: false);
      savedBudgets = await apiService.getBudgets();
      _reportedServerMisconfiguration = false;
      await _repo.writeBudgetsCache(savedBudgets);
    } catch (e) {
      final errorText = e.toString();
      if (errorText.contains('server-misconfiguration')) {
        if (!_reportedServerMisconfiguration) {
          debugPrint(
            'Backend con configuracion invalida (server-misconfiguration). '
            'Verifica variables de entorno de Firebase Admin y MongoDB en Vercel.',
          );
          _reportedServerMisconfiguration = true;
        }
      } else {
        debugPrint('Error loading budgets: $e');
      }
      final cached = await _repo.readBudgetsCache();
      if (cached.isNotEmpty) {
        savedBudgets = cached;
      }
    } finally {
      loadingBudgets = false;
      notifyListeners();
    }
  }

  /// Carga los presupuestos y aplica automáticamente el más reciente.
  ///
  /// Si había un borrador local sin guardar (p. ej. la app se cerró antes de
  /// tocar "Guardar" o antes de que el autoguardado con debounce llegara a
  /// disparar), se reaplica encima para no perder esos cambios.
  Future<void> loadAndAutoApply() async {
    isLoadingMonth = true;
    notifyListeners();
    try {
      final draft = await _repo.readDraft();
      await loadBudgets();
      if (savedBudgets.isNotEmpty) {
        // Ordenar por createdAt descendente y tomar el primero
        final sorted = List<MonthlyBudget>.from(savedBudgets)
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
        applyBudget(sorted.first);
      }
      if (draft != null) {
        _loadShallowCopyOf(draft, dirty: true);
      }
    } finally {
      isLoadingMonth = false;
      notifyListeners();
    }
  }

  Future<bool> saveBudget() async {
    final budget = _currentFormSnapshot();
    try {
      await apiService.saveBudget(budget);
      await _syncPendingOperations(refreshBudgets: false);
      await loadBudgets();
      lastSaveOk = true;
      lastSaveError = null;
      clearBudgetDirty(notify: false);
      await _repo.clearDraft();
      return true;
    } catch (e) {
      debugPrint('Error saving budget: $e');
      lastSaveOk = false;
      lastSaveError = e.toString();
      await _repo.enqueueSave(budget);
      _upsertLocalBudget(budget);
      await _repo.writeBudgetsCache(savedBudgets);
      clearBudgetDirty(notify: false);
      await _repo.clearDraft();
      notifyListeners();
      return false;
    }
  }

  /// Elimina [budget] del historial. Si nunca llegó a sincronizarse con el
  /// servidor (no tiene `monthSlug`) solo existe localmente, así que se
  /// borra de la caché y de la cola de sincronización pendiente sin llamar
  /// al backend; de lo contrario se elimina en el servidor (o se encola
  /// para reintentar si falla la red).
  Future<bool> deleteBudget(MonthlyBudget budget) async {
    final monthSlug = budget.monthSlug;
    if (monthSlug == null || monthSlug.isEmpty) {
      await _repo.cancelPendingSave(budget.monthName);
      final key = budget.monthName.trim().toLowerCase();
      savedBudgets.removeWhere((b) => b.monthName.trim().toLowerCase() == key);
      await _repo.writeBudgetsCache(savedBudgets);
      notifyListeners();
      return true;
    }

    try {
      await apiService.deleteBudget(monthSlug);
      savedBudgets.removeWhere((b) => b.monthSlug == monthSlug);
      await _syncPendingOperations(refreshBudgets: false);
      await _repo.writeBudgetsCache(savedBudgets);
      notifyListeners();
      return true;
    } catch (e) {
      debugPrint('Error deleting budget: $e');
      savedBudgets.removeWhere((b) => b.monthSlug == monthSlug);
      await _repo.enqueueDelete(monthSlug, monthName: budget.monthName);
      await _repo.writeBudgetsCache(savedBudgets);
      notifyListeners();
      return true;
    }
  }

  /// Instantánea del formulario actual (aún no guardado explícitamente).
  ///
  /// Se escribe en cada edición como borrador para que un cierre repentino de
  /// la app no pierda cambios que todavía no pasaron por el botón "Guardar" ni
  /// por el autoguardado con debounce (que depende de red/autenticación).
  MonthlyBudget _currentFormSnapshot() {
    return _ownedByCurrentUser(
      MonthlyBudget(
        monthName: monthName,
        assets: assets,
        owed: owed,
        incomes: incomes,
        savingsPercent: savingsPercent,
        savings: savings,
        liabilities: liabilities,
        creditCards: creditCards,
        microExpenses: microExpenses,
        microExpenseCategories: microExpenseCategories,
        totalAssets: totalAssets,
        totalLiabilities: totalLiabilities,
        netWorth: netWorth,
        partialNetWorth: partialNetWorth,
        createdAt: DateTime.now().toIso8601String(),
      ),
    );
  }

  /// Copia de [b] a nombre del usuario actual. Descarta `id` y `monthSlug`
  /// a propósito: la copia es un presupuesto nuevo para el backend (importado
  /// o migrado), no el mismo documento.
  MonthlyBudget _ownedByCurrentUser(MonthlyBudget b, {String? createdAt}) {
    final user = authService.currentUser;
    return MonthlyBudget(
      monthName: b.monthName,
      assets: b.assets,
      owed: b.owed,
      incomes: b.incomes,
      savingsPercent: b.savingsPercent,
      savings: b.savings,
      liabilities: b.liabilities,
      creditCards: b.creditCards,
      microExpenses: b.microExpenses,
      microExpenseCategories: b.microExpenseCategories,
      totalAssets: b.totalAssets,
      totalLiabilities: b.totalLiabilities,
      netWorth: b.netWorth,
      partialNetWorth: b.partialNetWorth,
      createdAt: createdAt ?? b.createdAt,
      authorId: user?.uid,
      authorName: user?.displayName,
      authorEmail: user?.email,
    );
  }

  Future<void> _writeDraftCache() => _repo.writeDraft(_currentFormSnapshot());

  void _upsertLocalBudget(MonthlyBudget budget) {
    final key = budget.monthName.trim().toLowerCase();
    savedBudgets.removeWhere((b) => b.monthName.trim().toLowerCase() == key);
    savedBudgets.insert(0, budget);
  }

  Future<int> _syncPendingOperations({required bool refreshBudgets}) async {
    if (_syncingPendingOps) return 0;
    if (await _repo.pendingCount() == 0) return 0;

    _syncingPendingOps = true;
    notifyListeners();
    final int processed;
    try {
      processed = await _repo.syncPending();
    } finally {
      _syncingPendingOps = false;
      notifyListeners();
    }

    if (refreshBudgets && processed > 0) {
      try {
        savedBudgets = await apiService.getBudgets();
        await _repo.writeBudgetsCache(savedBudgets);
        notifyListeners();
      } catch (e) {
        debugPrint('Error refreshing budgets after pending sync: $e');
      }
    }

    return processed;
  }

  String _budgetMergeKey(MonthlyBudget b) {
    return [
      b.monthName.trim().toLowerCase(),
      b.createdAt,
      b.totalAssets.toStringAsFixed(2),
      b.totalLiabilities.toStringAsFixed(2),
      b.netWorth.toStringAsFixed(2),
      b.partialNetWorth.toStringAsFixed(2),
    ].join('|');
  }

  Future<int> linkAnonymousWithGoogleAndMigrateBudgets() async {
    final wasAnonymous = authService.currentUser?.isAnonymous ?? false;
    List<MonthlyBudget> anonymousBudgets = [];

    if (wasAnonymous) {
      try {
        anonymousBudgets = await apiService.getBudgets();
      } catch (e) {
        debugPrint('No se pudieron cargar presupuestos anonimos: $e');
      }
    }

    await authService.linkAnonymousWithGoogle();

    int migrated = 0;
    if (anonymousBudgets.isNotEmpty) {
      final currentUserBudgets = await apiService.getBudgets();
      final existing = currentUserBudgets.map(_budgetMergeKey).toSet();

      for (final b in anonymousBudgets) {
        final key = _budgetMergeKey(b);
        if (existing.contains(key)) continue;
        try {
          await apiService.saveBudget(_ownedByCurrentUser(b));
          existing.add(key);
          migrated++;
        } catch (e) {
          debugPrint('Error migrando presupuesto anonimo: $e');
        }
      }
    }

    await loadBudgets();
    return migrated;
  }

  // ── Compartir / importar (formato en BudgetCodec) ──────────────────────────
  String exportBudgetToText(MonthlyBudget budget) => BudgetCodec.toText(budget);

  Future<MonthlyBudget?> importBudgetFromText(String text) async {
    final parsed = BudgetCodec.fromText(
      text,
      fallbackMonthName: _currentMonthName,
    );
    return parsed == null ? null : _ownedByCurrentUser(parsed);
  }

  String exportBudgetToJson(MonthlyBudget budget) => BudgetCodec.toJson(budget);

  Future<MonthlyBudget?> importBudgetFromJson(String jsonStr) async {
    final parsed = BudgetCodec.fromJson(jsonStr);
    if (parsed == null) return null;
    return _ownedByCurrentUser(
      parsed,
      createdAt: DateTime.now().toIso8601String(),
    );
  }
}
