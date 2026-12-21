enum StremioErrorKind {
  /// Not something that can be an addon address.
  invalidUrl,

  /// Plain http outside the home network.
  insecure,
  unreachable,
  timeout,

  /// The address answered, but not with an addon manifest.
  notAddon,

  /// The addon has nothing under this id.
  notFound,
  server,
}

/// Carries no address on purpose: a configured addon keeps the person's
/// settings, sometimes a key, in its URL, and errors end up in logs.
class StremioException implements Exception {
  const StremioException(this.kind, {this.status});

  final StremioErrorKind kind;
  final int? status;

  @override
  String toString() =>
      'StremioException(${kind.name}${status == null ? '' : ' $status'})';
}
