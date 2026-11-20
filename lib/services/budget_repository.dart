import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/monthly_budget.dart';
import 'api_service.dart';

/// Persistencia local de presupuestos en [SharedPreferences]:
///
/// - **Caché** de la última lista de presupuestos (para arrancar sin red).
/// - **Borrador** del formulario actual (para no perder cambios si la app se
///   cierra antes de guardar).
/// - **Cola de operaciones pendientes** (guardar/borrar) que fallaron por red
///   y se reintentan con [syncPending].
///
/// Todas las claves llevan el uid del usuario para que dos cuentas en el
/// mismo dispositivo no compartan datos.
class BudgetRepository {
  BudgetRepository({
    required this.api,
    required String Function() userKey,
    this.onPendingCountChanged,
  }) : _userKey = userKey;

  final ApiService api;
  final String Function() _userKey;

  /// Se llama cada vez que cambia el tamaño de la cola pendiente.
  final void Function(int count)? onPendingCountChanged;

  static const String _budgetsCacheKeyPrefix = 'saved_budgets_cache_v1';
  static const String _pendingOpsCacheKeyPrefix = 'pending_budget_ops_v1';
  static const String _draftCacheKeyPrefix = 'budget_draft_v1';

  String get _budgetsCacheKey => '$_budgetsCacheKeyPrefix:${_userKey()}';
  String get _pendingOpsCacheKey => '$_pendingOpsCacheKeyPrefix:${_userKey()}';
  String get _draftCacheKey => '$_draftCacheKeyPrefix:${_userKey()}';

  // ── Caché de presupuestos ─────────────────────────────────────────────────
  Future<void> writeBudgetsCache(List<MonthlyBudget> budgets) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = budgets.map((b) => b.toJson()).toList();
      await prefs.setString(_budgetsCacheKey, jsonEncode(payload));
    } catch (e) {
      debugPrint('Error writing budgets cache: $e');
    }
  }

  Future<List<MonthlyBudget>> readBudgetsCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_budgetsCacheKey);
      if (raw == null || raw.isEmpty) return [];

      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];

      return decoded
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .map(MonthlyBudget.fromJson)
          .toList();
    } catch (e) {
      debugPrint('Error reading budgets cache: $e');
      return [];
    }
  }

  // ── Borrador del formulario ───────────────────────────────────────────────
  Future<void> writeDraft(MonthlyBudget draft) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_draftCacheKey, jsonEncode(draft.toJson()));
    } catch (e) {
      debugPrint('Error writing draft cache: $e');
    }
  }

  Future<MonthlyBudget?> readDraft() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_draftCacheKey);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return MonthlyBudget.fromJson(Map<String, dynamic>.from(decoded));
    } catch (e) {
      debugPrint('Error reading draft cache: $e');
      return null;
    }
  }

  Future<void> clearDraft() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_draftCacheKey);
    } catch (e) {
      debugPrint('Error clearing draft cache: $e');
    }
  }

  // ── Cola de operaciones pendientes ────────────────────────────────────────
  Future<List<Map<String, dynamic>>> _readPendingOps() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_pendingOpsCacheKey);
      if (raw == null || raw.isEmpty) return [];

      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];

      return decoded
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (e) {
      debugPrint('Error reading pending ops cache: $e');
      return [];
    }
  }

  Future<void> _writePendingOps(List<Map<String, dynamic>> ops) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_pendingOpsCacheKey, jsonEncode(ops));
      onPendingCountChanged?.call(ops.length);
    } catch (e) {
      debugPrint('Error writing pending ops cache: $e');
    }
  }

  Future<int> pendingCount() async => (await _readPendingOps()).length;

  static bool _isPendingSaveFor(Map<String, dynamic> op, String monthKey) {
    if (op['type'] != 'save') return false;
    final rawBudget = op['budget'];
    if (rawBudget is! Map) return false;
    final pendingMonth = (rawBudget['monthName'] ?? '')
        .toString()
        .trim()
        .toLowerCase();
    return pendingMonth == monthKey;
  }

  /// Encola un guardado, reemplazando cualquier guardado pendiente del
  /// mismo mes (solo importa la última versión).
  Future<void> enqueueSave(MonthlyBudget budget) async {
    final ops = await _readPendingOps();
    final monthKey = budget.monthName.trim().toLowerCase();
    ops.removeWhere((op) => _isPendingSaveFor(op, monthKey));
    ops.add({
      'type': 'save',
      'budget': budget.toJson(),
      'createdAt': DateTime.now().toIso8601String(),
    });
    await _writePendingOps(ops);
  }

  /// Encola un borrado y descarta guardados pendientes del mismo presupuesto.
  ///
  /// Los guardados se reconocen por [monthName]: [MonthlyBudget.toJson] no
  /// incluye `monthSlug`, así que el slug no sirve para encontrarlos.
  Future<void> enqueueDelete(
    String monthSlug, {
    required String monthName,
  }) async {
    final ops = await _readPendingOps();
    final monthKey = monthName.trim().toLowerCase();
    ops.removeWhere((op) {
      final type = op['type'];
      if (type == 'delete' && op['monthSlug'] == monthSlug) return true;
      if (_isPendingSaveFor(op, monthKey)) return true;
      if (type != 'save') return false;
      final rawBudget = op['budget'];
      if (rawBudget is! Map) return false;
      return rawBudget['monthSlug'] == monthSlug;
    });
    ops.add({
      'type': 'delete',
      'monthSlug': monthSlug,
      'createdAt': DateTime.now().toIso8601String(),
    });
    await _writePendingOps(ops);
  }

  Future<void> cancelPendingSave(String monthName) async {
    final ops = await _readPendingOps();
    final monthKey = monthName.trim().toLowerCase();
    ops.removeWhere((op) => _isPendingSaveFor(op, monthKey));
    await _writePendingOps(ops);
  }

  /// Envía al backend las operaciones pendientes en orden. Se detiene en el
  /// primer error de red y deja en la cola lo que no se pudo enviar.
  /// Devuelve cuántas operaciones se procesaron.
  Future<int> syncPending() async {
    final ops = await _readPendingOps();
    if (ops.isEmpty) return 0;

    var processed = 0;
    try {
      for (final op in ops) {
        final type = (op['type'] ?? '').toString();
        if (type == 'save') {
          final rawBudget = op['budget'];
          if (rawBudget is Map) {
            await api.saveBudget(
              MonthlyBudget.fromJson(Map<String, dynamic>.from(rawBudget)),
            );
          }
        } else if (type == 'delete') {
          final monthSlug = (op['monthSlug'] ?? '').toString();
          if (monthSlug.isNotEmpty) await api.deleteBudget(monthSlug);
        }
        // Operaciones mal formadas o de tipo desconocido se descartan.
        processed++;
      }
    } catch (e) {
      debugPrint('Pending sync paused: $e');
    } finally {
      final remaining = processed >= ops.length
          ? <Map<String, dynamic>>[]
          : ops.sublist(processed);
      await _writePendingOps(remaining);
    }
    return processed;
  }
}
