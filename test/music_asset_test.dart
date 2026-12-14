import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('bundled background track is a non-empty MP3 asset', () async {
    final data = await rootBundle.load(
      'assets/audio/_- Instrumental 7 (320).mp3',
    );
    final bytes = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );

    expect(bytes.length, greaterThan(10000));

    final hasId3Header = bytes.length >= 3 &&
        bytes[0] == 0x49 &&
        bytes[1] == 0x44 &&
        bytes[2] == 0x33;
    final hasMpegFrameSync = bytes.length >= 2 &&
        bytes[0] == 0xFF &&
        (bytes[1] & 0xE0) == 0xE0;

    expect(
      hasId3Header || hasMpegFrameSync,
      isTrue,
      reason: 'The bundled file does not have a recognizable MP3 header.',
    );
  });
}
