
class CpfValidator {
  static String apenasDigitos(String cpf) {
    return cpf.replaceAll(RegExp(r'\D'), '');
  }

  static bool validar(String cpf) {
    final numeros = apenasDigitos(cpf);

    if (numeros.length != 11) return false;

    // Rejeita CPFs com todos os dígitos iguais.
    if (RegExp(r'^(\d)\1{10}$').hasMatch(numeros)) {
      return false;
    }

    final digitos = numeros.split('').map(int.parse).toList();

    int calcularDigito(List<int> numeros, int pesoInicial) {
      var soma = 0;

      for (var i = 0; i < numeros.length; i++) {
        soma += numeros[i] * (pesoInicial - i);
      }

      final resto = soma % 11;
      return resto < 2 ? 0 : 11 - resto;
    }

    final primeiro = calcularDigito(digitos.sublist(0, 9), 10);

    if (primeiro != digitos[9]) return false;

    final segundo = calcularDigito(digitos.sublist(0, 10), 11);

    return segundo == digitos[10];
  }
}
