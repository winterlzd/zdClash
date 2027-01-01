part of 'panel_navigation_test.dart';

final class _ConfigFile extends PlatformFile {
  @override
  String get name => 'rules.yaml';
  @override
  Future<int> length() async => 9;
  @override
  Stream<Uint8List> readAsByteStream() =>
      Stream.value(utf8.encode('rules: []'));
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ChatPicker extends FilePickerPlatform {
  @override
  Future<List<PlatformFile>> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => [_ConfigFile()];
}

extension _ChatCases on _PanelHarness {
  void chatCases() {
    Future<void> open(WidgetTester tester) async {
      await pump(tester);
      api.chatConfig.addAll({
        'assistant_name': 'Google AI 助手',
        'welcome_message': '我是 Google AI 助手',
        'model': 'sample',
        'reasoning_levels': ['none', 'low', 'medium'],
        'default_reasoning_effort': 'low',
        'routing_available': true,
        'include_user_context': true,
      });
      await tester.tap(find.byTooltip('AI 助手'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Google AI'), findsNothing);
    }

    Future<void> authorize(WidgetTester tester) async {
      await tester.tap(find.byTooltip('添加'));
      await tester.pumpAndSettle();
      expect(find.text('上传文件'), findsOneWidget);
      await press(tester, '操作');
      expect(find.textContaining('仅本次允许修改分流'), findsOneWidget);
    }

    testWidgets(
      'summary follows the answer and routing consent lasts one turn',
      (tester) async {
        await open(tester);
        await authorize(tester);
        await press(tester, 'Check connection');
        final stream = StreamController<ChatEvent>();
        api.reply = stream.stream;
        await tester.tap(find.byTooltip('发送'));
        await tester.pump();
        stream.add(const ChatEvent(summary: 'First step', effort: 'medium'));
        await tester.pump();
        await tester.pump();
        expect(find.text('First step'), findsOneWidget);
        expect(api.prompts.single.operate, isTrue);
        expect(api.prompts.single.version, '1.2.3');
        expect(api.prompts.single.includeContext, isTrue);
        const id = '123456789abcdef123456789';
        stream.add(const ChatEvent(text: 'Saved'));
        stream.add(const ChatEvent(actionId: id));
        unawaited(stream.close());
        await tester.pumpAndSettle();
        expect(api.refreshes, 1);
        expect(find.text('Saved'), findsOneWidget);
        expect(find.text('First step'), findsNothing);
        await press(tester, '思考摘要 · 中');
        expect(find.text('First step'), findsOneWidget);
        await press(tester, '撤销分流修改');
        expect(api.undone, id);
        expect(api.refreshes, 2);
        expect(find.text('已撤销'), findsOneWidget);
        api.reply = null;
        await tester.enterText(find.byType(TextField), 'Next');
        await tester.tap(find.byTooltip('发送'));
        await tester.pumpAndSettle();
        expect(api.prompts.last.operate, isFalse);
        expect(
          api.prompts.last.messages.toString(),
          isNot(contains('First step')),
        );
        expect(find.textContaining('思考摘要'), findsOneWidget);
      },
    );

    testWidgets(
      'a rejected operation restores the draft without granting another write',
      (tester) async {
        await open(tester);
        await authorize(tester);
        await press(tester, 'Check connection');
        api.reply = Stream.multi((sink) {
          sink.add(const ChatEvent(text: 'Unconfirmed change'));
          sink.addError(const PanelFailure('Rejected'));
          sink.close();
        });
        await tester.tap(find.byTooltip('发送'));
        await tester.pumpAndSettle();
        expect(api.refreshes, 0);
        expect(find.text('Unconfirmed change'), findsNothing);
        expect(find.text('撤销分流修改'), findsNothing);
        expect(find.textContaining('仅本次允许修改分流'), findsNothing);
        expect(
          tester.widget<TextField>(find.byType(TextField)).controller!.text,
          'Check connection',
        );
        api.reply = null;
        await tester.tap(find.byTooltip('发送'));
        await tester.pumpAndSettle();
        expect(api.prompts.last.operate, isFalse);
        expect(find.text('Quick reply'), findsOneWidget);
        expect(find.textContaining('思考摘要'), findsNothing);
      },
    );

    testWidgets(
      'selected files can be removed and only travel with one message',
      (tester) async {
        final original = FilePickerPlatform.instance;
        addTearDown(() => FilePickerPlatform.instance = original);
        FilePickerPlatform.instance = _ChatPicker();
        await open(tester);
        Future<void> attach() async {
          await tester.tap(find.byTooltip('添加'));
          await tester.pumpAndSettle();
          await press(tester, '上传文件');
          expect(find.text('rules.yaml'), findsOneWidget);
          expect(find.textContaining('订阅链接'), findsOneWidget);
          expect(api.prompts, isEmpty);
        }

        await attach();
        await tester.tap(find.byTooltip('移除 rules.yaml'));
        await tester.pumpAndSettle();
        expect(find.text('rules.yaml'), findsNothing);
        await attach();
        await tester.tap(find.byTooltip('发送'));
        await tester.pumpAndSettle();
        expect(api.prompts.single.files.single.name, 'rules.yaml');
        expect(find.textContaining('订阅链接'), findsNothing);
        await tester.enterText(find.byType(TextField), 'Next');
        await tester.tap(find.byTooltip('发送'));
        await tester.pumpAndSettle();
        expect(api.prompts.last.files, isEmpty);
      },
    );

    testWidgets('a compact keyboard leaves the multi-file composer usable', (
      tester,
    ) async {
      final original = FilePickerPlatform.instance;
      addTearDown(() => FilePickerPlatform.instance = original);
      FilePickerPlatform.instance = _ChatPicker();
      await open(tester);
      await authorize(tester);
      for (var i = 0; i < 4; i++) {
        await tester.tap(find.byTooltip('添加'));
        await tester.pumpAndSettle();
        await press(tester, '上传文件');
      }
      tester.view.physicalSize = const Size(351, 520);
      tester.view.viewInsets = const FakeViewPadding(bottom: 286);
      addTearDown(tester.view.resetViewInsets);
      await tester.enterText(find.byType(TextField), 'One\nTwo\nThree');
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(find.byTooltip('发送')).dy, lessThan(234));
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('发送'));
      await tester.pumpAndSettle();
      expect(api.prompts.single.files, hasLength(4));
    });

    for (final reduce in [true, false]) {
      testWidgets(
        'effort slider snaps and stops after closing with reduced motion $reduce',
        (tester) async {
          tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
              FakeAccessibilityFeatures(disableAnimations: reduce);
          addTearDown(
            tester
                .binding
                .platformDispatcher
                .clearAccessibilityFeaturesTestValue,
          );
          await open(tester);
          await tester.tap(find.text('思考 · 低'));
          await tester.pump();
          final track = find.bySemanticsLabel('思考');
          expect(track, findsOneWidget);
          await tester.tapAt(tester.getTopLeft(track) + const Offset(14, 22));
          await tester.pump();
          expect(find.text('不思考'), findsNWidgets(2));
          await tester.tap(track);
          await tester.pump();
          await tester.drag(track, const Offset(120, 0));
          await tester.pump(const Duration(milliseconds: 400));
          expect(find.text('思考 · 中'), findsNWidgets(2));
          await tester.tap(find.text('思考 · 中').last);
          await tester.pumpAndSettle();
          expect(track, findsNothing);
          await press(tester, 'Check connection');
          await tester.tap(find.byTooltip('发送'));
          await tester.pumpAndSettle();
          expect(api.prompts.single.effort, 'medium');
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
