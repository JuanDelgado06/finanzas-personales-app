import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:finanzas_personales/models/monthly_budget.dart';
import 'package:finanzas_personales/services/api_service.dart';
import 'package:finanzas_personales/services/budget_repository.dart';

/// Backend falso: registra lo que recibe y puede simular caída de red a
/// partir de la llamada número [failFromCall].
class FakeApi extends ApiService {
  FakeApi({this.failFromCall}) : super(getIdToken: () async => null);

  final int? failFromCall;
  final saved = <String>[];
  final deleted = <String>[];
  int _calls = 0;

  void _maybeFail() {
    _calls++;
    if (failFromCall != null && _calls >= failFromCall!) {
      throw Exception('sin red');
    }
  }

  @override
  Future<MonthlyBudget> saveBudget(MonthlyBudget budget) async {
    _maybeFail();
    saved.add(budget.monthName);
    return budget;
  }

  @override
  Future<void> deleteBudget(String monthSlug) async {
    _maybeFail();
    deleted.add(monthSlug);
  }
}

MonthlyBudget _budget(String monthName, {String? slug}) => MonthlyBudget(
  monthName: monthName,
  monthSlug: slug,
  assets: const [],
  owed: const [],
  liabilities: const [],
  creditCards: const [],
  microExpenses: const [],
  microExpenseCategories: const [],
  totalAssets: 0,
  totalLiabilities: 0,
  netWorth: 0,
  partialNetWorth: 0,
  createdAt: '2026-11-01T00:00:00.000',
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  BudgetRepository repoWith(ApiService api, {String user = 'u1'}) =>
      BudgetRepository(api: api, userKey: () => user);

  test('enqueueSave reemplaza un guardado pendiente del mismo mes', () async {
    final api = FakeApi();
    final repo = repoWith(api);

    await repo.enqueueSave(_budget('1 Noviembre 2026'));
    await repo.enqueueSave(_budget('1 noviembre 2026 ')); // mismo mes
    await repo.enqueueSave(_budget('2 Noviembre 2026'));
    expect(await repo.pendingCount(), 2);

    expect(await repo.syncPending(), 2);
    expect(api.saved, ['1 noviembre 2026 ', '2 Noviembre 2026']);
    expect(await repo.pendingCount(), 0);
  });

  test('enqueueDelete descarta el guardado pendiente del mismo slug', () async {
    final api = FakeApi();
    final repo = repoWith(api);

    await repo.enqueueSave(_budget('1 Noviembre 2026', slug: 'nov-1'));
    await repo.enqueueDelete('nov-1', monthName: '1 Noviembre 2026');
    expect(await repo.pendingCount(), 1);

    await repo.syncPending();
    expect(api.saved, isEmpty);
    expect(api.deleted, ['nov-1']);
  });

  test('si se cae la red, deja en cola lo que no se envió', () async {
    final api = FakeApi(failFromCall: 2);
    final counts = <int>[];
    final repo = BudgetRepository(
      api: api,
      userKey: () => 'u1',
      onPendingCountChanged: counts.add,
    );

    await repo.enqueueSave(_budget('1 Noviembre 2026'));
    await repo.enqueueSave(_budget('2 Noviembre 2026'));
    await repo.enqueueSave(_budget('3 Noviembre 2026'));

    expect(await repo.syncPending(), 1);
    expect(api.saved, ['1 Noviembre 2026']);
    expect(await repo.pendingCount(), 2);
    expect(counts.last, 2);
  });

  test('cancelPendingSave quita solo el mes indicado', () async {
    final repo = repoWith(FakeApi());
    await repo.enqueueSave(_budget('1 Noviembre 2026'));
    await repo.enqueueSave(_budget('2 Noviembre 2026'));

    await repo.cancelPendingSave('1 NOVIEMBRE 2026');
    expect(await repo.pendingCount(), 1);
  });

  test('caché, borrador y cola están separados por usuario', () async {
    final a = repoWith(FakeApi(), user: 'a');
    final b = repoWith(FakeApi(), user: 'b');

    await a.writeBudgetsCache([_budget('1 Noviembre 2026')]);
    await a.writeDraft(_budget('borrador'));
    await a.enqueueSave(_budget('1 Noviembre 2026'));

    expect(await b.readBudgetsCache(), isEmpty);
    expect(await b.readDraft(), isNull);
    expect(await b.pendingCount(), 0);

    expect((await a.readBudgetsCache()).single.monthName, '1 Noviembre 2026');
    expect((await a.readDraft())?.monthName, 'borrador');
    await a.clearDraft();
    expect(await a.readDraft(), isNull);
  });
}
