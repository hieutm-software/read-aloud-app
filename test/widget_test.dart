import 'package:flutter_test/flutter_test.dart';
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
}
