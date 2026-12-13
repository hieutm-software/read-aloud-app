import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:read_aloud_app/core/google_translate_tts.dart';
import 'package:read_aloud_app/core/story_text_processor.dart';

void main() {
  test('cleanStorySymbols removes tildes, brackets, emoji while preserving numeric ranges', () {
    expect(StoryTextProcessor.cleanStorySymbols('A~~~ Đừng đi mà~'), 'A Đừng đi mà');
    expect(
      StoryTextProcessor.cleanStorySymbols('Khoảng 10~20 người và 3 ~ 5 ngày.'),
      'Khoảng 10 đến 20 người và 3 đến 5 ngày.',
    );
    expect(
      StoryTextProcessor.cleanStorySymbols('【Hệ thống】Nhận 『Kiếm Thánh』 🌸✨!'),
      'Hệ thống Nhận Kiếm Thánh!',
    );
    expect(StoryTextProcessor.cleanStorySymbols('***'), '');
    expect(StoryTextProcessor.cleanStorySymbols('Cái gì?!?!?! Không thể!!!'), 'Cái gì? Không thể!');
  });

  test('trimToChapterStart skips header/ads and handles packed last element', () {
    final paras = [
      'Dịch Tiếng Hoa.',
      'Khám phá thế giới văn học Trung Quốc.',
      'Xem hướng dẫn chi tiết.',
      'Chương 256: Mập Xanh Béo Trên Thân Thơm Thơm, Ưa Thích!',
      '"Về sau ngươi liền dùng này gia hỏa đào quáng đi."',
    ];
    expect(StoryTextProcessor.trimToChapterStart(paras), paras.sublist(3));

    final packed = [
      'Dịch Tiếng Hoa.',
      'Chương 256: Tiêu đề\n\nNội dung chương truyện.',
    ];
    expect(StoryTextProcessor.trimToChapterStart(packed), [packed[1]]);
  });

  test('trimChapterFooter stops before comments and navigation after story prose', () {
    final paras = [
      'Chương 256: Tiêu đề',
      'Một đoạn văn dài kể về diễn biến chính trong truyện, đủ dài hơn hai trăm ký tự để bộ lọc nhận biết đây đã là phần thân chương thực sự chứ không phải phần giới thiệu ngắn ở đầu trang web truyện chữ online hiện nay.',
      'Đoạn kết của chương truyện.',
      'Chương trước',
      'Bình luận (12)',
    ];
    expect(StoryTextProcessor.trimChapterFooter(paras), paras.sublist(0, 3));
  });

  test('processChapter splits long sentences into balanced clauses instead of tiny orphan tails', () {
    const longSentence =
        'Hắn đứng trên đỉnh núi cao nhìn xuống biển mây cuồn cuộn phía dưới, trong lòng bỗng dâng lên một cảm giác vừa quen thuộc vừa xa lạ, tựa hồ như đã từng trải qua cảnh tượng này từ hàng vạn năm trước trong giấc mộng dài.';
    final chunks = StoryTextProcessor.processChapter([longSentence], maxChunkChars: 160);
    expect(chunks.length, 2);
    expect(chunks[0].length, lessThanOrEqualTo(160));
    expect(chunks[1].length, greaterThan(60));
  });

  test('processChapter splits dialogue sentences ending with closing quotes cleanly', () {
    const dialogue =
        '"Ngươi thực sự muốn tiến vào cấm địa đó sao?" Hắn khẽ nhíu mày hỏi lại. "Không còn lựa chọn nào khác nữa đâu." Nàng mỉm cười đáp lời rồi bước thẳng về phía trước.';
    final chunks = StoryTextProcessor.processChapter([dialogue], maxChunkChars: 95);
    expect(chunks.length, 2);
    expect(chunks[0], endsWith('hỏi lại.'));
    expect(chunks[1], startsWith('"Không còn lựa chọn'));
  });

  test('estimateMp3DurationMs parses valid MPEG2 Layer III frames and rejects junk', () {
    // MPEG-2 (bits=10), Layer III (bits=01), 32kbps (idx=4), 24kHz (idx=1), no padding
    // frameSize = (72 * 32000 ~/ 24000) = 96 bytes; 576 samples / 24000 Hz = 24ms per frame
    const frameSize = 96;
    const frameCount = 40; // 40 * 24ms = 960ms
    final buf = Uint8List(frameSize * frameCount);
    for (var f = 0; f < frameCount; f++) {
      final off = f * frameSize;
      buf[off] = 0xFF;
      buf[off + 1] = 0xF3; // sync + MPEG2 + Layer III + no CRC
      buf[off + 2] = 0x44; // bitrate idx 4 (32kbps) + sampleRate idx 1 (24kHz) + pad 0
      buf[off + 3] = 0xC0;
    }
    expect(GoogleTranslateTts.estimateMp3DurationMs(buf), 960);
    expect(GoogleTranslateTts.estimateMp3DurationMs(Uint8List.fromList([1, 2, 3, 4])), isNull);
  });
}
