import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// The logo of a source that ships with the app. Every other source has its
/// picture on the web; this one is an asset, so it shows offline too.
class BundledLogo extends StatelessWidget {
  const BundledLogo({super.key, required this.asset, required this.size});

  final String asset;
  final double size;

  static bool owns(String image) => image.startsWith('assets/');

  @override
  Widget build(BuildContext context) =>
      SvgPicture.asset(asset, width: size, height: size, fit: BoxFit.cover);
}
