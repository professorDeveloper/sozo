class ViewAllEntity {
  final String type;
  final String slug;
  final String name;

  /// The source to ask, when it is not the one chosen on Home.
  final String? provider;

  ViewAllEntity({
    required this.slug,
    required this.type,
    this.name = '',
    this.provider,
  });
}
