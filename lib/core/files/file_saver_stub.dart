import 'dart:typed_data';

/// Fora da Web (testes) não há onde salvar. Só a versão Web é publicada
/// (decisão da Fase 10: no iPhone, o app roda como site na Tela de Início).
Future<void> saveFileBytes(Uint8List bytes, {required String fileName, required String mimeType}) async {
  throw UnsupportedError('Salvar arquivos só funciona na versão Web do app.');
}
