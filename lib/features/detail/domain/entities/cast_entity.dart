class CastEntity {
  final String id;

  /// The person: who the actor-page lookup is about, and the second line on
  /// the card.
  final String name;

  /// The character this person plays, when the record names one. Kept apart
  /// from [name] because the two used to be joined into one string — "Frieren
  /// · Tanezaki Atsumi" — which was then handed to the actor page as the thing
  /// to search for, and no backend has a person by that name.
  final String? role;

  /// What to search the actor page for, when it differs from [name]. Null
  /// means [name] is already the right query.
  final String? searchName;

  final String image;

  const CastEntity({
    required this.id,
    required this.name,
    required this.image,
    this.role,
    this.searchName,
  });

  /// The query the actor page should run for this entry.
  String get lookupName => (searchName ?? name).trim();
}
