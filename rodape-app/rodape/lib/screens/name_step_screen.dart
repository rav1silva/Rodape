


import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:rodape/data/legal_texts.dart';
import 'package:rodape/helpers/cpf_validator.dart';
import 'package:rodape/models/desejo.dart';
import 'package:rodape/models/onboarding_args.dart';
import 'package:rodape/services/auth_service.dart';
import 'package:rodape/services/desejo_service.dart';
import 'package:rodape/services/net_service.dart';
import 'package:rodape/services/profile_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../helpers/helper_pref.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../widgets/public_profile_badge.dart';
import '../widgets/rodape_button.dart';
import '../widgets/rodape_text_field.dart';
import '../widgets/rodape_notification.dart';
import '../widgets/step_progress_header.dart';
import 'legal_screen.dart';

class NameStepScreen extends StatefulWidget {
  const NameStepScreen({super.key, required this.telefone});

  final String telefone;

  @override
  State<NameStepScreen> createState() => _NameStepScreenState();
}

class _NameStepScreenState extends State<NameStepScreen> {
  final _nomeController = TextEditingController();
  final _sobrenomeController = TextEditingController();
  final _cpfController = TextEditingController();

  bool _salvando = false;
  bool _aceitouTermos = false;
  bool _aceitouPrivacidade = false;

  bool get _valido =>
      _nomeController.text.trim().isNotEmpty &&
      _sobrenomeController.text.trim().isNotEmpty &&
      CpfValidator.validar(_cpfController.text);

  bool get _documentosAceitos =>
      _aceitouTermos && _aceitouPrivacidade;

  @override
  void dispose() {
    _nomeController.dispose();
    _sobrenomeController.dispose();
    _cpfController.dispose();
    super.dispose();
  }

  Future<void> _abrirDocumento({
    required String titulo,
    required List<(String, String)> secoes,
    required bool termos,
  }) async {
    final resultado = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => LegalScreen(
          title: titulo,
          sections: secoes,
          mostrarAceite: true,
        ),
      ),
    );

    if (!mounted || resultado == null) return;

    setState(() {
      if (termos) {
        _aceitouTermos = resultado;
      } else {
        _aceitouPrivacidade = resultado;
      }
    });
  }

  Future<void> _continuar() async {
    if (!_documentosAceitos) {
      RodapeNotification.show(
        context,
        'Você precisa aceitar os termos e a política de privacidade.',
        tipo: RodapeNotificationType.aviso,
      );
      return;
    }

    if (!_valido || _salvando) {
      if (!CpfValidator.validar(_cpfController.text)) {
        RodapeNotification.show(
          context,
          'Informe um CPF válido.',
          tipo: RodapeNotificationType.aviso,
        );
      }
      return;
    }

    setState(() => _salvando = true);

    final nome = _nomeController.text.trim();
    final sobrenome = _sobrenomeController.text.trim();
    final cpf = CpfValidator.apenasDigitos(_cpfController.text);

    try {
      final usuarioAutenticado =
          Supabase.instance.client.auth.currentUser;

      if (usuarioAutenticado == null) {
        throw Exception(
          'Nenhum usuário autenticado. Entre novamente na sua conta.',
        );
      }

      ProfileService.registerModel
        ..authUserId = usuarioAutenticado.id
        ..telefone = widget.telefone
        ..nome = nome
        ..sobrenome = sobrenome;

      if (!await ProfileService.telefoneDisponivel(widget.telefone)) {
        if (!mounted) return;
        setState(() => _salvando = false);
        _telefoneEmUso();
        return;
      }

      // Salva o CPF na tabela privada, separado do perfil público.
      await ProfileService.salvarCpf(
        authUserId: usuarioAutenticado.id,
        cpf: cpf,
      );

      // Cria o perfil somente depois de salvar o CPF.
      final perfil = await ProfileService.cadastrarUsuario();

      if (perfil == null || perfil.id == null || perfil.id!.isEmpty) {
        throw Exception('Não foi possível criar o perfil.');
      }

      AuthService.loggedUser = perfil;

      final livrosSelecionados = ProfileService.registerModel.livros;

      if (livrosSelecionados.isNotEmpty) {
        final listaDesejos = livrosSelecionados
            .map(
              (livro) => Desejo(
                id: const Uuid().v4(),
                livroId: livro.id,
                userId: perfil.id!,
              ),
            )
            .toList();

        await DesejoService.removerDesejos(perfil);
        await DesejoService.adicionarDesejos(listaDesejos);
      }

      await HelperPref.setOnboardingDone(true);

      if (!mounted) return;

      setState(() => _salvando = false);

      Navigator.of(context).pushNamedAndRemoveUntil(
        '/onboarding-complete',
        (route) => false,
        arguments: OnboardingCompleteArgs(
          nome: nome,
          inicial: sobrenome[0].toUpperCase(),
        ),
      );
    } catch (e, stackTrace) {
      // Não registrar dados pessoais nos logs.
      debugPrint('[CADASTRO] Não foi possível concluir o cadastro.');
      debugPrint('[CADASTRO] StackTrace: $stackTrace');

      if (!mounted) return;

      setState(() => _salvando = false);

      if (ProfileService.isTelefoneDuplicado(e)) {
        _telefoneEmUso();
        return;
      }

if (e is PostgrestException &&
    e.code == '23505' &&
    e.message.toLowerCase().contains('profile_private_cpf_key')) {
  RodapeNotification.show(
    context,
    'Este CPF já está cadastrado em outra conta.',
    tipo: RodapeNotificationType.erro,
    duracao: const Duration(seconds: 5),
  );
  return;
}
      RodapeNotification.show(
        context,
        'Não foi possível concluir o cadastro. Tente novamente.',
        tipo: RodapeNotificationType.erro,
        duracao: const Duration(seconds: 5),
      );
    }
  }

  void _telefoneEmUso() {
    RodapeNotification.show(
      context,
      'Este telefone já está cadastrado em outra conta. Informe outro número.',
      tipo: RodapeNotificationType.erro,
      duracao: const Duration(seconds: 5),
    );

    final nav = Navigator.of(context);
    if (nav.canPop()) {
      nav.pop();
    } else {
      nav.pushNamedAndRemoveUntil(
        '/phone',
        (_) => false,
        arguments: const PhoneStepArgs(isLogin: true),
      );
    }
  }

  Widget _itemDocumento({
    required String titulo,
    required bool aceito,
    required VoidCallback onTap,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: AppColors.surfaceCard,
        border: Border.all(color: AppColors.borderHairline),
        borderRadius: BorderRadius.circular(12),
      ),
      child: ListTile(
        onTap: _salvando ? null : onTap,
        leading: Icon(
          aceito ? Icons.check_circle : Icons.description_outlined,
          color: aceito
              ? AppColors.ink700
              : AppColors.paperGray500,
        ),
        title: Text(
          titulo,
          style: AppTextStyles.sans(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: AppColors.ink900,
          ),
        ),
        subtitle: Text(
          aceito ? 'Aceito' : 'Leia e aceite para continuar',
          style: AppTextStyles.sans(
            fontSize: 12,
            color: AppColors.ink700,
          ),
        ),
        trailing: const Icon(
          Icons.chevron_right,
          color: AppColors.paperGray500,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.paper100,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            StepProgressHeader(
              step: 4,
              totalSteps: 4,
              title: 'Seu nome',
              onBack: () => Navigator.of(context).maybePop(),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: RodapeTextField(
                          label: 'Nome',
                          controller: _nomeController,
                          textCapitalization: TextCapitalization.words,
                          onChanged: (_) => setState(() {}),
                          autofocus: true,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: RodapeTextField(
                          label: 'Sobrenome',
                          controller: _sobrenomeController,
                          textCapitalization: TextCapitalization.words,
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  RodapeTextField(
                    label: 'CPF',
                    controller: _cpfController,
                    hintText: '000.000.000-00',
                    keyboardType: TextInputType.number,
                    inputFormatters: [_CpfInputFormatter()],
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'O CPF será armazenado separadamente dos dados '
                    'do seu perfil público.',
                    style: AppTextStyles.sans(
                      fontSize: 12,
                      color: AppColors.ink700,
                    ),
                  ),
                  const SizedBox(height: 18),
                  PublicProfileBadge(
                    nome: _nomeController.text,
                    sobrenomeInicial: _sobrenomeController.text,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Seu sobrenome completo nunca aparece para outra pessoa. '
                    'Só a inicial, do começo ao fim da troca.',
                    style: AppTextStyles.sans(
                      fontSize: 14,
                      color: AppColors.ink700,
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'ANTES DE CONTINUAR',
                    style: AppTextStyles.mono(
                      fontSize: 10,
                      color: AppColors.paperGray500,
                      letterSpacing: 1.6,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Leia os documentos abaixo e aceite os dois para criar sua conta.',
                    style: AppTextStyles.sans(
                      fontSize: 13,
                      color: AppColors.ink700,
                    ),
                  ),
                  const SizedBox(height: 14),
                  _itemDocumento(
                    titulo: 'Termos de uso',
                    aceito: _aceitouTermos,
                    onTap: () => _abrirDocumento(
                      titulo: 'Termos de uso',
                      secoes: LegalTexts.termos,
                      termos: true,
                    ),
                  ),
                  _itemDocumento(
                    titulo: 'Política de privacidade',
                    aceito: _aceitouPrivacidade,
                    onTap: () => _abrirDocumento(
                      titulo: 'Política de privacidade',
                      secoes: LegalTexts.privacidade,
                      termos: false,
                    ),
                  ),
                  if (!_documentosAceitos)
                    Text(
                      'Falta aceitar ${_aceitouTermos ? 'a política de privacidade' : _aceitouPrivacidade ? 'os termos de uso' : 'os dois documentos'}.',
                      style: AppTextStyles.sans(
                        fontSize: 12,
                        color: AppColors.stampRed600,
                      ),
                    ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 16,
              ),
              decoration: const BoxDecoration(
                color: AppColors.surfaceCard,
                border: Border(
                  top: BorderSide(color: AppColors.borderHairline),
                ),
              ),
              child: ListenableBuilder(
                listenable: Net.i,
                builder: (context, _) => Net.i.online
                    ? RodapeButton(
                        label: _salvando
                            ? 'Criando conta...'
                            : 'Continuar',
                        onPressed: _valido &&
                                _documentosAceitos &&
                                !_salvando
                            ? _continuar
                            : null,
                      )
                    : const RodapeButton(
                        label: 'Sem internet',
                        icon: Icons.wifi_off_rounded,
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CpfInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '');

    final limited = digits.length > 11
        ? digits.substring(0, 11)
        : digits;

    final buffer = StringBuffer();

    for (var i = 0; i < limited.length; i++) {
      if (i == 3 || i == 6) buffer.write('.');
      if (i == 9) buffer.write('-');
      buffer.write(limited[i]);
    }

    final formatted = buffer.toString();

    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(
        offset: formatted.length,
      ),
    );
  }
}
