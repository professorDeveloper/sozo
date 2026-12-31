// Search with a keyboard and a mouse: the caret, Enter, the arrows, and wider
// windows that get more posters instead of bigger ones.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/navigation/nav_controller.dart';
import 'package:soplay/core/system/platform_utils.dart';
import 'package:soplay/features/detail/domain/entities/detail_args.dart';
import 'package:soplay/features/home/domain/entities/movie.dart';
import 'package:soplay/features/search/presentation/blocs/search_bloc.dart';
import 'package:soplay/features/search/presentation/pages/search_page.dart';
import 'package:soplay/features/search/presentation/widgets/search_result_card.dart';

import '../../support/desktop_app.dart';

class _Bloc extends Cubit<SearchState> implements SearchBloc {
  _Bloc() : super(const SearchState());
  final events = <SearchEvent>[];
  @override
  void add(SearchEvent event) => events.add(event);
  @override
  String? get catalogueKind => null;
  void show(SearchState state) => emit(state);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

MovieEntity _film(int i) => MovieEntity(
  externalId: '$i',
  title: 'The Long Road Home, part $i',
  description: '',
  slug: '$i',
  url: 'film/$i',
  provider: 'fixture',
  thumbnail: null,
  rating: null,
  qualities: null,
  year: 2020,
  category: '',
);

void main() {
  late _Bloc bloc;
  late NavController nav;
  late List<String> opened;

  setUpAll(() async {
    await prepareTranslations();
    await loadRealFonts();
  });

  final found = SearchState(
    status: SearchStatus.loaded,
    criteria: const SearchCriteria(text: 'road'),
    items: [for (var i = 0; i < 60; i++) _film(i)],
  );

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(1366, 768),
    SearchState? state,
    String language = 'en',
    bool askedBefore = false,
  }) async {
    setWindow(tester, size);
    nav = NavController()..searchCaret.value = askedBefore;
    getIt.registerSingleton<NavController>(nav);
    addTearDown(getIt.reset);
    opened = [];
    bloc = _Bloc();
    if (state != null) bloc.show(state);
    addTearDown(bloc.close);
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const SearchPage()),
        GoRoute(
          path: '/detail',
          builder: (_, state) {
            opened.add((state.extra! as DetailArgs).contentUrl);
            return const Scaffold();
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      BlocProvider<SearchBloc>.value(
        value: bloc,
        child: desktopApp(router: router, language: language),
      ),
    );
    await tester.pumpAndSettle();
  }

  FocusNode field(WidgetTester tester) =>
      tester.widget<TextField>(find.byType(TextField)).focusNode!;

  String? focusedFilm() => FocusManager.instance.primaryFocus?.context
      ?.findAncestorWidgetOfExactType<SearchResultCard>()
      ?.movie
      .url;

  testWidgets('sent here to type, the caret is in the field at once', (
    tester,
  ) async {
    await pump(tester, state: found);
    expect(field(tester).hasFocus, isFalse);
    nav.searchCaret.value = true;
    await tester.pump();
    expect(field(tester).hasFocus, isTrue);
    expect(nav.searchCaret.value, isFalse, reason: 'and can be asked again');
    final typed = tester.widget<TextField>(find.byType(TextField)).controller!;
    expect(typed.selection.textInside(typed.text), 'road');
  });

  testWidgets('asked before the page was ever built, it still takes it', (
    tester,
  ) async {
    await pump(tester, state: found, askedBefore: true);
    expect(field(tester).hasFocus, isTrue);
  });

  testWidgets('Enter opens the first answer once it is there', (tester) async {
    await pump(tester, state: found);
    await tester.tap(find.byType(TextField));
    await tester.enterText(find.byType(TextField), 'road');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(opened, ['film/0']);
  });

  testWidgets('Enter before that asks at once, and the caret stays', (
    tester,
  ) async {
    await pump(tester, state: found);
    await tester.tap(find.byType(TextField));
    await tester.enterText(find.byType(TextField), 'roads');
    bloc.events.clear();
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(opened, isEmpty, reason: 'those are the answers to another word');
    expect(bloc.events.single, isA<SearchSubmitted>());
    expect(field(tester).hasFocus, isTrue);
  });

  testWidgets('the arrows walk from the field through the answers', (
    tester,
  ) async {
    await pump(tester, state: found);
    await tester.tap(find.byType(TextField));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(focusedFilm(), 'film/0');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(focusedFilm(), 'film/1');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(focusedFilm(), 'film/8');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(opened, ['film/8']);
  });

  testWidgets('no answers, and Down leaves the caret where it is', (
    tester,
  ) async {
    await pump(
      tester,
      state: const SearchState(
        status: SearchStatus.empty,
        criteria: SearchCriteria(text: 'zzzz'),
      ),
    );
    await tester.tap(find.byType(TextField));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(field(tester).hasFocus, isTrue);
  });

  for (final width in const [800.0, 1000.0, 1366.0, 1920.0, 2560.0]) {
    testWidgets('at $width there are more posters, not bigger ones', (
      tester,
    ) async {
      await pump(tester, size: Size(width, 768), state: found);
      expect(tester.takeException(), isNull);
      final card = tester.getSize(find.byType(SearchResultCard).first);
      expect(card.width, inInclusiveRange(130, 200));
      expect(
        tester.getSize(find.byType(TextField)).width,
        lessThanOrEqualTo(720),
      );
    });
  }

  for (final language in const ['ru', 'uz', 'de', 'ar', 'ku']) {
    testWidgets('nothing overflows at the least size in $language', (
      tester,
    ) async {
      await pump(
        tester,
        size: const Size(712, 530),
        state: found,
        language: language,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a phone and a tablet keep their columns', (tester) async {
    debugPhoneLayout = true;
    addTearDown(() => debugPhoneLayout = false);
    expect(searchGridColumns(1280), 7);
    expect(searchGridColumns(1600), 7);
  });
}
