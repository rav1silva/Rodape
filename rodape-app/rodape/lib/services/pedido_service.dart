import 'package:rodape/models/exemplar.dart';
import 'package:rodape/models/livro.dart';
import 'package:rodape/models/pedido.dart';
import 'package:rodape/models/profile.dart';
import 'package:rodape/services/estante_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

class PedidoService {
  static final _db = Supabase.instance.client;

  static Future<Pedido?> obterPedido(Exemplar exemplar, Profile user) async {
    if (user.id == null) return null;

    final result = await _db
        .from("pedidos")
        .select()
        .eq("exemplar_id", exemplar.id)
        .eq("solicitante_id", user.id!);

    final first = result.firstOrNull;
    return first != null ? Pedido.fromMap(first) : null;
  }

  /// Totais do perfil, calculados a partir dos pedidos.
  static Future<({int entregues, int recebidos})> contarTrocas(
    Profile user,
  ) async {
    if (user.id == null) return (entregues: 0, recebidos: 0);

    final enviados = await _db
        .from("pedidos")
        .select("id")
        .eq("destinatario_id", user.id!)
        .inFilter("status", [
          PedidoStatus.aCaminho.valor,
          PedidoStatus.entregue.valor,
        ]);

    final recebidos = await _db
        .from("pedidos")
        .select("id")
        .eq("solicitante_id", user.id!)
        .eq("status", PedidoStatus.entregue.valor);

    return (entregues: enviados.length, recebidos: recebidos.length);
  }

  static Future<List<Pedido>> obterHistoricoPedidos(Profile user) async {
    if (user.id == null) return [];

    final result = await _db
        .from("pedidos")
        .select()
        .or("destinatario_id.eq.${user.id},solicitante_id.eq.${user.id}")
        .order("created_at", ascending: false)
        .limit(3);

    return result.map(Pedido.fromMap).toList();
  }

  // ---------- fluxo de entregas ----------

  /// Pedidos que o usuário fez, já com exemplar e livro.

  /// Pedidos que o usuário fez, já com exemplar, livro e pagamento.
  static Future<List<Pedido>> meusPedidos(Profile user) async {
    if (user.id == null) return [];

    final result = await _db
        .from("pedidos")
        .select("*, exemplares(*, livros(*))")
        .eq("solicitante_id", user.id!)
        .order("created_at", ascending: false);

    final pedidos = result.map((m) {
      final p = Pedido.fromMap(m);
      final ex = m["exemplares"] as Map<String, dynamic>?;

      if (ex != null) {
        p.exemplar = Exemplar.fromMap(ex);

        final lv = ex["livros"] as Map<String, dynamic>?;
        if (lv != null) {
          p.livro = Livro.fromMap(lv);
        }
      }

      return p;
    }).toList();

    if (pedidos.isEmpty) return pedidos;

    final pedidoIds = pedidos.map((p) => p.id).toList();

    final pagamentos = await _db
        .from("pagamentos")
        .select("pedido_id, status")
        .inFilter("pedido_id", pedidoIds);

    final statusPorPedido = <String, String>{};

    for (final pagamento in pagamentos) {
      final pedidoId = pagamento["pedido_id"] as String;
      final status = pagamento["status"] as String;

      // Pagamento aprovado tem prioridade sobre tentativas pendentes.
      if (status == "aprovado" || !statusPorPedido.containsKey(pedidoId)) {
        statusPorPedido[pedidoId] = status;
      }
    }

    for (final pedido in pedidos) {
      pedido.statusPagamento = statusPorPedido[pedido.id];
    }

    return pedidos;
  }

  /// Cria o pedido e reserva os créditos.
  static Future<String> criar(
    Exemplar exemplar,
    Profile user,
    String modalidadeEntrega,
  ) async {
    final id = await _db.rpc(
      "criar_pedido",
      params: {
        "p_exemplar": exemplar.id,
        "p_solicitante": user.id,
        "p_modalidade_entrega": modalidadeEntrega,
      },
    );

    EstanteStore.i.marcarDesatualizada();
    return id as String;
  }

  /// Solicita ou reutiliza o checkout de um pedido existente.
  static Future<void> iniciarPagamento(String pedidoId) async {
    final resposta = await _db.functions.invoke(
      "criar-pagamento",
      body: {"pedido_id": pedidoId},
    );

    if (resposta.status < 200 || resposta.status >= 300) {
      throw Exception("Não foi possível iniciar o pagamento do frete.");
    }

    final dados = resposta.data;

    if (dados is! Map) {
      throw Exception("Resposta inválida ao iniciar o pagamento.");
    }

    final checkoutUrl = dados["checkout_url"];

    if (checkoutUrl is! String || checkoutUrl.isEmpty) {
      throw Exception(
        dados["erro"]?.toString() ??
            "O Mercado Pago não retornou o endereço do checkout.",
      );
    }

    final uri = Uri.tryParse(checkoutUrl);

    if (uri == null ||
        uri.scheme != "https" ||
        !(uri.host == "mercadopago.com" ||
            uri.host.endsWith(".mercadopago.com") ||
            uri.host == "mercadopago.com.br" ||
            uri.host.endsWith(".mercadopago.com.br"))) {
      throw Exception("O endereço de checkout retornado é inválido.");
    }

    final abriu = await launchUrl(uri, mode: LaunchMode.externalApplication);

    if (!abriu) {
      throw Exception("Não foi possível abrir o checkout no navegador.");
    }
  }

  /// Cancela o pedido através da Edge Function.
  /// O checkout remoto é cancelado antes da devolução dos créditos.
  static Future<void> cancelar(Pedido pedido, Profile user) async {
    if (user.id == null) {
      throw Exception("Usuário não autenticado.");
    }

    final resposta = await _db.functions.invoke(
      "cancelar-pedido",
      body: {"pedido_id": pedido.id},
    );

    if (resposta.status < 200 || resposta.status >= 300) {
      throw Exception("Não foi possível cancelar o pedido.");
    }

    EstanteStore.i.marcarDesatualizada();
  }

  /// Avança o status: aceito, a_caminho ou entregue.
  static Future<void> avancar(
    Pedido pedido,
    Profile user,
    PedidoStatus novo,
  ) async {
    await _db.rpc(
      "avancar_pedido",
      params: {
        "p_pedido": pedido.id,
        "p_usuario": user.id,
        "p_novo": novo.valor,
      },
    );

    EstanteStore.i.marcarDesatualizada();
  }

  static Future<List<Pedido>> pedidosRecebidos(Profile user) async {
    if (user.id == null) return [];

    final resultado = await _db
        .from("pedidos")
        .select('''
          *,
          exemplares(
            *,
            livros(*)
          ),
          solicitante:profiles!pedidos_solicitante_id_fkey(*)
        ''')
        .eq("destinatario_id", user.id!)
        .order("created_at", ascending: false);

    return resultado.map((m) {
      final pedido = Pedido.fromMap(m);

      final ex = m["exemplares"] as Map<String, dynamic>?;

      if (ex != null) {
        pedido.exemplar = Exemplar.fromMap(ex);

        final lv = ex["livros"] as Map<String, dynamic>?;
        if (lv != null) {
          pedido.livro = Livro.fromMap(lv);
        }
      }

      final solicitanteMap = m["solicitante"] as Map<String, dynamic>?;

      if (solicitanteMap != null) {
        pedido.solicitante = Profile.fromMap(solicitanteMap);
      }

      return pedido;
    }).toList();
  }
}
