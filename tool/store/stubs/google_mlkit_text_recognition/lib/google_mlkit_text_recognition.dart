import 'dart:ui';

enum TextRecognitionScript { latin }

class InputImage {
  InputImage.fromFilePath(String path);
}

class TextLine {
  const TextLine(this.text);
  final String text;
}

class TextBlock {
  const TextBlock(this.boundingBox, this.lines);
  final Rect boundingBox;
  final List<TextLine> lines;
}

class RecognizedText {
  const RecognizedText(this.blocks);
  final List<TextBlock> blocks;
}

class TextRecognizer {
  TextRecognizer({TextRecognitionScript? script});
  Future<RecognizedText> processImage(InputImage image) async =>
      const RecognizedText([]);
  Future<void> close() async {}
}
