import 'package:equatable/equatable.dart';

sealed class FavoriteState extends Equatable {
  const FavoriteState();

  @override
  List<Object?> get props => [];
}

class FavoriteInitial extends FavoriteState {
  const FavoriteInitial();
}

class FavoriteReady extends FavoriteState {
  const FavoriteReady({
    required this.isInList,
    this.inPrivate = false,
    this.toggles = 0,
  });

  final bool isInList;
  final bool inPrivate;

  /// How often the viewer has saved or removed it here. Tells their doing from
  /// a list that was only read again.
  final int toggles;

  @override
  List<Object?> get props => [isInList, inPrivate, toggles];
}
