import 'package:flutter/material.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';

/// Control del porcentaje de ahorro sobre los ingresos fijos. Muestra cuánto
/// dinero representa, avisa si los gastos fijos no dejan espacio para ese
/// porcentaje y cuánto del ahorro ya está repartido en metas.
class SavingsPlan extends StatelessWidget {
  final AppState state;
  const SavingsPlan({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final percent = state.savingsPercent;
    final target = state.savingsTarget;
    final assigned = state.totalSavings;

    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Porcentaje de tus ingresos',
                  style: TextStyle(color: kTextSoft, fontSize: 12),
                ),
              ),
              Text(
                '${percent.round()} %',
                style: const TextStyle(
                  color: kSaving,
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                ),
              ),
            ],
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: kSaving,
              inactiveTrackColor: kLine,
              thumbColor: kSaving,
              overlayColor: kSaving.withValues(alpha: 0.12),
              trackHeight: 3,
            ),
            child: Slider(
              value: percent.clamp(0, 100).toDouble(),
              min: 0,
              max: 100,
              divisions: 100,
              onChanged: state.setSavingsPercent,
            ),
          ),
          if (!state.hasIncomePlan)
            const Text(
              'Agrega tus ingresos fijos para saber cuánto apartar.',
              style: TextStyle(color: kTextSoft, fontSize: 12),
            )
          else ...[
            Text(
              'Apartas ${formatCurrencyFull(target)} de '
              '${formatCurrencyFull(state.totalIncome)}',
              style: const TextStyle(color: kTextMain, fontSize: 12.5),
            ),
            if (state.savingsExceedsCapacity)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Con tus gastos fijos solo puedes ahorrar hasta el '
                  '${state.maxSavingsPercent.floor()} %.',
                  style: const TextStyle(
                    color: kDanger,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            if (state.savings.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Repartido en metas: ${formatCurrencyFull(assigned)} de '
                  '${formatCurrencyFull(target)}',
                  style: TextStyle(
                    color: assigned > target + 0.009 ? kDanger : kTextSoft,
                    fontSize: 12,
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
