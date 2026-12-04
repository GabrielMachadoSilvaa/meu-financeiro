/// Arquivo de texto escolhido pelo usuário no aparelho.
class PickedTextFile {
  const PickedTextFile(this.name, this.text);
  final String name;
  final String text;
}

/// Problema ao ler o arquivo escolhido, com mensagem para o usuário.
class FilePickException implements Exception {
  const FilePickException(this.message);
  final String message;

  @override
  String toString() => message;
}
