import 'package:dsh_client/dsh_client.dart';
import 'package:dsh_app/ui/chat/tool_view.dart';
import 'package:dsh_app/ui/companion/companion_log.dart';
import 'package:flutter_test/flutter_test.dart';

ToolChatItem tool(String name, String arguments, {List<Part> resultParts = const [], int? seq}) => ToolChatItem(
  callId: 'c${seq ?? name}',
  name: name,
  arguments: arguments,
  status: ToolStatus.succeeded,
  seq: seq,
  resultParts: resultParts,
);

void main() {
  test('read_image result block becomes a picture', () {
    final picture = CompanionLogPicture.attachment(
      const ImageAttachment(attachmentId: 'sha256:aa', mediaType: 'image/jpeg', name: '鲸鱼娘.jpg'),
    );
    final item = tool(
      'read_image',
      '{"file_path":"/sdcard/Download/DSH-Go/生图/鲸鱼娘.jpg"}',
      resultParts: [const TextPart('Read image'), ImagePart(picture.attachment!)],
    );
    final pictures = companionPicturesOf(ToolView.of(item));
    expect(pictures, hasLength(1));
    expect(pictures.single.attachment?.attachmentId, 'sha256:aa');
    expect(pictures.single.name, '鲸鱼娘.jpg');
  });

  test('present image files become pictures; other files do not', () {
    final item = tool(
      'present',
      '{"files":[{"path":"/sdcard/Download/DSH-Go/生图/芙宁娜睡裙.png"},{"path":"/sdcard/a.pdf"},{"path":"/sdcard/b.mp4"}]}',
    );
    final pictures = companionPicturesOf(ToolView.of(item));
    expect(pictures.map((p) => p.path), ['/sdcard/Download/DSH-Go/生图/芙宁娜睡裙.png']);
    expect(pictures.single.name, '芙宁娜睡裙.png');
  });

  test('a picture read then presented appears once', () {
    final attachment = const ImageAttachment(attachmentId: 'sha256:bb', mediaType: 'image/png', name: '芙宁娜睡裙.png');
    final read = tool(
      'read_image',
      '{"file_path":"/sdcard/Download/DSH-Go/生图/芙宁娜睡裙.png"}',
      resultParts: [ImagePart(attachment)],
      seq: 1,
    );
    final present = tool(
      'present',
      '{"files":[{"path":"/sdcard/Download/DSH-Go/生图/芙宁娜睡裙.png"}]}',
      seq: 2,
    );
    final pictures = companionPicturesFromChat([read, present]);
    expect(pictures, hasLength(1));
    expect(pictures.single.attachment, isNotNull);
  });

  test('a command result has no pictures; failed tools show none', () {
    final bash = tool('bash', '{"command":"python3 gen_image.py -o /sdcard/x.png"}', resultParts: [const TextPart('已保存')]);
    expect(companionPicturesOf(ToolView.of(bash)), isEmpty);
    final failed = ToolChatItem(
      callId: 'c9',
      name: 'present',
      arguments: '{"files":[{"path":"/sdcard/x.png"}]}',
      status: ToolStatus.failed,
    );
    expect(companionPicturesOf(ToolView.of(failed)), isEmpty);
  });

  test('the log shows read_image and present of one file only once', () {
    final attachment = const ImageAttachment(attachmentId: 'sha256:cc', mediaType: 'image/png', name: 'x.png');
    final read = tool(
      'read_image',
      '{"file_path":"/sdcard/Download/DSH-Go/生图/x.png"}',
      resultParts: [ImagePart(attachment)],
      seq: 1,
    );
    final present = tool('present', '{"files":[{"path":"/sdcard/Download/DSH-Go/生图/x.png"}]}', seq: 2);
    final entries = companionLogFromChat([read, present]);
    expect(entries, hasLength(2));
    expect(entries[0].pictures, hasLength(1));
    expect(entries[1].pictures, isEmpty);
  });

  test('a later turn showing the same file again shows it again', () {
    final attachment = const ImageAttachment(attachmentId: 'sha256:dd', mediaType: 'image/png', name: 'x.png');
    final read = tool(
      'read_image',
      '{"file_path":"/sdcard/Download/DSH-Go/生图/x.png"}',
      resultParts: [ImagePart(attachment)],
      seq: 1,
    );
    final present = tool('present', '{"files":[{"path":"/sdcard/Download/DSH-Go/生图/x.png"}]}', seq: 2);
    final again = tool('present', '{"files":[{"path":"/sdcard/Download/DSH-Go/生图/x.png"}]}', seq: 3);
    final user = UserChatItem(
      seq: 4,
      time: DateTime(2026, 12, 30),
      text: '再发一次',
      images: const [],
      files: const [],
    );
    final entries = companionLogFromChat([read, present, user, again]);
    final withPics = entries.where((e) => e.pictures.isNotEmpty).toList();
    expect(withPics, hasLength(2));
    expect(withPics.last.pictures.single.name, 'x.png');
  });

  test('a tool result with dsh-go/media metadata leaves the pictures to the media card', () {
    final item = ToolChatItem(
      callId: 'm1',
      name: 'generate_image',
      arguments: '{}',
      status: ToolStatus.succeeded,
      seq: 5,
      meta: const {
        'dsh-go/media': {
          'v': 1,
          'kind': 'image',
          'status': 'done',
          'items': [
            {'path': '/sdcard/Download/DSH-Go/生图/x.png', 'mime': 'image/png'},
          ],
        },
      },
    );
    final entries = companionLogFromChat([item]);
    expect(entries.single.media, isNotNull);
    expect(entries.single.pictures, isEmpty);
  });

  test('the log entry carries pictures under its narration line', () {
    final present = tool(
      'present',
      '{"files":[{"path":"/sdcard/Download/DSH-Go/生图/芙宁娜睡裙.png"}]}',
      seq: 2,
    );
    final entries = companionLogFromChat([present]);
    expect(entries, hasLength(1));
    expect(entries.single.pictures, hasLength(1));
    expect(entries.single.text, contains('交付文件'));
    expect(entries.single.text, contains('芙宁娜睡裙.png'));
  });
}
