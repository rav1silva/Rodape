
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

import 'package:rodape/models/exemplar_status.dart';
import 'package:rodape/models/livro.dart';
import 'package:rodape/models/exemplar.dart';
import 'package:rodape/models/pedido.dart';
import 'package:rodape/services/auth_service.dart';
import 'package:rodape/services/estante_service.dart';
import 'package:rodape/services/net_service.dart';

import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../widgets/book_cover.dart';
import '../widgets/filter_chip_pill.dart';
import '../widgets/rodape_button.dart';
import '../widgets/rodape_header.dart';

import 'isbn_scanner_screen.dart';
import 'pedidos_recebidos_screen.dart';
import 'exemplar_details_screen.dart';
import 'meus_pedidos_screen.dart';

/// Cor de cada filtro/estado na estante, seguindo a ordem das lombadas do
/// logo: laranja, mostarda, oliva, petróleo e vinho ("Todos", por último).
Color _corDoStatus(ExemplarStatus status) => switch (status) {
      ExemplarStatus.disponivel => AppColors.spineOrange,
      ExemplarStatus.reservado => AppColors.spineMustard,
      ExemplarStatus.caminho => AppColors.spineOlive,
      ExemplarStatus.entregue => AppColors.spineTeal,
    };

const _corTodos = AppColors.spineWine;

Color _textoSobre(Color fundo) =>
    ThemeData.estimateBrightnessForColor(fundo) == Brightness.dark
        ? AppColors.paper050
        : AppColors.ink900;

String _formatarData(DateTime data) {
  final dia = data.day.toString().padLeft(2, '0');
  final mes = data.month.toString().padLeft(2, '0');
  return '$dia/$mes';
}

class ShelfScreen extends StatefulWidget {
  const ShelfScreen({super.key});

  @override
  State<ShelfScreen> createState() => ShelfScreenState();
}

class ShelfScreenState extends State<ShelfScreen> {
  /// Fonte única da estante: cache, atualização e realtime ficam lá.
  final EstanteStore _store = EstanteStore.i;

  /// O que está na tela (cache ou versão nova). `null` só antes do 1º dado.
  Estante? get _estante => _store.estante;

  /// Há uma busca no Supabase em andamento.
  bool get _atualizando => _store.atualizando;

  /// Erro da última busca (só é exibido se não houver cache).
  Object? get _erro => _store.erro;

  /// Status do pedido em andamento de cada exemplar da estante (por id).
  Map<String, PedidoStatus> get _pedidoPorExemplar =>
      _estante?.pedidoPorExemplar ?? const {};

  /// Pedidos que o usuário fez e que já foram enviados até ele.
  List<Pedido> get _chegando => _estante?.chegando ?? const [];

  /// `null` = "Todos".
  ExemplarStatus? _filtro;

  /// Status exibido na estante, do ponto de vista do dono: quem já enviou o
  /// livro o vê como entregue; quem ainda tem pedido para atender, reservado.
  ExemplarStatus _statusNaEstante(Exemplar exemplar) {
    final pedido = _pedidoPorExemplar[exemplar.id];
    if (pedido == PedidoStatus.aCaminho) return ExemplarStatus.entregue;
    if (pedido == PedidoStatus.pendente || pedido == PedidoStatus.aceito) {
      return ExemplarStatus.reservado;
    }
    if (exemplar.status == ExemplarStatus.caminho) {
      return ExemplarStatus.entregue;
    }
    return exemplar.status;
  }

  Future<void> _abrirScanner() async {
    if (defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.windows) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'O escaneamento precisa ser testado em um dispositivo com câmera compatível.',
          ),
        ),
      );
      return;
    }

    final resultado = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => const IsbnScannerScreen(),
      ),
    );

    if (resultado == true && mounted) _recarregar();
  }

  String? get _userId => AuthService.loggedUser?.id;

  /// Último erro já avisado por SnackBar (para não repetir o aviso).
  Object? _erroAvisado;

  @override
  void initState() {
    super.initState();
    // Primeiro abre (pode notificar de forma síncrona), depois escuta: o
    // build já lê o estado direto do store.
    _abrir();
    _store.addListener(_aoMudarStore);
  }

  @override
  void dispose() {
    _store.removeListener(_aoMudarStore);
    super.dispose();
  }

  /// Hot reload não chama initState de novo: reabre também nesse caso.
  @override
  void reassemble() {
    super.reassemble();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _abrir();
    });
  }

  /// Cache na hora + conferência com o servidor em segundo plano.
  void _abrir() {
    final uid = _userId;
    if (uid == null) {
      debugPrint('[Estante] sem usuário logado');
      return;
    }
    _store.abrir(uid);
  }

  void _aoMudarStore() {
    if (!mounted) return;
    setState(() {});

    // Falhou mas há cache na tela: avisa uma vez, sem tirar a estante.
    final erro = _store.erro;
    if (erro != null &&
        !identical(erro, _erroAvisado) &&
        _store.estante != null &&
        !_store.atualizando &&
        Net.i.online) {
      _erroAvisado = erro;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Não foi possível atualizar a estante. Mostrando a última versão.',
          ),
        ),
      );
    }
  }

  /// Puxar a lista / "Tentar de novo": sempre vai ao servidor. O Future
  /// sempre termina (há limite de tempo no store).
  Future<void> _forcarAtualizacao() => _store.atualizar(forcar: true);

  /// Ao voltar de uma ação (responder, enviar, editar, escanear).
  void _recarregar() => _store.atualizar(forcar: true);

  /// Chamado pelo RootShell ao voltar para a aba: só vai ao servidor se o
  /// dado estiver velho ou marcado como desatualizado.
  void atualizarAoRetornar() {
    if (_store.estante == null) {
      _abrir();
    } else {
      _store.atualizar();
    }
  }

  Widget _botaoEscanear() {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 16,
        vertical: 12,
      ),
      decoration: const BoxDecoration(
        color: AppColors.surfaceCard,
        border: Border(
          top: BorderSide(color: AppColors.borderHairline),
        ),
      ),
      child: RodapeButton(
        label: 'Escanear livro',
        icon: Icons.qr_code_scanner,
        onPressed: _abrirScanner,
      ),
    );
  }

  Future<void> _abrirPedidosRecebidos() async {
    if (AuthService.loggedUser == null) return;

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const PedidosRecebidosScreen(),
      ),
    );

    // Aceitar/enviar lá muda o status dos exemplares aqui.
    if (mounted) _recarregar();
  }

  Future<void> _abrirMeusPedidos() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const MeusPedidosScreen(),
      ),
    );

    if (mounted) _recarregar();
  }

  Future<void> _abrirDetalhes(
    Livro livro,
    Exemplar exemplar,
  ) async {
    final atualizado = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ExemplarDetailsScreen(
          book: livro,
          exemplar: exemplar,
        ),
      ),
    );

    if (atualizado == true && mounted) _recarregar();
  }

  /// Monta a lista única da estante: exemplares do usuário e livros vindo até
  /// ele, agrupados na mesma ordem dos filtros.
  List<_ShelfItem> _montarItens(List<Livro> livros) {
    final meus = [
      for (final livro in livros)
        for (final exemplar in livro.exemplares ?? <Exemplar>[])
          _ShelfItem(
            book: livro,
            exemplar: exemplar,
            status: _statusNaEstante(exemplar),
            pedidoDono: _pedidoPorExemplar[exemplar.id],
          ),
    ];

    final chegando = [
      for (final pedido in _chegando)
        _ShelfItem(
          book: pedido.livro!,
          exemplar: pedido.exemplar,
          status: ExemplarStatus.caminho,
          chegando: pedido,
        ),
    ];

    return [
      for (final status in ExemplarStatus.values)
        ...[...meus, ...chegando].where((item) => item.status == status),
    ];
  }

  String _mensagemVazia() => switch (_filtro) {
        ExemplarStatus.disponivel => 'Nenhum exemplar disponível.',
        ExemplarStatus.reservado => 'Nenhum exemplar reservado.',
        ExemplarStatus.caminho => 'Nenhum livro vindo até você agora.',
        ExemplarStatus.entregue => 'Você ainda não entregou nenhum exemplar.',
        null => 'Sua estante está vazia.',
      };

  /// Ação do rodapé do card, no mesmo lugar do "Resgatar com crédito" de
  /// Perto e Desejos. Só aparece quando há algo a fazer. Rótulos curtos para
  /// caber em meia largura.
  Widget? _acao(_ShelfItem item) {
    if (item.chegando != null) {
      return RodapeButton(
        label: 'Acompanhar',
        size: RodapeButtonSize.sm,
        variant: RodapeButtonVariant.quiet,
        onPressed: _abrirMeusPedidos,
      );
    }

    if (item.pedidoDono == PedidoStatus.pendente ||
        item.pedidoDono == PedidoStatus.aceito) {
      return RodapeButton(
        label: item.pedidoDono == PedidoStatus.pendente
            ? 'Responder'
            : 'Enviar',
        size: RodapeButtonSize.sm,
        variant: RodapeButtonVariant.accent,
        onPressed: _abrirPedidosRecebidos,
      );
    }

    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.paper100,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Expanded(
              child: Builder(
                builder: (ctx) {
                  final estante = _estante;

                  if (estante == null) {
                    if (_userId == null) {
                      return Center(
                        child: Text(
                          'Entre na sua conta para ver sua estante.',
                          style: AppTextStyles.sans(
                            fontSize: 14,
                            color: AppColors.ink700,
                          ),
                        ),
                      );
                    }

                    // Sem dado e nada em andamento (ex.: o usuário ainda não
                    // estava carregado no initState): abre em vez de girar
                    // para sempre.
                    if (!_atualizando && _erro == null) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted && !_atualizando && _estante == null) {
                          _abrir();
                        }
                      });
                    }

                    // Sem cache nenhum: aí sim espera a rede.
                    if (_atualizando || _erro == null) {
                      return const Center(
                        child: CircularProgressIndicator(),
                      );
                    }

                    return Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Não foi possível carregar sua estante.',
                            style: AppTextStyles.sans(
                              fontSize: 14,
                              color: AppColors.ink700,
                            ),
                          ),
                          const SizedBox(height: 12),
                          RodapeButton(
                            label: 'Tentar de novo',
                            size: RodapeButtonSize.sm,
                            variant: RodapeButtonVariant.quiet,
                            block: false,
                            onPressed: _forcarAtualizacao,
                          ),
                        ],
                      ),
                    );
                  }

                  final data = estante.livros;

                  if (data.isEmpty && _chegando.isEmpty) {
                    return RefreshIndicator(
                      onRefresh: _forcarAtualizacao,
                      child: const SingleChildScrollView(
                        physics: AlwaysScrollableScrollPhysics(),
                        child: _EmptyShelf(),
                      ),
                    );
                  }

                  final itens = _montarItens(data);

                  final exemplares =
                      itens.where((item) => item.chegando == null).length;

                  // Só conta o que ainda depende do dono: aceitar ou enviar.
                  // Depois de "Marcar como enviado" o exemplar sai do aviso.
                  final pedidos = _pedidoPorExemplar.values
                      .where(
                        (s) =>
                            s == PedidoStatus.pendente ||
                            s == PedidoStatus.aceito,
                      )
                      .length;

                  final itensFiltrados = _filtro == null
                      ? itens
                      : itens.where((item) => item.status == _filtro).toList();

                  return Column(
                    children: [
                      RodapeHeader(
                        title: 'Minha estante',
                        eyebrow: '$exemplares exemplares · $pedidos pedidos',
                      ),
                      // Conferindo com o servidor enquanto o cache já está
                      // na tela: só um fio, sem bloquear nada.
                      SizedBox(
                        height: 2,
                        child: _atualizando
                            ? const LinearProgressIndicator(
                                minHeight: 2,
                                color: AppColors.spineOrange,
                                backgroundColor: Colors.transparent,
                              )
                            : null,
                      ),
                      if (pedidos > 0)
                        _FaixaPedidos(
                          pedidos: pedidos,
                          onTap: _abrirPedidosRecebidos,
                        ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                        child: SizedBox(
                          height: 30,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            children: [
                              for (final status in ExemplarStatus.values) ...[
                                FilterChipPill(
                                  label: status.label,
                                  color: _corDoStatus(status),
                                  count: itens
                                      .where((item) => item.status == status)
                                      .length,
                                  active: _filtro == status,
                                  onTap: () {
                                    setState(() => _filtro = status);
                                  },
                                ),
                                const SizedBox(width: 6),
                              ],
                              FilterChipPill(
                                label: 'Todos',
                                color: _corTodos,
                                count: itens.length,
                                active: _filtro == null,
                                onTap: () {
                                  setState(() => _filtro = null);
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                      const Divider(
                        height: 1,
                        color: AppColors.borderHairline,
                      ),
                      Expanded(
                        child: RefreshIndicator(
                          onRefresh: _forcarAtualizacao,
                          child: itensFiltrados.isEmpty
                            ? ListView(
                                physics:
                                    const AlwaysScrollableScrollPhysics(),
                                children: [
                                  const SizedBox(height: 80),
                                  Center(
                                    child: Text(
                                      _mensagemVazia(),
                                      style: AppTextStyles.sans(
                                        fontSize: 14,
                                        color: AppColors.ink700,
                                      ),
                                    ),
                                  ),
                                ],
                              )
                            : GridView.builder(
                                physics:
                                    const AlwaysScrollableScrollPhysics(),
                                padding:
                                    const EdgeInsets.fromLTRB(16, 14, 16, 24),
                                // 2 por linha no celular (mais em telas
                                // largas). Altura fixa: a capa é quem
                                // encolhe se o texto precisar de espaço.
                                gridDelegate:
                                    SliverGridDelegateWithMaxCrossAxisExtent(
                                  maxCrossAxisExtent: 220,
                                  mainAxisSpacing: 14,
                                  crossAxisSpacing: 12,
                                  mainAxisExtent: itensFiltrados.any(
                                    (item) => _acao(item) != null,
                                  )
                                      ? 330
                                      : 288,
                                ),
                                itemCount: itensFiltrados.length,
                                itemBuilder: (context, index) {
                                  final item = itensFiltrados[index];

                                  return _ShelfCard(
                                    item: item,
                                    acao: _acao(item),
                                    onTap: () {
                                      if (item.chegando != null) {
                                        _abrirMeusPedidos();
                                      } else if (item.exemplar != null) {
                                        _abrirDetalhes(
                                          item.book,
                                          item.exemplar!,
                                        );
                                      }
                                    },
                                  );
                                },
                              ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),

            // O botão fica fora da área de conteúdo e aparece sempre.
            _botaoEscanear(),
          ],
        ),
      ),
    );
  }
}

/// Um item da estante: um exemplar do usuário ou um livro vindo até ele.
class _ShelfItem {
  const _ShelfItem({
    required this.book,
    required this.exemplar,
    required this.status,
    this.pedidoDono,
    this.chegando,
  });

  final Livro book;
  final Exemplar? exemplar;

  /// Status já do ponto de vista do usuário.
  final ExemplarStatus status;

  /// Pedido em andamento sobre este exemplar do usuário, se houver.
  final PedidoStatus? pedidoDono;

  /// Preenchido quando o livro está vindo de outra pessoa até o usuário.
  final Pedido? chegando;

  /// Complemento do selo de status, conforme o momento do livro.
  String? get detalhe {
    if (chegando != null) {
      final previsao = chegando!.previsaoEntrega;
      return previsao == null
          ? 'Previsão a confirmar'
          : 'Chega em ${_formatarData(previsao)}';
    }
    return switch (pedidoDono) {
      PedidoStatus.pendente => 'Aguardando seu aceite',
      PedidoStatus.aceito => 'Falta enviar',
      PedidoStatus.aCaminho => 'Enviado por você',
      _ => status == ExemplarStatus.entregue ? 'Saiu da sua estante' : null,
    };
  }

  /// Linha mono petróleo, como a de crédito/frete em Perto e Desejos: o
  /// complemento do status quando há um, senão quanto o exemplar vale.
  String? get metaLine {
    final d = detalhe;
    if (d != null) return d.toUpperCase();
    final creditos = exemplar?.creditos;
    if (creditos == null) return null;
    return 'VALE $creditos ${creditos == 1 ? 'CRÉDITO' : 'CRÉDITOS'}';
  }
}

/// Faixa de largura total sob o cabeçalho, no mesmo formato da faixa de
/// saldo da Lista de desejos — aqui em mostarda, a cor de "Reservado".
class _FaixaPedidos extends StatelessWidget {
  const _FaixaPedidos({required this.pedidos, required this.onTap});

  final int pedidos;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.spineMustard,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pedidos == 1
                          ? '1 EXEMPLAR SEU FOI PEDIDO'
                          : '$pedidos EXEMPLARES SEUS FORAM PEDIDOS',
                      style: AppTextStyles.mono(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.ink900,
                        letterSpacing: 0.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Entregar gera crédito.',
                      style: AppTextStyles.sans(
                        fontSize: 12,
                        color: AppColors.ink700,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                'RESPONDER',
                style: AppTextStyles.mono(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppColors.ink900,
                  letterSpacing: 1.2,
                ),
              ),
              const SizedBox(width: 4),
              const Icon(
                Icons.arrow_forward,
                size: 15,
                color: AppColors.ink900,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Card da estante, versão vertical para a grade de 2 colunas, com a mesma
/// anatomia do [BookRow] de Perto e Desejos: capa com carimbo, título em
/// display, autor em cinza, linha mono petróleo e ação no rodapé, dentro de
/// um cartão "carimbado" (borda escura + sombra deslocada). O que já saiu da
/// estante perde o carimbo do cartão e fica esmaecido, como os títulos sem
/// exemplar na Lista de desejos.
class _ShelfCard extends StatelessWidget {
  const _ShelfCard({
    required this.item,
    required this.acao,
    required this.onTap,
  });

  final _ShelfItem item;
  final Widget? acao;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final entregue = item.status == ExemplarStatus.entregue;
    final metaLine = item.metaLine;

    final conteudo = Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // A capa ocupa o que sobra: se o texto crescer (fonte maior do
          // sistema), ela encolhe em vez de estourar o card.
          Expanded(
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: LayoutBuilder(
                    builder: (context, c) => BookCover(
                      book: item.book,
                      width: c.maxWidth,
                      height: c.maxHeight,
                    ),
                  ),
                ),
                Positioned(
                  top: 6,
                  right: 6,
                  child: _SeloStatus(status: item.status),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            item.book.titulo,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.display(fontSize: 16, height: 1.05),
          ),
          const SizedBox(height: 2),
          Text(
            item.book.autor,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.sans(
              fontSize: 12,
              color: AppColors.textMuted,
            ),
          ),
          const SizedBox(height: 6),
          _Conservacao(estado: item.exemplar?.estadoDeConservacao),
          if (metaLine != null) ...[
            const SizedBox(height: 4),
            Text(
              metaLine,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.mono(
                fontSize: 10.5,
                color: AppColors.spineTeal,
                letterSpacing: 0.4,
              ),
            ),
          ],
          if (acao != null) ...[
            const SizedBox(height: 8),
            acao!,
          ],
        ],
      ),
    );

    if (entregue) {
      return Opacity(
        opacity: 0.55,
        child: Container(
          decoration: BoxDecoration(
            border: Border.all(color: AppColors.borderData),
            borderRadius: BorderRadius.circular(5),
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(5),
              child: conteudo,
            ),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceCard,
        border: Border.all(color: AppColors.wood800),
        borderRadius: BorderRadius.circular(5),
        boxShadow: const [
          BoxShadow(
            color: AppColors.shadowStamped,
            offset: Offset(2, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(5),
          child: conteudo,
        ),
      ),
    );
  }
}

/// Selo de status (mesma forma do StatusBadge) na cor do filtro
/// correspondente, preso no canto da capa como uma etiqueta.
class _SeloStatus extends StatelessWidget {
  const _SeloStatus({required this.status});

  final ExemplarStatus status;

  @override
  Widget build(BuildContext context) {
    final cor = _corDoStatus(status);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: cor,
        borderRadius: BorderRadius.circular(3),
        border: Border.all(color: AppColors.wood800),
      ),
      child: Text(
        status.label.toUpperCase(),
        style: AppTextStyles.mono(
          fontSize: 9,
          fontWeight: FontWeight.w600,
          color: _textoSobre(cor),
          letterSpacing: 0.8,
        ),
      ),
    );
  }
}

/// Estado de conservação como as barras crescentes do logo: quanto melhor o
/// estado, mais barras preenchidas (ruim = 1 … novo = 5).
class _Conservacao extends StatelessWidget {
  const _Conservacao({required this.estado});

  final String? estado;

  static const _niveis = {
    'ruim': 1,
    'regular': 2,
    'bom': 3,
    'muito bom': 4,
    'novo': 5,
  };

  @override
  Widget build(BuildContext context) {
    final chave = estado?.trim().toLowerCase();
    final nivel = _niveis[chave] ?? 0;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 0; i < 5; i++) ...[
          Container(
            width: 4,
            height: 5.0 + i * 1.6,
            decoration: BoxDecoration(
              color: i < nivel ? AppColors.ink700 : AppColors.paper300,
              borderRadius: BorderRadius.circular(1),
            ),
          ),
          if (i < 4) const SizedBox(width: 2),
        ],
      ],
    );
  }
}

class _EmptyShelf extends StatelessWidget {
  const _EmptyShelf();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 26, 16, 16),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < AppColors.spines.length; i++)
                Container(
                  width: 26,
                  height: 82.0 + (i * 8 % 40),
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  decoration: BoxDecoration(
                    color: AppColors.spines[i],
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 20),
          Text(
            'Sua estante é a\nmoeda da roda',
            textAlign: TextAlign.center,
            style: AppTextStyles.display(fontSize: 28),
          ),
          const SizedBox(height: 14),
          Text(
            'Escaneie o código de barras de um livro que você já leu. Ele entra na '
            'rede na mesma hora e passa a valer crédito quando alguém pedir o título.',
            textAlign: TextAlign.center,
            style: AppTextStyles.sans(
              fontSize: 15,
              color: AppColors.ink700,
            ),
          ),
        ],
      ),
    );
  }
}
