import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/assinatura.dart';
import 'pagamento/pagamento_gateway.dart';

/// Estado da assinatura da pessoa logada e regra de acesso ao app.
///
/// As telas falam só com este serviço; quem atende é o
/// [PagamentoGateway.instancia] (simulado ou Mercado Pago, conforme o
/// `.env`).
class AssinaturaService {
  AssinaturaService._();

  /// Assinatura atual. O `AssinaturaGate` da rota `/home` escuta este
  /// notifier para liberar ou bloquear o app.
  static final ValueNotifier<Assinatura?> notifier = ValueNotifier(null);

  static Assinatura? get atual => notifier.value;

  static PagamentoGateway get _gateway => PagamentoGateway.instancia;

  static String? get _usuarioId =>
      Supabase.instance.client.auth.currentUser?.id;

  static String get _email =>
      Supabase.instance.client.auth.currentUser?.email ?? '';

  static String? _usuarioCarregado;
  static bool _testeUtilizado = false;

  /// App liberado: teste ou assinatura em dia (inclui cancelada dentro do
  /// período já pago).
  static bool get acessoLiberado => atual?.acessoLiberado() ?? false;

  /// Se a pessoa ainda tem direito ao mês grátis.
  static bool get testeDisponivel => !_testeUtilizado;

  /// Já há leitura feita para quem está logado agora.
  static bool get carregadoParaUsuarioAtual =>
      _usuarioId != null && _usuarioCarregado == _usuarioId;

  static String _exigirUsuario() {
    final id = _usuarioId;
    if (id == null) {
      throw const PagamentoException('Entre na sua conta para assinar.');
    }
    return id;
  }

  /// Reconsulta o gateway. Em falha de rede mantém o último estado
  /// conhecido e repassa o erro.
  static Future<Assinatura?> sincronizar() async {
    final uid = _exigirUsuario();

    final assinatura = await _gateway.obterAssinatura(uid);
    _testeUtilizado = await _gateway.testeJaUtilizado(uid);
    _usuarioCarregado = uid;
    notifier.value = assinatura;
    return assinatura;
  }

  static Future<Assinatura> assinarComCartao({
    required PlanoAssinatura plano,
    required DadosCartao dados,
  }) async {
    final uid = _exigirUsuario();
    final token = await _gateway.tokenizarCartao(dados);
    final assinatura = await _gateway.assinarComCartao(
      usuarioId: uid,
      email: _email,
      plano: plano,
      token: token,
      comTeste: testeDisponivel,
    );
    _aplicar(assinatura);
    return assinatura;
  }

  static Future<AutorizacaoPix> iniciarPix(PlanoAssinatura plano) async {
    final uid = _exigirUsuario();
    return _gateway.iniciarPixAutomatico(
      usuarioId: uid,
      email: _email,
      plano: plano,
      comTeste: testeDisponivel,
    );
  }

  /// "Já autorizei no banco": confirma o Pix e atualiza o acesso.
  static Future<Assinatura?> confirmarPix(String assinaturaId) async {
    final uid = _exigirUsuario();
    final assinatura = await _gateway.confirmarPix(
      usuarioId: uid,
      assinaturaId: assinaturaId,
    );
    if (assinatura != null) {
      _aplicar(assinatura);
    }
    return assinatura;
  }

  static Future<Assinatura?> cancelar() async {
    final uid = _exigirUsuario();
    final assinatura = atual;
    if (assinatura == null) return null;

    final resultado = await _gateway.cancelar(
      usuarioId: uid,
      assinaturaId: assinatura.id,
    );
    notifier.value = resultado;
    return resultado;
  }

  /// Esquece o estado (logout).
  static void limpar() {
    _usuarioCarregado = null;
    _testeUtilizado = false;
    notifier.value = null;
  }

  static void _aplicar(Assinatura assinatura) {
    if (assinatura.status == StatusAssinatura.teste) _testeUtilizado = true;
    notifier.value = assinatura;
  }
}
