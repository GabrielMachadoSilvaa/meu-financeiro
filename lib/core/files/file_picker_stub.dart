import 'picked_text_file.dart';

/// Fora da Web (testes) não há seletor de arquivos. Só a versão Web é publicada.
Future<PickedTextFile?> pickTextFile({required String accept, int maxBytes = 50 * 1024 * 1024}) async {
  throw UnsupportedError('Escolher arquivos só funciona na versão Web do app.');
}
