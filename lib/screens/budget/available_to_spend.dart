import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';

/// Franja bajo el balance neto: cuánto se aparta como ahorro y cuánto queda
/// para gastar sin tocarlo. Con ingresos fijos definidos, el ahorro es un
/// porcentaje del ingreso y lo libre sale de ese ingreso; sin ellos, se usan
/// las metas contra el balance neto. Solo aparece si hay algo que mostrar.
class AvailableToSpendStrip extends StatelessWidget {
  final AppState state;
  const AvailableToSpendStrip({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final hasPlan = state.hasIncomePlan;
    final saved = hasPlan ? state.savingsTarget : state.totalSavings;
    if (!hasPlan && saved <= 0) return const SizedBox.shrink();
    final available = hasPlan ? state.freeToSpend : state.availableToSpend;
    final availableColor = available >= 0 ? kSuccess : kDanger;

    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: kSaving.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kSaving.withValues(alpha: 0.22)),
      ),
      child: Row(
        children: [
          const PhosphorIcon(
            PhosphorIconsLight.piggyBank,
            color: kSaving,
            size: 18,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  hasPlan
                      ? 'Ahorro (${state.savingsPercent.round()} %)'
                      : 'Ahorro apartado',
                  style: const TextStyle(color: kTextSoft, fontSize: 10.5),
                ),
                const SizedBox(height: 2),
                Text(
                  formatCurrency(saved),
                  style: const TextStyle(
                    color: kSaving,
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                hasPlan ? 'Libre para gastar' : 'Disponible para gastar',
                style: const TextStyle(color: kTextSoft, fontSize: 10.5),
              ),
              const SizedBox(height: 2),
              Text(
                formatCurrencyFull(available),
                style: TextStyle(
                  color: availableColor,
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
