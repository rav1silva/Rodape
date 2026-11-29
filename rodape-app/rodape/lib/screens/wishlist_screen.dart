import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:rodape/models/desejo.dart';
import 'package:rodape/models/exemplar.dart';
import 'package:rodape/models/exemplar_status.dart';
import 'package:rodape/models/livro.dart';
import 'package:rodape/models/profile.dart';
import 'package:rodape/services/auth_service.dart';
import 'package:rodape/services/desejo_service.dart';
import 'package:rodape/services/exemplar_service.dart';
import 'package:rodape/services/livro_service.dart';
import 'package:rodape/services/pedido_service.dart';
import 'package:rodape/services/profile_service.dart';

import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../widgets/book_row.dart';
import '../widgets/rodape_button.dart';
import '../widgets/rodape_header.dart';
import '../widgets/rodape_text_field.dart';

class WishlistScreen extends StatefulWidget {
  const WishlistScreen({super.key});

  @override
  State<WishlistScreen> createState() => _WishlistScreenState();
}

class _WishlistScreenState extends State<WishlistScreen> {
  List<Desejo>? _itens;

  RealtimeChannel? _canalExemplares;
  Timer? _debounceRealtime;

  bool _carregando = false;
  bool _carregarNovamente = false;

  @override
  void initState() {
    super.initState();

    DesejoService.versao.addListener(_carregar);

    _assinarExemplares();
    _carregar();

    DesejoService.sync();
  }

  void _assinarExemplares() {
    final user = AuthService.loggedUser;

    if (user?.id == null) return;

    final client = Supabase.instance.client;

    _canalExemplares = client
        .channel('wishlist-exemplares-${user!.id}')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'exemplares',
          callback: (_) {
            _debounceRealtime?.cancel();

            _debounceRealtime = Timer(const Duration(milliseconds: 700), () {
              if (mounted) _carregar();
            });
          },
        )
        .subscribe();
  }

  @override
  void dispose() {
    DesejoService.versao.removeListener(_carregar);
    _debounceRealtime?.cancel();

    if (_canalExemplares != null) {
      Supabase.instance.client.removeChannel(_canalExemplares!);
    }

    super.dispose();
  }

  Future<void> _carregar() async {
    if (_carregando) {
      _carregarNovamente = true;
      return;
    }

    _carregando = true;

    try {
      do {
        _carregarNovamente = false;

        final user = AuthService.loggedUser;

        final desejos = user == null
            ? <Desejo>[]
            : await DesejoService.obterDesejos(user);

        for (final desejo in desejos) {
          desejo.livro = await LivroService.obterById(desejo.livroId);

          if (desejo.livro != null) {
            final exemplares = await ExemplarService.obterExemplaresLivro(
              desejo.livro!,
            );

            desejo.livro!.exemplares = exemplares
                .where((e) => e.donoId != user?.id)
                .toList();
          }
        }

        if (mounted) {
          setState(() => _itens = desejos);
        }
      } while (_carregarNovamente && mounted);
    } finally {
      _carregando = false;
    }
  }

  void _reordenar(int de, int para) {
    final user = AuthService.loggedUser;

    if (user == null || _itens == null) return;

    if (para > de) para--;

    final nova = [..._itens!];
    nova.insert(para, nova.removeAt(de));

    setState(() => _itens = nova);

    DesejoService.reordenar(user, nova);
  }

  void _remover(Desejo desejo) {
    final user = AuthService.loggedUser;

    if (user != null) {
      DesejoService.remover(user, desejo);
    }
  }

  Future<void> _abrirExemplares(Livro livro) async {
    final resultado = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.paper100,
      builder: (_) => _EscolherExemplarSheet(livro: livro),
    );

    if (resultado == true && mounted) {
      await _carregar();
    }
  }

  Future<void> _adicionar() async {
    final user = AuthService.loggedUser;

    if (user == null) return;

    final livro = await showModalBottomSheet<Livro>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.paper100,
      builder: (_) => const _BuscaLivroSheet(),
    );

    if (livro != null) {
      await DesejoService.adicionar(user, livro);
    }
  }

  @override
  Widget build(BuildContext context) {
    final saldo = AuthService.loggedUser?.saldoCredito ?? 0;
    final itens = _itens;

    return Scaffold(
      backgroundColor: AppColors.paper100,
      body: SafeArea(
        bottom: false,
        child: itens == null
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  RodapeHeader(
                    title: 'Lista de desejos',
                    eyebrow: '${itens.length} títulos · arraste para reordenar',
                  ),
                  Container(
                    width: double.infinity,
                    color: AppColors.spineTeal,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'SALDO',
                          style: AppTextStyles.mono(
                            fontSize: 10,
                            color: const Color(0xFFBCD8D6),
                            letterSpacing: 1.6,
                          ),
                        ),
                        Text(
                          '$saldo CRÉDITOS',
                          style: AppTextStyles.mono(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: AppColors.paper050,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ReorderableListView.builder(
                      buildDefaultDragHandles: false,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      itemCount: itens.length,
                      onReorderItem: _reordenar,
                      itemBuilder: (context, i) {
                        final desejo = itens[i];

                        return Padding(
                          key: ValueKey(desejo.id),
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Row(
                            children: [
                              Expanded(
                                child: _WishlistTile(
                                  index: i + 1,
                                  book: desejo.livro,
                                  onTap: desejo.livro == null
                                      ? null
                                      : () => _abrirExemplares(desejo.livro!),
                                ),
                              ),
                              IconButton(
                                icon: const Icon(
                                  Icons.close,
                                  size: 18,
                                  color: AppColors.paperGray500,
                                ),
                                tooltip: 'Remover',
                                onPressed: () => _remover(desejo),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                  Container(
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
                      label: 'Adicionar título',
                      icon: Icons.add,
                      onPressed: _adicionar,
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

/// Busca no catálogo local (funciona sem internet).
class _BuscaLivroSheet extends StatefulWidget {
  const _BuscaLivroSheet();

  @override
  State<_BuscaLivroSheet> createState() => _BuscaLivroSheetState();
}

class _BuscaLivroSheetState extends State<_BuscaLivroSheet> {
  final _controller = TextEditingController();

  late Future<List<Livro>> _resultados = LivroService.obterLivros();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final teclado = MediaQuery.viewInsetsOf(context).bottom;
    final alturaDisponivel = MediaQuery.sizeOf(context).height - teclado;
    final alturaSheet = (alturaDisponivel - 32).clamp(0.0, 420.0).toDouble();

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + teclado),
      child: SizedBox(
        height: alturaSheet,
        child: Column(
          children: [
            RodapeTextField(
              label: 'Adicionar título',
              controller: _controller,
              onChanged: (v) => setState(() {
                _resultados = LivroService.obterLivros(filtro: v);
              }),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: FutureBuilder<List<Livro>>(
                future: _resultados,
                builder: (context, snapshot) {
                  final livros = snapshot.data ?? [];

                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }

                  return ListView(
                    children: [
                      for (final livro in livros)
                        ListTile(
                          dense: true,
                          title: Text(
                            livro.titulo,
                            style: AppTextStyles.sans(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Text(
                            livro.autor,
                            style: AppTextStyles.sans(
                              fontSize: 12,
                              color: AppColors.textMuted,
                            ),
                          ),
                          trailing: const Icon(
                            Icons.add_circle_outline,
                            color: AppColors.spineTeal,
                          ),
                          onTap: () => Navigator.of(context).pop(livro),
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WishlistTile extends StatelessWidget {
  const _WishlistTile({
    required this.index,
    required this.book,
    required this.onTap,
  });

  final int index;
  final Livro? book;
  final VoidCallback? onTap;

  int get _exemplaresDisponiveis =>
      book?.exemplares
          ?.where((e) => e.status == ExemplarStatus.disponivel)
          .length ??
      0;

  bool get _semExemplar => _exemplaresDisponiveis == 0;

  @override
  Widget build(BuildContext context) {
    if (book == null) return const SizedBox.shrink();

    final leading = ReorderableDragStartListener(
      index: index - 1,
      child: Column(
        children: [
          const Icon(
            Icons.drag_indicator,
            size: 15,
            color: AppColors.paperGray400,
          ),
          const SizedBox(height: 4),
          Text(
            index.toString().padLeft(2, '0'),
            style: AppTextStyles.mono(fontSize: 11, color: AppColors.textFaint),
          ),
        ],
      ),
    );

    final tile = LayoutBuilder(
      builder: (context, constraints) {
        final larguraPequena = constraints.maxWidth < 300;

        return BookRow(
          book: book!,
          coverWidth: _semExemplar ? 44 : (larguraPequena ? 52 : 72),
          leading: leading,
          metaLine: _semExemplar
              ? 'NENHUM EXEMPLAR — AVISAMOS QUANDO APARECER'
              : '$_exemplaresDisponiveis EXEMPLARES DISPONÍVEIS · TOQUE PARA VER',
        );
      },
    );

    final conteudo = Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surfaceCard,
        border: Border.all(
          color: index == 1 ? AppColors.wood800 : AppColors.borderHairline,
        ),
        borderRadius: BorderRadius.circular(5),
        boxShadow: index == 1
            ? const [
                BoxShadow(color: AppColors.shadowStamped, offset: Offset(2, 2)),
              ]
            : null,
      ),
      child: tile,
    );

    if (_semExemplar) {
      return Opacity(opacity: 0.55, child: conteudo);
    }

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(5),
      child: conteudo,
    );
  }
}

class _ExemplarComDono {
  const _ExemplarComDono({required this.exemplar, required this.dono});

  final Exemplar exemplar;
  final Profile? dono;
}

class _EscolherExemplarSheet extends StatefulWidget {
  const _EscolherExemplarSheet({required this.livro});

  final Livro livro;

  @override
  State<_EscolherExemplarSheet> createState() => _EscolherExemplarSheetState();
}

class _EscolherExemplarSheetState extends State<_EscolherExemplarSheet> {
  late Future<List<_ExemplarComDono>> _future;
  bool _resgatando = false;

  @override
  void initState() {
    super.initState();
    _future = _carregarExemplares();
  }

  Future<List<_ExemplarComDono>> _carregarExemplares() async {
    final user = AuthService.loggedUser;
    if (user?.id == null) return [];

    final todos = await ExemplarService.obterExemplaresLivro(widget.livro);

    final disponiveis = todos
        .where(
          (e) => e.status == ExemplarStatus.disponivel && e.donoId != user!.id,
        )
        .toList();

    final resultado = <_ExemplarComDono>[];

    for (final exemplar in disponiveis) {
      final dono = await ProfileService.obterUsuarioPorId(exemplar.donoId);

      resultado.add(_ExemplarComDono(exemplar: exemplar, dono: dono));
    }

    resultado.sort((a, b) {
      final distanciaA = a.exemplar.distancia ?? double.infinity;
      final distanciaB = b.exemplar.distancia ?? double.infinity;
      return distanciaA.compareTo(distanciaB);
    });

    return resultado;
  }

  Future<void> _resgatar(Exemplar exemplar) async {
    if (_resgatando) return;

    final user = AuthService.loggedUser;

    if (user == null || user.id == null) {
      _mensagem('Não foi possível identificar sua conta.');
      return;
    }

    if (user.saldoCredito < exemplar.creditos) {
      _mensagem('Você não tem créditos suficientes para este exemplar.');
      return;
    }

    final dono = await ProfileService.obterUsuarioPorId(exemplar.donoId);

    if (!mounted) return;

    if (dono == null) {
      _mensagem(
        'Não foi possível consultar as opções de entrega do proprietário.',
      );
      return;
    }

    final modalidades = <String>[];

    if (dono.aceitaUber) {
      modalidades.add('uber');
    }

    if (dono.aceitaTransportadora) {
      modalidades.add('transportadora');
    }

    if (modalidades.isEmpty) {
      _mensagem(
        'Este proprietário não aceita nenhuma modalidade de entrega no momento.',
      );
      return;
    }

    final modalidade = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.paper100,
        title: Text(
          'Escolha a entrega',
          style: AppTextStyles.display(fontSize: 21),
        ),
        content: RadioGroup<String>(
          groupValue: null,
          onChanged: (valor) {
            if (valor != null) {
              Navigator.pop(dialogContext, valor);
            }
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (dono.aceitaUber)
                const RadioListTile<String>(
                  value: 'uber',
                  title: Text('Uber / Uber Flash'),
                  subtitle: Text('Entrega por aplicativo'),
                ),
              if (dono.aceitaTransportadora)
                const RadioListTile<String>(
                  value: 'transportadora',
                  title: Text('Transportadora'),
                  subtitle: Text('Ex.: Loggi'),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancelar'),
          ),
        ],
      ),
    );

    if (modalidade == null || !mounted) return;

    final confirmado = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.paper100,
        title: Text(
          'Confirmar resgate',
          style: AppTextStyles.display(fontSize: 21),
        ),
        content: Text(
          'Deseja resgatar esta cópia de "${widget.livro.titulo}" por '
          '${exemplar.creditos} crédito(s)?',
          style: AppTextStyles.sans(fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Confirmar'),
          ),
        ],
      ),
    );

    if (confirmado != true || !mounted) return;

    setState(() => _resgatando = true);

    try {
      await PedidoService.criar(exemplar, user, modalidade);

      try {
        final perfilAtualizado = await ProfileService.obterUsuarioPorId(
          user.id!,
        );

        if (perfilAtualizado != null) {
          user.saldoCredito = perfilAtualizado.saldoCredito;
        }
      } catch (_) {
        // O pedido já foi criado; a atualização visual do saldo
        // poderá acontecer quando o perfil for carregado novamente.
      }

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pedido criado com sucesso!')),
      );

      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        _mensagem('Não foi possível criar o pedido: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _resgatando = false);
      }
    }
  }

  void _mensagem(String texto) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texto)));
  }

  String _formatarDistancia(double? distancia) {
    if (distancia == null) return 'Distância indisponível';
    return '${distancia.toStringAsFixed(1)} km';
  }

  String _formatarFrete(double? frete) {
    if (frete == null) return 'Frete a combinar';
    return 'R\$ ${frete.toStringAsFixed(2).replaceAll('.', ',')}';
  }

  Future<void> _mostrarFotos(Exemplar exemplar) async {
    try {
      final fotos = await ExemplarService.obterFotosExemplar(exemplar.id);
      final urls = fotos
          .map((foto) => foto['url']?.toString() ?? '')
          .where((url) => url.isNotEmpty)
          .toList();

      if (!mounted) return;

      if (urls.isEmpty) {
        _mensagem('Este exemplar não tem fotos.');
        return;
      }

      await showDialog<void>(
        context: context,
        builder: (context) => Dialog(
          backgroundColor: AppColors.paper100,
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.65,
            child: PageView(
              children: [
                for (final url in urls)
                  InteractiveViewer(
                    child: Image.network(
                      url,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const Center(
                        child: Text('Não foi possível carregar a foto.'),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    } catch (_) {
      if (mounted) _mensagem('Não foi possível carregar as fotos.');
    }
  }

  Widget _construirExemplar(_ExemplarComDono item) {
    final exemplar = item.exemplar;
    final dono = item.dono;
    final nomeDono = dono == null
        ? 'Proprietário'
        : '${dono.nome} ${dono.sobrenome}'.trim();

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surfaceCard,
        border: Border.all(color: AppColors.borderHairline),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.person_outline,
                size: 17,
                color: AppColors.spineTeal,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  nomeDono.isEmpty ? 'Proprietário' : nomeDono,
                  style: AppTextStyles.sans(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _linhaInfo('CONSERVAÇÃO', exemplar.estadoDeConservacao),
          _linhaInfo('DISTÂNCIA', _formatarDistancia(exemplar.distancia)),
          _linhaInfo('FRETE ESTIMADO', _formatarFrete(exemplar.frete)),
          _linhaInfo('CRÉDITOS', '${exemplar.creditos}'),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => _mostrarFotos(exemplar),
              icon: const Icon(Icons.photo_library_outlined, size: 17),
              label: const Text('Ver fotos'),
            ),
          ),
          const SizedBox(height: 4),
          SizedBox(
            width: double.infinity,
            child: RodapeButton(
              label: 'Escolher esta cópia',
              icon: Icons.check_circle_outline,
              onPressed: _resgatando ? null : () => _resgatar(exemplar),
            ),
          ),
        ],
      ),
    );
  }

  Widget _linhaInfo(String titulo, String valor) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 125,
            child: Text(
              titulo,
              style: AppTextStyles.mono(
                fontSize: 9,
                color: AppColors.textMuted,
              ),
            ),
          ),
          Expanded(child: Text(valor, style: AppTextStyles.sans(fontSize: 12))),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final teclado = MediaQuery.viewInsetsOf(context).bottom;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + teclado),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.78,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Escolha um exemplar',
                      style: AppTextStyles.display(fontSize: 22),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              Text(
                widget.livro.titulo,
                style: AppTextStyles.sans(
                  fontSize: 13,
                  color: AppColors.textMuted,
                ),
              ),
              const SizedBox(height: 14),
              Expanded(
                child: FutureBuilder<List<_ExemplarComDono>>(
                  future: _future,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(child: CircularProgressIndicator());
                    }

                    if (snapshot.hasError) {
                      return Center(
                        child: Text(
                          'Não foi possível carregar os exemplares.\n${snapshot.error}',
                          textAlign: TextAlign.center,
                        ),
                      );
                    }

                    final exemplares = snapshot.data ?? [];

                    if (exemplares.isEmpty) {
                      return const Center(
                        child: Text(
                          'Nenhum exemplar disponível no momento.',
                          textAlign: TextAlign.center,
                        ),
                      );
                    }

                    return ListView(
                      children: [
                        Text(
                          '${exemplares.length} cópias disponíveis',
                          style: AppTextStyles.mono(
                            fontSize: 11,
                            color: AppColors.spineTeal,
                          ),
                        ),
                        const SizedBox(height: 12),
                        for (final item in exemplares) _construirExemplar(item),
                      ],
                    );
                  },
                ),
              ),
              if (_resgatando)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: LinearProgressIndicator(),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
