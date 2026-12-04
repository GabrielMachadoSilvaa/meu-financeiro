import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Baixa [bytes] como [fileName] pelo navegador (link temporário `blob:`).
Future<void> saveFileBytes(Uint8List bytes, {required String fileName, required String mimeType}) async {
  final blob = web.Blob(<web.BlobPart>[bytes.toJS].toJS, web.BlobPropertyBag(type: mimeType));
  final url = web.URL.createObjectURL(blob);
  final link = web.HTMLAnchorElement()
    ..href = url
    ..download = fileName
    ..style.display = 'none';
  web.document.body!.append(link);
  link.click();
  link.remove();
  // O download já começou; o endereço temporário é liberado logo depois.
  Timer(const Duration(seconds: 30), () => web.URL.revokeObjectURL(url));
}
