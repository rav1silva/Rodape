import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:rodape/models/exemplar.dart';
import 'package:rodape/models/livro.dart';
import 'package:rodape/models/pedido.dart';

/// Tudo o que a tela "Minha estante" precisa, já montado.
class Estante {
  Estante({
    required this.livros,
    required this.pedidoPorExemplar,
    required this.chegando,
    required this.atualizadoEm,
  });

  /// Livros com pelo menos um exemplar do usuário (em `livro.exemplares`).
  final List<Livro> livros;

  /// Status do pedido em andamento de cada exemplar do usuário (por id).
  final Map<String, PedidoStatus> pedidoPorExemplar;

  /// Pedidos do usuário que já foram enviados até ele.
  final List<Pedido> chegando;

  final DateTime atualizadoEm;

  /// Monta a partir das respostas cruas do Supabase — o mesmo formato que é
  /// guardado no aparelho, então cache e rede passam pelo mesmo caminho.
  factory Estante.fromRaw(Map<String, dynamic> raw) {
    final porLivro = <String, Livro>{};
    for (final m in raw['exemplares'] as List) {
      final map = Map<String, dynamic>.from(m as Map);
      final lv = map['livros'];
      if (lv == null) continue;
      final exemplar = Exemplar.fromMap(map);
      porLivro
          .putIfAbsent(
            exemplar.livroId,
            () => Livro.fromMap(Map<String, dynamic>.from(lv as Map))
              ..exemplares = [],
          )
          .exemplares!
          .add(exemplar);
    }

    final livros = porLivro.values.toList()
      ..sort(
        (a, b) => a.titulo.toLowerCase().compareTo(b.titulo.toLowerCase()),
      );

    final meus = {
      for (final livro in livros)
        for (final e in livro.exemplares!) e.id,
    };

    final pedidoPorExemplar = <String, PedidoStatus>{};
    for (final m in raw['ativos'] as List) {
      final id = m['exemplar_id'] as String;
      if (!meus.contains(id)) continue;
      final status = PedidoStatusX.fromString(m['status'] as String);
      final atual = pedidoPorExemplar[id];
      if (atual == null || status.index > atual.index) {
        pedidoPorExemplar[id] = status;
      }
    }

    final chegando = <Pedido>[];
    for (final m in raw['chegando'] as List) {
      final map = Map<String, dynamic>.from(m as Map);
      final ex = map['exemplares'];
      if (ex == null) continue;
      final exMap = Map<String, dynamic>.from(ex as Map);
      final lv = exMap['livros'];
      if (lv == null) continue;
      final pedido = Pedido.fromMap(map);
      pedido.exemplar = Exemplar.fromMap(exMap);
      // O carimbo da capa lê as mãos de livro.exemplares.
      pedido.livro = Livro.fromMap(Map<String, dynamic>.from(lv as Map))
        ..exemplares = [pedido.exemplar!];
      chegando.add(pedido);
    }

    return Estante(
      livros: livros,
      pedidoPorExemplar: pedidoPorExemplar,
      chegando: chegando,
      atualizadoEm: DateTime.tryParse(raw['atualizado_em'] as String? ?? '') ??
          DateTime.now(),
    );
  }
}

/// Busca as respostas cruas no servidor.
typedef BuscarEstanteRemota = Future<Map<String, dynamic>> Function(
  String userId,
);

/// Assina mudanças no servidor; devolve a função que cancela a assinatura.
typedef AssinarEstante = void Function() Function(
  String userId,
  void Function() aoMudar,
);

/// Onde a estante fica guardada no aparelho.
abstract class CacheEstante {
  Future<Map<String, dynamic>?> ler(String userId);
  Future<void> salvar(String userId, Map<String, dynamic> raw);
  Future<void> apagarTudo();
}

/// Estado da estante compartilhado pelo app inteiro (uma fonte só).
///
/// Estratégia "stale-while-revalidate":
/// - [abrir] mostra na hora o que está em memória ou no aparelho e confere
///   com o servidor em segundo plano;
/// - [atualizar] só vai à rede se o dado estiver velho (mais de [validade])
///   ou marcado como sujo — exceto com `forcar: true` (puxar a lista, voltar
///   de uma ação);
/// - [marcarDesatualizada] é chamado por quem altera pedidos/exemplares e
///   pelo realtime: o próximo [atualizar] vai à rede (e, se a tela estiver
///   aberta, já vai agora);
/// - uma busca por vez: pedidos durante uma busca são somados a ela; se um
///   deles exige dado novo, a busca roda mais uma vez ao terminar;
/// - toda busca tem [limite] de tempo e o Future de [atualizar] NUNCA falha
///   nem fica pendurado — o "puxar para atualizar" sempre para de girar.
class EstanteStore extends ChangeNotifier {
  EstanteStore({
    BuscarEstanteRemota? buscarRemota,
    CacheEstante? cache,
    AssinarEstante? assinar,
    this.validade = const Duration(seconds: 30),
    this.limite = const Duration(seconds: 15),
    this.esperaRealtime = const Duration(milliseconds: 700),
  })  : _buscarRemota = buscarRemota ?? _buscarNoSupabase,
        _cache = cache ?? _CachePrefs(),
        _assinar = assinar ?? _assinarNoSupabase;

  static final EstanteStore i = EstanteStore();

  final BuscarEstanteRemota _buscarRemota;
  final CacheEstante _cache;
  final AssinarEstante _assinar;

  /// Por quanto tempo um dado buscado é considerado fresco.
  final Duration validade;

  /// Tempo máximo de uma busca no servidor.
  final Duration limite;

  /// Agrupa rajadas de eventos do realtime numa busca só.
  final Duration esperaRealtime;

  String? _userId;
  Estante? _estante;
  bool _atualizando = false;
  Object? _erro;

  DateTime? _buscadaEm;
  bool _sujo = true;

  Future<void>? _emAndamento;
  bool _repetir = false;

  /// Muda a cada troca de usuário: respostas de buscas antigas são
  /// descartadas.
  int _geracao = 0;

  void Function()? _cancelarRealtime;
  Timer? _debounce;

  Estante? get estante => _estante;
  bool get atualizando => _atualizando;

  /// Erro da última busca (a tela só o exibe quando não há [estante]).
  Object? get erro => _erro;

  /// Abre a estante do usuário: cache primeiro, servidor em seguida.
  Future<void> abrir(String userId) async {
    _definirUsuario(userId);
    final geracao = _geracao;

    if (_estante == null) {
      final raw = await _lerCache(userId);
      if (raw != null && geracao == _geracao && _estante == null) {
        _estante = raw;
        notifyListeners();
      }
    }

    await atualizar();
  }

  /// Confere com o servidor. Com [forcar] ignora a validade.
  Future<void> atualizar({bool forcar = false}) {
    final uid = _userId;
    if (uid == null) return Future.value();

    final emAndamento = _emAndamento;
    if (emAndamento != null) {
      // Já há uma busca. Se o pedido exige dado mais novo que o dela,
      // agenda mais uma volta ao final; de todo modo, espera a mesma.
      if (forcar || _sujo) _repetir = true;
      return emAndamento;
    }

    final fresca = !_sujo &&
        _buscadaEm != null &&
        DateTime.now().difference(_buscadaEm!) < validade;
    if (!forcar && fresca) return Future.value();

    final concluida = Completer<void>();
    _emAndamento = concluida.future;
    _executar(uid, _geracao, concluida);
    return concluida.future;
  }

  /// Algo mudou no servidor (ação do usuário ou realtime). Se a estante
  /// estiver na tela, atualiza já; senão, na próxima vez que abrir.
  void marcarDesatualizada() {
    _sujo = true;
    if (hasListeners) atualizar();
  }

  /// Apaga tudo (logout).
  Future<void> limpar() async {
    _definirUsuario(null);
    try {
      await _cache.apagarTudo();
    } catch (e) {
      debugPrint('[Estante] não foi possível apagar o cache: $e');
    }
  }

  /// Roda a busca (repetindo enquanto alguém pedir dado mais novo) e
  /// SEMPRE conclui [concluida] — é o Future que a tela espera.
  Future<void> _executar(
    String uid,
    int geracao,
    Completer<void> concluida,
  ) async {
    try {
      _atualizando = true;
      notifyListeners();

      do {
        _repetir = false;
        // Ao começar, o que estava sujo passa a ser buscado agora; se sujar
        // de novo durante a busca, [_repetir] garante outra volta.
        _sujo = false;
        final inicio = DateTime.now();

        try {
          final raw = await _buscarRemota(uid).timeout(limite);
          if (geracao != _geracao) return;

          raw['atualizado_em'] = DateTime.now().toIso8601String();
          _estante = Estante.fromRaw(raw);
          _erro = null;
          _buscadaEm = DateTime.now();
          unawaited(_salvarCache(uid, raw));

          debugPrint(
            '[Estante] atualizada em '
            '${DateTime.now().difference(inicio).inMilliseconds} ms',
          );
        } catch (e, st) {
          if (geracao != _geracao) return;
          _erro = e;
          // Falhou: o dado continua velho, mas não insiste em loop.
          _sujo = true;
          _repetir = false;
          debugPrint('[Estante] falha ao atualizar: $e\n$st');
        }

        notifyListeners();
      } while (_repetir);

      _emAndamento = null;
      _atualizando = false;
      notifyListeners();
    } catch (e, st) {
      // Rede de segurança (ex.: um listener lançou): não deixa a busca
      // marcada como "em andamento" para sempre.
      debugPrint('[Estante] erro inesperado: $e\n$st');
      if (geracao == _geracao) {
        _emAndamento = null;
        _atualizando = false;
      }
    } finally {
      if (!concluida.isCompleted) concluida.complete();
    }
  }

  void _definirUsuario(String? userId) {
    if (userId == _userId) return;

    _geracao++;
    _userId = userId;
    _estante = null;
    _erro = null;
    _atualizando = false;
    _buscadaEm = null;
    _sujo = true;
    _emAndamento = null;
    _repetir = false;

    _debounce?.cancel();
    _cancelarRealtime?.call();
    _cancelarRealtime = null;

    if (userId != null) {
      _cancelarRealtime = _assinar(userId, () {
        _debounce?.cancel();
        _debounce = Timer(esperaRealtime, marcarDesatualizada);
      });
    }

    notifyListeners();
  }

  Future<Estante?> _lerCache(String userId) async {
    try {
      final raw = await _cache.ler(userId);
      return raw == null ? null : Estante.fromRaw(raw);
    } catch (e) {
      debugPrint('[Estante] cache local inválido: $e');
      return null;
    }
  }

  Future<void> _salvarCache(String userId, Map<String, dynamic> raw) async {
    try {
      await _cache.salvar(userId, raw);
    } catch (e) {
      debugPrint('[Estante] não foi possível salvar o cache: $e');
    }
  }

  // ---------- implementações padrão (Supabase + SharedPreferences) ----------

  /// 3 consultas independentes, em paralelo.
  static Future<Map<String, dynamic>> _buscarNoSupabase(String userId) async {
    final db = Supabase.instance.client;

    final r = await Future.wait<List<Map<String, dynamic>>>([
      db.from('exemplares').select('*, livros(*)').eq('dono_id', userId),
      db
          .from('pedidos')
          .select('exemplar_id, status')
          .eq('destinatario_id', userId)
          .inFilter('status', [
        PedidoStatus.pendente.valor,
        PedidoStatus.aceito.valor,
        PedidoStatus.aCaminho.valor,
      ]),
      db
          .from('pedidos')
          .select('*, exemplares(*, livros(*))')
          .eq('solicitante_id', userId)
          .eq('status', PedidoStatus.aCaminho.valor)
          .order('previsao_entrega', ascending: true),
    ]);

    return {'exemplares': r[0], 'ativos': r[1], 'chegando': r[2]};
  }

  /// Pedidos mudando no Supabase (alguém pediu um livro seu, o dono enviou o
  /// que você pediu…) marcam a estante como desatualizada. Requer o
  /// Realtime ligado para a tabela `pedidos`; sem ele, nada acontece.
  static void Function() _assinarNoSupabase(
    String userId,
    void Function() aoMudar,
  ) {
    try {
      final client = Supabase.instance.client;
      var canal = client.channel('estante-$userId');
      for (final coluna in ['destinatario_id', 'solicitante_id']) {
        canal = canal.onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'pedidos',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: coluna,
            value: userId,
          ),
          callback: (_) => aoMudar(),
        );
      }
      canal.subscribe();
      return () => client.removeChannel(canal);
    } catch (e) {
      debugPrint('[Estante] realtime indisponível: $e');
      return () {};
    }
  }
}

class _CachePrefs implements CacheEstante {
  /// Mude a versão se o formato salvo mudar, para ignorar caches antigos.
  static const _prefixo = 'estante_cache_v1_';

  @override
  Future<Map<String, dynamic>?> ler(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    final json = prefs.getString('$_prefixo$userId');
    return json == null ? null : jsonDecode(json) as Map<String, dynamic>;
  }

  @override
  Future<void> salvar(String userId, Map<String, dynamic> raw) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_prefixo$userId', jsonEncode(raw));
  }

  @override
  Future<void> apagarTudo() async {
    final prefs = await SharedPreferences.getInstance();
    for (final k in prefs.getKeys().where((k) => k.startsWith(_prefixo))) {
      await prefs.remove(k);
    }
  }
}
