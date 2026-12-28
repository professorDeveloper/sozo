import 'package:soplay/core/js/js_value.dart';
import 'package:soplay/features/stremio/domain/stremio_error.dart';

/// One extra argument a catalogue takes: `search`, `genre`, `skip`…
class StremioExtra {
  const StremioExtra(
    this.name, {
    this.required = false,
    this.options = const [],
  });

  final String name;
  final bool required;
  final List<String> options;

  Map<String, dynamic> toJson() => {
    'name': name,
    if (required) 'isRequired': true,
    if (options.isNotEmpty) 'options': options,
  };
}

class StremioCatalog {
  const StremioCatalog({
    required this.type,
    required this.id,
    this.name = '',
    this.extra = const [],
  });

  final String type;
  final String id;
  final String name;
  final List<StremioExtra> extra;

  StremioExtra? extraNamed(String name) {
    for (final e in extra) {
      if (e.name == name) return e;
    }
    return null;
  }

  bool get paged => extraNamed('skip') != null;

  bool get searchable =>
      extraNamed('search') != null &&
      !extra.any((e) => e.required && e.name != 'search');

  /// Whether it opens without being told what to look for. A catalogue that
  /// insists on a genre opens on the first one it lists.
  bool get browsable => !extra.any(
    (e) => e.required && !(e.name == 'genre' && e.options.isNotEmpty),
  );

  String? get defaultGenre {
    final genre = extraNamed('genre');
    return genre != null && genre.required && genre.options.isNotEmpty
        ? genre.options.first
        : null;
  }

  List<String> get genres => extraNamed('genre')?.options ?? const [];

  Map<String, dynamic> toJson() => {
    'type': type,
    'id': id,
    if (name.isNotEmpty) 'name': name,
    if (extra.isNotEmpty) 'extra': [for (final e in extra) e.toJson()],
  };

  static StremioCatalog? fromJson(Map<String, dynamic> json) {
    final type = jsonText(json['type']);
    final id = jsonText(json['id']);
    if (type == null || id == null) return null;
    final extra = <StremioExtra>[
      for (final e in jsonMaps(json['extra']))
        if (jsonText(e['name']) case final name?)
          StremioExtra(
            name,
            required: e['isRequired'] == true,
            options: _texts(e['options']),
          ),
    ];
    // The older short form: names in one list, the required ones in another.
    if (extra.isEmpty) {
      final required = _texts(json['extraRequired']);
      for (final name in {..._texts(json['extraSupported']), ...required}) {
        extra.add(
          StremioExtra(
            name,
            required: required.contains(name),
            options: name == 'genre' ? _texts(json['genres']) : const [],
          ),
        );
      }
    }
    return StremioCatalog(
      type: type,
      id: id,
      name: jsonText(json['name']) ?? '',
      extra: extra,
    );
  }
}

class StremioResource {
  const StremioResource(this.name, {this.types, this.idPrefixes});

  final String name;

  /// Null means "as the manifest says".
  final List<String>? types;
  final List<String>? idPrefixes;

  Object toJson() => types == null && idPrefixes == null
      ? name
      : {'name': name, 'types': ?types, 'idPrefixes': ?idPrefixes};
}

class StremioManifest {
  const StremioManifest({
    required this.id,
    required this.name,
    this.version = '',
    this.description = '',
    this.logo,
    this.types = const [],
    this.idPrefixes = const [],
    this.resources = const [],
    this.catalogs = const [],
    this.configurable = false,
    this.configurationRequired = false,
    this.p2p = false,
    this.adult = false,
  });

  final String id;
  final String name;
  final String version;
  final String description;
  final String? logo;
  final List<String> types;
  final List<String> idPrefixes;
  final List<StremioResource> resources;
  final List<StremioCatalog> catalogs;
  final bool configurable;
  final bool configurationRequired;
  final bool p2p;
  final bool adult;

  /// Throws [StremioErrorKind.notAddon] when [json] is not a manifest.
  static StremioManifest parse(Object? json) {
    final m = jsonMap(json);
    final id = jsonText(m?['id']);
    final name = jsonText(m?['name']);
    if (m == null ||
        id == null ||
        name == null ||
        m['resources'] is! List && m['catalogs'] is! List) {
      throw const StremioException(StremioErrorKind.notAddon);
    }
    final hints = jsonMap(m['behaviorHints']) ?? const {};
    final logo = jsonText(m['logo']);
    return StremioManifest(
      id: id,
      name: _short(name, 80),
      version: _short(jsonText(m['version']) ?? '', 24),
      description: _short(jsonText(m['description']) ?? '', 600),
      logo: logo != null && RegExp('^https?://').hasMatch(logo) ? logo : null,
      types: _texts(m['types']),
      idPrefixes: _texts(m['idPrefixes']),
      resources: [
        for (final r in m['resources'] is List ? m['resources'] as List : [])
          if (r is String && r.isNotEmpty)
            StremioResource(r)
          else if (r is Map)
            if (jsonText(r['name']) case final name?)
              StremioResource(
                name,
                types: r['types'] is List ? _texts(r['types']) : null,
                idPrefixes: r['idPrefixes'] is List
                    ? _texts(r['idPrefixes'])
                    : null,
              ),
      ],
      catalogs: [
        for (final c in jsonMaps(m['catalogs'])) ?StremioCatalog.fromJson(c),
      ],
      configurable: hints['configurable'] == true,
      configurationRequired: hints['configurationRequired'] == true,
      p2p: hints['p2p'] == true,
      adult: hints['adult'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'version': version,
    'description': description,
    'logo': ?logo,
    'types': types,
    if (idPrefixes.isNotEmpty) 'idPrefixes': idPrefixes,
    'resources': [for (final r in resources) r.toJson()],
    'catalogs': [for (final c in catalogs) c.toJson()],
    'behaviorHints': {
      if (configurable) 'configurable': true,
      if (configurationRequired) 'configurationRequired': true,
      if (p2p) 'p2p': true,
      if (adult) 'adult': true,
    },
  };

  bool offers(String resource) => resources.any((r) => r.name == resource);

  List<String> typesOf(String resource) => {
    for (final r in resources)
      if (r.name == resource) ...(r.types ?? types),
  }.toList();

  /// The id prefixes [resource] answers for; empty means any id.
  List<String> prefixesOf(String resource) {
    final out = <String>{};
    for (final r in resources) {
      if (r.name != resource) continue;
      final own = r.idPrefixes ?? idPrefixes;
      if (own.isEmpty) return const [];
      out.addAll(own);
    }
    return out.toList();
  }

  bool accepts(String resource, String type, String id) => resources.any((r) {
    if (r.name != resource) return false;
    final t = r.types ?? types;
    if (t.isNotEmpty && !t.contains(type)) return false;
    final p = r.idPrefixes ?? idPrefixes;
    return p.isEmpty || p.any(id.startsWith);
  });
}

String _short(String text, int max) =>
    text.length <= max ? text : '${text.substring(0, max - 1).trimRight()}…';

List<String> _texts(Object? raw) => [
  if (raw is List)
    for (final e in raw) ?jsonText(e),
];
