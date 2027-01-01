import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/core/system/responsive.dart';
import 'package:soplay/features/auth/data/models/user_model.dart';
import 'package:soplay/features/comments/domain/entities/comment_list.dart';
import 'package:soplay/features/comments/domain/repositories/comments_repository.dart';
import 'package:soplay/features/comments/presentation/blocs/comments_bloc/comments_bloc.dart';
import 'package:soplay/features/comments/presentation/widgets/comment_compose.dart';
import 'package:soplay/features/comments/presentation/widgets/episode_comments_sheet.dart';
import 'package:soplay/features/manga/presentation/widgets/novel_highlight_sheets.dart';
import 'package:soplay/features/profile/data/contributors_service.dart';
import 'package:soplay/features/profile/presentation/pages/about_page.dart';
import 'package:soplay/features/watch_party/presentation/widgets/party_code_sheet.dart';

/// Android's three buttons, in logical pixels.
const double _buttons = 48;
const Size _phone = Size(360, 772);

Future<BuildContext> _pump(
  WidgetTester tester,
  Widget body, {
  double keyboard = 0,
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = _phone
    ..viewPadding = const FakeViewPadding(top: 28, bottom: _buttons)
    ..padding = FakeViewPadding(top: 28, bottom: keyboard > 0 ? 0 : _buttons)
    ..viewInsets = FakeViewPadding(bottom: keyboard);
  addTearDown(tester.view.reset);
  late BuildContext page;
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        resizeToAvoidBottomInset: false,
        body: Builder(
          builder: (context) {
            page = context;
            return body;
          },
        ),
      ),
    ),
  );
  return page;
}

void _expectClear(
  WidgetTester tester,
  Finder last, {
  double covered = _buttons,
}) {
  expect(last, findsOneWidget);
  expect(
    tester.getRect(last).bottom,
    lessThanOrEqualTo(_phone.height - covered),
  );
}

class _NoContributors extends ContributorsService {
  _NoContributors() : super(dio: Dio());

  @override
  Future<void> refresh() async => list.value = const [];
}

class _NoComments implements CommentsRepository {
  @override
  Future<Result<CommentList>> getComments({
    required String provider,
    required String contentUrl,
    int page = 1,
    int limit = 20,
  }) async =>
      Success(const CommentList(items: [], page: 1, totalPages: 1, total: 0));

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _SignedIn implements HiveService {
  @override
  bool get isLoggedIn => true;

  @override
  UserModel? getUser() => UserModel(id: 'u1', username: 'me', email: 'a@b.c');

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  setUp(() {
    debugPhoneLayout = true;
    PackageInfo.setMockInitialValues(
      appName: 'Sozo',
      packageName: 'sozo',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
    getIt.registerSingleton<ContributorsService>(_NoContributors());
  });
  tearDown(() {
    debugPhoneLayout = false;
    return getIt.reset();
  });

  testWidgets('the developer card stands above the phone buttons', (
    tester,
  ) async {
    await _pump(
      tester,
      const SingleChildScrollView(child: AboutSection(showLabel: false)),
    );
    await tester.tap(find.text('profile.developer'));
    await tester.pumpAndSettle();
    _expectClear(
      tester,
      find.ancestor(of: find.text('@ackles'), matching: find.byType(InkWell)),
    );
  });

  for (final keyboard in [0.0, 280.0]) {
    testWidgets('a note can be saved, keyboard $keyboard', (tester) async {
      final page = await _pump(
        tester,
        const SizedBox.expand(),
        keyboard: keyboard,
      );
      showHighlightEditor(page, quote: 'A line', accent: Colors.red);
      await tester.pumpAndSettle();
      _expectClear(
        tester,
        find.byType(FilledButton),
        covered: keyboard > 0 ? keyboard : _buttons,
      );
    });
  }

  for (final keyboard in [0.0, 280.0]) {
    testWidgets('a comment on an episode can be written, keyboard $keyboard', (
      tester,
    ) async {
      final hive = _SignedIn();
      getIt
        ..registerSingleton<HiveService>(hive)
        ..registerFactory<CommentsBloc>(
          () => CommentsBloc(repository: _NoComments(), hiveService: hive),
        );
      final page = await _pump(
        tester,
        const SizedBox.expand(),
        keyboard: keyboard,
      );
      showEpisodeComments(
        page,
        provider: 'src',
        contentUrl: 'https://src/one',
        episodeKey: 'e1',
        title: 'Episode 1',
      );
      await tester.pumpAndSettle();
      _expectClear(
        tester,
        find.descendant(
          of: find.byType(CommentCompose),
          matching: find.byType(TextField),
        ),
        covered: keyboard > 0 ? keyboard : _buttons,
      );
    });
  }

  testWidgets('joining a party: the button is above the phone buttons', (
    tester,
  ) async {
    final page = await _pump(tester, const SizedBox.expand());
    showAdaptiveModal<void>(
      context: page,
      isScrollControlled: true,
      builder: (_) => const PartyJoinSheet(),
    );
    await tester.pumpAndSettle();
    final column = find
        .descendant(
          of: find.byType(PartyJoinSheet),
          matching: find.byType(Column),
        )
        .first;
    _expectClear(tester, column);
  });
}
