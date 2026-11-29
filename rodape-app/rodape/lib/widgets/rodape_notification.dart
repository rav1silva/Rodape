import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

enum RodapeNotificationType { sucesso, erro, aviso, informacao }

class RodapeNotification {
  RodapeNotification._();

  static OverlayEntry? _entry;
  static Timer? _timer;

  static void show(
    BuildContext context,
    String mensagem, {
    RodapeNotificationType tipo = RodapeNotificationType.sucesso,
    Duration duracao = const Duration(seconds: 3),
  }) {
    _timer?.cancel();

    if (_entry != null) {
      _entry!.remove();
      _entry = null;
    }

    final overlay = Overlay.of(context, rootOverlay: true);

    IconData icone;

    switch (tipo) {
      case RodapeNotificationType.sucesso:
        icone = Icons.check_circle_outline;
        break;
      case RodapeNotificationType.erro:
        icone = Icons.error_outline;
        break;
      case RodapeNotificationType.aviso:
        icone = Icons.warning_amber_rounded;
        break;
      case RodapeNotificationType.informacao:
        icone = Icons.info_outline;
        break;
    }

    _entry = OverlayEntry(
      builder: (overlayContext) {
        final topo = MediaQuery.of(overlayContext).padding.top;

        return Positioned(
          top: topo,
          left: 0,
          right: 0,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: -35, end: 0),
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOutCubic,
                builder: (context, deslocamento, child) {
                  return Transform.translate(
                    offset: Offset(0, deslocamento),
                    child: child,
                  );
                },
                child: Material(
                  color: AppColors.spineTeal,
                  elevation: 8,
                  shadowColor: Colors.black26,
                  borderRadius: BorderRadius.circular(16),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: dismiss,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 15,
                      ),
                      child: Row(
                        children: [
                          Icon(icone, color: AppColors.paper050, size: 25),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              mensagem,
                              style: const TextStyle(
                                color: AppColors.paper050,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          const Icon(
                            Icons.close,
                            color: AppColors.paper200,
                            size: 19,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );

    overlay.insert(_entry!);

    _timer = Timer(duracao, dismiss);
  }

  static void dismiss() {
    _timer?.cancel();
    _timer = null;

    _entry?.remove();
    _entry = null;
  }
}
