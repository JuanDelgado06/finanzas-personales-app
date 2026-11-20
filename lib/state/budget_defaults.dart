import '../models/budget_item.dart';

/// Valores iniciales de un presupuesto vacío. Viven aquí para que el
/// formulario nuevo ([AppState.resetForm]) y la importación desde texto
/// ([BudgetCodec.fromText]) arranquen con las mismas filas.

const List<String> kDefaultCategories = [
  'Comida',
  'Transporte',
  'Mercado',
  'Salud',
  'Hogar',
  'Otros',
];

List<BudgetItem> defaultAssets() => [
  BudgetItem(id: '1', name: 'Nequi', amount: 0),
  BudgetItem(id: '2', name: 'Uala', amount: 0),
  BudgetItem(id: '3', name: 'Davivienda', amount: 0),
  BudgetItem(id: '4', name: 'Efectivo', amount: 0),
];

List<BudgetItem> defaultOwed() => [
  BudgetItem(id: '5', name: 'Me deben', amount: 0),
];

List<BudgetItem> defaultIncomes() => [
  BudgetItem(id: '12', name: 'Sueldo', amount: 0),
];

List<dynamic> defaultLiabilities() => [
  Liability(id: '8', name: 'Moto', amount: 0),
  Liability(id: '9', name: 'Arriendo', amount: 0),
  Liability(id: '10', name: 'Servicios', amount: 0),
  Liability(id: '11', name: 'Mercado', amount: 0),
];

List<CreditCard> defaultCreditCards() => [
  CreditCard(
    id: '6',
    name: 'Tarjeta N',
    creditLimit: 0,
    balance: 0,
    minimum: 0,
    paymentTotal: 0,
  ),
];
