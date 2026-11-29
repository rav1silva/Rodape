import 'package:flutter/material.dart';

import '../models/assinatura.dart';
import '../screens/assinatura/assinatura_screen.dart';
import '../services/assinatura_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import 'rodape_button.dart';

/// Guarda da rota `/home`: o app só abre com teste ou assinatura em dia.
///
/// - Sem leitura feita para o usuário atual → consulta o gateway.
/// - Ao voltar do segundo plano → reconsulta (o teste/período pode ter
///   acabado com o app aberto).
/// - Sem acesso → mostra a tela 01 · Assinatura no lugar do app.
class AssinaturaGate extends StatefulWidget {
  const AssinaturaGate({super.key, required this.child});

  final Widget child;

  @override
  State<AssinaturaGate> createState() => _AssinaturaGateState();
}

class _AssinaturaGateState extends State<AssinaturaGate>
    with WidgetsBindingObserver {
  bool _carregando = false;
  bool _falhou = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!AssinaturaService.carregadoParaUsuarioAtual) _sincronizar();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _sincronizar(silencioso: true);
  }

  Future<void> _sincronizar({bool silencioso = false}) async {
    if (_carregando) return;
    if (!silencioso) {
      setState(() {
        _carregando = true;
        _falhou = false;
      });
    }
    try {
      await AssinaturaService.sincronizar();
      if (mounted) setState(() => _falhou = false);
    } catch (e) {
      debugPrint('[ASSINATURA] Falha ao consultar: $e');
      if (mounted && !silencioso) setState(() => _falhou = true);
    } finally {
      if (mounted && !silencioso) setState(() => _carregando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_carregando) {
      return const Scaffold(
        backgroundColor: AppColors.paper100,
        body: Center(child: CircularProgressIndicator(color: AppColors.ink700)),
      );
    }

    if (_falhou && !AssinaturaService.carregadoParaUsuarioAtual) {
      return _ErroConsulta(onTentar: _sincronizar);
    }

    return ValueListenableBuilder<Assinatura?>(
      valueListenable: AssinaturaService.notifier,
      builder: (context, assinatura, _) {
        final liberado = assinatura?.acessoLiberado() ?? false;
        return liberado ? widget.child : const AssinaturaScreen();
      },
    );
  }
}

class _ErroConsulta extends StatelessWidget {
  const _ErroConsulta({required this.onTentar});

  final VoidCallback onTentar;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.paper100,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('ASSINATURA', style: AppTextStyles.eyebrow()),
              const SizedBox(height: 8),
              Text(
                'NÃO FOI POSSÍVEL CONFERIR SUA ASSINATURA',
                style: AppTextStyles.display(fontSize: 28),
              ),
              const SizedBox(height: 8),
              Text(
                'Confira a internet e tente de novo.',
                style: AppTextStyles.sans(color: AppColors.ink600),
              ),
              const SizedBox(height: 24),
              RodapeButton(label: 'Tentar de novo', onPressed: onTentar),
            ],
          ),
        ),
      ),
    );
  }
}
