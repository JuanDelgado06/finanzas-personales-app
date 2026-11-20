import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import '../models/budget_item.dart';
import '../models/monthly_budget.dart';
import '../state/budget_defaults.dart';
import '../theme/app_theme.dart';

/// Conversión de presupuestos a texto/JSON y de vuelta.
///
/// Son funciones puras: no saben quién es el usuario actual. [AppState]
/// asigna el autor al presupuesto importado.
class BudgetCodec {
  BudgetCodec._();

  // ── JSON (reimportable sin pérdida) ───────────────────────────────────────
  static String toJson(MonthlyBudget budget) {
    final exportData = {
      'version': '1.0',
      'exportedAt': DateTime.now().toIso8601String(),
      'budget': budget.toJson(),
    };
    return jsonEncode(exportData);
  }

  /// Devuelve null si [jsonStr] no es un archivo exportado por [toJson].
  static MonthlyBudget? fromJson(String jsonStr) {
    try {
      final decoded = jsonDecode(jsonStr);
      if (decoded is! Map) return null;

      final budgetData = decoded['budget'];
      if (budgetData is! Map) return null;

      return MonthlyBudget.fromJson(Map<String, dynamic>.from(budgetData));
    } catch (e) {
      debugPrint('Error importing budget from JSON: $e');
      return null;
    }
  }

  // ── Texto legible (para compartir) ────────────────────────────────────────
  static String toText(MonthlyBudget budget) {
    final buffer = StringBuffer();

    buffer.writeln('=== PRESUPUESTO: ${budget.monthName} ===');
    buffer.writeln('Balance neto: ${formatCurrencyFull(budget.netWorth)}');
    buffer.writeln('');

    buffer.writeln('💰 ACTIVOS:');
    for (final asset in budget.assets) {
      if (asset.amount > 0) {
        buffer.writeln('  ${asset.name}: ${formatCurrencyFull(asset.amount)}');
      }
    }

    buffer.writeln('');
    buffer.writeln('📥 ME DEBEN:');
    for (final owed in budget.owed) {
      if (owed.amount > 0) {
        buffer.writeln('  ${owed.name}: ${formatCurrencyFull(owed.amount)}');
      }
    }

    buffer.writeln('');
    buffer.writeln('💸 GASTOS FIJOS:');
    for (final liability in budget.liabilities) {
      if (liability is Liability && liability.amount > 0) {
        buffer.writeln(
          '  ${liability.name}: ${formatCurrencyFull(liability.amount)}',
        );
      }
    }

    buffer.writeln('');
    buffer.writeln('💳 TARJETAS DE CRÉDITO:');
    for (final card in budget.creditCards) {
      if (card.creditLimit > 0 || card.paymentTotal > 0) {
        buffer.writeln('  ${card.name}:');
        buffer.writeln('    Límite: ${formatCurrencyFull(card.creditLimit)}');
        buffer.writeln('    Saldo: ${formatCurrencyFull(card.balance)}');
        buffer.writeln(
          '    Pago total: ${formatCurrencyFull(card.paymentTotal)}',
        );
        buffer.writeln('    Pago mínimo: ${formatCurrencyFull(card.minimum)}');
      }
    }

    if (budget.microExpenses.isNotEmpty) {
      buffer.writeln('');
      buffer.writeln('🐜 GASTOS HORMIGA:');
      for (final expense in budget.microExpenses) {
        if (expense.amount > 0) {
          final dateStr = DateFormat('dd/MM/yyyy').format(expense.createdAt);
          buffer.writeln(
            '  $dateStr - ${expense.category}: '
            '${formatCurrencyFull(expense.amount)} (${expense.paymentMethod})',
          );
        }
      }
    }

    buffer.writeln('');
    buffer.writeln('📊 RESUMEN:');
    buffer.writeln(
      '  Total activos: ${formatCurrencyFull(budget.totalAssets)}',
    );
    buffer.writeln(
      '  Total gastos: ${formatCurrencyFull(budget.totalLiabilities)}',
    );
    buffer.writeln('  Balance neto: ${formatCurrencyFull(budget.netWorth)}');

    buffer.writeln('');
    buffer.writeln('---');
    buffer.writeln('Exportado desde Finanzas Personales');

    return buffer.toString();
  }

  /// "$ 1.234.567" → 1234567. Formato colombiano: punto de miles, coma decimal.
  static double _parseAmount(String raw) {
    final cleaned = raw
        .trim()
        .replaceAll('\$', '')
        .replaceAll('.', '')
        .replaceAll(',', '.');
    return double.tryParse(cleaned.trim()) ?? 0;
  }

  static String _newId() => DateTime.now().millisecondsSinceEpoch.toString();

  /// Parsea el formato de [toText]. Devuelve null si no encontró nada útil.
  /// [fallbackMonthName] se usa si el texto no trae la cabecera con el mes.
  static MonthlyBudget? fromText(
    String text, {
    required String fallbackMonthName,
  }) {
    try {
      final lines = text.split('\n');
      final assets = <BudgetItem>[];
      final owed = <BudgetItem>[];
      final liabilities = <dynamic>[];
      final creditCards = <CreditCard>[];
      final microExpenses = <MicroExpense>[];

      String? monthName;
      String currentSection = '';

      const sectionsByHeader = {
        'ACTIVOS:': 'assets',
        'ME DEBEN:': 'owed',
        'GASTOS FIJOS:': 'liabilities',
        'TARJETAS DE CRÉDITO:': 'creditCards',
        'GASTOS HORMIGA:': 'microExpenses',
        // Cierra cualquier sección anterior para que las líneas del resumen
        // (Total activos, Total gastos, Balance neto) no se interpreten como
        // datos de la última sección vista.
        'RESUMEN:': '',
      };

      for (final line in lines) {
        final trimmed = line.trim();

        if (trimmed.contains('PRESUPUESTO:')) {
          monthName = trimmed
              .split('PRESUPUESTO:')[1]
              .trim()
              .replaceAll('===', '')
              .trim();
          continue;
        }

        final header = sectionsByHeader.keys
            .where((h) => trimmed.contains(h))
            .firstOrNull;
        if (header != null) {
          currentSection = sectionsByHeader[header]!;
          continue;
        }

        if (trimmed.isEmpty ||
            trimmed.startsWith('---') ||
            trimmed.contains('RESUMEN') ||
            trimmed.contains('Exportado')) {
          continue;
        }

        switch (currentSection) {
          case 'assets':
          case 'owed':
          case 'liabilities':
            if (!trimmed.contains(':')) break;
            final parts = trimmed.split(':');
            final name = parts[0].trim();
            final amount = _parseAmount(parts[1]);
            if (name.isEmpty || amount <= 0) break;
            if (currentSection == 'assets') {
              assets.add(BudgetItem(id: _newId(), name: name, amount: amount));
            } else if (currentSection == 'owed') {
              owed.add(BudgetItem(id: _newId(), name: name, amount: amount));
            } else {
              liabilities.add(
                Liability(id: _newId(), name: name, amount: amount),
              );
            }
            break;

          case 'creditCards':
            if (trimmed.contains(':')) _parseCardLine(trimmed, creditCards);
            break;

          case 'microExpenses':
            if (trimmed.contains('-')) {
              final expense = _parseMicroExpenseLine(trimmed);
              if (expense != null) microExpenses.add(expense);
            }
            break;
        }
      }

      if (assets.isEmpty &&
          owed.isEmpty &&
          liabilities.isEmpty &&
          microExpenses.isEmpty) {
        return null;
      }

      final fixedTotal = liabilities.fold(
        0.0,
        (sum, l) => sum + (l is Liability ? l.amount : 0),
      );
      final microTotal = microExpenses.fold(0.0, (sum, m) => sum + m.amount);
      final totalAssets =
          assets.fold(0.0, (sum, a) => sum + a.amount) +
          owed.fold(0.0, (sum, o) => sum + o.amount);
      final totalLiabilities =
          fixedTotal +
          creditCards.fold(0.0, (sum, c) => sum + c.paymentTotal) +
          microTotal;
      final partialLiabilities =
          fixedTotal +
          creditCards.fold(0.0, (sum, c) => sum + c.minimum) +
          microTotal;

      return MonthlyBudget(
        monthName: monthName ?? fallbackMonthName,
        assets: assets.isNotEmpty ? assets : defaultAssets(),
        owed: owed.isNotEmpty ? owed : defaultOwed(),
        liabilities: liabilities.isNotEmpty
            ? liabilities
            : defaultLiabilities(),
        creditCards: creditCards.isNotEmpty
            ? creditCards
            : defaultCreditCards(),
        microExpenses: microExpenses,
        microExpenseCategories: List.from(kDefaultCategories),
        totalAssets: totalAssets,
        totalLiabilities: totalLiabilities,
        netWorth: totalAssets - totalLiabilities,
        partialNetWorth: totalAssets - partialLiabilities,
        createdAt: DateTime.now().toIso8601String(),
      );
    } catch (e) {
      debugPrint('Error importing budget from text: $e');
      return null;
    }
  }

  /// Formato exportado por [toText]:
  ///   Tarjeta N:
  ///     Límite: $x
  ///     Saldo: $x
  ///     Pago total: $x
  ///     Pago mínimo: $x
  static void _parseCardLine(String trimmed, List<CreditCard> cards) {
    final parts = trimmed.split(':');
    final label = parts[0].trim();
    final valueStr = parts.length > 1 ? parts[1].trim() : '';
    const fieldsByLabel = {
      'límite': 'creditLimit',
      'limite': 'creditLimit',
      'saldo': 'balance',
      'pago total': 'paymentTotal',
      'pago mínimo': 'minimum',
      'pago minimo': 'minimum',
    };
    final field = fieldsByLabel[label.toLowerCase()];
    if (field != null && cards.isNotEmpty) {
      final amount = _parseAmount(valueStr);
      final card = cards.last;
      switch (field) {
        case 'creditLimit':
          card.creditLimit = amount;
          break;
        case 'balance':
          card.balance = amount;
          break;
        case 'paymentTotal':
          card.paymentTotal = amount;
          break;
        case 'minimum':
          card.minimum = amount;
          break;
      }
    } else if (field == null && label.isNotEmpty) {
      // Línea con el nombre de la tarjeta (ej: "Tarjeta N:").
      cards.add(
        CreditCard(
          id: _newId(),
          name: label,
          creditLimit: 0,
          balance: 0,
          minimum: 0,
          paymentTotal: 0,
        ),
      );
    }
  }

  /// Formato: "dd/MM/yyyy - Categoria: $cantidad (método)"
  static MicroExpense? _parseMicroExpenseLine(String trimmed) {
    try {
      final parts = trimmed.split('-');
      if (parts.length < 2) return null;
      final expenseParts = parts[1].trim().split(':');
      if (expenseParts.length < 2) return null;

      final category = expenseParts[0].trim();
      final amountMethodPart = expenseParts[1].trim();
      final amountMatch = RegExp(r'[\d.,]+').firstMatch(amountMethodPart);
      if (amountMatch == null) return null;
      final amount = _parseAmount(amountMatch.group(0)!);

      final methodMatch = RegExp(r'\(([^)]+)\)').firstMatch(amountMethodPart);
      final paymentMethod = methodMatch?.group(1) ?? 'Efectivo';

      if (category.isEmpty || amount <= 0) return null;
      return MicroExpense(
        id: _newId(),
        amount: amount,
        category: category,
        paymentMethod: paymentMethod,
        createdAt: DateTime.now(),
      );
    } catch (e) {
      debugPrint('Error parsing micro expense line: $e');
      return null;
    }
  }
}
