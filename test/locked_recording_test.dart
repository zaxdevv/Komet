import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:komet/backend/modules/forward_sender.dart';
import 'package:komet/backend/modules/messages.dart';
import 'package:komet/core/config/app_chat_chrome.dart';
import 'package:komet/core/config/app_composer_background.dart';
import 'package:komet/core/config/app_composer_style.dart';
import 'package:komet/core/utils/haptics.dart';
import 'package:komet/frontend/screens/chats/chat/upload_status.dart';
import 'package:komet/frontend/screens/chats/chat/video_note_controller.dart';
import 'package:komet/frontend/screens/chats/chat/view/composer_input.dart';
import 'package:komet/frontend/screens/chats/chat/voice_record_controller.dart';
import 'package:komet/frontend/widgets/rich_message_controller.dart';
import 'package:komet/l10n/app_localizations.dart';

class _Video extends VideoNoteController {
  _Video()
    : super(
        contextOf: () => throw StateError('context'),
        isMounted: () => true,
        onRecorded: (_, _) async {},
        formatElapsed: (_) => '00:01',
        bottomInset: () => 0,
      );
  final stops = <bool>[];
  @override
  Future<void> start() async =>
      (isRecording as ValueNotifier<bool>).value = true;
  @override
  Future<void> stop({required bool cancel}) async {
    stops.add(cancel);
  }
}

class _Voice extends VoiceRecordController {
  _Voice()
    : super(
        contextOf: () => throw StateError('context'),
        isMounted: () => true,
        onRecorded: (_, _, _) async {},
        myId: () => 42,
      );
  final stops = <bool>[];
  @override
  Future<void> start() async =>
      (isRecording as ValueNotifier<bool>).value = true;
  @override
  Future<void> stop({required bool cancel}) async {
    stops.add(cancel);
  }
}

void main() {
  for (final video in [true, false]) {
    for (final cancel in [true, false]) {
      testWidgets(
        'locked video=$video cancel=$cancel handles release and tap once',
        (tester) async {
          Haptics.enabled = false;
          addTearDown(() => Haptics.enabled = true);
          final note = _Video();
          final voice = _Voice();
          final text = ValueNotifier(false);
          (note.videoNoteMode as ValueNotifier<bool>).value = video;
          await tester.pumpWidget(
            MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: Center(
                  child: ComposerInputBar(
                    chatType: 'DIALOG',
                    chrome: ChatChromeStyle.none,
                    style: ComposerStyle.glossy,
                    background: ComposerBackground.standard,
                    attachAnim: const AlwaysStoppedAnimation(0),
                    replyTo: ValueNotifier<CachedMessage?>(null),
                    forward: ValueNotifier<ForwardRequest?>(null),
                    myId: 42,
                    hasText: text,
                    uploadStatus: ValueNotifier(const UploadStatus()),
                    messageController: RichMessageController(),
                    messageFocusNode: FocusNode(),
                    voiceRec: voice,
                    note: note,
                    onToggleStickerPanel: () {},
                    onSendText: () => fail('sent text instead of recording'),
                    onScheduleMessage: () {},
                    onOpenAttach: () {},
                    onOpenAttachScheduled: () {},
                    onSendHistory: (_) async {},
                    onCancelReply: () {},
                    onCancelForward: () {},
                    onToggleForwardSender: () {},
                    formatElapsed: (_) => '00:01',
                    contextMenuBuilder: (_, _) => const SizedBox(),
                    isMuted: false,
                    onToggleMute: () {},
                    bottomPadding: 0,
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          final bar = tester.getRect(find.byType(ComposerInputBar));
          final gesture = await tester.startGesture(
            bar.centerRight - const Offset(38, 0),
          );
          await tester.pump(const Duration(milliseconds: 600));
          await gesture.moveBy(const Offset(0, -120));
          await tester.pump();
          await gesture.up();
          text.value = true;
          await tester.pump(const Duration(milliseconds: 300));
          expect(note.stops, isEmpty);
          expect(voice.stops, isEmpty);
          expect(find.byType(LockedRecordingSend), findsOneWidget);
          await tester.tap(
            cancel
                ? find.byType(IconButton).first
                : find.byType(LockedRecordingSend),
          );
          await tester.pump();
          expect(video ? note.stops : voice.stops, [cancel]);
          expect(video ? voice.stops : note.stops, isEmpty);
          await tester.pumpWidget(const SizedBox());
          note.dispose();
          voice.dispose();
        },
      );
    }
  }
}
