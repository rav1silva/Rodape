/// Modelos do fluxo de assinatura (checkout).
///
/// Os nomes e campos seguem o vocabulário do Mercado Pago (assinaturas =
/// "preapproval", com `auto_recurring.free_trial`), para que a troca do
/// gateway simulado pela API real não mude nada na UI. Ver
/// `lib/services/pagamento/`.
library;

/// Plano oferecido na tela 01 · Assinatura.
class PlanoAssinatura {
  const PlanoAssinatura({
    required this.id,
    required this.nome,
    required this.valor,
    required this.frequenciaMeses,
    this.diasTeste = 30,
  });

  /// Id do plano no Mercado Pago (`preapproval_plan_id`). No mock, qualquer
  /// string estável serve.
  final String id;
  final String nome;

  /// Valor cobrado a cada ciclo, em reais (`auto_recurring.transaction_amount`).
  final double valor;

  /// `auto_recurring.frequency` com `frequency_type = months`.
  final int frequenciaMeses;

  /// `auto_recurring.free_trial.frequency` com `frequency_type = days`.
  final int diasTeste;

  bool get anual => frequenciaMeses == 12;

  double get valorMensalEquivalente => valor / frequenciaMeses;

  static const mensal = PlanoAssinatura(
    id: 'rodape-mensal',
    nome: 'Assinatura mensal',
    valor: 14.90,
    frequenciaMeses: 1,
  );

  static const anualPlano = PlanoAssinatura(
    id: 'rodape-anual',
    nome: 'Assinatura anual',
    valor: 149.00,
    frequenciaMeses: 12,
  );

  static const todos = [mensal, anualPlano];

  static PlanoAssinatura porId(String id) =>
      todos.firstWhere((p) => p.id == id, orElse: () => mensal);
}

enum FormaPagamento {
  pix,
  cartao;

  String get rotulo => switch (this) {
    FormaPagamento.pix => 'Pix Automático',
    FormaPagamento.cartao => 'Cartão de crédito',
  };

  static FormaPagamento? fromNome(String? nome) {
    for (final f in values) {
      if (f.name == nome) return f;
    }
    return null;
  }
}

enum StatusAssinatura {
  /// Pagamento ainda não autorizado (ex.: Pix aguardando o banco).
  pendente,

  /// Período de teste em andamento, forma de pagamento autorizada.
  teste,

  /// Assinatura paga e em dia.
  ativa,

  /// Cobrança recusada / suspensa no gateway.
  pausada,

  /// Cancelada pela pessoa — o acesso segue até [Assinatura.acessoAte].
  cancelada,

  /// Período terminou sem renovação.
  expirada;

  static StatusAssinatura fromNome(String? nome) {
    for (final s in values) {
      if (s.name == nome) return s;
    }
    return pendente;
  }

  /// Converte o `status` de um preapproval do Mercado Pago. O período de
  /// teste não é um status no MP — é `authorized` com a data da primeira
  /// cobrança no futuro, por isso [emTeste] é decidido por quem chama.
  static StatusAssinatura fromMercadoPago(String status, {bool emTeste = false}) {
    return switch (status) {
      'authorized' => emTeste ? teste : ativa,
      'paused' => pausada,
      'cancelled' => cancelada,
      _ => pendente,
    };
  }
}

class Assinatura {
  const Assinatura({
    required this.id,
    required this.plano,
    required this.status,
    required this.forma,
    required this.criadaEm,
    this.fimTeste,
    this.proximaCobranca,
    this.acessoAte,
    this.cartaoFinal,
    this.cartaoBandeira,
  });

  /// Id do preapproval no Mercado Pago.
  final String id;
  final PlanoAssinatura plano;
  final StatusAssinatura status;
  final FormaPagamento forma;
  final DateTime criadaEm;
  final DateTime? fimTeste;
  final DateTime? proximaCobranca;

  /// Até quando o app fica liberado (fim do teste ou do ciclo pago).
  final DateTime? acessoAte;

  final String? cartaoFinal;
  final String? cartaoBandeira;

  /// Regra de acesso ao app: teste ou assinatura em dia, ou cancelada mas
  /// ainda dentro do período já pago/testado.
  bool acessoLiberado([DateTime? agora]) {
    final now = agora ?? DateTime.now();
    final dentroDoPrazo = acessoAte == null || acessoAte!.isAfter(now);

    return switch (status) {
      StatusAssinatura.teste ||
      StatusAssinatura.ativa ||
      StatusAssinatura.cancelada => dentroDoPrazo,
      _ => false,
    };
  }

  bool get emTeste => status == StatusAssinatura.teste;

  Assinatura copyWith({
    StatusAssinatura? status,
    DateTime? proximaCobranca,
    DateTime? acessoAte,
    bool limparProximaCobranca = false,
  }) {
    return Assinatura(
      id: id,
      plano: plano,
      status: status ?? this.status,
      forma: forma,
      criadaEm: criadaEm,
      fimTeste: fimTeste,
      proximaCobranca: limparProximaCobranca
          ? null
          : proximaCobranca ?? this.proximaCobranca,
      acessoAte: acessoAte ?? this.acessoAte,
      cartaoFinal: cartaoFinal,
      cartaoBandeira: cartaoBandeira,
    );
  }

  /// Formato trocado com o backend de assinaturas (e usado pelo mock para
  /// persistir localmente).
  Map<String, dynamic> toMap() => {
    'id': id,
    'plano_id': plano.id,
    'status': status.name,
    'forma': forma.name,
    'criada_em': criadaEm.toIso8601String(),
    'fim_teste': fimTeste?.toIso8601String(),
    'proxima_cobranca': proximaCobranca?.toIso8601String(),
    'acesso_ate': acessoAte?.toIso8601String(),
    'cartao_final': cartaoFinal,
    'cartao_bandeira': cartaoBandeira,
  };

  factory Assinatura.fromMap(Map<String, dynamic> map) {
    DateTime? data(String k) => DateTime.tryParse(map[k]?.toString() ?? '');

    return Assinatura(
      id: map['id'].toString(),
      plano: PlanoAssinatura.porId(map['plano_id']?.toString() ?? ''),
      status: StatusAssinatura.fromNome(map['status']?.toString()),
      forma:
          FormaPagamento.fromNome(map['forma']?.toString()) ??
          FormaPagamento.cartao,
      criadaEm: data('criada_em') ?? DateTime.now(),
      fimTeste: data('fim_teste'),
      proximaCobranca: data('proxima_cobranca'),
      acessoAte: data('acesso_ate'),
      cartaoFinal: map['cartao_final']?.toString(),
      cartaoBandeira: map['cartao_bandeira']?.toString(),
    );
  }
}

/// Dados digitados na tela de cartão. Nunca saem do aparelho: viram um
/// `card_token` do Mercado Pago (ver [PagamentoGateway.tokenizarCartao]).
class DadosCartao {
  const DadosCartao({
    required this.numero,
    required this.nomeImpresso,
    required this.mesValidade,
    required this.anoValidade,
    required this.cvv,
    required this.cpf,
  });

  /// Só dígitos.
  final String numero;
  final String nomeImpresso;
  final int mesValidade;

  /// Quatro dígitos (2029).
  final int anoValidade;
  final String cvv;

  /// Só dígitos — o MP exige a identificação do titular no Brasil.
  final String cpf;

  String get final4 => numero.substring(numero.length - 4);
}

/// Token devolvido pela tokenização (`POST /v1/card_tokens`).
class TokenCartao {
  const TokenCartao({
    required this.id,
    required this.paymentMethodId,
    required this.final4,
  });

  final String id;

  /// `visa`, `master`, `elo`...
  final String paymentMethodId;
  final String final4;
}

/// Autorização de Pix Automático gerada para a assinatura.
class AutorizacaoPix {
  const AutorizacaoPix({
    required this.assinaturaId,
    required this.copiaECola,
    required this.expiraEm,
    this.qrCodeBase64,
  });

  final String assinaturaId;

  /// `point_of_interaction.transaction_data.qr_code`.
  final String copiaECola;

  /// `point_of_interaction.transaction_data.qr_code_base64` (PNG). O mock não
  /// gera imagem — a tela mostra o espaço reservado do layout.
  final String? qrCodeBase64;

  final DateTime expiraEm;
}

/// Falha de pagamento com mensagem já pronta para a tela.
class PagamentoException implements Exception {
  const PagamentoException(this.mensagem, {this.codigo});

  final String mensagem;

  /// `status_detail` do Mercado Pago, quando houver (ex.: `cc_rejected_other_reason`).
  final String? codigo;

  @override
  String toString() => mensagem;
}
