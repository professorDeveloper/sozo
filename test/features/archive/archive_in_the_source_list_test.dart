import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/content/content_mode.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/extractor/provider_manager.dart';
import 'package:soplay/core/js/provider_registry.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/features/archive/data/archive_bridge.dart';
import 'package:soplay/features/profile/domain/entities/provider_entity.dart';
import 'package:soplay/features/profile/domain/entities/providers_snapshot.dart';
import 'package:soplay/features/profile/domain/usecases/get_providers_usecase.dart';
import 'package:soplay/features/profile/presentation/bloc/provider_bloc.dart';
import 'package:soplay/features/profile/presentation/bloc/provider_event.dart';
import 'package:soplay/features/profile/presentation/bloc/provider_state.dart';
import 'package:soplay/features/profile/presentation/pages/providers_page.dart';
import 'package:soplay/features/profile/presentation/widgets/provider_quick_switch.dart';

import 'archive_fakes.dart';

class _Hive implements HiveService {
  _Hive(this.current);

  String current;
  String parked = '';

  @override
  String getCurrentProvider() => current;
  @override
  Future<void> saveCurrentProvider(String id) async => current = id;
  @override
  String getPreOutageProvider() => parked;
  @override
  Future<void> savePreOutageProvider(String id) async => parked = id;
  @override
  Future<void> clearPreOutageProvider() async => parked = '';
  @override
  String? providerForMode(String modeId) => null;
  @override
  Future<void> rememberProviderForMode(String modeId, String id) async {}
  @override
  Set<String> getHiddenProviders() => {};
  @override
  bool get showAdultContent => false;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Providers implements GetProvidersUseCase {
  _Providers(this.answer);

  final Result<ProvidersSnapshot> answer;

  @override
  Future<Result<ProvidersSnapshot>> call() async => answer;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Manager implements ProviderManager {
  @override
  void updateProviders(
    List<ProviderEntity> providers, {
    bool offline = false,
  }) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Registry implements ProviderRegistry {
  @override
  void invalidate() {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ProviderEntity _source(String id) => ProviderEntity(
  id: id,
  name: id,
  image: '',
  url: '',
  description: '',
  domains: const [],
);

void main() {
  setUp(() {
    getIt.registerSingleton<ArchiveBridge>(bridgeOf(FakeArchive()));
  });
  tearDown(getIt.reset);

  Future<ProviderLoaded> load(
    _Hive hive, {
    List<String> server = const ['vidapi', 'other'],
    bool cached = false,
    bool failed = false,
  }) async {
    final bloc = ProviderBloc(
      useCase: _Providers(
        failed
            ? Failure(Exception('down'))
            : Success(
                ProvidersSnapshot(
                  providers: [for (final id in server) _source(id)],
                  fromCache: cached,
                ),
              ),
      ),
      hiveService: hive,
      providerManager: _Manager(),
      providerRegistry: _Registry(),
    );
    addTearDown(bloc.close);
    final loaded = bloc.stream.firstWhere((s) => s is ProviderLoaded);
    bloc.add(const ProviderLoad());
    return await loaded.timeout(const Duration(seconds: 10)) as ProviderLoaded;
  }

  test('it is in the list, last, with a name, words and an icon', () async {
    final state = await load(_Hive('vidapi'));
    final it = state.providers.last;
    expect(it.id, 'ia:archive');
    expect(it.name, 'Internet Archive');
    expect(it.description, 'archive.description');
    expect(it.image, ArchiveBridge.icon);
    expect(it.nsfw, isFalse);
    expect(providerGroup(it), 'archive');
  });

  test('nobody is moved to it', () async {
    final kept = _Hive('other');
    expect((await load(kept)).currentProviderId, 'other');

    final fresh = _Hive('');
    expect((await load(fresh)).currentProviderId, 'vidapi');

    final gone = _Hive('an:gone');
    expect((await load(gone)).currentProviderId, 'vidapi');
    expect(gone.parked, 'an:gone');
  });

  test('an outage does not move anybody to it', () async {
    final cached = _Hive('other');
    final state = await load(cached, cached: true);
    expect(state.currentProviderId, 'other');
    expect(cached.current, 'other');
    expect(cached.parked, isEmpty);

    final nothing = _Hive('other');
    final empty = await load(nothing, failed: true);
    expect(empty.currentProviderId, 'other');
    expect(nothing.current, 'other');
    expect(empty.usableProviders.single.id, 'ia:archive');
  });

  test('whoever picked it keeps it, online and offline', () async {
    expect((await load(_Hive('ia:archive'))).currentProviderId, 'ia:archive');
    expect(
      (await load(_Hive('ia:archive'), failed: true)).currentProviderId,
      'ia:archive',
    );
  });

  testWidgets('its logo is drawn from the app, not the web', (tester) async {
    await tester.pumpWidget(
      const Center(child: ProviderLogo(image: ArchiveBridge.icon, size: 36)),
    );
    await tester.pumpAndSettle();
    expect(find.byType(SvgPicture), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    expect(tester.getSize(find.byType(ProviderLogo)), const Size(36, 36));
    expect(tester.takeException(), isNull);
  });

  group('coming back to Watch', () {
    String pick(List<String> ids, {Set<String> favorites = const {}}) =>
        pickSourceForMode(
          mode: ContentMode.video,
          remembered: '',
          currentId: 'mn:reader',
          candidates: [for (final id in ids) _source(id)],
          favorites: favorites,
        ).id;

    test('lands on another source', () {
      expect(pick(['vidapi', 'ia:archive']), 'vidapi');
      expect(pick(['ia:archive', 'vidapi']), 'vidapi');
      expect(pick(['ia:archive']), startsWith('cat:'));
    });

    test('unless it is a favourite', () {
      expect(
        pick(['vidapi', 'ia:archive'], favorites: {'ia:archive'}),
        'ia:archive',
      );
    });
  });
}
