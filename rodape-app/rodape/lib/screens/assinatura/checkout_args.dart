import '../../models/assinatura.dart';

/// Rotas do fluxo de assinatura (registradas em `main.dart`).
class CheckoutRoutes {
  CheckoutRoutes._();

  static const assinatura = '/assinatura';
  static const pagamento = '/assinatura/pagamento';
  static const pix = '/assinatura/pix';
  static const cartao = '/assinatura/cartao';
  static const confirmada = '/assinatura/confirmada';
  static const minha = '/assinatura/minha';
}

/// Plano escolhido na tela 01, levado até o checkout.
class CheckoutArgs {
  const CheckoutArgs({required this.plano});

  final PlanoAssinatura plano;
}

/// Texto "R$ 14,90/mês" / "R$ 149,00/ano" de um plano.
String sufixoCiclo(PlanoAssinatura plano) => plano.anual ? 'ano' : 'mês';
