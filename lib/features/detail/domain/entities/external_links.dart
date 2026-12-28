/// A place outside the app that has the title: a streaming service, a page.
class ExternalLink {
  const ExternalLink({
    required this.label,
    required this.url,
    this.detail = '',
  });

  final String label;
  final String detail;
  final String url;
}

/// A source that has nothing to play here but knows where the title is.
class ExternalLinksException implements Exception {
  const ExternalLinksException(this.message, this.links);

  final String message;
  final List<ExternalLink> links;

  @override
  String toString() => message;
}
