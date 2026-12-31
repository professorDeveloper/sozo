import 'package:flutter/widgets.dart';

/// Rebuilds when [select] gives another answer, not every time [listenable]
/// fires. A playing video fires ten times a second; its subtitle line changes
/// once in a few seconds.
class SelectBuilder<T> extends StatefulWidget {
  const SelectBuilder({
    super.key,
    required this.listenable,
    required this.select,
    required this.builder,
  });

  final Listenable listenable;
  final T Function() select;
  final Widget Function(BuildContext context, T value) builder;

  @override
  State<SelectBuilder<T>> createState() => _SelectBuilderState<T>();
}

class _SelectBuilderState<T> extends State<SelectBuilder<T>> {
  late T _value = widget.select();
  void _check() {
    final next = widget.select();
    if (next != _value) setState(() => _value = next);
  }

  @override
  void initState() {
    super.initState();
    widget.listenable.addListener(_check);
  }

  @override
  void didUpdateWidget(SelectBuilder<T> old) {
    super.didUpdateWidget(old);
    if (!identical(old.listenable, widget.listenable)) {
      old.listenable.removeListener(_check);
      widget.listenable.addListener(_check);
    }
    _value = widget.select();
  }

  @override
  void dispose() {
    widget.listenable.removeListener(_check);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _value);
}
