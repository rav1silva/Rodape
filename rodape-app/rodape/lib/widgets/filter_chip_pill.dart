import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';

/// Chip de filtro horizontal (ex.: "Só minha lista", "Até 3 km"), com
/// contagem opcional.
///
/// Com [color], o chip ganha a cor de uma lombada: um ponto colorido quando
/// inativo e o fundo inteiro nessa cor quando ativo.
class FilterChipPill extends StatelessWidget {
  const FilterChipPill({
    super.key,
    required this.label,
    this.active = false,
    this.count,
    this.onTap,
    this.color,
  });

  final String label;
  final bool active;
  final int? count;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final destaque = color ?? AppColors.wood800;
    final textoAtivo =
        ThemeData.estimateBrightnessForColor(destaque) == Brightness.dark
            ? AppColors.paper050
            : AppColors.ink900;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? destaque : AppColors.surfaceCard,
          border: Border.all(
            color: active ? destaque : AppColors.borderHairline,
          ),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (color != null && !active) ...[
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 6),
            ],
            Text(
              count == null ? label : '$label ($count)',
              style: AppTextStyles.sans(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: active ? textoAtivo : AppColors.ink700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
