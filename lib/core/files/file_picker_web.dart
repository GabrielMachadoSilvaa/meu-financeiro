import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'picked_text_file.dart';

/// Abre o seletor de arquivos do navegador e lê o arquivo escolhido como texto.
/// Devolve null se o usuário cancelar.
Future<PickedTextFile?> pickTextFile({required String accept, int maxBytes = 50 * 1024 * 1024}) {
  final done = Completer<PickedTextFile?>();
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = accept
    ..style.display = 'none';

  void finish(PickedTextFile? file, [Object? error]) {
    if (done.isCompleted) return;
    input.remove();
    if (error != null) {
      done.completeError(error);
    } else {
      done.complete(file);
    }
  }

  input.addEventListener(
    'change',
    (web.Event _) {
      final file = input.files?.item(0);
      if (file == null) {
        finish(null);
      } else if (file.size > maxBytes) {
        finish(null, const FilePickException('O arquivo é grande demais para ser um backup do app.'));
      } else {
        file.text().toDart.then(
              (text) => finish(PickedTextFile(file.name, text.toDart)),
              onError: (Object _) => finish(null, const FilePickException('Não foi possível ler o arquivo.')),
            );
      }
    }.toJS,
  );
  // Navegadores atuais avisam quando o seletor é fechado sem escolher nada.
  input.addEventListener('cancel', ((web.Event _) => finish(null)).toJS);

  web.document.body!.append(input);
  input.click();
  return done.future;
}
