/// Salvar um arquivo gerado no app (relatórios exportados).
///
/// Na Web, o navegador baixa o arquivo — ele é montado no próprio aparelho e
/// não passa por nenhum servidor. No iPhone, o Safari oferece salvar em Arquivos.
library;

export 'file_saver_stub.dart' if (dart.library.js_interop) 'file_saver_web.dart';
