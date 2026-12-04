/// Escolher um arquivo de texto no aparelho (restauração de backup).
///
/// Na Web, abre o seletor de arquivos do navegador; o conteúdo é lido no
/// próprio aparelho (no iPhone, o Safari abre Arquivos/iCloud Drive).
library;

export 'file_picker_stub.dart' if (dart.library.js_interop) 'file_picker_web.dart';
export 'picked_text_file.dart';
