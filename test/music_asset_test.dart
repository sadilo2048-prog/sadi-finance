import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('bundled background track is a complete Ogg stream with valid pages', () async {
    final encoded = await rootBundle.loadString('assets/audio/sadi_ambient.ogg.b64');
    final bytes = base64Decode(encoded.trim());

    var offset = 0;
    var pageCount = 0;
    while (offset < bytes.length) {
      expect(
        bytes.length - offset >= 27,
        isTrue,
        reason: 'Truncated Ogg page header at byte $offset',
      );
      expect(
        bytes.sublist(offset, offset + 4),
        <int>[0x4F, 0x67, 0x67, 0x53],
        reason: 'Invalid Ogg capture pattern at byte $offset',
      );

      final segmentCount = bytes[offset + 26];
      final segmentStart = offset + 27;
      expect(
        bytes.length - segmentStart >= segmentCount,
        isTrue,
        reason: 'Truncated Ogg segment table at byte $offset',
      );
      var payloadLength = 0;
      for (var i = 0; i < segmentCount; i++) {
        payloadLength += bytes[segmentStart + i];
      }

      final pageLength = 27 + segmentCount + payloadLength;
      expect(
        bytes.length - offset >= pageLength,
        isTrue,
        reason: 'Truncated Ogg page payload at byte $offset',
      );

      final page = Uint8List.fromList(
        bytes.sublist(offset, offset + pageLength),
      );
      final storedCrc = page[22] |
          (page[23] << 8) |
          (page[24] << 16) |
          (page[25] << 24);
      page[22] = 0;
      page[23] = 0;
      page[24] = 0;
      page[25] = 0;
      expect(
        _oggCrc(page),
        storedCrc,
        reason: 'Invalid Ogg page checksum at byte $offset',
      );

      pageCount++;
      offset += pageLength;
    }

    expect(pageCount, greaterThan(1));
    expect(offset, bytes.length);
  });
}

int _oggCrc(Uint8List page) {
  var crc = 0;
  for (final byte in page) {
    crc ^= byte << 24;
    for (var bit = 0; bit < 8; bit++) {
      crc = (crc & 0x80000000) != 0
          ? ((crc << 1) ^ 0x04C11DB7) & 0xFFFFFFFF
          : (crc << 1) & 0xFFFFFFFF;
    }
  }
  return crc;
}
