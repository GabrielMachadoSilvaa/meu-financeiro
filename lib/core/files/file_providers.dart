import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'file_picker.dart';
import 'file_saver.dart';

export 'picked_text_file.dart';

typedef FileSaver = Future<void> Function(Uint8List bytes, {required String fileName, required String mimeType});

typedef TextFilePicker = Future<PickedTextFile?> Function({required String accept});

/// Onde um arquivo gerado vai parar (na Web, download do navegador). Trocado nos testes.
final fileSaverProvider = Provider<FileSaver>((ref) => saveFileBytes);

/// Como o usuário escolhe um arquivo (na Web, o seletor do navegador). Trocado nos testes.
final textFilePickerProvider = Provider<TextFilePicker>((ref) => ({required String accept}) => pickTextFile(accept: accept));
