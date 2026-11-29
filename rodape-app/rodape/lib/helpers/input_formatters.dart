import 'package:flutter/services.dart';

/// Formata dígitos livres como CEP: `00000-000`.
class CepInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '').substring(
      0,
      newValue.text.replaceAll(RegExp(r'\D'), '').length.clamp(0, 8),
    );

    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i == 5) buffer.write('-');
      buffer.write(digits[i]);
    }

    return TextEditingValue(
      text: buffer.toString(),
      selection: TextSelection.collapsed(offset: buffer.length),
    );
  }
}

/// Formata dígitos livres como número de celular brasileiro sem DDD:
/// `90000-0000`.
class PhoneInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '').substring(
      0,
      newValue.text.replaceAll(RegExp(r'\D'), '').length.clamp(0, 9),
    );

    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i == 5) buffer.write('-');
      buffer.write(digits[i]);
    }

    return TextEditingValue(
      text: buffer.toString(),
      selection: TextSelection.collapsed(offset: buffer.length),
    );
  }
}

/// Só dígitos, até [maxLength] caracteres — usado nas caixas do código OTP.
class DigitsOnlyFormatter extends TextInputFormatter {
  DigitsOnlyFormatter({this.maxLength = 1});

  final int maxLength;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    final trimmed = digits.substring(0, digits.length.clamp(0, maxLength));
    return TextEditingValue(
      text: trimmed,
      selection: TextSelection.collapsed(offset: trimmed.length),
    );
  }
}

/// Aplica uma máscara simples: cada `#` é um dígito, o resto é literal.
/// Ex.: `#### #### #### ####`, `##/##`, `###.###.###-##`.
class MaskedDigitsFormatter extends TextInputFormatter {
  MaskedDigitsFormatter(this.mask);

  final String mask;

  int get _maxDigits => '#'.allMatches(mask).length;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    if (digits.length > _maxDigits) digits = digits.substring(0, _maxDigits);

    final buffer = StringBuffer();
    var d = 0;
    for (var i = 0; i < mask.length && d < digits.length; i++) {
      if (mask[i] == '#') {
        buffer.write(digits[d++]);
      } else {
        buffer.write(mask[i]);
      }
    }

    final text = buffer.toString();
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  static final cartao = MaskedDigitsFormatter('#### #### #### #### ###');
  static final validade = MaskedDigitsFormatter('##/##');
  static final cpf = MaskedDigitsFormatter('###.###.###-##');
}

/// Validações do formulário de cartão.
class ValidadoresCartao {
  ValidadoresCartao._();

  static String digitos(String s) => s.replaceAll(RegExp(r'\D'), '');

  /// Algoritmo de Luhn.
  static bool numeroValido(String numero) {
    final d = digitos(numero);
    if (d.length < 13 || d.length > 19) return false;

    var soma = 0;
    var dobrar = false;
    for (var i = d.length - 1; i >= 0; i--) {
      var n = int.parse(d[i]);
      if (dobrar) {
        n *= 2;
        if (n > 9) n -= 9;
      }
      soma += n;
      dobrar = !dobrar;
    }
    return soma % 10 == 0;
  }

  /// `MM/AA` não vencido. Devolve (mês, ano com 4 dígitos) ou null.
  static (int, int)? validade(String texto, [DateTime? agora]) {
    final d = digitos(texto);
    if (d.length != 4) return null;
    final mes = int.parse(d.substring(0, 2));
    final ano = 2000 + int.parse(d.substring(2));
    if (mes < 1 || mes > 12) return null;

    final now = agora ?? DateTime.now();
    // Válido até o último dia do mês impresso.
    final fim = DateTime(ano, mes + 1);
    if (!fim.isAfter(now)) return null;
    return (mes, ano);
  }

  static bool cpfValido(String cpf) {
    final d = digitos(cpf);
    if (d.length != 11 || RegExp(r'^(\d)\1{10}$').hasMatch(d)) return false;

    int dv(int tamanho) {
      var soma = 0;
      for (var i = 0; i < tamanho; i++) {
        soma += int.parse(d[i]) * (tamanho + 1 - i);
      }
      final resto = (soma * 10) % 11;
      return resto == 10 ? 0 : resto;
    }

    return dv(9) == int.parse(d[9]) && dv(10) == int.parse(d[10]);
  }
}

/// Bandeira pelo início do número (suficiente para exibição; no Mercado
/// Pago real a bandeira vem de `GET /v1/payment_methods/search?bins=`).
String? bandeiraDoNumero(String digitos) {
  if (digitos.isEmpty) return null;

  const eloPrefixos = [
    '401178', '401179', '431274', '438935', '451416', '457393', '457631',
    '457632', '504175', '506699', '5067', '509', '627780', '636297',
    '636368', '650', '6516', '6550',
  ];
  if (eloPrefixos.any(digitos.startsWith)) return 'elo';
  if (digitos.startsWith('4')) return 'visa';

  final dois = digitos.length >= 2 ? int.tryParse(digitos.substring(0, 2)) : null;
  final quatro = digitos.length >= 4 ? int.tryParse(digitos.substring(0, 4)) : null;
  if ((dois != null && dois >= 50 && dois <= 55) ||
      (quatro != null && quatro >= 2221 && quatro <= 2720)) {
    return 'master';
  }
  if (digitos.startsWith('34') || digitos.startsWith('37')) return 'amex';
  return null;
}
