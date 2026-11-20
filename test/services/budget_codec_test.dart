import 'package:flutter_test/flutter_test.dart';

import 'package:finanzas_personales/models/budget_item.dart';
import 'package:finanzas_personales/models/monthly_budget.dart';
import 'package:finanzas_personales/services/budget_codec.dart';

MonthlyBudget _sample() => MonthlyBudget(
  monthName: '5 Noviembre 2026',
  monthSlug: 'nov-5',
  assets: [BudgetItem(id: '1', name: 'Nequi', amount: 250000)],
  owed: [BudgetItem(id: '2', name: 'Ana', amount: 40000)],
  incomes: [BudgetItem(id: '3', name: 'Sueldo', amount: 3000000)],
  savingsPercent: 15,
  liabilities: [Liability(id: '4', name: 'Arriendo', amount: 900000)],
  creditCards: [
    CreditCard(
      id: '5',
      name: 'Visa',
      creditLimit: 1000000,
      balance: 800000,
      minimum: 20000,
      paymentTotal: 200000,
    ),
  ],
  microExpenses: [
    MicroExpense(
      id: '6',
      amount: 12000,
      category: 'Comida',
      paymentMethod: 'Nequi',
      createdAt: DateTime(2026, 11, 5),
    ),
  ],
  microExpenseCategories: const ['Comida'],
  totalAssets: 290000,
  totalLiabilities: 1112000,
  netWorth: -822000,
  partialNetWorth: -642000,
  createdAt: '2026-11-05T00:00:00.000',
);

void main() {
  test('JSON ida y vuelta conserva el presupuesto', () {
    final original = _sample();
    final back = BudgetCodec.fromJson(BudgetCodec.toJson(original))!;

    expect(back.monthName, original.monthName);
    expect(back.incomes.single.amount, 3000000);
    expect(back.savingsPercent, 15);
    expect(back.creditCards.single.paymentTotal, 200000);
    expect(back.microExpenses.single.category, 'Comida');
    expect(back.netWorth, original.netWorth);
  });

  test('fromJson rechaza archivos que no son exportaciones', () {
    expect(BudgetCodec.fromJson('no es json'), isNull);
    expect(BudgetCodec.fromJson('{"otra": "cosa"}'), isNull);
    expect(BudgetCodec.fromJson('[1, 2]'), isNull);
  });

  test('fromText usa el mes de respaldo si falta la cabecera', () {
    final parsed = BudgetCodec.fromText(
      '💰 ACTIVOS:\n  Nequi: \$ 10.000\n',
      fallbackMonthName: '1 Enero 2027',
    )!;
    expect(parsed.monthName, '1 Enero 2027');
    expect(parsed.assets.single.amount, 10000);
    // Sin tarjetas ni gastos fijos en el texto: arranca con las filas por
    // defecto del formulario.
    expect(parsed.creditCards.single.name, 'Tarjeta N');
    expect(parsed.liabilities, hasLength(4));
  });

  test('fromText devuelve null si el texto no trae datos', () {
    expect(BudgetCodec.fromText('hola', fallbackMonthName: 'x'), isNull);
  });
}
